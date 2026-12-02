///|
/// OSC 8 hyperlink closing sequence (`ESC ] 8 ; ; ESC \`).
///
/// Uses the ST (`ESC \`) terminator matching the other OSC sequences in this
/// package (OSC 10/11/12/52).
pub let end_hyperlink : Bytes = b"\x1b]8;;\x1b\\"

///|
fn is_safe_osc_char(ch : Char, disallow_colon_semi~ : Bool) -> Bool {
  let code = ch.to_int()
  if code < 0x20 || code == 0x7f || (code >= 0x80 && code <= 0x9f) {
    return false
  }
  if disallow_colon_semi && (ch == ':' || ch == ';') {
    return false
  }
  true
}

///|
fn has_sanitized_osc_chars(
  value : StringView,
  disallow_colon_semi~ : Bool,
) -> Bool {
  for ch in value {
    if is_safe_osc_char(ch, disallow_colon_semi~) {
      return true
    }
  }
  false
}

///|
/// Append a sanitized OSC 8 parameter or URI field, dropping C0, DEL, and C1
/// control characters (including ESC, BEL, and 8-bit ST U+009C) so untrusted
/// strings cannot break out of OSC framing.
fn write_sanitized_osc_field(
  buf : @buffer.Buffer,
  value : StringView,
  disallow_colon_semi~ : Bool,
) -> Unit {
  for ch in value {
    if is_safe_osc_char(ch, disallow_colon_semi~) {
      buf.write_char_utf8(ch)
    }
  }
}

///|
/// Write an OSC 8 hyperlink opening sequence (`ESC ] 8 ; [id=<id>] ; <uri> ST`).
///
/// Control characters (C0, DEL, and C1) are stripped from `uri` and `id`, and
/// `:` / `;` are stripped from `id` so they cannot inject extra parameters or
/// terminate the OSC frame. If `uri` is empty after sanitization, this writes
/// the closing sequence `ESC ] 8 ; ; ST` without a dangling `id=`.
pub fn write_begin_hyperlink(
  buf : @buffer.Buffer,
  uri : StringView,
  id? : StringView,
) -> Unit {
  guard has_sanitized_osc_chars(uri, disallow_colon_semi=false) else {
    buf.write_bytesview(end_hyperlink)
    return
  }
  buf.write_bytesview(b"\x1b]8;")
  match id {
    Some(link_id) if has_sanitized_osc_chars(link_id, disallow_colon_semi=true) => {
      buf.write_bytesview(b"id=")
      write_sanitized_osc_field(buf, link_id, disallow_colon_semi=true)
    }
    _ => ()
  }
  buf.write_byte(b';')
  write_sanitized_osc_field(buf, uri, disallow_colon_semi=false)
  buf.write_bytesview(b"\x1b\\")
}

///|
/// Construct an OSC 8 hyperlink opening sequence (`ESC ] 8 ; [id=<id>] ; <uri> ST`).
pub fn begin_hyperlink(uri : StringView, id? : StringView) -> Bytes {
  let id_hint = match id {
    Some(link_id) => 3 + link_id.length()
    None => 0
  }
  bytes_from_buffer(10 + id_hint + uri.length(), buf => {
    write_begin_hyperlink(buf, uri, id?)
  })
}

///|
/// Write a complete OSC 8 hyperlink wrapping `label`.
pub fn write_hyperlink(
  buf : @buffer.Buffer,
  uri : StringView,
  label : StringView,
  id? : StringView,
) -> Unit {
  write_begin_hyperlink(buf, uri, id?)
  buf.write_string_utf8(label)
  buf.write_bytesview(end_hyperlink)
}

///|
/// Construct a complete OSC 8 hyperlink wrapping `label`.
pub fn hyperlink(
  uri : StringView,
  label : StringView,
  id? : StringView,
) -> Bytes {
  let id_hint = match id {
    Some(link_id) => 3 + link_id.length()
    None => 0
  }
  bytes_from_buffer(18 + id_hint + uri.length() + label.length(), buf => {
    write_hyperlink(buf, uri, label, id?)
  })
}
