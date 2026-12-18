///|
async fn main {
  let tty = @tty.Tty::open()
  defer tty.close()
  tty.with_raw_mode(() => {
    @stdio.stdout.text.write("ready\n")
    @async.with_timeout(5000, () => {
      while tty.read_event() is Some(event) {
        match event {
          Resize(size) => {
            @stdio.stdout.text.write(
              "resize: rows=\{size.rows} cols=\{size.cols}\n",
            )
            break
          }
          Input(_) => {
            @stdio.stdout.text.write("armed\n")
            continue
          }
        }
      }
    }) catch {
      _ => @stdio.stdout.text.write("timeout\n")
    }
  })
}
