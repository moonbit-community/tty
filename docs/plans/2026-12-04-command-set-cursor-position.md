# Rename `Command::CursorPosition` to `Command::SetCursorPosition`

## Goal

Remove the name collision that makes the absolute-cursor-position output
command easy to confuse with the cursor position report value.

## Status

Done.

## Context and decisions

`Command::CursorPosition(Int32, Int32)` writes `CUP` while three other public
items already use the same word for different things:

- `Command::CursorPosition(Int32, Int32)` — batched output command
  (`command.mbt`).
- `CursorPosition { row, col }` — value returned by
  `Tty::query_cursor_position` (`tty.mbt`).
- `@input`'s stream event `CursorPosition(row~, col~)` (internal).

Read in a terminal library, `CursorPosition` reads like a query result, not like
an instruction to move the cursor. Renaming aligns the command with the rest of
the `Set*` family (`SetCursorStyle`, `SetTopBottomMargins`, `SetForeground`) and
with the existing method name `Tty::set_cursor_position`.

Decisions:

- Rename the variant instead of adding a second one. Keeping both would encode
  identical bytes but compare unequal, since `Command` derives `Eq`, and would
  leave the original confusion in place.
- Declare the variant with field labels, `SetCursorPosition(row~, col~)`, so
  call sites cannot swap row and column. `Command::BeginHyperlink(uri, id~)` and
  the internal stream event already use labeled variant fields.
- Payload stays `Int32` and encoding stays `@vt.write_cursor_position`, so
  emitted bytes and clamping of `0` to `1` are unchanged.
- `Command` stays `#non_exhaustive`; the rename is the only interface change.

## References or standards

- ECMA-48 `CUP` (`CSI row ; column H`), as implemented by
  `internal/vt/write_cursor_position`.
- `docs/plans/2026-05-21-root-cursor-position.md` and
  `docs/plans/2026-10-11-command-eq-debug.md` for the previous shape.

## Target files

- `command.mbt`
- `pkg.generated.mbti`
- `tty_test.mbt`, `tty_wbtest.mbt`
- `docs/plan.md` (TTY-35 row), `docs/architecture.md`
- this plan

## Public API changes

Removed: `Command::CursorPosition(Int32, Int32)`.

Added: `Command::SetCursorPosition(row~ : Int32, col~ : Int32)`.

Source breaking for callers that construct or pattern-match
`Command::CursorPosition`; not additional breaking for callers that already
match with a `Command::..` or `_` fallback, since `Command` is
`#non_exhaustive`. Pre-1.0 this needs a minor release (`0.9.0`); the version
bump happens in the release PR per `docs/release.md`.

## Invariants

- `SetCursorPosition(row=3, col=4)` produces the same bytes as the removed
  variant: `ESC [ 3 ; 4 H`, with `0` normalized to `1`.
- `Command` keeps `#derive(Eq, Debug)` and `#non_exhaustive`; no other variant
  changes name or payload.
- `internal/vt` stays byte-only: no new helper, no state.

## Acceptance criteria

- `command.mbt`, its tests, and the generated interface use only the new name.
- Root and `internal/vt` tests pass on native and wasm.
- Batched encoding, `Eq`, and `Debug` snapshots reflect the labeled variant.
- No unrelated public API diff in `pkg.generated.mbti`.

## Validation commands

- `moon fmt`
- `moon fmt --check`
- `moon check --deny-warn`
- `moon check --target wasm --deny-warn`
- `moon test . --deny-warn`, `moon test internal/vt --deny-warn`
- `moon test --deny-warn` and `moon test --target wasm --deny-warn`
- `moon check examples/agent examples/pager examples/input --deny-warn`
- `git diff --check`

## Public API audit

- Added: `Command::SetCursorPosition(row~ : Int32, col~ : Int32)`.
- Removed: `Command::CursorPosition(Int32, Int32)`.
- Unchanged: `Tty::set_cursor_position`, `Tty::query_cursor_position`,
  `CursorPosition` value type, `internal/input` stream event.
- Breaking: yes, for command constructors/patterns. The external consumer story
  is a mechanical rename plus labels: `CursorPosition(3, 4)` ->
  `SetCursorPosition(row=3, col=4)`.
- No internal helper became public. `internal/vt` surface is untouched.

## Result notes

- `moon fmt` and `moon fmt --check` passed.
- `moon check --deny-warn` and `moon check --target wasm --deny-warn` passed;
  `pkg.generated.mbti` shows only the renamed variant.
- `moon test --deny-warn` (native and wasm) passed, plus targeted
  `moon test . --deny-warn` and `moon test internal/vt --deny-warn`.
- `moon check examples/agent examples/pager examples/input --deny-warn`
  passed; the demos only call `Tty::set_cursor_position`, so no demo change was
  needed.
- `git diff --check` passed.

## Open questions

- None. The `#alias(..., deprecated=)` alternative was rejected because enum
  constructors would still compare unequal and would defer, not remove, the
  breaking change.
