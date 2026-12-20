///|
/// Image ID used for `Tty::query_kitty_graphics_support` (`a=q`).
///
/// Chosen as `2147483647` (`Int32::max_value`) so it avoids colliding with
/// typical small application image IDs while remaining safe for terminal
/// parsers that store IDs as signed 32-bit integers.
pub let kitty_graphics_query_image_id : UInt32 = 2147483647U

///|
/// Maximum raw byte count per direct-transfer chunk.
///
/// 3072 raw bytes base64-encode to exactly 4096 bytes with no padding on
/// non-final chunks, staying within the Kitty Graphics Protocol 4096-byte
/// chunk payload limit.
const KittyGraphicsRawChunkBytes : Int32 = 3072

///|
/// Kitty Graphics Protocol support query (`a=q`, 1x1 direct 24-bit RGB).
///
/// Reference: Kitty Graphics Protocol, "Querying support and available
/// transmission mediums".
pub let query_kitty_graphics_support : Bytes = bytes_from_buffer(
  64, write_query_kitty_graphics_support,
)

///|
/// Kitty Graphics Protocol support query followed immediately by Primary DA
/// (`CSI c`) so terminals that ignore APC still answer deterministically.
pub let query_kitty_graphics_support_with_da : Bytes = bytes_from_buffer(68, buf => {
  write_query_kitty_graphics_support(buf)
  buf.write_bytesview(request_primary_device_attributes)
})

///|
/// Write the Kitty Graphics Protocol support query (`a=q`) into `buf`.
pub fn write_query_kitty_graphics_support(buf : @buffer.Buffer) -> Unit {
  buf.write_bytesview(b"\x1b_Gi=")
  write_uint32(buf, kitty_graphics_query_image_id)
  buf.write_bytesview(b",s=1,v=1,a=q,t=d,f=24;AAAA\x1b\\")
}

///|
/// Encode a Kitty Graphics transmit-only command (`a=t`).
pub fn transmit_kitty_image(
  source : @kitty_graphics.ImageSource,
  format~ : @kitty_graphics.ImageFormat,
  options~ : @kitty_graphics.TransmitOptions,
) -> Bytes {
  bytes_from_buffer(transmit_size_hint(source), buf => {
    write_transmit_kitty_image(buf, source, format~, options~)
  })
}

///|
/// Write a Kitty Graphics transmit-only command (`a=t`) into `buf`.
pub fn write_transmit_kitty_image(
  buf : @buffer.Buffer,
  source : @kitty_graphics.ImageSource,
  format~ : @kitty_graphics.ImageFormat,
  options~ : @kitty_graphics.TransmitOptions,
) -> Unit {
  write_kitty_image_transfer(
    buf,
    b't',
    source,
    format~,
    options~,
    placement=None,
  )
}

///|
/// Encode a Kitty Graphics transmit-and-display command (`a=T`).
pub fn display_kitty_image(
  source : @kitty_graphics.ImageSource,
  format~ : @kitty_graphics.ImageFormat,
  options~ : @kitty_graphics.TransmitOptions,
  placement~ : @kitty_graphics.Placement,
) -> Bytes {
  bytes_from_buffer(transmit_size_hint(source) + 64, buf => {
    write_display_kitty_image(buf, source, format~, options~, placement~)
  })
}

///|
/// Write a Kitty Graphics transmit-and-display command (`a=T`) into `buf`.
pub fn write_display_kitty_image(
  buf : @buffer.Buffer,
  source : @kitty_graphics.ImageSource,
  format~ : @kitty_graphics.ImageFormat,
  options~ : @kitty_graphics.TransmitOptions,
  placement~ : @kitty_graphics.Placement,
) -> Unit {
  write_kitty_image_transfer(
    buf,
    b'T',
    source,
    format~,
    options~,
    placement=Some(placement),
  )
}

///|
/// Encode a Kitty Graphics placement command (`a=p`) for a previously
/// transmitted image.
pub fn place_kitty_image(
  image_id? : UInt32,
  image_number? : UInt32,
  placement~ : @kitty_graphics.Placement,
  quiet~ : @kitty_graphics.QuietMode,
) -> Bytes {
  bytes_from_buffer(96, buf => {
    write_place_kitty_image(buf, image_id?, image_number?, placement~, quiet~)
  })
}

///|
/// Write a Kitty Graphics placement command (`a=p`) into `buf`.
pub fn write_place_kitty_image(
  buf : @buffer.Buffer,
  image_id? : UInt32,
  image_number? : UInt32,
  placement~ : @kitty_graphics.Placement,
  quiet~ : @kitty_graphics.QuietMode,
) -> Unit {
  buf.write_bytesview(b"\x1b_Ga=p")
  write_quiet_field(buf, quiet)
  write_optional_positive_uint32_field(buf, b'i', image_id)
  write_optional_positive_uint32_field(buf, b'I', image_number)
  write_placement_fields(buf, placement)
  buf.write_bytesview(b"\x1b\\")
}

///|
/// Encode a Kitty Graphics delete command (`a=d`).
pub fn delete_kitty_images(
  target : @kitty_graphics.DeleteTarget,
  free_data~ : Bool,
  quiet~ : @kitty_graphics.QuietMode,
) -> Bytes {
  bytes_from_buffer(48, buf => {
    write_delete_kitty_images(buf, target, free_data~, quiet~)
  })
}

///|
/// Write a Kitty Graphics delete command (`a=d`) into `buf`.
pub fn write_delete_kitty_images(
  buf : @buffer.Buffer,
  target : @kitty_graphics.DeleteTarget,
  free_data~ : Bool,
  quiet~ : @kitty_graphics.QuietMode,
) -> Unit {
  buf.write_bytesview(b"\x1b_Ga=d,d=")
  match target {
    All => buf.write_byte(delete_selector(b'a', free_data))
    Image(id~, placement_id~) => {
      buf.write_byte(delete_selector(b'i', free_data))
      write_positive_uint32_field(buf, b'i', id)
      write_optional_positive_uint32_field(buf, b'p', placement_id)
    }
    ImageNumber(number~, placement_id~) => {
      buf.write_byte(delete_selector(b'n', free_data))
      write_positive_uint32_field(buf, b'I', number)
      write_optional_positive_uint32_field(buf, b'p', placement_id)
    }
    AtCursor => buf.write_byte(delete_selector(b'c', free_data))
    AtCell(col~, row~) => {
      buf.write_byte(delete_selector(b'p', free_data))
      write_positive_int32_field(buf, b'x', col)
      write_positive_int32_field(buf, b'y', row)
    }
    AtCellZ(col~, row~, z_index~) => {
      buf.write_byte(delete_selector(b'q', free_data))
      write_positive_int32_field(buf, b'x', col)
      write_positive_int32_field(buf, b'y', row)
      write_int32_field(buf, b'z', z_index)
    }
    Column(col) => {
      buf.write_byte(delete_selector(b'x', free_data))
      write_positive_int32_field(buf, b'x', col)
    }
    Row(row) => {
      buf.write_byte(delete_selector(b'y', free_data))
      write_positive_int32_field(buf, b'y', row)
    }
    ZIndex(z) => {
      buf.write_byte(delete_selector(b'z', free_data))
      write_int32_field(buf, b'z', z)
    }
    IdRange(start~, end~) => {
      buf.write_byte(delete_selector(b'r', free_data))
      write_positive_uint32_field(buf, b'x', start)
      write_positive_uint32_field(buf, b'y', end)
    }
  }
  write_quiet_field(buf, quiet)
  buf.write_bytesview(b"\x1b\\")
}

///|
fn transmit_size_hint(source : @kitty_graphics.ImageSource) -> Int32 {
  match source {
    Direct(bytes) => bytes.length() * 4 / 3 + 128
    File(file) | TempFile(file) => file.path.length() * 2 + 128
  }
}

///|
fn delete_selector(lowercase : Byte, free_data : Bool) -> Byte {
  if free_data {
    (lowercase.to_int() - 32).to_byte()
  } else {
    lowercase
  }
}

///|
fn write_kitty_image_transfer(
  buf : @buffer.Buffer,
  action : Byte,
  source : @kitty_graphics.ImageSource,
  format~ : @kitty_graphics.ImageFormat,
  options~ : @kitty_graphics.TransmitOptions,
  placement~ : @kitty_graphics.Placement?,
) -> Unit {
  match source {
    Direct(bytes) =>
      write_direct_kitty_transfer(
        buf,
        action,
        bytes,
        format~,
        options~,
        placement~,
      )
    File(file) =>
      write_file_kitty_transfer(
        buf,
        action,
        b'f',
        file,
        format~,
        options~,
        placement~,
      )
    TempFile(file) =>
      write_file_kitty_transfer(
        buf,
        action,
        b't',
        file,
        format~,
        options~,
        placement~,
      )
  }
}

///|
fn write_direct_kitty_transfer(
  buf : @buffer.Buffer,
  action : Byte,
  bytes : BytesView,
  format~ : @kitty_graphics.ImageFormat,
  options~ : @kitty_graphics.TransmitOptions,
  placement~ : @kitty_graphics.Placement?,
) -> Unit {
  if bytes.length() <= KittyGraphicsRawChunkBytes {
    write_first_transfer_header(
      buf,
      action,
      b'd',
      format~,
      options~,
      placement~,
      more=None,
      file=None,
    )
    buf.write_byte(b';')
    if bytes.length() > 0 {
      buf.write_string_utf8(@base64.encode(bytes))
    }
    buf.write_bytesview(b"\x1b\\")
    return
  }
  let total = bytes.length()
  let mut offset = 0
  let mut first = true
  while offset < total {
    let end = if offset + KittyGraphicsRawChunkBytes < total {
      offset + KittyGraphicsRawChunkBytes
    } else {
      total
    }
    let more = end < total
    if first {
      write_first_transfer_header(
        buf,
        action,
        b'd',
        format~,
        options~,
        placement~,
        more=Some(more),
        file=None,
      )
    } else {
      write_continuation_header(buf, options.quiet, more~)
    }
    buf.write_byte(b';')
    buf.write_string_utf8(@base64.encode(bytes[offset:end]))
    buf.write_bytesview(b"\x1b\\")
    offset = end
    first = false
  }
}

///|
fn write_file_kitty_transfer(
  buf : @buffer.Buffer,
  action : Byte,
  medium : Byte,
  file : @kitty_graphics.FileSource,
  format~ : @kitty_graphics.ImageFormat,
  options~ : @kitty_graphics.TransmitOptions,
  placement~ : @kitty_graphics.Placement?,
) -> Unit {
  write_first_transfer_header(
    buf,
    action,
    medium,
    format~,
    options~,
    placement~,
    more=None,
    file=Some(file),
  )
  buf.write_byte(b';')
  buf.write_string_utf8(@base64.encode(@utf8.encode(file.path)))
  buf.write_bytesview(b"\x1b\\")
}

///|
fn write_first_transfer_header(
  buf : @buffer.Buffer,
  action : Byte,
  medium : Byte,
  format~ : @kitty_graphics.ImageFormat,
  options~ : @kitty_graphics.TransmitOptions,
  placement~ : @kitty_graphics.Placement?,
  more~ : Bool?,
  file~ : @kitty_graphics.FileSource?,
) -> Unit {
  buf.write_bytesview(b"\x1b_Ga=")
  buf.write_byte(action)
  write_format_fields(buf, format)
  buf.write_bytesview(b",t=")
  buf.write_byte(medium)
  if options.compressed {
    buf.write_bytesview(b",o=z")
  }
  write_quiet_field(buf, options.quiet)
  match more {
    Some(true) => buf.write_bytesview(b",m=1")
    Some(false) => buf.write_bytesview(b",m=0")
    None => ()
  }
  write_optional_positive_uint32_field(buf, b'i', options.image_id)
  write_optional_positive_uint32_field(buf, b'I', options.image_number)
  match file {
    Some(file) => {
      write_optional_positive_int64_field(buf, b'S', file.size)
      write_optional_positive_int64_field(buf, b'O', file.offset)
    }
    None => ()
  }
  match placement {
    Some(placement) => write_placement_fields(buf, placement)
    None => ()
  }
}

///|
fn write_continuation_header(
  buf : @buffer.Buffer,
  quiet : @kitty_graphics.QuietMode,
  more~ : Bool,
) -> Unit {
  buf.write_bytesview(b"\x1b_G")
  match quiet {
    Verbose => ()
    ErrorsOnly => buf.write_bytesview(b"q=1,")
    Silent => buf.write_bytesview(b"q=2,")
  }
  if more {
    buf.write_bytesview(b"m=1")
  } else {
    buf.write_bytesview(b"m=0")
  }
}

///|
fn write_format_fields(
  buf : @buffer.Buffer,
  format : @kitty_graphics.ImageFormat,
) -> Unit {
  match format {
    Png => buf.write_bytesview(b",f=100")
    Rgb(width~, height~) => {
      buf.write_bytesview(b",f=24")
      write_positive_int32_field(buf, b's', width)
      write_positive_int32_field(buf, b'v', height)
    }
    Rgba(width~, height~) => {
      buf.write_bytesview(b",f=32")
      write_positive_int32_field(buf, b's', width)
      write_positive_int32_field(buf, b'v', height)
    }
  }
}

///|
fn write_quiet_field(
  buf : @buffer.Buffer,
  quiet : @kitty_graphics.QuietMode,
) -> Unit {
  match quiet {
    Verbose => ()
    ErrorsOnly => buf.write_bytesview(b",q=1")
    Silent => buf.write_bytesview(b",q=2")
  }
}

///|
fn write_placement_fields(
  buf : @buffer.Buffer,
  placement : @kitty_graphics.Placement,
) -> Unit {
  write_optional_positive_uint32_field(buf, b'p', placement.placement_id)
  write_optional_positive_int32_field(buf, b'c', placement.columns)
  write_optional_positive_int32_field(buf, b'r', placement.rows)
  write_optional_nonnegative_int32_field(buf, b'x', placement.source_x)
  write_optional_nonnegative_int32_field(buf, b'y', placement.source_y)
  write_optional_positive_int32_field(buf, b'w', placement.source_width)
  write_optional_positive_int32_field(buf, b'h', placement.source_height)
  write_optional_nonnegative_int32_field(buf, b'X', placement.cell_x_offset)
  write_optional_nonnegative_int32_field(buf, b'Y', placement.cell_y_offset)
  match placement.z_index {
    Some(z) => write_int32_field(buf, b'z', z)
    None => ()
  }
  if !placement.move_cursor {
    buf.write_bytesview(b",C=1")
  }
}

///|
fn write_uint64(buf : @buffer.Buffer, n : UInt64) -> Unit {
  if n >= 10UL {
    write_uint64(buf, n / 10UL)
  }
  buf.write_byte(((n % 10UL).to_int() + b'0'.to_int()).to_byte())
}

///|
fn write_uint32(buf : @buffer.Buffer, n : UInt32) -> Unit {
  write_uint64(buf, n.to_uint64())
}

///|
fn write_int32(buf : @buffer.Buffer, n : Int32) -> Unit {
  if n < 0 {
    buf.write_byte(b'-')
    write_uint64(buf, (-n.to_int64()).reinterpret_as_uint64())
  } else {
    write_uint64(buf, n.to_int64().reinterpret_as_uint64())
  }
}

///|
fn write_int32_field(buf : @buffer.Buffer, key : Byte, value : Int32) -> Unit {
  buf.write_byte(b',')
  buf.write_byte(key)
  buf.write_byte(b'=')
  write_int32(buf, value)
}

///|
fn write_positive_int32_field(
  buf : @buffer.Buffer,
  key : Byte,
  value : Int32,
) -> Unit {
  if value > 0 {
    buf.write_byte(b',')
    buf.write_byte(key)
    buf.write_byte(b'=')
    write_decimal_nonnegative(buf, value)
  }
}

///|
fn write_optional_positive_int32_field(
  buf : @buffer.Buffer,
  key : Byte,
  value : Int32?,
) -> Unit {
  match value {
    Some(value) if value > 0 => write_positive_int32_field(buf, key, value)
    _ => ()
  }
}

///|
fn write_optional_nonnegative_int32_field(
  buf : @buffer.Buffer,
  key : Byte,
  value : Int32?,
) -> Unit {
  match value {
    Some(value) if value >= 0 => {
      buf.write_byte(b',')
      buf.write_byte(key)
      buf.write_byte(b'=')
      write_decimal_nonnegative(buf, value)
    }
    _ => ()
  }
}

///|
fn write_positive_uint32_field(
  buf : @buffer.Buffer,
  key : Byte,
  value : UInt32,
) -> Unit {
  if value > 0U {
    buf.write_byte(b',')
    buf.write_byte(key)
    buf.write_byte(b'=')
    write_uint32(buf, value)
  }
}

///|
fn write_optional_positive_uint32_field(
  buf : @buffer.Buffer,
  key : Byte,
  value : UInt32?,
) -> Unit {
  match value {
    Some(value) if value > 0U => write_positive_uint32_field(buf, key, value)
    _ => ()
  }
}

///|
fn write_optional_positive_int64_field(
  buf : @buffer.Buffer,
  key : Byte,
  value : Int64?,
) -> Unit {
  match value {
    Some(value) if value > 0L => {
      buf.write_byte(b',')
      buf.write_byte(key)
      buf.write_byte(b'=')
      write_uint64(buf, value.reinterpret_as_uint64())
    }
    _ => ()
  }
}
