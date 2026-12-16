# Changelog

All notable changes to this project are documented here. This project follows
[Semantic Versioning](https://semver.org/) for its own releases and mirrors the upstream OpenCode
version in the release tag.

## [2.1.4] — 2026-12-16 (installer automation audit)

Audit of the GLIBC handling in `install-opencode-termux.sh` against the intended sequence
`pkg update` → `pkg install glibc-repo` → `pkg install glibc-runner`, and the fixes that came out of it.
OpenCode stays at **v2.1.4**; the payload is unchanged.

### Fixed

- **`pkg update` was never run.** The installer went straight to `pkg install glibc-repo`, which can
  fail on a stale index. It now refreshes the index first (bounded retry, non-fatal on mirror failure).
- **Availability was never checked.** It now verifies `glibc-repo` is resolvable in the index, and that
  `glibc` becomes resolvable after `glibc-repo` is installed, refreshing once more instead of assuming.
- **Verification was only "does the loader file exist".** Now the `glibc` package, the loader
  `$PREFIX/glibc/bin/ld.so` **and** `$PREFIX/glibc/lib/libc.so.6` are all checked, plus the
  `glibc-runner` command.
- **Failures were swallowed.** A failed dependency used to fall through to the bundled runtime with a
  one-line warning. Failure reasons are now explicit, each step reports its own outcome, and a new
  `--no-bundled-glibc` flag makes the installer stop with a non-zero exit instead of falling back.
- **No repair for an interrupted install.** A half-populated `$PREFIX/glibc` (loader without libraries)
  is now detected as `incomplete` and repaired rather than reported as "present".
- **Architecture mismatch was only a warning.** It is now fatal — an aarch64 payload on a non-aarch64
  device cannot work, and installing it silently was misleading.
- Missing `pkg`/`dpkg` is now a hard error, and running as root is called out (native Termux packages
  belong to the normal Termux user).

### Added

- `--dry-run` — audits the Termux environment and the complete GLIBC state and changes nothing.
  Safe to run on a working installation; also used as the first diagnostic in the README.
- `--no-bundled-glibc` — forbid the payload fallback, fail instead of silently switching runtimes.
- Per-step progress output (`· 1. pkg update` … `· 6. verify`) and a final summary line
  `GLIBC: already present | packages | bundled | skipped`.

### Verified

- Simulated clean-Termux runs with a shimmed package manager (5 cases: clean install, packages already
  registered, glibc already on disk, `glibc-repo` install failure, index-update failure) plus the
  forbidden-fallback failure case. Recorded command sequences confirm ordering and skip behaviour.
- Real end-to-end installs in isolated prefixes with the real 237 MB payload: GLIBC-present path,
  bundled path, launcher launch, `opencode --version` → v2.1.4.
- `--dry-run` against the live Termux prefix: correctly reports `GLIBC: already present`, installs
  nothing.

### Notes

- The maintainer's device has since been updated to OpenCode v2.2.6 in the live install; v2.1.4 is
  published here as instructed and remains the version of record for this repository.

## [2.1.4] — 2026-12-16

Initial DOCXA-maintained release. Publishes the existing OpenCode **v2.1.4** native Termux
installation from `opencode-termux.zip`, with the GLIBC installation procedure corrected.

### Fixed

- **GLIBC installation instructions were wrong.** The original `README.md` told users to run
  `pkg install glibc` as the requirement. `glibc` does not exist in the default `termux-main`
  repository — it lives in the separate Termux GLIBC repository, which is not enabled by default —
  so the command fails with `E: Unable to locate package glibc` on a clean Termux.
  Replaced with the verified upstream bootstrap:
  `pkg install glibc-repo` (enables the repo, its post-install runs `apt update`) then
  `pkg install glibc-runner` (pulls in `glibc` + the loader as dependencies).
- **Silent glibc assumption in the installer.** The original installer copied the glibc tree from the
  tarball over `$PREFIX/glibc` without checking or explaining prerequisites. The installer now
  verifies the GLIBC stack, installs it correctly when missing, and only then proceeds.
- **No backup before overwrite.** Installing could clobber an existing `$PREFIX/bin/opencode`
  (including a different OpenCode version). The installer now backs it up first.
- **No verification.** There was no way to tell whether the install worked. Added a version assertion
  (`opencode --version` must report v2.1.4) and `scripts/verify-install.sh`.

### Added

- `README.md` — complete project documentation: bionic vs GLIBC, when GLIBC is and is not required,
  corrected setup, installation, launching, Hermes Code compatibility, limitations, troubleshooting
  and maintenance policy.
- `docs/GLIBC.md` — the corrected GLIBC reference with the measured evidence for the defect.
- `docs/ORIGINAL-README.md` — the original instruction file, preserved verbatim for audit.
- `launcher/opencode` — the launcher as a versioned repo file (previously only inside the tarball).
  Adds explicit errors when the glibc loader or binary is missing.
- `scripts/verify-install.sh` — read-only health check.
- `install-opencode-termux.sh` — extended with `--prefix`, `--tarball`, `--bundled-glibc`,
  `--skip-glibc`, `--force`, `--no-verify`, `--help`; downloads the payload from the GitHub release
  when it is not present locally.

### Preserved

- The original installer's **bundled-glibc** behaviour (installing the payload's own `usr/glibc` tree)
  is retained, not removed: it is now the automatic fallback when the packages cannot be installed
  (offline device or custom `--prefix`), and is available explicitly as `--bundled-glibc`.
- The OpenCode v2.1.4 payload itself is untouched — same binary, same version, same features.
- No new runtime is introduced: no proot, no second Linux distribution, and Android's bionic libc is
  neither replaced nor modified. The glibc runtime stays isolated under `$PREFIX/glibc` and is
  reachable only through its own loader.

### Notes

- The OpenCode binary is unchanged from the backup and is shipped byte-identical; the launcher runs it
  through `$PREFIX/glibc/bin/ld.so` rather than patching it with `patchelf`.
- Verified against `glibc-repo` 1.0, `glibc` 2.44, `glibc-runner` 2.0-3.
- The maintainer's device has since been updated to OpenCode v2.2.6 in the live install; v2.1.4 is
  published here as instructed and remains the version of record for this repository.
