# Bracketed Paste Without Timeout

## Goal

Remove the per-byte `esc_timeout_ms` timeout from bracketed paste decoding so
chunked or slow pastes wait for the closing `CSI 201 ~` marker without
prematurely failing as `Unknown` or leaking trailing paste bytes as key events.

## Status

Done.

## Context And Decisions

- `esc_timeout_ms` (default 50ms) exists to disambiguate a standalone `ESC` key
  or incomplete escape prefix from a full escape sequence.
- Once the decoder has read the complete opening marker `CSI 200 ~`, there is no
  ambiguity about whether a bracketed paste is in progress.
- Reusing `esc_timeout_ms` for every byte inside `read_bracketed_paste` causes
  legitimate pastes split across slow SSH, tmux, or PTY chunks to time out into
  `Unknown(b"\x1b[200~...")`, leaving subsequent paste payload bytes to be
  parsed as ordinary keystrokes.
- Matching `crossterm` and `ultraviolet`, bracketed paste decoding applies
  neither a memory/size cap nor a timeout: once `CSI 200 ~` is seen,
  `read_bracketed_paste` reads until `CSI 201 ~` arrives.
- External cancellation (for example `Tty::query_*` timeouts or caller-supplied
  `@async.with_timeout_opt`) and out-of-band `Resized` interruptions remain safe
  because `EventReader::read_event` rolls back `self.read` via
  `errdefer self.rollback_to(start)` while preserving buffered bytes in
  `self.data[0..self.tail]`. The next `read_event` replays the buffered bytes
  and resumes waiting for `CSI 201 ~`.
- If the underlying stream reaches EOF before `CSI 201 ~`, `source.read_byte()`
  propagates the stream error (such as `@io.ReaderClosed`), matching existing
  immediate-EOF behavior for incomplete sequences.

## References Or Standards

- xterm Bracketed Paste Mode (`CSI ? 2004 h/l`, `CSI 200 ~ ... CSI 201 ~`).
- Issue #76 discussion on bracketed paste bounds and timeout semantics.

## Target Files

- `internal/input/decoder.mbt`
- `internal/input/decoder_test.mbt`
- `docs/architecture.md`
- `docs/plan.md`
- `docs/plans/2026-12-03-bracketed-paste-no-timeout.md`

## Public API Changes

None.

- `pkg.generated.mbti` (root), `input/pkg.generated.mbti`, and
  `internal/input/pkg.generated.mbti` remain unchanged.
- Only the private helper `read_bracketed_paste` drops its `esc_timeout_ms~`
  parameter and `@async.with_timeout_opt` wrapper.

## Invariants

- `EventReader` remains the sole low-level byte-to-event decoder.
- Bracketed paste payloads are still delivered as one `Input(Paste(String))`
  event when valid UTF-8, or `Input(Unknown(Bytes))` when invalid UTF-8.
- Standalone `ESC`, `CSI`, `SS3`, `OSC`, and multi-byte UTF-8 decoding keep
  their existing `esc_timeout_ms` disambiguation semantics.
- Cancellation and `Resized` during a paste preserve already-read bytes without
  dropping or splitting the paste payload.

## Acceptance Criteria

- Chunked pastes with inter-chunk delays exceeding `esc_timeout_ms` (including
  splits inside the payload or inside `CSI 201 ~`) decode cleanly as
  `Input(Paste(...))` and leave following bytes intact.
- Cancelling `EventReader::read_event` mid-paste preserves buffered bytes so a
  subsequent `read_event` completes the paste.
- An unclosed paste reaching EOF propagates `@io.ReaderClosed` instead of
  emitting partial paste text.
- All `.mbti` files remain unchanged.

## Validation Commands

- `moon fmt` passed; `moon fmt --check` passed.
- `moon test internal/input --deny-warn` passed: 68 tests.
- `moon check --deny-warn` passed.
- `moon check --target wasm --deny-warn` passed.
- `moon test --deny-warn` passed: 205 tests.
- `moon test --target wasm --deny-warn` passed: 199 tests.
- `moon info` passed with zero `.mbti` diff.
- `git diff --check` passed.

Validation ran on Windows (`moonc 1.0.0-rc1+3c0520448`).

## Public API Audit

- Root `pkg.generated.mbti`, `input/pkg.generated.mbti`, and
  `internal/input/pkg.generated.mbti` are unchanged.
- Only the private `read_bracketed_paste` helper changed; no new types, fields,
  helpers, or public signatures were introduced.

## Result Notes

- Removed `esc_timeout_ms` timeout from `read_bracketed_paste` in
  `internal/input/decoder.mbt` and clarified `EventReader::read_event` doc
  comments.
- Replaced the old timeout-to-`Unknown` test in
  `internal/input/decoder_test.mbt` with tests covering delayed payload chunks,
  delayed `CSI 201 ~` closing markers, mid-paste cancellation recovery, and EOF
  propagation.
- Updated `docs/architecture.md` and `docs/plan.md`.

## Open Questions

- None.
