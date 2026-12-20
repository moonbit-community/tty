///|
test "parse_png_path extracts optional positional path" {
  @debug.assert_eq(parse_png_path(["kitty_graphics"]), None)
  @debug.assert_eq(
    parse_png_path(["kitty_graphics", "/tmp/sample.png"]),
    Some("/tmp/sample.png"),
  )
  @debug.assert_eq(
    parse_png_path(["kitty_graphics", "--", "/tmp/sample.png"]),
    Some("/tmp/sample.png"),
  )
}

///|
test "procedural rgba gradient and rgb sprite sheet sizes and corners" {
  let rgba = generate_gradient_rgba()
  assert_eq(rgba.length(), GradientSize * GradientSize * 4)
  // Top-left border pixel is opaque white.
  @debug.assert_eq(rgba[:4], b"\xff\xff\xff\xff")

  let rgb = generate_sprite_rgb()
  assert_eq(rgb.length(), SpriteSize * SpriteSize * 3)
  // Interior of top-left (red) and bottom-right (gold) quadrants.
  let tl = (10 * SpriteSize + 10) * 3
  @debug.assert_eq(rgb[tl:tl + 3], b"\xdc\x44\x37")
  let br = (42 * SpriteSize + 42) * 3
  @debug.assert_eq(rgb[br:br + 3], b"\xfb\xbc\x05")
}

///|
test "clamp keeps floating coordinates in bounds" {
  assert_eq(clamp(0, 4, 10), 4)
  assert_eq(clamp(20, 4, 10), 10)
  assert_eq(clamp(7, 4, 10), 7)
  assert_eq(clamp(7, 4, 2), 4)
}
