///|
/// Terminal output command.
///
/// A `Command` is inert data. It only writes bytes when passed to
/// `Tty::execute`.
#derive(Eq, Debug, Hash)
#non_exhaustive
pub(all) enum Command {
  Print(StringView)
  SetClipboard(StringView)
  BeginHyperlink(StringView, id~ : StringView?)
  EndHyperlink
  SetProgress(ProgressState)
  EnterAltScreen
  LeaveAltScreen
  BeginSynchronizedUpdate
  EndSynchronizedUpdate
  EnableBracketedPaste
  DisableBracketedPaste
  EnableFocusTracking
  DisableFocusTracking
  EnableAutoWrap
  DisableAutoWrap
  PushKeyboardEnhancementFlags(KeyboardEnhancementFlags)
  PopKeyboardEnhancementFlags
  HideCursor
  ShowCursor
  SaveCursor
  RestoreCursor
  SetCursorStyle(CursorStyle)
  CursorUp(Int32)
  CursorDown(Int32)
  CursorForward(Int32)
  CursorBack(Int32)
  CursorNextLine(Int32)
  CursorPrevLine(Int32)
  CursorHorizontalAbsolute(Int32)
  SetCursorPosition(row~ : Int32, col~ : Int32)
  EraseLineAll
  EraseLineLeft
  EraseLineRight
  EraseDisplay
  EraseScrollback
  SetTopBottomMargins(Int32, Int32)
  ResetTopBottomMargins
  ReverseIndex
  SetForeground(@color.Color)
  SetBackground(@color.Color)
  ResetForeground
  ResetBackground
  SetBold
  ResetBold
  SetItalic
  ResetItalic
  SetUnderline
  ResetUnderline
  SetReverse
  ResetReverse
  ResetStyle
  TransmitKittyImage(
    @graphics.ImageSource,
    format~ : @graphics.ImageFormat,
    options~ : @graphics.TransmitOptions,
  )
  DisplayKittyImage(
    @graphics.ImageSource,
    format~ : @graphics.ImageFormat,
    options~ : @graphics.TransmitOptions,
    placement~ : @graphics.Placement,
  )
  PlaceKittyImage(
    image_id~ : UInt32?,
    image_number~ : UInt32?,
    placement~ : @graphics.Placement,
    quiet~ : @graphics.QuietMode,
  )
  DeleteKittyImages(
    @graphics.DeleteTarget,
    free_data~ : Bool,
    quiet~ : @graphics.QuietMode,
  )
}

///|
fn Command::write_to(self : Command, buf : @buffer.Buffer) -> Unit {
  match self {
    Print(text) => buf.write_string_utf8(text)
    SetClipboard(text) => @vt.write_set_clipboard(buf, text)
    BeginHyperlink(uri, id~) => @vt.write_begin_hyperlink(buf, uri, id?)
    EndHyperlink => buf.write_bytesview(@vt.end_hyperlink)
    SetProgress(state) => write_progress(buf, state)
    EnterAltScreen => buf.write_bytesview(@vt.enter_alt_screen)
    LeaveAltScreen => buf.write_bytesview(@vt.leave_alt_screen)
    BeginSynchronizedUpdate =>
      buf.write_bytesview(@vt.begin_synchronized_update)
    EndSynchronizedUpdate => buf.write_bytesview(@vt.end_synchronized_update)
    EnableBracketedPaste => buf.write_bytesview(@vt.enable_bracketed_paste)
    DisableBracketedPaste => buf.write_bytesview(@vt.disable_bracketed_paste)
    EnableFocusTracking => buf.write_bytesview(@vt.enable_focus_tracking)
    DisableFocusTracking => buf.write_bytesview(@vt.disable_focus_tracking)
    EnableAutoWrap => buf.write_bytesview(@vt.enable_auto_wrap)
    DisableAutoWrap => buf.write_bytesview(@vt.disable_auto_wrap)
    PushKeyboardEnhancementFlags(flags) =>
      @vt.write_push_keyboard_enhancement_flags(buf, flags.bits())
    PopKeyboardEnhancementFlags =>
      buf.write_bytesview(@vt.pop_keyboard_enhancement_flags)
    HideCursor => buf.write_bytesview(@vt.hide_cursor)
    ShowCursor => buf.write_bytesview(@vt.show_cursor)
    SaveCursor => buf.write_bytesview(@vt.save_cursor)
    RestoreCursor => buf.write_bytesview(@vt.restore_cursor)
    SetCursorStyle(style) => buf.write_bytesview(cursor_style_bytes(style))
    CursorUp(n) => @vt.write_cursor_up(buf, n)
    CursorDown(n) => @vt.write_cursor_down(buf, n)
    CursorForward(n) => @vt.write_cursor_forward(buf, n)
    CursorBack(n) => @vt.write_cursor_back(buf, n)
    CursorNextLine(n) => @vt.write_cursor_next_line(buf, n)
    CursorPrevLine(n) => @vt.write_cursor_prev_line(buf, n)
    CursorHorizontalAbsolute(n) => @vt.write_cursor_horizontal_absolute(buf, n)
    SetCursorPosition(row~, col~) => @vt.write_cursor_position(buf, row, col)
    EraseLineAll => buf.write_bytesview(@vt.erase_line_all)
    EraseLineLeft => buf.write_bytesview(@vt.erase_line_left)
    EraseLineRight => buf.write_bytesview(@vt.erase_line_right)
    EraseDisplay => buf.write_bytesview(@vt.erase_display)
    EraseScrollback => buf.write_bytesview(@vt.erase_scrollback)
    SetTopBottomMargins(top, bottom) =>
      @vt.write_set_top_bottom_margins(buf, top, bottom)
    ResetTopBottomMargins => buf.write_bytesview(@vt.reset_top_bottom_margins)
    ReverseIndex => buf.write_bytesview(@vt.reverse_index)
    SetForeground(color) => @vt.write_set_foreground(buf, color)
    SetBackground(color) => @vt.write_set_background(buf, color)
    ResetForeground => buf.write_bytesview(@vt.reset_foreground)
    ResetBackground => buf.write_bytesview(@vt.reset_background)
    SetBold => buf.write_bytesview(@vt.bold)
    ResetBold => buf.write_bytesview(@vt.reset_bold)
    SetItalic => buf.write_bytesview(@vt.italic)
    ResetItalic => buf.write_bytesview(@vt.reset_italic)
    SetUnderline => buf.write_bytesview(@vt.underline)
    ResetUnderline => buf.write_bytesview(@vt.reset_underline)
    SetReverse => buf.write_bytesview(@vt.reverse)
    ResetReverse => buf.write_bytesview(@vt.reset_reverse)
    ResetStyle => buf.write_bytesview(@vt.reset_style)
    TransmitKittyImage(source, format~, options~) =>
      @vt.write_transmit_kitty_image(buf, source, format~, options~)
    DisplayKittyImage(source, format~, options~, placement~) =>
      @vt.write_display_kitty_image(buf, source, format~, options~, placement~)
    PlaceKittyImage(image_id~, image_number~, placement~, quiet~) =>
      @vt.write_place_kitty_image(
        buf,
        image_id?,
        image_number?,
        placement~,
        quiet~,
      )
    DeleteKittyImages(target, free_data~, quiet~) =>
      @vt.write_delete_kitty_images(buf, target, free_data~, quiet~)
  }
}

///|
fn encode_commands(commands : Array[Command]) -> Bytes {
  let buf = @buffer.Buffer()
  for command in commands {
    command.write_to(buf)
  }
  buf.to_bytes()
}

///|
/// Execute terminal output commands with one serialized write.
pub async fn Tty::execute(self : Self, commands : Array[Command]) -> Unit {
  if commands.length() == 0 {
    return
  }
  self.write(encode_commands(commands))
}
