///|
/// Hide/clear the terminal progress bar indicator (OSC 9;4;0;0),
/// ConEmu / Windows Terminal / Ghostty / iTerm2.
pub let progress_hidden : Bytes = b"\x1b]9;4;0;0\x1b\\"

///|
/// Indeterminate terminal progress indicator (OSC 9;4;3;0),
/// ConEmu / Windows Terminal / Ghostty / iTerm2.
pub let progress_indeterminate : Bytes = b"\x1b]9;4;3;0\x1b\\"

///|
fn clamp_percent(percent : Int32) -> Int32 {
  if percent < 0 {
    0
  } else if percent > 100 {
    100
  } else {
    percent
  }
}

///|
fn write_osc_progress(
  buf : @buffer.Buffer,
  state_code : Byte,
  percent : Int32,
) -> Unit {
  buf.write_bytesview(b"\x1b]9;4;")
  buf.write_byte(state_code)
  buf.write_byte(b';')
  write_decimal(buf, clamp_percent(percent))
  buf.write_bytesview(b"\x1b\\")
}

///|
fn osc_progress(state_code : Byte, percent : Int32) -> Bytes {
  let clamped = clamp_percent(percent)
  bytes_from_buffer(10 + count_decimal_digits(clamped), buf => {
    write_osc_progress(buf, state_code, clamped)
  })
}

///|
/// Write a normal progress indicator sequence (`ESC ] 9 ; 4 ; 1 ; <pct> ST`).
///
/// `percent` is clamped to `0..=100`.
pub fn write_progress_normal(buf : @buffer.Buffer, percent : Int32) -> Unit {
  write_osc_progress(buf, b'1', percent)
}

///|
/// Construct a normal progress indicator sequence (`ESC ] 9 ; 4 ; 1 ; <pct> ST`).
///
/// `percent` is clamped to `0..=100`.
pub fn progress_normal(percent : Int32) -> Bytes {
  osc_progress(b'1', percent)
}

///|
/// Write an error progress indicator sequence (`ESC ] 9 ; 4 ; 2 ; <pct> ST`).
///
/// `percent` is clamped to `0..=100`.
pub fn write_progress_error(buf : @buffer.Buffer, percent : Int32) -> Unit {
  write_osc_progress(buf, b'2', percent)
}

///|
/// Construct an error progress indicator sequence (`ESC ] 9 ; 4 ; 2 ; <pct> ST`).
///
/// `percent` is clamped to `0..=100`.
pub fn progress_error(percent : Int32) -> Bytes {
  osc_progress(b'2', percent)
}

///|
/// Write a paused progress indicator sequence (`ESC ] 9 ; 4 ; 4 ; <pct> ST`).
///
/// `percent` is clamped to `0..=100`.
pub fn write_progress_paused(buf : @buffer.Buffer, percent : Int32) -> Unit {
  write_osc_progress(buf, b'4', percent)
}

///|
/// Construct a paused progress indicator sequence (`ESC ] 9 ; 4 ; 4 ; <pct> ST`).
///
/// `percent` is clamped to `0..=100`.
pub fn progress_paused(percent : Int32) -> Bytes {
  osc_progress(b'4', percent)
}
