# DECSCUSR Cursor Style

## Goal

Expose DECSCUSR cursor style selection (`CSI Ps SP q`) through the root `Tty`
command surface, both as direct/scoped methods and as a batched `Command` value,
without tracking the terminal's previous cursor style.

## Status

Done.

## Context And Decisions

- Interactive text prompts and modal terminal interfaces switch cursor shapes
  (for example bar while editing, block or default otherwise) and restore the
  terminal's default cursor style on exit, error, or cancellation.
- DECSCUSR uses fixed five-byte sequences (`CSI Ps SP q`):
  - `0`: terminal default (`ESC [ 0 SP q`)
  - `1`: blinking block (`ESC [ 1 SP q`)
  - `2`: steady block (`ESC [ 2 SP q`)
  - `3`: blinking underline (`ESC [ 3 SP q`)
  - `4`: steady underline (`ESC [ 4 SP q`)
  - `5`: blinking bar (`ESC [ 5 SP q`, xterm extension)
  - `6`: steady bar (`ESC [ 6 SP q`, xterm extension)
- Keeping the seven fixed `Bytes` constants in `internal/vt/cursor.mbt` avoids
  allocation and matches existing constants like `hide_cursor` and
  `save_cursor`.
- `CursorStyle` lives in the root package with `#derive(Eq, Debug)` and
  `pub(all)` so callers can construct, compare, and debug-inspect
  `Command::SetCursorStyle(...)` values, matching `MouseTrackingMode`.
- `Tty::with_cursor_style` sets the requested style and restores
  `CursorStyle::Default` inside `defer @async.protect_from_cancel(...)`. Because
  DECSCUSR does not stack previous styles, exit always restores the terminal's
  configured default, matching `Tty::with_top_bottom_margins`.
- Unsupported terminals ignore DECSCUSR; no capability query is added.

## References Or Standards

- DEC VT520 / xterm control sequences: Set Cursor Style (DECSCUSR,
  `CSI Ps SP q`).

## Target Files

- `internal/vt/cursor.mbt`
- `internal/vt/cursor_test.mbt`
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

- `pub(all) enum CursorStyle` (`Default`, `BlinkingBlock`, `SteadyBlock`,
  `BlinkingUnderline`, `SteadyUnderline`, `BlinkingBar`, `SteadyBar`) with
  `#derive(Eq, Debug)`
- `Command::SetCursorStyle(CursorStyle)`
- `Tty::set_cursor_style(Self, CursorStyle) -> Unit`
- `Tty::with_cursor_style(Self, CursorStyle, async () -> T) -> T`

Internal VT package additions:

- `cursor_style_default : Bytes`
- `cursor_style_blinking_block : Bytes`
- `cursor_style_steady_block : Bytes`
- `cursor_style_blinking_underline : Bytes`
- `cursor_style_steady_underline : Bytes`
- `cursor_style_blinking_bar : Bytes`
- `cursor_style_steady_bar : Bytes`

No new parser state, input event, platform backend, dependency, or capability
query is introduced.

## Invariants

- `Tty` remains the public output-command surface.
- `internal/vt` remains byte-sequence-only and does not own output streams.
- The package does not remember, infer, or stack cursor style state.
- Input decoding is unchanged.

## Acceptance Criteria

- Internal VT constants emit `ESC [ 0 q` through `ESC [ 6 q`.
- `Tty::set_cursor_style`, `Tty::with_cursor_style`, and
  `Command::SetCursorStyle` share the same mapping from `CursorStyle` to
  DECSCUSR bytes.
- Generated `.mbti` diffs contain only the intended API additions.

## Validation Commands

- `moon fmt` passed; `moon fmt --check` passed.
- `moon check --deny-warn` passed.
- `moon check --target wasm --deny-warn` passed.
- `moon test internal/vt --deny-warn` passed: 29 tests.
- `moon test . --deny-warn` passed: 10 tests.
- `moon test --deny-warn` passed: 191 tests.
- `moon test --target wasm --deny-warn` passed: 185 tests.
- `moon info` passed and regenerated only the intended `.mbti` entries.
- `git diff --check` passed.

Validation ran on Windows (`moonc 1.0.0-rc1+3c0520448`). Tests verify the
emitted DECSCUSR byte sequences and `Command` batching; manual terminal visual
verification was not performed in this run. To check a terminal by hand:

```sh
printf '\033[6 q' && sleep 1 && printf '\033[0 q'
```

## Public API Audit

- Root `Tty` exposes `set_cursor_style` and `with_cursor_style` alongside
  `CursorStyle` so callers do not hardcode raw DECSCUSR escape bytes and get
  cancellation-safe restoration to `Default`.
- Root `Command` gains `SetCursorStyle(CursorStyle)` so cursor style changes can
  join a `Tty::execute` batch. `Command` is `pub(all)`, so the new variant is a
  breaking change for exhaustive downstream matches; `Command` is intended to be
  constructed by callers rather than matched.
- Internal VT exposes seven fixed `Bytes` constants for the root mapping helper.
- No public parser state, platform handle, input event, mutable field, or
  terminal state model was added.
- Generated `.mbti` diffs were reviewed and contain only the intended additions.

## Result Notes

- Added DECSCUSR byte constants in `internal/vt/cursor.mbt` and tests in
  `internal/vt/cursor_test.mbt`.
- Added `CursorStyle`, `Tty::set_cursor_style`, `Tty::with_cursor_style`, and
  `Command::SetCursorStyle`.
- Added root encoding, equality, and debug-print tests, and updated README,
  architecture notes, and the execution board.

## Open Questions

- None.
