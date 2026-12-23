///|
/// Terminal window size in rows and columns.
#derive(Eq, Debug, Hash)
pub struct WindowSize {
  rows : Int32
  cols : Int32
}

///|
/// Terminal pixel dimensions (width and height in pixels).
#derive(Eq, Debug, Hash)
pub struct PixelSize {
  width : Int32
  height : Int32
}

///|
priv enum PixelSizeQuery {
  Window
  Cell
}

///|
/// The visible terminal window size.
pub fn Tty::window_size(self : Self) -> WindowSize raise {
  let (rows, cols) = backend_size(self.backend)
  { rows, cols, }
}

///|
/// Query the terminal text area size in pixels (`CSI 14 t`).
///
/// Sends `CSI 14 t` together with Primary Device Attributes (`CSI c`) so
/// terminals that ignore XTWINOPS still answer promptly. When the terminal
/// responds with `CSI 4 ; height ; width t`, the trailing Primary DA reply is
/// drained before returning so it cannot pollute subsequent terminal queries.
/// Returns `None` if the terminal does not support the query, reports a
/// non-positive size (`0`), reaches EOF, or times out. User input received
/// while waiting is preserved for later `Tty::read_event` calls.
pub async fn Tty::query_window_pixel_size(
  self : Self,
  timeout_ms~ : Int32 = 100,
) -> PixelSize? {
  self.query_pixel_size(
    @vt.query_window_pixel_size_with_da,
    Window,
    timeout_ms~,
  )
}

///|
/// Query the terminal character cell size in pixels (`CSI 16 t`).
///
/// Sends `CSI 16 t` together with Primary Device Attributes (`CSI c`) so
/// terminals that ignore XTWINOPS still answer promptly. When the terminal
/// responds with `CSI 6 ; height ; width t`, the trailing Primary DA reply is
/// drained before returning so it cannot pollute subsequent terminal queries.
/// Returns `None` if the terminal does not support the query, reports a
/// non-positive size (`0`), reaches EOF, or times out. User input received
/// while waiting is preserved for later `Tty::read_event` calls.
pub async fn Tty::query_cell_pixel_size(
  self : Self,
  timeout_ms~ : Int32 = 100,
) -> PixelSize? {
  self.query_pixel_size(@vt.query_cell_pixel_size_with_da, Cell, timeout_ms~)
}

///|
async fn Tty::query_pixel_size(
  self : Self,
  request : Bytes,
  kind : PixelSizeQuery,
  timeout_ms~ : Int32,
) -> PixelSize? {
  let mut result : PixelSize? = None
  ignore(
    @async.with_timeout_opt(timeout_ms, () => {
      self.write(request)
      for ;; {
        match self.read_internal_event() {
          Some(WindowPixelSize(width~, height~)) if kind is Window =>
            result = if width > 0 && height > 0 {
              Some({ width, height, })
            } else {
              None
            }
          Some(CellPixelSize(width~, height~)) if kind is Cell =>
            result = if width > 0 && height > 0 {
              Some({ width, height, })
            } else {
              None
            }
          Some(WindowPixelSize(..)) | Some(CellPixelSize(..)) => ()
          Some(PrimaryDeviceAttributes(_)) => return
          Some(CursorPosition(..)) => ()
          Some(KeyboardEnhancementFlags(_)) => ()
          Some(DynamicColor(..)) => ()
          Some(KittyGraphicsResponse(..)) => ()
          Some(Input(event)) => self.pending_input.push(event)
          None => return
        }
      }
    }),
  )
  result
}
