# Releasing a DOCXA package

Maintainer notes. Everything here is run from a checkout of
`docxa-dev/opencode-termux`.

## Two version numbers, never mixed up

| | Versioned by | Released as | Appears in |
|---|---|---|---|
| **DOCXA package** | us | tag `pkg-vX.Y.Z` + a GitHub release | `VERSION`, `PKG_VERSION` in the CLI, `CHANGELOG.md`, release notes |
| **OpenCode application** | upstream `sst/opencode` | tag `vX.Y.Z` on this repo only when we ship a payload | `versions.tsv`, the installer, the OpenCode release notes |

`pkg-v1.0.0` is "version 1.0.0 of our installer/updater/docs". `v2.5.1` is "the OpenCode
2.5.1 build we know how to install". A package release can ship without any OpenCode
change at all — that is the normal case.

Tag prefixes keep the two apart, and the updater only ever considers `pkg-v*`, so payload
tags can never be mistaken for package versions.

## Version bumping rules

- **Patch** (`1.0.1`) — documentation, messages, a fixed path, a bug in the installer.
- **Minor** (`1.1.0`) — a new command, a new flag, a new OpenCode version added to
  `versions.tsv`, a new compatibility fix.
- **Major** (`2.0.0`) — a changed on-disk layout, a changed config format, or anything a
  user must act on.

Never reuse or move a tag, and never delete or re-upload an old release. If a release is
wrong, cut the next patch version.

## Cutting a release

```bash
cd ~/projects/opencode-termux
$EDITOR CHANGELOG.md            # add a "## [1.1.0] — YYYY-MM-DD" section

scripts/release.sh 1.1.0 --bump --dry-run     # renders notes, builds nothing permanent
scripts/release.sh 1.1.0 --bump               # tag, push, publish
```

`--bump` writes the new version into `VERSION` and into the CLI's `PKG_VERSION`. Without it,
both must already say `1.1.0` or the script refuses to run.

The script:

1. refuses if the tag or the GitHub release already exists (no overwrites, ever);
2. builds `dist/docxa-opencode-<v>.tar.gz` from the package file list and writes
   `dist/SHA256SUMS`;
3. assembles release notes: the header table (package version, compatible OpenCode
   versions, release date, minimum Termux), the matching `CHANGELOG.md` section, then the
   install and update instructions;
4. commits release metadata, tags `pkg-v<v>`, pushes branch and tag, and creates the
   GitHub release with both assets;
5. reads the release back and prints the tag with its assets, to confirm it landed.

`--no-push` stops after tagging locally. `--dry-run` prints the notes and changes nothing.

## What a release contains

| Asset | Contents |
|---|---|
| `docxa-opencode-<v>.tar.gz` | `docxa-opencode` (CLI), `VERSION`, `versions.tsv`, `install-opencode-termux.sh`, `launcher/opencode.template`, `scripts/*`, `docs/*`, `CHANGELOG.md`, `README.md`, `LICENSE`, `THIRD-PARTY-NOTICES.md` |
| `SHA256SUMS` | checksum of the tarball |

No OpenCode binaries are attached. The installer fetches the official upstream builds named
in `versions.tsv`; the v2.1.4 payload lives on its own payload release.

## Adding a new OpenCode version to the package

1. Confirm the upstream asset works on Termux and record its hash — see
   [`VERSIONS.md`](VERSIONS.md).
2. Add a row to `versions.tsv` and, if it is the new recommended build, move the `latest`
   channel to that row (the first row is the installer's default).
3. Add a CHANGELOG section and cut a **minor** package release.

Users get it with `docxa-opencode update`, then
`docxa-opencode update-opencode` if they want the new OpenCode build, or `--with-opencode <version>`
if they want it applied as part of the package update.
Neither step rebuilds OpenCode: the binaries are the official upstream aarch64 builds, run
through Termux's glibc loader.

## Pre-release builds

Tag with a suffix (`pkg-v1.1.0-rc.1`) and mark the GitHub release as a pre-release. The
updater filters those out unless `ALLOW_PRERELEASE=true` is set in the environment, so a
release candidate can be published and tested without reaching normal users.

## Checking a release without a user's machine

```bash
scripts/release.sh 1.1.0 --dry-run                    # notes + asset plan
docxa-opencode update --dry-run                       # what an installed user would see
docxa-opencode update --offline-tarball dist/docxa-opencode-1.1.0.tar.gz \
                      --release-version 1.1.0 --prefix /tmp/sandbox
```
