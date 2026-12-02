///|
test "osc9;4 progress bar fixed state sequences" {
  @debug.assert_eq(@vt.progress_hidden, b"\x1b]9;4;0;0\x1b\\")
  @debug.assert_eq(@vt.progress_indeterminate, b"\x1b]9;4;3;0\x1b\\")
}

///|
test "osc9;4 progress bar parameterized states and clamping" {
  @debug.assert_eq(@vt.progress_normal(-10), b"\x1b]9;4;1;0\x1b\\")
  @debug.assert_eq(@vt.progress_normal(0), b"\x1b]9;4;1;0\x1b\\")
  @debug.assert_eq(@vt.progress_normal(42), b"\x1b]9;4;1;42\x1b\\")
  @debug.assert_eq(@vt.progress_normal(100), b"\x1b]9;4;1;100\x1b\\")
  @debug.assert_eq(@vt.progress_normal(150), b"\x1b]9;4;1;100\x1b\\")

  @debug.assert_eq(@vt.progress_error(-5), b"\x1b]9;4;2;0\x1b\\")
  @debug.assert_eq(@vt.progress_error(80), b"\x1b]9;4;2;80\x1b\\")
  @debug.assert_eq(@vt.progress_error(200), b"\x1b]9;4;2;100\x1b\\")

  @debug.assert_eq(@vt.progress_paused(-1), b"\x1b]9;4;4;0\x1b\\")
  @debug.assert_eq(@vt.progress_paused(75), b"\x1b]9;4;4;75\x1b\\")
  @debug.assert_eq(@vt.progress_paused(101), b"\x1b]9;4;4;100\x1b\\")
}

///|
test "osc9;4 write helpers append to an existing buffer" {
  let buf = @buffer.Buffer()
  buf.write_bytesview(b"x")
  @vt.write_progress_normal(buf, 50)
  @vt.write_progress_error(buf, 90)
  @vt.write_progress_paused(buf, 100)
  @debug.assert_eq(
    buf.to_bytes(),
    b"x\x1b]9;4;1;50\x1b\\\x1b]9;4;2;90\x1b\\\x1b]9;4;4;100\x1b\\",
  )
}
