# Return `Event?` From `Tty::read_event`

## Goal

Change `Tty::read_event` (and internal `EventReader::read_event`) from returning
`Event` and signaling EOF via an error to returning `Event?` (`None` on EOF),
aligning with MoonBit's standard stream-EOF convention and keeping `Event` a
pure value type (`Input` / `Resize`).

## Status

Done. Design approved by user (Option A: flush incomplete sequences including
unclosed bracketed paste as `Unknown` on EOF, then return `None` on the next
call).

## Context and decisions

- MoonBit stream APIs consistently signal clean end-of-stream with `Option`
  (`None`), including `Iter::next() -> T?`, `@core_io.BinaryReader::read() ->
  Bytes?`, `@core_io.TextReader::read_line() -> String?`, and
  `Sidecar::read_frame() -> Frame?`.
- Returning `Event?` lets callers write `while tty.read_event() is Some(event)`
  without `catch { @core_io.ReaderError::UnexpectedEof => break }` boilerplate
  and without importing `moonbitlang/core/async/io` just to detect terminal EOF.
- Keeping `Event` as `Input | Resize` (rather than adding an `Event::Closed`
  sentinel variant) prevents EOF from leaking into downstream pure event
  handlers and message queues.
- Because PR #111 already unified `ByteReader::read_into(Self, MutArrayView[Byte])
  -> Int32` across native (`moonbitlang/core/async/tty`), wasm
  (`internal/sidecar`), and test pipes (`memory_pipe`), `0` already denotes
  clean EOF everywhere; `tty_native.mbt`, `tty_wasm.mbt`, `internal/sidecar/`,
  and the `ByteReader` trait need no changes.
- Mid-event EOF semantics in `internal/input`:
  - Clean EOF at an event boundary (before any byte of an event is read)
    returns `None`.
  - Timeout-disambiguated incomplete prefixes (`ESC`, `ESC [`, `ESC ]`,
    `ESC O`, incomplete CSI/OSC/UTF-8) hitting EOF flush identically to
    `esc_timeout_ms` timeout (`Key(Escape)`, `Alt+[`, `Alt+]`, or
    `Unknown(bytes)`), commit the decode buffer, and return `None` on the next
    `read_event` call.
  - An unclosed bracketed paste (`CSI 200 ~ ...` + EOF) flushes as
    `Some(Input(Unknown(bytes)))` without emitting partial `Paste` text,
    commits the buffer, and returns `None` on the next `read_event` call. This
    keeps all incomplete-sequence behavior consistent, requires no new error
    type, and drops `internal/input`'s runtime `@core_io` import.
- Root `Tty::query_*` methods treat EOF from `read_internal_event()` the same as
  timeout (`None` for cursor-position and dynamic-color queries; `false` for
  kitty keyboard support).
- `pending_input` and `resize_pending` are still drained as `Some(...)` before
  reading from the underlying stream, and cancellation checking via
  `@async.is_being_cancelled()` is preserved.

## References or standards

- `docs/architecture.md` (Root Package, `input`, Internal Input Decoder)
- `docs/plans/2026-12-03-bracketed-paste-no-timeout.md`
- `docs/plans/2026-12-07-input-byte-reader-read-into.md`

## Target files

- `internal/input/moon.pkg`
- `internal/input/decoder.mbt`
- `internal/input/decoder_test.mbt`
- `internal/input/pkg.generated.mbti`
- `internal/input/decoder_wbtest.mbt`
- `internal/win32/encoder_wbtest.mbt`
- `tty.mbt`
- `pkg.generated.mbti`
- `examples/raw/main.mbt`
- `examples/cursor/main.mbt`
- `examples/input/main.mbt`
- `examples/input/moon.pkg`
- `examples/pager/main.mbt`
- `examples/pager/moon.pkg`
- `examples/agent/main.mbt`
- `examples/agent/moon.pkg`
- `tests/open/main.mbt`
- `tests/resize/main.mbt`
- `tests/query/main.mbt`
- `README.md`
- `docs/architecture.md`
- `docs/plan.md`
- `docs/plans/2026-12-07-tty-read-event-option.md`

## Public API changes

- **Breaking** in root `moonbit-community/tty` (`pkg.generated.mbti`):
  - `pub async fn Tty::read_event(Self, esc_timeout_ms? : Int32) -> Event`
    changes to
    `pub async fn Tty::read_event(Self, esc_timeout_ms? : Int32) -> Event?`.
- Internal `moonbit-community/tty/internal/input`
  (`internal/input/pkg.generated.mbti`):
  - `pub async fn[R : ByteReader] EventReader::read_event(Self, R, esc_timeout_ms? : Int32) -> Event`
    changes to `-> Event?`.
- `input/pkg.generated.mbti`, `color/pkg.generated.mbti`, and
  `internal/sidecar/pkg.generated.mbti` stay unchanged.

## Invariants

- Root `Event` stays exhaustive over `Input(@input.InputEvent)` and
  `Resize(WindowSize)`.
- Clean EOF at an event boundary returns `None`; repeated calls on a closed
  stream keep returning `None`. When a one-shot EOF (such as Ctrl-D on a native
  cooked terminal) terminates an incomplete sequence, `EventReader` retains
  `pending_eof` so the next `read_event` returns `None` before reading further.
- Real transport or protocol errors (such as OS read errors or `SidecarError`)
  continue to raise rather than collapsing into `None`.
- Incomplete sequences never emit partial `Paste` text; invalid or truncated
  sequences become `Input(Unknown(bytes))` (or `Key(Escape)` / `Alt+[` /
  `Alt+]` for their respective prefixes) and advance the buffer cleanly.
- Mid-event cancellation and `Resized` rollback semantics remain intact.

## Acceptance criteria

- `Tty::read_event` returns `Event?` (`None` on EOF) and callers in `examples/`
  and `tests/` use `while tty.read_event(...) is Some(event)` without importing
  `moonbitlang/core/async/io`.
- Unit tests cover clean EOF on an empty stream, EOF after decoded events, EOF
  during standalone `ESC` / `ESC [` / `ESC ]` / `ESC O` / incomplete CSI /
  incomplete UTF-8 / unclosed bracketed paste, and cancellation preservation.
- All native, wasm, and PTY integration tests pass with `--deny-warn`.
- Generated `.mbti` diff contains only the intended `read_event` return type
  change in root and `internal/input`.

## Validation commands

- `moon test internal/input --deny-warn` — passed (79/79).
- `moon fmt` / `moon fmt --check` — passed.
- `moon check --deny-warn` — passed.
- `moon check --target wasm --deny-warn` — passed.
- `moon test --deny-warn` — passed (226/226, including native and wasm PTY
  integration tests in `tests/pty_test.mbt`).
- `moon test --target wasm --deny-warn` — passed (220/220).
- `moon info` — passed; `.mbti` diff reviewed and matches intended changes.
- `git diff --check` — passed.

## Public API audit

- Changed (breaking):
  - `moonbit-community/tty`: `pub async fn Tty::read_event(Self, esc_timeout_ms? : Int32) -> Event`
    → `-> Event?`.
- Changed (internal package, non-downstream):
  - `moonbit-community/tty/internal/input`:
    `pub async fn[R : ByteReader] EventReader::read_event(Self, R, esc_timeout_ms? : Int32) -> Event`
    → `-> Event?`.
- External consumer story: callers iterate terminal events with
  `while tty.read_event() is Some(event)` without importing
  `moonbitlang/core/async/io` or catching EOF exceptions, while `Event` stays
  an exhaustive value enum over `Input` and `Resize`.
- No internal helpers, types, fields, or error types leaked into public API.
- `input/pkg.generated.mbti`, `color/pkg.generated.mbti`, and
  `internal/sidecar/pkg.generated.mbti` are unchanged.
- Generated `.mbti` files were reviewed via `git diff -- '*.mbti'` after
  `moon info`.

## Result notes

- Updated `internal/input/decoder.mbt` so `EventReader::fill` returns `Bool`,
  `EventReader::read_byte` returns `Byte?`, and `EventReader::read_event`
  returns `Event?`, flushing timeout-disambiguated incomplete prefixes and
  unclosed bracketed pastes on mid-sequence EOF while preserving a one-shot
  `pending_eof` so the next `read_event` returns `None` before reading further.
  Removed the unused runtime `moonbitlang/core/async/io` import from
  `internal/input/moon.pkg`.
- Updated `tty.mbt` so `Tty::read_event` returns `Event?` and `query_*`
  treat stream EOF consistently with timeout (`None` / `false`).
- Updated `examples/{raw,cursor,input,pager,agent}`, `tests/{open,resize,query}`,
  `internal/input/decoder_test.mbt`, and `internal/win32/encoder_wbtest.mbt`,
  removing now-unused `moonbitlang/core/async/io` imports from
  `examples/{input,pager,agent}/moon.pkg`.
- Updated `README.md`, `docs/architecture.md`, and `docs/plan.md`.

## Open questions

- None.
