///|
const BufferSize : Int32 = 8192

///|
const CheckpointStride : Int64 = 4096L

///|
priv struct Pager {
  tty : @tty.Tty
  file : @fs.File
  content : @content.Content
  buffer : FixedArray[Byte]
  mut column : Int32
  mut window_size : @tty.WindowSize
  checkpoints : Array[Int64]
}

///|
fn Pager::record_checkpoint(
  self : Pager,
  line~ : Int64,
  offset~ : Int64,
) -> Unit {
  if self.checkpoints.length().to_int64() * CheckpointStride == line {
    self.checkpoints.push(offset)
  }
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
    column: 0,
    window_size,
    checkpoints: [0L],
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
        if self.content.end_line() is Some(end_line) {
          self.record_checkpoint(line=end_line, offset~)
        }
      }
      break
    }
    for i in 0..<n {
      if self.buffer[i] is b'\n' {
        self.content.push_back(offset + i.to_int64() + 1L)
        if self.content.end_line() is Some(end_line) {
          self.record_checkpoint(
            line=end_line,
            offset=offset + i.to_int64() + 1L,
          )
        }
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
fn Pager::move_left(self : Pager, by : Int32) -> Unit {
  self.column = (self.column - by).max(0)
}

///|
fn Pager::move_right(self : Pager, by : Int32) -> Unit {
  self.column += by
}

///|
async fn Pager::read_window_bytes(
  self : Pager,
  window_span : @content.Span,
) -> BytesView {
  let buffer = FixedArray::make(
    (window_span.end - window_span.start).to_int(),
    b'\x00',
  )
  let n = self.file.read_into_full(window_span.start, buffer.mut_view())
  buffer.unsafe_reinterpret_as_bytes().exact_view(end=n)
}

///|
fn display_width(text : StringView) -> Int32 {
  let len = text.length()
  let mut ascii_width = 0
  let mut ascii_only = true
  for i in 0..<len {
    let unit = text[i].to_int()
    if unit >= 0x20 && unit < 0x7f {
      ascii_width += 1
    } else if unit == '\t'.to_int() {
      ascii_width += 4
    } else if unit == '\r'.to_int() || unit == '\n'.to_int() {
      continue
    } else {
      ascii_only = false
      break
    }
  }
  if ascii_only {
    return ascii_width
  }
  let mut width = 0
  for g in @segmentation.graphemes(text) {
    width += match g {
      "\t" => 4
      "\r" | "\n" | "\r\n" => 0
      g => @width.grapheme_width(g)
    }
  }
  width
}

///|
fn Pager::goto_line_start(self : Pager) -> Unit {
  self.column = 0
}

///|
async fn Pager::goto_line_end(self : Pager) -> Unit {
  let window_span = self.content.get_window()
  let window_content = self.read_window_bytes(window_span)
  let mut max_width = 0
  for row in 0..<self.content.window() {
    if self.content.get_row(row) is Some(row_span) {
      let start = (row_span.start - window_span.start).to_int()
      let end = (row_span.end - window_span.start).to_int()
      let row_text = @utf8.decode_lossy(window_content[start:end])
      max_width = max_width.max(display_width(row_text))
    }
  }
  self.column = (max_width - self.window_size.cols).max(0)
}

///|
async fn Pager::redraw(self : Pager) -> Unit {
  let commands : Array[@tty.Command] = [BeginSynchronizedUpdate]
  let window_span = self.content.get_window()
  let window_content = self.read_window_bytes(window_span)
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
      let l = self.column
      let r = self.column + self.window_size.cols
      let mut c = 0
      let sb = StringBuilder()
      for g in @segmentation.graphemes(row_text) {
        let g = match g {
          "\t" => "    "[:]
          "\r" | "\n" | "\r\n" => ""
          g => g
        }
        let gw = @width.grapheme_width(g)
        let nc = c + gw
        if nc > r {
          break
        }
        if nc > l {
          if c < l {
            sb.write_string(String::make(nc - l, ' '))
          } else {
            sb.write_stringview(g)
          }
        }
        c = nc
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
fn Pager::goto_offset(self : Pager, offset : Int64) -> Unit {
  self.content.reset(offset)
}

///|
async fn Pager::goto_line(self : Pager, target : Int64) -> Unit {
  let target = target.max(0L)
  if self.content.start_line() is Some(start_line) &&
    self.content.end_line() is Some(end_line) &&
    target >= start_line &&
    target < end_line {
    let delta = (target - start_line).to_int() - self.content.before_window()
    self.content.move_window(delta)
    self.read_next(0) |> ignore()
    return
  }
  let ci = (target / CheckpointStride)
    .to_int()
    .min(self.checkpoints.length() - 1)
  let mut line = ci.to_int64() * CheckpointStride
  let mut offset = self.checkpoints[ci]
  outer~: while line < target {
    let n = self.file.at(offset).read_into(self.buffer.mut_view())
    if n == 0 {
      self.goto_bottom()
      return
    }
    for i in 0..<n {
      if self.buffer[i] is b'\n' {
        line += 1L
        let no = offset + i.to_int64() + 1L
        self.record_checkpoint(line~, offset=no)
        if line == target {
          offset = no
          break outer~
        }
      }
    }
    offset += n.to_int64()
  }
  self.content.reset(offset, lineno=target)
  self.read_next(0) |> ignore
  if self.content.get_row(0) is None {
    self.goto_bottom()
  }
}

///|
async fn Pager::goto_bottom(self : Pager) -> Unit {
  self.goto_offset(self.file.size())
  self.move_up(self.content.window())
}

///|
async fn Pager::goto_top(self : Pager) -> Unit {
  self.goto_offset(0L)
  self.read_next(0) |> ignore
}
