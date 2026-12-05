///|
priv struct Pager {
  tty : @tty.Tty
  file : @fs.File
  content : @content.Content
  prev : @buffer.Backward
  next : @buffer.Forward
  mut window_size : @tty.WindowSize
}

///|
async fn Pager::open(path : StringView) -> Pager {
  let file = @fs.open(path, mode=ReadOnly)
  errdefer file.close()
  let tty = @tty.Tty::open()
  errdefer tty.close()
  let window_size = tty.window_size()
  {
    tty,
    file,
    content: Content(window_size.rows - 1),
    prev: Backward(),
    next: Forward(),
    window_size,
  }
}

///|
async fn Pager::close(self : Pager) -> Unit nocancel {
  self.tty.close()
  self.file.close()
}

///|
fn Pager::push_front(self : Pager, b : Bytes) -> Unit {
  guard b.rev_find(b"\n") is Some(tail) else { self.prev.push(b) }
  let part = b.exact_view(start=tail + 1)
  if !self.prev.is_empty() {
    self.prev.push(part)
    self.content.push_front_line(self.prev.pop())
  }
  for tail = tail
      b.exact_view(end=tail).rev_find(b"\n") is Some(head)
      tail = head {
    self.content.push_front_line(
      self.prev.push_pop(b.exact_view(start=head + 1, end=tail + 1)),
    )
  } nobreak {
    self.prev.push(b.exact_view(end=tail + 1))
  }
}

///|
fn Pager::push_back(self : Pager, block : Bytes) -> Unit {
  guard block.find(b"\n") is Some(head) else { self.next.push(block) }
  let part = block.exact_view(end=head + 1)
  if !self.next.is_empty() {
    self.next.push(part)
    self.content.push_back_line(self.next.pop())
  } else {
    self.content.push_back_line(self.next.push_pop(part))
  }
  for rest = block.exact_view(start=head + 1)
      rest.find(b"\n") is Some(tail)
      rest = rest.exact_view(start=tail + 1) {
    self.content.push_back_line(
      self.next.push_pop(rest.exact_view(end=tail + 1)),
    )
  } nobreak {
    self.next.push(rest)
  }
}

///|
const BufferSize : Int32 = 8192

///|
async fn Pager::read_next(self : Pager, by : Int32) -> Int32 {
  let buffer = FixedArray::make(BufferSize, b'\x00')
  while self.content.after_window() < by {
    let n = self.file.at(self.next.offset()).read_into(buffer.mut_view())
    guard n > 0 else {
      if !self.next.is_empty() {
        self.content.push_back_line(self.next.pop())
      }
      break
    }
    let block = buffer
      .unsafe_reinterpret_as_bytes()
      .exact_view(end=n)
      .to_owned()
    self.push_back(block)
  }
  // If the file have fewer lines than screen, returns 0
  self.content.after_window().max(0)
}

///|
async fn Pager::read_prev(self : Pager, by : Int32) -> Int32 {
  while self.content.before_window() < by {
    let prev_offset = self.prev.offset()
    if prev_offset is 0 {
      if !self.prev.is_empty() {
        self.content.push_front_line(self.prev.pop())
      }
      break
    }
    let block_size = prev_offset.min(BufferSize.to_int64())
    let prev_offset = prev_offset - block_size
    let block = self.file.at(prev_offset).read_exactly(block_size.to_int())
    self.push_front(block)
  }
  self.content.before_window()
}

///|
async fn Pager::move_down(self : Pager, by : Int32) -> Unit {
  self.content.move_window(self.read_next(by).min(by))
}

///|
async fn Pager::move_up(self : Pager, by : Int32) -> Unit {
  self.content.move_window(-self.read_prev(by).min(by))
}

///|
async fn Pager::refill(self : Pager) -> Unit {
  self.read_next(0) |> ignore
}

///|
async fn Pager::redraw(self : Pager) -> Unit {
  let commands : Array[@tty.Command] = [BeginSynchronizedUpdate]
  for row in 0..<self.content.window() {
    commands.push(SetCursorPosition(row=row + 1, col=1))
    commands.push(EraseLineAll)
    if self.content.get_text(row) is Some(line) {
      let mut w = 0
      let sb = StringBuilder()
      for g in @segmentation.graphemes(line) {
        let g = match g {
          "\t" => "    "[:]
          "\r" | "\n" | "\r\n" => ""
          g => g
        }
        let gw = @width.grapheme_width(g)
        if w + gw > self.window_size.cols {
          break
        }
        w += gw
        sb.write_stringview(g)
      }
      commands.push(Print(sb.to_string()))
    }
  }
  commands.push(SetCursorPosition(row=self.content.window() + 1, col=1))
  commands.push(EraseLineAll)
  commands.push(Print(":"))
  commands.push(EndSynchronizedUpdate)
  self.tty.execute(commands)
}

///|
fn Pager::set_window_size(self : Pager, size : @tty.WindowSize) -> Unit {
  self.window_size = size
  self.content.set_window(size.rows - 1)
}

///|
fn Pager::shrink(self : Pager) -> Unit {
  let n = self.window_size.rows / 2
  let head = self.content.shrink_front(n)
  self.prev.reset(head)
  let tail = self.content.shrink_back(n)
  self.next.reset(tail)
}
