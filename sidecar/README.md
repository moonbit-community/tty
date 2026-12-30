# tty sidecar

`sidecar.c` is a small C program that owns the terminal on behalf of a
`moonbit-community/tty` program and relays everything over its stdio pipes.
The protocol part is shared; the rest is one half per platform:

- Unix: opens `/dev/tty`, handles raw mode, size and `SIGWINCH`, forwards
  input as VT bytes.
- Windows: opens `CONIN$`/`CONOUT$`, handles console modes and size,
  forwards input as raw `INPUT_RECORD`s and window size events as resizes.

It restores the terminal when its command pipe closes or it is signalled, so
the terminal is usable again even after the parent was killed.

## How programs get one

Only wasm builds use the sidecar: native builds call
`moonbitlang/core/async/tty` directly and do not import or embed
`internal/sidecar`. On wasm, `Tty::open()` looks for the sidecar in this order:

1. The executable named by the `TTY_SIDECAR` environment variable. This is
   an override for tests, development and hosts where the next step is not
   possible.
2. The executable embedded in `internal/sidecar/sidecars.generated.mbt`
   for the running `<os>-<arch>` (`macos-arm64`, `linux-x86_64`, ...),
   written to a temporary directory, started, and deleted again. The table
   is cross-compiled from `sidecar/sidecar.c` for every supported target by
   `scripts/ci_sidecars.mbtx` and committed with the change that builds it;
   the `sidecars` GitHub check rebuilds it and fails a pull request whose
   committed table differs.

To regenerate all embedded sidecar executables locally (requires the `zig`
version in `.zig-version`):

```sh
moon run --target native scripts/ci_sidecars.mbtx
```

The script pins `SOURCE_DATE_EPOCH`, because the Windows linker would otherwise
stamp the PE header with the current time and every rebuild would differ. With
the pin, the same source and Zig version always produce the same bytes, which is
what lets the `sidecars` check compare the committed table with a fresh build.

The wasm PTY integration tests in `tests/` exercise the embedded sidecars by
default; native PTY runners use `moonbitlang/core/async/tty` directly. Changes
to `sidecar/sidecar.c` should regenerate
`internal/sidecar/sidecars.generated.mbt` before testing or opening a PR.

Or build a standalone sidecar for a single host:

```sh
cc -O2 -Wall -o sidecar/sidecar sidecar/sidecar.c                       # Unix
zig cc -target x86_64-windows-gnu -Os -Wall -fno-builtin -c -o sidecar.o sidecar/sidecar.c && \
  zig cc -target x86_64-windows-gnu -nostdlib -s -Wl,-e,mainCRTStartup -Wl,--subsystem,console -o sidecar.exe sidecar.o -lkernel32  # Windows (no CRT)
```

## Protocol

Frames are `tag:u8 len:u32le payload`, spoken on the sidecar's stdin
(commands) and stdout (events). The MoonBit side is `internal/sidecar`.

| direction | tag | payload |
|---|---|---|
| parent → sidecar | `0x01 SET_RAW` | `u8`, 1 enters raw mode, 0 leaves it |
| parent → sidecar | `0x02 WRITE` | bytes written to the terminal |
| sidecar → parent | `0x80 HELLO` | `u32` protocol version (1), `u16` rows, `u16` cols |
| sidecar → parent | `0x81 INPUT` | bytes read from the terminal (Unix) |
| sidecar → parent | `0x82 RESIZE` | `u16` rows, `u16` cols |
| sidecar → parent | `0x83 ERROR` | UTF-8 message |
| sidecar → parent | `0x84 RECORD` | one raw `INPUT_RECORD` (Windows) |

The Unix sidecar sends terminal input as `INPUT` frames and the Windows
sidecar as `RECORD` frames; `internal/sidecar` encodes each record into VT
input bytes, so readers see one VT byte stream on every platform. EOF on the
command pipe ends the sidecar.
