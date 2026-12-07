///|
/// Wasm controlling-terminal backend backed by `internal/sidecar`.
type Backend = @sidecar.Sidecar

///|
async fn open_backend() -> Backend {
  @sidecar.open()
}

///|
async fn open_tty() -> Tty {
  new_tty(open_backend())
}

///|
#warnings("-unused_error_type")
fn backend_size(backend : Backend) -> (Int32, Int32) raise @os_error.OSError {
  backend.size()
}

///|
async fn backend_enter_raw_mode(backend : Backend) -> Unit {
  backend.set_raw(true)
}

///|
async fn backend_leave_raw_mode(backend : Backend) -> Unit nocancel {
  @async.protect_from_cancel(() => backend.set_raw(false))
}

///|
async fn backend_close(backend : Backend) -> Unit nocancel {
  backend.close()
  backend.wait()
}

///|
async fn backend_write(backend : Backend, bytes : BytesView) -> Unit {
  backend.write(bytes)
}

///|
impl @input.ByteReader for Tty with fn read_into(self, dst) {
  self.backend.read_into(dst) catch {
    @sidecar.Resized => raise Resized
    err => raise err
  }
}
