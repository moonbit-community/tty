# Repository Instructions

## Project Goal

- This repository is a low-level MoonBit terminal package for
  controlling-terminal handles (`Tty::open()`), raw mode, terminal size/resize,
  VT byte sequences, and host input decoding.
- Keep the package below full TUI framework level. Do not add screen rendering,
  layout, widget, pane, or terminal-emulator state unless a plan explicitly
  changes that scope. Raw file and stdio I/O belong in `moonbitlang/core/async`.

## References

- `docs/architecture.md` — read before changing package boundaries,
  cross-platform backends, raw mode, VT helpers, input decoding, or published
  package contents.
- `docs/plans/README.md` — read when creating or updating a task plan in
  `docs/plans/`.
- `docs/plan.md` — historical execution ledger and current package rules.
- `sidecar/README.md` — read before modifying `sidecar/sidecar.c` or
  `internal/sidecar/` (documents the sidecar protocol, regeneration command, and
  `.zig-version`).
- `docs/release.md` — read before cutting a release or bumping
  `.moonbit-version` / `.zig-version`.
- `README.md` — user-facing API summary and example commands.

## Architecture Facts

- Root `moonbit-community/tty` owns controlling-terminal handles opened via
  `Tty::open()`. Native uses `moonbitlang/core/async/tty` directly (no native C
  stubs); wasm delegates to the sidecar process (`sidecar/`, driven by
  `internal/sidecar`).
- `internal/vt` emits VT/ANSI byte sequences for root `Tty` methods without
  owning an output stream or screen state.
- `input` holds public user input event values; `internal/input` decodes host
  bytes from a `ByteReader` into internal terminal stream events so terminal
  responses stay out of public `Tty::read_event`. Neither owns a line buffer or
  editor state.
- `color` holds semantic color values only; `examples/*` are manual validation
  tools in a separate workspace module, not public library API.

## Plan Discipline

- Small mechanical fixes can be done without a task plan.
- Before non-trivial changes to public API, platform behavior, input decoding,
  raw mode semantics, or VT sequence organization, create or update a task plan
  in `docs/plans/` following `docs/plans/README.md`.
- If an approved implementation diverges from the active plan, update the plan
  or discuss the deviation before continuing.
- Before committing a planned task, update its plan with validation results and
  public API audit notes.

## Design Approval Gate

- Before editing repository files, stop and get explicit user approval if the
  change introduces or reshapes any design surface, even when private or
  package-local.
- Design surface includes private/public structs, enums, traits, methods,
  helpers, fields, buffers, parser states, transition functions, wrapper types,
  package imports, dependencies, platform-specific files, backend selection,
  sidecar C/protocol changes, timeout/cancellation semantics, raw mode behavior,
  input decoding, tty opening, and platform I/O behavior.
- The approval request must include the problem being solved, the proposed shape
  (new types/helpers/fields/files), why existing code cannot be reused, the
  expected public API diff (including whether `.mbti` stays unchanged), and the
  validation plan.
- Until the user approves that shape, do not create files, edit plans, or modify
  repository code.
- User phrases such as "try it", "see whether it works", or "verify it"
  authorize investigation and throwaway experiments only. If an experiment needs
  repository edits, ask first or keep it outside the repo.

## Parser Readability

- In parser and byte-protocol code (`internal/input`, `internal/sidecar`),
  prefer direct pattern matching and rest patterns (e.g., CSI
  `ESC [` + params + final) over nested `length()` checks, indexed access, or
  manual slicing.
- Name helpers after the terminal concept they implement, and keep framing
  validation at the outer boundary rather than repeating it inside deeper
  helpers.

## Validation

- For MoonBit source changes, run targeted checks first, then the repository
  checks matching `.github/workflows/ci.yml`:
  - `moon fmt` (or `moon fmt --check`)
  - `moon check --deny-warn`
  - `moon check --target wasm --deny-warn`
  - targeted `moon test <package-or-path> --deny-warn`, then
    `moon test --deny-warn` and `moon test --target wasm --deny-warn`
  - `git diff --check`
- `moon check` automatically updates `pkg.generated.mbti` for the preferred
  (`native`) backend. Review every `.mbti` diff as a public API change, not
  formatting churn. (Use `moon info --target all` only when checking
  cross-backend interface differences.)
- When modifying `sidecar/sidecar.c`, regenerate
  `internal/sidecar/sidecars.generated.mbt` per `sidecar/README.md` with the
  pinned `.zig-version` and commit it in the same pull request.
- For demo-only changes under `examples/*`, run `moon check examples/<name>` and
  record manual terminal validation if behavior depends on a real tty.

## Public API Audit

- Keep parser state, buffers, backend handles, and transition helpers internal
  unless external callers have a concrete use case.
- Prefer opaque exported types over public records when callers do not need
  field access.
- Public mutable fields are not allowed unless mutability is part of the
  documented contract.
- White-box tests do not justify widening visibility. Prefer package-private
  helpers and `_wbtest.mbt` tests.

## Git Workflow

- Use Conventional Commits, for example `feat(vt): add cursor sequences`.
- Keep workflow/doc edits separate from unrelated implementation changes unless
  the docs are the active plan for that task.
