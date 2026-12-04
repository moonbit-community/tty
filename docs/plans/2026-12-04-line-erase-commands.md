# Line Erase Commands

## Goal

Add root `Tty` write-through helpers for `CSI K` and `CSI 1 K` so callers can
erase part of the current line without importing `internal/vt` or building a
`Tty::execute` batch.

## Status

Done.

## Context And Decisions

- `internal/vt` already owns the byte constants `erase_line_right`,
  `erase_line_left`, and `erase_line_all`, and `Command::EraseLineRight` /
  `Command::EraseLineLeft` already exist for batched output.
- Root `Tty` exposed only `erase_line_all`, so "erase to end of line" required
  `tty.execute() <| [EraseLineRight]` or a reach into the internal VT package.
- Add both direction variants together: an `erase_line_all` that sits next to
  only one of its two halves would keep the same gap for the other direction,
  and the internal VT and `Command` surfaces already model all three.
- Keep the naming aligned with the existing `erase_line_all` and the internal VT
  constants rather than introducing `clear_to_end_of_line` style names.
- These are output-side commands only. The package does not track the cursor
  column, the erased region, or terminal support; no capability query is added.

## References Or Standards

- ECMA-48 Erase in Line (EL), `CSI Ps K`: `Ps` 0 or omitted erases from the
  cursor to the end of the line, `Ps` 1 erases from the start of the line to the
  cursor, `Ps` 2 erases the whole line.

## Target Files

- `style.mbt`
- `docs/plan.md`
- generated `pkg.generated.mbti` from `moon check` / `moon info`

`internal/vt/erase.mbt` and `command.mbt` are intentionally untouched: the byte
constants and `Command` variants already exist.

## Public API Changes

Root package additions:

- `Tty::erase_line_right(Self) -> Unit` emitting `CSI K`
- `Tty::erase_line_left(Self) -> Unit` emitting `CSI 1 K`

No new public type, field, parser state, input event, platform backend,
dependency, or capability query is proposed. Additive and non-breaking.

## Invariants

- `Tty` remains the public output-command surface; VT bytes stay internal.
- `internal/vt` remains byte-sequence-only and does not own an output stream.
- The package does not remember, infer, or expose cursor or line state.
- Each helper writes exactly the bytes of the matching internal VT constant.

## Acceptance Criteria

- `Tty::erase_line_right` writes `CSI K` and `Tty::erase_line_left` writes
  `CSI 1 K`, matching `internal/vt.erase_line_right` / `erase_line_left`.
- Generated `.mbti` diffs contain only the two added root methods.
- No `.mbti` change in `internal/vt`, `input`, or `color`.

## Validation Commands

- `moon fmt --check`
- `moon check --deny-warn`
- `moon check --target wasm --deny-warn`
- `moon test internal/vt --deny-warn`
- `moon test --deny-warn`
- `moon test --target wasm --deny-warn`
- review generated `.mbti` diff
- `git diff --check`

## Public API Audit

- Root `.mbti` adds only `Tty::erase_line_left` and `Tty::erase_line_right`.
- No public type, mutable field, parser state, input event, platform handle,
  backend selection, dependency, or capability query was added.
- No internal helper leaked: the methods call the existing internal VT byte
  constants and expose no bytes or builder type.
- Generated `.mbti` was reviewed after `moon check`.

## Result Notes

- Root `Tty` now mirrors the internal VT and `Command` erase trio:
  `erase_line_right`, `erase_line_left`, `erase_line_all`.
- No behavior change to existing methods; `examples/*` and `Command` bytes are
  untouched.
- Root write-through methods are one-line `self.write(@vt.<constant>)` calls and
  the underlying byte values are already asserted in
  `internal/vt/erase_test.mbt`, so no new root test was added, matching the
  existing `erase_line_all` / `erase_display` / `erase_scrollback` coverage.

## Validation Results

- `moon fmt --check` passed.
- `moon check --deny-warn` passed.
- `moon check --target wasm --deny-warn` passed.
- `moon test internal/vt --deny-warn` passed: 36 tests.
- `moon test --deny-warn` passed: 205 tests.
- `moon test --target wasm --deny-warn` passed: 199 tests.
- `moon info` passed and left the regenerated `.mbti` unchanged.
- generated `.mbti` diff is the two added root methods only.
- `git diff --check` passed.

## Open Questions

- None.
