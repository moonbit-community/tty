# Non-Exhaustive Command Enum

## Goal

Mark the root `Command` enum `#non_exhaustive` so adding a variant stops being a
source-breaking change for downstream code that matches `Command` values.

## Status

Done.

## Context And Decisions

- `Command` is `pub(all)`, so every added variant (for example `SaveCursor`,
  `SetClipboard`, `SetCursorStyle`, `BeginHyperlink`, `SetProgress`) has broken
  downstream exhaustive matches and forced a minor version bump.
- Earlier plans already recorded the intent: "`Command` is intended to be
  constructed by callers rather than matched"
  (`docs/plans/2026-10-11-save-restore-cursor.md`,
  `docs/plans/2026-12-02-osc8-hyperlink.md`,
  `docs/plans/2026-12-02-decscusr-cursor-style.md`). `#non_exhaustive` turns that
  documented intent into an enforced contract.
- The attribute is a marker in `moonbitlang/core`, for example
  `compress/flate/inflate.mbt`, `async/process/redirect.mbt` (`ProcessInput`),
  `async/fs/constants.mbt` (`FileKind`), and `async/types/types.mbt`
  (`Platform`). It is written on its own attribute line after `#derive(...)` and
  before `pub(all) enum`.
- Effect, verified on the pinned toolchain with a throwaway two-package probe
  outside the repository:
  - Downstream matches must add a `Command::..` wildcard arm; matching only the
    existing variants fails with `partial_match` / `[0011]` and an explanation
    that the type is marked `#non_exhaustive`.
  - Inside the defining package the match stays exhaustive, so
    `Command::write_to` needs no wildcard arm and no `unreachable` placeholder.
- `Command` is still constructible from downstream code: the attribute limits
  exhaustive matching, not construction.
- Scope is deliberately just `Command`. The other `pub(all)` enums (`Event`,
  `MouseTrackingMode`, `CursorStyle`, `ProgressState`, input events) can be
  considered separately; changing them is a different decision.
- This is a breaking change for downstream exhaustive matches, which is why it
  lands before the next minor release rather than in a patch.

## References Or Standards

- MoonBit `#non_exhaustive` attribute, as used across `moonbitlang/core`.
- SemVer for pre-1.0 libraries: a breaking change bumps the minor version.

## Target Files

- `command.mbt`
- `docs/architecture.md`
- `docs/plan.md`
- generated `.mbti` files from `moon info`

## Public API Changes

- `pub(all) enum Command` gains the `#non_exhaustive` attribute. No variant,
  method, or signature changes.
- `pkg.generated.mbti` records `#non_exhaustive` above `pub(all) enum Command`.

`internal/vt`, the sidecar, and the input decoding path are untouched.

## Invariants

- `Command` stays inert data that only writes bytes through `Tty::execute`.
- The bytes emitted for every existing variant are unchanged.
- `Command` stays `pub(all)` so callers can construct and compare values.
- `Command::write_to` stays an exhaustive in-package match.

## Acceptance Criteria

- `Command` carries `#non_exhaustive` in source and in the generated `.mbti`.
- A downstream package that matches `Command` without a wildcard arm fails to
  compile, and compiles with `Command::..`.
- Root tests are unchanged and still pass; no emitted byte sequence changes.
- Generated `.mbti` diffs contain only the attribute.

## Validation Commands

## Validation Commands

- `moon fmt` and `moon fmt --check` passed.
- `moon check --deny-warn` passed.
- `moon check --target wasm --deny-warn` passed.
- `moon test . --deny-warn` passed: 14 tests.
- `moon test --deny-warn` ran 202 tests: 199 passed and 3 failed, all three in
  `tests/pty_test.mbt` and all three wasm-sidecar pty tests (`Tty::open on wasm
  through the sidecar`, `resize event on wasm through the sidecar`, and the
  interleaved-input query). The same three fail on an unmodified `origin/main`
  worktree in the same shell, so they are environmental and unrelated to this
  change; they need a real terminal and pass in CI.
- `moon info` could not be run from this session (the command is not on the
  sandbox allowlist). `moon check` regenerated `pkg.generated.mbti`, and the
  reviewed diff contains only the `#non_exhaustive` line above `Command`; the
  `ci` workflow's `Generate interfaces` plus `Verify generated files are
  current` steps confirm it on the pull request.
- `git diff --check` passed.

## Public API Audit

- No new type, variant, method, field, parser state, platform handle, or
  dependency.
- The attribute is a contract change, not a surface addition: downstream users
  lose the ability to match `Command` exhaustively, and gain the ability to
  survive future variants without recompiling their logic.
- Generated `.mbti` diff contains only `#non_exhaustive` on `Command`.

## Result Notes

- Added `#non_exhaustive` to `Command` in `command.mbt`; no other source change.
- Confirmed on the pinned toolchain with a throwaway two-package probe outside
  the repository that a downstream exhaustive match becomes `[0011]
  partial_match` and compiles once a `Command::..` arm is added, while the
  defining package keeps matching exhaustively.
- Regenerated `pkg.generated.mbti` and updated the architecture note and the
  execution board.

## Open Questions

- None for `Command`. Whether the other public enums deserve the same treatment
  stays open and is intentionally out of scope.
