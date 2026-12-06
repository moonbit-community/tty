///|
/// Enter the alternate screen buffer.
pub async fn Tty::enter_alt_screen(self : Self) -> Unit {
  self.write(@vt.enter_alt_screen)
}

///|
/// Leave the alternate screen buffer.
pub async fn Tty::leave_alt_screen(self : Self) -> Unit {
  self.write(@vt.leave_alt_screen)
}

///|
/// Run `f` with the output in the alternate screen buffer.
pub async fn[T] Tty::with_alt_screen(self : Self, f : async () -> T) -> T {
  self.enter_alt_screen()
  defer @async.protect_from_cancel(() => self.leave_alt_screen())
  f()
}

///|
/// Begin a synchronized update (DEC private mode 2026). Output written until the
/// matching `end_synchronized_update` is buffered by the terminal and presented
/// as one atomic frame, so a clear-then-repaint is never shown half-drawn.
/// Prefer `with_synchronized_update`, which always emits the matching end.
pub async fn Tty::begin_synchronized_update(self : Self) -> Unit {
  self.write(@vt.begin_synchronized_update)
}

///|
/// End a synchronized update (DEC private mode 2026): flush and atomically
/// present everything written since `begin_synchronized_update`.
pub async fn Tty::end_synchronized_update(self : Self) -> Unit {
  self.write(@vt.end_synchronized_update)
}

///|
/// Run `f` inside a synchronized update so the frame it draws is presented
/// atomically (no flicker from a visible clear-then-repaint). The end is always
/// emitted, even if `f` raises, so the terminal is never left with synchronized
/// output stuck on. Terminals without mode 2026 ignore the markers and `f` draws
/// as before.
pub async fn[T] Tty::with_synchronized_update(
  self : Self,
  f : async () -> T,
) -> T {
  self.begin_synchronized_update()
  defer @async.protect_from_cancel(() => self.end_synchronized_update())
  f()
}

///|
/// Enable bracketed paste mode.
pub async fn Tty::enable_bracketed_paste(self : Self) -> Unit {
  self.write(@vt.enable_bracketed_paste)
}

///|
/// Disable bracketed paste mode.
pub async fn Tty::disable_bracketed_paste(self : Self) -> Unit {
  self.write(@vt.disable_bracketed_paste)
}

///|
/// Run `f` with bracketed paste mode enabled.
pub async fn[T] Tty::with_bracketed_paste(self : Self, f : async () -> T) -> T {
  self.enable_bracketed_paste()
  defer @async.protect_from_cancel(() => self.disable_bracketed_paste())
  f()
}

///|
/// Enable focus tracking.
pub async fn Tty::enable_focus_tracking(self : Self) -> Unit {
  self.write(@vt.enable_focus_tracking)
}

///|
/// Disable focus tracking.
pub async fn Tty::disable_focus_tracking(self : Self) -> Unit {
  self.write(@vt.disable_focus_tracking)
}

///|
/// Enable DEC auto wrap mode (DECAWM).
pub async fn Tty::enable_auto_wrap(self : Self) -> Unit {
  self.write(@vt.enable_auto_wrap)
}

///|
/// Disable DEC auto wrap mode (DECAWM).
pub async fn Tty::disable_auto_wrap(self : Self) -> Unit {
  self.write(@vt.disable_auto_wrap)
}

///|
/// Run `f` with focus tracking enabled.
pub async fn[T] Tty::with_focus_tracking(self : Self, f : async () -> T) -> T {
  self.enable_focus_tracking()
  defer @async.protect_from_cancel(() => self.disable_focus_tracking())
  f()
}

///|
const KeyboardDisambiguateEscapeCodes : Int32 = 1

///|
const KeyboardReportEventTypes : Int32 = 2

///|
const KeyboardReportAlternateKeys : Int32 = 4

///|
const KeyboardReportAllKeysAsEscapeCodes : Int32 = 8

///|
const KeyboardReportAssociatedText : Int32 = 16

///|
/// Kitty keyboard protocol progressive enhancement flags.
#derive(Eq, Debug, Hash)
struct KeyboardEnhancementFlags {
  bits : Int32
}

///|
/// Construct kitty keyboard protocol progressive enhancement flags.
#alias(new, deprecated="Use KeyboardEnhancementFlags::KeyboardEnhancementFlags instead")
pub fn KeyboardEnhancementFlags::KeyboardEnhancementFlags(
  disambiguate_escape_codes~ : Bool = false,
  report_event_types~ : Bool = false,
  report_alternate_keys~ : Bool = false,
  report_all_keys_as_escape_codes~ : Bool = false,
  report_associated_text~ : Bool = false,
) -> KeyboardEnhancementFlags {
  let mut bits = 0
  if disambiguate_escape_codes {
    bits = bits | KeyboardDisambiguateEscapeCodes
  }
  if report_event_types {
    bits = bits | KeyboardReportEventTypes
  }
  if report_alternate_keys {
    bits = bits | KeyboardReportAlternateKeys
  }
  if report_all_keys_as_escape_codes {
    bits = bits | KeyboardReportAllKeysAsEscapeCodes
  }
  if report_associated_text {
    bits = bits | KeyboardReportAssociatedText
  }
  { bits, }
}

///|
/// Enhancement flags for unambiguous key reports.
pub fn KeyboardEnhancementFlags::disambiguate() -> KeyboardEnhancementFlags {
  KeyboardEnhancementFlags(disambiguate_escape_codes=true)
}

///|
/// Enhancement flags for full kitty keyboard protocol reports.
pub fn KeyboardEnhancementFlags::full() -> KeyboardEnhancementFlags {
  KeyboardEnhancementFlags(
    disambiguate_escape_codes=true,
    report_event_types=true,
    report_alternate_keys=true,
    report_all_keys_as_escape_codes=true,
    report_associated_text=true,
  )
}

///|
/// Return the raw kitty protocol bitset.
pub fn KeyboardEnhancementFlags::bits(self : KeyboardEnhancementFlags) -> Int32 {
  self.bits
}

///|
/// Return whether disambiguated escape-code reports are requested.
pub fn KeyboardEnhancementFlags::disambiguate_escape_codes(
  self : KeyboardEnhancementFlags,
) -> Bool {
  (self.bits & KeyboardDisambiguateEscapeCodes) != 0
}

///|
/// Return whether key repeat and release reports are requested.
pub fn KeyboardEnhancementFlags::report_event_types(
  self : KeyboardEnhancementFlags,
) -> Bool {
  (self.bits & KeyboardReportEventTypes) != 0
}

///|
/// Return whether alternate key-code reports are requested.
pub fn KeyboardEnhancementFlags::report_alternate_keys(
  self : KeyboardEnhancementFlags,
) -> Bool {
  (self.bits & KeyboardReportAlternateKeys) != 0
}

///|
/// Return whether all keys should be reported as escape codes.
pub fn KeyboardEnhancementFlags::report_all_keys_as_escape_codes(
  self : KeyboardEnhancementFlags,
) -> Bool {
  (self.bits & KeyboardReportAllKeysAsEscapeCodes) != 0
}

///|
/// Return whether associated text reports are requested.
pub fn KeyboardEnhancementFlags::report_associated_text(
  self : KeyboardEnhancementFlags,
) -> Bool {
  (self.bits & KeyboardReportAssociatedText) != 0
}

///|
/// Push kitty keyboard protocol progressive enhancement flags.
pub async fn Tty::push_keyboard_enhancement_flags(
  self : Self,
  flags : KeyboardEnhancementFlags,
) -> Unit {
  self.write(@vt.push_keyboard_enhancement_flags(flags.bits()))
}

///|
/// Pop one kitty keyboard protocol progressive enhancement flag stack entry.
pub async fn Tty::pop_keyboard_enhancement_flags(self : Self) -> Unit {
  self.write(@vt.pop_keyboard_enhancement_flags)
}

///|
/// Run `f` with kitty keyboard protocol enhancements enabled.
pub async fn[T] Tty::with_keyboard_enhancements(
  self : Self,
  flags : KeyboardEnhancementFlags,
  f : async () -> T,
) -> T {
  self.push_keyboard_enhancement_flags(flags)
  defer @async.protect_from_cancel(() => self.pop_keyboard_enhancement_flags())
  f()
}

///|
/// Run `f` with full kitty keyboard protocol reports enabled.
pub async fn[T] Tty::with_kitty_keyboard(self : Self, f : async () -> T) -> T {
  self.with_keyboard_enhancements(KeyboardEnhancementFlags::full(), f)
}

///|
/// Mouse tracking scope for SGR mouse reports.
#derive(Eq, Debug, Hash)
pub(all) enum MouseTrackingMode {
  Click
  Drag
  Motion
}

///|
/// Enable SGR mouse tracking.
pub async fn Tty::enable_mouse(self : Self, mode : MouseTrackingMode) -> Unit {
  self.write(@vt.disable_mouse_motion)
  self.write(@vt.disable_mouse_drag)
  self.write(@vt.disable_mouse_click)
  self.write(@vt.enable_sgr_mouse)
  match mode {
    Click => self.write(@vt.enable_mouse_click)
    Drag => self.write(@vt.enable_mouse_drag)
    Motion => self.write(@vt.enable_mouse_motion)
  }
}

///|
/// Disable SGR mouse tracking.
pub async fn Tty::disable_mouse(self : Self) -> Unit {
  self.write(@vt.disable_mouse_motion)
  self.write(@vt.disable_mouse_drag)
  self.write(@vt.disable_mouse_click)
  self.write(@vt.disable_sgr_mouse)
}

///|
/// Run `f` with SGR mouse tracking enabled.
pub async fn[T] Tty::with_mouse(
  self : Self,
  mode : MouseTrackingMode,
  f : async () -> T,
) -> T {
  self.enable_mouse(mode)
  defer @async.protect_from_cancel(() => self.disable_mouse())
  f()
}

///|
/// Hide the terminal cursor.
pub async fn Tty::hide_cursor(self : Self) -> Unit {
  self.write(@vt.hide_cursor)
}

///|
/// Show the terminal cursor.
pub async fn Tty::show_cursor(self : Self) -> Unit {
  self.write(@vt.show_cursor)
}

///|
/// Save the cursor state (DECSC).
///
/// The terminal keeps a single saved state: position, SGR attributes, character
/// set, origin mode, and pending wrap. A second save overwrites the first, so
/// save/restore pairs do not nest.
pub async fn Tty::save_cursor(self : Self) -> Unit {
  self.write(@vt.save_cursor)
}

///|
/// Restore the cursor state last saved by `Tty::save_cursor` (DECRC).
pub async fn Tty::restore_cursor(self : Self) -> Unit {
  self.write(@vt.restore_cursor)
}

///|
/// Terminal cursor shape selected by DECSCUSR (`CSI Ps SP q`).
#derive(Eq, Debug, Hash)
pub(all) enum CursorStyle {
  Default
  BlinkingBlock
  SteadyBlock
  BlinkingUnderline
  SteadyUnderline
  BlinkingBar
  SteadyBar
}

///|
fn cursor_style_bytes(style : CursorStyle) -> Bytes {
  match style {
    Default => @vt.cursor_style_default
    BlinkingBlock => @vt.cursor_style_blinking_block
    SteadyBlock => @vt.cursor_style_steady_block
    BlinkingUnderline => @vt.cursor_style_blinking_underline
    SteadyUnderline => @vt.cursor_style_steady_underline
    BlinkingBar => @vt.cursor_style_blinking_bar
    SteadyBar => @vt.cursor_style_steady_bar
  }
}

///|
/// Set the terminal cursor style using DECSCUSR (`CSI Ps SP q`).
///
/// Terminals that do not support DECSCUSR ignore the sequence. The package
/// does not track the previous cursor style.
pub async fn Tty::set_cursor_style(self : Self, style : CursorStyle) -> Unit {
  self.write(cursor_style_bytes(style))
}

///|
/// Run `f` with a temporary cursor style and restore `CursorStyle::Default`
/// on return, error, or cancellation.
///
/// Because DECSCUSR does not maintain a cursor-style stack, exit always
/// restores the terminal's configured default (`CSI 0 SP q`) rather than a
/// previously active custom style.
pub async fn[T] Tty::with_cursor_style(
  self : Self,
  style : CursorStyle,
  f : async () -> T,
) -> T {
  self.set_cursor_style(style)
  defer @async.protect_from_cancel(() => self.set_cursor_style(Default))
  f()
}

///|
/// Set the system clipboard to `text` (xterm OSC 52).
///
/// An empty `text` clears the clipboard. Terminals that do not support OSC 52,
/// or that have clipboard access disabled, ignore the request; terminals may
/// also limit how much text they accept. The package does not detect either
/// case.
pub async fn Tty::set_clipboard(self : Self, text : StringView) -> Unit {
  self.write(@vt.set_clipboard(text))
}

///|
/// Begin an OSC 8 terminal hyperlink targeting `uri`.
///
/// Control characters (C0, DEL, and C1) are stripped from `uri` and `id`, and
/// `:` / `;` are stripped from `id` to preserve OSC framing. Prefer
/// `Tty::write_hyperlink` for plain single-write links or `Tty::with_hyperlink`
/// for styled/multi-part links so the closing sequence is always emitted.
pub async fn Tty::begin_hyperlink(
  self : Self,
  uri : StringView,
  id? : StringView,
) -> Unit {
  self.write(@vt.begin_hyperlink(uri, id?))
}

///|
/// Close the active OSC 8 terminal hyperlink (`ESC ] 8 ; ; ST`).
pub async fn Tty::end_hyperlink(self : Self) -> Unit {
  self.write(@vt.end_hyperlink)
}

///|
/// Write a complete OSC 8 hyperlink wrapping `label` in one atomic write.
pub async fn Tty::write_hyperlink(
  self : Self,
  uri : StringView,
  label : StringView,
  id? : StringView,
) -> Unit {
  self.write(@vt.hyperlink(uri, label, id?))
}

///|
/// Run `f` inside an OSC 8 hyperlink and always close the hyperlink on return,
/// error, or cancellation.
///
/// Terminals do not stack nested OSC 8 hyperlinks, so the closing sequence
/// ends any active hyperlink on exit.
pub async fn[T] Tty::with_hyperlink(
  self : Self,
  uri : StringView,
  id? : StringView,
  f : async () -> T,
) -> T {
  self.begin_hyperlink(uri, id?)
  defer @async.protect_from_cancel(() => self.end_hyperlink())
  f()
}

///|
/// Terminal taskbar/tab progress indicator state for OSC 9;4
/// (ConEmu / Windows Terminal / Ghostty / iTerm2).
///
/// Percentage arguments for `Normal`, `Error`, and `Paused` are clamped to
/// `0..=100` when encoded.
#derive(Eq, Debug, Hash)
pub(all) enum ProgressState {
  Hidden
  Normal(Int32)
  Error(Int32)
  Indeterminate
  Paused(Int32)
}

///|
fn write_progress(buf : @buffer.Buffer, state : ProgressState) -> Unit {
  match state {
    Hidden => buf.write_bytesview(@vt.progress_hidden)
    Normal(percent) => @vt.write_progress_normal(buf, percent)
    Error(percent) => @vt.write_progress_error(buf, percent)
    Indeterminate => buf.write_bytesview(@vt.progress_indeterminate)
    Paused(percent) => @vt.write_progress_paused(buf, percent)
  }
}

///|
fn encode_progress(state : ProgressState) -> Bytes {
  match state {
    Hidden => @vt.progress_hidden
    Normal(percent) => @vt.progress_normal(percent)
    Error(percent) => @vt.progress_error(percent)
    Indeterminate => @vt.progress_indeterminate
    Paused(percent) => @vt.progress_paused(percent)
  }
}

///|
/// Update the terminal progress bar indicator using OSC 9;4.
///
/// Terminals that do not support OSC 9;4 ignore the sequence. The package does
/// not track the active progress state.
pub async fn Tty::set_progress(self : Self, state : ProgressState) -> Unit {
  self.write(encode_progress(state))
}

///|
/// Clear the terminal progress bar indicator (`OSC 9;4;0;0 ST`).
pub async fn Tty::clear_progress(self : Self) -> Unit {
  self.set_progress(Hidden)
}

///|
/// Run `f` with an active terminal progress indicator and always clear it on
/// return, error, or cancellation.
pub async fn[T] Tty::with_progress(
  self : Self,
  initial : ProgressState,
  f : async () -> T,
) -> T {
  self.set_progress(initial)
  defer @async.protect_from_cancel(() => self.clear_progress())
  f()
}

///|
/// Move the terminal cursor to a 1-based row and column.
pub async fn Tty::set_cursor_position(
  self : Self,
  row : Int32,
  col : Int32,
) -> Unit {
  self.write(@vt.cursor_position(row, col))
}

///|
/// Cursor Up (CUU), ECMA-48.
pub async fn Tty::cursor_up(self : Self, n : Int32) -> Unit {
  self.write(@vt.cursor_up(n))
}

///|
/// Cursor Forward (CUF), ECMA-48.
pub async fn Tty::cursor_forward(self : Self, n : Int32) -> Unit {
  self.write(@vt.cursor_forward(n))
}

///|
/// Cursor Back (CUB), ECMA-48.
pub async fn Tty::cursor_back(self : Self, n : Int32) -> Unit {
  self.write(@vt.cursor_back(n))
}

///|
/// Erase from the cursor to the end of the current line (EL 0), ECMA-48.
pub async fn Tty::erase_line_right(self : Self) -> Unit {
  self.write(@vt.erase_line_right)
}

///|
/// Erase from the start of the current line to the cursor (EL 1), ECMA-48.
pub async fn Tty::erase_line_left(self : Self) -> Unit {
  self.write(@vt.erase_line_left)
}

///|
/// Erase the entire current line (EL 2), ECMA-48.
pub async fn Tty::erase_line_all(self : Self) -> Unit {
  self.write(@vt.erase_line_all)
}

///|
/// Erase the visible display (ED 2), ECMA-48.
pub async fn Tty::erase_display(self : Self) -> Unit {
  self.write(@vt.erase_display)
}

///|
/// Erase saved lines in the terminal scrollback (ED 3), xterm extension.
pub async fn Tty::erase_scrollback(self : Self) -> Unit {
  self.write(@vt.erase_scrollback)
}

///|
/// Set Top and Bottom Margins (DECSTBM).
pub async fn Tty::set_top_bottom_margins(
  self : Self,
  top : Int32,
  bottom : Int32,
) -> Unit {
  self.write(@vt.set_top_bottom_margins(top, bottom))
}

///|
/// Reset Top and Bottom Margins (DECSTBM).
pub async fn Tty::reset_top_bottom_margins(self : Self) -> Unit {
  self.write(@vt.reset_top_bottom_margins)
}

///|
/// Reverse Index (RI), ECMA-48.
pub async fn Tty::reverse_index(self : Self) -> Unit {
  self.write(@vt.reverse_index)
}

///|
/// Set the foreground color.
pub async fn Tty::set_foreground(self : Self, color : @color.Color) -> Unit {
  self.write(@vt.set_foreground(color))
}

///|
/// Set the background color.
pub async fn Tty::set_background(self : Self, color : @color.Color) -> Unit {
  self.write(@vt.set_background(color))
}

///|
/// Reset the foreground color to the terminal default.
pub async fn Tty::reset_foreground(self : Self) -> Unit {
  self.write(@vt.reset_foreground)
}

///|
/// Reset the background color to the terminal default.
pub async fn Tty::reset_background(self : Self) -> Unit {
  self.write(@vt.reset_background)
}

///|
/// Set bold or increased intensity.
pub async fn Tty::set_bold(self : Self) -> Unit {
  self.write(@vt.bold)
}

///|
/// Reset bold by restoring normal intensity.
pub async fn Tty::reset_bold(self : Self) -> Unit {
  self.write(@vt.reset_bold)
}

///|
/// Set italic text.
pub async fn Tty::set_italic(self : Self) -> Unit {
  self.write(@vt.italic)
}

///|
/// Reset italic text.
pub async fn Tty::reset_italic(self : Self) -> Unit {
  self.write(@vt.reset_italic)
}

///|
/// Set underlined text.
pub async fn Tty::set_underline(self : Self) -> Unit {
  self.write(@vt.underline)
}

///|
/// Reset underlined text.
pub async fn Tty::reset_underline(self : Self) -> Unit {
  self.write(@vt.reset_underline)
}

///|
/// Set reverse video.
pub async fn Tty::set_reverse(self : Self) -> Unit {
  self.write(@vt.reverse)
}

///|
/// Reset reverse video.
pub async fn Tty::reset_reverse(self : Self) -> Unit {
  self.write(@vt.reset_reverse)
}

///|
/// Reset all SGR style attributes.
pub async fn Tty::reset_style(self : Self) -> Unit {
  self.write(@vt.reset_style)
}
