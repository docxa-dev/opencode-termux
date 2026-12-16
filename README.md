# DOCXA OpenCode Termux

**Native Android Termux build for OpenCode, maintained by DOCXA.**

OpenCode runs natively on Termux here — Android's own bionic libc, no proot, no second Linux
distribution. This repository is the DOCXA package around it: the installer, the Termux
compatibility layer, the version manifest, and a self-updating release system.

| | |
|---|---|
| **DOCXA package version** | `1.1.3` (see [`VERSION`](VERSION), [`CHANGELOG.md`](CHANGELOG.md)) |
| **OpenCode versions offered** | v2.1.4 (stable legacy, default) · v2.5.1 (latest upstream) |
| **Platform** | native Termux, aarch64 / ARM64, Android 7+ |
| **Runtime** | Android bionic for Termux itself; GNU glibc isolated under `$PREFIX/glibc` for OpenCode |
| **Update commands** | `docxa-opencode update` (package, then offers OpenCode) · `update-package` · `update-opencode` |
| **Maintainer** | DOCXA (`@docxa-dev`) |

> Two version numbers are tracked separately and are *not* the same thing:
> the **DOCXA package version** (our installer/updater/docs, tagged `pkg-vX.Y.Z`) and the
> **OpenCode version** (upstream, listed in [`versions.tsv`](versions.tsv)). See
> [Available build versions](#available-build-versions).

---

## Installation

### New installation (recommended)

Download the installer and run it — no clone needed:

```bash
cd ~
curl -fsSL https://raw.githubusercontent.com/docxa-dev/opencode-termux/main/install-opencode-termux.sh \
  -o install-opencode-termux.sh
bash install-opencode-termux.sh
```

That one file is enough. When the script sees that the rest of the repository is not next to it, it
fetches the repository itself (a shallow `git clone`, or the source tarball when git is missing)
into `$PREFIX/var/lib/docxa-opencode/src`, checks that every file it needs is present, and continues
from that copy. The cached copy is reused by later runs; a download that fails stops with an
explanation rather than a half-finished install. Nothing needs to be cloned by hand, and there is no
second script to run.

Prefer to read the scripts first? The clone method is equivalent and skips that download:

```bash
git clone https://github.com/docxa-dev/opencode-termux.git
cd opencode-termux
bash install-opencode-termux.sh
```

Both paths lead to the same installation: same version menu, same dependency handling, same
detection, same update check.

The installer asks which OpenCode build you want (default: the stable legacy build, v2.1.4),
then does everything else itself — no manual GLIBC steps, see
[Do I have to install GLIBC manually first?](#do-i-have-to-install-glibc-manually-first).

Non-interactive use:

```bash
bash install-opencode-termux.sh --list                     # what can be installed
bash install-opencode-termux.sh --version 2.1.4            # stable legacy build
bash install-opencode-termux.sh --version 2.5.1            # latest upstream build
bash install-opencode-termux.sh --version latest           # newest official release, resolved now
bash install-opencode-termux.sh --dry-run                  # audit only, change nothing
bash install-opencode-termux.sh --cli-only                 # package files only, OpenCode untouched
bash install-opencode-termux.sh --reinstall                # installed already: force a reinstall
```

Run it and launch:

```bash
opencode            # starts the background service if needed, then opens the CLI
opencode --version  # print the version
```

If `opencode: command not found`, make sure `$PREFIX/bin` is on your `PATH` — it is by
default in Termux.

### Do I have to install GLIBC manually first?

**No.** `bash install-opencode-termux.sh` performs the full GLIBC setup itself: it refreshes
the package index, installs `glibc-repo`, completes the repository index update, installs
`glibc-runner` (which pulls in `glibc` and the loader), and verifies all three before
installing anything. You do not need to run `pkg update`, `pkg install glibc-repo` or
`pkg install glibc-runner` beforehand — and `pkg install glibc` on its own **fails** on a
clean Termux, because that package is not in `termux-main` (details in
[Android Bionic and GLIBC](#android-bionic-and-glibc)).

If you install into a **custom prefix** (`--prefix DIR`) that has no GLIBC runtime, package installs
cannot help — they always target `$PREFIX`. For those, the installer fetches the v2.1.4 payload
first and installs the glibc snapshot it carries into `<DIR>/glibc`, then installs OpenCode against
it. Only that directory is written; Android's bionic libc is never modified, and nothing runs as
root. The payload download is verified (gzip integrity + SHA-256), and an interrupted download is
reported with the exact command to fix it rather than a bare failure.

### What the installer does, in order

The installer first makes sure it has the complete repository (fetching it when it was downloaded on
its own), then checks whether DOCXA OpenCode Termux is already installed in the target prefix — if it
is, you get the update offer described above instead of an installation. After that:

1. checks it is on **native Termux** (aarch64, not proot, `pkg` + `dpkg` present, not root);
2. resolves the OpenCode version — menu, `--version`, or the GitHub API for `latest`;
3. runs **`pkg update`** (bounded retry; a mirror failure is reported and it continues);
4. checks that **`glibc-repo`** is available in the index and refreshes once more if not;
5. installs **`glibc-repo`** — skipped if already installed;
6. completes the **repository index update** the GLIBC repo needs, then installs
   **`glibc-runner`** — skipped if already installed;
7. **verifies** the `glibc` package, the loader `$PREFIX/glibc/bin/ld.so` and `glibc-runner`;
8. downloads the payload (SHA-256 verified against `versions.tsv` or the release's own
   `SHA256SUMS`) and installs the binary to `$PREFIX/lib/opencode-<ver>/`;
9. **backs up** any existing `$PREFIX/bin/opencode` before replacing it, then renders the
   launcher;
10. installs the **DOCXA package** — `docxa-opencode` (updater), `versions.tsv`, the installer,
    the docs — under `$PREFIX/etc/docxa-opencode/`;
11. runs `opencode --version` and asserts it reported the version it installed.

Flags: `--version SPEC`, `--list`, `--cli-only`, `--dry-run`, `--prefix DIR`, `--tarball PATH`,
`--bundled-glibc`, `--no-bundled-glibc`, `--skip-glibc`, `--force`, `--no-verify`, `--update`,
`--reinstall`, `--no-update-check`, `--yes`.

---

## Updating an existing installation

Two things are updated here, and they are versioned independently:

| What | Version you see | Contains |
|---|---|---|
| **DOCXA package** | `1.2.0` | installer, updater CLI, version manifest, Termux compatibility layer, docs |
| **OpenCode application** | `2.1.4`, `2.5.1`, … | the actual `opencode` binary, in `$PREFIX/lib/opencode-<version>/` |

A current DOCXA package says **nothing** about OpenCode being current. Both are checked every time,
and each is offered separately.

### Check what you have and what is available

```bash
docxa-opencode status      # what is installed, and whether an OpenCode upgrade exists
docxa-opencode check       # is a newer DOCXA package and/or OpenCode build published?
docxa-opencode versions    # every installable OpenCode build, marked installed/ACTIVE/newest
```

```text
$ docxa-opencode check
  ✓ up to date: DOCXA package 1.2.0 (latest published: 1.2.0)
  ✓ update available: OpenCode v2.1.4 → v2.5.1  (Latest upstream build (v2.5.1))
  · apply with:  docxa-opencode update   (both) · docxa-opencode update-opencode (OpenCode only)
```

Exit codes: `0` nothing to do · `10` an update is available · `2` GitHub unreachable ·
`20` no DOCXA package here. `check --json` prints the same information machine-readably.

### Update OpenCode itself

```bash
docxa-opencode update-opencode          # newest compatible build from versions.tsv
docxa-opencode update-opencode 2.1.4    # a specific build (this is also how you switch back)
```

This downloads the build if needed, verifies its SHA-256 against `versions.tsv`, installs it into its
own `$PREFIX/lib/opencode-<version>/` directory, **verifies the new binary actually reports the
expected version, and only then** repoints the launcher. The build you were running stays on disk,
so switching back is one command and needs no download.

### Update the DOCXA package only

```bash
docxa-opencode update-package
```

Updates the updater, manifest, compatibility layer and docs — nothing else. Your OpenCode build,
its binary and your configuration are left exactly as they are.

### Update both

```bash
docxa-opencode update
```

The package is updated first, then OpenCode is offered. With a terminal it asks `Update OpenCode
now? [Y/n]`; add `--yes` to apply without asking, or `--no-opencode` to skip the OpenCode side.

```
OpenCode update available: v2.1.4 → v2.5.1   (Latest upstream build (v2.5.1))
  · the current build stays installed — switching back works without downloading again
Update OpenCode now? [Y/n]
```

### Or just run the installer again

```bash
bash install-opencode-termux.sh
```

It notices the existing installation and reports **both** streams instead of reinstalling:

```text
Existing installation detected in /data/data/com.termux/files/usr
  DOCXA package: 1.2.0    OpenCode: v2.1.4

  · asking GitHub for the newest published DOCXA package release
  ✓ DOCXA package: v1.2.0 is the newest published release (1.2.0)

OpenCode update available: v2.1.4 → v2.5.1  (Latest upstream build (v2.5.1))
  · builds installed here: opencode-214

An OpenCode update is available!
  current version:   v2.1.4
  available version: v2.5.1  (Latest upstream build (v2.5.1))
The current build stays installed, so you can switch back at any time.
  Would you like to update OpenCode now? [Y/n]
```

| Situation | Installer behaviour |
|---|---|
| newer `pkg-v*` release published | shows both package versions and asks before updating |
| newer OpenCode build in `versions.tsv` | shows both OpenCode versions and asks before upgrading |
| already current on both | says so plainly; **reinstalls nothing**, changes nothing |
| either offer declined | exits without changing a file — the other decision still applies |
| GitHub unreachable | says the package check failed — it never claims you are up to date |
| stdin is not a terminal | prints the situation and the exact command; never auto-updates |
| you asked for `--version X` / `--reinstall` | skips the offers and installs what you asked for |

Installer flags for this path: `--update` (check and apply without prompting), `--no-update-check`,
`--no-opencode`, `--reinstall`, `--yes`.

### Switching between installed builds

```bash
docxa-opencode versions                  # see what is on disk and what is ACTIVE
docxa-opencode update-opencode 2.1.4     # switch to the older build
docxa-opencode update-opencode 2.5.1     # and back
```

Every build lives in its own directory and is verified before the launcher moves, so switching
cannot leave you with a launcher pointing at a broken binary.

### What an update touches, and what it never touches

- **DOCXA package updates** replace files under `$PREFIX/etc/docxa-opencode/` and the CLI at
  `$PREFIX/bin/docxa-opencode` — after backing everything up.
- **OpenCode updates** add a directory under `$PREFIX/lib/` and repoint `$PREFIX/bin/opencode`
  (the previous launcher is saved as `$PREFIX/bin/opencode.bak-<timestamp>`).
- **Never touched**, by either stream: `~/.config/opencode`, `~/.local/share/opencode`, credentials,
  API keys, model settings, sessions, and the bionic host system. The glibc runtime stays confined
  to `$PREFIX/glibc`.
- **Never inferred**: the package updater does not decide to swap your OpenCode build, and the
  OpenCode updater does not reinstall the package.

| Command | Purpose |
|---|---|
| `docxa-opencode status` | package version, OpenCode version, available upgrade, launcher, GLIBC state |
| `docxa-opencode check` | check both streams (exit 10 when something is available) |
| `docxa-opencode update` | update the package, then offer OpenCode |
| `docxa-opencode update-package` | update only the DOCXA package |
| `docxa-opencode update-opencode [V]` | update (or switch) OpenCode |
| `docxa-opencode versions` | installable OpenCode builds, with installed/ACTIVE/newest markers |
| `docxa-opencode verify` | health check of the installation |
| `docxa-opencode rollback` | restore the package files saved by the previous update |
| `docxa-opencode help` | all commands and flags |

## Available build versions

Two OpenCode builds are offered today, plus a live "latest" option. All of them are official
aarch64 builds run through Termux's glibc loader.

| OpenCode | Channel | Default | Installed to | Service port | Notes |
|---|---|---|---|---|---|
| **v2.1.4** | `stable-legacy` | yes | `$PREFIX/lib/opencode-214/` | 43197 | the original packaged build; its payload includes a glibc snapshot, so it can even install offline |
| **v2.5.1** | `latest` | | `$PREFIX/lib/opencode-251/` | 43198 | current upstream release, downloaded from `sst/opencode` and SHA-256 verified |
| `latest` | auto | | `$PREFIX/lib/opencode-<ver>/` | 43198 | resolved from the GitHub API at install time — new upstream releases work without this repo changing |

- **Stable legacy (v2.1.4) is the default and stays available.** It is what a fresh
  `bash install-opencode-termux.sh` gives you, and it is never removed by an update.
- **Latest upstream** is there when you want it, and tracks upstream as it moves.
- **Switching is non-destructive**: installing another version replaces
  `$PREFIX/bin/opencode` and adds a binary directory. Previously installed versions stay on
  disk, so switching back is just another `--version` run.

List them from the command line:

```bash
bash install-opencode-termux.sh --list
docxa-opencode versions
```

Adding a version is data, not code: one row in [`versions.tsv`](versions.tsv). See
[`docs/VERSIONS.md`](docs/VERSIONS.md).

### DOCXA package version versus OpenCode version

| | DOCXA package | OpenCode |
|---|---|---|
| What it versions | this repository's installer, updater, compatibility layer, docs, manifest | the OpenCode application itself |
| Who releases it | DOCXA | upstream `sst/opencode` |
| Tag format | `pkg-vX.Y.Z` | `vX.Y.Z` (on this repo only when a payload ships) |
| Where it appears | `VERSION`, `CHANGELOG.md`, `docxa-opencode --version-cli`, release notes | `versions.tsv`, `opencode --version`, OpenCode's release notes |
| Updated with | `docxa-opencode update` | `install-opencode-termux.sh --version …` |

A DOCXA package release usually ships **no** OpenCode change at all. It is normal for
package `1.1.0` to install OpenCode `2.1.4` or `2.5.1` depending on what you chose.

---

## What Is This?

**OpenCode** is an open-source AI coding agent that runs in your terminal. Upstream ships
Linux and macOS builds; Android/Termux is not one of them.

**DOCXA OpenCode Termux** is the packaging that makes it work — and keeps working — on a
native Android Termux installation:

- a **launcher** that runs the glibc build under Termux's own glibc loader, with the two
  Termux-specific hazards handled (see below);
- an **installer** that performs the complete GLIBC setup automatically and verifies it;
- a **version manifest** so several OpenCode versions can be installed and switched;
- an **updater** (`docxa-opencode`) that keeps this package current from GitHub releases,
  independent of OpenCode's own updater;
- **documentation** of exactly what was measured on a real device.

It is not a fork of OpenCode and not a wrapper around proot. The OpenCode binaries are the
official upstream builds; what DOCXA maintains is the Termux packaging around them.

---

## Android Bionic and GLIBC

This is the part that trips people up, so here is the whole picture.

**Android uses bionic as its C library.** Anything Termux builds natively — `bash`, `pkg`,
`git`, Python — links against bionic, and its ELF interpreter is Android's linker. You can
see it:

```
$ readelf -l $(command -v bash) | grep interpreter
      [Requesting program interpreter: /system/bin/linker64]

$ ls -l /system/lib64/libc.so
-rw-r--r-- 1 root root 46 /system/lib64/libc.so           # bionic: a linker script, not libc
```

**OpenCode's Linux aarch64 build is a glibc ELF.** Its interpreter is
`/lib/ld-linux-aarch64.so.1`, which does not exist on Android. Running it directly fails:

```
$ ./opencode
bash: ./opencode: cannot execute: required file not found
```

The kernel cannot honour its `PT_INTERP`, so it must be started *through* a glibc loader.
That is the entire reason GNU GLIBC is involved.

```
$ readelf -l opencode | grep interpreter
      [Requesting program interpreter: /lib/ld-linux-aarch64.so.1]
```

### The rules

1. **bionic is never replaced.** No system library is overwritten, nothing runs as root, no
   proot, no second distribution.
2. **glibc lives in isolation** under `$PREFIX/glibc` (package-owned), 459 MB of it, and is
   reached only through its loader. Termux's own bionic libc stays exactly where it was:

   ```
   $PREFIX/glibc/lib/libc.so.6      2,368,240 bytes   → GNU glibc, for OpenCode
   /system/lib64/libc.so                   46 bytes   → bionic, for everything else
   ```
3. **`LD_PRELOAD` must be unset** before entering a glibc process. Termux exports
   `libtermux-exec-ld-preload.so` (a bionic preload); injected into a glibc program it aborts
   with `.../glibc/lib/libc.so: invalid ELF header`. The launcher unsets it.
4. **OpenCode's service must be started by the launcher.** OpenCode re-executes
   `process.execPath` to spawn its service; under a loader that is `ld.so` itself, so a naive
   launch dies with `Server process exited with code 127`.

### When GLIBC is required, and when it is not

| Situation | GLIBC needed? |
|---|---|
| Running OpenCode (the upstream glibc aarch64 build) | **Yes** — it is a glibc ELF |
| Termux itself: `pkg`, `bash`, `git`, `python`, editors | **No** — native bionic, untouched |
| Hermes Code / the Hermes Agent CLI in the same Termux | **No** — it is Termux-native (bionic) |
| Android apps, the system | **No** — bionic, and never modified by this project |

So GLIBC is required *only* for the OpenCode process, and only as an isolated runtime.

### The correct GLIBC setup

Three packages, and they are **not interchangeable**:

```bash
pkg update
pkg install glibc-repo      # repository descriptor; its postinst runs `apt update`
pkg install glibc-runner    # depends on `glibc`, which provides the loader
```

| Package | What it actually is |
|---|---|
| `glibc-repo` | the only glibc-related package in `termux-main`. Installing it enables the separate Termux GLIBC repository (`packages-cf.termux.dev/apt/termux-glibc`) and refreshes the index |
| `glibc-runner` | the runner/patcher helper; its dependency brings in `glibc` |
| `glibc` | the C library and dynamic loader themselves, under `$PREFIX/glibc` |

**`pkg install glibc` alone does not work on a clean Termux:**

```
$ pkg install glibc
E: Unable to locate package glibc
```

It only becomes available *after* `glibc-repo` is installed and the index is refreshed. This
is the mistake the original instructions made, and it is exactly what the installer automates;
the full analysis is in [`docs/GLIBC.md`](docs/GLIBC.md), including the verified package state
and the failure modes. `glibc-runner` is likewise unresolvable until the repository exists.

The installer performs this sequence, verifies the result, and only then installs OpenCode. If
packages are unavailable (offline, or a custom prefix), it can fall back to the glibc snapshot
inside the v2.1.4 payload — except for upstream-only versions, which carry no snapshot, where a
GLIBC failure is reported as an error instead of being papered over.

---

## Features and capabilities

- **One-command install** on native Termux, with the complete GLIBC bootstrap automated.
- **One-command update** of the DOCXA package from GitHub releases, with backups and rollback.
- **Version manifest** — several OpenCode builds installable side by side and switchable.
- **`latest` resolution** — the installer can query GitHub and install the newest official
  release without this repository changing.
- **Verification everywhere** — SHA-256 on every download, `bash -n` on every script,
  `opencode --version` asserted after install, `docxa-opencode verify` for health checks.
- **Non-destructive** — existing launchers are backed up, older OpenCode builds are kept,
  configuration is never overwritten.
- **Honest offline story** — the v2.1.4 payload contains a glibc snapshot and works without
  network access; upstream builds need the package repositories.
- **Documented failure modes** — every claim in these docs was measured on a real device.

---

## Project architecture and technical details

```
install-opencode-termux.sh      installer: preflight → version → GLIBC → payload → install → verify
docxa-opencode                  package manager CLI: status / check / update / versions / rollback / verify
versions.tsv                    the version manifest (one row per installable OpenCode build)
VERSION                         the DOCXA package version
launcher/opencode.template      the launcher template, rendered per version
scripts/verify-install.sh       installation health checks
scripts/release.sh              maintainer: build + publish a DOCXA package release
scripts/test-update-system.sh   end-to-end tests for the update system (runs in a temp prefix)
docs/GLIBC.md                   the GLIBC analysis and the corrected procedure
docs/VERSIONS.md                adding an OpenCode version to the manifest
docs/UPDATES.md                 how updating works, in detail
docs/RELEASING.md               maintainer: release workflow and version policy
CHANGELOG.md                    package history
```

**On disk after an install**

```
$PREFIX/bin/opencode                      launcher (rendered from the template)
$PREFIX/bin/docxa-opencode                package manager CLI
$PREFIX/lib/opencode-<ver>/opencode       the OpenCode binary (official upstream build)
$PREFIX/glibc/                            the isolated glibc runtime (package-managed)
$PREFIX/etc/docxa-opencode/               the DOCXA package
    VERSION  versions.tsv  install-opencode-termux.sh  README.md  CHANGELOG.md
    launcher/opencode.template  scripts/*  docs/*
    state.json          what is installed, and which launcher is DOCXA-managed
    managed.sha256      hashes of the package files, so local edits are detected
    docxa-opencode.conf your configuration (never overwritten)
    backups/<ts>/       pre-update copies, newest three kept
    cache/              downloaded package tarballs
```

**The manifest.** `versions.tsv` is tab-separated:

| Column | Meaning |
|---|---|
| `version` | upstream version, no leading `v` |
| `channel` | short id (`stable-legacy`, `latest`) |
| `label` | description shown in the menu |
| `bin_subdir` | directory under `lib/` holding the binary |
| `port` | service port for that version's launcher |
| `kind` | `repo-release` (asset on this repo) or `upstream-release` (official `sst/opencode` asset) |
| `asset` | file name to download |
| `sha256` | expected hash (empty = verify against the release's `SHA256SUMS`) |
| `notes` | free text |

The first row is the installer's default.

**Update flow.** `docxa-opencode update` reads the repo's releases from the GitHub API, keeps
only `pkg-v*` tags, picks the highest, compares it with `state.json`, downloads that release's
tarball (resumable), verifies its SHA-256 against the release asset digest, stages and syntax
checks the payload, backs up every file it is about to replace, applies it, records new hashes
in `managed.sha256`, and re-verifies. Exit codes: `0` ok, `10` update available, `20` not
installed, `1` error, `2` network, `3` lock or verification failure.

---

## Compatibility and requirements

| | |
|---|---|
| Device | Android 7+ (API 24), aarch64 / ARM64 |
| Termux | installed from F-Droid or GitHub releases — **not** the Play Store build |
| Architecture | `uname -m` must report `aarch64`; armv7/i686 are not supported |
| Not supported | proot / PRoot-Distro, chroots, x86 emulation layers, non-Termux Android shells |
| Root | not required, and not recommended — install as the normal Termux user |
| Disk | ~460 MB extracted for the v2.1.4 payload (~226 MB installed), ~256 MB for v2.5.1; each version you keep adds its own binary |
| Network | needed to install (except from a local payload), and to check for updates |
| Dependencies | `curl` or `wget`, `tar`, `sha256sum`, `flock` (all present in a normal Termux) |

**Hermes Code compatibility.** Running Hermes / Hermes Agent in the same Termux is supported and
unaffected: Hermes is Termux-native (bionic) and has no glibc dependency, and it does not use
`$PREFIX/bin/opencode`. The launcher unsets `LD_PRELOAD` for the OpenCode process only, so
nothing about the surrounding shell changes. Both have been used side by side on the
maintainer's device.

---

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `E: Unable to locate package glibc` | `glibc` is not in `termux-main`; `glibc-repo` must be installed first | run the installer, or `pkg update && pkg install glibc-repo && pkg install glibc-runner` |
| `opencode: cannot execute: required file not found` | the glibc ELF was executed directly instead of through the loader | launch `opencode` (the launcher), not the binary under `lib/` |
| `.../glibc/lib/libc.so: invalid ELF header` | `LD_PRELOAD` (Termux's bionic preload) leaked into the glibc process | the launcher unsets it; if you invoke the loader by hand, use `env -u LD_PRELOAD` |
| `Server process exited with code 127` | the OpenCode service was started without the loader | start it via the launcher, or `opencode service restart` |
| `opencode: glibc loader not found at …` | the GLIBC stack is missing | `pkg update && pkg install glibc-repo && pkg install glibc-runner` |
| `opencode: command not found` | `$PREFIX/bin` missing from `PATH` | `echo $PATH`; re-source your shell profile |
| Installer exits non-zero: `GLIBC setup failed … --no-bundled-glibc` | a required package failed and the fallback was forbidden | fix the package problem, or drop `--no-bundled-glibc` |
| Summary prints `GLIBC: bundled` | packages were unavailable, so the payload's runtime was used | expected offline; move onto packages later with `pkg install glibc-repo glibc-runner` |
| `docxa-opencode: not found` | the DOCXA package was never installed | `bash install-opencode-termux.sh --cli-only` (OpenCode untouched) |
| `docxa-opencode update` says *already at …* | you are on the newest package release | `--force` to re-apply, `--version X.Y.Z` to pin, `--dry-run` to look first |
| `another docxa-opencode update is already running` | a lock is held (a previous run was killed) | wait, or remove `$PREFIX/etc/docxa-opencode/.lock` if you are sure nothing is running |
| Update reports a *sha256 mismatch* | interrupted or corrupted download | delete the file under `$PREFIX/etc/docxa-opencode/cache/` and re-run; checksum verification is the point, do not bypass it |
| Update stops with a network error (exit 2) | GitHub unreachable | retry, or use `--offline-tarball` |
| *a previous update was interrupted* | a run was killed mid-apply | re-run `docxa-opencode update`; `docxa-opencode rollback` restores the previous state |
| Wrong OpenCode version printed | you installed a different build | `opencode --version`; `--list`, then re-run with the `--version` you want |
| v2.5.1 fails to run, musl-looking errors | the `musl` upstream asset was used | only `opencode-linux-arm64.tar.gz` works on Termux — see [`docs/VERSIONS.md`](docs/VERSIONS.md) |
| Broken after running upstream's own `opencode upgrade` | its self-updater replaced the launcher and skipped the loader | re-run `install-opencode-termux.sh --version <ver>` |
| Service unresponsive | stale service process, or two builds sharing a port | `opencode service stop`, then re-run; keep the per-version ports |
| Android killed the service | Termux was swiped away or memory pressure hit | just run `opencode` again — the launcher restarts the service |

Audit before changing anything:

```bash
docxa-opencode status        # what is installed
docxa-opencode verify        # is it healthy
docxa-opencode update --dry-run
bash install-opencode-termux.sh --dry-run
```

---

## Maintainer and project information

DOCXA OpenCode Termux is maintained by **DOCXA** (`@docxa-dev`).

- Repository: <https://github.com/docxa-dev/opencode-termux>
- Releases: <https://github.com/docxa-dev/opencode-termux/releases>
- Issues: <https://github.com/docxa-dev/opencode-termux/issues>

**Releases.** Every DOCXA package version gets its own GitHub release, tagged `pkg-vX.Y.Z`, with
the package tarball and a `SHA256SUMS` asset. The release notes carry the DOCXA package version,
the compatible OpenCode versions, the release date, features, fixes, Termux compatibility
changes, and install/update instructions. Older releases and payload tags (`v2.1.4`, `v2.5.1`)
are kept — nothing is ever overwritten or deleted, so any published version stays installable
and rollback always works.

**How future updates reach users.** Cut a package release with
`scripts/release.sh <version> --bump` (see [`docs/RELEASING.md`](docs/RELEASING.md)); installed
users then run `docxa-opencode update` and get it, with backups, verification and rollback
included. OpenCode versions are added by appending a row to `versions.tsv` — no code change.

**Not affiliated with upstream.** OpenCode is developed by `sst/opencode`; this repository
packages its official builds for Termux. Attribution and licence notes are in
[`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md); this repository's own files are covered by
[`LICENSE`](LICENSE).

**Change history.** [`CHANGELOG.md`](CHANGELOG.md), one section per DOCXA package version.
