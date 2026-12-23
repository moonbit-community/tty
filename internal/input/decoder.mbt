///|
const Esc : Byte = b'\x1b'

///|
const EventReaderInitialBufferCapacity : Int32 = 64

///|
/// Async byte source consumed by `EventReader::read_event`.
pub(open) trait ByteReader {
  /// Wait until at least one byte is available and read up to `dst.length()`
  /// bytes directly into `dst`, returning the number of bytes written (`0` on
  /// EOF).
  async fn read_into(Self, MutArrayView[Byte]) -> Int32
}

///|
/// Internal low-level terminal byte stream decoder.
///
/// Root `Tty` uses this to coordinate user input with terminal response
/// traffic.
struct EventReader {
  mut data : FixedArray[Byte]
  mut head : Int32
  mut read : Int32
  mut tail : Int32
  mut pending_eof : Bool
}

///|
/// Create an event reader with an empty decode window.
pub fn EventReader::new() -> EventReader {
  {
    data: FixedArray::make(EventReaderInitialBufferCapacity, b'\x00'),
    head: 0,
    read: 0,
    tail: 0,
    pending_eof: false,
  }
}

///|
/// Read one terminal stream event from `source`, or `None` on clean EOF.
///
/// `esc_timeout_ms` is the short wait used after an event has started to
/// disambiguate standalone Esc and incomplete multi-byte sequences. Once a
/// bracketed paste starts (`CSI 200 ~`), payload reading waits for `CSI 201 ~`
/// without applying `esc_timeout_ms`. If EOF arrives mid-sequence (including
/// inside an unclosed bracketed paste), the incomplete prefix is flushed as
/// its fallback event (`Escape`, `Alt+[`, `Alt+]`, or `Unknown`) and the next
/// call returns `None`.
pub async fn[R : ByteReader] EventReader::read_event(
  self : EventReader,
  source : R,
  esc_timeout_ms~ : Int32 = 50,
) -> Event? {
  if @async.is_being_cancelled() {
    @async.pause()
  }
  errdefer self.rollback()
  guard self.read_byte(source) is Some(byte) else {
    self.pending_eof = false
    return None
  }
  let event = if byte == Esc {
    read_escape(self, source, esc_timeout_ms)
  } else {
    Input(read_byte_event(self, source, byte, esc_timeout_ms))
  }
  self.commit()
  Some(event)
}

///|
async fn[R : ByteReader] EventReader::read_byte(
  self : EventReader,
  source : R,
) -> Byte? {
  if self.read == self.tail {
    if self.pending_eof || !self.fill(source) {
      return None
    }
  }
  let byte = self.data[self.read]
  self.read += 1
  Some(byte)
}

///|
async fn[R : ByteReader] EventReader::fill(
  self : EventReader,
  source : R,
) -> Bool {
  if self.tail == self.data.length() {
    self.ensure_capacity(1)
  }
  let n = source.read_into(self.data.mut_view(start=self.tail))
  if n <= 0 {
    self.pending_eof = true
    return false
  }
  self.tail += n
  true
}

///|
fn EventReader::unread_byte(self : EventReader) -> Unit {
  guard! self.read > self.head
  self.read -= 1
}

///|
fn EventReader::rollback(self : EventReader) -> Unit {
  self.read = self.head
}

///|
fn EventReader::view(self : EventReader) -> BytesView {
  self.data.unsafe_reinterpret_as_bytes()[self.head:self.read]
}

///|
/// Always allocate an independent `Bytes` copy for views backed by
/// `EventReader.data`. `BytesView::to_owned` returns the backing `Bytes`
/// without copying when a view spans the entire array, which would alias the
/// mutable decoder buffer across subsequent reads.
fn BytesView::copy_to_bytes(self : BytesView) -> Bytes {
  let bytes = FixedArray::make(self.length(), b'\x00')
  bytes.blit_from_bytesview(0, self)
  bytes.unsafe_reinterpret_as_bytes()
}

///|
fn EventReader::ensure_capacity(self : EventReader, extra : Int32) -> Unit {
  let required = self.tail + extra
  if required <= self.data.length() {
    return
  }
  let live = self.tail - self.head
  let compacted_required = live + extra
  if self.head > 0 && compacted_required <= self.data.length() {
    if live > 0 {
      self.data.blit_to(self.data, len=live, src_offset=self.head)
    }
    self.read -= self.head
    self.tail = live
    self.head = 0
    return
  }
  let mut capacity = self.data.length()
  if capacity == 0 {
    capacity = EventReaderInitialBufferCapacity
  }
  while capacity < compacted_required {
    capacity = capacity * 2
  }
  let data = FixedArray::make(capacity, b'\x00')
  if live > 0 {
    self.data.blit_to(data, len=live, src_offset=self.head)
  }
  self.data = data
  self.read -= self.head
  self.tail = live
  self.head = 0
}

///|
fn EventReader::commit(self : EventReader) -> Unit {
  if self.read == self.tail {
    if self.data.length() > EventReaderInitialBufferCapacity {
      self.data = FixedArray::make(EventReaderInitialBufferCapacity, b'\x00')
    }
    self.head = 0
    self.read = 0
    self.tail = 0
  } else {
    self.head = self.read
  }
}

///|
async fn[R : ByteReader] read_escape(
  reader : EventReader,
  source : R,
  esc_timeout_ms : Int32,
) -> Event {
  guard @async.with_timeout_opt(esc_timeout_ms, () => reader.read_byte(source))
    is Some(Some(byte)) else {
    Input(Key(KeyEvent(Escape)))
  }
  match byte {
    Esc => {
      reader.unread_byte()
      Input(Key(KeyEvent(Escape)))
    }
    b'[' => read_csi(reader, source, esc_timeout_ms~)
    b']' => read_osc(reader, source, esc_timeout_ms~)
    b'_' => read_apc(reader, source, esc_timeout_ms~)
    b'O' => Input(read_ss3(reader, source, esc_timeout_ms~))
    0x20..<0x7f as byte =>
      Input(
        Key(KeyEvent(Char(byte.to_char()), modifiers=KeyModifiers(alt=true))),
      )
    _ => Input(Unknown(reader.view().copy_to_bytes()))
  }
}

///|
async fn[R : ByteReader] read_apc(
  reader : EventReader,
  source : R,
  esc_timeout_ms~ : Int32,
) -> Event {
  for ;; {
    guard @async.with_timeout_opt(esc_timeout_ms, () => reader.read_byte(source))
      is Some(Some(byte)) else {
      return match reader.view() {
        [Esc, b'_'] =>
          Input(Key(KeyEvent(Char('_'), modifiers=KeyModifiers(alt=true))))
        _ => Input(Unknown(reader.view().copy_to_bytes()))
      }
    }
    if byte == Esc {
      guard @async.with_timeout_opt(esc_timeout_ms, () => {
          reader.read_byte(source)
        })
        is Some(Some(next)) else {
        return Input(Unknown(reader.view().copy_to_bytes()))
      }
      if next == b'\\' {
        return parse_apc(reader.view())
      }
      if next == Esc {
        reader.unread_byte()
      }
    }
  }
}

///|
fn parse_apc(apc : BytesView) -> Event {
  match apc {
    [Esc, b'_', b'G', .. payload, Esc, b'\\'] =>
      parse_kitty_graphics_response(apc, payload)
    _ => Input(Unknown(apc.copy_to_bytes()))
  }
}

///|
fn parse_kitty_graphics_response(apc : BytesView, payload : BytesView) -> Event {
  guard split_kitty_graphics_payload(payload) is Some((control, message)) else {
    return Input(Unknown(apc.copy_to_bytes()))
  }
  guard parse_kitty_graphics_control(control)
    is Some((image_id, image_number, placement_id)) else {
    return Input(Unknown(apc.copy_to_bytes()))
  }
  try @utf8.decode(message) catch {
    _ => Input(Unknown(apc.copy_to_bytes()))
  } noraise {
    message =>
      KittyGraphicsResponse(image_id~, image_number~, placement_id~, message~)
  }
}

///|
fn split_kitty_graphics_payload(payload : BytesView) -> (BytesView, BytesView)? {
  for i = 0, rest = payload {
    match rest {
      [b';', .. message] => break Some((payload[:i], message))
      [_, .. tail] => continue i + 1, tail
      [] => break None
    }
  }
}

///|
fn split_comma_field(view : BytesView) -> (BytesView, BytesView?) {
  for i = 0, rest = view {
    match rest {
      [b',', .. tail] => break (view[:i], Some(tail))
      [_, .. tail] => continue i + 1, tail
      [] => break (view, None)
    }
  }
}

///|
fn parse_kitty_graphics_control(
  control : BytesView,
) -> (UInt32, UInt32, UInt32)? {
  if control is [] {
    return Some((0U, 0U, 0U))
  }
  for rest = control, image_id = 0U, image_number = 0U, placement_id = 0U {
    let (field, tail) = split_comma_field(rest)
    guard parse_kitty_graphics_field(field) is Some((key, value)) else {
      break None
    }
    let (image_id, image_number, placement_id) = match key {
      b'i' => (value, image_number, placement_id)
      b'I' => (image_id, value, placement_id)
      b'p' => (image_id, image_number, value)
      _ => (image_id, image_number, placement_id)
    }
    match tail {
      Some(next) => continue next, image_id, image_number, placement_id
      None => break Some((image_id, image_number, placement_id))
    }
  }
}

///|
fn parse_kitty_graphics_field(field : BytesView) -> (Byte, UInt32)? {
  match field {
    [key, b'=', .. value] =>
      match parse_uint32_decimal(value) {
        Some(value) => Some((key, value))
        None => None
      }
    _ => None
  }
}

///|
fn parse_uint32_decimal(bytes : BytesView) -> UInt32? {
  guard bytes is [_, ..] else { return None }
  let mut value : UInt64 = 0UL
  for byte in bytes {
    match byte {
      b'0'..<=b'9' => {
        value = value * 10UL + (byte - b'0').to_uint64()
        if value > 0xFFFF_FFFFUL {
          return None
        }
      }
      _ => return None
    }
  }
  Some(value.to_uint())
}

///|
async fn[R : ByteReader] read_osc(
  reader : EventReader,
  source : R,
  esc_timeout_ms~ : Int32,
) -> Event {
  for ;; {
    guard @async.with_timeout_opt(esc_timeout_ms, () => reader.read_byte(source))
      is Some(Some(byte)) else {
      return match reader.view() {
        [Esc, b']'] =>
          Input(Key(KeyEvent(Char(']'), modifiers=KeyModifiers(alt=true))))
        _ => Input(Unknown(reader.view().copy_to_bytes()))
      }
    }
    match byte {
      b'\x07' => return parse_osc(reader.view())
      Esc => {
        guard @async.with_timeout_opt(esc_timeout_ms, () => {
            reader.read_byte(source)
          })
          is Some(Some(byte)) else {
          return Input(Unknown(reader.view().copy_to_bytes()))
        }
        if byte == b'\\' {
          return parse_osc(reader.view())
        }
      }
      _ => ()
    }
  }
}

///|
fn parse_osc(osc : BytesView) -> Event {
  match osc {
    [Esc, b']', .. body, b'\x07'] => parse_osc_body(osc, body)
    [Esc, b']', .. body, Esc, b'\\'] => parse_osc_body(osc, body)
    _ => Input(Unknown(osc.copy_to_bytes()))
  }
}

///|
fn parse_osc_body(osc : BytesView, body : BytesView) -> Event {
  match body {
    [.. b"10;rgb:", .. spec] => parse_dynamic_color(10, osc, spec)
    [.. b"11;rgb:", .. spec] => parse_dynamic_color(11, osc, spec)
    [.. b"12;rgb:", .. spec] => parse_dynamic_color(12, osc, spec)
    _ => Input(Unknown(osc.copy_to_bytes()))
  }
}

///|
fn parse_dynamic_color(
  code : Int32,
  osc : BytesView,
  spec : BytesView,
) -> Event {
  guard parse_xparse_rgb(spec) is Some((red, green, blue)) else {
    return Input(Unknown(osc.copy_to_bytes()))
  }
  DynamicColor(code~, red~, green~, blue~)
}

///|
fn parse_xparse_rgb(spec : BytesView) -> (Int32, Int32, Int32)? {
  guard parse_hex_color_component(spec, 0) is Some((red, offset)) else {
    return None
  }
  guard offset < spec.length() && spec[offset] == b'/' else { return None }
  guard parse_hex_color_component(spec, offset + 1) is Some((green, offset)) else {
    return None
  }
  guard offset < spec.length() && spec[offset] == b'/' else { return None }
  guard parse_hex_color_component(spec, offset + 1) is Some((blue, offset)) else {
    return None
  }
  guard offset == spec.length() else { return None }
  Some((red, green, blue))
}

///|
fn parse_hex_color_component(
  spec : BytesView,
  offset : Int32,
) -> (Int32, Int32)? {
  let mut index = offset
  let mut value = 0
  let mut length = 0
  for ;; {
    guard index < spec.length() else { break }
    guard hex_digit(spec[index]) is Some(digit) else { break }
    guard length < 4 else { return None }
    value = value * 16 + digit
    length += 1
    index += 1
  }
  guard length > 0 else { return None }
  let scaled = match length {
    1 => value * 0x1111
    2 => value * 0x0101
    3 => value * 65535 / 4095
    4 => value
    _ => return None
  }
  Some((scaled, index))
}

///|
fn hex_digit(byte : Byte) -> Int32? {
  match byte {
    b'0'..<=b'9' => Some(byte.to_int() - b'0'.to_int())
    b'a'..<=b'f' => Some(byte.to_int() - b'a'.to_int() + 10)
    b'A'..<=b'F' => Some(byte.to_int() - b'A'.to_int() + 10)
    _ => None
  }
}

///|
async fn[R : ByteReader] read_ss3(
  reader : EventReader,
  source : R,
  esc_timeout_ms~ : Int32,
) -> @public_input.InputEvent {
  guard @async.with_timeout_opt(esc_timeout_ms, () => reader.read_byte(source))
    is Some(Some(byte)) else {
    return Unknown(reader.view().copy_to_bytes())
  }
  if byte == Esc {
    reader.unread_byte()
    return Unknown(reader.view().copy_to_bytes())
  }
  ss3_event(reader.view())
}

///|
async fn[R : ByteReader] read_csi(
  reader : EventReader,
  source : R,
  esc_timeout_ms~ : Int32,
) -> Event {
  let mut seen_intermediate = false
  for ;; {
    guard @async.with_timeout_opt(esc_timeout_ms, () => reader.read_byte(source))
      is Some(Some(byte)) else {
      return match reader.view() {
        [Esc, b'['] =>
          Input(Key(KeyEvent(Char('['), modifiers=KeyModifiers(alt=true))))
        _ => Input(Unknown(reader.view().copy_to_bytes()))
      }
    }
    match byte {
      0x30..<0x40 if seen_intermediate =>
        break Input(Unknown(reader.view().copy_to_bytes()))
      0x30..<0x40 => ()
      0x20..<0x30 => seen_intermediate = true
      0x40..<0x7f =>
        break if is_bracketed_paste_start(reader.view()) {
          read_bracketed_paste(reader, source)
        } else {
          parse_csi(reader.view())
        }
      _ => break Input(Unknown(reader.view().copy_to_bytes()))
    }
  }
}

///|
fn is_bracketed_paste_start(csi : BytesView) -> Bool {
  match csi {
    [Esc, .. b"[200~"] => true
    _ => false
  }
}

///|
async fn[R : ByteReader] read_bracketed_paste(
  reader : EventReader,
  source : R,
) -> Event {
  for ;; {
    guard reader.read_byte(source) is Some(_) else {
      return Input(Unknown(reader.view().copy_to_bytes()))
    }
    if parse_bracketed_paste(reader.view()) is Some(event) {
      return event
    }
  }
}

///|
fn parse_bracketed_paste(paste : BytesView) -> Event? {
  match paste {
    [Esc, .. b"[200~", .. payload, Esc, .. b"[201~"] =>
      Some(
        try @utf8.decode(payload) catch {
          _ => Input(Unknown(paste.copy_to_bytes()))
        } noraise {
          text => Input(Paste(text))
        },
      )
    _ => None
  }
}

///|
fn ss3_event(ss3 : BytesView) -> @public_input.InputEvent {
  match ss3 {
    [Esc, b'O', b'A'] => Key(KeyEvent(Up))
    [Esc, b'O', b'B'] => Key(KeyEvent(Down))
    [Esc, b'O', b'C'] => Key(KeyEvent(Right))
    [Esc, b'O', b'D'] => Key(KeyEvent(Left))
    [Esc, b'O', b'H'] => Key(KeyEvent(Home))
    [Esc, b'O', b'F'] => Key(KeyEvent(End))
    [Esc, b'O', b'P'] => Key(KeyEvent(F1))
    [Esc, b'O', b'Q'] => Key(KeyEvent(F2))
    [Esc, b'O', b'R'] => Key(KeyEvent(F3))
    [Esc, b'O', b'S'] => Key(KeyEvent(F4))
    _ => Unknown(ss3.copy_to_bytes())
  }
}

///|
fn parse_csi(csi : BytesView) -> Event {
  match csi {
    [Esc, b'[', b'?', .. params, b'u'] =>
      parse_keyboard_enhancement_flags(csi, params)
    [Esc, b'[', b'?', .. params, b'c'] =>
      parse_primary_device_attributes(csi, params)
    [Esc, b'[', .. params, b'u'] => Input(parse_kitty_key(csi, params))
    [Esc, b'[', b'Z'] =>
      Input(Key(KeyEvent(Tab, modifiers=KeyModifiers(shift=true))))
    [Esc, b'[', b'I'] => Input(FocusIn)
    [Esc, b'[', b'O'] => Input(FocusOut)
    [Esc, b'[', b'<', .. params, b'M'] =>
      Input(parse_sgr_mouse(csi, params, false))
    [Esc, b'[', b'<', .. params, b'm'] =>
      Input(parse_sgr_mouse(csi, params, true))
    [Esc, b'[', .. params, b'~'] => Input(parse_csi_tilde_key(csi, params))
    [Esc, b'[', .. params, b'_'] =>
      Input(parse_win32_input_mode_key(csi, params))
    [Esc, b'[', .. params, final_byte] =>
      match final_byte {
        b'A' => Input(parse_csi_key(csi, params, Up))
        b'B' => Input(parse_csi_key(csi, params, Down))
        b'C' => Input(parse_csi_key(csi, params, Right))
        b'D' => Input(parse_csi_key(csi, params, Left))
        b'H' => Input(parse_csi_key(csi, params, Home))
        b'F' => Input(parse_csi_key(csi, params, End))
        b'P' => Input(parse_csi_key(csi, params, F1))
        b'Q' => Input(parse_csi_key(csi, params, F2))
        b'R' =>
          match @csi.parse_params(params) {
            Some(parsed) if parse_cursor_position_params(parsed)
              is Some((row, col)) => CursorPosition(row~, col~)
            _ => Input(parse_csi_key(csi, params, F3))
          }
        b'S' => Input(parse_csi_key(csi, params, F4))
        b't' => parse_window_ops_response(csi, params)
        _ => Input(Unknown(csi.copy_to_bytes()))
      }
    _ => Input(Unknown(csi.copy_to_bytes()))
  }
}

///|
fn parse_keyboard_enhancement_flags(
  csi : BytesView,
  params : BytesView,
) -> Event {
  guard @csi.parse_decimal(params) is Some(flags) else {
    return Input(Unknown(csi.copy_to_bytes()))
  }
  KeyboardEnhancementFlags(flags)
}

///|
fn parse_primary_device_attributes(
  csi : BytesView,
  params : BytesView,
) -> Event {
  if @csi.is_primary_device_attributes_params(params) {
    PrimaryDeviceAttributes(csi.copy_to_bytes())
  } else {
    Input(Unknown(csi.copy_to_bytes()))
  }
}

///|
fn parse_cursor_position_params(params : Array[Int32?]) -> (Int32, Int32)? {
  match params {
    [Some(row), Some(col)] if row >= 1 && col >= 1 => Some((row, col))
    _ => None
  }
}

///|
fn parse_window_ops_response(
  csi : BytesView,
  params_bytes : BytesView,
) -> Event {
  guard @csi.parse_params(params_bytes) is Some(params) else {
    return Input(Unknown(csi.copy_to_bytes()))
  }
  match params {
    [Some(4), Some(height), Some(width)] if height >= 0 && width >= 0 =>
      WindowPixelSize(width~, height~)
    [Some(6), Some(height), Some(width)] if height >= 0 && width >= 0 =>
      CellPixelSize(width~, height~)
    _ => Input(Unknown(csi.copy_to_bytes()))
  }
}

///|
fn parse_sgr_mouse(
  csi : BytesView,
  params_bytes : BytesView,
  release : Bool,
) -> @public_input.InputEvent {
  guard @csi.parse_params(params_bytes) is Some(params) else {
    return Unknown(csi.copy_to_bytes())
  }
  let parsed = match params {
    [Some(cb), Some(col), Some(row)] => Some((cb, col, row))
    [Some(cb), Some(col), Some(row), None] => Some((cb, col, row))
    _ => None
  }
  guard parsed is Some((cb, col, row)) else {
    return Unknown(csi.copy_to_bytes())
  }
  guard cb >= 0 && row >= 1 && col >= 1 else {
    return Unknown(csi.copy_to_bytes())
  }
  guard mouse_event_kind_from_cb(cb, release~) is Some(kind) else {
    return Unknown(csi.copy_to_bytes())
  }
  Mouse(MouseEvent(kind, row, col, modifiers=mouse_modifiers_from_cb(cb)))
}

///|
fn mouse_event_kind_from_cb(
  cb : Int32,
  release~ : Bool,
) -> @public_input.MouseEventKind? {
  if cb < 0 || cb > 127 {
    return None
  }
  let button = cb & 3
  let dragging = (cb & 32) != 0
  let wheel = (cb & 64) != 0
  if release {
    if wheel || dragging {
      return None
    }
    match button {
      0 => Some(Release(Left))
      1 => Some(Release(Middle))
      2 => Some(Release(Right))
      _ => None
    }
  } else if wheel {
    match button {
      0 => Some(Scroll(Up))
      1 => Some(Scroll(Down))
      2 => Some(Scroll(Left))
      3 => Some(Scroll(Right))
      _ => None
    }
  } else if dragging {
    match button {
      0 => Some(Drag(Left))
      1 => Some(Drag(Middle))
      2 => Some(Drag(Right))
      3 => Some(Move)
      _ => None
    }
  } else {
    match button {
      0 => Some(Press(Left))
      1 => Some(Press(Middle))
      2 => Some(Press(Right))
      _ => None
    }
  }
}

///|
fn mouse_modifiers_from_cb(cb : Int32) -> @public_input.KeyModifiers {
  KeyModifiers(shift=(cb & 4) != 0, alt=(cb & 8) != 0, ctrl=(cb & 16) != 0)
}

///|
fn parse_csi_key(
  csi : BytesView,
  params_bytes : BytesView,
  code : @public_input.KeyCode,
) -> @public_input.InputEvent {
  guard @csi.parse_subparams(params_bytes) is Some(params) else {
    return Unknown(csi.copy_to_bytes())
  }
  guard parse_csi_key_event(params, code) is Some(key) else {
    return Unknown(csi.copy_to_bytes())
  }
  Key(key)
}

///|
fn parse_csi_key_event(
  params : Array[Array[Int32?]],
  code : @public_input.KeyCode,
) -> @public_input.KeyEvent? {
  match params {
    [] | [[None | Some(1)]] | [[None | Some(1)], [None]] => Some(KeyEvent(code))
    [[None | Some(1)], [Some(modifier)]] =>
      Some(KeyEvent(code, modifiers=legacy_modifiers_from_param(modifier)))
    [[None | Some(1)], modifier_event] =>
      match @kitty.parse_modifier_report(modifier_event) {
        Some(report) => Some(report.key_event(code))
        None => None
      }
    _ => None
  }
}

///|
fn parse_csi_tilde_key(
  csi : BytesView,
  params_bytes : BytesView,
) -> @public_input.InputEvent {
  guard @csi.parse_subparams(params_bytes) is Some(params) else {
    return Unknown(csi.copy_to_bytes())
  }
  let key = match params {
    [[Some(code)]] =>
      match tilde_key_code(code) {
        Some(key_code) => @public_input.KeyEvent(key_code)
        None => return Unknown(csi.copy_to_bytes())
      }
    [[Some(code)], [None]] =>
      match tilde_key_code(code) {
        Some(key_code) => KeyEvent(key_code)
        None => return Unknown(csi.copy_to_bytes())
      }
    [[Some(code)], [Some(modifier)]] =>
      match tilde_key_code(code) {
        Some(key_code) =>
          KeyEvent(key_code, modifiers=legacy_modifiers_from_param(modifier))
        None => return Unknown(csi.copy_to_bytes())
      }
    [[Some(code)], modifier_event] =>
      match @kitty.parse_modifier_report(modifier_event) {
        Some(report) =>
          match tilde_key_code(code) {
            Some(key_code) => report.key_event(key_code)
            None => return Unknown(csi.copy_to_bytes())
          }
        None => return Unknown(csi.copy_to_bytes())
      }
    _ => return Unknown(csi.copy_to_bytes())
  }
  Key(key)
}

///|
fn tilde_key_code(code : Int32) -> @public_input.KeyCode? {
  match code {
    1 | 7 => Some(Home)
    2 => Some(Insert)
    3 => Some(Delete)
    4 | 8 => Some(End)
    5 => Some(PageUp)
    6 => Some(PageDown)
    11 => Some(F1)
    12 => Some(F2)
    13 => Some(F3)
    14 => Some(F4)
    15 => Some(F5)
    17 => Some(F6)
    18 => Some(F7)
    19 => Some(F8)
    20 => Some(F9)
    21 => Some(F10)
    23 => Some(F11)
    24 => Some(F12)
    _ => None
  }
}

///|
fn legacy_modifiers_from_param(param : Int32) -> @public_input.KeyModifiers {
  let bits = param - 1
  if bits <= 0 {
    KeyModifiers()
  } else {
    KeyModifiers(
      shift=(bits & 1) != 0,
      alt=(bits & 2) != 0,
      ctrl=(bits & 4) != 0,
      meta=(bits & 8) != 0,
    )
  }
}

///|
fn parse_kitty_key(
  csi : BytesView,
  params_bytes : BytesView,
) -> @public_input.InputEvent {
  guard @csi.parse_subparams(params_bytes) is Some(params) else {
    return Unknown(csi.copy_to_bytes())
  }
  match @kitty.parse_key(params) {
    Some(key) => Key(key)
    None => Unknown(csi.copy_to_bytes())
  }
}

///|
/// Parse a win32-input-mode key report, `CSI Vk ; Sc ; Uc ; Kd ; Cs ; Rc _`.
fn parse_win32_input_mode_key(
  csi : BytesView,
  params_bytes : BytesView,
) -> @public_input.InputEvent {
  guard @csi.parse_params(params_bytes) is Some(params) else {
    return Unknown(csi.copy_to_bytes())
  }
  match @win32.parse_key(params) {
    Some(key) => Key(key)
    None => Unknown(csi.copy_to_bytes())
  }
}

///|
async fn[R : ByteReader] read_byte_event(
  reader : EventReader,
  source : R,
  byte : Byte,
  esc_timeout_ms : Int32,
) -> @public_input.InputEvent {
  match byte {
    b'\r' => Key(KeyEvent(Enter))
    b'\n' => Key(KeyEvent(Char('j'), modifiers=KeyModifiers(ctrl=true)))
    b'\t' => Key(KeyEvent(Tab))
    b'\x7f' | b'\x08' => Key(KeyEvent(Backspace))
    b'\x00' => Key(KeyEvent(Char(' '), modifiers=KeyModifiers(ctrl=true)))
    0x01..<=0x1a =>
      Key(
        KeyEvent(
          Char((byte.to_int() - 1 + 'a'.to_int()).unsafe_to_char()),
          modifiers=KeyModifiers(ctrl=true),
        ),
      )
    0x1c..<=0x1f =>
      Key(
        KeyEvent(
          Char((byte.to_int() - 0x1c + '4'.to_int()).unsafe_to_char()),
          modifiers=KeyModifiers(ctrl=true),
        ),
      )
    0x20..<0x7f => {
      let char = byte.to_char()
      Key(KeyEvent(Char(char), text=[char]))
    }
    _ => read_utf8_text(reader, source, byte, esc_timeout_ms~)
  }
}

///|
async fn[R : ByteReader] read_utf8_text(
  reader : EventReader,
  source : R,
  first : Byte,
  esc_timeout_ms~ : Int32,
) -> @public_input.InputEvent {
  guard utf8_sequence_length(first) is Some(len) else {
    return Unknown([first])
  }
  for _ in 1..<len {
    guard @async.with_timeout_opt(esc_timeout_ms, () => reader.read_byte(source))
      is Some(Some(byte)) else {
      return Unknown(reader.view().copy_to_bytes())
    }
    if !is_utf8_continuation(byte) {
      reader.unread_byte()
      return Unknown(reader.view().copy_to_bytes())
    }
  }
  let bytes = reader.view().copy_to_bytes()
  try @utf8.decode(bytes) catch {
    _ => Unknown(bytes)
  } noraise {
    text => text_event(text)
  }
}

///|
fn text_event(text : String) -> @public_input.InputEvent {
  let mut count = 0
  let mut first = '\u{0}'
  for ch in text {
    if count == 0 {
      first = ch
    }
    count += 1
  }
  if count == 1 {
    Key(KeyEvent(Char(first), text~))
  } else {
    Key(KeyEvent(Text, text~))
  }
}

///|
fn utf8_sequence_length(first : Byte) -> Int32? {
  match first {
    0xc2..<=0xdf => Some(2)
    0xe0..<=0xef => Some(3)
    0xf0..<=0xf4 => Some(4)
    _ => None
  }
}

///|
fn is_utf8_continuation(byte : Byte) -> Bool {
  byte >= b'\x80' && byte <= b'\xbf'
}
