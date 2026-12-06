///|
#derive(Eq, Debug)
pub struct Span {
  start : Int64
  end : Int64
}

///|
pub fn Span::Span(start~ : Int64, end~ : Int64) -> Span {
  { start, end, }
}

///|
struct Content {
  offsets : @deque.Deque[Int64]
  mut anchor : Int32
  mut window : Int32
  mut lineno : Int64?
}

///|
pub fn Content::Content(
  offset~ : Int64,
  window~ : Int32,
  lineno? : Int64,
) -> Content {
  let window = window.max(0)
  let lineno = if offset is 0L { Some(0L) } else { lineno }
  { offsets: @deque.Deque([offset]), anchor: 0, window, lineno, }
}

///|
pub fn Content::set_window(self : Content, window : Int32) -> Unit {
  self.window = window.max(0)
}

///|
pub fn Content::window(self : Content) -> Int32 {
  self.window
}

///|
pub fn Content::push_back(self : Content, offset : Int64) -> Unit {
  guard! offset > self.end()
  self.offsets.push_back(offset)
}

///|
pub fn Content::push_front(self : Content, offset : Int64) -> Unit {
  guard! offset < self.start()
  self.offsets.push_front(offset)
  if offset is 0 {
    self.lineno = Some(0L)
  } else if self.lineno is Some(lineno) {
    self.lineno = Some(lineno - 1L)
  }
  self.anchor += 1
}

///|
pub fn Content::after_window(self : Content) -> Int32 {
  self.offsets.length() - self.anchor - self.window - 1
}

///|
pub fn Content::before_window(self : Content) -> Int32 {
  self.anchor
}

///|
pub fn Content::move_window(self : Content, by : Int32) -> Unit {
  let new_anchor = (self.anchor + by).clamp(
    min=0,
    max=self.offsets.length() - 1,
  )
  self.anchor = new_anchor
}

///|
pub fn Content::get_row(self : Content, row : Int32) -> Span? {
  guard row >= 0 && row < self.window else { None }
  let index = self.anchor + row
  guard self.offsets.get(index) is Some(start) &&
    self.offsets.get(index + 1) is Some(end) else {
    None
  }
  Some({ start, end, })
}

///|
pub fn Content::get_window(self : Content) -> Span {
  let start = self.offsets[self.anchor]
  let end_index = (self.anchor + self.window).min(self.offsets.length() - 1)
  let end = self.offsets[end_index]
  { start, end, }
}

///|
pub fn Content::shrink_front(self : Content, n : Int32) -> Unit {
  let n = n.max(0)
  while self.before_window() > n && self.offsets.pop_front() is Some(_) {
    self.anchor -= 1
    if self.lineno is Some(lineno) {
      self.lineno = Some(lineno + 1L)
    }
  }
}

///|
pub fn Content::shrink_back(self : Content, n : Int32) -> Unit {
  let n = n.max(0)
  while self.after_window() > n && self.offsets.pop_back() is Some(_) {
    continue
  }
}

///|
pub fn Content::reset(self : Content, offset : Int64, lineno? : Int64) -> Unit {
  self.offsets.clear()
  self.offsets.push_back(offset)
  self.anchor = 0
  self.lineno = if offset is 0L { Some(0L) } else { lineno }
}

///|
pub fn Content::start(self : Content) -> Int64 {
  guard! self.offsets.front() is Some(start)
  start
}

///|
pub fn Content::end(self : Content) -> Int64 {
  guard! self.offsets.back() is Some(end)
  end
}

///|
pub fn Content::start_line(self : Content) -> Int64? {
  self.lineno
}

///|
pub fn Content::end_line(self : Content) -> Int64? {
  if self.lineno is Some(lineno) {
    Some(lineno + (self.offsets.length() - 1).to_int64())
  } else {
    None
  }
}
