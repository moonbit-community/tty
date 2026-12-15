///|
/// Buffered in-memory pipe for protocol tests.
///
/// Unlike `@async/io.memory_pipe()`, writes buffer immediately so a single task
/// can enqueue bytes and then call `Connection::read_frame()` without spawning
/// a writer task, while reads still block and remain cancellable when empty.
priv suberror TestPipeClosed

///|
priv struct TestPipeState {
  buf : @deque.Deque[Byte]
  mut read_closed : Bool
  mut write_closed : Bool
  readable : @async.Cond
}

///|
priv struct TestPipeRead {
  state : TestPipeState
  ctrl : @async/io.BinaryReaderController
}

///|
priv struct TestPipeWrite {
  state : TestPipeState
  ctrl : @async/io.BinaryWriterController
}

///|
fn test_pipe() -> (TestPipeRead, TestPipeWrite) {
  let state : TestPipeState = {
    buf: Deque([]),
    read_closed: false,
    write_closed: false,
    readable: Cond(),
  }
  (
    { state, ctrl: BinaryReaderController(), },
    { state, ctrl: BinaryWriterController(), },
  )
}

///|
fn TestPipeRead::close(self : TestPipeRead) -> Unit {
  self.state.read_closed = true
  self.state.readable.broadcast()
}

///|
fn TestPipeWrite::close(self : TestPipeWrite) -> Unit {
  self.state.write_closed = true
  self.state.readable.broadcast()
}

///|
impl @async/io.BinaryReader for TestPipeRead

///|
impl @async/io.BinaryReaderImpl for TestPipeRead with fn name(_self) {
  "TestPipeRead"
}

///|
impl @async/io.BinaryReaderImpl for TestPipeRead with fn get_controller(self) {
  self.ctrl
}

///|
impl @async/io.BinaryReaderImpl for TestPipeRead with fn raw_read_impl(
  self,
  dst,
  offset~,
  max_len~,
) {
  while self.state.buf.is_empty() {
    if self.state.write_closed || self.state.read_closed {
      return 0
    }
    self.state.readable.wait()
  }
  let n = max_len.min(self.state.buf.length())
  for i in 0..<n {
    guard self.state.buf.pop_front() is Some(byte) else { return i }
    dst[offset + i] = byte
  }
  n
}

///|
impl @async/io.BinaryWriter for TestPipeWrite

///|
impl @async/io.BinaryWriterImpl for TestPipeWrite with fn name(_self) {
  "TestPipeWrite"
}

///|
impl @async/io.BinaryWriterImpl for TestPipeWrite with fn get_controller(self) {
  self.ctrl
}

///|
impl @async/io.BinaryWriterImpl for TestPipeWrite with fn raw_write_impl(
  self,
  buf,
  offset~,
  len~,
) {
  if self.state.read_closed || self.state.write_closed {
    raise TestPipeClosed
  }
  for i in 0..<len {
    self.state.buf.push_back(buf[offset + i])
  }
  self.state.readable.broadcast()
  len
}

///|
impl @async/io.BinaryWriterImpl for TestPipeWrite with fn flush_partial_data(
  self,
) {
  ignore(self)
}

///|
/// A `Connection` whose peer is a pair of pipes we drive by hand.
async fn with_fake_sidecar(
  f : async (@sidecar.Connection, TestPipeWrite, TestPipeRead) -> Unit,
) -> Unit {
  let (events_read, events_write) = test_pipe()
  let (commands_read, commands_write) = test_pipe()
  defer {
    events_read.close()
    events_write.close()
    commands_read.close()
    commands_write.close()
  }
  let conn = @sidecar.Connection::new(events_read, commands_write)
  f(conn, events_write, commands_read)
}

///|
async test "frames round trip" {
  with_fake_sidecar((conn, events, commands) => {
    @async/io.BinaryWriter::write(
      events, b"\x80\x08\x00\x00\x00\x01\x00\x00\x00\x18\x00\x50\x00",
    )
    debug_inspect(
      conn.read_frame(),
      content="Some(Hello(version=1, rows=24, cols=80))",
    )
    // A record is exactly one 20-byte INPUT_RECORD.
    let record = Bytes::make(20, b'r')
    @async/io.BinaryWriter::write(events, b"\x84\x14\x00\x00\x00" + record)
    assert_true(conn.read_frame() is Some(Record(r)) && r == record)
    @async/io.BinaryWriter::write(events, b"\x81\x03\x00\x00\x00abc")
    assert_true(conn.read_frame() is Some(Input(b"abc")))
    @async/io.BinaryWriter::write(
      events, b"\x82\x04\x00\x00\x00\x1f\x00\x65\x00",
    )
    debug_inspect(conn.read_frame(), content="Some(Resize(rows=31, cols=101))")
    @async/io.BinaryWriter::write(events, b"\x83\x05\x00\x00\x00oops!")
    debug_inspect(conn.read_frame(), content="Some(Error(\"oops!\"))")
    conn.set_raw(true)
    conn.write(b"hi")
    assert_eq(
      @async/io.BinaryReader::read_exactly(commands, 13),
      b"\x01\x01\x00\x00\x00\x01\x02\x02\x00\x00\x00hi",
    )
  })
}

///|
/// A read cancelled between the header and the payload must not lose the
/// header: the decoder's escape timeout and the query timeouts do exactly
/// this.
async test "frame split by a cancelled read survives" {
  with_fake_sidecar((conn, events, _) => {
    @async/io.BinaryWriter::write(events, b"\x81\x03\x00\x00\x00a")
    assert_true(@async.with_timeout_opt(50, () => conn.read_frame()) is None)
    @async/io.BinaryWriter::write(events, b"bc")
    assert_true(conn.read_frame() is Some(Input(b"abc")))
    @async/io.BinaryWriter::write(events, b"\x82\x04\x00\x00\x00\x18\x00")
    assert_true(@async.with_timeout_opt(50, () => conn.read_frame()) is None)
    @async/io.BinaryWriter::write(events, b"\x50\x00")
    debug_inspect(conn.read_frame(), content="Some(Resize(rows=24, cols=80))")
  })
}

///|
async test "large writes are split into frames the sidecar accepts" {
  with_fake_sidecar((conn, _, commands) => {
    let data = Bytes::make(@sidecar.MAX_WRITE * 2 + 1, b'x')
    @async.with_task_group(group => {
      group.spawn_bg(() => conn.write(data))
      for expected in [@sidecar.MAX_WRITE, @sidecar.MAX_WRITE, 1] {
        let header = @async/io.BinaryReader::read_exactly(commands, 5)
        guard header is [b'\x02', u32le(len)] else { fail("bad frame header") }
        assert_eq(len.reinterpret_as_int(), expected)
        assert_eq(
          @async/io.BinaryReader::read_exactly(commands, expected).length(),
          expected,
        )
      }
    })
  })
}

///|
async test "eof and truncated frames" {
  with_fake_sidecar((conn, events, _) => {
    @async/io.BinaryWriter::write(events, b"\x81\x05\x00\x00\x00ab")
    events.close()
    debug_inspect(expect_sidecar_error(conn), content="UnexpectedEof")
  })
  with_fake_sidecar((conn, events, _) => {
    events.close()
    assert_true(conn.read_frame() is None)
  })
}

///|
async test "unknown tag is rejected" {
  with_fake_sidecar((conn, events, _) => {
    @async/io.BinaryWriter::write(events, b"\x7f\x00\x00\x00\x00")
    debug_inspect(expect_sidecar_error(conn), content="UnknownTag(127)")
  })
}

///|
async test "oversized frame is rejected" {
  with_fake_sidecar((conn, events, _) => {
    @async/io.BinaryWriter::write(events, b"\x81\x01\x00\x10\x00")
    debug_inspect(expect_sidecar_error(conn), content="FrameTooLarge(1048577)")
  })
}

///|
/// Once a send fails the sidecar may be waiting for the rest of a frame, so
/// the connection refuses to send anything else.
async test "a failed send poisons the connection" {
  with_fake_sidecar((conn, _, commands) => {
    commands.close()
    try conn.set_raw(true) catch {
      @sidecar.SidecarError::_ => fail("the first failure is the pipe error")
      _ => ()
    } noraise {
      _ => fail("expected the send to fail without a reader")
    }
    try conn.set_raw(false) catch {
      @sidecar.ConnectionBroken => ()
      error => fail("expected ConnectionBroken, got \{Repr(error)}")
    } noraise {
      _ => fail("expected the connection to be poisoned")
    }
  })
}

///|
async test "fixed-size frames must have their exact size" {
  with_fake_sidecar((conn, events, _) => {
    @async/io.BinaryWriter::write(events, b"\x84\x02\x00\x00\x00ab")
    debug_inspect(expect_sidecar_error(conn), content="MalformedFrame(tag=132)")
  })
  with_fake_sidecar((conn, events, _) => {
    @async/io.BinaryWriter::write(
      events, b"\x82\x05\x00\x00\x00\x18\x00\x50\x00\x00",
    )
    debug_inspect(expect_sidecar_error(conn), content="MalformedFrame(tag=130)")
  })
  with_fake_sidecar((conn, events, _) => {
    @async/io.BinaryWriter::write(
      events, b"\x80\x09\x00\x00\x00\x01\x00\x00\x00\x18\x00\x50\x00\x07",
    )
    debug_inspect(expect_sidecar_error(conn), content="MalformedFrame(tag=128)")
  })
}

///|
async fn expect_sidecar_error(
  conn : @sidecar.Connection,
) -> @sidecar.SidecarError {
  try conn.read_frame() catch {
    @sidecar.SidecarError::_ as error => error
    e => raise e
  } noraise {
    frame => fail("expected a sidecar error, got \{Repr(frame)}")
  }
}
