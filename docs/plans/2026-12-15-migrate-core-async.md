# Migrate workspace to `moonbitlang/core/async`

Status: implemented.

## Goal

Migrate `moonbit-community/tty`, `examples/*`, `tests/{open,query,resize}`, and
`scripts/ci_sidecars.mbtx` from the external `moonbitlang/async@0.22.7` module
to the standard library `moonbitlang/core/async` packages, giving the published
`moonbit-community/tty` module zero external dependencies and aligning `Tty`
with `moonbitlang/core/async/io.BinaryWriter` and `moonbitlang/core/async/tty`.

## Context and decisions

- Native `Tty::open()` already runs directly on `moonbitlang/core/async/tty`
  (`TTY-29`), and root `Tty` was already narrowed to controlling-terminal
  handles only (`TTY-30`). Only two public methods in root `pkg.generated.mbti`
  still referenced `moonbitlang/async`: `Tty::write` (`&@async/io.Data`) and
  `Tty::window_size` (`raise @os_error.OSError`).
- `moonbitlang/core/async/io` intentionally separates binary (`BinaryWriter` /
  `BytesView`) and text (`TextWriter` / `Utf8Writer` / `StringView`) output and
  removed `&@io.Data`. Root `Tty` implements `pub impl @io.BinaryWriter` (and
  `pub extend Tty with @io.BinaryWriter::{write, write_reader}`) with no
  separate text-writing method on `Tty`; callers writing text can wrap `Tty` in
  `@io.Utf8Writer(tty)`, encode UTF-8 bytes, or use `Tty::execute([Print(...)])`.
- `Tty::write` preserves its atomic-write lock contract by acquiring
  `self.write_lock` inside `BinaryWriterImpl::raw_write_impl` and writing the
  entire slice through `backend_write` in one call.
- `Tty::window_size` changes to `pub fn Tty::window_size(Self) -> WindowSize raise`
  to match `@core/async/tty.Tty::size(Self) -> (Int32, Int32) raise`, removing
  the native `OsError -> OSError` adapter and dropping `os_error` from root
  `pkg.generated.mbti`.
- `internal/lock` switches from `@async/semaphore.Semaphore(1)` to
  `@core/async.Mutex` while keeping its package interface unchanged.
- `internal/sidecar` switches `Connection` to `moonbitlang/core/async/io`
  (`BinaryReader` / `BinaryWriter`), `Sidecar` to `BinaryWriter` (keeping its
  chunked `Sidecar::read_into` method), and `Sidecar` process spawning to
  `moonbitlang/core/async/process` (`OrphanProcess` via `spawn_orphan` with
  `stdin=FeedFromParent, stdout=Collect`). Because
  `moonbitlang/core/async/os_error.OsError` is not externally constructible
  from a `Kind` and does not export `errno_ENOTSUP`, missing sidecar lookup
  errors move to a dedicated `SidecarError::Unavailable(String)` variant with
  `impl Show`.
- `internal/sidecar/protocol_test.mbt` replaces `@async/pipe.pipe()` with a
  test-local buffered in-memory `BinaryReader`/`BinaryWriter` pipe (`TestPipe`)
  because `moonbitlang/core/async/io.memory_pipe()` is unbuffered (rendezvous)
  and would block same-task write-before-read test cases.
- Top-level `tests/moon.mod` keeps `moonbitlang/async@0.22.7` solely because
  `moonbit-community/pty@0.2.3` still expects the external library's generic
  `TaskGroup[Unit]`. Both libraries share the same core event loop, so `tests/`
  continues exercising native and wasm runners seamlessly until `pty` migrates.
- `.moonbit-version` is bumped from `1.0.0-rc1+3c0520448` to
  `1.0.0-rc2+ca74ebe6d` so CI matches the local toolchain and current
  `moonbitlang/core/async` surface.

## References or standards

- `docs/architecture.md`
- `docs/plans/2026-11-27-native-core-tty-backend.md`
- `docs/plans/2026-11-30-narrow-tty-no-native-stub.md`
- `moonbitlang/core/async` (`io`, `tty`, `fs`, `process`, `os_error`, `stdio`, `aqueue`)

## Target files

- `.moonbit-version`
- Root module: `moon.mod`, `moon.pkg`, `tty.mbt`, `tty_native.mbt`,
  `tty_wasm.mbt`, `size.mbt`, `pkg.generated.mbti`
- Internal packages:
  - `internal/lock/moon.pkg`, `internal/lock/lock.mbt`
  - `internal/input/moon.pkg`, `internal/input/decoder_test.mbt`
  - `internal/win32/moon.pkg`, `internal/win32/encoder_wbtest.mbt`
  - `internal/sidecar/moon.pkg`, `internal/sidecar/sidecar.mbt`,
    `internal/sidecar/protocol.mbt`, `internal/sidecar/locate.mbt`,
    `internal/sidecar/protocol_test.mbt`, `internal/sidecar/locate_test.mbt`,
    `internal/sidecar/pkg.generated.mbti`
- Examples: `examples/moon.mod`, `examples/{raw,color,cursor,input,pager,agent}/*`
- Nested test runners: `tests/{open,query,resize}/{moon.mod,moon.pkg,main.mbt}`
- Scripts: `scripts/ci_sidecars.mbtx`
- Docs: `README.md`, `AGENTS.md`, `docs/architecture.md`, `docs/plan.md`, this plan

## Public API changes

Breaking changes in root `pkg.generated.mbti`:

- Imports: remove `"moonbitlang/async/io"` and `"moonbitlang/async/os_error"`;
  add `"moonbitlang/core/async/io"`.
- Change `Tty::write(Self, &@io.Data) -> Unit` to
  `Tty::write(Self, BytesView) -> Unit raise @io.WriterError`.
- Add `Tty::write_reader(Self, &@io.BinaryReader) -> Unit` and
  `pub impl @io.BinaryWriter for Tty`.
- Change `Tty::window_size(Self) -> WindowSize raise @os_error.OSError` to
  `Tty::window_size(Self) -> WindowSize raise`.

Internal interface changes in `internal/sidecar/pkg.generated.mbti`:

- Imports: replace `"moonbitlang/async/io"` with `"moonbitlang/core/async/io"`.
- Add `SidecarError::Unavailable(String)` and `pub impl Show for SidecarError`.
- Switch `Connection::new` from `&@io.Reader`/`&@io.Writer` to
  `&@io.BinaryReader`/`&@io.BinaryWriter` and `Sidecar` from `@io.Writer` to
  `@io.BinaryWriter` (retaining `Sidecar::read_into`).

Unchanged `.mbti` files: `color`, `input`, `internal/lock`, `internal/input`,
`internal/vt`, `internal/win32`.

## Invariants

- Published `moonbit-community/tty` has zero external module dependencies in
  `moon.mod`.
- Single `Tty::write` calls remain serialized and atomic under concurrent
  writers via `write_lock`.
- Native and wasm backends both return `None` from `Tty::read_event` on clean
  EOF via `ByteReader::read_into` returning `0`.
- Native builds do not import or embed `internal/sidecar`.

## Acceptance criteria

- Root module, examples, nested test runners, and `scripts/ci_sidecars.mbtx`
  compile and test cleanly without `moonbitlang/async` dependencies.
- `moon fmt --check`, `moon check --deny-warn` (native and wasm),
  `moon test --deny-warn` (native and wasm), `moon -C tests test . --deny-warn`,
  and `moon check` on every example pass with zero warnings.
- `moon info` produces only the intended `.mbti` changes.
- `git diff --check` is clean.

## Validation commands

- `moon fmt --check`
- `moon check --deny-warn`
- `moon check --target wasm --deny-warn`
- `moon test --deny-warn`
- `moon test --target wasm --deny-warn`
- `moon -C tests test . --deny-warn`
- `moon check examples/<name> --deny-warn` (native and wasm)
- `moon info` and review `git diff -- '*.mbti'`
- `git diff --check`

## Public API audit

- Root `pkg.generated.mbti` (breaking):
  - Imports switched from `"moonbitlang/async/io"` + `"moonbitlang/async/os_error"` to `"moonbitlang/core/async/io"`.
  - `Tty::write` changed from `(Self, &@io.Data) -> Unit` to `(Self, BytesView) -> Unit raise @io.WriterError`, accompanied by `Tty::write_reader(Self, &@io.BinaryReader) -> Unit` and `pub impl @io.BinaryWriter for Tty`.
  - `Tty::window_size` changed from `-> WindowSize raise @os_error.OSError` to `-> WindowSize raise`.
  - External consumer story: consumers get a zero-dependency `moonbit-community/tty` module whose `Tty` plugs directly into standard-library `@io.BinaryWriter` adapters (`@io.Utf8Writer(tty)`, `@io.BufferedWriter(tty)`, `write_reader`) without pulling in `moonbitlang/async`.
  - No internal helper leaked: `BinaryWriterImpl` stays private on `Tty`, `write_ctrl` and `write_lock` stay private fields, and `Tty` remains opaque.
- Internal `internal/sidecar/pkg.generated.mbti`:
  - Imports switched to `"moonbitlang/core/async/io"`, `SidecarError::Unavailable(String)` and `pub impl Show for SidecarError` added (so missing-sidecar diagnostics remain readable through erased `Error`), `Connection::new` switched to `&@io.BinaryReader`/`&@io.BinaryWriter`, and `Sidecar` switched to `@io.BinaryWriter` (preserving `Sidecar::read_into`).
- All other `.mbti` files (`color`, `input`, `internal/lock`, `internal/input`, `internal/vt`, `internal/win32`) remained unchanged after `moon info`.

## Result notes

Validated on macOS arm64 with `moon 0.1.20261207` / `moonc v1.0.0-rc2+ca74ebe6d` / `moonrun 0.1.20261207`:

- `moon fmt --check`: clean.
- `moon check --deny-warn`: clean (0 warnings, 0 errors).
- `moon check --target wasm --deny-warn`: clean (0 warnings, 0 errors).
- `moon test --deny-warn`: 226 passed, 0 failed (1 unsupported platform-specific test).
- `moon test --target wasm --deny-warn`: 221 passed, 0 failed.
- `moon -C tests test . --deny-warn -v`: 6/6 passed (native and wasm `Tty::open`, `resize event`, and `terminal queries preserve interleaved input` against real PTYs).
- `moon -C tests/open check --deny-warn`, `tests/query`, `tests/resize` (native and wasm): clean.
- `moon check --target native scripts/ci_sidecars.mbtx --deny-warn`: clean (0 errors; only the expected `flate` experimental-package note on single-file `.mbtx`).
- `moon info`: reviewed `git diff -- '*.mbti'`; only the intended root and `internal/sidecar` deltas appeared.
- `git diff --check`: clean.

Windows behavior (notably `OrphanProcess::wait()` in `internal/sidecar`) remains to be confirmed on Windows CI.

## Open questions

- Top-level `tests/moon.mod` retains `moonbitlang/async@0.22.7` until
  `moonbit-community/pty` migrates to `moonbitlang/core/async`.
