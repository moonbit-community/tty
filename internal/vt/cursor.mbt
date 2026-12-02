///|
/// Cursor Up (CUU), ECMA-48.
pub fn write_cursor_up(buf : @buffer.Buffer, n : Int32) -> Unit {
  if n <= 1 {
    buf.write_bytesview(b"\x1b[A")
  } else {
    write_csi1(buf, n, b'A')
  }
}

///|
/// Cursor Up (CUU), ECMA-48.
pub fn cursor_up(n : Int32) -> Bytes {
  if n <= 1 {
    b"\x1b[A"
  } else {
    csi1(n, b'A')
  }
}

///|
/// Hide cursor, DEC private mode 25.
pub let hide_cursor : Bytes = b"\x1b[?25l"

///|
/// Show cursor, DEC private mode 25.
pub let show_cursor : Bytes = b"\x1b[?25h"

///|
/// Save Cursor (DECSC), DEC VT100.
pub let save_cursor : Bytes = b"\x1b7"

///|
/// Restore Cursor (DECRC), DEC VT100.
pub let restore_cursor : Bytes = b"\x1b8"

///|
/// Default cursor style (DECSCUSR 0), DEC VT520 / xterm.
pub let cursor_style_default : Bytes = b"\x1b[0 q"

///|
/// Blinking block cursor style (DECSCUSR 1), DEC VT520 / xterm.
pub let cursor_style_blinking_block : Bytes = b"\x1b[1 q"

///|
/// Steady block cursor style (DECSCUSR 2), DEC VT520 / xterm.
pub let cursor_style_steady_block : Bytes = b"\x1b[2 q"

///|
/// Blinking underline cursor style (DECSCUSR 3), DEC VT520 / xterm.
pub let cursor_style_blinking_underline : Bytes = b"\x1b[3 q"

///|
/// Steady underline cursor style (DECSCUSR 4), DEC VT520 / xterm.
pub let cursor_style_steady_underline : Bytes = b"\x1b[4 q"

///|
/// Blinking bar cursor style (DECSCUSR 5), xterm extension.
pub let cursor_style_blinking_bar : Bytes = b"\x1b[5 q"

///|
/// Steady bar cursor style (DECSCUSR 6), xterm extension.
pub let cursor_style_steady_bar : Bytes = b"\x1b[6 q"

///|
/// Cursor Down (CUD), ECMA-48.
pub fn write_cursor_down(buf : @buffer.Buffer, n : Int32) -> Unit {
  if n <= 1 {
    buf.write_bytesview(b"\x1b[B")
  } else {
    write_csi1(buf, n, b'B')
  }
}

///|
/// Cursor Forward (CUF), ECMA-48.
pub fn write_cursor_forward(buf : @buffer.Buffer, n : Int32) -> Unit {
  if n <= 1 {
    buf.write_bytesview(b"\x1b[C")
  } else {
    write_csi1(buf, n, b'C')
  }
}

///|
/// Cursor Forward (CUF), ECMA-48.
pub fn cursor_forward(n : Int32) -> Bytes {
  if n <= 1 {
    b"\x1b[C"
  } else {
    csi1(n, b'C')
  }
}

///|
/// Cursor Backward (CUB), ECMA-48.
pub fn write_cursor_back(buf : @buffer.Buffer, n : Int32) -> Unit {
  if n <= 1 {
    buf.write_bytesview(b"\x1b[D")
  } else {
    write_csi1(buf, n, b'D')
  }
}

///|
/// Cursor Backward (CUB), ECMA-48.
pub fn cursor_back(n : Int32) -> Bytes {
  if n <= 1 {
    b"\x1b[D"
  } else {
    csi1(n, b'D')
  }
}

///|
/// Cursor Next Line (CNL), ECMA-48.
pub fn write_cursor_next_line(buf : @buffer.Buffer, n : Int32) -> Unit {
  if n <= 1 {
    buf.write_bytesview(b"\x1b[E")
  } else {
    write_csi1(buf, n, b'E')
  }
}

///|
/// Cursor Previous Line (CPL), ECMA-48.
pub fn write_cursor_prev_line(buf : @buffer.Buffer, n : Int32) -> Unit {
  if n <= 1 {
    buf.write_bytesview(b"\x1b[F")
  } else {
    write_csi1(buf, n, b'F')
  }
}

///|
/// Cursor Character Absolute (CHA), ECMA-48.
pub fn write_cursor_horizontal_absolute(
  buf : @buffer.Buffer,
  n : Int32,
) -> Unit {
  if n <= 1 {
    buf.write_bytesview(b"\x1b[G")
  } else {
    write_csi1(buf, n, b'G')
  }
}

///|
/// Cursor Position (CUP), ECMA-48.
///
/// `row` and `col` are 1-based. Values less than 1 are treated as 1.
pub fn write_cursor_position(
  buf : @buffer.Buffer,
  row : Int32,
  col : Int32,
) -> Unit {
  let row = if row <= 1 { 1 } else { row }
  let col = if col <= 1 { 1 } else { col }
  if row == 1 && col == 1 {
    buf.write_bytesview(b"\x1b[H")
  } else {
    write_csi2(buf, row, col, b'H')
  }
}

///|
/// Cursor Position (CUP), ECMA-48.
///
/// `row` and `col` are 1-based. Values less than 1 are treated as 1.
pub fn cursor_position(row : Int32, col : Int32) -> Bytes {
  let row = if row <= 1 { 1 } else { row }
  let col = if col <= 1 { 1 } else { col }
  if row == 1 && col == 1 {
    b"\x1b[H"
  } else {
    csi2(row, col, b'H')
  }
}

///|
/// Device Status Report (DSR) request for cursor position, ECMA-48.
///
/// Terminals that support this request respond with a Cursor Position Report
/// (CPR): `CSI row ; col R`.
pub let request_cursor_position : Bytes = b"\x1b[6n"
