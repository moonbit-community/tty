///|
/// Build win32-input-mode parameters `Vk ; Sc ; Uc ; Kd ; Cs ; Rc`.
fn report(
  vk~ : Int32 = 0,
  uc~ : Int32 = 0,
  kd~ : Int32 = 1,
  cs~ : Int32 = 0,
  rc~ : Int32 = 1,
) -> Array[Int32?] {
  [Some(vk), Some(0), Some(uc), Some(kd), Some(cs), Some(rc)]
}

///|
test "parse printable keys with text" {
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x41, uc='a'.to_int())),
    Some(KeyEvent(Char('a'), text="a")),
  )
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x41, uc='A'.to_int(), cs=0x0010)),
    Some(KeyEvent(Char('A'), modifiers=KeyModifiers(shift=true), text="A")),
  )
}

///|
test "parse key kinds" {
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x41, uc='a'.to_int(), rc=3)),
    Some(KeyEvent(Char('a'), kind=Repeat, text="a")),
  )
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x41, uc='a'.to_int(), kd=0)),
    Some(KeyEvent(Char('a'), kind=Release)),
  )
}

///|
test "parse modified printable keys" {
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x41, uc='a'.to_int(), cs=0x0002)),
    Some(KeyEvent(Char('a'), modifiers=KeyModifiers(alt=true), text="a")),
  )
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x41, uc=0x01, cs=0x0008)),
    Some(KeyEvent(Char('a'), modifiers=KeyModifiers(ctrl=true))),
  )
}

///|
test "parse ctrl keys without a character" {
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x20, cs=0x0008)),
    Some(KeyEvent(Char(' '), modifiers=KeyModifiers(ctrl=true))),
  )
  @debug.assert_eq(
    @win32.parse_key(report(vk=0xdb, uc=0x1b, cs=0x0008)),
    Some(KeyEvent(Escape, modifiers=KeyModifiers(ctrl=true))),
  )
}

///|
test "parse AltGr text without modifiers" {
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x51, uc='@'.to_int(), cs=0x0001 | 0x0008)),
    Some(KeyEvent(Char('@'), text="@")),
  )
}

///|
test "parse named keys" {
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x26, cs=0x0100)),
    Some(KeyEvent(Up)),
  )
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x25, cs=0x0100 | 0x0008)),
    Some(KeyEvent(Left, modifiers=KeyModifiers(ctrl=true))),
  )
  @debug.assert_eq(@win32.parse_key(report(vk=0x70)), Some(KeyEvent(F1)))
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x0d, uc='\r'.to_int())),
    Some(KeyEvent(Enter)),
  )
}

///|
test "parse keypad keys" {
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x61, uc='1'.to_int(), cs=0x0020)),
    Some(KeyEvent(Keypad1, state=KeyEventState(keypad=true, num_lock=true))),
  )
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x0d, uc='\r'.to_int(), cs=0x0100)),
    Some(KeyEvent(KeypadEnter, state=KeyEventState(keypad=true))),
  )
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x23)),
    Some(KeyEvent(End, state=KeyEventState(keypad=true))),
  )
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x23, cs=0x0100)),
    Some(KeyEvent(End)),
  )
}

///|
test "parse defaults and malformed reports" {
  @debug.assert_eq(
    @win32.parse_key([Some(0x26), None, None, Some(1), None, None]),
    Some(KeyEvent(Up, state=KeyEventState(keypad=true))),
  )
  @debug.assert_eq(@win32.parse_key(report(vk=0x10, cs=0x0010)), None)
  @debug.assert_eq(@win32.parse_key([Some(0x26), Some(0), Some(0)]), None)
}

///|
test "parse conhost NUL as ctrl space" {
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x32, cs=0x0008 | 0x0010)),
    Some(KeyEvent(Char(' '), modifiers=KeyModifiers(ctrl=true))),
  )
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x32, cs=0x0008 | 0x0010 | 0x0002)),
    Some(KeyEvent(Char(' '), modifiers=KeyModifiers(ctrl=true, alt=true))),
  )
  @debug.assert_eq(
    @win32.parse_key(report(vk=0x32, uc='2'.to_int())),
    Some(KeyEvent(Char('2'), text="2")),
  )
}

///|
test "parse full code points in Uc" {
  @debug.assert_eq(
    @win32.parse_key(report(vk=0xe7, uc=0x1f600, cs=0x0002)),
    Some(
      KeyEvent(
        Char('\u{1F600}'),
        modifiers=KeyModifiers(alt=true),
        text="\u{1F600}",
      ),
    ),
  )
}
