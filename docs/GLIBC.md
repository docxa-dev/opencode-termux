# GLIBC setup for OpenCode on Termux — corrected procedure

This document is the reference for the GLIBC problem that the original
`opencode-termux.zip` README got wrong. It was written from measurements taken on the maintainer's
Termux device, not from assumptions.

## 1. The exact defect in the original instructions

The original `opencode-termux/README.md` (preserved verbatim in
[`ORIGINAL-README.md`](ORIGINAL-README.md)) told users:

```
## Requirements
- `glibc` package: `pkg install glibc`
```

**Why that fails.** `glibc` is not a package in the default Termux repository. Termux keeps glibc
builds in a *separate* repository, `packages-cf.termux.dev/apt/termux-glibc`. That repository is not
enabled on a stock Termux, so apt has no index entry for `glibc` and the command aborts.

Measured on this device with **only `termux-main` enabled** (fresh-box simulation, real package
indexes):

```
$ apt-get --simulate ... install glibc
E: Unable to locate package glibc

$ apt-get --simulate ... install glibc-runner
E: Unable to locate package glibc-runner

$ apt-get --simulate ... install glibc-repo
0 upgraded, 1 newly installed, 0 to remove and 0 not upgraded.
Inst glibc-repo (1.0 mirrors.nguyenhoang.cloud [all])
```

`glibc-repo` is the **only** glibc-related package present in `termux-main`, and that is by design:
its job is to enable the glibc repository for you.

Confirmed against the live index files:

```
$ grep -l '^Package: glibc$' $PREFIX/var/lib/apt/lists/*_Packages
.../packages-cf.termux.dev_apt_termux-glibc_dists_glibc_stable_binary-aarch64_Packages
```

`glibc` appears **only** in the termux-glibc index — never in the `termux-main` index.

## 2. The corrected procedure

```bash
pkg update
pkg install glibc-repo
pkg install glibc-runner
```

**This sequence is what `install-opencode-termux.sh` performs automatically** on a native Termux
prefix — you do not have to run it by hand. `bash install-opencode-termux.sh --dry-run` reports the
current state without changing anything. The steps below are what the installer does under the hood
(and what to do manually if you install to a custom prefix or are offline).

Step by step, and why:

1. **`pkg install glibc-repo`** — available in `termux-main`. It installs
   `$PREFIX/etc/apt/sources.list.d/glibc.list`:

   ```
   deb https://packages-cf.termux.dev/apt/termux-glibc/ glibc stable
   ```

   and its post-install script runs `apt update` for you (`glibc-repo.postinst`). After this step
   `glibc` and `glibc-runner` become resolvable — this is the step that was missing.

2. **`pkg install glibc-runner`** — pulls the whole stack as dependencies:

   ```
   Depends: glibc, termux-exec-glibc, bash-glibc, bash, patchelf-glibc, binutils-glibc, strace-glibc
   ```

   So you do **not** need to `pkg install glibc` separately; installing `glibc-runner` brings it in.
   (`pkg install glibc` also works *after* step 1 — but the runner is what makes the stack usable.)

### Versions this was verified against

| Package | Version | Repository |
|---|---|---|
| `glibc-repo` | 1.0 | termux-main |
| `glibc` | 2.44 | termux-glibc |
| `glibc-runner` | 2.0-3 | termux-glibc |

### Do not add the repository by hand

Writing `sources.list.d/glibc.list` yourself skips `apt update` and leaves a stale index, which
produces exactly the "package not found" confusion this document exists to remove. `glibc-repo` is
the supported path.

## 3. A note on the two packages people confuse

Both `glibc-repo` and `glibc-runner` are real and both are needed — they do different jobs. If you
were previously told that "`glibc-repo` / `glibc-runner` is the broken approach", that is not what
the evidence shows: the correct sequence is `glibc-repo` **first** (it is the bootstrap), then
`glibc-runner`. What genuinely fails is `pkg install glibc` on its own, with no repo enabled.

## 4. How OpenCode uses the GLIBC stack

The glibc runtime is **isolated**: everything lives under `$PREFIX/glibc`, and nothing on the host is
replaced. Android's bionic libc (`/system/lib64/libc.so`) and the glibc libc
(`$PREFIX/glibc/lib/libc.so.6`) coexist; a process only sees glibc if it was started through the glibc
loader. No proot and no second Linux distribution are involved.

```
$PREFIX/glibc/bin/ld.so                 glibc dynamic loader
$PREFIX/glibc/lib/                      glibc libraries
$PREFIX/glibc/lib/ld-linux-aarch64.so.1 interpreter referenced by the OpenCode binary
```

The OpenCode release is linked against glibc, so it must be run **through** that loader:

```bash
LD_PRELOAD= $PREFIX/glibc/bin/ld.so --library-path $PREFIX/glibc/lib <opencode-binary> "$@"
```

The `opencode` launcher in this repository does this for you. Two traps if you invoke the loader by
hand:

- **`LD_PRELOAD` must be empty.** Termux exports
  `LD_PRELOAD=$PREFIX/lib/libtermux-exec-ld-preload.so`, which is a *bionic* preload. Injected into a
  glibc process it aborts with
  `error while loading shared libraries: .../glibc/lib/libc.so: invalid ELF header`
  (`libc.so` in that directory is a linker script, not an ELF object).
- **OpenCode v2 re-execs itself to start its service.** Under a loader `process.execPath` is `ld.so`,
  so a naive launch exits with `Server process exited with code 127`. The launcher pre-starts the
  service instead.

## 5. Optional: the `glibc-runner` helper

`glibc-runner` can also launch glibc binaries and can even patch them in place:

```bash
glibc-runner ./some-glibc-binary            # run a binary under the glibc loader
glibc-runner --configure ./binary           # patchelf RPATH + interpreter into the binary
glibc-runner --info                         # show the glibc-runner environment
```

It is **not** required for this project — the launcher above is deliberately dependency-light and does
not mutate the OpenCode binary (no `patchelf`), so the shipped payload stays byte-identical to the
backup. Use `glibc-runner` only as a diagnostic.

## 6. Verifying your GLIBC setup

```bash
pkg list-installed | grep -E '^(glibc|glibc-repo|glibc-runner) '
apt-cache policy glibc glibc-repo glibc-runner
ls -l $PREFIX/glibc/bin/ld.so
LD_PRELOAD= $PREFIX/glibc/bin/ld.so --library-path $PREFIX/glibc/lib --list ./opencode 2>/dev/null | head
```

`bash scripts/verify-install.sh` runs the checks relevant to this repository.
`bash install-opencode-termux.sh --dry-run` runs the installer's own environment + GLIBC audit and
changes nothing — the quickest way to see whether the three packages and the loader are in place.

## 7. When you do not need any of this

- Termux-native packages (`git`, `python`, `nodejs`, `bun` from Termux, …) are bionic builds — no
  glibc involvement.
- **Hermes Agent / "Hermes Code"** is a Termux-native (bionic) install; it does not use
  `$PREFIX/glibc` and is unaffected by installing or upgrading the glibc stack.
- If you only ever run Termux packages, you can skip the glibc stack entirely.
