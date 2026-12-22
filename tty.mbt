///|
/// Cursor position reported by the terminal.
///
/// Rows and columns are 1-based terminal coordinates.
#derive(Eq, Debug, Hash)
pub struct CursorPosition {
  row : Int32
  col : Int32
}

///|
/// Terminal event reported by the coordinated root `Tty` handle.
#derive(Eq, Debug, Hash)
pub(all) enum Event {
  Input(@public_input.InputEvent)
  Resize(WindowSize)
}

///|
/// Raised out of a backend read when a window resize arrives instead of input.
priv suberror Resized

///|
/// Coordinated controlling-terminal handle.
///
/// `Tty` owns the controlling terminal (via `moonbitlang/core/async/tty` on
/// native and `internal/sidecar` on wasm) and coordinates VT command output,
/// input decoding, resize notifications, and request/response protocols. It
/// does not model a screen.
struct Tty {
  backend : Backend
  // Decodes terminal input as VT bytes on every platform.
  reader : @input.EventReader
  pending_input : Array[@public_input.InputEvent]
  // Serializes output writes so a single `write` call lands on the terminal
  // atomically with respect to other concurrent writers.
  write_lock : @lock.Lock
  write_ctrl : @io.BinaryWriterController
  // A resize noticed while a request/response query owned the reader; it is
  // reported by the next `read_event`.
  mut resize_pending : Bool
}

///|
fn new_tty(backend : Backend) -> Tty {
  {
    backend,
    reader: @input.EventReader::new(),
    pending_input: [],
    write_lock: @lock.Lock::new(),
    write_ctrl: BinaryWriterController(),
    resize_pending: false,
  }
}

///|
/// Open the controlling terminal as one coordinated terminal handle.
///
/// On native this uses `moonbitlang/core/async/tty` and returns the shared
/// controlling-terminal handle for the running event loop; on wasm the terminal
/// is held by a sidecar process named by `TTY_SIDECAR` or embedded for the host
/// (see `sidecar/README.md`). Input, resize events and output all go through it.
///
/// Coordinate reads and terminal queries (`read_event`, `query_*`) from one
/// task, matching `moonbitlang/core/async/tty`. Concurrent output writes are
/// serialized through an internal write lock.
pub async fn Tty::open() -> Tty {
  open_tty()
}

///|
/// Close the terminal handle.
///
/// Restores raw mode if active and, on wasm, ends and reaps the sidecar.
pub async fn Tty::close(self : Self) -> Unit nocancel {
  backend_close(self.backend)
}

///|
/// Read the next root terminal event, or `None` on EOF.
///
/// `esc_timeout_ms` controls the short wait used to distinguish a standalone
/// Escape key from the start of a longer escape sequence. Coordinate calls to
/// `read_event` and `query_*` from one task.
pub async fn Tty::read_event(
  self : Self,
  esc_timeout_ms~ : Int32 = 50,
) -> Event? {
  if @async.is_being_cancelled() {
    @async.pause()
  }
  if self.pending_input.length() > 0 {
    return Some(Input(self.pending_input.remove(0)))
  }
  for ;; {
    if self.resize_pending {
      self.resize_pending = false
      return Some(Resize(self.window_size()))
    }
    try self.read_decoded_input_event(esc_timeout_ms) catch {
      Resized => self.resize_pending = true
      error => raise error
    } noraise {
      event => return event
    }
  }
}

///|
async fn Tty::read_decoded_input_event(
  self : Self,
  esc_timeout_ms : Int32,
) -> Event? {
  for ;; {
    match self.reader.read_event(self, esc_timeout_ms~) {
      Some(Input(event)) => return Some(Input(event))
      Some(CursorPosition(..)) => ()
      Some(KeyboardEnhancementFlags(_)) => ()
      Some(PrimaryDeviceAttributes(_)) => ()
      Some(DynamicColor(..)) => ()
      Some(KittyGraphicsResponse(..)) => ()
      Some(WindowPixelSize(..)) => ()
      Some(CellPixelSize(..)) => ()
      None => return None
    }
  }
}

///|
/// Next low-level stream event for request/response queries. A resize seen
/// meanwhile is kept for the next `read_event`.
async fn Tty::read_internal_event(
  self : Self,
  esc_timeout_ms~ : Int32 = 50,
) -> @input.Event? {
  for ;; {
    try self.reader.read_event(self, esc_timeout_ms~) catch {
      Resized => self.resize_pending = true
      error => raise error
    } noraise {
      event => return event
    }
  }
}

///|
/// Write bytes to the terminal output handle.
///
/// The write is serialized through an internal lock, so a single call lands on
/// the terminal atomically even when multiple tasks write concurrently. To make
/// a multi-call sequence atomic, assemble it into one buffer and issue a single
/// `write`.
pub impl @io.BinaryWriter for Tty

///|
impl @io.BinaryWriterImpl for Tty with fn name(_self) {
  "@tty.Tty"
}

///|
impl @io.BinaryWriterImpl for Tty with fn get_controller(self) {
  self.write_ctrl
}

///|
impl @io.BinaryWriterImpl for Tty with fn raw_write_impl(
  self,
  buf,
  offset~,
  len~,
) {
  self.write_lock.with_lock(() => {
    backend_write(self.backend, buf[offset:offset + len])
  })
  len
}

///|
impl @io.BinaryWriterImpl for Tty with fn flush_partial_data(self) {
  ignore(self)
}

///|
pub extend Tty with @io.BinaryWriter::{write, write_reader}

///|
/// Query the terminal cursor position.
///
/// The returned row and column are 1-based. User input received while waiting
/// for the terminal response is preserved for later `Tty::read_event` calls.
pub async fn Tty::query_cursor_position(
  self : Self,
  timeout_ms~ : Int32 = 50,
) -> CursorPosition? {
  @async.with_timeout_opt(timeout_ms, () => {
    self.write(@vt.request_cursor_position)
    for ;; {
      match self.read_internal_event() {
        Some(CursorPosition(row~, col~)) => return Some({ row, col, })
        Some(Input(event)) => self.pending_input.push(event)
        Some(KeyboardEnhancementFlags(_)) => ()
        Some(PrimaryDeviceAttributes(_)) => ()
        Some(DynamicColor(..)) => ()
        Some(KittyGraphicsResponse(..)) => ()
        Some(WindowPixelSize(..)) => ()
        Some(CellPixelSize(..)) => ()
        None => return None
      }
    }
  }).unwrap_or(None)
}

///|
/// Query whether the terminal supports the kitty keyboard protocol.
///
/// User input received while waiting for terminal responses is preserved for
/// later `Tty::read_event` calls.
pub async fn Tty::query_kitty_keyboard_support(
  self : Self,
  timeout_ms~ : Int32 = 50,
) -> Bool {
  @async.with_timeout_opt(timeout_ms, () => {
    self.write(@vt.query_keyboard_enhancement_flags)
    self.write(@vt.request_primary_device_attributes)
    for ;; {
      match self.read_internal_event() {
        Some(KeyboardEnhancementFlags(_)) => return true
        Some(PrimaryDeviceAttributes(_)) | None => return false
        Some(CursorPosition(..)) => ()
        Some(DynamicColor(..)) => ()
        Some(KittyGraphicsResponse(..)) => ()
        Some(WindowPixelSize(..)) => ()
        Some(CellPixelSize(..)) => ()
        Some(Input(event)) => self.pending_input.push(event)
      }
    }
  }).unwrap_or(false)
}

///|
/// Query the terminal default foreground color.
///
/// The returned RGB components are 16-bit values in the range `0..65535`.
/// User input received while waiting for the terminal response is preserved for
/// later `Tty::read_event` calls.
pub async fn Tty::query_default_foreground_color(
  self : Self,
  timeout_ms~ : Int32 = 50,
) -> @color.Rgb16? {
  self.query_dynamic_color(10, @vt.query_default_foreground_color, timeout_ms~)
}

///|
/// Query the terminal default background color.
///
/// The returned RGB components are 16-bit values in the range `0..65535`.
/// User input received while waiting for the terminal response is preserved for
/// later `Tty::read_event` calls.
pub async fn Tty::query_default_background_color(
  self : Self,
  timeout_ms~ : Int32 = 50,
) -> @color.Rgb16? {
  self.query_dynamic_color(11, @vt.query_default_background_color, timeout_ms~)
}

///|
/// Query the terminal text cursor color.
///
/// The returned RGB components are 16-bit values in the range `0..65535`.
/// User input received while waiting for the terminal response is preserved for
/// later `Tty::read_event` calls.
pub async fn Tty::query_cursor_color(
  self : Self,
  timeout_ms~ : Int32 = 50,
) -> @color.Rgb16? {
  self.query_dynamic_color(12, @vt.query_cursor_color, timeout_ms~)
}

///|
async fn Tty::query_dynamic_color(
  self : Self,
  expected_code : Int32,
  request : Bytes,
  timeout_ms~ : Int32,
) -> @color.Rgb16? {
  @async.with_timeout_opt(timeout_ms, () => {
    self.write(request)
    for ;; {
      match self.read_internal_event() {
        Some(DynamicColor(code~, red~, green~, blue~)) if code == expected_code =>
          return Some(@color.Rgb16::{ red, green, blue, })
        Some(DynamicColor(..)) => ()
        Some(CursorPosition(..)) => ()
        Some(KeyboardEnhancementFlags(_)) => ()
        Some(PrimaryDeviceAttributes(_)) => ()
        Some(KittyGraphicsResponse(..)) => ()
        Some(WindowPixelSize(..)) => ()
        Some(CellPixelSize(..)) => ()
        Some(Input(event)) => self.pending_input.push(event)
        None => return None
      }
    }
  }).unwrap_or(None)
}
