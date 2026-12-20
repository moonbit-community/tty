///|
const GradientImageId : UInt32 = 101U

///|
const SpriteImageId : UInt32 = 102U

///|
const FileImageId : UInt32 = 103U

///|
const FloatingPlacementId : UInt32 = 1U

///|
const GradientSize : Int32 = 128

///|
const SpriteSize : Int32 = 64

///|
const SpriteTileSize : Int32 = 32

///|
const FloatingCols : Int32 = 12

///|
const FloatingRows : Int32 = 6

///|
const PlayAreaTopRow : Int32 = 4

///|
const SpriteLabelRow : Int32 = 13

///|
const SpriteTileRow : Int32 = 14

///|
const SpriteTileCols : Int32 = 6

///|
const SpriteTileRows : Int32 = 3

///|
async fn main {
  let png_path = parse_png_path(@env.args())
  let tty = @tty.Tty::open()
  defer tty.close()
  tty.with_raw_mode(() => {
    if !tty.query_kitty_graphics_support(timeout_ms=200) {
      let out = @io.Utf8Writer(tty)
      out.write(
        "Terminal did not report Kitty Graphics Protocol support.\r\n" +
        "Try running this example in Kitty, Ghostty, or WezTerm.\r\n",
      )
      return
    }
    with_graphics_screen(tty, () => run_demo(tty, png_path))
  })
}

///|
async fn[T] with_graphics_screen(tty : @tty.Tty, f : async () -> T) -> T {
  tty.execute([EnterAltScreen, HideCursor, EraseDisplay])
  defer @async.protect_from_cancel(() => {
    tty.execute([
      DeleteKittyImages(All, free_data=true, quiet=Silent),
      ResetStyle,
      ShowCursor,
      LeaveAltScreen,
    ])
  })
  f()
}

///|
fn parse_png_path(args : Array[String]) -> String? {
  if args.length() <= 1 {
    return None
  }
  for arg in args[1:] {
    if arg != "--" && !arg.has_prefix("-") {
      return Some(arg)
    }
  }
  None
}

///|
fn clamp(value : Int32, min : Int32, max : Int32) -> Int32 {
  if max < min {
    min
  } else if value < min {
    min
  } else if value > max {
    max
  } else {
    value
  }
}

///|
/// Generate a 128x128 semi-transparent RGBA gradient badge with a subtle
/// checkerboard so layering (`z_index` above vs behind text) is immediately
/// visible.
fn generate_gradient_rgba() -> Bytes {
  let len = GradientSize * GradientSize * 4
  let buf = FixedArray::make(len, b'\x00')
  let mut i = 0
  for y in 0..<GradientSize {
    for x in 0..<GradientSize {
      let r = x * 255 / (GradientSize - 1)
      let g = y * 255 / (GradientSize - 1)
      let b = 255 - (x + y) * 127 / (GradientSize - 1)
      let border = x < 4 ||
        y < 4 ||
        x >= GradientSize - 4 ||
        y >= GradientSize - 4
      let checker = (x / 16 + y / 16) % 2 == 0
      if border {
        buf[i] = b'\xff'
        buf[i + 1] = b'\xff'
        buf[i + 2] = b'\xff'
        buf[i + 3] = b'\xff'
      } else {
        buf[i] = r.to_byte()
        buf[i + 1] = g.to_byte()
        buf[i + 2] = b.to_byte()
        buf[i + 3] = if checker { b'\xd8' } else { b'\xa8' }
      }
      i += 4
    }
  }
  buf.unsafe_reinterpret_as_bytes()
}

///|
/// Generate a 64x64 RGB 2x2 color-quadrant sprite sheet (Red, Green, Blue,
/// Gold) to upload once and display via four cropped `place_kitty_image` calls.
fn generate_sprite_rgb() -> Bytes {
  let len = SpriteSize * SpriteSize * 3
  let buf = FixedArray::make(len, b'\x00')
  let mut i = 0
  for y in 0..<SpriteSize {
    for x in 0..<SpriteSize {
      let left = x < SpriteTileSize
      let top = y < SpriteTileSize
      let local_x = x % SpriteTileSize
      let local_y = y % SpriteTileSize
      let edge = local_x < 2 ||
        local_y < 2 ||
        local_x >= SpriteTileSize - 2 ||
        local_y >= SpriteTileSize - 2
      let (r, g, b) = if edge {
        (240, 240, 240)
      } else if top && left {
        (220, 68, 55)
      } else if top && !left {
        (52, 168, 83)
      } else if !top && left {
        (66, 133, 244)
      } else {
        (251, 188, 5)
      }
      buf[i] = r.to_byte()
      buf[i + 1] = g.to_byte()
      buf[i + 2] = b.to_byte()
      i += 3
    }
  }
  buf.unsafe_reinterpret_as_bytes()
}

///|
priv struct DemoState {
  mut size : @tty.WindowSize
  mut row : Int32
  mut col : Int32
  mut above_text : Bool
  mut cleared : Bool
  png_path : String?
}

///|
fn DemoState::z_index(self : DemoState) -> Int32 {
  if self.above_text {
    1
  } else {
    -1
  }
}

///|
fn DemoState::clamp_floating(self : DemoState) -> Unit {
  let max_row = if self.size.rows > SpriteLabelRow - 2 {
    SpriteLabelRow - 1 - FloatingRows
  } else {
    self.size.rows - FloatingRows
  }
  let max_col = self.size.cols - FloatingCols
  self.row = clamp(self.row, PlayAreaTopRow, max_row)
  self.col = clamp(self.col, 2, max_col)
}

///|
async fn upload_assets(tty : @tty.Tty, png_path : String?) -> Unit {
  let compressed_rgba = @zlib.compress(generate_gradient_rgba())
  tty.transmit_kitty_image(
    Direct(compressed_rgba),
    format=Rgba(width=GradientSize, height=GradientSize),
    image_id=GradientImageId,
    compressed=true,
  )
  tty.transmit_kitty_image(
    Direct(generate_sprite_rgb()),
    format=Rgb(width=SpriteSize, height=SpriteSize),
    image_id=SpriteImageId,
  )
  if png_path is Some(path) {
    tty.transmit_kitty_image(
      @graphics.ImageSource::file(path),
      format=Png,
      image_id=FileImageId,
    )
  }
}

///|
fn push_status_commands(cmds : Array[@tty.Command], state : DemoState) -> Unit {
  let layer = if state.above_text { "above (z=1)" } else { "behind (z=-1)" }
  let vis = if state.cleared { "cleared (cached)" } else { "visible" }
  let file_note = match state.png_path {
    Some(path) => "  file=\{path}"
    None => ""
  }
  cmds.push(SetCursorPosition(row=1, col=1))
  cmds.push(EraseLineAll)
  cmds.push(SetBold)
  cmds.push(SetForeground(Basic(Cyan)))
  cmds.push(
    Print(
      "Kitty Graphics Demo  arrows/hjkl: move  z: layer  c: clear  r: restore  q: quit",
    ),
  )
  cmds.push(ResetStyle)
  cmds.push(SetCursorPosition(row=2, col=1))
  cmds.push(EraseLineAll)
  cmds.push(
    Print(
      "floating=(\{state.row},\{state.col})  layer=\{layer}  images=\{vis}\{file_note}",
    ),
  )
}

///|
fn push_text_backdrop_commands(cmds : Array[@tty.Command]) -> Unit {
  let lines : Array[String] = [
    "  TEXT LAYER: The floating 128x128 RGBA gradient (zlib compressed) starts here.",
    "  Press 'z' to toggle z_index between +1 (above text) and -1 (behind text).",
    "  Press arrows / h j k l to reposition it using delete(free_data=false) + place.",
    "  Press 'c' to clear placements while keeping terminal cache, then 'r' to restore.",
    "  ------------------------------------------------------------------------------",
    "  Sample text line behind/under the translucent Kitty Graphics placement.",
    "  0123456789 ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz",
  ]
  for idx, line in lines {
    let row = PlayAreaTopRow + idx
    cmds.push(SetCursorPosition(row~, col=1))
    cmds.push(EraseLineAll)
    cmds.push(Print(line))
  }
}

///|
fn push_sprite_and_file_commands(
  cmds : Array[@tty.Command],
  state : DemoState,
) -> Unit {
  cmds.push(SetCursorPosition(row=SpriteLabelRow, col=1))
  cmds.push(EraseLineAll)
  cmds.push(SetForeground(Basic(Yellow)))
  cmds.push(Print("2x2 RGB Sprite Sheet (1 transmit -> 4 cropped placements):"))
  cmds.push(ResetStyle)
  let quadrants : Array[(Int32, Int32)] = [
    (0, 0),
    (SpriteTileSize, 0),
    (0, SpriteTileSize),
    (SpriteTileSize, SpriteTileSize),
  ]
  for idx, quad in quadrants {
    let (sx, sy) = quad
    let col = 2 + idx * (SpriteTileCols + 2)
    cmds.push(SetCursorPosition(row=SpriteTileRow, col~))
    cmds.push(
      PlaceKittyImage(
        image_id=Some(SpriteImageId),
        image_number=None,
        placement=Placement(
          placement_id=(10 + idx).reinterpret_as_uint(),
          columns=SpriteTileCols,
          rows=SpriteTileRows,
          source_x=sx,
          source_y=sy,
          source_width=SpriteTileSize,
          source_height=SpriteTileSize,
          move_cursor=false,
        ),
        quiet=Silent,
      ),
    )
  }
  if state.png_path is Some(_) {
    let col = 2 + 4 * (SpriteTileCols + 2) + 2
    cmds.push(SetCursorPosition(row=SpriteLabelRow, col~))
    cmds.push(SetForeground(Basic(Green)))
    cmds.push(Print("Local PNG (t=f):"))
    cmds.push(ResetStyle)
    cmds.push(SetCursorPosition(row=SpriteTileRow, col~))
    cmds.push(
      PlaceKittyImage(
        image_id=Some(FileImageId),
        image_number=None,
        placement=Placement(
          placement_id=20U,
          columns=16,
          rows=6,
          move_cursor=false,
        ),
        quiet=Silent,
      ),
    )
  }
}

///|
fn push_floating_placement_command(
  cmds : Array[@tty.Command],
  state : DemoState,
) -> Unit {
  cmds.push(SetCursorPosition(row=state.row, col=state.col))
  cmds.push(
    PlaceKittyImage(
      image_id=Some(GradientImageId),
      image_number=None,
      placement=Placement(
        placement_id=FloatingPlacementId,
        columns=FloatingCols,
        rows=FloatingRows,
        z_index=state.z_index(),
        move_cursor=false,
      ),
      quiet=Silent,
    ),
  )
}

///|
async fn render_full(tty : @tty.Tty, state : DemoState) -> Unit {
  // Never emit `EraseDisplay` (CSI 2 J) after uploading images: both Kitty and
  // Ghostty treat ED2 as a full screen reset that evicts unplaced cached images.
  let cmds : Array[@tty.Command] = [
    BeginSynchronizedUpdate,
    DeleteKittyImages(All, free_data=false, quiet=Silent),
  ]
  for row in 1..<=state.size.rows {
    cmds.push(SetCursorPosition(row~, col=1))
    cmds.push(EraseLineAll)
  }
  push_status_commands(cmds, state)
  push_text_backdrop_commands(cmds)
  if !state.cleared {
    push_sprite_and_file_commands(cmds, state)
    push_floating_placement_command(cmds, state)
  }
  cmds.push(EndSynchronizedUpdate)
  tty.execute(cmds)
}

///|
async fn update_floating(tty : @tty.Tty, state : DemoState) -> Unit {
  let cmds : Array[@tty.Command] = [BeginSynchronizedUpdate]
  push_status_commands(cmds, state)
  if !state.cleared {
    cmds.push(
      DeleteKittyImages(
        Image(id=GradientImageId, placement_id=Some(FloatingPlacementId)),
        free_data=false,
        quiet=Silent,
      ),
    )
    push_floating_placement_command(cmds, state)
  }
  cmds.push(EndSynchronizedUpdate)
  tty.execute(cmds)
}

///|
async fn run_demo(tty : @tty.Tty, png_path : String?) -> Unit {
  let size = tty.window_size()
  let state : DemoState = {
    size,
    row: PlayAreaTopRow + 1,
    col: 14,
    above_text: true,
    cleared: false,
    png_path,
  }
  state.clamp_floating()
  upload_assets(tty, png_path)
  render_full(tty, state)
  while tty.read_event() is Some(event) {
    match event {
      Resize(new_size) => {
        state.size = new_size
        state.clamp_floating()
        render_full(tty, state)
      }
      Input(Key({ code: Char('q' | 'Q'), .. })) => break
      Input(Key({ code: Char('c' | 'C'), modifiers, .. })) if modifiers.ctrl =>
        break
      Input(Key({ code: Escape, .. })) => break
      Input(Key({ code: Char('z' | 'Z'), .. })) => {
        state.above_text = !state.above_text
        update_floating(tty, state)
      }
      Input(Key({ code: Char('c' | 'C'), .. })) => {
        state.cleared = true
        render_full(tty, state)
      }
      Input(Key({ code: Char('r' | 'R'), .. })) => {
        state.cleared = false
        render_full(tty, state)
      }
      Input(Key({ code: Up | Char('k' | 'K'), .. })) => {
        state.row -= 1
        state.clamp_floating()
        update_floating(tty, state)
      }
      Input(Key({ code: Down | Char('j' | 'J'), .. })) => {
        state.row += 1
        state.clamp_floating()
        update_floating(tty, state)
      }
      Input(Key({ code: Left | Char('h' | 'H'), .. })) => {
        state.col -= 2
        state.clamp_floating()
        update_floating(tty, state)
      }
      Input(Key({ code: Right | Char('l' | 'L'), .. })) => {
        state.col += 2
        state.clamp_floating()
        update_floating(tty, state)
      }
      Input(_) => ()
    }
  }
}
