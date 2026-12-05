///|
struct Content {
  lines : @deque.Deque[@line.Line]
  mut head : Int64
  mut tail : Int64
  mut anchor : Int32
  mut window : Int32
}

///|
pub fn Content::Content(window : Int32) -> Content {
  { lines: @deque.Deque([]), head: 0L, tail: 0L, anchor: 0, window, }
}

///|
pub fn Content::set_window(self : Content, window : Int32) -> Unit {
  self.window = window
}

///|
pub fn Content::window(self : Content) -> Int32 {
  self.window
}

///|
pub fn Content::push_back_line(self : Content, line : @line.Line) -> Unit {
  guard self.tail == line.head else {
    abort(
      "Content::push_back_line: gaps between [\{self.head}, \{self.tail}) and [\{line.head}, \{line.tail})",
    )
  }
  self.lines.push_back(line)
  self.tail = line.tail
}

///|
pub fn Content::push_front_line(self : Content, line : @line.Line) -> Unit {
  guard line.tail == self.head else {
    abort(
      "Content::push_back_line: gaps between [\{line.head}, \{line.tail}) and [\{self.head}, \{self.tail})",
    )
  }
  self.lines.push_front(line)
  self.head = line.head
  self.anchor += 1
}

///|
pub fn Content::after_window(self : Content) -> Int32 {
  self.lines.length() - self.anchor - self.window
}

///|
pub fn Content::before_window(self : Content) -> Int32 {
  self.anchor
}

///|
pub fn Content::move_window(self : Content, by : Int32) -> Unit {
  self.anchor += by
}

///|
pub fn Content::get_text(self : Content, i : Int32) -> String? {
  guard self.lines.get(self.anchor + i) is Some(line) else { None }
  Some(line.text)
}

///|
pub fn Content::shrink_front(self : Content, n : Int32) -> Int64 {
  while self.before_window() > n && self.lines.pop_front() is Some(line) {
    self.head = line.tail
    self.anchor -= 1
  }
  self.head
}

///|
pub fn Content::shrink_back(self : Content, n : Int32) -> Int64 {
  while self.after_window() > n && self.lines.pop_back() is Some(line) {
    self.tail = line.head
  }
  self.tail
}
