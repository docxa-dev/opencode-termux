# DOCXA OpenCode Termux

**Native Termux (Android) packaging for OpenCode — maintained by [DOCXA](https://github.com/docxa-dev).**

This repository is the official DOCXA-maintained distribution of OpenCode for **native Termux** on
Android. It ships a verified, self-contained OpenCode installation and — critically — **correct
GLIBC setup instructions**, which the earlier backup shipped wrong.

| | |
|---|---|
| **Project** | DOCXA OpenCode Termux |
| **Maintainer** | DOCXA (`docxa-dev`) |
| **OpenCode versions** | **v2.1.4** (default, stable legacy) and **v2.5.1** (latest upstream) — see [`versions.tsv`](versions.tsv) |
| **Platform** | Termux on Android (aarch64), **native — not proot / not a Linux distro** |
| **Runtime requirement** | Termux GLIBC stack (see [GLIBC setup](#glibc-setup-corrected)) |
| **License** | MIT |

---

## What this is

OpenCode's official release is a **glibc/Bun ELF executable**. Android uses **bionic** as its libc,
so that binary cannot be executed directly on Termux: the kernel cannot honour its `PT_INTERP`
(`/lib/ld-linux-aarch64.so.1`), and a direct exec fails with:

```
cannot execute: required file not found
```

Termux solves this with a **glibc compatibility layer** (an alternative dynamic loader plus its own
library tree). This repository packages everything needed to run OpenCode v2.1.4 on native Termux
without compiling from source and without proot:

- the OpenCode **v2.1.4 binary** (glibc/Bun build),
- a **launcher** (`usr/bin/opencode`) that runs the binary through Termux's glibc loader and starts
  OpenCode's background service correctly,
- the **glibc runtime** captured at backup time,
- **correct, tested installation instructions** (the reason this repo exists — the original backup
  told users to run `pkg install glibc`, which fails).

## Android Bionic vs. GNU GLIBC

These are two different C libraries and they are not interchangeable:

| | Android **bionic** | GNU **GLIBC** |
|---|---|---|
| Ships with | Android itself (all Termux binaries) | Termux's `glibc` package |
| Install prefix | `$PREFIX` (e.g. `/data/data/com.termux/files/usr`) | `$PREFIX/glibc` |
| Dynamic loader | `$PREFIX/lib/ld-android.so` / bionic linker | `$PREFIX/glibc/bin/ld.so`, `$PREFIX/glibc/lib/ld-linux-aarch64.so.1` |
| Who uses it | coreutils, bash, python, git, **Hermes Agent**, … | the glibc-built OpenCode binary, `*-glibc` packages |

A bionic binary will not run under the glibc loader, and a glibc binary will not run under bionic.
That is the whole reason a loader is needed here — **not** a missing package, and **not** a reason to
use proot.

### How to tell the two apart (measured on the maintainer's device)

The ELF interpreter line is the definitive test:

```bash
readelf -l <file> | grep -i 'Requesting program interpreter'
```

| Binary | Interpreter | Kind |
|---|---|---|
| `$PREFIX/bin/bash` | `/system/bin/linker64` | **bionic** — native Termux/Android |
| `$PREFIX/lib/opencode-214/opencode` (this repo) | `/lib/ld-linux-aarch64.so.1` | **glibc** — needs the loader |
| `$PREFIX/lib/hermes-agent/bin/hermes` | *(shell script)* | bionic/Termux-native ecosystem |

And the two C libraries coexist on disk without either being replaced:

```
/system/lib64/libc.so                      46 B   Android bionic libc (untouched)
$PREFIX/glibc/lib/libc.so.6          2,368,240 B   glibc, inside its own isolated tree
```

Nothing in this repository replaces, patches or shadows Android's bionic libc.

## When GLIBC is required — and when it is not

**GLIBC is required** when you run:

- the OpenCode binary from this repo (it is a glibc/Bun build), or
- any `*-glibc` package (`curl-glibc`, `bash-glibc`, `patchelf-glibc`, …), or
- any other upstream Linux binary linked against glibc.

**GLIBC is not required** for:

- normal Termux packages (`pkg install git`, `python`, `nodejs`, `nodejs-lts`, …),
- Termux-native Node.js / Bun builds that target Android,
- **Hermes Agent / "Hermes Code"** — it is a Termux-native (bionic) installation and does **not**
  depend on the glibc stack. Installing or updating the glibc layer does not affect it.

## GLIBC setup (corrected)

> **The original instructions in `opencode-termux.zip` said `pkg install glibc`.**
> **That command fails on a clean Termux** — verified on this device:
>
> ```
> $ apt-get --simulate ... install glibc        # termux-main enabled only
> E: Unable to locate package glibc
> $ apt-get --simulate ... install glibc-repo   # termux-main enabled only
> Inst glibc-repo (1.0 ...)
> ```
>
> `glibc` and `glibc-runner` live in the **separate Termux GLIBC repository**
> (`packages-cf.termux.dev/apt/termux-glibc`). That repository is *not* enabled by default; the only
> package in the default `termux-main` repo is `glibc-repo`, whose job is to enable it.

### Correct procedure (verified working on this device)

```bash
pkg update
pkg install glibc-repo      # enables the Termux GLIBC repo; its post-install script runs `apt update`
pkg install glibc-runner    # pulls in `glibc` + the loader as dependencies
```

That is the documented upstream procedure, and it is what this device actually runs:

```
glibc-repo     1.0      (from termux-main)
glibc-runner   2.0-3    (from termux-glibc)
glibc          2.44     (from termux-glibc, dependency of glibc-runner)
loader: $PREFIX/glibc/bin/ld.so
```

### Is it automated? Yes.

`install-opencode-termux.sh` performs that three-command sequence itself. **On a normal native Termux
install you do not need to run any GLIBC command by hand first.** The manual commands below are an
offline fallback, not a prerequisite. Full detail, verification commands and troubleshooting:
[`docs/GLIBC.md`](docs/GLIBC.md).

**Do not add the glibc repository by hand** — `glibc-repo` is the supported way; a hand-written
`sources.list` entry skips the `apt update` and leaves apt with a stale package index.

## Installation

### Do I have to install GLIBC manually first?

**No.** On a native Termux installation, running `bash install-opencode-termux.sh` is sufficient. The
installer installs `glibc-repo` and `glibc-runner` itself, verifies the loader, and only then installs
OpenCode. You do **not** need to run `pkg update`, `pkg install glibc-repo` or
`pkg install glibc-runner` beforehand.

Manual GLIBC installation is needed only when:

- the device is **offline** and the payload must supply the runtime (`--bundled-glibc`), or
- you install to a **custom prefix** (`--prefix DIR`), or
- you deliberately want the packages managed by hand, or
- an administrator/policy forbids the installer from touching the package manager.

Want to know the state of your system before changing anything?

```bash
bash install-opencode-termux.sh --dry-run     # audits only; installs and modifies nothing
```

### Method A — automatic (recommended)

```bash
git clone https://github.com/docxa-dev/opencode-termux.git
cd opencode-termux
bash install-opencode-termux.sh          # asks which version to install
```

### Which version do I get?

The installer offers every version listed in [`versions.tsv`](versions.tsv):

```
  1) v2.1.4 — Stable Legacy Build (v2.1.4) [default]
  2) v2.5.1 — Latest upstream build (v2.5.1)
  3) latest — auto-detect the newest official release now
```

- **v2.1.4 — Stable Legacy Build.** The original packaged build, with its bundled glibc snapshot. It is
  the default and it is kept working; nothing about it changes.
- **v2.5.1 — Latest upstream build.** The current official OpenCode release, installed from
  `sst/opencode`'s own aarch64 asset and run through Termux's glibc loader.
- **latest** asks the GitHub API for the newest official release at install time, so new releases work
  without this repository being updated.

Non-interactive / scripted use:

```bash
bash install-opencode-termux.sh --list                    # show the versions on offer
bash install-opencode-termux.sh --version 2.1.4           # stable legacy
bash install-opencode-termux.sh --version 2.5.1           # latest upstream
bash install-opencode-termux.sh --version latest          # resolve upstream, then install
bash install-opencode-termux.sh --dry-run --version latest # audit only, install nothing
```

Switching versions later is another `--version` run: it replaces `$PREFIX/bin/opencode` and adds the
new binary directory, **leaving previously installed versions in place**. Adding a future version is a
one-line manifest change — see [`docs/VERSIONS.md`](docs/VERSIONS.md).

What the installer does automatically, in order:

1. checks it is on **native Termux** (aarch64, not proot, `pkg`+`dpkg` present, not run as root);
2. resolves the version — menu, `--version`, or the GitHub API for `latest` — and verifies upstream
   downloads against their SHA-256;
3. runs **`pkg update`** (bounded retry; a mirror failure is reported and it continues on the existing index);
4. checks whether **`glibc-repo` is available** in the index and refreshes once more if not;
5. installs **`glibc-repo`** — unless already installed, in which case it is skipped;
6. completes the **repository index update** the GLIBC repo needs (checks `glibc` is resolvable);
7. installs **`glibc-runner`** — unless already installed (`glibc` arrives as its dependency);
8. **verifies** the `glibc` package, the loader `$PREFIX/glibc/bin/ld.so` and the `glibc-runner` command;
9. **backs up** an existing `$PREFIX/bin/opencode` before replacing it;
10. downloads/verifies the payload, renders the launcher for that version, and installs the binary to
    `$PREFIX/lib/opencode-<ver>/`;
11. runs `opencode --version` and asserts it reports the version it installed, then summarises the
    result and lists the versions you now have.

If a required dependency cannot be installed, the installer says so explicitly. It then either uses
the glibc runtime bundled in the payload (clearly announced, `GLIBC: bundled`) or, with
`--no-bundled-glibc`, stops with a non-zero exit code. It never continues silently past a failed
dependency, and it never writes over system libraries or needs root.

Flags: `--version SPEC`, `--list`, `--dry-run`, `--prefix DIR`, `--tarball PATH`, `--bundled-glibc`,
`--no-bundled-glibc`, `--skip-glibc`, `--force`, `--no-verify`.

### Method B — manual GLIBC setup, then the installer

Only needed in the cases listed above. This is the same work the installer automates:

```bash
pkg update
pkg install glibc-repo      # enables the Termux GLIBC repo; its postinst runs apt update
pkg install glibc-runner    # pulls in `glibc` + the loader as dependencies

# then either run the installer knowing GLIBC is ready…
bash install-opencode-termux.sh --skip-glibc

# …or install the payload by hand
tar -xzf opencode-termux-backup-*.tar.gz -C "$PREFIX"
opencode --version          # expect: opencode v2.1.4
```

The payload installs to:

```
$PREFIX/bin/opencode                 launcher (bash)
$PREFIX/lib/opencode-214/opencode    OpenCode v2.1.4 binary (glibc/Bun)
```

The GLIBC runtime is **not** copied over your system's when the repo packages are installed —
`glibc-runner` owns `$PREFIX/glibc`. If the loader is missing and the packages cannot be installed
(offline device, or a custom `--prefix`), the installer falls back to the **glibc runtime bundled in
the payload** — the original backup's behaviour — preserving it as `--bundled-glibc`. The payload's
copy is never written over a package-managed `$PREFIX/glibc` unless you ask for it.

## Dependencies

| Dependency | Needed for | Provided by |
|---|---|---|
| Termux on Android, **aarch64**, native (no proot) | the whole package | you |
| `bash` | launcher + installer | Termux (bionic) |
| `tar`, `gzip` | payload extraction | Termux (bionic) |
| `curl` **or** `wget` | downloading the release asset (skipped when the tarball is local) | Termux (bionic) |
| `glibc` runtime (`$PREFIX/glibc/bin/ld.so`) | running the OpenCode binary | `pkg install glibc-repo && pkg install glibc-runner`, or the bundled copy in the payload |
| Android Bionic libc | *not* a dependency — it is the host libc and is left untouched | Android |

Nothing here requires proot, a second Linux distribution, or a replacement of Android's libc.

## How to launch OpenCode

```bash
opencode                 # start the TUI
opencode --version       # print version
opencode service status  # service state
opencode service stop    # stop the background service
```

The launcher handles two Termux-specific details so you don't have to:

- it `unset LD_PRELOAD` (Termux's `libtermux-exec-ld-preload.so` makes the glibc loader abort with
  `libc.so: invalid ELF header`), and
- it starts OpenCode's background service **before** the client runs. OpenCode v2 starts its service
  by re-executing `process.execPath`; under `ld.so` that is the loader itself, so a naive launch dies
  with `Server process exited with code 127`. The launcher starts the service explicitly instead.

Config lives in `~/.config/opencode/` and is created on first run.

## Hermes Code compatibility

OpenCode v2.1.4 runs correctly **alongside a Hermes Agent ("Hermes Code") installation**:

- Hermes Agent is a **Termux-native / bionic** install under
  `$PREFIX/lib/hermes-agent/`; this project never replaces, patches or shadows those files. The
  glibc layer lives in `$PREFIX/glibc/` and is only reachable through the loader, so it cannot
  hijack bionic binaries.
- Verified on this device: Hermes Agent reports its version normally and OpenCode reports
  `opencode v2.1.4` **in the same shell session**, with no `LD_PRELOAD` or `PATH` leakage between
  them (the launcher unsets `LD_PRELOAD` instead of exporting it).

## Known limitations

1. **Version support.** v2.1.4 is the default and is kept working; v2.5.1 (and `latest`) are installed
   from the official `sst/opencode` arm64 asset, so that path needs network access and tracks upstream.
   The `musl` asset upstream publishes is **not** usable on Termux — it still needs
   `/lib/ld-musl-aarch64.so.1` and `libstdc++.so.6`, which Termux does not provide (see
   [`docs/VERSIONS.md`](docs/VERSIONS.md)).
2. **aarch64 only.** All offered builds are ARM64. armv7/i686 Termux is not supported.
3. **glibc builds are not Termux-tracked packages.** `$PREFIX/glibc` is a moving target maintained
   by the Termux GLIBC project; a future glibc bump could require re-testing these builds.
4. **Use this installer to upgrade, not `opencode upgrade`.** Upstream's self-updater writes its own
   binary and knows nothing about this repository's launcher or the glibc loader, which can leave
   `opencode` unrunnable. Re-run `install-opencode-termux.sh --version latest` instead.
5. **One service per port.** Each version's launcher uses its own port (v2.1.4 → 43197,
   v2.5.1 → 43198, unlisted versions → 43198). Don't run two services on the same port; `OPENCODE_PORT`
   overrides at runtime.
6. **Disk per version.** Each installed version keeps its own binary (~226 MB for v2.1.4, ~256 MB for
   v2.5.1), and the v2.1.4 payload is ~236 MB compressed (~460 MB extracted). Older versions are kept
   when you switch, so remove `$PREFIX/lib/opencode-*` directories you no longer want.
7. **Android may kill the background service** when Termux is swiped away or the device is under
   memory pressure; re-run `opencode`, the launcher restarts it.
8. Not tested on emulators, x86 translation layers, or non-Termux Android shells.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `E: Unable to locate package glibc` / `glibc-runner` | GLIBC repo not enabled | let the installer do it (`pkg install glibc-repo && pkg update`, then retry) |
| `cannot execute: required file not found` | binary run without the glibc loader (`PT_INTERP` missing) | run `opencode` (the launcher), not the raw binary |
| `libc.so: invalid ELF header` | `LD_PRELOAD` (termux-exec) leaked into a glibc process | `unset LD_PRELOAD` before invoking the loader |
| `Server process exited with code 127` | OpenCode's service re-exec resolved to `ld.so` | use the launcher, which pre-starts the service |
| `pkg update failed (network or mirror problem)` | mirror unreachable | installer warns and continues on the existing index; if the index is stale: `termux-change-repo` then `pkg update` |
| `glibc-repo is not available from any enabled repository` | GLIBC repo unreachable / index stale | `pkg update` and retry; or accept the bundled runtime (which the installer announces) |
| Installer exits non-zero: `GLIBC setup failed … --no-bundled-glibc` | a required dependency failed and the fallback was forbidden | fix the package problem, or drop `--no-bundled-glibc` |
| Summary prints `GLIBC: bundled` | packages unavailable, so the payload's runtime was used | expected offline; later `pkg install glibc-repo glibc-runner` to move onto packages |
| glibc detected but loader/`libc.so.6` missing (interrupted install) | previous install was interrupted | re-run the installer — it detects the broken state and repairs it via packages or the bundled runtime |
| Wrong version printed | you installed a different version, or an older launcher is in place | `opencode --version`; `--list`, then re-run with the `--version` you want |
| `--version X` rejected as "neither a known version nor a version number" | typo, or you want an unlisted version | use a `x.y.z` number, a version from `--list`, or `latest` |
| `download failed for vX — does that release exist?` | wrong version, or upstream has no arm64 asset for it | check the release on `sst/opencode`; `--version latest` shows what exists |
| `sha256 mismatch` | interrupted/corrupted download, or a manifest hash that is out of date | delete the cached file under `~/.cache/opencode-termux` and retry; update `versions.tsv` if upstream changed the asset |
| v2.5.1 "cannot execute" or musl-looking errors | you pointed the installer at the `musl` asset | only `opencode-linux-arm64.tar.gz` is supported — see `docs/VERSIONS.md` |
| `opencode` broke after `opencode upgrade` | upstream's self-updater replaced the Termux launcher | re-run `install-opencode-termux.sh --version latest` |
| `opencode: command not found` | not installed / `$PREFIX/bin` not in `PATH` | re-run the installer; check `echo $PATH` |
| Service unresponsive | stale service process, or two versions sharing a port | `opencode service stop`, then re-run; keep the per-version ports |

Not sure what state your GLIBC is in? Audit before changing anything:

```bash
bash install-opencode-termux.sh --dry-run
```

Diagnostics:

```bash
bash scripts/verify-install.sh
```

## How future updates will be maintained

This repository is maintained by DOCXA and updated in future sessions:

- **Versioning:** git tags + GitHub Releases per upstream OpenCode version. The payload is attached
  to the release as a tarball asset (GitHub's 100 MB per-file git limit makes a Release asset the
  correct home for a 236 MB payload).
- **Changelog:** every release gets a `CHANGELOG.md` entry describing the OpenCode version, the glibc
  versions it was verified against, and any launcher changes.
- **Update procedure:** a new release is produced from a fresh device backup of the newer OpenCode
  version, `install-opencode-termux.sh` is re-pointed at it, and the install is re-verified with
  `scripts/verify-install.sh` on native Termux.
- **Backward compatibility:** the launcher and installer keep the same command surface
  (`opencode`, `opencode service …`) so upgrades do not change how you use it.
- **Integrity:** every release publishes `SHA256SUMS` for the payload.

## Credits

- OpenCode — upstream project.
- Termux GLIBC project (`glibc-repo`, `glibc`, `glibc-runner`) — the compatibility layer this
  packaging depends on.
- Packaging, testing and maintenance — **DOCXA**.

MIT licensed — see [`LICENSE`](LICENSE). Upstream components redistributed in the payload are covered
by their own licenses — see [`THIRD-PARTY-NOTICES.md`](THIRD-PARTY-NOTICES.md).
