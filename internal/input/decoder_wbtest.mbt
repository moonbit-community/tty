///|
test "ensure capacity handles zero sized buffer" {
  let events = EventReader::{
    data: FixedArray::make(0, b'\x00'),
    head: 0,
    read: 0,
    tail: 0,
    pending_eof: false,
  }
  events.ensure_capacity(1)
  @debug.assert_eq(events.data.length(), EventReaderInitialBufferCapacity)
}

///|
test "commit advances head without shifting and ensure_capacity compacts in place" {
  let events = EventReader::{
    data: FixedArray::from_array([b'a', b'b', b'\x1b', b'[']),
    head: 0,
    read: 1,
    tail: 4,
    pending_eof: false,
  }
  events.commit()
  @debug.assert_eq(events.head, 1)
  @debug.assert_eq(events.read, 1)
  @debug.assert_eq(events.tail, 4)
  // Consume 'b'
  events.read = 2
  events.commit()
  @debug.assert_eq(events.head, 2)
  // Start reading ESC '[' then compact before filling the next byte
  events.read = 4
  events.ensure_capacity(1)
  @debug.assert_eq(events.data.length(), 4)
  @debug.assert_eq(events.head, 0)
  @debug.assert_eq(events.read, 2)
  @debug.assert_eq(events.tail, 2)
  @debug.assert_eq(events.view(), b"\x1b["[:])
  // Rollback after compaction rewinds to head (0), preserving ESC '['
  events.rollback()
  @debug.assert_eq(events.read, 0)
  @debug.assert_eq(events.tail, 2)
}

///|
test "commit shrinks oversized buffer when fully drained" {
  let events = EventReader::{
    data: FixedArray::make(256, b'x'),
    head: 0,
    read: 256,
    tail: 256,
    pending_eof: false,
  }
  events.commit()
  @debug.assert_eq(events.data.length(), EventReaderInitialBufferCapacity)
  @debug.assert_eq(events.head, 0)
  @debug.assert_eq(events.read, 0)
  @debug.assert_eq(events.tail, 0)
}

///|
test "parse csi rejects malformed private input" {
  @debug.assert_eq(parse_csi([]), Input(Unknown(b"")))
}

///|
test "text event preserves multi character text" {
  @debug.assert_eq(text_event("ab"), Key(KeyEvent(Text, text="ab")))
}
