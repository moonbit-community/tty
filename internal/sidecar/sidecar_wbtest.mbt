///|
test "SidecarError Show preserves actionable diagnostics through Error" {
  let unavailable : Error = Unavailable(
    "@tty.Tty::open(): no embedded tty sidecar for linux-riscv64, set TTY_SIDECAR",
  )
  inspect(
    unavailable,
    content="@tty.Tty::open(): no embedded tty sidecar for linux-riscv64, set TTY_SIDECAR",
  )
  let remote : Error = RemoteError("open /dev/tty: ENXIO")
  inspect(remote, content="sidecar error: open /dev/tty: ENXIO")
  let version : Error = UnsupportedVersion(2)
  inspect(version, content="unsupported sidecar protocol version: 2")
  let missing : Error = MissingHello
  inspect(missing, content="sidecar exited before sending hello frame")
  let broken : Error = ConnectionBroken
  inspect(broken, content="sidecar connection broken")
  let eof : Error = UnexpectedEof
  inspect(eof, content="unexpected EOF reading sidecar frame")
  let malformed : Error = MalformedFrame(tag=130)
  inspect(malformed, content="malformed sidecar frame (tag=130)")
  let unknown : Error = UnknownTag(127)
  inspect(unknown, content="unknown sidecar frame tag: 127")
  let large : Error = FrameTooLarge(1048577)
  inspect(large, content="sidecar frame too large: 1048577 bytes")
}
