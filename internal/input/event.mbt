///|
/// Terminal stream event decoded from the input byte stream.
///
/// Terminal replies are part of the byte stream and may be interleaved with
/// user input.
#derive(Eq, Debug)
pub(all) enum Event {
  Input(@public_input.InputEvent)
  CursorPosition(row~ : Int32, col~ : Int32)
  KeyboardEnhancementFlags(Int32)
  PrimaryDeviceAttributes(Bytes)
  DynamicColor(code~ : Int32, red~ : Int32, green~ : Int32, blue~ : Int32)
  KittyGraphicsResponse(
    image_id~ : UInt32,
    image_number~ : UInt32,
    placement_id~ : UInt32,
    message~ : String,
  )
  WindowPixelSize(width~ : Int32, height~ : Int32)
  CellPixelSize(width~ : Int32, height~ : Int32)
}
