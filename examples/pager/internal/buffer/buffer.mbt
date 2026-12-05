///|
priv struct Buffer {
  chunks : @deque.Deque[BytesView]
  mut head : Int64
  mut tail : Int64
}

///|
fn Buffer::Buffer() -> Buffer {
  { chunks: @deque.Deque([]), head: 0L, tail: 0L, }
}

///|
fn Buffer::push_back(self : Buffer, bytes : BytesView) -> Unit {
  guard !bytes.is_empty() else { return }
  self.chunks.push_back(bytes)
  self.tail += bytes.length().to_int64()
}

///|
fn Buffer::push_front(self : Buffer, bytes : BytesView) -> Unit {
  guard !bytes.is_empty() else { return }
  self.chunks.push_front(bytes)
  self.head -= bytes.length().to_int64()
}

///|
fn Buffer::is_empty(self : Buffer) -> Bool {
  self.chunks.is_empty()
}

///|
fn Buffer::pop(self : Buffer) -> Bytes {
  let length = self.tail - self.head
  let bytes = FixedArray::make(length.to_int(), b'\x00')
  let mut offset = 0
  while self.chunks.pop_front() is Some(chunk) {
    bytes.blit_from_bytesview(offset, chunk)
    offset += chunk.length()
  }
  self.chunks.release_unused(placeholder=empty_bytesview)
  bytes.unsafe_reinterpret_as_bytes()
}

///|
fn Buffer::pop_front(self : Buffer) -> @line.Line {
  let bytes = self.pop()
  let head = self.head
  let tail = self.tail
  let text = @utf8.decode_lossy(bytes)
  self.head = tail
  Line(head~, tail~, text)
}

///|
fn Buffer::pop_back(self : Buffer) -> @line.Line {
  let bytes = self.pop()
  let head = self.head
  let tail = self.tail
  let text = @utf8.decode_lossy(bytes)
  self.tail = head
  Line(head~, tail~, text)
}

///|
let empty_bytesview : BytesView = b""

///|
fn Buffer::reset(self : Buffer, offset : Int64) -> Unit {
  self.head = offset
  self.tail = offset
  self.chunks.clear()
  self.chunks.release_unused(placeholder=empty_bytesview)
}

///|
struct Forward {
  buffer : Buffer
}

///|
pub fn Forward::Forward() -> Forward {
  { buffer: Buffer(), }
}

///|
pub fn Forward::push(self : Forward, bytes : BytesView) -> Unit {
  self.buffer.push_back(bytes)
}

///|
pub fn Forward::pop(self : Forward) -> @line.Line {
  self.buffer.pop_front()
}

///|
pub fn Forward::push_pop(self : Forward, bytes : BytesView) -> @line.Line {
  let tail = self.buffer.tail + bytes.length().to_int64()
  let head = self.buffer.tail
  self.buffer.tail = tail
  self.buffer.head = tail
  let text = @utf8.decode_lossy(bytes)
  Line(head~, tail~, text)
}

///|
pub fn Forward::offset(self : Forward) -> Int64 {
  self.buffer.tail
}

///|
pub fn Forward::is_empty(self : Forward) -> Bool {
  self.buffer.is_empty()
}

///|
pub fn Forward::reset(self : Forward, offset : Int64) -> Unit {
  self.buffer.reset(offset)
}

///|
struct Backward {
  buffer : Buffer
}

///|
pub fn Backward::Backward() -> Backward {
  { buffer: Buffer(), }
}

///|
pub fn Backward::push(self : Backward, bytes : BytesView) -> Unit {
  self.buffer.push_front(bytes)
}

///|
pub fn Backward::pop(self : Backward) -> @line.Line {
  self.buffer.pop_back()
}

///|
pub fn Backward::push_pop(self : Backward, bytes : BytesView) -> @line.Line {
  let head = self.buffer.head - bytes.length().to_int64()
  let tail = self.buffer.head
  self.buffer.head = head
  self.buffer.tail = head
  let text = @utf8.decode_lossy(bytes)
  Line(head~, tail~, text)
}

///|
pub fn Backward::offset(self : Backward) -> Int64 {
  self.buffer.head
}

///|
pub fn Backward::is_empty(self : Backward) -> Bool {
  self.buffer.is_empty()
}

///|
pub fn Backward::reset(self : Backward, offset : Int64) -> Unit {
  self.buffer.reset(offset)
}
