///|
priv struct PipeSource(@core_io.MemoryPipeRead)

///|
impl @input.ByteReader for PipeSource with fn read_into(self, dst) {
  self.0.read_into(dst)
}

///|
priv struct PipeEvents {
  decoder : @input.EventReader
  source : PipeSource
}

///|
async fn PipeEvents::read_event(
  self : PipeEvents,
  esc_timeout_ms~ : Int32 = 50,
) -> @input.Event {
  guard self.decoder.read_event(self.source, esc_timeout_ms~) is Some(event) else {
    fail("unexpected eof")
  }
  event
}

///|
async fn PipeEvents::read_event_opt(
  self : PipeEvents,
  esc_timeout_ms~ : Int32 = 50,
) -> @input.Event? {
  self.decoder.read_event(self.source, esc_timeout_ms~)
}

///|
async fn with_input(bytes : Bytes, f : async (PipeEvents) -> Unit) -> Unit {
  @async.with_task_group() <| group => {
    let (reader, writer) = @core_io.memory_pipe()
    group.spawn_bg() <| () => {
      defer writer.close()
      writer.write(bytes[:])
    }
    f({ decoder: @input.EventReader::new(), source: PipeSource(reader), })
    reader.close()
  }
}

///|
async fn with_delayed_input(
  first : Bytes,
  second : Bytes,
  delay : Int32,
  f : async (PipeEvents) -> Unit,
) -> Unit {
  @async.with_task_group() <| group => {
    let (reader, writer) = @core_io.memory_pipe()
    group.spawn_bg() <| () => {
      defer writer.close()
      writer.write(first[:])
      @async.sleep(delay)
      writer.write(second[:])
    }
    f({ decoder: @input.EventReader::new(), source: PipeSource(reader), })
    reader.close()
  }
}

///|
fn input_key(key : @public_input.KeyEvent) -> @input.Event {
  Input(Key(key))
}

///|
fn input_unknown(bytes : Bytes) -> @input.Event {
  Input(Unknown(bytes))
}

///|
fn input_paste(text : String) -> @input.Event {
  Input(Paste(text))
}

///|
fn input_focus_in() -> @input.Event {
  Input(FocusIn)
}

///|
fn input_focus_out() -> @input.Event {
  Input(FocusOut)
}

///|
fn input_mouse(mouse : @public_input.MouseEvent) -> @input.Event {
  Input(Mouse(mouse))
}

///|
test "key modifier accessors" {
  let modifiers = @public_input.KeyModifiers(
    shift=true,
    alt=true,
    ctrl=true,
    meta=true,
    super_=true,
    hyper=true,
  )
  @debug.assert_eq(modifiers.shift(), true)
  @debug.assert_eq(modifiers.alt(), true)
  @debug.assert_eq(modifiers.ctrl(), true)
  @debug.assert_eq(modifiers.meta(), true)
  @debug.assert_eq(modifiers.super_(), true)
  @debug.assert_eq(modifiers.hyper(), true)
  let none = @public_input.KeyModifiers()
  @debug.assert_eq(none.shift(), false)
  @debug.assert_eq(none.alt(), false)
  @debug.assert_eq(none.ctrl(), false)
  @debug.assert_eq(none.meta(), false)
  @debug.assert_eq(none.super_(), false)
  @debug.assert_eq(none.hyper(), false)
}

///|
test "key event state accessors" {
  let state = @public_input.KeyEventState(
    keypad=true,
    caps_lock=true,
    num_lock=true,
  )
  @debug.assert_eq(state.keypad(), true)
  @debug.assert_eq(state.caps_lock(), true)
  @debug.assert_eq(state.num_lock(), true)
  let none = @public_input.KeyEventState()
  @debug.assert_eq(none.keypad(), false)
  @debug.assert_eq(none.caps_lock(), false)
  @debug.assert_eq(none.num_lock(), false)
}

///|
async test "cursor position response is a stream event" {
  with_input(b"\x1b[12;34R", events => {
    @debug.assert_eq(events.read_event(), CursorPosition(row=12, col=34))
  })
}

///|
async test "kitty keyboard enhancement flags response is a stream event" {
  with_input(b"\x1b[?0u\x1b[?15u", events => {
    @debug.assert_eq(events.read_event(), KeyboardEnhancementFlags(0))
    @debug.assert_eq(events.read_event(), KeyboardEnhancementFlags(15))
  })
}

///|
async test "decode kitty keyboard csi u key event kinds" {
  with_input(b"\x1b[97u\x1b[97;1:2u\x1b[97;1:3u", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), kind=Repeat, text="a")),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), kind=Release, text="a")),
    )
  })
}

///|
async test "decode kitty keyboard modifiers alternate keys and associated text" {
  with_input(b"\x1b[105;5u\x1b[61:43;6u\x1b[0;;229u\x1b[0;;101:769u", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('i'), modifiers=KeyModifiers(ctrl=true))),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(
        KeyEvent(
          Char('='),
          modifiers=KeyModifiers(shift=true, ctrl=true),
          shifted_code=Char('+'),
        ),
      ),
    )
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Text, text="å")))
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Text, text="e\u{0301}")),
    )
  })
}

///|
async test "invalid kitty keyboard csi u shapes remain unknown input" {
  with_input(
    b"\x1b[u\x1b[;5u\x1b[:43u\x1b[0u\x1b[1u\x1b[97:65;1u\x1b[97:0;1u\x1b[97::0u\x1b[97;0u\x1b[97;:2u\x1b[97;5:u\x1b[97;:u\x1b[97;5:2:9u\x1b[97:65:99:120u\x1b[97;1;65::66u\x1b[97;;10u\x1b[97;1;2;3u",
    events => {
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[;5u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[:43u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[0u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[1u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97:65;1u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97:0;1u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97::0u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97;0u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97;:2u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97;5:u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97;:u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97;5:2:9u"))
      @debug.assert_eq(
        events.read_event(),
        input_unknown(b"\x1b[97:65:99:120u"),
      )
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97;1;65::66u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97;;10u"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[97;1;2;3u"))
    },
  )
}

///|
async test "decode kitty keyboard functional keys state and extension event kinds" {
  with_input(b"\x1b[57400u\x1b[57444u\x1b[1;5:2A\x1b[3;5:3~", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Keypad1, state=KeyEventState(keypad=true), text="1")),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(
        KeyEvent(Modifier(LeftSuper), modifiers=KeyModifiers(super_=true)),
      ),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Up, modifiers=KeyModifiers(ctrl=true), kind=Repeat)),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(
        KeyEvent(Delete, modifiers=KeyModifiers(ctrl=true), kind=Release),
      ),
    )
  })
}

///|
async test "primary device attributes response is a stream event" {
  with_input(b"\x1b[?1;2c", events => {
    @debug.assert_eq(
      events.read_event(),
      PrimaryDeviceAttributes(b"\x1b[?1;2c"),
    )
  })
}

///|
async test "osc dynamic color responses are stream events" {
  with_input(
    b"\x1b]10;rgb:ffff/0000/7fff\x07\x1b]11;rgb:ff/00/80\x1b\\\x1b]12;rgb:f/0/abc\x07",
    events => {
      @debug.assert_eq(
        events.read_event(),
        DynamicColor(code=10, red=65535, green=0, blue=32767),
      )
      @debug.assert_eq(
        events.read_event(),
        DynamicColor(code=11, red=65535, green=0, blue=32896),
      )
      @debug.assert_eq(
        events.read_event(),
        DynamicColor(code=12, red=65535, green=0, blue=43978),
      )
    },
  )
}

///|
async test "invalid osc dynamic color shapes remain unknown input" {
  with_input(
    b"\x1b]10;?\x07\x1b]10;rgb:fffff/0/0\x07\x1b]13;rgb:ffff/0/0\x07\x1b]110;rgb:ffff/0/0\x07",
    events => {
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b]10;?\x07"))
      @debug.assert_eq(
        events.read_event(),
        input_unknown(b"\x1b]10;rgb:fffff/0/0\x07"),
      )
      @debug.assert_eq(
        events.read_event(),
        input_unknown(b"\x1b]13;rgb:ffff/0/0\x07"),
      )
      @debug.assert_eq(
        events.read_event(),
        input_unknown(b"\x1b]110;rgb:ffff/0/0\x07"),
      )
    },
  )
}

///|
async test "flush osc introducer as alt right bracket" {
  with_delayed_input(b"\x1b]", b"", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_key(KeyEvent(Char(']'), modifiers=KeyModifiers(alt=true))),
    )
  })
}

///|
async test "kitty graphics response is a stream event" {
  with_input(
    b"\x1b_Gi=31,I=7,p=4;OK\x1b\\\x1b_Gi=4294967295;OK\x1b\\\x1b_G;EINVAL\x1b\\",
    events => {
      @debug.assert_eq(
        events.read_event(),
        KittyGraphicsResponse(
          image_id=31U,
          image_number=7U,
          placement_id=4U,
          message="OK",
        ),
      )
      @debug.assert_eq(
        events.read_event(),
        KittyGraphicsResponse(
          image_id=4294967295U,
          image_number=0U,
          placement_id=0U,
          message="OK",
        ),
      )
      @debug.assert_eq(
        events.read_event(),
        KittyGraphicsResponse(
          image_id=0U,
          image_number=0U,
          placement_id=0U,
          message="EINVAL",
        ),
      )
    },
  )
}

///|
async test "invalid apc shapes remain unknown input" {
  with_input(
    b"\x1b_Xignored\x1b\\\x1b_Gbad;OK\x1b\\\x1b_Gi=4294967296;OK\x1b\\\x1b_Gi=1,;OK\x1b\\",
    events => {
      @debug.assert_eq(
        events.read_event(),
        input_unknown(b"\x1b_Xignored\x1b\\"),
      )
      @debug.assert_eq(
        events.read_event(),
        input_unknown(b"\x1b_Gbad;OK\x1b\\"),
      )
      @debug.assert_eq(
        events.read_event(),
        input_unknown(b"\x1b_Gi=4294967296;OK\x1b\\"),
      )
      @debug.assert_eq(
        events.read_event(),
        input_unknown(b"\x1b_Gi=1,;OK\x1b\\"),
      )
    },
  )
}

///|
async test "flush apc introducer as alt underscore" {
  with_delayed_input(b"\x1b_", b"", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_key(KeyEvent(Char('_'), modifiers=KeyModifiers(alt=true))),
    )
  })
}

///|
async test "unclosed apc at eof flushes unknown then returns None" {
  with_input(b"\x1b_Gi=31;OK", events => {
    @debug.assert_eq(
      events.read_event_opt(),
      Some(input_unknown(b"\x1b_Gi=31;OK")),
    )
    @debug.assert_eq(events.read_event_opt(), None)
  })
}

///|
async test "invalid private response shapes remain unknown input" {
  with_input(b"\x1b[?u\x1b[?1;2u\x1b[?c\x1b[?1;c", events => {
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[?u"))
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[?1;2u"))
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[?c"))
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[?1;c"))
  })
}

///|
async test "cursor position response can follow input event" {
  with_input(b"a\x1b[12;34R", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
    @debug.assert_eq(events.read_event(), CursorPosition(row=12, col=34))
  })
}

///|
async test "decode focus tracking reports" {
  with_input(b"\x1b[I\x1b[O\x1b[1I\x1b[?O", events => {
    @debug.assert_eq(events.read_event(), input_focus_in())
    @debug.assert_eq(events.read_event(), input_focus_out())
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[1I"))
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[?O"))
  })
}

///|
async test "decode printable ascii" {
  with_input(b"aA", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('A'), text="A")),
    )
  })
}

///|
async test "decode utf8 text" {
  with_input(b"\xc3\xa9\xe4\xbd\xa0\xf0\x9f\x98\x80", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('é'), text="é")),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('你'), text="你")),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('😀'), text="😀")),
    )
  })
}

///|
async test "decode split utf8 text" {
  with_delayed_input(b"\xe4", b"\xbd\xa0", 5, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=50),
      input_key(KeyEvent(Char('你'), text="你")),
    )
  })
}

///|
async test "decode invalid utf8 as unknown and leaves ascii buffered" {
  with_input(b"\xe4a", events => {
    @debug.assert_eq(events.read_event(), input_unknown(b"\xe4"))
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
  })
}

///|
async test "decode invalid utf8 lead byte" {
  with_input(b"\xffa", events => {
    @debug.assert_eq(events.read_event(), input_unknown(b"\xff"))
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
  })
}

///|
async test "decode malformed utf8 sequence" {
  with_input(b"\xe0\x80\x80a", events => {
    @debug.assert_eq(events.read_event(), input_unknown(b"\xe0\x80\x80"))
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
  })
}

///|
async test "flush incomplete utf8 as unknown" {
  with_delayed_input(b"\xe4", b"", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_unknown(b"\xe4"),
    )
  })
}

///|
async test "flush escape key" {
  with_delayed_input(b"\x1b", b"", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_key(KeyEvent(Escape)),
    )
  })
}

///|
async test "decode delayed escape exposes csi mouse tail as text" {
  with_delayed_input(b"\x1b", b"[3;71M", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_key(KeyEvent(Escape)),
    )
    for char in "[3;71M" {
      @debug.assert_eq(
        events.read_event(esc_timeout_ms=10),
        input_key(KeyEvent(Char(char), text=[char])),
      )
    }
  })
}

///|
async test "decode delayed escape exposes sgr mouse tail as text" {
  with_delayed_input(b"\x1b", b"[<3;71;12M", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_key(KeyEvent(Escape)),
    )
    for char in "[<3;71;12M" {
      @debug.assert_eq(
        events.read_event(esc_timeout_ms=10),
        input_key(KeyEvent(Char(char), text=[char])),
      )
    }
  })
}

///|
async test "decode delayed sgr mouse prefix consumes csi prefix as unknown" {
  with_delayed_input(b"\x1b[<", b"3;71;12M", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_unknown(b"\x1b[<"),
    )
    for char in "3;71;12M" {
      @debug.assert_eq(
        events.read_event(esc_timeout_ms=10),
        input_key(KeyEvent(Char(char), text=[char])),
      )
    }
  })
}

///|
async test "decode escape followed by non printable byte" {
  with_input(b"\x1b\x80", events => {
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b\x80"))
  })
}

///|
async test "decode split csi arrow" {
  with_delayed_input(b"\x1b[", b"A", 5, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=50),
      input_key(KeyEvent(Up)),
    )
  })
}

///|
async test "cancelled read_event preserves buffered bytes" {
  with_delayed_input(b"\x1b[", b"A", 50, events => {
    let result = @async.with_timeout_opt(10, () => {
      events.read_event(esc_timeout_ms=100)
    })
    @debug.assert_eq(result, None)
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=100),
      input_key(KeyEvent(Up)),
    )
  })
}

///|
async test "decode control bytes" {
  with_input(b"\n\t\x7f\x08\x00\x01\x1a\x1c\x1f", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('j'), modifiers=KeyModifiers(ctrl=true))),
    )
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Tab)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Backspace)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Backspace)))
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char(' '), modifiers=KeyModifiers(ctrl=true))),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), modifiers=KeyModifiers(ctrl=true))),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('z'), modifiers=KeyModifiers(ctrl=true))),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('4'), modifiers=KeyModifiers(ctrl=true))),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('7'), modifiers=KeyModifiers(ctrl=true))),
    )
  })
}

///|
async test "decode csi tilde key" {
  with_input(b"\x1b[3~", events => {
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Delete)))
  })
}

///|
async test "decode ss3 cursor and function keys" {
  with_input(b"\x1bOA\x1bOP", events => {
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Up)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(F1)))
  })
}

///|
async test "decode ss3 cursor variants" {
  with_input(b"\x1bOB\x1bOC\x1bOD\x1bOH\x1bOF", events => {
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Down)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Right)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Left)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Home)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(End)))
  })
}

///|
async test "decode ss3 function variants and unknown" {
  with_input(b"\x1bOQ\x1bOR\x1bOS\x1bOX", events => {
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(F2)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(F3)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(F4)))
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1bOX"))
  })
}

///|
async test "flush incomplete ss3 as unknown" {
  with_delayed_input(b"\x1bO", b"", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_unknown(b"\x1bO"),
    )
  })
}

///|
async test "decode ss3 before repeated escape" {
  with_delayed_input(b"\x1bO\x1b", b"", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_unknown(b"\x1bO"),
    )
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_key(KeyEvent(Escape)),
    )
  })
}

///|
async test "decode csi function and home end variants" {
  with_input(b"\x1b[1~\x1b[8~\x1b[15~\x1b[24~", events => {
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Home)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(End)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(F5)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(F12)))
  })
}

///|
async test "decode csi direct key variants" {
  with_input(b"\x1b[Z\x1b[B\x1b[C\x1b[D\x1b[H\x1b[F\x1b[Q\x1b[R\x1b[S", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Tab, modifiers=KeyModifiers(shift=true))),
    )
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Down)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Right)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Left)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Home)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(End)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(F2)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(F3)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(F4)))
  })
}

///|
async test "decode csi tilde variants" {
  with_input(
    b"\x1b[2~\x1b[5~\x1b[6~\x1b[11~\x1b[12~\x1b[13~\x1b[14~\x1b[17~\x1b[18~\x1b[19~\x1b[20~\x1b[21~\x1b[23~",
    events => {
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(Insert)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(PageUp)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(PageDown)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(F1)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(F2)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(F3)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(F4)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(F6)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(F7)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(F8)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(F9)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(F10)))
      @debug.assert_eq(events.read_event(), input_key(KeyEvent(F11)))
    },
  )
}

///|
async test "decode csi tilde key with empty modifier parameter" {
  with_input(b"\x1b[2;~", events => {
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Insert)))
  })
}

///|
async test "decode csi key modifiers" {
  with_input(b"\x1b[1;5A\x1b[3;5~\x1b[1;2P", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Up, modifiers=KeyModifiers(ctrl=true))),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Delete, modifiers=KeyModifiers(ctrl=true))),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(F1, modifiers=KeyModifiers(shift=true))),
    )
  })
}

///|
async test "decode legacy and kitty csi key modifier mappings separately" {
  with_input(b"\x1b[1;9A\x1b[3;9~\x1b[1;9:2A", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Up, modifiers=KeyModifiers(meta=true))),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Delete, modifiers=KeyModifiers(meta=true))),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Up, modifiers=KeyModifiers(super_=true), kind=Repeat)),
    )
  })
}

///|
async test "decode csi zero modifier as no modifiers" {
  with_input(b"\x1b[1;0A\x1b[3;0~", events => {
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Up)))
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Delete)))
  })
}

///|
async test "decode sgr mouse event kinds" {
  with_input(
    b"\x1b[<0;20;10M\x1b[<0;20;10m\x1b[<32;21;11M\x1b[<35;22;12M\x1b[<64;23;13M\x1b[<65;24;14M\x1b[<66;25;15M\x1b[<67;26;16M",
    events => {
      @debug.assert_eq(
        events.read_event(),
        input_mouse(MouseEvent(Press(Left), 10, 20)),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(MouseEvent(Release(Left), 10, 20)),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(MouseEvent(Drag(Left), 11, 21)),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(MouseEvent(Move, 12, 22)),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(MouseEvent(Scroll(Up), 13, 23)),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(MouseEvent(Scroll(Down), 14, 24)),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(MouseEvent(Scroll(Left), 15, 25)),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(MouseEvent(Scroll(Right), 16, 26)),
      )
    },
  )
}

///|
async test "decode sgr mouse buttons modifiers and optional trailing semicolon" {
  with_input(
    b"\x1b[<1;2;3M\x1b[<2;4;5M\x1b[<4;6;7M\x1b[<10;8;9M\x1b[<18;10;11M\x1b[<30;12;13;M",
    events => {
      @debug.assert_eq(
        events.read_event(),
        input_mouse(MouseEvent(Press(Middle), 3, 2)),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(MouseEvent(Press(Right), 5, 4)),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(
          MouseEvent(Press(Left), 7, 6, modifiers=KeyModifiers(shift=true)),
        ),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(
          MouseEvent(Press(Right), 9, 8, modifiers=KeyModifiers(alt=true)),
        ),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(
          MouseEvent(Press(Right), 11, 10, modifiers=KeyModifiers(ctrl=true)),
        ),
      )
      @debug.assert_eq(
        events.read_event(),
        input_mouse(
          MouseEvent(
            Press(Right),
            13,
            12,
            modifiers=KeyModifiers(shift=true, alt=true, ctrl=true),
          ),
        ),
      )
    },
  )
}

///|
async test "decode invalid sgr mouse reports as unknown" {
  with_input(
    b"\x1b[<0;0;10M\x1b[<0;20;0M\x1b[<3;20;10M\x1b[<128;20;10M\x1b[<256;20;10M\x1b[<0;20M\x1b[<0;20;10;1M\x1b[<64;10;10m\x1b[<32;10;10m",
    events => {
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[<0;0;10M"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[<0;20;0M"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[<3;20;10M"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[<128;20;10M"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[<256;20;10M"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[<0;20M"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[<0;20;10;1M"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[<64;10;10m"))
      @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[<32;10;10m"))
    },
  )
}

///|
async test "decode csi m as unknown without consuming next input" {
  with_input(b"\x1b[Mabc", events => {
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[M"))
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('b'), text="b")),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('c'), text="c")),
    )
  })
}

///|
async test "decode alt key" {
  with_input(b"\x1bx\x1bX", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('x'), modifiers=KeyModifiers(alt=true))),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('X'), modifiers=KeyModifiers(alt=true))),
    )
  })
}

///|
async test "flush alt left bracket" {
  with_delayed_input(b"\x1b[", b"", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_key(KeyEvent(Char('['), modifiers=KeyModifiers(alt=true))),
    )
  })
}

///|
async test "flush incomplete csi as unknown" {
  with_delayed_input(b"\x1b[12;", b"", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_unknown(b"\x1b[12;"),
    )
  })
}

///|
async test "decode invalid csi parameter shapes as unknown" {
  with_input(b"\x1b[?~\x1b[?A\x1b[1;2;3A\x1b[1;2;3~\x1b[ 1\x1b[\x80", events => {
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[?~"))
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[?A"))
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[1;2;3A"))
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[1;2;3~"))
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[ 1"))
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[\x80"))
  })
}

///|
async test "decode unsupported csi final as unknown" {
  with_input(b"\x1b[1za", events => {
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[1z"))
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
  })
}

///|
async test "decode long csi grows event buffer" {
  with_input(b"\x1b[1234567890~a", events => {
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[1234567890~"))
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
  })
}

///|
async test "decode multiple events with repeated calls" {
  with_input(b"a\r", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
    @debug.assert_eq(events.read_event(), input_key(KeyEvent(Enter)))
  })
}

///|
async test "decode unsupported csi as unknown and leaves following bytes buffered" {
  with_input(b"\x1b[999~a", events => {
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[999~"))
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
  })
}

///|
async test "decode bracketed paste as one input event" {
  with_input(b"\x1b[200~hello\x1b[201~a", events => {
    @debug.assert_eq(events.read_event(), input_paste("hello"))
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
  })
}

///|
async test "decode bracketed paste payload without nested key parsing" {
  with_input(b"\x1b[200~o\x1b[2D\r\x1b[201~", events => {
    @debug.assert_eq(events.read_event(), input_paste("o\u{1B}[2D\r"))
  })
}

///|
async test "decode invalid utf8 bracketed paste as unknown" {
  with_input(b"\x1b[200~\xff\x1b[201~", events => {
    @debug.assert_eq(
      events.read_event(),
      input_unknown(b"\x1b[200~\xff\x1b[201~"),
    )
  })
}

///|
async test "decode delayed bracketed paste across chunks beyond esc timeout" {
  with_delayed_input(b"\x1b[200~hello", b" world\x1b[201~a", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_paste("hello world"),
    )
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_key(KeyEvent(Char('a'), text="a")),
    )
  })
}

///|
async test "decode bracketed paste with delayed closing marker" {
  with_delayed_input(b"\x1b[200~hello\x1b[20", b"1~", 50, events => {
    @debug.assert_eq(events.read_event(esc_timeout_ms=10), input_paste("hello"))
  })
}

///|
async test "cancelled bracketed paste preserves buffered bytes" {
  with_delayed_input(b"\x1b[200~hello", b" world\x1b[201~", 50, events => {
    let result = @async.with_timeout_opt(15, () => {
      events.read_event(esc_timeout_ms=10)
    })
    @debug.assert_eq(result, None)
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_paste("hello world"),
    )
  })
}

///|
async test "unclosed bracketed paste flushes as unknown on eof" {
  with_input(b"\x1b[200~hello", events => {
    @debug.assert_eq(
      events.read_event_opt(esc_timeout_ms=10),
      Some(input_unknown(b"\x1b[200~hello")),
    )
    @debug.assert_eq(events.read_event_opt(esc_timeout_ms=10), None)
  })
}

///|
async test "decode repeated escape as two escape events" {
  with_delayed_input(b"\x1b\x1b", b"", 50, events => {
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_key(KeyEvent(Escape)),
    )
    @debug.assert_eq(
      events.read_event(esc_timeout_ms=10),
      input_key(KeyEvent(Escape)),
    )
  })
}

///|
async test "decode win32-input-mode key reports" {
  with_input(b"\x1b[65;30;97;1;0;1_\x1b[38;72;0;1;264;1_", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Up, modifiers=KeyModifiers(ctrl=true))),
    )
  })
}

///|
async test "decode unmappable win32-input-mode key reports as unknown" {
  with_input(b"\x1b[16;42;0;1;16;1_\x1b[65;30;97_", events => {
    @debug.assert_eq(
      events.read_event(),
      input_unknown(b"\x1b[16;42;0;1;16;1_"),
    )
    @debug.assert_eq(events.read_event(), input_unknown(b"\x1b[65;30;97_"))
  })
}

///|
priv struct ChunkSource {
  chunks : Array[Bytes]
  mut chunk_index : Int32
  mut offset : Int32
  mut reads : Int32
}

///|
#warnings("-unused_async")
impl @input.ByteReader for ChunkSource with fn read_into(self, dst) {
  self.reads += 1
  while self.chunk_index < self.chunks.length() {
    let chunk = self.chunks[self.chunk_index]
    let remaining = chunk.length() - self.offset
    if remaining == 0 {
      self.chunk_index += 1
      self.offset = 0
      continue
    }
    let n = dst.length().min(remaining)
    for i in 0..<n {
      dst[i] = chunk[self.offset + i]
    }
    self.offset += n
    if self.offset == chunk.length() {
      self.chunk_index += 1
      self.offset = 0
    }
    return n
  }
  0
}

///|
async test "single read_into fills buffer for multiple events" {
  let source = {
    chunks: [b"\x1b[1;5Aa\x1b[200~hi\x1b[201~"],
    chunk_index: 0,
    offset: 0,
    reads: 0,
  }
  let decoder = @input.EventReader::new()
  @debug.assert_eq(
    decoder.read_event(source),
    Some(input_key(KeyEvent(Up, modifiers=KeyModifiers(ctrl=true)))),
  )
  @debug.assert_eq(
    decoder.read_event(source),
    Some(input_key(KeyEvent(Char('a'), text="a"))),
  )
  @debug.assert_eq(decoder.read_event(source), Some(input_paste("hi")))
  @debug.assert_eq(source.reads, 1)
}

///|
async test "long bracketed paste grows buffer across multiple read_into calls" {
  let payload = Bytes::make(200, b'x')
  let source = {
    chunks: [b"\x1b[200~", payload, b"\x1b[201~"],
    chunk_index: 0,
    offset: 0,
    reads: 0,
  }
  let decoder = @input.EventReader::new()
  @debug.assert_eq(
    decoder.read_event(source),
    Some(input_paste(String::make(200, 'x'))),
  )
}

///|
async test "eof on empty stream returns none" {
  let source = { chunks: [], chunk_index: 0, offset: 0, reads: 0, }
  let decoder = @input.EventReader::new()
  @debug.assert_eq(decoder.read_event(source), None)
  @debug.assert_eq(decoder.read_event(source), None)
  @debug.assert_eq(source.reads, 2)
}

///|
async test "eof after events returns none" {
  with_input(b"a\r", events => {
    @debug.assert_eq(
      events.read_event_opt(),
      Some(input_key(KeyEvent(Char('a'), text="a"))),
    )
    @debug.assert_eq(events.read_event_opt(), Some(input_key(KeyEvent(Enter))))
    @debug.assert_eq(events.read_event_opt(), None)
  })
}

///|
async test "eof mid-sequence flushes fallback event then returns none" {
  with_input(b"\x1b", events => {
    @debug.assert_eq(
      events.read_event_opt(esc_timeout_ms=50),
      Some(input_key(KeyEvent(Escape))),
    )
    @debug.assert_eq(events.read_event_opt(esc_timeout_ms=50), None)
  })
  with_input(b"\x1b[", events => {
    @debug.assert_eq(
      events.read_event_opt(esc_timeout_ms=50),
      Some(input_key(KeyEvent(Char('['), modifiers=KeyModifiers(alt=true)))),
    )
    @debug.assert_eq(events.read_event_opt(esc_timeout_ms=50), None)
  })
  with_input(b"\x1b]", events => {
    @debug.assert_eq(
      events.read_event_opt(esc_timeout_ms=50),
      Some(input_key(KeyEvent(Char(']'), modifiers=KeyModifiers(alt=true)))),
    )
    @debug.assert_eq(events.read_event_opt(esc_timeout_ms=50), None)
  })
  with_input(b"\x1bO", events => {
    @debug.assert_eq(
      events.read_event_opt(esc_timeout_ms=50),
      Some(input_unknown(b"\x1bO")),
    )
    @debug.assert_eq(events.read_event_opt(esc_timeout_ms=50), None)
  })
  with_input(b"\x1b[12;", events => {
    @debug.assert_eq(
      events.read_event_opt(esc_timeout_ms=50),
      Some(input_unknown(b"\x1b[12;")),
    )
    @debug.assert_eq(events.read_event_opt(esc_timeout_ms=50), None)
  })
  with_input(b"\xe4", events => {
    @debug.assert_eq(
      events.read_event_opt(esc_timeout_ms=50),
      Some(input_unknown(b"\xe4")),
    )
    @debug.assert_eq(events.read_event_opt(esc_timeout_ms=50), None)
  })
}

///|
async test "full-buffer unknown event bytes stay immutable across later reads" {
  // 64 bytes exact match for EventReaderInitialBufferCapacity: ESC [ + 61 '1' + 'z'
  let buf = FixedArray::make(64, b'1')
  buf[0] = b'\x1b'
  buf[1] = b'['
  buf[63] = b'z'
  let full_csi = buf.unsafe_reinterpret_as_bytes()
  let source = {
    chunks: [full_csi, b"x"],
    chunk_index: 0,
    offset: 0,
    reads: 0,
  }
  let decoder = @input.EventReader::new()
  let first = decoder.read_event(source)
  let second = decoder.read_event(source)
  @debug.assert_eq(second, Some(input_key(KeyEvent(Char('x'), text="x"))))
  @debug.assert_eq(first, Some(input_unknown(full_csi)))
}

///|
async test "cancelled reader does not consume prefetched event" {
  let source = { chunks: [b"ab"], chunk_index: 0, offset: 0, reads: 0, }
  let decoder = @input.EventReader::new()
  @debug.assert_eq(
    decoder.read_event(source),
    Some(input_key(KeyEvent(Char('a'), text="a"))),
  )
  let mut reached_read = false
  let mut completed_read = false
  @async.with_task_group() <| group => {
    let task = group.spawn(allow_failure=true, () => {
      ignore(@async.handle_cancellation(() => @async.sleep(50)))
      reached_read = true
      ignore(decoder.read_event(source))
      completed_read = true
    })
    @async.pause()
    task.cancel()
    try task.wait() catch {
      _ => ()
    } noraise {
      _ => ()
    }
  }
  @debug.assert_eq(reached_read, true)
  @debug.assert_eq(completed_read, false)
  @debug.assert_eq(
    decoder.read_event(source),
    Some(input_key(KeyEvent(Char('b'), text="b"))),
  )
}

///|
priv struct OneShotEofSource {
  // Each entry is either a chunk of bytes (`Some`) or a one-shot EOF (`None`).
  steps : Array[Bytes?]
  mut index : Int32
  mut reads : Int32
}

///|
#warnings("-unused_async")
impl @input.ByteReader for OneShotEofSource with fn read_into(self, dst) {
  self.reads += 1
  guard self.index < self.steps.length() else { return 0 }
  let step = self.steps[self.index]
  self.index += 1
  match step {
    None => 0
    Some(chunk) => {
      let n = dst.length().min(chunk.length())
      for i in 0..<n {
        dst[i] = chunk[i]
      }
      n
    }
  }
}

///|
async test "one-shot eof after incomplete event is preserved for the next read" {
  let paste_source = {
    steps: [Some(b"\x1b[200~hello"), None, Some(b"a")],
    index: 0,
    reads: 0,
  }
  let paste_decoder = @input.EventReader::new()
  @debug.assert_eq(
    paste_decoder.read_event(paste_source, esc_timeout_ms=50),
    Some(input_unknown(b"\x1b[200~hello")),
  )
  @debug.assert_eq(paste_source.reads, 2)
  @debug.assert_eq(
    paste_decoder.read_event(paste_source, esc_timeout_ms=50),
    None,
  )
  // Pending EOF was delivered without reading past the one-shot EOF.
  @debug.assert_eq(paste_source.reads, 2)
  @debug.assert_eq(
    paste_decoder.read_event(paste_source, esc_timeout_ms=50),
    Some(input_key(KeyEvent(Char('a'), text="a"))),
  )
  @debug.assert_eq(paste_source.reads, 3)

  let esc_source = {
    steps: [Some(b"\x1b"), None, Some(b"x")],
    index: 0,
    reads: 0,
  }
  let esc_decoder = @input.EventReader::new()
  @debug.assert_eq(
    esc_decoder.read_event(esc_source, esc_timeout_ms=50),
    Some(input_key(KeyEvent(Escape))),
  )
  @debug.assert_eq(esc_source.reads, 2)
  @debug.assert_eq(esc_decoder.read_event(esc_source, esc_timeout_ms=50), None)
  @debug.assert_eq(esc_source.reads, 2)
  @debug.assert_eq(
    esc_decoder.read_event(esc_source, esc_timeout_ms=50),
    Some(input_key(KeyEvent(Char('x'), text="x"))),
  )
}

///|
async test "cancelled reader does not consume pending eof" {
  let source = { steps: [Some(b"\x1b"), None, Some(b"a")], index: 0, reads: 0, }
  let decoder = @input.EventReader::new()
  @debug.assert_eq(
    decoder.read_event(source, esc_timeout_ms=50),
    Some(input_key(KeyEvent(Escape))),
  )
  @async.with_task_group() <| group => {
    let task = group.spawn(allow_failure=true, () => {
      ignore(@async.handle_cancellation(() => @async.sleep(50)))
      ignore(decoder.read_event(source, esc_timeout_ms=50))
    })
    @async.pause()
    task.cancel()
    try task.wait() catch {
      _ => ()
    } noraise {
      _ => ()
    }
  }
  @debug.assert_eq(decoder.read_event(source, esc_timeout_ms=50), None)
  @debug.assert_eq(source.reads, 2)
}

///|
async test "decodes xtwinops window and cell pixel size responses" {
  with_input(b"\x1b[4;720;1280t\x1b[6;18;9t\x1b[4;0;0t\x1b[6;0;0t", events => {
    @debug.assert_eq(
      events.read_event(),
      WindowPixelSize(width=1280, height=720),
    )
    @debug.assert_eq(events.read_event(), CellPixelSize(width=9, height=18))
    @debug.assert_eq(events.read_event(), WindowPixelSize(width=0, height=0))
    @debug.assert_eq(events.read_event(), CellPixelSize(width=0, height=0))
    @debug.assert_eq(events.read_event_opt(), None)
  })
  with_input(b"a\x1b[4;600;800t\x1b[?1;2c", events => {
    @debug.assert_eq(
      events.read_event(),
      input_key(KeyEvent(Char('a'), text="a")),
    )
    @debug.assert_eq(
      events.read_event(),
      WindowPixelSize(width=800, height=600),
    )
    @debug.assert_eq(
      events.read_event(),
      PrimaryDeviceAttributes(b"\x1b[?1;2c"),
    )
    @debug.assert_eq(events.read_event_opt(), None)
  })
}

///|
async test "falls back to unknown for other or malformed xtwinops responses" {
  with_input(
    b"\x1b[8;24;80t\x1b[4;720t\x1b[4;720;1280;1t\x1b[4;;1280t\x1b[?4;720;1280t\x1b[4;720:1;1280t",
    events => {
      let first = events.read_event()
      let second = events.read_event()
      let third = events.read_event()
      let fourth = events.read_event()
      let fifth = events.read_event()
      let sixth = events.read_event()
      // Verify all returned Unknown byte payloads stay isolated after later reads.
      @debug.assert_eq(first, input_unknown(b"\x1b[8;24;80t"))
      @debug.assert_eq(second, input_unknown(b"\x1b[4;720t"))
      @debug.assert_eq(third, input_unknown(b"\x1b[4;720;1280;1t"))
      @debug.assert_eq(fourth, input_unknown(b"\x1b[4;;1280t"))
      @debug.assert_eq(fifth, input_unknown(b"\x1b[?4;720;1280t"))
      @debug.assert_eq(sixth, input_unknown(b"\x1b[4;720:1;1280t"))
      @debug.assert_eq(events.read_event_opt(), None)
    },
  )
}
