# Narrow root `Tty` to `Tty::open()` and remove native C stub + `Terminal` wrapper

Status: implemented.

## Goal

Remove the incomplete non-controlling-terminal stream surface (`isatty`,
`Tty::new`, `Tty::stdio`, `Fd`, `Reader`, `Writer`) so root `Tty` is strictly a
controlling-terminal handle opened via `Tty::open()`, eliminate the last native
C stub (`isatty*.c`), and remove the private `Terminal` wrapper layer by
switching `internal/input.EventReader` to a `ByteReader` trait.

## Problem

After switching the native controlling-terminal backend to
`moonbitlang/core/async/tty` (`TTY-29`), two unnecessary layers remained:

1. `isatty.c` (`isatty_unix.c` + `isatty_win32.c`) was the only `"native-stub"`
   left in the repository, solely for `isatty` (which always raised `ENOTSUP`
   on wasm).
2. `Tty::new` and `Tty::stdio` produced stream-only `Tty` handles (`terminal:
   None`) whose `window_size`, `enter_raw_mode`, and `leave_raw_mode` always
   raised `OSError(ENOTSUP)` through `terminal_or_raise`. Supporting both stream
   handles and `EventReader`'s `&@io.Reader` dependency forced `io.mbt`
   (`Fd`/`Reader`/`Writer` traits + 11 impls) and the private `Terminal`
   wrapper (`terminal_native.mbt` with an extra `@async/io.ReaderBuffer` and
   `terminal_wasm.mbt` forwarding every `@sidecar.Sidecar` method).

## Shape

- `internal/input`:
  - Define `pub(open) trait ByteReader { async fn read_byte(Self) -> Byte }`.
  - Remove the `reader : &@io.Reader` field from `EventReader`; change
    `EventReader::new() -> EventReader` and
    `EventReader::read_event[R : ByteReader](Self, R, esc_timeout_ms? : Int32)`.
  - Move `"moonbitlang/async/io"` to `"test"` imports only; update
    `internal/input/decoder_test.mbt`, `internal/input/decoder_wbtest.mbt`, and
    `internal/win32/encoder_wbtest.mbt`.
- Root package (`moonbit-community/tty`):
  - Delete `isatty.mbt`, `isatty.c`, `isatty_unix.c`, `isatty_win32.c`,
    `isatty_test.mbt`, `io.mbt`, `terminal_native.mbt`, and `terminal_wasm.mbt`.
  - `moon.pkg`: remove `"native-stub": [ "isatty.c" ]`, drop `async/types`,
    `async/fs`, `async/pipe`, and `async/stdio` imports, add
    `"moonbitlang/core/encoding/utf8"`, and gate `tty_native.mbt` /
    `tty_wasm.mbt` by target.
  - `tty_native.mbt` / `tty_wasm.mbt`: private type alias `type Backend =
    @core_tty.Tty` / `@sidecar.Sidecar`, target-specific `open_backend`,
    `backend_size`, `backend_set_raw`, `backend_close`, `backend_write`, and
    private `impl @input.ByteReader for Tty`.
  - `tty.mbt`: `Tty` holds `backend : Backend` directly (no `Option`, no
    `Terminal`, no `terminal_or_raise`, no `ReaderBuffer`, no `mut raw`, no
    test seam trait), plus `reader`, `pending_input`, `write_lock`, and
    `mut resize_pending`.
  - `command.mbt`: extract private `encode_commands(Array[Command]) -> Bytes`.
  - `state.mbt` / `size.mbt`: drop `State` so `enter_raw_mode()` and
    `leave_raw_mode()` are idempotent `-> Unit` operations matching
    `moonbitlang/core/async/tty`, and call `backend_set_raw` / `backend_size`
    directly on `self.backend`.
  - `internal/sidecar/sidecar.mbt`: drop the unused `mut raw : Bool` field and
    `Sidecar::is_raw`.
  - `tty_test.mbt` / `tty_wbtest.mbt`: keep pure black-box value/`Tty::open()`
    tests in `tty_test.mbt` and synchronous `encode_commands`/debug tests in
    `tty_wbtest.mbt`.
- Examples, PTY tests, and docs:
  - `examples/color/main.mbt`: switch from `Tty::stdio()` to `Tty::open()` +
    `defer tty.close()`.
  - `examples/raw/main.mbt`: update `enter_raw_mode` / `leave_raw_mode` calls
    to the `Unit` signatures.
  - Remove `tests/isatty/`, add `tests/query/` runner, rename
    `tests/isatty_test.mbt` to `tests/pty_test.mbt`, and test CPR, dynamic
    colors, and kitty keyboard support (with interleaved input) end-to-end
    against real PTYs on Unix (native and wasm).
  - Update `README.md`, `docs/architecture.md`, and `docs/plan.md`.

## Public API Diff (Breaking)

- Root `pkg.generated.mbti`:
  - Removed `pub fn[T : Fd] isatty(T) -> Bool raise`
  - Removed `pub fn[I : Reader, O : Writer] Tty::new(I, O) -> Self`
  - Removed `pub fn Tty::stdio() -> Self`
  - Removed `type State`; changed `Tty::enter_raw_mode(Self) -> Unit` and
    `Tty::leave_raw_mode(Self) -> Unit nocancel`
  - Removed `pub(open) trait Fd`, `pub(open) trait Reader`,
    `pub(open) trait Writer`, and all 11 `pub impl`s for `@fs.File`,
    `@pipe.PipeRead`, `@pipe.PipeWrite`, `@stdio.Input`, and `@stdio.Output`
  - Removed imports `moonbitlang/async/fs`, `moonbitlang/async/pipe`, and
    `moonbitlang/async/stdio`
  - `Tty::open()` and all remaining `Tty` methods and value types are unchanged
- Internal `internal/input/pkg.generated.mbti`:
  - Removed `moonbitlang/async/io` import
  - Changed `EventReader::new() -> Self` and
    `EventReader::read_event[R : ByteReader](Self, R, esc_timeout_ms? : Int32) -> Event`
  - Added `pub(open) trait ByteReader`
- Internal `internal/sidecar/pkg.generated.mbti`:
  - Removed `Sidecar::is_raw(Self) -> Bool`

## Invariants

- Native builds of `moonbit-community/tty` have zero `"native-stub"` entries
  and zero `extern "c"` declarations.
- Every `Tty` instance owns a controlling terminal (`backend : Backend` is
  non-optional on both native and wasm).
- Native input reads directly through `@core_tty.Tty` (`wait_resize` +
  `read_exactly(1)`) without an extra `@async/io.ReaderBuffer`.
- Private `impl @input.ByteReader for Tty` and `impl QueryIo for Tty` do not
  leak into root `pkg.generated.mbti`.

## Validation Plan

- `moon fmt --check`
- `moon check --deny-warn`
- `moon check --target wasm --deny-warn`
- `moon test --deny-warn`
- `moon test --target wasm --deny-warn`
- `moon -C tests test . --deny-warn`
- `moon info` and review `git diff -- '*.mbti'`
- `git diff --check`

## Validation Results

Run on macOS:

- `moon fmt --check`: clean.
- `moon check --deny-warn`: clean (0 warnings, 0 errors).
- `moon check --target wasm --deny-warn`: clean (0 warnings, 0 errors).
- `moon test --deny-warn`: 192 passed, 0 failed.
- `moon test --target wasm --deny-warn`: 186 passed, 0 failed.
- `moon -C tests test . --deny-warn -v`: 6 passed, 0 failed (native and wasm
  `Tty::open`, `resize event`, and `terminal queries preserve interleaved
  input`).
- `moon info`: clean; `.mbti` diff contains only the intended removals in root
  `pkg.generated.mbti`, `ByteReader` update in
  `internal/input/pkg.generated.mbti`, and `Sidecar::is_raw` removal in
  `internal/sidecar/pkg.generated.mbti`.
- `git diff --check`: clean.

## Public API Audit

- External consumer story: downstream callers open the controlling terminal
  with `Tty::open()` and get the full terminal contract on both native and wasm
  without encountering stream-only handles that fail at runtime with `ENOTSUP`.
- Breaking change: yes — removes `isatty`, `Tty::new`, `Tty::stdio`, `Fd`,
  `Reader`, `Writer`, and their impls.
- Internal helpers stay private: `Backend`, `encode_commands`, and
  `impl @input.ByteReader for Tty` do not appear in root `pkg.generated.mbti`.
- Validated by root unit/white-box tests on native and wasm, `examples/color`
  check on native and wasm, and real PTY tests in `tests/`.
