///|
async fn main {
  let tty = @tty.Tty::open()
  defer tty.close()
  tty.with_raw_mode(() => {
    @stdio.stdout.write("ready\n")
    @async.with_timeout(5000, () => {
      while tty.read_event() is Some(event) {
        match event {
          Resize(size) => {
            @stdio.stdout.write("resize: rows=\{size.rows} cols=\{size.cols}\n")
            break
          }
          Input(_) => {
            @stdio.stdout.write("armed\n")
            continue
          }
        }
      }
    }) catch {
      _ => @stdio.stdout.write("timeout\n")
    }
  })
}
