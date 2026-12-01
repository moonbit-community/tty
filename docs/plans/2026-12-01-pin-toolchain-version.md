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
- The workflow keeps separate `.. != 'Windows'` (bash) and `.. == 'Windows'`
  (pwsh) install and check steps instead of relying on Git Bash in
  `windows-latest`. This matches the existing workflow style; the cost is two
  copies of the check.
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
- No workflow installs `latest`. A failed pin fails the job instead of silently
  drifting.
- The file holds one line, the bare `moonc` version, LF-terminated, no `v`, no
  comments. The installers take it as the first positional argument (Unix) or
  from `MOONBIT_INSTALL_VERSION` (Windows).
- `Check the pinned toolchain` runs after install and before any build step, so
  a mismatch is reported as a toolchain problem rather than as a compile
  failure.

## Acceptance criteria

- `grep -rn 'install/unix.sh | bash' .github/workflows` finds no unpinned
  install.
- A job whose installer produced a different `moonc` fails on
  `Check the pinned toolchain`.
- The published package does not contain `.moonbit-version`.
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
- `moon package --list | grep -c moonbit-version`: `0`.
- `git diff --check`.
- `moon fmt --check`, `moon check --deny-warn` and `moon info`: unchanged, since
  no MoonBit source changed. `.mbti` was not regenerated and must not change.
- The `windows-latest` job, which runs `Install MoonBit` and
  `Check the pinned toolchain` under pwsh, was not executed locally: this was
  verified against the `powershell.ps1` source only. The first CI run on a
  Windows runner is the real validation.

## Public API audit

No `.mbti` change. `.moonbit-version` is not a public API surface: it is not
imported by any package and is excluded from the published package.

## Result notes

- `.moonbit-version` holds `1.0.0-rc1+3c0520448`, the version the local
  toolchain already reported, so the pin does not move the compiler.
- All four workflows now pass the pin to the installer and assert it after
  install.
- `.moonignore` drops `/.moonbit-version` from the published package, matching
  the rule that the zip ships sources, generated interfaces and `README.md`.
- `AGENTS.md` records the identifier format, why the `moon` date-version cannot
  be used, and how to bump the pin.
- Local validation: the four workflows parse as YAML; the pinned download URLs
  return `206`; the pinned installer produces `moonc v1.0.0-rc1+3c0520448`; the
  bash check step passes on that install and fails on a wrong pin;
  `moon package --list` is unchanged apart from not listing `.moonbit-version`;
  `moon fmt --check` and `git diff --check` pass. The Windows pwsh steps and the
  installer's Windows download path remain unvalidated locally.

## Open questions

- How long a pinned `moonc` stays downloadable is not documented. A 403 turns
  into an install failure, which is loud but blocks every job until the pin is
  moved.
- A toolchain bump changes the `flate` output, so the embedded table needs a
  regeneration in the same PR once the sidecar check lands. Until then the
  table simply keeps the blobs built by the previous pinned toolchain.
- `.moonbit-version` is not in the `paths` filters of `sidecars.yml` or
  `embedded-sidecars.yml`; a bump-only PR does not re-run them. Revisit when
  the sidecar verification workflow replaces the push-to-`main` flow.
