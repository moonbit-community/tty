///|
test "osc8 hyperlink opening and closing sequences" {
  @debug.assert_eq(@vt.end_hyperlink, b"\x1b]8;;\x1b\\")
  @debug.assert_eq(
    @vt.begin_hyperlink("https://example.com"),
    b"\x1b]8;;https://example.com\x1b\\",
  )
  @debug.assert_eq(
    @vt.begin_hyperlink("https://example.com", id="doc-1"),
    b"\x1b]8;id=doc-1;https://example.com\x1b\\",
  )
}

///|
test "osc8 complete hyperlink wraps UTF-8 label" {
  @debug.assert_eq(
    @vt.hyperlink("https://github.com/moonbit-community/tty", "文档"),
    b"\x1b]8;;https://github.com/moonbit-community/tty\x1b\\\xe6\x96\x87\xe6\xa1\xa3\x1b]8;;\x1b\\",
  )
  @debug.assert_eq(
    @vt.hyperlink("https://example.com", "Docs", id="doc-1"),
    b"\x1b]8;id=doc-1;https://example.com\x1b\\Docs\x1b]8;;\x1b\\",
  )
}

///|
test "osc8 sanitization strips C0, DEL, C1 controls and illegal id separators" {
  // C0 (ESC, BEL, LF, NUL), DEL (0x7F), and C1 (U+009C 8-bit ST, U+009D OSC)
  @debug.assert_eq(
    @vt.begin_hyperlink(
      "https://evil.test/\u{001b}\\injected\u{0007}\n\u{007f}\u{009c}\u{009d}ok",
      id="a:b;c\u{001b}\u{0007}\u{009c}",
    ),
    b"\x1b]8;id=abc;https://evil.test/\\injectedok\x1b\\",
  )
  // An id that becomes empty after sanitization omits `id=` completely
  @debug.assert_eq(
    @vt.begin_hyperlink("https://example.com", id=":;\u{001b}\u{009c}"),
    b"\x1b]8;;https://example.com\x1b\\",
  )
  // An empty or control-only URI produces a clean closing sequence without `id=`
  @debug.assert_eq(@vt.begin_hyperlink("", id="doc-1"), b"\x1b]8;;\x1b\\")
  @debug.assert_eq(
    @vt.begin_hyperlink("\u{001b}\u{0007}\u{009c}", id="doc-1"),
    b"\x1b]8;;\x1b\\",
  )
}

///|
test "osc8 write helpers append to an existing buffer" {
  let buf = @buffer.Buffer()
  buf.write_bytesview(b"x")
  @vt.write_begin_hyperlink(buf, "https://example.com", id="k1")
  buf.write_bytesview(b"y")
  buf.write_bytesview(@vt.end_hyperlink)
  @debug.assert_eq(
    buf.to_bytes(),
    b"x\x1b]8;id=k1;https://example.com\x1b\\y\x1b]8;;\x1b\\",
  )

  let buf2 = @buffer.Buffer()
  buf2.write_bytesview(b"[")
  @vt.write_hyperlink(buf2, "https://example.com", "link")
  buf2.write_bytesview(b"]")
  @debug.assert_eq(
    buf2.to_bytes(),
    b"[\x1b]8;;https://example.com\x1b\\link\x1b]8;;\x1b\\]",
  )
}
