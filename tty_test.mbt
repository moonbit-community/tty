///|
test "keyboard enhancement flags encode bits" {
  let flags = @tty.KeyboardEnhancementFlags(
    disambiguate_escape_codes=true,
    report_event_types=true,
    report_alternate_keys=true,
    report_all_keys_as_escape_codes=true,
    report_associated_text=true,
  )
  @debug.assert_eq(flags.bits(), 31)
  @debug.assert_eq(flags.disambiguate_escape_codes(), true)
  @debug.assert_eq(flags.report_event_types(), true)
  @debug.assert_eq(flags.report_alternate_keys(), true)
  @debug.assert_eq(flags.report_all_keys_as_escape_codes(), true)
  @debug.assert_eq(flags.report_associated_text(), true)
  @debug.assert_eq(@tty.KeyboardEnhancementFlags::disambiguate().bits(), 1)
  @debug.assert_eq(@tty.KeyboardEnhancementFlags::full().bits(), 31)
}

///|
async test "Tty::open() when controlling tty is available" {
  try @tty.Tty::open() catch {
    _ => ()
  } noraise {
    tty =>
      try tty.window_size() catch {
        _ => {
          tty.close()
          fail("expected /dev/tty window size")
        }
      } noraise {
        size => {
          tty.close()
          assert_true(size.rows > 0)
          assert_true(size.cols > 0)
        }
      }
  }
}

///|
test "command values compare structurally" {
  let commands : Array[@tty.Command] = [
    SetCursorPosition(row=3, col=4),
    Print("hello"),
    SetForeground(Basic(Red)),
  ]
  @debug.assert_eq(commands, [
    SetCursorPosition(row=3, col=4),
    Print("hello"),
    SetForeground(Basic(Red)),
  ])
  assert_true(commands != [SetCursorPosition(row=3, col=5), Print("hello")])
  assert_true(@tty.Command::Print("a") != Print("b"))
}

///|
test "command values debug print" {
  let commands : Array[@tty.Command] = [
    HideCursor,
    SetCursorPosition(row=3, col=4),
    Print("hello"),
    SetBackground(Indexed(42)),
    PushKeyboardEnhancementFlags(@tty.KeyboardEnhancementFlags::disambiguate()),
  ]
  debug_inspect(
    commands,
    content=(
      #|[
      #|  HideCursor,
      #|  SetCursorPosition(row=3, col=4),
      #|  Print(<StringView: "hello">),
      #|  SetBackground(Indexed(42)),
      #|  PushKeyboardEnhancementFlags({ bits: 1 }),
      #|]
    ),
  )
}

///|
test "event and mouse tracking mode debug print" {
  debug_inspect(
    @tty.Event::Input(FocusIn),
    content=(
      #|Input(FocusIn)
    ),
  )
  debug_inspect(
    @tty.MouseTrackingMode::Drag,
    content=(
      #|Drag
    ),
  )
}

///|
test "hyperlink commands compare and debug print" {
  @debug.assert_eq(
    @tty.Command::BeginHyperlink("https://example.com", id=None),
    BeginHyperlink("https://example.com", id=None),
  )
  assert_true(
    @tty.Command::BeginHyperlink("https://example.com", id=None) !=
    BeginHyperlink("https://example.com", id=Some("doc-1")),
  )
  debug_inspect(
    [
      @tty.Command::BeginHyperlink("https://example.com", id=Some("doc-1")),
      Print("Docs"),
      EndHyperlink,
    ],
    content=(
      #|[
      #|  BeginHyperlink(
      #|    <StringView: "https://example.com">,
      #|    id=Some(<StringView: "doc-1">),
      #|  ),
      #|  Print(<StringView: "Docs">),
      #|  EndHyperlink,
      #|]
    ),
  )
}

///|
test "progress state values compare and debug print" {
  @debug.assert_eq(@tty.ProgressState::Normal(42), Normal(42))
  assert_true(@tty.ProgressState::Normal(42) != Paused(42))
  @debug.assert_eq(
    @tty.Command::SetProgress(Indeterminate),
    SetProgress(Indeterminate),
  )
  debug_inspect(
    [@tty.Command::SetProgress(Normal(42)), SetProgress(Hidden)],
    content=(
      #|[SetProgress(Normal(42)), SetProgress(Hidden)]
    ),
  )
}

///|
test "cursor style values compare and debug print" {
  @debug.assert_eq(@tty.CursorStyle::SteadyBar, SteadyBar)
  assert_true(@tty.CursorStyle::BlinkingBar != SteadyBar)
  @debug.assert_eq(
    @tty.Command::SetCursorStyle(BlinkingUnderline),
    SetCursorStyle(BlinkingUnderline),
  )
  debug_inspect(
    @tty.Command::SetCursorStyle(SteadyBar),
    content=(
      #|SetCursorStyle(SteadyBar)
    ),
  )
}

///|
test "command values work as map keys" {
  let seen : Map[@tty.Command, Int32] = Map([])
  seen.set(HideCursor, 1)
  seen.set(Print("hello"), 2)
  seen.set(CursorUp(3), 3)
  seen.set(HideCursor, 4)
  assert_eq(seen.length(), 3)
  assert_eq(seen.get(HideCursor), Some(4))
  assert_eq(seen.get(Print("hello")), Some(2))
  assert_eq(seen.get(ShowCursor), None)
}

///|
test "command and flag hashes agree with Eq" {
  let command : @tty.Command = SetCursorPosition(row=3, col=4)
  let first = Hasher()
  first.combine(command)
  let second = Hasher()
  second.combine(command)
  assert_eq(second.finalize(), first.finalize())
  let flags = Hasher()
  flags.combine(@tty.KeyboardEnhancementFlags::full())
  let same_flags = Hasher()
  same_flags.combine(@tty.KeyboardEnhancementFlags::full())
  assert_eq(same_flags.finalize(), flags.finalize())
}

///|
test "kitty graphics commands compare hash and debug print" {
  let transmit : @tty.Command = TransmitKittyImage(
    Direct(b"abc"),
    format=Png,
    options=TransmitOptions(image_id=7U),
  )
  let display : @tty.Command = DisplayKittyImage(
    @graphics.ImageSource::file("/tmp/a.png"),
    format=Png,
    options=TransmitOptions(image_id=7U),
    placement=Placement(columns=10, rows=5, move_cursor=false),
  )
  let place : @tty.Command = PlaceKittyImage(
    image_id=Some(7U),
    image_number=None,
    placement=Placement(placement_id=2U, z_index=-1),
    quiet=Silent,
  )
  let delete : @tty.Command = DeleteKittyImages(
    Image(id=7U, placement_id=Some(2U)),
    free_data=true,
    quiet=Silent,
  )
  let seen : Map[@tty.Command, Int32] = Map([])
  seen.set(transmit, 1)
  seen.set(display, 2)
  seen.set(place, 3)
  seen.set(delete, 4)
  assert_eq(seen.length(), 4)
  assert_eq(seen.get(transmit), Some(1))
  assert_eq(seen.get(delete), Some(4))
  debug_inspect(
    delete,
    content=(
      #|DeleteKittyImages(
      #|  Image(id=7, placement_id=Some(2)),
      #|  free_data=true,
      #|  quiet=Silent,
      #|)
    ),
  )
}
