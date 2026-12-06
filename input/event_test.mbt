///|
test "KeyModifiers fields are readable and pattern-matchable" {
  let modifiers = @input.KeyModifiers(ctrl=true, alt=true)
  assert_true(modifiers.ctrl)
  assert_true(modifiers.alt)
  assert_false(modifiers.shift)
  assert_true(modifiers is { ctrl: true, .. })
}

///|
test "KeyEventState fields are readable and pattern-matchable" {
  let state = @input.KeyEventState(keypad=true)
  assert_true(state.keypad)
  assert_false(state.caps_lock)
  assert_true(state is { keypad: true, .. })
}

///|
test "KeyModifiers is_empty tracks every modifier" {
  assert_true(@input.KeyModifiers().is_empty())
  assert_false(@input.KeyModifiers(shift=true).is_empty())
  assert_false(@input.KeyModifiers(alt=true).is_empty())
  assert_false(@input.KeyModifiers(ctrl=true).is_empty())
  assert_false(@input.KeyModifiers(meta=true).is_empty())
  assert_false(@input.KeyModifiers(super_=true).is_empty())
  assert_false(@input.KeyModifiers(hyper=true).is_empty())
}

///|
test "KeyModifiers hash agrees with Eq" {
  let hasher = Hasher()
  hasher.combine(@input.KeyModifiers(ctrl=true, alt=true))
  let expected = hasher.finalize()
  let same = Hasher()
  same.combine(@input.KeyModifiers(ctrl=true, alt=true))
  assert_eq(same.finalize(), expected)
}

///|
test "KeyCode works as a map key" {
  let bindings : Map[@input.KeyCode, String] = Map([])
  bindings.set(Char('a'), "insert")
  bindings.set(Enter, "submit")
  bindings.set(Char('a'), "overwrite")
  assert_eq(bindings.length(), 2)
  assert_eq(bindings.get(Char('a')), Some("overwrite"))
  assert_eq(bindings.get(Enter), Some("submit"))
  assert_eq(bindings.get(Tab), None)
}

///|
test "composite input values hash consistently with Eq" {
  let first = Hasher()
  first.combine(@input.KeyEvent(F5, modifiers=KeyModifiers(ctrl=true)))
  let second = Hasher()
  second.combine(@input.KeyEvent(F5, modifiers=KeyModifiers(ctrl=true)))
  assert_eq(second.finalize(), first.finalize())
  let events : Map[@input.InputEvent, String] = Map([])
  events.set(Paste("pasted"), "paste")
  events.set(FocusIn, "focus")
  assert_eq(events.length(), 2)
  assert_eq(events.get(Paste("pasted")), Some("paste"))
}
