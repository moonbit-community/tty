///|
test "color values compare structurally" {
  @debug.assert_eq(@color.Default, Default)
  @debug.assert_eq(@color.Basic(Red), Basic(Red))
  @debug.assert_eq(@color.Indexed(42), Indexed(42))
  @debug.assert_eq(@color.Rgb(1, 2, 3), Rgb(1, 2, 3))
  @debug.assert_eq(@color.Rgb16::{ red: 1, green: 2, blue: 3, }, {
    red: 1,
    green: 2,
    blue: 3,
  })
}

///|
test "color values work as map keys" {
  let seen : Map[@color.Color, String] = Map([])
  seen.set(Default, "default")
  seen.set(Basic(Red), "basic")
  seen.set(Rgb(1, 2, 3), "rgb")
  seen.set(Basic(Red), "basic again")
  assert_eq(seen.length(), 3)
  assert_eq(seen.get(Basic(Red)), Some("basic again"))
  assert_eq(seen.get(Rgb(1, 2, 3)), Some("rgb"))
  assert_eq(seen.get(Indexed(42)), None)
}

///|
test "Rgb16 hash agrees with Eq" {
  let first = Hasher()
  first.combine(@color.Rgb16::{ red: 1, green: 2, blue: 3, })
  let second = Hasher()
  second.combine(@color.Rgb16::{ red: 1, green: 2, blue: 3, })
  assert_eq(second.finalize(), first.finalize())
}
