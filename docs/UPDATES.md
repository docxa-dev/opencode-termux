# Updating DOCXA OpenCode Termux

The DOCXA package updates itself through GitHub releases. It is separate from, and never
interferes with, OpenCode's own updater: what gets updated is the installer, the Termux
compatibility layer, the version manifest and the documentation.

```
docxa-opencode update
```

That is the whole thing. No reinstall, no re-download of OpenCode, no touching your
configuration.

## Commands

| Command | What it does |
|---|---|
| `docxa-opencode update` | update the DOCXA package to the latest release |
| `docxa-opencode update --check` | report whether an update exists; change nothing |
| `docxa-opencode check` | same as above, on its own |
| `docxa-opencode status` | package version, OpenCode version, launcher, GLIBC state |
| `docxa-opencode versions` | OpenCode versions you can install, plus package releases |
| `docxa-opencode verify` | check the installation is healthy |
| `docxa-opencode rollback` | undo the previous update from its backup |

Useful flags:

```
--dry-run            show exactly what would change, then stop
--version X.Y.Z      update to (or re-apply) a specific package version
--keep-local         never replace files you have edited
--with-opencode S    afterwards, also install OpenCode version S   (explicit opt-in)
--offline-tarball P  apply a package tarball you already have, no network
--quiet              warnings and errors only
```

## How it works

1. **Discover** — reads the releases of `docxa-dev/opencode-termux` from the GitHub API and
   picks the highest `pkg-vX.Y.Z` tag. Tags that are not package releases (the payload tags
   `v2.1.4` / `v2.5.1`) are ignored. If the API is unreachable, the `VERSION` file on `main`
   is used as a fallback and the source is reported either way.
2. **Compare** — your installed package version (`.../etc/docxa-opencode/state.json`, or the
   `VERSION` file) is compared with the newest one. Equal means there is nothing to do.
3. **Download and verify** — the release asset is fetched into
   `.../etc/docxa-opencode/cache/` (resumable) and its SHA-256 is checked against the release's
   published asset digest, or against the release's `SHA256SUMS` asset.
4. **Stage** — extracted to a temporary directory and validated: the payload version, the
   presence of the CLI, and a `bash -n` syntax check on every script.
5. **Back up** — every file about to be replaced is copied to
   `.../etc/docxa-opencode/backups/<timestamp>/` together with the previous
   `managed.sha256` and `state.json`, so the step is reversible.
6. **Apply** — package files are written under `.../etc/docxa-opencode/`, and the CLI is
   installed to `$PREFIX/bin/docxa-opencode` atomically (`mv` of a fully-written temporary file).
7. **Record** — `state.json`, `VERSION` and `managed.sha256` are updated. Hashes of the
   installed files are recorded so a later update can tell "stock file" from "file you edited".
8. **Verify** — the new `VERSION`, the CLI's own reported version, and the OpenCode install
   (launcher plus binary) are checked, and the result is printed.

The last three backup sets are kept; older ones are pruned.

## What is updated, and what is not

Updated (the package's own files, all under `$PREFIX/etc/docxa-opencode/`):

```
VERSION  versions.tsv  CHANGELOG.md  README.md  install-opencode-termux.sh
launcher/opencode.template  scripts/verify-install.sh  scripts/release.sh  docs/*.md
$PREFIX/bin/docxa-opencode
```

Never touched:

- `$PREFIX/lib/opencode-*/` — the OpenCode binaries. The updater does not rebuild or replace them.
- `$PREFIX/bin/opencode` — the launcher. It is only re-rendered with `--relaunch`, and only
  when DOCXA installed it and it has not been modified since.
- `$PREFIX/etc/docxa-opencode/docxa-opencode.conf` — your configuration.
- `~/.config/opencode`, `~/.local/share/opencode`, credentials, API keys, sessions, projects.
- The GLIBC packages, and every file outside the paths listed above.

## Your changes are preserved

The updater remembers the SHA-256 of every file it installs. Before replacing a file it
compares the file on disk with that recorded hash:

- **unchanged** → replaced silently (it is our file).
- **you edited it** → your copy is saved to `backups/<timestamp>/files/…` *and* the new
  version is installed, with a warning naming the file.
- **you edited it and passed `--keep-local`** → your copy is kept and the update skips that
  file.
- **the file is new** → added, nothing to back up.

Configuration files are never written to once they exist.

## Interrupted updates and failures

- A `.lock` file (via `flock`) stops two updates from running at once; a stale lock is
  reported with the pid that held it.
- Before writing anything, `state.json` is marked `"update_in_progress": "<version>"`. If a
  run is killed halfway (network drop, Android killing Termux, power loss), the next
  `docxa-opencode verify` reports it and re-running `docxa-opencode update` finishes the job.
- A failed download or bad checksum aborts before anything is written; the cached file is
  kept so the retry can resume.
- `docxa-opencode rollback` restores the files, the manifest and the state from the most
  recent backup set.
- A verification failure after applying exits non-zero (code 3) and tells you to roll back.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | up to date, or the update succeeded |
| 10 | an update is available (`check`) |
| 20 | no DOCXA package metadata found — install, or adopt with `update` |
| 1 | usage error or a failed update |
| 2 | network error (GitHub unreachable) |
| 3 | lock held by another update, or a post-update verification failure |

Scripting example:

```bash
docxa-opencode update --check --quiet && echo "already current" || case $? in
    10) docxa-opencode update ;;
    *)  echo "could not check for updates" ;;
esac
```

## Offline and pinned updates

```bash
# apply a package tarball you downloaded elsewhere
docxa-opencode update --offline-tarball ~/docxa-opencode-1.1.0.tar.gz \
                      --release-version 1.1.0 --sha256 <hash>

# pin a specific package version from GitHub
docxa-opencode update --version 1.0.0

# look without touching
docxa-opencode update --dry-run
```

## Mixed installations (no package metadata)

If OpenCode was installed before the package manager existed, there is no `state.json`.
`docxa-opencode status` reports this, and `docxa-opencode update` adopts the installation:
it installs the package files and records the facts it can observe, marking the launcher as
*not DOCXA-managed*. It will not replace that launcher, and it will not touch the OpenCode
binary. Use `--relaunch` later if you want the launcher regenerated from the template.
