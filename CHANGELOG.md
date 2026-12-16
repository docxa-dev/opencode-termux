# Changelog

All notable changes to this project are documented here. This project follows
[Semantic Versioning](https://semver.org/) for its own releases and mirrors the upstream OpenCode
version in the release tag.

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
