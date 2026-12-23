///|
/// Enter alternate screen buffer, xterm private mode 1049.
pub let enter_alt_screen : Bytes = b"\x1b[?1049h"

///|
/// Leave alternate screen buffer, xterm private mode 1049.
pub let leave_alt_screen : Bytes = b"\x1b[?1049l"

///|
/// Begin a synchronized update, DEC private mode 2026. The terminal buffers all
/// output until the matching end and then presents it as one atomic frame, so a
/// clear-then-repaint is never shown half-drawn. Terminals without 2026 support
/// ignore this private-mode set.
pub let begin_synchronized_update : Bytes = b"\x1b[?2026h"

///|
/// End a synchronized update, DEC private mode 2026: flush and atomically present
/// everything written since `begin_synchronized_update`.
pub let end_synchronized_update : Bytes = b"\x1b[?2026l"

///|
/// Enable bracketed paste mode, xterm private mode 2004.
pub let enable_bracketed_paste : Bytes = b"\x1b[?2004h"

///|
/// Disable bracketed paste mode, xterm private mode 2004.
pub let disable_bracketed_paste : Bytes = b"\x1b[?2004l"

///|
/// Enable focus tracking, xterm private mode 1004.
pub let enable_focus_tracking : Bytes = b"\x1b[?1004h"

///|
/// Disable focus tracking, xterm private mode 1004.
pub let disable_focus_tracking : Bytes = b"\x1b[?1004l"

///|
/// Enable DEC auto wrap mode (DECAWM), DEC private mode 7.
pub let enable_auto_wrap : Bytes = b"\x1b[?7h"

///|
/// Disable DEC auto wrap mode (DECAWM), DEC private mode 7.
pub let disable_auto_wrap : Bytes = b"\x1b[?7l"

///|
/// Query kitty keyboard protocol progressive enhancement flags.
pub let query_keyboard_enhancement_flags : Bytes = b"\x1b[?u"

///|
/// Primary Device Attributes (DA1) request.
pub let request_primary_device_attributes : Bytes = b"\x1b[c"

///|
/// Query terminal text area size in pixels, xterm XTWINOPS (`CSI 14 t`).
///
/// Terminals that support this request respond with `CSI 4 ; height ; width t`.
pub let query_window_pixel_size : Bytes = b"\x1b[14t"

///|
/// Query terminal text area size in pixels (`CSI 14 t`) followed immediately
/// by Primary DA (`CSI c`) so terminals that ignore XTWINOPS still answer
/// deterministically.
pub let query_window_pixel_size_with_da : Bytes = b"\x1b[14t\x1b[c"

///|
/// Query character cell size in pixels, xterm XTWINOPS (`CSI 16 t`).
///
/// Terminals that support this request respond with `CSI 6 ; height ; width t`.
pub let query_cell_pixel_size : Bytes = b"\x1b[16t"

///|
/// Query character cell size in pixels (`CSI 16 t`) followed immediately by
/// Primary DA (`CSI c`) so terminals that ignore XTWINOPS still answer
/// deterministically.
pub let query_cell_pixel_size_with_da : Bytes = b"\x1b[16t\x1b[c"

///|
/// Query xterm dynamic text foreground color, OSC 10.
pub let query_default_foreground_color : Bytes = b"\x1b]10;?\x1b\\"

///|
/// Query xterm dynamic text background color, OSC 11.
pub let query_default_background_color : Bytes = b"\x1b]11;?\x1b\\"

///|
/// Query xterm text cursor color, OSC 12.
pub let query_cursor_color : Bytes = b"\x1b]12;?\x1b\\"

///|
/// Push kitty keyboard protocol progressive enhancement flags.
pub fn write_push_keyboard_enhancement_flags(
  buf : @buffer.Buffer,
  flags : Int32,
) -> Unit {
  let flags = if flags < 0 { 0 } else { flags }
  buf.write_byte(b'\x1b')
  buf.write_byte(b'[')
  buf.write_byte(b'>')
  write_decimal(buf, flags)
  buf.write_byte(b'u')
}

///|
/// Push kitty keyboard protocol progressive enhancement flags.
pub fn push_keyboard_enhancement_flags(flags : Int32) -> Bytes {
  let flags = if flags < 0 { 0 } else { flags }
  let len = count_decimal_digits(flags)
  bytes_from_buffer(4 + len, buf => {
    write_push_keyboard_enhancement_flags(buf, flags)
  })
}

///|
/// Pop one kitty keyboard protocol progressive enhancement flag stack entry.
pub let pop_keyboard_enhancement_flags : Bytes = b"\x1b[<1u"

///|
/// Enable normal mouse tracking, xterm private mode 1000.
pub let enable_mouse_click : Bytes = b"\x1b[?1000h"

///|
/// Disable normal mouse tracking, xterm private mode 1000.
pub let disable_mouse_click : Bytes = b"\x1b[?1000l"

///|
/// Enable button-event mouse tracking, xterm private mode 1002.
pub let enable_mouse_drag : Bytes = b"\x1b[?1002h"

///|
/// Disable button-event mouse tracking, xterm private mode 1002.
pub let disable_mouse_drag : Bytes = b"\x1b[?1002l"

///|
/// Enable any-event mouse tracking, xterm private mode 1003.
pub let enable_mouse_motion : Bytes = b"\x1b[?1003h"

///|
/// Disable any-event mouse tracking, xterm private mode 1003.
pub let disable_mouse_motion : Bytes = b"\x1b[?1003l"

///|
/// Enable SGR extended mouse coordinates, xterm private mode 1006.
pub let enable_sgr_mouse : Bytes = b"\x1b[?1006h"

///|
/// Disable SGR extended mouse coordinates, xterm private mode 1006.
pub let disable_sgr_mouse : Bytes = b"\x1b[?1006l"
