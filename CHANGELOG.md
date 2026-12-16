# Changelog

All notable changes to this project are documented here.

Two version streams are tracked, and they are deliberately independent:

- **DOCXA package versions** (`pkg-vX.Y.Z`, sections written as `## [X.Y.Z]`) cover this
  repository's installer, updater, compatibility layer, version manifest and documentation.
- **OpenCode versions** (upstream `sst/opencode`) are listed in `versions.tsv`. Sections below
  written as `## OpenCode X.Y.Z` record the work done around a particular OpenCode build, from
  before the package had its own version number.

## [1.2.1] — 2026-12-16 — DOCXA package

The 1.2.0 notes said the installed package directory is self-contained. That became true for
*installations*, but a package *update* still used the updater's own file list, which did not
include `docxa-opencode` — so on a prefix updated from an older release the CLI was still missing
from `$PREFIX/etc/docxa-opencode/`, and the OpenCode install path saw an incomplete package and
fetched `main` instead of using what was on disk.

### Fixed

- `package_files` (the updater's list) includes `docxa-opencode`, so an update leaves the package
  directory complete. Verified against a prefix that had been updated from 1.0.0.
- Regression test (case 18): after an update, the installed installer must not report a lone
  download, must not call the package incomplete, and must not make a bootstrap checkout.

## [1.2.0] — 2026-12-16 — DOCXA package

Updating OpenCode itself is now a first-class feature. Until now the updater only knew about
DOCXA package releases: it would report "already at DOCXA package X — nothing to do" while a
newer OpenCode build sat published in the same repository. The two version streams are now
tracked, reported and updated separately.

### Added

- **`docxa-opencode update-opencode [VERSION]`** — installs the newest compatible OpenCode build
  from `versions.tsv`, or the version you name. This is also how you switch back to a build that
  is already on disk. A version that is not in the manifest is refused (`--force` overrides).
- **`docxa-opencode update-package`** — the previous `update` behaviour, explicitly named.
- **`docxa-opencode update` updates both** — package first, then it offers the newest OpenCode
  build (`--yes` to accept without a prompt, `--no-opencode` to skip, `--opencode-version V` to
  pin one).
- **`docxa-opencode check` reports both streams** and exits `10` when either has an update;
  `--json` gives `{"package":{…},"opencode":{…}}` for scripts. `--prerelease` makes prerelease
  manifest rows eligible.
- **`status` and `versions` show the OpenCode side too** — an available upgrade, and builds marked
  installed / `ACTIVE` / `newest`.
- **Switching to a build that is already on disk is instant and offline** — `update-opencode 2.1.4`
  verifies that build through the loader and repoints the launcher without downloading anything, so
  rolling back after an upgrade takes about a second.
- **The installer offers the OpenCode upgrade** when it detects an existing installation, in the
  same prompt flow as the package update. Accepting continues straight into the install, so one
  command does both. New flag: `--no-opencode`.

### Changed

- **The launcher is switched only after the new binary proves it runs.** The binary is installed
  into its own versioned directory, executed through the glibc loader and checked against the
  expected version; the previous launcher is backed up and replaced only afterwards. A failed
  verification leaves the active OpenCode and its launcher exactly as they were.
- The installer now decides the package status from the package line of `check`, not from its exit
  code — which is `10` when *either* stream has an update. This also keeps it working with an
  older CLI installed in the prefix.
- `package_files_list` includes `docxa-opencode`, so the installed package directory is complete on
  its own.

### Fixed

- **An incomplete package directory could silently replace the package with the published one.**
  The OpenCode install path runs `$PREFIX/etc/docxa-opencode/install-opencode-termux.sh`; that
  directory did not contain the CLI, so the installer decided it had been "downloaded on its own",
  cloned `main` and installed *that* copy — an older package than the one on disk, without saying
  so. The directory is now self-contained, and an incomplete one is reported loudly instead of
  being quietly replaced.
- A bare version argument to `update-opencode` (`update-opencode 2.1.4`) is accepted.
- The installed-versions list at the end of an install printed `v214` instead of `v2.1.4`.

## [1.0.0] — 2026-12-16 — DOCXA package

First release of the DOCXA package as a versioned artifact with its own release stream, and the
GitHub-based update system that goes with it. **Nothing about OpenCode changed in this release**:
it ships the installer, the updater CLI, the version manifest, the compatibility layer and the
documentation.

### Added

- **`docxa-opencode`** — the package manager CLI: `status`, `check`, `update`, `versions`,
  `rollback`, `verify`. It reads the repository's GitHub releases, keeps only `pkg-v*` tags, picks
  the highest, compares it with what is installed, downloads the matching tarball (resumable),
  verifies its SHA-256 against the published asset digest, stages and syntax-checks the payload,
  backs up everything it is about to replace, applies it, records new hashes, and re-verifies.
  Exit codes: `0` ok, `10` update available, `20` not installed, `1` error, `2` network,
  `3` lock/verification failure.
- **Independent versioning.** The package now carries its own version (`VERSION`, `PKG_VERSION`,
  `pkg-vX.Y.Z` releases), separate from the OpenCode version it installs. A package release no
  longer has to coincide with an OpenCode release.
- **`scripts/release.sh`** — builds the package tarball and `SHA256SUMS`, assembles the release
  notes (package version, compatible OpenCode versions, release date, changelog section, install
  and update instructions), refuses to reuse an existing tag or release, then tags, pushes and
  publishes.
- **`docs/UPDATES.md`** — how updating works: what is updated, what is never touched, how local
  edits are preserved, interrupted updates, exit codes, offline and pinned updates.
- **`docs/RELEASING.md`** — maintainer release workflow, version policy and tag conventions.
- **Per-installation state** — `state.json` (package version, OpenCode version, binary directory,
  port, whether the launcher is DOCXA-managed), `managed.sha256` (hashes of package files, so
  local edits are detected before an update overwrites anything), `backups/<timestamp>/` (three
  most recent kept), `cache/` for downloaded package tarballs.
- **`install-opencode-termux.sh --cli-only`** — installs only the package files, for adopting an
  existing OpenCode installation without writing a launcher or touching any binary. A normal
  install now also installs the package and records its state.

### Changed

- **README.md reorganised** into the documented order: introduction → installation → updating an
  existing installation → available build versions → what is this → Android bionic and GLIBC →
  features → architecture → compatibility → troubleshooting → maintainer information. Installation
  instructions now sit directly after the introduction, and updating has its own section.
- A package update no longer replaces the OpenCode launcher. It is re-rendered only with
  `--relaunch`, and only when DOCXA installed it and it has not been modified since.
- Installing the package no longer implies an OpenCode version change: moving OpenCode is explicit
  (`--with-opencode`, or the installer's `--version`).

### Verified

- `status`, `check`, `versions`, `update --dry-run` and `verify` on a live Termux prefix and in
  isolated sandboxes.
- A real package update end to end: an installation sitting at an older package version downloads
  the published GitHub release, verifies it, applies it, reports every changed file and verifies
  the result.
- Locally edited package files are backed up (or kept, with `--keep-local`) instead of being
  silently overwritten.
- Interrupted updates: the in-progress marker is detected by `verify`, `update` re-applies, and
  `rollback` restores the previous files, manifest and state.
- Failure paths: unreachable GitHub API (exit 2), tampered tarball (checksum mismatch, nothing
  written), concurrent update (lock held, exit 3), payload with a broken script (syntax check).
- The OpenCode installation is unchanged by a package update: launcher and binary hashes identical
  before and after, `opencode --version` unchanged.

## [1.0.1] — 2026-12-16 — DOCXA package

Fixes three defects that the end-to-end update tests found in 1.0.0, and ships those tests.

### Fixed

- **An update could silently downgrade.** The "nothing to do" check compared the published version
  for *equality* only, so an installation that was newer than the latest published release (a
  hand-built package, or a pre-release) was replaced by the older release. Ordering is now
  compared: an installed version at or above the latest published release is left alone unless
  `--force` is given.
- **Error messages could vanish.** `acquire_lock` opened the lock file with
  `exec {FD}>>file 2>/dev/null`. A redirect attached to `exec` applies to the whole shell, so every
  later message on stderr — including the `Error:` explanation of a failed update — went to
  `/dev/null`. The lock file is now checked for writability first and opened without a redirect.
- **A successful no-op could exit 1.** The EXIT trap referenced function-local variables that no
  longer exist when the trap runs; with `set -u` that is an unbound-variable error, turning a
  successful "already up to date" into exit status 1. The cleanup state is now global.

### Changed

- `verify` requires the OpenCode binary to be *present*, not executable: a launcher can legitimately
  point at a file whose mode was changed by a restore.

### Added

- `scripts/test-update-system.sh` — end-to-end tests, all executed for real: adopting an existing
  installation with `--cli-only`, a real update from the published GitHub release, configuration
  preservation, local-edit backup, an offline upgrade to a newer package, rollback,
  interrupted-update detection and repair, a tampered payload, an unreachable API, lock contention,
  a payload with a broken script, and the release tool refusing to reuse a tag. It prints a
  PASS/FAIL summary and exits non-zero on failure.

## [1.0.2] — 2026-12-16 — DOCXA package

One fix, found by adopting a real hand-written launcher.

### Fixed

- **A launcher we did not write could be claimed as DOCXA-managed.** `--cli-only` treated *any*
  launcher it could read a version out of as ours, which would have let a later `--relaunch`
  overwrite a hand-written launcher. Ownership is now decided by the marker our template writes
  (`Rendered by install-opencode-termux.sh`), never by the version string.
- Version detection now accepts both forms in the wild — our rendered `OpenCode 2.5.1 launcher`
  and the hand-written `OpenCode v2.2.6 launcher` — so `status` reports the real OpenCode version
  even for an installation the package only adopted.

## [1.0.3] — 2026-12-16 — DOCXA package

Presentation fixes for adopted installations.

### Changed

- `status` shows the OpenCode version for an installation whose launcher DOCXA did not write,
  instead of only pointing at `opencode --version`. It also omits the service port when the
  package did not record one, rather than printing "unknown".
- Port detection now understands both launcher styles — the template's
  `PORT="${OPENCODE_PORT:-43198}"` and the hand-written `PORT=43197` — so an adopted installation
  records its real port.

## [1.0.5] — 2026-12-16 — DOCXA package

Release-tooling consistency fix. No runtime behaviour changed from 1.0.4.

### Fixed

- `scripts/release.sh --bump` now updates the version in the README's summary table as well, and
  fails if it cannot. 1.0.4's packaged README still claimed 1.0.3 because only `VERSION` and
  `PKG_VERSION` were bumped; a published package can no longer ship a README that disagrees with
  its own version.

## [1.0.6] — 2026-12-16 — DOCXA package

One fix, found by the new `--with-opencode` test case.

### Fixed

- **`--with-opencode` failed at its last step.** When the CLI is not shipped inside the package
  directory, `install_package` fell back to `$PREFIX/bin/docxa-opencode` — and then tried to
  `install` that file onto itself, which fails ("are the same file"). OpenCode had already been
  installed by then, so the command exited 3 and the state was left without the OpenCode version.
  The copy is now skipped when source and destination are the same file.

## [1.0.7] — 2026-12-16 — DOCXA package

The real fix for running the installer from the installed package directory.

### Fixed

- **`install_package` copied every package file onto itself** when the installer ran from
  `$PREFIX/etc/docxa-opencode` — which is exactly what `docxa-opencode update --with-opencode`
  does. `install` refuses that ("are the same file"), so the OpenCode step failed after OpenCode
  had already been installed. Source and destination are now compared and skipped when identical.
  1.0.6 fixed only the CLI, which was not the whole story.

## [1.0.8] — 2026-12-16 — DOCXA package

Input validation and error messages for explicit versions.

### Fixed

- **`--release-version pkg-v1.0.7` was parsed as `pkg`.** `normalize_ver` stripped only a leading
  `v` and then everything after the first `-`, turning `pkg-v1.0.7` into `pkg`. Version arguments
  are now normalised properly (`1.0.7`, `v1.0.7` and `pkg-v1.0.7` all mean `1.0.7`) and are
  validated: `--version banana` and `--with-opencode nope` now stop with
  `not a version: 'banana' (expected X.Y.Z …)` instead of building a nonsense URL.
- **`require_ver` called `die` without an exit code**, so the message was consumed as the exit
  status and bash printed "numeric argument required".

### Changed

- Requesting a package version that has no GitHub release now reports
  `no DOCXA package release "pkg-vX.Y.Z" (or it carries no …tar.gz)` and points at
  `docxa-opencode versions`, instead of a bare `curl: (22)` 404 line.

## [1.0.9] — 2026-12-16 — DOCXA package

`update` and `rollback` no longer act on a prefix where nothing is installed.

### Fixed

- **`docxa-opencode update --prefix <dir>` installed a package into a prefix that had none.** It
  printed `installed package: none`, created `$PREFIX/etc/docxa-opencode`, "applied" the release
  into it and then failed with `install: cannot create regular file …/bin/docxa-opencode.new: No
  such file or directory` — a half-installed prefix with no launcher and no binary. `update` now
  stops with exit 20 and points at the installer. (`--offline-tarball` and `--force` still
  override, for seeding on purpose.)
- **`rollback` on such a prefix reported a successful rollback.** It found the backup set that the
  failed update above had just created there, restored package files into an empty prefix and
  exited 0. It now requires the package to be installed and exits 20 otherwise.
- A missing `bin/` in the target prefix now fails with `no bin directory in <prefix> — is this a
  Termux prefix?` before anything is written, instead of mid-apply.

### Changed

- `scripts/test-update-system.sh` case 12 covers both: bad arguments are rejected with a readable
  message, an uninstalled prefix exits 20 for `update` *and* `rollback`, and nothing is created.
  (The rewritten case actually shipped in 1.0.10 — the edit that was meant to land here did not
  apply, and 1.0.9 went out with the broken case still in place.)

## Unreleased — DOCXA package

### Fixed

- `scripts/release.sh` now stops the release-notes extract at the next `## ` heading. The old guard
  only stopped at `## [`, so every release published since 2.5.1 carried the whole rest of the
  changelog — including sections for older versions — in its notes.

## [1.1.3] — 2026-12-16 — DOCXA package

Test robustness only. No runtime change from 1.1.2.

### Fixed

- Case 15b of `scripts/test-update-system.sh` assumed no payload could be found next to the script.
  A payload left in the repository directory (the old code downloaded payloads there) was picked up
  instead of the deliberately damaged cached one, so the case installed for real and failed four
  assertions. It now runs the installer from its own directory, where the only candidate is the
  damaged file, and asserts that no package files and no OpenCode were installed.

## [1.1.2] — 2026-12-16 — DOCXA package

Custom prefixes without a GLIBC runtime now install instead of stopping.

### Fixed

- **A custom prefix with no GLIBC runtime could not install v2.1.4 at all.** Step `[3/6]` selected
  the bundled-runtime fallback but only looked for a payload already on disk, so a fresh prefix died
  with `Error: bundled runtime requested but no repo-release payload is available` — before step
  `[4/6]` ever had a chance to download it. The fallback now resolves the payload first through a
  shared `payload_repo()` (local `--tarball` → repo copy → backup tarball → cache → download) and then
  extracts `usr/glibc` from it. Step `[4/6]` reuses the same resolver, so a payload fetched during
  the GLIBC step is not downloaded twice.

### Changed

- The fallback explains itself: why the packages are unavailable, that the payload carries a complete
  glibc snapshot, which directory is written, and — on a real Termux prefix — the three commands that
  would use the packages instead.
- Payload problems now name the file and the fix: an interrupted download reports
  `not a complete gzip archive … rm -f <file>`, and a hash mismatch prints expected vs. actual plus
  the same recovery. A failed download prints the exact `curl` command and the `--tarball` fallback.
- The bundled snapshot is also checked for `libc.so.6`, not just the loader.
- `scripts/test-update-system.sh`: case 15 (opt-in, `DOCXA_TEST_BUNDLED=1`) installs into a custom
  prefix with **no** glibc runtime and asserts the payload is fetched, the snapshot lands in
  `<prefix>/glibc`, the build runs and the old dead-end message is gone; case 15b (default) asserts an
  unusable payload is reported clearly and installs nothing.

## [1.1.1] — 2026-12-16 — DOCXA package

Test-script setup fix. No runtime change from 1.1.0.

### Fixed

- `scripts/test-update-system.sh` cases 13 and 14 were priming their sandboxes wrongly (the first
  tried to pin a version into a prefix with no package at all, and the bootstrap case looked for the
  downloaded file in the wrong directory and then used a second prefix, so the cache could not be
  reused). Both are fixed; the suite is back to 105 checks, 0 failures.

## [1.1.0] — 2026-12-16 — DOCXA package

The installer becomes the single intelligent entry point: it bootstraps itself, detects existing
installations and offers DOCXA package updates.

### Fixed

- **Direct `curl` installation failed.** README's recommended method downloads
  `install-opencode-termux.sh` on its own, but the script required `versions.tsv`, `VERSION`,
  `docxa-opencode`, `launcher/opencode.template` and `scripts/verify-install.sh` to sit next to it,
  so it stopped at `Error: version manifest not found: …/versions.tsv (is the repository complete?)`.
  It now detects the incomplete checkout, fetches the repository (shallow `git clone`, or the
  source tarball via curl/wget when git is absent) into `$PREFIX/var/lib/docxa-opencode/src`,
  verifies all required files, caches the copy and re-executes from there. A re-run guard plus an
  explicit file check make a download loop impossible, and a failed download stops with a clear
  message instead of a half-installed prefix.

### Added

- **Existing-installation detection.** Before installing, the installer reads the metadata it
  writes (`$PREFIX/etc/docxa-opencode/state.json`, `VERSION`, the launcher marker) — never "does the
  `opencode` command exist", which could belong to another installation. If DOCXA is present it
  reports the installed package and OpenCode versions and offers an update instead of reinstalling.
- **GitHub update offer in the installer.** It runs the existing `docxa-opencode check` (same
  updater, no second update mechanism), shows installed vs. latest `pkg-v*` release, and asks before
  applying. Up to date → nothing is reinstalled. Declined → nothing is touched. GitHub unreachable →
  it says the check failed and never claims you are up to date. Non-interactive stdin → it prints the
  command instead of auto-updating.
- New flags: `--update`, `--reinstall`, `--no-update-check`, `--yes`.
- `scripts/test-update-system.sh` cases 13 and 14 cover the installer path: an existing installation
  is detected and left untouched when stdin is not a terminal, and a lone downloaded
  `install-opencode-termux.sh` bootstraps the repository, installs the package and reuses its cached
  copy on the next run.

### Fixed

- The installer's update check ran `docxa-opencode check` **without** `--prefix`, so with `--prefix`
  it inspected the ambient `$PREFIX` instead of the target and reported "up to date" from the wrong
  installation. It now passes the target prefix through.
- The update check result was read with `out="$(…)"` under `set -e`, so the CLI's exit 10 for
  "update available" killed the script before it could print the offer. The status is now captured
  through an OR list.
- The OpenCode version was printed as `v2.5.12.5.1` — `${OC_NOW:+v$OC_NOW}${OC_NOW:-unknown}`
  expands to both branches when the value is set. One `OC_DISPLAY` variable is now used throughout.

### Changed

- `README.md`: the direct download is documented as the recommended method and explains that the
  script fetches missing project resources itself; the update section documents the installer path
  (with the exact prompt) alongside `docxa-opencode update`, and keeps the DOCXA-package vs.
  OpenCode-version distinction explicit.

## [1.0.10] — 2026-12-16 — DOCXA package

Test-script completion. No runtime change from 1.0.9.

### Fixed

- `scripts/test-update-system.sh` case 12 used an undefined `$CLI` variable and two helpers that do
  not exist (`pass`/`fail`), so it printed PASS lines from a command that never ran and checked
  `missing package` against a shell error rather than the CLI. It now runs the repository CLI with
  `$CLI_SRC`, uses a real `chk_has` helper to assert the message text, and expects exit 20 from
  `update` and `rollback` on an uninstalled prefix.

## OpenCode 2.5.1 — 2026-12-16 (multi-version support)

Adds a second installable version and makes versions a data concern, not a code concern. OpenCode
**v2.1.4 is untouched and remains the default**; nothing about its payload or install path changed.

### Added

- **`versions.tsv`** — the manifest of installable versions. Adding a row is the only change needed to
  offer a new version. Rows are either `repo-release` (asset on this repository's releases) or
  `upstream-release` (asset from the official `sst/opencode` release).
- **OpenCode v2.5.1** (current upstream latest) installable as a second option:
  `--version 2.5.1` or menu choice 2. Installed from the official `opencode-linux-arm64.tar.gz` with
  SHA-256 verification, run through Termux's glibc loader.
- **`--version latest`** — asks the GitHub API for the newest official release at install time and
  installs it, verifying against that release's own `SHA256SUMS`. Unlisted future versions work
  without touching the installer.
- **Interactive version menu** when stdin is a terminal; `--version`, `--list` for scripted use.
- **`launcher/opencode.template`** — one launcher template, rendered per version with its own binary
  directory and service port. Replaces the single hardcoded `launcher/opencode`.
- **`docs/VERSIONS.md`** — how to add or update a version, and which upstream asset to use.

### Changed

- The installer is now 6 steps (preflight → version → GLIBC → payload → install → verify) and reports
  the source of the payload (this repo's asset vs upstream) in its summary.
- `scripts/verify-install.sh` detects the installed version from the rendered launcher instead of
  assuming 2.1.4.
- Installing a different version only replaces `$PREFIX/bin/opencode` and adds a new binary directory;
  older versions stay installed, so switching is a `--version` run.

### Investigated and rejected

- **`opencode-linux-arm64-musl.tar.gz`**: despite the name it is dynamically linked, requiring
  `/lib/ld-musl-aarch64.so.1` and `libstdc++.so.6`. Termux provides neither a musl loader nor a
  musl-linked libstdc++, so this build cannot be made to run natively without building a musl
  toolchain. The glibc asset is used instead; see `docs/VERSIONS.md`.

### Verified

- v2.5.1 launched on Termux (`opencode v2.5.1`), background service listens, and a real client
  round-trip succeeds (`models` returns the model list).
- Fresh installs of v2.5.1 and v2.1.4 into isolated prefixes; version switch 2.1.4 → 2.5.1 with both
  binary directories retained; launcher reports the selected version in both cases.
- `--list`, `--dry-run` (default and `--version latest`), the interactive menu, and rejection of an
  invalid version string.

## OpenCode 2.1.4 — 2026-12-16 (installer automation audit)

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

## OpenCode 2.1.4 — 2026-12-16 (initial DOCXA release)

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
