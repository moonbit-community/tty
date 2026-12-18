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
  })
}
