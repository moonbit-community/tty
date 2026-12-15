///|
#cfg(target="native")
async fn verify_reopen() -> Unit {
  let first = @tty.Tty::open()
  let first_char = {
    defer first.close()
    first.enter_raw_mode()
    @stdio.stdout.text.write("reopen-ready\n")
    match first.read_event() {
      Some(Input(Key({ code: Char(ch), .. }))) => ch
      other => fail("unexpected first event: \{Repr(other)}")
    }
  }
  let second = @tty.Tty::open()
  defer second.close()
  guard physical_equal(first, second) else {
    fail("expected native Tty::open() to share one handle per event loop")
  }
  second.enter_raw_mode()
  let second_char = match second.read_event() {
    Some(Input(Key({ code: Char(ch), .. }))) => ch
    other => fail("unexpected second event: \{Repr(other)}")
  }
  guard first_char == 'a' && second_char == 'b' else {
    fail("unexpected reopen chars: \{first_char},\{second_char}")
  }
  @stdio.stdout.text.write("reopen: \{first_char},\{second_char} reopen-done\n")
}

///|
#cfg(target="wasm")
#warnings("-unused_async")
async fn verify_reopen() -> Unit {
  ()
}

///|
async fn main {
  let tty = @tty.Tty::open()
  defer tty.close()
  let size = tty.window_size()
  @stdio.stdout.text.write("open: ok\n")
  @stdio.stdout.text.write("rows: \{size.rows}\n")
  @stdio.stdout.text.write("cols: \{size.cols}\n")
  tty.write(b"open-write: ok\n")
  verify_reopen()
}
