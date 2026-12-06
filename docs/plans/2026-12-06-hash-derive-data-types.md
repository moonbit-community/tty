# Hash For Public Data Value Types

## Goal

Let callers use the public value types of `input`, `color`, and the root package
as `Map`/`Set` keys, with a hash the library keeps consistent with `Eq` as those
types evolve.

## Status

Done.

## Context And Decisions

- `KeyModifiers` in `input/event.mbt` already derives `Hash`, so the derive is
  known to work on this toolchain for every payload shape used here.
- The other public value types derive only `Eq` and `Debug`. A caller that wants
  a binding table keyed by `KeyCode`, or that dedupes `Command` batches or
  `Color` values, has to wrap the value and hand-write a hash that drifts from
  the library's `Eq` as variants and fields are added.
- Add `Hash` to every public data value type in `input`, `color`, and the root
  package, not only to the obvious key types. The cost is one attribute per
  type, the trait is additive, and a partial set would leave the next caller
  guessing which values are usable as keys.
- `Command` is included. It is inert output data, and a frame diff or command
  batch is a plausible key or set member.
- `KeyboardEnhancementFlags` is included. It is an opaque newtype over its bits,
  and hashing it exposes nothing that `bits()` does not already expose.
- Not included: `Tty` (opaque handle, not a value), and the internal packages
  (`internal/input` stream `Event`, `internal/sidecar` `Frame`,
  `internal/vt`), which are not downstream API.
- No hand-written `impl Hash`. Derive keeps `Eq` and `Hash` in agreement without
  a second structural walk to maintain.
- Every payload already implements `Hash`: `Char`, `Int32`, `Bool`, `String`,
  `Bytes`, `StringView`, and `Option`, so this change needs no prerequisite
  work and no new import (`Hash` is in the prelude).

## References Or Standards

- None. This change emits no terminal bytes and touches no platform code.

## Target Files

- `input/event.mbt`
- `color/color.mbt`
- `command.mbt`, `tty.mbt`, `size.mbt`, `style.mbt`
- `input/event_test.mbt`, `color/color_test.mbt`, `tty_test.mbt`
- `docs/architecture.md`, `docs/plan.md`
- generated `.mbti` files from `moon check` / `moon info`

## Public API Changes

Every listed type keeps its current derive list and gains `Hash`:

- `input`: `InputEvent`, `KeyEvent`, `KeyEventKind`, `KeyCode`,
  `MediaKeyCode`, `ModifierKeyCode`, `KeyEventState`, `MouseEvent`,
  `MouseEventKind`, `MouseButton`, `MouseScroll`. `KeyModifiers` already had it.
- `color`: `BasicColor`, `Rgb16`, `Color`.
- root: `Command`, `CursorPosition`, `CursorStyle`, `Event`,
  `KeyboardEnhancementFlags`, `MouseTrackingMode`, `ProgressState`,
  `WindowSize`.

No new type, variant, field, or function. No new package import. The `.mbti`
diff is the `Hash` name inside each affected `#derive(...)` line in
`input/pkg.generated.mbti`, `color/pkg.generated.mbti`, and
`pkg.generated.mbti`; the Types, Values, and Traits sections stay as they are.

The change is not breaking: it only adds trait implementations.

## Invariants

- Every affected type still derives `Eq`; `Hash` is added on the same
  `#derive(...)` line so the pair cannot diverge.
- Two values that compare equal hash equally.
- No type gains state, mutability, a constructor, or field visibility.
- `KeyboardEnhancementFlags` stays opaque; only the derived hash sees its bits.
- No terminal bytes, raw mode behavior, input decoding, or platform code
  changes, so no manual terminal validation is needed.

## Acceptance Criteria

- `KeyCode` values work as `Map` keys: distinct codes stay distinct and
  reinserting an equal code overwrites the entry.
- `Color` values work as `Map` keys, and equal `Rgb16` values hash equally.
- Root values hash consistently with `Eq` for `Command` and
  `KeyboardEnhancementFlags`. `Event` and `WindowSize` derive `Hash` as well,
  but `WindowSize` is read-only outside the package, so no black-box test can
  build a `Resize` event to assert on.
- Generated `.mbti` diffs contain only the added `Hash` entries.

## Validation Commands

Run in the task worktree (`worktrees/data-hash`, branch `feat/derive-hash`,
based on `origin/main` `cf90438`):

- `moon fmt` passed; `moon fmt --check` passed.
- `moon check --deny-warn` passed.
- `moon check --target wasm --deny-warn` passed.
- `moon check examples --deny-warn` passed.
- `moon test input --deny-warn` passed: 6 tests.
- `moon test color --deny-warn` passed: 3 tests.
- `moon test . --deny-warn` passed: 16 tests.
- `moon test input color --target wasm --deny-warn` passed: 9 tests.
- `moon test --target wasm --deny-warn` passed: 209 tests.
- `moon test --deny-warn` reported 212/215. The 3 failures are
  `tests/pty_test.mbt` cases that spawn the embedded tty sidecar
  ("terminal queries preserve interleaved input on wasm through the sidecar",
  "Tty::open on wasm through the sidecar", "resize event on wasm through the
  sidecar"). The harness sandbox blocks those child processes
  (`Sandbox policy blocked process spawn`), so they fail before this change's
  code runs. They were not re-run outside the sandbox.
- `git diff --check` passed.

Validation ran on macOS only, on the native and wasm targets.

## Public API Audit

- Added derived `Hash` implementations to the 11 public `input` value types
  listed above, the 3 `color` value types, and the 8 root value types.
  `KeyModifiers` already had one.
- External consumer story: key a map or set on decoded input (`KeyCode`
  bindings), on `Color` values, or on root `Command`/`Event` batches, instead
  of wrapping them with a hand-written hash.
- Not breaking: every change is an added trait implementation.
- `.mbti` diff reviewed: `Hash` appears inside the existing `#derive(...)`
  line of each affected type in `input/pkg.generated.mbti`,
  `color/pkg.generated.mbti`, and `pkg.generated.mbti`. No type, variant,
  field, function, import, or trait section changed.
- `KeyboardEnhancementFlags` stays opaque; hashing it exposes nothing that
  `bits()` does not already expose.
- No internal helper, parser state, backend handle, or mutable field leaked
  into public API, and no internal type gained `Hash`.

## Result Notes

- Added `Hash` next to `Eq`/`Debug` on the listed types in `input/event.mbt`,
  `color/color.mbt`, `command.mbt`, `tty.mbt`, `size.mbt`, and `style.mbt`, so
  every derive list reads `Eq, Debug, Hash`, matching `KeyModifiers`.
- Added black-box tests: `KeyCode` as a `Map` key, `KeyEvent`/`InputEvent` and
  `Rgb16` hash agreement with `Eq`, `Color` as a `Map` key, `Command` as a `Map`
  key, and `Command`/`KeyboardEnhancementFlags` hash agreement.
- Updated `docs/architecture.md` in the root, `color`, and `input` sections so
  the documented trait set matches the code.
- While validating, the untouched checkout on this machine failed
  `moon check` in `examples/pager/main.mbt`: a local, unmerged struct derives
  `Hash` with a `KeyCode` field without a manual impl. That is the consumer
  case this change unblocks.

## Open Questions

- None.
