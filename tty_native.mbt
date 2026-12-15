///|
/// Native controlling-terminal backend backed by `moonbitlang/core/async/tty`.
type Backend = @core_tty.Tty

///|
let native_tty : Ref[Tty?] = Ref(None)

///|
async fn open_backend() -> Backend {
  @core_tty.open()
}

///|
async fn open_tty() -> Tty {
  let backend = open_backend()
  if native_tty.val is Some(tty) && physical_equal(tty.backend, backend) {
    return tty
  }
  let tty = new_tty(backend)
  native_tty.val = Some(tty)
  tty
}

///|
fn backend_size(backend : Backend) -> (Int32, Int32) raise {
  backend.size()
}

///|
#warnings("-unused_async")
async fn backend_enter_raw_mode(backend : Backend) -> Unit {
  backend.enter_raw_mode()
}

///|
#warnings("-unused_async")
async fn backend_leave_raw_mode(backend : Backend) -> Unit nocancel {
  backend.leave_raw_mode()
}

///|
#warnings("-unused_async")
async fn backend_close(backend : Backend) -> Unit nocancel {
  backend.leave_raw_mode() catch {
    _ => ()
  }
}

///|
async fn backend_write(backend : Backend, bytes : BytesView) -> Unit {
  backend.write(bytes)
}

///|
impl @input.ByteReader for Tty with fn read_into(self, dst) {
  match self.backend.wait_resize() {
    Resize => raise Resized
    Input => self.backend.read_into(dst)
  }
}
