///|
/// Query whether the terminal supports the Kitty Graphics Protocol.
///
/// Sends an `a=q` direct-transfer query together with Primary Device
/// Attributes (`CSI c`) so terminals that ignore APC still reply promptly.
/// When the terminal responds with `OK`, the trailing Primary DA reply is
/// drained before returning so it cannot pollute subsequent terminal queries.
/// User input received while waiting is preserved for later `Tty::read_event`
/// calls.
pub async fn Tty::query_kitty_graphics_support(
  self : Self,
  timeout_ms~ : Int32 = 100,
) -> Bool {
  let mut supported : Bool? = None
  ignore(
    @async.with_timeout_opt(timeout_ms, () => {
      self.write(@vt.query_kitty_graphics_support_with_da)
      for ;; {
        match self.read_internal_event() {
          Some(
            KittyGraphicsResponse(
              image_id~,
              image_number=_,
              placement_id=_,
              message~,
            ),
          ) if image_id == @vt.kitty_graphics_query_image_id =>
            supported = Some(message == "OK")
          Some(KittyGraphicsResponse(..)) => ()
          Some(PrimaryDeviceAttributes(_)) => return
          Some(CursorPosition(..)) => ()
          Some(KeyboardEnhancementFlags(_)) => ()
          Some(DynamicColor(..)) => ()
          Some(WindowPixelSize(..)) => ()
          Some(CellPixelSize(..)) => ()
          Some(Input(event)) => self.pending_input.push(event)
          None => return
        }
      }
    }),
  )
  supported.unwrap_or(false)
}

///|
/// Transmit image data to the terminal without displaying it (`a=t`).
///
/// Use `image_id` or `image_number` so the uploaded image can later be shown
/// with `Tty::place_kitty_image` or freed with `Tty::delete_kitty_images`.
/// Defaults to `QuietMode::Silent` (`q=2`) so the terminal does not emit
/// unsolicited APC responses.
pub async fn Tty::transmit_kitty_image(
  self : Self,
  source : @graphics.ImageSource,
  format~ : @graphics.ImageFormat,
  image_id? : UInt32,
  image_number? : UInt32,
  compressed~ : Bool = false,
  quiet~ : @graphics.QuietMode = Silent,
) -> Unit {
  let options = @graphics.TransmitOptions(
    image_id?,
    image_number?,
    compressed~,
    quiet~,
  )
  self.write(@vt.transmit_kitty_image(source, format~, options~))
}

///|
/// Transmit and immediately display an image at the current cursor (`a=T`).
///
/// Defaults to `Placement()` (natural image dimensions, cursor advances past
/// the image) and `QuietMode::Silent` (`q=2`).
pub async fn Tty::display_kitty_image(
  self : Self,
  source : @graphics.ImageSource,
  format~ : @graphics.ImageFormat,
  image_id? : UInt32,
  image_number? : UInt32,
  compressed~ : Bool = false,
  placement~ : @graphics.Placement = Placement(),
  quiet~ : @graphics.QuietMode = Silent,
) -> Unit {
  let options = @graphics.TransmitOptions(
    image_id?,
    image_number?,
    compressed~,
    quiet~,
  )
  self.write(@vt.display_kitty_image(source, format~, options~, placement~))
}

///|
/// Place a previously transmitted image at the current cursor (`a=p`).
///
/// Identify the uploaded image by `image_id` (`i=`) or `image_number` (`I=`).
pub async fn Tty::place_kitty_image(
  self : Self,
  image_id? : UInt32,
  image_number? : UInt32,
  placement~ : @graphics.Placement = Placement(),
  quiet~ : @graphics.QuietMode = Silent,
) -> Unit {
  self.write(
    @vt.place_kitty_image(image_id?, image_number?, placement~, quiet~),
  )
}

///|
/// Delete Kitty Graphics image placements (`a=d`).
///
/// When `free_data` is `false` (default), placements are removed from the
/// screen while retaining uploaded image data in terminal memory. When
/// `free_data` is `true`, unreferenced image data is also freed.
pub async fn Tty::delete_kitty_images(
  self : Self,
  target : @graphics.DeleteTarget,
  free_data~ : Bool = false,
  quiet~ : @graphics.QuietMode = Silent,
) -> Unit {
  self.write(@vt.delete_kitty_images(target, free_data~, quiet~))
}
