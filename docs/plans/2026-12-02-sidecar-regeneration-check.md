# Regenerate the embedded sidecars before merge, not on `main`

Status: implemented.

## Goal

Make a pull request carry the sidecar table it changes, instead of letting the
`sidecars` workflow commit the regenerated table to `main` after the merge.

## Context and decisions

`internal/sidecar/sidecars.generated.mbt` is generated: `scripts/ci_sidecars.mbtx`
cross-compiles `sidecar/sidecar.c` for `linux-arm64`, `linux-x86_64`,
`macos-arm64`, `macos-x86_64` and `windows-x86_64` with `zig cc`, deflates each
executable, and writes the table. The old workflow only compiled on pull
requests and threw the result away, then rebuilt and pushed the table to `main`
with a deploy key. That had three costs:

- `main` received unreviewed bot commits pushed with a long-lived credential
  that can bypass branch protection, and each of them re-ran the whole
  workflow set;
- a pull request that changes `sidecar/sidecar.c` shipped the change untested,
  because `tests/` and the `embedded sidecars` workflow run against the
  committed table, which only caught up after the merge;
- the workflow needed a "has `main` moved since this run started" guard.

The replacement is a check: the job rebuilds the table and fails unless the
pull request committed exactly those bytes. Decisions behind the shape:

- **The check always runs.** A required check combined with a workflow-level
  `paths:` filter never reports on pull requests outside the filter, which
  leaves them pending forever. The workflow therefore triggers on every pull
  request, decides inside the job whether any input to the table changed, and
  reports success when none did. A maintainer can label a pull request
  `skip-sidecars` to bypass it in an emergency; the workflow also triggers on
  `labeled` and `unlabeled`, so adding the label takes effect without a manual
  re-run.
- **The Zig version moves into `.zig-version`.** A byte-for-byte comparison
  turns the compiler version into a hard requirement, so it can no longer live
  only inside the workflow; the failure message names it.
- **`SOURCE_DATE_EPOCH` makes the build reproducible.** Measured with zig
  `0.16.0` on linux-x86_64: rebuilding produced the committed bytes for the
  four Unix targets, while `windows-x86_64` differed in exactly four bytes, the
  PE `TimeDateStamp` at COFF header offset 4 (`6144`-byte image; `128..131`).
  Everything else, including the deflated literal, matched. lld honours
  `SOURCE_DATE_EPOCH`, so the script now passes `SOURCE_DATE_EPOCH=0` to every
  `zig cc` child through `extra_env`; two runs two seconds apart then produced
  the same file, and the embedded PE timestamp is `0`.
  `-Wl,/Brepro` was the alternative and also works, but it makes lld emit an
  extra 512-byte `.buildid` section (`6144 -> 6656` bytes, 4 -> 5 sections) and
  therefore changes the shipped Windows image for the sake of the check. The
  pin lives in the script rather than in the workflow so a plain local run is
  what CI compares; a workflow-only environment variable would silently produce
  a diff that no error message explains.
- **A missing or stale committed table fails the comparison.** CI uploads the
  freshly generated table as an artifact on that mismatch, so a contributor
  without Zig can commit it. A setup or build failure skips the comparison.

## References

- `sidecar/README.md` describes the sidecar protocol and how a program obtains
  one.
- `docs/plans/2026-10-22-embedded-sidecar-ci.md` covers the tests that run
  against the embedded executables.
- lld reads `SOURCE_DATE_EPOCH`
  (<https://reproducible-builds.org/specs/source-date-epoch/>); `zig cc` passes
  the environment through to it.

## Target files

- `.github/workflows/sidecars.yml`: rebuild and compare, read-only permissions,
  no `main` push, no deploy key, always-run scope step.
- `scripts/ci_sidecars.mbtx`: pin `SOURCE_DATE_EPOCH` for the `zig cc` children.
- `.zig-version`: the Zig version the table is built with.
- `.moonignore`: keep `.zig-version` out of the published package.
- `internal/sidecar/sidecars.generated.mbt`: regenerated once, which changes
  only the `windows-x86_64` literal.
- `AGENTS.md`, `sidecar/README.md`, `docs/plan.md`: record the new contract.

## Public API changes

None. No `.mbti` file changes and no package surface changes. The published zip
gains no file: `.zig-version` is excluded by `.moonignore`.

## Invariants

- A bare `moon run --target native scripts/ci_sidecars.mbtx` with the pinned Zig
  reproduces the committed table exactly, on any host, with no environment
  setup.
- The `sidecars` job reports a status on every pull request, including ones
  that cannot affect the table.
- No workflow writes to `main`; the repository needs no deploy key.
- The pull request that changes `sidecar/sidecar.c` is the one that carries the
  new table, so the `embedded sidecars` and `CI` runs test the new binaries.

## Acceptance criteria

- The `sidecars` check fails a pull request whose committed table is stale, and
  stays green for a pull request that touches only unrelated files.
- Removing the table change from a sidecar pull request turns the check red and
  its artifact contains the table the pull request should have committed.
- Two local regenerations produce no diff, and the committed table matches
  them.
- `.moonignore` keeps `.zig-version` out of `moon package --list`.

## Validation commands

- `moon run --target native scripts/ci_sidecars.mbtx` twice with zig `0.16.0`,
  checking `md5sum internal/sidecar/sidecars.generated.mbt` is stable.
- `moon fmt`, `moon check --deny-warn`, `moon check --target wasm --deny-warn`.
- `moon test --deny-warn`, `moon test --target wasm --deny-warn`.
- `moon info` and a review of the generated `.mbti` diff.
- `moon package --list` and confirm `.zig-version`, `.moonbit-version`,
  `scripts/` and `sidecar/` are absent.
- `git diff --check`.
- The `sidecars` workflow on this pull request, on a pull request that
  regenerates a sidecar change, and on an unrelated pull request.

## Public API audit

No public item was added, removed or changed. `moon info` leaves every `.mbti`
file unchanged, including `tests/pkg.generated.mbti`. The new `.zig-version`
file is repository tooling, not part of the package.

## Result notes

- Ran the workflow comparison script in temporary Git repositories. An
  identical table passed. A stale or untracked regenerated table failed and
  set the artifact upload flag. A missing build output failed before setting
  the flag.
- Regenerating with zig `0.16.0` and `SOURCE_DATE_EPOCH` pinned changed only
  `sidecar_windows_x86_64` (22 lines), because the committed table had been
  built with a real timestamp. Every other literal was already identical, which
  confirms the four Unix targets were reproducible before this change.
- Two consecutive runs after the pin produced the same `md5sum`
  (`d0108cfb0cd9788f5ff9fe380829b32d`), and the embedded Windows executable
  reports PE `TimeDateStamp` `0`.
- The pin is load-bearing: regenerating the same tree with zig `0.17.1`
  changed every literal in the table (133 lines), which is exactly what the
  check will reject.
- `moon fmt --check`, `moon check --deny-warn` (native and wasm), and
  `moon test --deny-warn` (188 tests, 182 on wasm) pass; `moon test tests
  --deny-warn` passes 6/6 against the regenerated table.
- `moon info` left every `.mbti` unchanged. `moon package --list` reports 80
  files and no `.zig-version`, `.moonbit-version`, `scripts/`, `sidecar/` or
  `docs/`; `git diff --check` is clean.
- The workflow itself can only be validated by running it on a pull request;
  its YAML parses and the scope step's path filter was exercised locally
  against representative file lists.
- Making `embedded sidecars up to date` a required check is a repository
  setting; it needs the job name above in the ruleset for `main`.

## Open questions

- Reproducibility is only confirmed for a linux-x86_64 host. If a macOS or
  Windows host produces different bytes for the same Zig version, a contributor
  there cannot satisfy the check alone; the artifact upload and the
  `skip-sidecars` label are the escape hatches until that is measured.
