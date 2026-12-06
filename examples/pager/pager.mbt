///|
const BufferSize : Int32 = 8192

///|
priv struct Pager {
  tty : @tty.Tty
  file : @fs.File
  content : @content.Content
  buffer : FixedArray[Byte]
  mut window_size : @tty.WindowSize
}

///|
async fn @fs.File::read_into_full(
  self : @fs.File,
  offset : Int64,
  buffer : MutArrayView[Byte],
) -> Int32 {
  let file_view = self.at(offset)
  for total = 0; total < buffer.length(); {
    let n = file_view.read_into(buffer.mut_view(start=total))
    if n == 0 {
      break total
    } else {
      continue total + n
    }
  } nobreak {
    total
  }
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
    content: @content.Content(window=window_size.rows - 1, offset=0L),
    buffer: FixedArray::make(BufferSize, b'\x00'),
    window_size,
  }
}

///|
async fn Pager::close(self : Pager) -> Unit nocancel {
  self.tty.close()
  self.file.close()
}

///|
async fn Pager::read_next(self : Pager, by : Int32) -> Int32 {
  let mut offset = self.content.end()
  while self.content.after_window() < by {
    let n = self.file.at(offset).read_into(self.buffer.mut_view())
    if n == 0 {
      if offset > self.content.end() {
        self.content.push_back(offset)
      }
      break
    }
    for i in 0..<n {
      if self.buffer[i] is b'\n' {
        self.content.push_back(offset + i.to_int64() + 1L)
      }
    }
    offset += n.to_int64()
  }
  self.content.after_window().max(0)
}

///|
async fn Pager::read_prev(self : Pager, by : Int32) -> Int32 {
  let mut offset = self.content.start() - 1L
  while self.content.before_window() < by && self.content.start() > 0L {
    if offset == 0L {
      self.content.push_front(0L)
      break
    }
    let chunk_length = offset.min(BufferSize.to_int64())
    let chunk_start = offset - chunk_length
    let n = self.file.read_into_full(
      chunk_start,
      self.buffer.mut_view(end=chunk_length.to_int()),
    )
    for i in n>..0 {
      if self.buffer[i] is b'\n' {
        self.content.push_front(chunk_start + i.to_int64() + 1L)
      }
    }
    offset = chunk_start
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
async fn Pager::redraw(self : Pager) -> Unit {
  let commands : Array[@tty.Command] = [BeginSynchronizedUpdate]
  let window_span = self.content.get_window()
  let buffer = FixedArray::make(
    (window_span.end - window_span.start).to_int(),
    b'\x00',
  )
  let n = self.file.read_into_full(window_span.start, buffer.mut_view())
  let window_content = buffer.unsafe_reinterpret_as_bytes().exact_view(end=n)
  for row in 0..<self.content.window() {
    // Cursor position is 1-based.
    commands.push(SetCursorPosition(row=row + 1, col=1))
    commands.push(EraseLineAll)
    if self.content.get_row(row) is Some(row_span) {
      let row_text = {
        let start = (row_span.start - window_span.start).to_int()
        let end = (row_span.end - window_span.start).to_int()
        @utf8.decode_lossy(window_content[start:end])
      }
      let mut w = 0
      let sb = StringBuilder()
      for g in @segmentation.graphemes(row_text) {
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
  if self.content.after_window() <= 0 && self.content.end() >= self.file.size() {
    commands.push(Print("(END)"))
  } else {
    commands.push(Print(":"))
  }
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
  let n = (self.window_size.rows * 2).max(256)
  self.content.shrink_front(n)
  self.content.shrink_back(n)
}

///|
fn Pager::goto(self : Pager, offset : Int64) -> Unit {
  self.content.reset(offset)
}

///|
async fn Pager::goto_bottom(self : Pager) -> Unit {
  self.goto(self.file.size())
  self.move_up(self.content.window())
}

///|
async fn Pager::goto_top(self : Pager) -> Unit {
  self.goto(0L)
  self.read_next(0) |> ignore
}
