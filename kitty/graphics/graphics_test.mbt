///|
test "file source and image source constructors" {
  let file = @graphics.FileSource("/tmp/sample.png")
  @debug.assert_eq(file.path, "/tmp/sample.png")
  @debug.assert_eq(file.offset, None)
  @debug.assert_eq(file.size, None)
  let slice = @graphics.ImageSource::file(
    "/tmp/frames.bin",
    offset=128L,
    size=4096L,
  )
  @debug.assert_eq(
    slice,
    File(FileSource("/tmp/frames.bin", offset=128L, size=4096L)),
  )
  let temp = @graphics.ImageSource::temp_file(
    "/tmp/tty-graphics-protocol-frame.png",
  )
  @debug.assert_eq(
    temp,
    TempFile(FileSource("/tmp/tty-graphics-protocol-frame.png")),
  )
}

///|
test "transmit options and placement defaults" {
  let options = @graphics.TransmitOptions()
  @debug.assert_eq(options.image_id, None)
  @debug.assert_eq(options.image_number, None)
  @debug.assert_eq(options.compressed, false)
  @debug.assert_eq(options.quiet, Silent)

  let placement = @graphics.Placement()
  @debug.assert_eq(placement.placement_id, None)
  @debug.assert_eq(placement.columns, None)
  @debug.assert_eq(placement.rows, None)
  @debug.assert_eq(placement.source_x, None)
  @debug.assert_eq(placement.source_y, None)
  @debug.assert_eq(placement.source_width, None)
  @debug.assert_eq(placement.source_height, None)
  @debug.assert_eq(placement.cell_x_offset, None)
  @debug.assert_eq(placement.cell_y_offset, None)
  @debug.assert_eq(placement.z_index, None)
  @debug.assert_eq(placement.move_cursor, true)
}

///|
test "graphics value types derive Hash and Debug" {
  let targets : Map[@graphics.DeleteTarget, Int32] = Map([])
  targets.set(All, 1)
  targets.set(Image(id=7U, placement_id=Some(2U)), 2)
  targets.set(AtCell(col=3, row=4), 3)
  targets.set(ZIndex(-1), 4)
  targets.set(All, 5)
  assert_eq(targets.length(), 4)
  assert_eq(targets.get(All), Some(5))
  assert_eq(targets.get(Image(id=7U, placement_id=Some(2U))), Some(2))

  let formats : Set[@graphics.ImageFormat] = Set([
    Png,
    Rgb(width=4, height=2),
    Rgba(width=4, height=2),
  ])
  assert_eq(formats.length(), 3)

  debug_inspect(
    @graphics.Placement(columns=20, rows=10, z_index=-1, move_cursor=false),
    content=(
      #|{
      #|  placement_id: None,
      #|  columns: Some(20),
      #|  rows: Some(10),
      #|  source_x: None,
      #|  source_y: None,
      #|  source_width: None,
      #|  source_height: None,
      #|  cell_x_offset: None,
      #|  cell_y_offset: None,
      #|  z_index: Some(-1),
      #|  move_cursor: false,
      #|}
    ),
  )
}
