# Published package contents

Status: implemented.

## Goal

Publish only what a consumer of `moonbit-community/tty` needs: the module
sources, the generated interfaces and the README. Today `moon package --list`
ships the whole repository - 186 files, 798,937 bytes uncompressed, a 280,740
byte zip - including `docs/` (349 KB), `examples/` (72 KB), `tests/`, the
`sidecar/sidecar.c` source (18 KB) and `scripts/ci_sidecars.mbtx`.

## Context and decisions

- `exclude` / `include` in `moon.mod` no longer exist. The 2026-11-26 toolchain
  refuses to load a manifest that still carries them:
  "`exclude` is no longer supported in module manifests; use `.gitignore` or
  `.moonignore` to control packaged files. `.moonignore` overrides `.gitignore`
  in the same directory." So the filter is a new `.moonignore` file and
  `moon.mod` stays untouched.
- `.moonignore` replaces the root `.gitignore` for packaging instead of adding
  to it. Verified on a copy of this repository: with a comment-only
  `.moonignore` present, `docs/local-note.md` - ignored by `.gitignore` -
  showed up in `moon package --list`. Every rule that must still apply is
  therefore repeated in `.moonignore`.
- Patterns are gitignore-anchored. A bare `sidecar/` also drops
  `internal/sidecar/` and takes the wasm backend with it, so the top-level
  entries are anchored: `/sidecar/`, `/docs/`, ...
- `moon.work` lists `./tests` and `./examples`. Keeping it while excluding those
  directories publishes a package that fails to load with "failed to resolve
  workspace member `./tests`". `/moon.work` is excluded too: it describes this
  checkout, not a dependency.
- `internal/sidecar/sidecars.generated.mbt` stays. It is 101.8 KB of source
  (26.6 KB compressed) for the five embedded sidecar executables, and wasm
  builds need it at compile time; pre-build rules do not run when the module is
  consumed as a dependency, so the table cannot be generated downstream. Making
  that file smaller, or dropping the wasm backend that needs it, is a separate
  change.
- `sidecar/sidecar.c` is excluded because consumers never compile it: the
  native build uses `moonbitlang/core/async/tty` and the wasm build uses the
  embedded executable. The GitHub repository remains where the sidecar is
  built, reviewed and regenerated.

## Target files

- `.moonignore` (new).
- `docs/plans/2026-12-02-published-package-contents.md` (this plan),
  `docs/plan.md`, `AGENTS.md`, `docs/architecture.md`.

No source file, `moon.pkg`, `moon.mod` or `.mbti` changes.

## Public API changes

None. The published `.mbti` files and the module sources are unchanged; only
the file set inside the zip changes.

## Invariants

- Every package directory the root `moon.pkg` imports stays in the zip:
  `color`, `input`, `internal/*` (including `internal/sidecar`), and the root
  files themselves.
- `docs/`, `examples/`, `tests/`, `sidecar/`, `scripts/`, `AGENTS.md` and
  `moon.work` never appear in a published zip.
- Packaging stays a repository-side filter: no source file moves, and the
  in-repository workflow (`moon check`, `moon test`, the demos and the pty
  tests) is unchanged.

## Acceptance criteria

- `moon package --list` on this repository lists no excluded path and no
  sidecar `.c` source.
- The zip drops from 280,740 bytes / 186 files to 98,765 bytes / 76 files.
- A package extracted from that zip passes `moon check`, `moon check --target
  wasm` and `moon test` on its own, with no `moon.work` in sight.
- `moon fmt --check`, `moon check --deny-warn` (native and wasm), `moon test
  --deny-warn` (native and wasm) and `git diff --check` are clean, and
  `moon info` leaves no `.mbti` diff.

## Validation

Measured on a copy of the tree under `/tmp` with
`moon 0.1.20261126 (ccd306a 2026-11-26)` before applying the file here:

- Before: `moon package --list` -> 186 files, 798,937 bytes,
  `_build/publish/moonbit-community-tty-0.7.0.zip` 280,740 bytes.
- With the final `.moonignore`: 76 files, 333,014 bytes, and a 98,765 byte
  zip, of which `internal/sidecar/sidecars.generated.mbt` is 26,633. Every
  package directory that `moon.pkg` imports is still listed, `internal/sidecar`
  included.
- The zip extracted to an empty directory: `moon check` -> 58 tasks ok,
  `moon check --target wasm` -> 47 tasks ok, `moon test` -> 151/151 passed
  (the repository root runs 188 because a workspace `moon test` also covers
  `tests/` and `examples/`).
- In the repository: `moon fmt --check`, `moon check --deny-warn`,
  `moon check --target {native,wasm} --deny-warn`, `moon test --deny-warn`
  (188/188) and `git diff --check` are clean, and `moon info` leaves no
  `.mbti` diff.
- Two rejected variants, kept as the reason for the shape: an unanchored
  `sidecar/` silently dropped `internal/sidecar/`; excluding `tests/` and
  `examples/` without `/moon.work` made the extracted package fail with
  "failed to resolve workspace member `./tests`".

## Public API audit

- No type, field, function, trait, package or dependency changes, so no
  `.mbti` file changes; confirmed by `moon info`.
- The `.moonignore` file is repository packaging configuration, not API. It
  changes what a consumer downloads, never what a consumer can call.
- `.moonignore` is not part of the package it filters, so a consumer cannot
  see or depend on it.
