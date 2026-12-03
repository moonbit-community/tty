# Release And Toolchain Guide

Runbook for publishing `moonbit-community/tty` to Mooncakes and updating pinned
CI toolchains.

## Cutting A Release

- Start a release branch from the latest `origin/main`.
- Patch and minor releases only bump the root `moon.mod` `version`; do not
  change nested `examples/` or `tests/` module versions unless the release
  explicitly requires it.
- Before opening the release PR, run:
  - `moon fmt --check`
  - `moon check --deny-warn` (also refreshes `pkg.generated.mbti` for the
    preferred `native` backend)
  - `moon check --target wasm --deny-warn`
  - `moon test --deny-warn`
  - `moon test --target wasm --deny-warn`
  - `moon package --list` and confirm no path excluded by `.moonignore`
    reappeared
  - `git diff --check`
- Commit the version bump as `chore: bump version to X.Y.Z` and open a PR.
- After the PR merges, fetch `origin/main` and confirm `moon.mod` contains
  `X.Y.Z`.
- Create a signed annotated tag `vX.Y.Z` with message `release: vX.Y.Z` and
  push it to `origin`. The tag push triggers `.github/workflows/publish.yml`.
- Confirm the `publish-package` GitHub Actions run succeeds.
- Do not move or delete a pushed release tag without explicit user approval.

## Bumping Pinned Toolchains

- `.moonbit-version` is installed and verified by
  `.github/actions/install-moonbit`. It must hold a `moonc` version without a
  leading `v` (for example `1.0.0-rc1+3c0520448`), because that is the
  identifier `cli.moonbitlang.com` serves; the `moon` date-version returns 403.
- If a CI failure names `.moonbit-version`, fix the pin or wait for the CDN
  instead of reverting `.github/actions/install-moonbit` to `latest`.
- Bump `.moonbit-version` in its own PR after `moon upgrade`, together with
  `moon fmt`, `moon check --deny-warn` (to refresh `.mbti`), and regenerating
  embedded sidecars per `sidecar/README.md`.
- `.zig-version` pins the Zig version used to cross-compile the embedded
  sidecars; bump it together with regenerating
  `internal/sidecar/sidecars.generated.mbt` so the `sidecars` check matches byte
  for byte.
