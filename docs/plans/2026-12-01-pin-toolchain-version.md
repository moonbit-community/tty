# Pin the CI toolchain

## Goal

Every GitHub workflow installs the MoonBit toolchain named by a root
`.moonbit-version` file instead of `latest`, and fails loudly when the
installed `moonc` does not match that file.

## Status

done

## Context and decisions

- CI installs `latest`. That makes `moon fmt --check`, `moon info` followed by
  `git diff --exit-code`, and the `core/compress/flate` output behind
  `internal/sidecar/sidecars.generated.mbt` depend on whatever MoonBit released
  the night before. A toolchain release can turn an unrelated PR red, or make
  the sidecar table silently stale.
- MoonBit has no project-level pin file: neither `moon` nor `moonc` reads
  `.moon-version` or a `.moonbit-version` (checked with `strings` on the `moon`
  binary, which knows `moon.mod`, `moon.pkg`, `moon.work`, `.mooncakes`,
  `.moonignore` only). `moon upgrade` is the only related command and it
  replaces the installed toolchain in place. The file is therefore a repository
  convention read by the workflows.
- The installers do support a version: `install/unix.sh <VERSION>` (or
  `MOONBIT_INSTALL_VERSION`) and `install/powershell.ps1` via
  `$env:MOONBIT_INSTALL_VERSION`.
- The version that resolves is the `moonc` version, not the `moon`
  date-version. `binaries/0.1.20261126/...` and `cores/core-0.1.20261126.tar.gz`
  return 403 for every concrete date-version tried; `1.0.0-rc1+3c0520448`
  (`+` encoded as `%2B`, the installer does the encoding itself) returns 206.
  The file therefore stores the bare `moonc` version, no leading `v`.
- `moonbit-version` was rejected as a name in favor of `.moonbit-version`.
- The exact fix went through three shapes, and the history is the argument: a
  separate `Check the pinned toolchain` step, then the assertion folded into
  `Install MoonBit`, then the whole install moved into the composite action
  `.github/actions/install-moonbit`. Inline copies in four workflows could not
  stay in sync, and a copied workflow silently lost the assertion.
- The assertion exists because the installers fail loudly on an unavailable
  build but not on a pin that is empty, blank, or an alias such as `latest`: an
  empty `.moonbit-version` makes `version=${ARGUMENTS[0]:-latest}` fall back to
  `latest` with exit status 0.
- The action has to sit after `actions/checkout`, because it is a local action
  resolved from the checked-out tree, and it reads `.moonbit-version` relative
  to the workspace root. Writing `$GITHUB_PATH` and `$GITHUB_ENV` from inside a
  composite action still applies to the rest of the job.
- Both sidecar workflows watch the shared install action. Their pull request
  filters also watch `.moonbit-version` so a pin-only change exercises the
  generator and the Linux ARM64 PTY tests before merge.
- The action installs into the caller's `MOON_HOME` or the installer's default
  `.moon` directory under the user's home. It checks the compiler there and
  exports that directory and its `bin` for later steps. The publish job writes
  its credentials into the same directory.
- Pinning is deliberately landed before the sidecar verification rework so that
  "the embedded sidecars are current" can be checked against a fixed compiler.
  The check itself is planned separately; it will compare inflated executables,
  which keeps it independent of the pinned `flate` implementation.

## References or standards

- `https://cli.moonbitlang.com/install/unix.sh` and
  `https://cli.moonbitlang.com/install/powershell.ps1` — version arguments,
  and the target list `unix.sh` supports (Darwin arm64, Linux x86_64, Linux
  aarch64).
- `docs/plans/2026-11-04-toolchain-upgrade-warnings.md` and
  `docs/plans/2026-11-27-deprecation-warning-cleanup.md` — earlier toolchain
  moves that changed compiler output.
- `AGENTS.md` (Release Workflow, Validation).

## Target files

- `.moonbit-version` (new)
- `.github/actions/install-moonbit/action.yml` (new)
- `.github/workflows/ci.yml`
- `.github/workflows/embedded-sidecars.yml`
- `.github/workflows/sidecars.yml`
- `.github/workflows/publish.yml`
- `.moonignore`
- `AGENTS.md`
- `docs/plan.md`

## Public API changes

None. No MoonBit source, package manifest, or `.mbti` file changes.

## Invariants

- Every workflow that installs MoonBit reads the same `.moonbit-version` file;
  no workflow keeps a per-file copy of the version.
- The install logic and the version assertion exist once, in
  `.github/actions/install-moonbit`; no workflow inlines an installer call.
- No workflow installs `latest`. A failed pin fails the job instead of silently
  drifting.
- The file holds one line, the bare `moonc` version, LF-terminated, no `v`, no
  comments. The installers take it as the first positional argument (Unix) or
  from `MOONBIT_INSTALL_VERSION` (Windows).
- `install-moonbit` ends by comparing the `moonc` it installed with the file, so
  a mismatch is reported as a toolchain problem before any build step runs.

## Acceptance criteria

- `grep -rn 'cli.moonbitlang.com/install' .github` only matches
  `.github/actions/install-moonbit/action.yml`.
- Every workflow that runs MoonBit calls `./.github/actions/install-moonbit`.
- A job whose installer produced a different `moonc` fails in the action,
  naming `.moonbit-version`.
- `.github/workflows/sidecars.yml` and
  `.github/workflows/embedded-sidecars.yml` list
  `.github/actions/install-moonbit/**` in both `paths` filters and
  `.moonbit-version` in their pull request filters.
- The regular CI matrix exercises a custom `MOON_HOME` on each OS. The two
  sidecar jobs exercise the default directory.
- The published zip contains `internal/sidecar/sidecars.generated.mbt` and
  excludes `.moonbit-version` and the CI install action.
- The pinned build reproduces the committed `sidecars.generated.mbt` content for
  the deterministic targets, so the pin does not invalidate the current table.

## Validation commands

- `curl -s -o /dev/null -w '%{http_code}' -r 0-63 https://cli.moonbitlang.com/binaries/1.0.0-rc1%2B3c0520448/moonbit-windows-x86_64.zip`
  (and the `core-*.zip`, `moonbit-darwin-aarch64.tar.gz`,
  `moonbit-linux-aarch64.tar.gz` variants): all `206`.
- `MOON_HOME=/tmp/moon-pin bash install/unix.sh 1.0.0-rc1+3c0520448` in a
  scratch directory, then `moon version --all`: reports
  `moonc v1.0.0-rc1+3c0520448 (2026-11-26)`.
- `moon run --target native scripts/ci_sidecars.mbtx` under that pinned
  `MOON_HOME` in a scratch copy of the repository: `linux-arm64`,
  `linux-x86_64`, `macos-arm64` and `macos-x86_64` are byte-identical to the
  committed table; `windows-x86_64` differs only in the PE `TimeDateStamp`
  (a separate, planned fix).
- `python3 -c 'import yaml,sys; [yaml.safe_load(open(p)) for p in sys.argv[1:]]'`
  over the four workflows: parses.
- Check the contents of the zip produced in a clean checkout:

  ```sh
  moon package
  python3 - _build/publish/*.zip <<'PY'
  import sys
  from zipfile import ZipFile

  archive, = sys.argv[1:]
  with ZipFile(archive) as package:
      names = package.namelist()
      assert "internal/sidecar/sidecars.generated.mbt" in names
      assert ".moonbit-version" not in names
      assert ".github/actions/install-moonbit/action.yml" not in names
  PY
  ```

- `git diff --check`.
- `moon fmt --check`, `moon check --deny-warn` and `moon info`: unchanged, since
  no MoonBit source changed. `.mbti` was not regenerated and must not change.
- The `windows-latest` job runs `Install MoonBit`, including the assertion,
  under pwsh. It was not executed locally before the PR: this was verified
  against the `powershell.ps1` source only, and then by the first CI run, which
  passed on `windows-latest`.

## Public API audit

No `.mbti` change. `.moonbit-version` is not a public API surface: it is not
imported by any package and is excluded from the published package.

## Result notes

- `.moonbit-version` holds `1.0.0-rc1+3c0520448`, the version the local
  toolchain already reported, so the pin does not move the compiler.
- All four workflows now pass the pin to the installer and assert the
  installed `moonc` there.
- The assertion was first committed as a separate `Check the pinned toolchain`
  step, then folded into `Install MoonBit`, then the install moved into
  `.github/actions/install-moonbit`, so the four workflows cannot drift. The
  assertion calls the compiler in `MOON_HOME/bin` directly, since
  `GITHUB_PATH` only affects later steps.
- `.moonignore` repeats `/.moonbit-version` even though `moon package` already
  skips dotfiles, following that file's rule that everything which must stay
  out is listed there.
- `AGENTS.md` records the identifier format, why the `moon` date-version cannot
  be used, and how to bump the pin.
- A pin-only change matched both pull request filters. The Bash action exported
  the existing `/tmp/moon-pin` installation and rejected a mismatched pin
  with the download stubbed. A local stand-in for `moon publish` read the
  test credential from the custom directory.
- The zip check passed on the 76-entry package. It failed on each of three
  test archives containing the pin, containing the install action, or missing
  the embedded sidecars.
- Local validation: the four workflows parse as YAML; the pinned download URLs
  return `206`; the pinned installer produces `moonc v1.0.0-rc1+3c0520448`; the
  bash assertion passes on that install and fails on a wrong pin;
  `moon fmt --check` and `git diff --check` pass. CI then passed on
  `ubuntu-latest`, `windows-latest`, `linux-arm64` and the sidecar build job.

## Open questions

- How long a pinned `moonc` stays downloadable is not documented. A 403 turns
  into an install failure, which is loud but blocks every job until the pin is
  moved.
- A toolchain bump changes the `flate` output, so the embedded table needs a
  regeneration in the same PR once the sidecar check lands. Until then the
  table simply keeps the blobs built by the previous pinned toolchain.
