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
