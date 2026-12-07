# Refactor `ByteReader` and `EventReader` to `read_into`

## Goal

Eliminate all per-byte `.read_exactly(1)[0]` calls across the input decoder,
native/wasm `Tty` backends, and tests by reshaping `internal/input.ByteReader`
to `read_into(Self, MutArrayView[Byte]) -> Int32` and filling `EventReader`'s
buffer in chunks.

## Status

Implemented and validated. Design approved by user (Option A: single-method
`ByteReader::read_into` + `@core_io.ReaderError::UnexpectedEof` on EOF +
removing unused `Sidecar` `@async/io.Reader` impl).

## Context and decisions

- `ByteReader::read_byte(Self) -> Byte` forced every backend (`tty_native.mbt`,
  `tty_wasm.mbt`) and test pipe (`internal/input/decoder_test.mbt`,
  `internal/win32/encoder_wbtest.mbt`) to call `.read_exactly(1)[0]`, allocating
  a 1-byte `Bytes` per input byte and invoking `wait_resize()` on native for
  every byte of a multi-byte sequence.
- On native, `moonbitlang/core/async/tty`'s `Tty::wait_resize()` already peeks
  available bytes into its internal `BinaryReaderController`; following it with
  `self.backend.read_into(dst)` copies the ready chunk directly into
  `EventReader.data` without an extra `peek()` call or `Bytes`/`BytesView?`
  allocation.
- On native, `@core_tty.open()` returns one shared controlling-terminal backend
  per event loop. To avoid losing prefetched bytes (or splitting `pending_input`,
  `write_lock`, and `resize_pending`) across `Tty::open()` calls, native
  `Tty::open()` caches the single `Tty` instance keyed by
  `physical_equal(tty.backend, backend)` so it shares one handle within an event
  loop and automatically creates a fresh `Tty` in subsequent event loops.
- `EventReader` tracks an event-start cursor `head` (`0 <= head <= read <= tail
  <= data.length()`) so `commit()` advances `head` in O(1) without shifting the
  remaining buffered chunk on every event; `ensure_capacity` compacts live bytes
  in place before growing, `rollback()` rewinds `read` to `head` so mid-event
  compaction preserves rollback invariants, and `commit()` shrinks oversized
  buffers back to `EventReaderInitialBufferCapacity` once fully drained.
- `BytesView::copy_to_bytes` (package-private local method in `internal/input`)
  always allocates an independent `Bytes` copy for views backed by
  `EventReader.data`, avoiding `BytesView::to_owned()` returning a mutable alias
  when an event exactly fills the buffer.
- `EventReader::read_event` and `Tty::read_event` check
  `@async.is_being_cancelled()` before consuming prefetched bytes so an
  already-cancelled task never steals a buffered event.
- `Tty` documents the single-reader contract (`Coordinate reads and terminal
  queries from one task`), matching `moonbitlang/core/async/tty`.
- On EOF (`read_into` returning `0`), `EventReader::fill` raises
  `@core_io.ReaderError::UnexpectedEof` instead of inventing a new internal
  error type that downstream callers of `Tty::read_event` could not import.
  `examples/input`, `examples/pager`, and `examples/agent` are updated from
  catching `@async/io.ReaderClosed` to `@core_io.ReaderError::UnexpectedEof`,
  fixing both wasm and native EOF handling.
- `EventReaderInitialBufferCapacity` is raised from `8` to `64` so common
  multi-byte sequences (CSI, SGR mouse, kitty, win32, OSC) fit in a single
  `read_into` fill while long inputs such as bracketed paste continue growing
  geometrically.
- On wasm, `internal/sidecar.Sidecar` adds `Sidecar::read_into(Self,
  MutArrayView[Byte]) -> Int32` draining `self.pending` directly and removes its
  unused `read_buf : @async/io.ReaderBuffer` and `impl @async/io.Reader` so
  there is only one read path on `Sidecar`.
- Test suites in `internal/input` and `internal/win32` switch from
  `@async/io.PipeRead` to `moonbitlang/core/async/io`'s `memory_pipe()` /
  `MemoryPipeRead`, which implements `read_into(MutArrayView[Byte])` natively on
  both native and wasm.

## References or standards

- `docs/architecture.md` (Input Decoding and Cross-Platform Model)
- `moonbitlang/core/async/tty` (`Tty::wait_resize`, `Tty::read_into`)
- `moonbitlang/core/async/io` (`ReaderError::UnexpectedEof`, `memory_pipe`)

## Target files

- `internal/input/moon.pkg`
- `internal/input/decoder.mbt`
- `internal/input/decoder_test.mbt`
- `internal/input/pkg.generated.mbti`
- `tty.mbt`
- `tty_native.mbt`
- `tty_wasm.mbt`
- `internal/sidecar/sidecar.mbt`
- `internal/sidecar/pkg.generated.mbti`
- `internal/win32/moon.pkg`
- `internal/win32/encoder_wbtest.mbt`
- `examples/input/moon.pkg`, `examples/input/main.mbt`
- `examples/pager/moon.pkg`, `examples/pager/main.mbt`
- `examples/agent/moon.pkg`, `examples/agent/main.mbt`
- `tests/open/main.mbt`, `tests/pty_test.mbt`

## Public API changes

- Root `pkg.generated.mbti`, `input/pkg.generated.mbti`, and
  `color/pkg.generated.mbti`: **unchanged** (no external public API change).
- Internal `internal/input/pkg.generated.mbti`: `ByteReader::read_byte(Self) ->
  Byte` replaced by `ByteReader::read_into(Self, MutArrayView[Byte]) -> Int32`.
- Internal `internal/sidecar/pkg.generated.mbti`: adds `Sidecar::read_into(Self,
  MutArrayView[Byte]) -> Int32` and removes unused `@async/io.Reader` impl and
  methods (`_direct_read`, `_get_internal_buffer`, `drop`, `read`, `read_all`,
  `read_exactly`, `read_some`, `read_until`).

## Invariants

- Zero `.read_exactly(1)[0]` calls remain in the repository.
- `EventReader` rollback on cancellation and resize mid-sequence remains intact
  (`errdefer self.rollback()` rewinds `read` to `head`, preserving
  already-buffered bytes in `self.data[head:tail]` even after mid-event
  compaction).
- `esc_timeout_ms` cancellation occurs cleanly while waiting in
  `source.read_into(...)` (`wait_resize()` on native, `read_frame()` on wasm)
  without losing buffered input.
- EOF raises `@core_io.ReaderError::UnexpectedEof` uniformly across native,
  wasm, and tests.
- Root `pkg.generated.mbti` remains byte-identical.

## Acceptance criteria

- All existing unit, white-box, and real-PTY tests pass on native and wasm with
  `--deny-warn`.
- New tests in `internal/input/decoder_test.mbt` verify single-fill chunked
  decoding, short-read/multi-chunk growth, and EOF raising
  `@core_io.ReaderError::UnexpectedEof`.
- `moon info` leaves root `pkg.generated.mbti`, `input/pkg.generated.mbti`, and
  `color/pkg.generated.mbti` unchanged.

## Validation commands

```sh
moon fmt --check
moon check --deny-warn
moon check --target wasm --deny-warn
moon test internal/input --deny-warn
moon test internal/win32 --deny-warn
moon test --deny-warn
moon test --target wasm --deny-warn
moon -C tests test . --deny-warn
moon info
git diff --check
```

## Public API audit

- External `.mbti` surface (`pkg.generated.mbti`, `input/pkg.generated.mbti`,
  `color/pkg.generated.mbti`): **no changes** (`git diff -- pkg.generated.mbti
  input/pkg.generated.mbti color/pkg.generated.mbti` is empty after `moon
  info`).
- **Observable runtime EOF behavior change on wasm**: previously `Tty::read_event`
  raised `@core_io.ReaderError::UnexpectedEof` on native and
  `@async/io.ReaderClosed` on wasm. Both targets now uniformly raise
  `@core_io.ReaderError::UnexpectedEof` on EOF. Downstream wasm callers that
  explicitly matched `@async/io.ReaderClosed` must match
  `@core_io.ReaderError::UnexpectedEof` instead (`examples/input`,
  `examples/pager`, and `examples/agent` were updated in this change).
- **Native handle sharing**: `Tty::open()` on native now returns the shared
  per-event-loop `Tty` handle matching `moonbitlang/core/async/tty`, preserving
  buffered input and coordinating `write_lock`/`pending_input`/`resize_pending`
  across handle handoffs.
- `internal/input/pkg.generated.mbti`: only `ByteReader::read_byte(Self) ->
  Byte` changed to `ByteReader::read_into(Self, MutArrayView[Byte]) -> Int32`.
  `EventReader::fill` stays package-private; `moonbitlang/core/async/io` does
  not leak into the interface.
- `internal/sidecar/pkg.generated.mbti`: adds `Sidecar::read_into(Self,
  MutArrayView[Byte]) -> Int32` and removes the unused `@async/io.Reader` impl
  and its 8 methods (`_direct_read`, `_get_internal_buffer`, `drop`, `read`,
  `read_all`, `read_exactly`, `read_some`, `read_until`).
- No internal helper leaked into public API.

## Result notes

Validated on macOS (including after addressing both rounds of `codex review`
findings):

- `rg -n "read_exactly\(1\)" . -g '*.mbt'`: 0 matches.
- `moon fmt --check`: clean.
- `moon check --deny-warn`: clean (0 warnings, 0 errors).
- `moon check --target wasm --deny-warn`: clean (0 warnings, 0 errors).
- `moon test --deny-warn`: 216 passed, 0 failed.
- `moon test --target wasm --deny-warn`: 210 passed, 0 failed.
- `moon -C tests test . --deny-warn`: 6 passed, 0 failed (native and wasm
  real-PTY `Tty::open` including native close/reopen asserting `'a','b'` and
  `physical_equal`, `resize event`, and `terminal queries preserve interleaved
  input`).
- `moon info`: reviewed `git diff -- '*.mbti'`; only `internal/input` and
  `internal/sidecar` changed as planned.
- `git diff --check`: clean.

## Open questions

- `native_tty` in `tty_native.mbt` retains the cached per-event-loop `Tty`
  until a subsequent event loop calls `Tty::open()` because
  `moonbitlang/core/async` does not expose a public event-loop exit hook and
  MoonBit has no `WeakRef`. Completed oversized reads already shrink back to
  `EventReaderInitialBufferCapacity` on `EventReader::commit()`, but an
  un-drained partial paste or queued input would stay referenced until the next
  `Tty::open()` in a later event loop. If `moonbitlang/core/async` exposes a
  teardown hook later, `native_tty` should clear itself there.
