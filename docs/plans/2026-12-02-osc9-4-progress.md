# OSC 9;4 Terminal Progress Indicator

## Goal

Expose OSC 9;4 terminal taskbar/tab progress bar commands
(`ESC ] 9 ; 4 ; <state> ; <progress> ST`) through the root `Tty` command
surface, both as direct/scoped methods and as a batched `Command` value, without
tracking active progress state.

## Status

Done.

## Context And Decisions

- CLI spinners, downloads, builds, and installers report native terminal
  progress state via OSC 9;4 (ConEmu / Windows Terminal / Ghostty / iTerm2 /
  VTE / WezTerm) and must clear the indicator reliably on exit, error, or task
  cancellation.
- OSC 9;4 uses five states terminated with ST (`ESC \`), matching OSC 10/11/12/52
  in `internal/vt`:
  - `0` (`Hidden`): `ESC ] 9 ; 4 ; 0 ; 0 ST`
  - `1` (`Normal(pct)`): `ESC ] 9 ; 4 ; 1 ; <pct> ST`
  - `2` (`Error(pct)`): `ESC ] 9 ; 4 ; 2 ; <pct> ST`
  - `3` (`Indeterminate`): `ESC ] 9 ; 4 ; 3 ; 0 ST`
  - `4` (`Paused(pct)`): `ESC ] 9 ; 4 ; 4 ; <pct> ST`
- Percentage values for `Normal`, `Error`, and `Paused` are clamped to `0..=100`
  during encoding, matching `clamp_byte_value` in `internal/vt/sgr.mbt`.
- `internal/vt/progress.mbt` keeps `progress_hidden` and
  `progress_indeterminate` as zero-allocation `Bytes` constants and exposes
  `write_progress_*` / `progress_*` helpers for the three parameterized states,
  reusing `write_decimal`, `count_decimal_digits`, and `bytes_from_buffer` from
  `internal/vt/sequence.mbt`.
- Root `ProgressState` derives `Eq` and `Debug`, and `Tty::with_progress`
  clears the progress indicator via
  `defer @async.protect_from_cancel(() => self.clear_progress())`.
- Unsupported terminals ignore OSC 9;4; no capability query or active-progress
  state tracking is added.

## References Or Standards

- ConEmu / Windows Terminal / Ghostty OSC 9;4 progress reporting sequence
  (`ESC ] 9 ; 4 ; st ; pr ST`).

## Target Files

- `internal/vt/progress.mbt`
- `internal/vt/progress_test.mbt`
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

- `pub(all) enum ProgressState` (`Hidden`, `Normal(Int32)`, `Error(Int32)`,
  `Indeterminate`, `Paused(Int32)`) with `#derive(Eq, Debug)`
- `Command::SetProgress(ProgressState)`
- `Tty::set_progress(Self, ProgressState) -> Unit`
- `Tty::clear_progress(Self) -> Unit`
- `Tty::with_progress(Self, ProgressState, async () -> T) -> T`

Internal VT package additions:

- `progress_hidden : Bytes`
- `progress_indeterminate : Bytes`
- `progress_normal(Int32) -> Bytes`
- `write_progress_normal(@buffer.Buffer, Int32) -> Unit`
- `progress_error(Int32) -> Bytes`
- `write_progress_error(@buffer.Buffer, Int32) -> Unit`
- `progress_paused(Int32) -> Bytes`
- `write_progress_paused(@buffer.Buffer, Int32) -> Unit`

No new parser state, input event, platform backend, dependency, or capability
query is introduced.

## Invariants

- `Tty` remains the public output-command surface.
- `internal/vt` remains byte-sequence-only and does not own output streams.
- Percentage values are always clamped to `0..=100` when serialized.
- The package does not track active progress state; input decoding is unchanged.

## Acceptance Criteria

- Internal VT constants and helpers emit spec-compliant OSC 9;4 sequences
  terminated by ST and clamp out-of-range percentages to `0..=100`.
- Root methods and `Command::SetProgress` reuse the same `internal/vt` builders.
- Generated `.mbti` diffs contain only the intended API additions.

## Validation Commands

- `moon fmt` passed; `moon fmt --check` passed.
- `moon check --deny-warn` passed.
- `moon check --target wasm --deny-warn` passed.
- `moon test internal/vt --deny-warn` passed: 31 tests.
- `moon test . --deny-warn` passed: 10 tests.
- `moon test --deny-warn` passed: 193 tests.
- `moon test --target wasm --deny-warn` passed: 187 tests.
- `moon info` passed and regenerated only the intended `.mbti` entries.
- `git diff --check` passed.

Validation ran on Windows (`moonc 1.0.0-rc1+3c0520448`). Tests verify the
emitted OSC 9;4 byte sequences, percentage clamping, and `Command` batching;
manual terminal progress bar verification was not performed in this run. To
check a terminal by hand:

```sh
printf '\033]9;4;1;60\033\\' && sleep 1 && printf '\033]9;4;0;0\033\\'
```

## Public API Audit

- Root `Tty` exposes `set_progress`, `clear_progress`, and `with_progress`
  alongside `ProgressState` for type-safe progress updates and
  cancellation-safe cleanup.
- Root `Command` gains `SetProgress(ProgressState)` so progress updates can
  join a `Tty::execute` batch. `Command` is `pub(all)`, so the new variant
  breaks exhaustive downstream matches; `Command` is intended to be constructed
  by callers rather than matched.
- Internal VT exposes low-level `Bytes` constants and `@buffer.Buffer` writers
  for the root package.
- No public parser state, platform handle, input event, mutable field, or
  terminal state model was added.
- Generated `.mbti` diffs were reviewed and contain only the intended additions.

## Result Notes

- Added OSC 9;4 sequence builders in `internal/vt/progress.mbt` and tests in
  `internal/vt/progress_test.mbt`.
- Added `ProgressState`, `Tty::set_progress`, `Tty::clear_progress`,
  `Tty::with_progress`, and `Command::SetProgress`.
- Added root encoding, equality, and debug-print tests, and updated README,
  architecture notes, and the execution board.

## Open Questions

- None.
