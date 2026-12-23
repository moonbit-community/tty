///|
async fn main {
  let tty = @tty.Tty::open()
  defer tty.close()
  tty.with_raw_mode(() => {
    match tty.query_cursor_position(timeout_ms=2000) {
      Some(pos) =>
        @stdio.stdout.text.write("cpr: row=\{pos.row} col=\{pos.col}\n")
      None => @stdio.stdout.text.write("cpr: none\n")
    }
    match tty.read_event() {
      Some(Input(Key({ code: Char(ch), .. }))) =>
        @stdio.stdout.text.write("after-cpr: char=\{ch}\n")
      other => @stdio.stdout.text.write("after-cpr: \{Repr(other)}\n")
    }
    let fg = tty.query_default_foreground_color(timeout_ms=2000)
    let bg = tty.query_default_background_color(timeout_ms=2000)
    let cur = tty.query_cursor_color(timeout_ms=2000)
    match (fg, bg, cur) {
      (Some(fg), Some(bg), Some(cur)) =>
        @stdio.stdout.text.write(
          "colors: fg=\{fg.red},\{fg.green},\{fg.blue} bg=\{bg.red},\{bg.green},\{bg.blue} cursor=\{cur.red},\{cur.green},\{cur.blue}\n",
        )
      _ => @stdio.stdout.text.write("colors: none\n")
    }
    match tty.read_event() {
      Some(Input(FocusIn)) =>
        @stdio.stdout.text.write("after-colors: focus-in\n")
      other => @stdio.stdout.text.write("after-colors: \{Repr(other)}\n")
    }
    let kitty_yes = tty.query_kitty_keyboard_support(timeout_ms=2000)
    @stdio.stdout.text.write("kitty-yes: \{kitty_yes}\n")
    match tty.read_event() {
      Some(Input(Key({ code: Char(ch), .. }))) =>
        @stdio.stdout.text.write("after-kitty: char=\{ch}\n")
      other => @stdio.stdout.text.write("after-kitty: \{Repr(other)}\n")
    }
    let kitty_no = tty.query_kitty_keyboard_support(timeout_ms=2000)
    @stdio.stdout.text.write("kitty-no: \{kitty_no}\n")
    let gfx_yes = tty.query_kitty_graphics_support(timeout_ms=2000)
    @stdio.stdout.text.write("gfx-yes: \{gfx_yes}\n")
    match tty.read_event() {
      Some(Input(Key({ code: Char(ch), .. }))) =>
        @stdio.stdout.text.write("after-gfx: char=\{ch}\n")
      other => @stdio.stdout.text.write("after-gfx: \{Repr(other)}\n")
    }
    let kitty_after_gfx = tty.query_kitty_keyboard_support(timeout_ms=2000)
    @stdio.stdout.text.write("kitty-after-gfx: \{kitty_after_gfx}\n")
    let gfx_no = tty.query_kitty_graphics_support(timeout_ms=2000)
    @stdio.stdout.text.write("gfx-no: \{gfx_no}\n")
    let gfx_err = tty.query_kitty_graphics_support(timeout_ms=2000)
    @stdio.stdout.text.write("gfx-err: \{gfx_err}\n")
    match tty.query_window_pixel_size(timeout_ms=2000) {
      Some(size) =>
        @stdio.stdout.text.write(
          "win-px: width=\{size.width} height=\{size.height}\n",
        )
      None => @stdio.stdout.text.write("win-px: none\n")
    }
    match tty.read_event() {
      Some(Input(Key({ code: Char(ch), .. }))) =>
        @stdio.stdout.text.write("after-win-px: char=\{ch}\n")
      other => @stdio.stdout.text.write("after-win-px: \{Repr(other)}\n")
    }
    match tty.query_cell_pixel_size(timeout_ms=2000) {
      Some(size) =>
        @stdio.stdout.text.write(
          "cell-px: width=\{size.width} height=\{size.height}\n",
        )
      None => @stdio.stdout.text.write("cell-px: none\n")
    }
    match tty.read_event() {
      Some(Input(Key({ code: Char(ch), .. }))) =>
        @stdio.stdout.text.write("after-cell-px: char=\{ch}\n")
      other => @stdio.stdout.text.write("after-cell-px: \{Repr(other)}\n")
    }
    match tty.query_window_pixel_size(timeout_ms=2000) {
      Some(size) =>
        @stdio.stdout.text.write(
          "win-px-none: width=\{size.width} height=\{size.height}\n",
        )
      None => @stdio.stdout.text.write("win-px-none: none\n")
    }
    match tty.query_cell_pixel_size(timeout_ms=2000) {
      Some(size) =>
        @stdio.stdout.text.write(
          "cell-px-zero: width=\{size.width} height=\{size.height}\n",
        )
      None => @stdio.stdout.text.write("cell-px-zero: none\n")
    }
    match tty.read_event() {
      Some(Input(Key({ code: Char(ch), .. }))) =>
        @stdio.stdout.text.write("after-cell-px-zero: char=\{ch}\n")
      other => @stdio.stdout.text.write("after-cell-px-zero: \{Repr(other)}\n")
    }
    tty.transmit_kitty_image(
      Direct(Bytes::make(3073, b'A')),
      format=Png,
      image_id=42U,
    )
    tty.display_kitty_image(
      Direct(b"abc"),
      format=Png,
      image_id=7U,
      placement=Placement(columns=4, rows=2, move_cursor=false),
    )
    tty.place_kitty_image(
      image_id=7U,
      placement=Placement(placement_id=1U, z_index=-1),
    )
    tty.delete_kitty_images(
      Image(id=7U, placement_id=Some(1U)),
      free_data=true,
    )
    tty.execute([
      TransmitKittyImage(
        Direct(b"\x01\x02\x03"),
        format=Rgb(width=1, height=1),
        options=TransmitOptions(image_id=8U, compressed=true),
      ),
      DeleteKittyImages(All, free_data=true, quiet=Silent),
    ])
    @stdio.stdout.text.write("gfx-writes: done\n")
  })
}
