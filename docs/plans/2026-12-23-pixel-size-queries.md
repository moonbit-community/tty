# XTWINOPS Pixel Size Queries (`CSI 14t` / `CSI 16t`)

## Goal

Add terminal pixel-dimension queries (`CSI 14 t` window text-area pixel size and
`CSI 16 t` character cell pixel size) to `moonbit-community/tty`:

- Pure VT query byte sequences in `internal/vt` (`CSI 14 t`, `CSI 16 t`, and
  their DA1-suffixed variants).
- Internal XTWINOPS response decoding (`CSI 4 ; height ; width t` and
  `CSI 6 ; height ; width t`) in `internal/input` so pixel size replies stay
  internal and never surface from `Tty::read_event`.
- Public `PixelSize` value type and coordinated `Tty::query_window_pixel_size`
  and `Tty::query_cell_pixel_size` methods on root `Tty` with Primary DA
  draining and interleaved input preservation.

## Status

Done.

## Context and decisions

- `Tty::window_size()` reports character dimensions (`WindowSize { rows, cols }`)
  from `moonbitlang/core/async/tty` on native and `internal/sidecar` on wasm;
  neither exposes pixel dimensions, and `ioctl(TIOCGWINSZ)` often reports `0`
  for `ws_xpixel`/`ws_ypixel` in some terminals and multiplexers.
- Pixel-aware rendering (such as Kitty Graphics aspect-ratio fitting or future
  graphics protocols) needs the terminal text area pixel dimensions (`CSI 14 t`)
  and/or character cell pixel dimensions (`CSI 16 t`).
- Both queries return the same root value type `PixelSize { width, height }`
  (read-only `pub struct` deriving `Eq`, `Debug`, and `Hash`, matching
  `WindowSize` and `CursorPosition`). While XTWINOPS wire replies order
  parameters as `height ; width`, `PixelSize` exposes labeled `width` and
  `height` fields to match `kitty/graphics` and standard pixel geometry
  conventions.
- Terminals that do not support or disable XTWINOPS silently ignore `14t`/`16t`
  with no reply. Following `Tty::query_kitty_graphics_support`, each query
  writes its XTWINOPS request plus Primary Device Attributes (`CSI c`) in one
  atomic write, and drains the trailing `PrimaryDeviceAttributes` reply even
  after receiving `4;h;w t` / `6;h;w t` so stale DA1 replies cannot pollute
  subsequent queries.
- Some terminals report `0 ; 0` when pixel dimensions are unavailable. The
  internal decoder accepts non-negative `height >= 0 && width >= 0` so
  `CSI 4 ; 0 ; 0 t` / `CSI 6 ; 0 ; 0 t` are consumed as terminal responses
  instead of leaking into `Tty::read_event` as `Unknown`, while root
  `Tty::query_*_pixel_size` returns `None` unless both `width > 0` and
  `height > 0`.
- Outer window pixel size (`CSI 14 ; 2 t`) and text-area character size
  (`CSI 18 t`) are out of scope for this task.

## References or standards

- XTerm Control Sequences (XTWINOPS / dtterm Window Manipulation):
  - `CSI 14 t` → `CSI 4 ; height ; width t` (text area size in pixels)
  - `CSI 16 t` → `CSI 6 ; height ; width t` (character cell size in pixels)
- DEC Primary Device Attributes (`CSI c` / `CSI ? ... c`)

## Target files

- `docs/plans/2026-12-23-pixel-size-queries.md`
- `internal/vt/screen.mbt`
- `internal/vt/screen_test.mbt`
- `internal/vt/pkg.generated.mbti`
- `internal/input/event.mbt`
- `internal/input/decoder.mbt`
- `internal/input/decoder_test.mbt`
- `internal/input/pkg.generated.mbti`
- `size.mbt`
- `tty.mbt`
- `kitty_graphics.mbt`
- `tty_test.mbt`
- `tty_wbtest.mbt`
- `pkg.generated.mbti`
- `tests/query/main.mbt`
- `tests/pty_test.mbt`
- `docs/architecture.md`
- `README.md`

## Public API changes

Root package `moonbit-community/tty` (non-breaking additions):

- `#derive(Eq, Hash, @debug.Debug) pub struct PixelSize`: `width : Int32`,
  `height : Int32`
- `pub async fn Tty::query_window_pixel_size(Self, timeout_ms? : Int32) -> PixelSize?`
- `pub async fn Tty::query_cell_pixel_size(Self, timeout_ms? : Int32) -> PixelSize?`

`input/pkg.generated.mbti`, `color/pkg.generated.mbti`, and
`kitty/graphics/pkg.generated.mbti` stay unchanged.

## Invariants

- `WindowPixelSize` and `CellPixelSize` stay internal to `internal/input` and
  are never surfaced from `Tty::read_event`.
- `EventReader` fallback bytes for unrecognized `CSI ... t` sequences are copied
  via `copy_to_bytes()` so returned `Unknown` payloads never alias the mutable
  decoder buffer.
- `Tty::query_window_pixel_size` and `Tty::query_cell_pixel_size` send their
  request + `CSI c` in a single serialized write, drain the trailing Primary DA
  reply after a pixel-size response, return `Some` only when `width > 0 && height > 0`,
  and preserve interleaved user `Input` events in `pending_input` and `Resized`
  via `resize_pending`.

## Acceptance criteria

- `internal/vt` unit tests verify `CSI 14 t`, `CSI 16 t`, and their DA1-suffixed
  byte sequences.
- `internal/input` unit tests verify decoding of `CSI 4 ; h ; w t` and
  `CSI 6 ; h ; w t` (confirming `height` and `width` parameter mapping),
  `0 ; 0` replies, and `Unknown` fallback for malformed, private-prefix, or
  other XTWINOPS (`CSI 8 ; r ; c t`) sequences.
- Root unit tests verify `PixelSize` `Eq`, `Debug`, and `Hash`.
- PTY integration tests (`tests/pty_test.mbt`) verify both
  `Tty::query_window_pixel_size` and `Tty::query_cell_pixel_size` on native and
  wasm targets: normal reply + DA1 draining followed immediately by another
  query, DA1-only unsupported fallback, `0;0` reply returning `None` without
  leaking `Unknown`, and interleaved user input preservation.
- All CI checks pass cleanly with `--deny-warn` on both native and wasm.

## Validation commands

- `moon fmt --check`
- `moon check --deny-warn`
- `moon check --target wasm --deny-warn`
- `moon -C tests/query check --deny-warn`
- `moon -C tests/query check --target wasm --deny-warn`
- `moon test internal/vt --deny-warn`
- `moon test internal/input --deny-warn`
- `moon test . --deny-warn`
- `moon test --deny-warn`
- `moon test --target wasm --deny-warn`
- `moon -C tests test . --deny-warn`
- `moon info`
- `git diff --check`

## Public API audit

- Added non-breaking root `moonbit-community/tty` surface
  (`pkg.generated.mbti`):
  - `#derive(Eq, Hash, @debug.Debug) pub struct PixelSize { width : Int32; height : Int32 }`
  - `pub async fn Tty::query_window_pixel_size(Self, timeout_ms? : Int32) -> PixelSize?`
  - `pub async fn Tty::query_cell_pixel_size(Self, timeout_ms? : Int32) -> PixelSize?`
- External consumer story: callers working with pixel-aware terminal rendering
  (such as Kitty Graphics aspect-ratio / cell sizing) can query the terminal's
  text-area pixel size (`CSI 14 t`) and character cell pixel size (`CSI 16 t`)
  through `Tty` without blocking on terminals that ignore XTWINOPS or leaking
  trailing Primary DA replies into subsequent queries.
- Breaking change: no. `input/pkg.generated.mbti`, `color/pkg.generated.mbti`,
  and `kitty/graphics/pkg.generated.mbti` are unchanged.
- Internal leakage check: `WindowPixelSize` and `CellPixelSize` stay private to
  `internal/input`; `CSI 14 t` / `CSI 16 t` byte sequences stay in
  `internal/vt`; `PixelSizeQuery` and `Tty::query_pixel_size` are package-private;
  no public mutable fields or backend handles were exposed.
- Generated `.mbti` files were regenerated with `moon info` and reviewed line
  by line.

## Result notes

- Implemented XTWINOPS query constants in `internal/vt/screen.mbt`, `CSI ... t`
  pixel-size response decoding in `internal/input/decoder.mbt` +
  `internal/input/event.mbt`, and `PixelSize` / `Tty::query_window_pixel_size` /
  `Tty::query_cell_pixel_size` in `size.mbt` (with internal event matching
  updated in `tty.mbt` and `kitty_graphics.mbt`).
- Validation results:
  - `moon fmt --check`: passed
  - `moon check --deny-warn`: passed
  - `moon check --target wasm --deny-warn`: passed
  - `moon -C tests/query check --deny-warn`: passed
  - `moon -C tests/query check --target wasm --deny-warn`: passed
  - `moon test internal/vt --deny-warn`: 43 passed, 0 failed (1 unsupported bench)
  - `moon test internal/input --deny-warn`: 85 passed, 0 failed
  - `moon test . --deny-warn`: 17 passed, 0 failed
  - `moon test --deny-warn`: 258 passed, 0 failed (1 unsupported bench)
  - `moon test --target wasm --deny-warn`: 253 passed, 0 failed
  - `moon -C tests test . --deny-warn`: 6 passed, 0 failed (native + wasm sidecar
    PTY end-to-end tests covering normal replies with DA1 draining, DA1-only
    unsupported fallback, `0;0` zero-size handling, and interleaved user input)
  - `moon info`: up to date
  - `git diff --check`: clean

## Open questions

None.
