///|
/// Raised out of a byte read when the sidecar reports a window resize
/// instead of input. The size is already updated when this is raised; the
/// read can simply be retried.
#derive(Debug)
pub suberror Resized

///|
/// Failure communicating with or reported by the sidecar process.
#derive(Debug)
pub suberror SidecarError {
  Unavailable(String)
  RemoteError(String)
  UnsupportedVersion(Int32)
  MissingHello
  ConnectionBroken
  UnexpectedEof
  MalformedFrame(tag~ : UInt32)
  UnknownTag(UInt32)
  FrameTooLarge(UInt32)
}

///|
pub impl Show for SidecarError with fn output(self, logger) {
  match self {
    Unavailable(message) => logger.write_string(message)
    RemoteError(message) => logger.write_string("sidecar error: \{message}")
    UnsupportedVersion(version) =>
      logger.write_string("unsupported sidecar protocol version: \{version}")
    MissingHello =>
      logger.write_string("sidecar exited before sending hello frame")
    ConnectionBroken => logger.write_string("sidecar connection broken")
    UnexpectedEof => logger.write_string("unexpected EOF reading sidecar frame")
    MalformedFrame(tag~) =>
      logger.write_string("malformed sidecar frame (tag=\{tag})")
    UnknownTag(tag) => logger.write_string("unknown sidecar frame tag: \{tag}")
    FrameTooLarge(len) =>
      logger.write_string("sidecar frame too large: \{len} bytes")
  }
}

///|
/// A running sidecar process. Reading from it yields the terminal input as VT
/// bytes on every platform: the Windows sidecar's raw console records are
/// encoded into VT input bytes as they arrive. Writing to it writes to the
/// terminal.
struct Sidecar {
  proc : @async/process.OrphanProcess
  conn : Connection
  write_ctrl : @async/io.BinaryWriterController
  // A directory holding the executable, deleted once the process is reaped.
  temp_dir : String?
  mut rows : Int32
  mut cols : Int32
  // Encodes the Windows sidecar's `RECORD` frames into VT input bytes.
  records : @win32.RecordEncoder
  // Input bytes received but not yet handed out by `read_into`.
  mut pending : BytesView
  mut closed : Bool
  mut reaped : Bool
}

///|
/// Start the sidecar executable at `path` with `env` added to its
/// environment, and wait for its hello frame. A `temp_dir` holding the
/// executable is removed by `wait`.
pub async fn spawn(
  path : String,
  env~ : Map[String, String] = Map([]),
  temp_dir~ : String? = None,
) -> Sidecar {
  let proc = @async/process.spawn_orphan(
    path,
    [],
    extra_env=env,
    stdin=FeedFromParent,
    stdout=Collect,
  )
  let conn = Connection::new(proc.stdout, proc.stdin)
  let sidecar = {
    proc,
    conn,
    write_ctrl: BinaryWriterController(),
    temp_dir,
    rows: 0,
    cols: 0,
    records: @win32.RecordEncoder::new(),
    pending: b""[:],
    closed: false,
    reaped: false,
  }
  // From here on the child exists and must be reaped on every exit path.
  errdefer {
    sidecar.close()
    sidecar.wait()
  }
  match conn.read_frame() {
    Some(Hello(version~, rows~, cols~)) => {
      guard version == 1 else { raise UnsupportedVersion(version) }
      sidecar.rows = rows
      sidecar.cols = cols
    }
    Some(Error(message)) => raise RemoteError(message)
    _ => raise MissingHello
  }
  sidecar
}

///|
pub fn Sidecar::pid(self : Sidecar) -> Int32 {
  self.proc.pid
}

///|
/// Last known terminal size as `(rows, cols)`.
pub fn Sidecar::size(self : Sidecar) -> (Int32, Int32) {
  (self.rows, self.cols)
}

///|
/// Next frame from the sidecar with the size bookkeeping applied, `None`
/// once it has exited. Not to be mixed with `read_into`.
pub async fn Sidecar::read_frame(self : Sidecar) -> Frame? {
  let frame = self.conn.read_frame()
  if frame is Some(Resize(rows~, cols~)) {
    self.rows = rows
    self.cols = cols
  }
  frame
}

///|
pub async fn Sidecar::set_raw(self : Sidecar, on : Bool) -> Unit {
  self.conn.set_raw(on)
}

///|
/// Close the command pipe. The sidecar restores the terminal and exits when
/// its command pipe closes. Safe to call more than once.
pub fn Sidecar::close(self : Sidecar) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  // Only the command pipe: its EOF tells the sidecar to finish. The event
  // pipe stays open until `wait` has drained it, or the sidecar would hit
  // EPIPE on its queued events and exit before running the last commands.
  self.proc.stdin.close()
}

///|
/// Reap the sidecar process after `close` and remove its temporary
/// directory. Safe to call more than once. Reaping is not cancellable: a
/// cancelled first call would leave a zombie.
pub async fn Sidecar::wait(self : Sidecar) -> Unit nocancel {
  if self.reaped {
    return
  }
  @async.protect_from_cancel(() => {
    self.close()
    self.drain_events()
    self.proc.stdout.close()
    defer self.proc.close()
    ignore(self.proc.wait())
    self.reaped = true
    if self.temp_dir is Some(dir) {
      remove_temp_dir(dir)
    }
  })
}

///|
/// How often `remove_temp_dir` tries on Windows, and how long it sleeps
/// between tries.
const WINDOWS_RMDIR_ATTEMPTS : Int32 = 10

///|
const WINDOWS_RMDIR_RETRY_MS : Int32 = 50

///|
/// Remove the directory that held the sidecar executable. On Windows the
/// image stays locked until the process has fully terminated, which can be
/// shortly after its pipe closed, so the removal is retried there. A
/// directory that still cannot be removed is left behind.
async fn remove_temp_dir(dir : String) -> Unit {
  let attempts = if @async.platform is Windows {
    WINDOWS_RMDIR_ATTEMPTS
  } else {
    1
  }
  for attempt in 1..<=attempts {
    try @async/fs.remove(dir, recursive=true, allow_missing=true) catch {
      _ if attempt < attempts => @async.sleep(WINDOWS_RMDIR_RETRY_MS)
      _ => ()
    } noraise {
      _ => return
    }
  }
}

///|
/// Read and discard events until the sidecar closes its end, which it does
/// once it has run every command sent before `close`.
async fn Sidecar::drain_events(self : Sidecar) -> Unit {
  ignore(self.proc.stdout.drop_all() catch { _ => 0L })
}

///|
/// Read up to `dst.length()` decoded VT input bytes into `dst`, returning the
/// number of bytes written (`0` on EOF). Raises `Resized` if a resize frame
/// arrives before input. Not to be mixed with `read_frame`.
pub async fn Sidecar::read_into(
  self : Sidecar,
  dst : MutArrayView[Byte],
) -> Int32 {
  guard dst.length() > 0 else { return 0 }
  while self.pending.length() == 0 {
    guard self.read_frame() is Some(frame) else { return 0 }
    match frame {
      Input(bytes) => self.pending = bytes[:]
      // A record that encodes to nothing, such as a key release, leaves
      // `pending` empty and the loop reads the next frame.
      Record(record) => self.pending = self.records.encode(record)[:]
      Resize(..) => raise Resized
      Error(message) => raise RemoteError(message)
      Hello(..) => ()
    }
  }
  let n = dst.length().min(self.pending.length())
  for i in 0..<n {
    dst[i] = self.pending[i]
  }
  self.pending = self.pending[n:]
  n
}

///|
pub impl @async/io.BinaryWriter for Sidecar

///|
impl @async/io.BinaryWriterImpl for Sidecar with fn name(_self) {
  "@sidecar.Sidecar"
}

///|
impl @async/io.BinaryWriterImpl for Sidecar with fn get_controller(self) {
  self.write_ctrl
}

///|
impl @async/io.BinaryWriterImpl for Sidecar with fn raw_write_impl(
  self,
  buf,
  offset~,
  len~,
) {
  // One frame per call; the default `write` loops over the rest.
  let len = len.min(MAX_WRITE)
  self.conn.write(buf[offset:offset + len])
  len
}

///|
impl @async/io.BinaryWriterImpl for Sidecar with fn flush_partial_data(self) {
  ignore(self)
}

///|
pub extend Sidecar with @async/io.BinaryWriter::{write, write_reader}
