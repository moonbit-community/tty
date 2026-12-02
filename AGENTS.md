# Repository Instructions

## Project Goal

- This repository is a low-level MoonBit terminal package for tty state,
  platform stdio handles, VT byte sequences, and host input decoding.
- Keep the package below full TUI framework level. Do not add screen rendering,
  layout, widget, pane, or terminal-emulator state unless a plan explicitly
  changes that scope.

## Source Of Truth

- `README.md` describes the current user-facing MVP target.
- `docs/architecture.md` records package boundaries, non-goals, and design
  decisions that should survive across conversations.
- `docs/plan.md` is the execution board for the next implementation work.
- `docs/plans/*.md` tracks non-trivial task execution, validation, public API
  audit notes, and unresolved design questions.

## Plan Discipline

- Small mechanical fixes can be done without a task plan.
- Before non-trivial changes to public API, platform behavior, input decoding,
  raw mode semantics, or VT sequence organization, create or update the active
  `docs/plans/*.md` entry.
- An active plan should name the goal, target files, public API changes,
  invariants, acceptance criteria, and validation commands before implementation
  expands beyond the current scope.
- If an approved implementation diverges from the active plan, update the plan
  or discuss the deviation before continuing.
- When a planned task is completed, update the corresponding plan with
  validation results and public API audit notes before committing that task.

## Design Approval Gate

- Before editing repository files, the agent must stop and get explicit user
  approval if the change introduces or reshapes any design surface, even when
  that surface is private or package-local.
- Design surface includes private/public structs, enums, traits, methods,
  helpers, fields, buffers, parser states, transition functions, wrapper types,
  package imports, dependencies, C/FFI stubs, native-stub entries,
  platform-specific files, backend selection, timeout/cancellation semantics,
  raw mode behavior, input decoding, tty opening, fd ownership, and platform
  I/O behavior.
- The approval request must include the problem being solved, the proposed
  shape including new types/helpers/fields/files, why existing code cannot be
  reused, the expected public API diff including whether `.mbti` should remain
  unchanged, and the validation plan.
- Until the user approves that shape, the agent must not call `apply_patch`,
  create files, edit plans, or change code.
- User phrases such as "try it", "see whether it works", or "verify it"
  authorize investigation and throwaway experiments only. If an experiment
  needs repository edits, the agent must ask first or keep it outside the repo.
  These phrases do not authorize repository implementation unless the user
  explicitly says to modify code.

## Architecture Facts

- The root `moonbit-community/tty` package owns controlling-terminal handles
  opened via `Tty::open()`. On native targets it uses
  `moonbitlang/core/async/tty` directly (no native C stubs); on wasm targets
  the terminal device, raw mode, size, and resize live in the sidecar process
  (`sidecar/`, driven by `internal/sidecar`).
- `moonbit-community/tty/internal/vt` emits VT/ANSI byte sequences for root `Tty`
  methods. It does not own an output stream and does not maintain screen state.
- `moonbit-community/tty/input` holds public user input event values;
  `moonbit-community/tty/internal/input` decodes host input bytes from a
  `ByteReader` into internal terminal stream events. Neither is a text editor
  or owns a line buffer.
- `examples/*` packages are demos and manual validation tools. They can exercise
  APIs, but they are not themselves public library API and should not import
  `moonbit-community/tty/internal/vt` directly.

## Code Readability

- Parser and state-machine code must be written for human review first. Prefer
  direct pattern matching over nested `length()` checks and indexed access when
  the shape being matched is semantic.
- For byte protocols, use rest patterns to express prefix/body/final-byte
  shapes when possible, such as CSI framing with `ESC [` + params + final,
  instead of manually slicing off the last byte.
- Helper names should describe the terminal concept they implement. Avoid
  vague names that only describe implementation details such as "param event"
  when the helper is really parsing a key sequence or applying modifiers.
- Keep defensive checks at clear boundaries. Once a function receives a narrowed
  shape such as a CSI body, do not repeat outer framing checks inside deeper
  helpers.

## Validation

- For MoonBit source changes, run the smallest relevant checks first, then the
  repository-level checks needed for the task:
  - `moon fmt`
  - `moon check`
  - targeted `moon test <package-or-path>` when possible
  - `moon info`
- Review any generated `.mbti` diff after `moon info`. Treat `.mbti` changes as
  public API changes, not formatting churn.
- `.github/actions/install-moonbit` installs the pinned build and then asserts the
  `moonc` it produced. A CI failure that names `.moonbit-version` means the
  installer did not provide that build; fix the pin or wait for the CDN instead
  of reverting the workflow to `latest`.
- For demo-only changes under `examples/*`, run `moon check <examples-path>`
  when that command is available and record manual terminal validation if
  behavior depends on a real tty.

## Release Workflow

- Patch releases only bump the root `moon.mod` `version`; do not change nested
  example or test module versions unless the release explicitly requires it.
- Start release branches from the latest `origin/main`, for example
  `codex/bump-version-0.2.3`.
- Commit the version bump as `chore: bump version to X.Y.Z` and open a PR titled
  `[codex] chore: bump version to X.Y.Z`.
- When modifying `sidecar/sidecar.c`, run
  `moon run --target native scripts/ci_sidecars.mbtx` with the Zig version in
  `.zig-version` and commit `internal/sidecar/sidecars.generated.mbt` in the
  same pull request, so `tests/` and regular `CI` exercise the updated embedded
  binaries directly. The `sidecars` check rebuilds the table with the pinned
  toolchains and fails the pull request unless the committed file is byte for
  byte what it built; the script pins `SOURCE_DATE_EPOCH` so a local run and CI
  agree. A maintainer can label the pull request `skip-sidecars` in an
  emergency.
- Every workflow installs the toolchain pinned by the root `.moonbit-version`
  file through `.github/actions/install-moonbit`, which holds the only copy of
  the install and the version assertion. It holds a `moonc` version such as
  `1.0.0-rc1+3c0520448` with no leading `v`, because that is the identifier
  `cli.moonbitlang.com` serves; the `moon` date-version (`0.1.20261126`) is not
  downloadable and returns 403. Bump the file in its own PR after
  `moon upgrade`, together with `moon fmt`, `moon info` and a sidecar
  regeneration. Every workflow that installs MoonBit also re-runs when the
  install action changes, and `embedded sidecars` watches `.moonbit-version` so
  a pin-only bump is exercised; the `sidecars` check always runs, so it covers
  both without a path filter. The Zig that cross-compiles the sidecars is
  pinned by `.zig-version` for the same reason: the table is compared byte for
  byte, so bump it together with a regeneration.
- Before publishing, make sure `internal/sidecar/sidecars.generated.mbt` is up
  to date with the current `sidecar/` sources (the `sidecars` check enforces
  this on every pull request; nothing regenerates the table on `main`).
  `TTY_SIDECAR` is only an override for tests and development.
- The published zip is filtered by the root `.moonignore`, not by `moon.mod`
  (`exclude` / `include` there are a load error now). It ships the module
  sources, generated interfaces and `README.md`; `docs/`, `examples/`,
  `tests/`, `sidecar/`, `scripts/`, `AGENTS.md` and `moon.work` stay out. A
  `.moonignore` replaces the root `.gitignore` for packaging instead of adding
  to it, and its patterns are gitignore-anchored, so `/sidecar/` is not
  `sidecar/` - see `docs/plans/2026-12-02-published-package-contents.md`.
- Before publishing, run:
  - `moon fmt`
  - `moon info`
  - `moon check`
  - `moon check --target native`
  - `moon package --list` and confirm no excluded path reappeared
  - `git diff --check`
- After the version bump PR is merged, fetch `origin/main` and confirm
  `moon.mod` contains the release version.
- Create a signed annotated tag named `vX.Y.Z` with message
  `release: vX.Y.Z`, then push it to `origin`. The tag push triggers
  `.github/workflows/publish.yml`.
- Confirm the `publish-package` GitHub Actions run succeeds. It verifies that
  the pushed tag matches `moon.mod`, runs `moon check --target native`, and
  publishes to Mooncakes.
- Do not move or delete a pushed release tag without explicit user approval.

## Public API Audit

- Keep parser state, buffers, platform handles, and transition helpers internal
  unless external callers have a concrete use case.
- Prefer opaque exported types over public records when callers do not need
  field access.
- Public mutable fields are not allowed unless the mutability is part of the
  documented contract.
- White-box tests do not justify widening visibility. Prefer package-private
  helpers and `_wbtest.mbt` tests.

## Git Workflow

- Use Conventional Commits, for example `feat(vt): add cursor sequences`.
- Keep commits scoped to one logical task. Do not mix workflow docs with
  unrelated implementation changes unless the docs are the active plan for that
  implementation.
- Do not revert unrelated user changes.
