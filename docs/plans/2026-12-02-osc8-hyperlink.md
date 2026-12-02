# OSC 8 Terminal Hyperlinks

## Goal

Expose OSC 8 terminal hyperlinks (`ESC ] 8 ; params ; URI ST` / `ESC ] 8 ; ; ST`)
through the root `Tty` command surface, both as direct/scoped/atomic methods and
as batched `Command` values, with control-character sanitization so untrusted
strings cannot break OSC framing.

## Status

Done.

## Context And Decisions

- Terminal applications frequently emit clickable links (URLs, documentation
  references, file URIs) either as plain labels or with SGR styling inside a
  hyperlink span.
- OSC 8 frames a link as:
  - open: `ESC ] 8 ; [id=<id>] ; <uri> ST`
  - close: `ESC ] 8 ; ; ST`
- Terminate with ST (`ESC \`), matching OSC 10/11/12/52 in `internal/vt`.
- Sanitization prevents OSC escape injection:
  - C0 controls (`< 0x20`, including ESC `0x1B`, BEL `0x07`, LF, CR, NUL),
    DEL (`0x7F`), and C1 controls (`U+0080..=U+009F`, including 8-bit ST
    `U+009C`) are stripped from both `uri` and `id`.
  - `:` and `;` are additionally stripped from `id` so callers cannot inject
    extra OSC 8 key/value parameters or break into the URI field.
  - If `id` is empty after sanitization, `id=` is omitted completely.
  - If `uri` is empty after sanitization, `write_begin_hyperlink` emits the
    clean closing sequence `ESC ] 8 ; ; ST` without a dangling `id=`.
- Root `Command` adds `BeginHyperlink(StringView, id~ : StringView?)` and
  `EndHyperlink` (matching `BeginSynchronizedUpdate` / `EndSynchronizedUpdate`)
  so callers can interleave SGR styling commands and `Print` inside a single
  atomic `Tty::execute` batch.
- Root `Tty` adds `begin_hyperlink`, `end_hyperlink`, atomic `write_hyperlink`
  (single `Tty::write` for `start + label + end`), and cancellation-safe
  `with_hyperlink` (closing with `defer @async.protect_from_cancel(...)`).
- Unsupported terminals ignore OSC 8; no capability query or active-link state
  tracking is added.

## References Or Standards

- Egmont Koblinger, *Hyperlinks (a.k.a. HTML-like anchors) in terminal
  emulators* (OSC 8 specification).

## Target Files

- `internal/vt/hyperlink.mbt`
- `internal/vt/hyperlink_test.mbt`
- `style.mbt`
- `command.mbt`
- `tty_wbtest.mbt`
- `tty_test.mbt`
- `README.md`
- `docs/architecture.md`
- `docs/plan.md`
- generated `.mbti` files from `moon info`

## Public API Changes

Root package additions:

- `Command::BeginHyperlink(StringView, id~ : StringView?)`
- `Command::EndHyperlink`
- `Tty::begin_hyperlink(Self, StringView, id? : StringView) -> Unit`
- `Tty::end_hyperlink(Self) -> Unit`
- `Tty::write_hyperlink(Self, StringView, StringView, id? : StringView) -> Unit`
- `Tty::with_hyperlink(Self, StringView, id? : StringView, async () -> T) -> T`

Internal VT package additions:

- `end_hyperlink : Bytes`
- `begin_hyperlink(StringView, id? : StringView) -> Bytes`
- `write_begin_hyperlink(@buffer.Buffer, StringView, id? : StringView) -> Unit`
- `hyperlink(StringView, StringView, id? : StringView) -> Bytes`
- `write_hyperlink(@buffer.Buffer, StringView, StringView, id? : StringView) -> Unit`

No new public type, parser state, input event, platform backend, dependency, or
capability query is introduced.

## Invariants

- `Tty` remains the public output-command surface.
- `internal/vt` remains byte-sequence-only and does not own output streams.
- Untrusted `uri` and `id` inputs cannot inject C0/DEL/C1 control characters or
  break OSC 8 framing.
- The package does not track active hyperlink state; input decoding is unchanged.

## Acceptance Criteria

- Internal VT helpers emit spec-compliant OSC 8 sequences terminated by ST,
  sanitize control bytes and illegal `id` delimiters, omit empty `id=`, and
  emit a clean closing sequence when `uri` sanitizes to empty.
- Root methods and `Command::BeginHyperlink` / `Command::EndHyperlink` reuse
  the same `internal/vt` builders.
- Generated `.mbti` diffs contain only the intended API additions.

## Validation Commands

- `moon fmt` passed; `moon fmt --check` passed.
- `moon check --deny-warn` passed.
- `moon check --target wasm --deny-warn` passed.
- `moon test internal/vt --deny-warn` passed: 32 tests.
- `moon test . --deny-warn` passed: 10 tests.
- `moon test --deny-warn` passed: 194 tests.
- `moon test --target wasm --deny-warn` passed: 188 tests.
- `moon info` passed and regenerated only the intended `.mbti` entries.
- `git diff --check` passed.

Validation ran on Windows (`moonc 1.0.0-rc1+3c0520448`). Tests verify the
emitted OSC 8 byte sequences, control-character sanitization, and `Command`
batching; manual terminal click verification was not performed in this run. To
check a terminal by hand:

```sh
printf '\033]8;;https://github.com/moonbit-community/tty\033\\moonbit-community/tty\033]8;;\033\\\n'
```

## Public API Audit

- Root `Tty` exposes `begin_hyperlink`, `end_hyperlink`, `write_hyperlink`, and
  `with_hyperlink` for plain atomic links as well as styled/multi-part links.
- Root `Command` gains `BeginHyperlink` and `EndHyperlink` so links compose
  with SGR commands in `Tty::execute`. `Command` is `pub(all)`, so new variants
  break exhaustive downstream matches; `Command` is intended to be constructed
  by callers rather than matched.
- Internal VT exposes the low-level `Bytes` and `@buffer.Buffer` builders for
  the root package.
- No public parser state, platform handle, input event, mutable field, or
  terminal state model was added.
- Generated `.mbti` diffs were reviewed and contain only the intended additions.

## Result Notes

- Added OSC 8 sequence builders and sanitization helpers in
  `internal/vt/hyperlink.mbt` and tests in `internal/vt/hyperlink_test.mbt`.
- Added root `Tty` methods and `Command` variants for OSC 8 hyperlinks.
- Added root encoding, equality, and debug-print tests, and updated README,
  architecture notes, and the execution board.

## Open Questions

- None.
