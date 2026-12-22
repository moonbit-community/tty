///|
test "root value types debug print" {
  debug_inspect(
    CursorPosition::{ row: 3, col: 4, },
    content=(
      #|{ row: 3, col: 4 }
    ),
  )
  debug_inspect(
    Event::Resize({ rows: 24, cols: 80, }),
    content=(
      #|Resize({ rows: 24, cols: 80 })
    ),
  )
  let pixel = PixelSize::{ width: 1280, height: 720, }
  debug_inspect(
    pixel,
    content=(
      #|{ width: 1280, height: 720 }
    ),
  )
  @debug.assert_eq(pixel, { width: 1280, height: 720, })
  assert_true(pixel != { width: 1280, height: 721, })
  let seen : Map[PixelSize, Int32] = Map([])
  seen.set(pixel, 1)
  assert_eq(seen.get({ width: 1280, height: 720, }), Some(1))
}

///|
test "encode commands writes batch sequences" {
  let world : String = "world"
  let output = @utf8.decode(
    encode_commands([
      EnterAltScreen,
      BeginSynchronizedUpdate,
      EnableBracketedPaste,
      EnableFocusTracking,
      EnableAutoWrap,
      HideCursor,
      Print("hello"),
      Print(world),
      CursorUp(2),
      CursorDown(3),
      CursorForward(4),
      CursorBack(5),
      CursorNextLine(6),
      CursorPrevLine(7),
      CursorHorizontalAbsolute(8),
      SetCursorPosition(row=3, col=4),
      EraseLineAll,
      EraseLineLeft,
      EraseLineRight,
      EraseDisplay,
      EraseScrollback,
      SetTopBottomMargins(1, 5),
      ReverseIndex,
      ResetTopBottomMargins,
      SetForeground(Basic(Red)),
      ResetForeground,
      SetBackground(Indexed(42)),
      ResetBackground,
      SetBold,
      ResetBold,
      SetItalic,
      ResetItalic,
      SetUnderline,
      ResetUnderline,
      SetReverse,
      ResetReverse,
      ResetStyle,
      PushKeyboardEnhancementFlags(
        KeyboardEnhancementFlags(
          disambiguate_escape_codes=true,
          report_event_types=true,
        ),
      ),
      PopKeyboardEnhancementFlags,
      SaveCursor,
      RestoreCursor,
      SetCursorStyle(SteadyBar),
      SetCursorStyle(Default),
      SetClipboard("你好"),
      SetClipboard(""),
      BeginHyperlink("https://example.com", id=Some("doc-1")),
      Print("Docs"),
      EndHyperlink,
      SetProgress(Normal(42)),
      SetProgress(Hidden),
      ShowCursor,
      DisableAutoWrap,
      DisableFocusTracking,
      DisableBracketedPaste,
      EndSynchronizedUpdate,
      LeaveAltScreen,
    ]),
  )
  inspect(
    output,
    content="\u{1B}[?1049h\u{1B}[?2026h\u{1B}[?2004h\u{1B}[?1004h\u{1B}[?7h\u{1B}[?25lhelloworld\u{1B}[2A\u{1B}[3B\u{1B}[4C\u{1B}[5D\u{1B}[6E\u{1B}[7F\u{1B}[8G\u{1B}[3;4H\u{1B}[2K\u{1B}[1K\u{1B}[K\u{1B}[2J\u{1B}[3J\u{1B}[1;5r\u{1B}M\u{1B}[r\u{1B}[31m\u{1B}[39m\u{1B}[48;5;42m\u{1B}[49m\u{1B}[1m\u{1B}[22m\u{1B}[3m\u{1B}[23m\u{1B}[4m\u{1B}[24m\u{1B}[7m\u{1B}[27m\u{1B}[0m\u{1B}[>3u\u{1B}[<1u\u{1B}7\u{1B}8\u{1B}[6 q\u{1B}[0 q\u{1B}]52;c;5L2g5aW9\u{1B}\\\u{1B}]52;c;\u{1B}\\\u{1B}]8;id=doc-1;https://example.com\u{1B}\\Docs\u{1B}]8;;\u{1B}\\\u{1B}]9;4;1;42\u{1B}\\\u{1B}]9;4;0;0\u{1B}\\\u{1B}[?25h\u{1B}[?7l\u{1B}[?1004l\u{1B}[?2004l\u{1B}[?2026l\u{1B}[?1049l",
  )
}

///|
test "encode empty commands produces empty bytes" {
  @debug.assert_eq(encode_commands([]), b"")
}

///|
test "encode hyperlink commands supports styled links without id" {
  @debug.assert_eq(
    encode_commands([
      BeginHyperlink("https://example.com", id=None),
      SetUnderline,
      Print("Docs"),
      ResetUnderline,
      EndHyperlink,
    ]),
    b"\x1b]8;;https://example.com\x1b\\\x1b[4mDocs\x1b[24m\x1b]8;;\x1b\\",
  )
}

///|
test "encode progress commands writes all OSC 9;4 states with clamping" {
  @debug.assert_eq(
    encode_commands([
      SetProgress(Indeterminate),
      SetProgress(Normal(42)),
      SetProgress(Error(-5)),
      SetProgress(Paused(150)),
      SetProgress(Hidden),
    ]),
    b"\x1b]9;4;3;0\x1b\\\x1b]9;4;1;42\x1b\\\x1b]9;4;2;0\x1b\\\x1b]9;4;4;100\x1b\\\x1b]9;4;0;0\x1b\\",
  )
}

///|
test "encode cursor style commands writes all DECSCUSR shapes" {
  @debug.assert_eq(
    encode_commands([
      SetCursorStyle(Default),
      SetCursorStyle(BlinkingBlock),
      SetCursorStyle(SteadyBlock),
      SetCursorStyle(BlinkingUnderline),
      SetCursorStyle(SteadyUnderline),
      SetCursorStyle(BlinkingBar),
      SetCursorStyle(SteadyBar),
    ]),
    b"\x1b[0 q\x1b[1 q\x1b[2 q\x1b[3 q\x1b[4 q\x1b[5 q\x1b[6 q",
  )
}
