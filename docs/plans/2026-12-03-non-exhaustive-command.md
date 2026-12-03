# Non-exhaustive Command and InputEvent enums

## Goal

Expose the intent that tty can add output commands and recognize new kinds of
terminal input. Ask downstream code that enumerates all cases to choose a
fallback for future values.

## Status

Done.

## Design and public API

- Mark the root `Command` and `@input.InputEvent` with `#non_exhaustive`.
  Both enums remain publicly constructible and derive `Eq` and `Debug`.
- Keep the root `Event` exhaustive. New kinds of user input belong under its
  existing `Input` case. Callers should revisit a match on `Event` if tty
  introduces another top-level event alongside `Input` and `Resize`.
- A consumer that enumerates all current constructors adds a `Type::..` arm.
  The event logger uses this form. The agent, pager and README input loop
  can use an ordinary wildcard for inputs they ignore.
- On the pinned compiler, adding a constructor still produces
  `[0011] partial_match` on recompilation if a consumer lists the old cases
  followed by `Type::..`. The diagnostic defaults to an error. A selective
  match with a reachable wildcard continues to compile.
- Introducing the attributes requires a minor release under this project's
  pre-1.0 versioning convention.

## Target files

- `command.mbt`, `input/event.mbt` and their generated package interfaces
- `examples/{input,agent,pager}/main.mbt` and `README.md`
- `docs/architecture.md` and the TTY-34 entry in `docs/plan.md`

## Invariants and acceptance criteria

- The generated public API diff against main consists of one attribute on
  each of the two enums.
- The in-package `Command::write_to` match covers each command explicitly.
  Existing commands emit the same bytes and existing inputs decode to the
  same events.
- Cross-package consumers build on native and wasm. The input logger retains
  its descriptions for known events and can display a future event. The agent
  and README loop keep their existing handling of keys, paste, and resize.
- A throwaway consumer probe on the pinned compiler verifies the diagnostic
  both when introducing the attribute and when subsequently adding a variant.

## Validation and public API audit

- `moon fmt`, `moon fmt --check` and `git diff --check` passed.
- `moon check examples/input examples/agent examples/pager --deny-warn`
  passed. All 7 tests in `moon test examples/input --deny-warn` passed.
- `moon check --deny-warn` and `moon test --deny-warn` passed with both
  `--target native` (205 tests) and `--target wasm` (199 tests).
- `moon info` regenerated the interfaces. Relative to main, the only
  changes are the attributes on `Command` and `InputEvent`.
- The README input loop compiled verbatim in a temporary consumer module on
  native and wasm with `--deny-warn`. A match on the root `Event` compiled
  with just `Input(_)` and `Resize(_)`.
- On the pinned `moonc 1.0.0-rc1+3c0520448`, cross-package matches that
  enumerated all constructors compiled after adding their typed fallback.
  Extending either enum in a temporary copy and recompiling the old match
  produced `[0011] partial_match`. Selective matches with a reachable
  wildcard compiled against both versions.
