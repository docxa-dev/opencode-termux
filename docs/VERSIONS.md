# Adding or updating a version

The installer has no version-specific code. Every version it offers comes from
[`versions.tsv`](../versions.tsv), so adding a release is a one-line change (or no change at all).

## Choose your approach

| Approach | What you do | Good for |
|---|---|---|
| **Nothing** | run `--version latest` | the newest upstream release, resolved at install time |
| **Manifest row** | add a row to `versions.tsv` | pinning a known-good version, custom ports, offline-friendly payloads |
| **No manifest, explicit** | run `--version 2.6.0` | testing an upstream release before listing it |

## Manifest format

`versions.tsv` is tab-separated; lines starting with `#` are ignored, and the first
non-comment line must be the header.

| Column | Meaning |
|---|---|
| `version` | upstream version, no leading `v` (`2.5.1`) |
| `channel` | short id shown in the menu (`stable-legacy`, `latest`) |
| `label` | human description shown in the menu |
| `bin_subdir` | directory under `lib/` that holds the binary (`opencode-251`) |
| `port` | service port used by that version's launcher (must be unique per version) |
| `kind` | `repo-release` (asset on this repo's release) or `upstream-release` (official sst/opencode asset) |
| `asset` | asset file name to download |
| `sha256` | expected SHA-256 of the asset; empty means "verify against the release's own `SHA256SUMS`" |
| `notes` | short free text |

The **first** row is the default used when the installer runs non-interactively.

### Row for an official upstream release

```tsv
2.6.0	latest	Latest upstream build (v2.6.0)	opencode-260	43198	upstream-release	opencode-linux-arm64.tar.gz	<sha256 of the tar.gz>	Official aarch64 glibc build
```

Take the hash from the release's `SHA256SUMS`:

```bash
gh release download v2.6.0 -R sst/opencode -p SHA256SUMS
grep 'linux-arm64.tar.gz' SHA256SUMS     # NOT linux-arm64-musl
```

### Row for a payload hosted on this repository

```tsv
2.1.4	stable-legacy	Stable Legacy Build (v2.1.4)	opencode-214	43197	repo-release	opencode-termux-backup-20261102-152451.tar.gz	<sha256>	Original packaged build
```

## Which upstream asset to use — and why not musl

| Asset | Verdict |
|---|---|
| `opencode-linux-arm64.tar.gz` | **use this.** glibc build; needs only `libc.so.6`, `libm`, `libpthread`, `libdl` and max symbol `GLIBC_2.17`, all satisfied by Termux's glibc 2.44. Runs through `$PREFIX/glibc/bin/ld.so`. |
| `opencode-linux-arm64-musl.tar.gz` | **not usable as-is.** Despite the name it is *not* static: it needs `/lib/ld-musl-aarch64.so.1` **and** `libstdc++.so.6`. Termux ships neither a musl loader nor a musl-linked libstdc++, and a bionic `libstdc++` cannot satisfy a musl binary. Supporting it would require building a musl toolchain environment. |

Verify before listing a version:

```bash
tar -xzf opencode-linux-arm64.tar.gz
readelf -d opencode | grep NEEDED          # expect libc.so.6, ld-linux-aarch64, libpthread, libdl, libm
readelf -V opencode | grep -o 'GLIBC_2\.[0-9]*' | sort -uV | tail -1   # must be <= the local glibc
```

## What the installer does with a row

1. resolves the version (menu, `--version`, or GitHub API for `latest`);
2. ensures the GLIBC stack (unchanged logic — see [`GLIBC.md`](GLIBC.md));
3. downloads the asset (cached under `~/.cache/opencode-termux`), verifying `sha256`;
4. extracts the `opencode` binary and installs it to `$PREFIX/lib/<bin_subdir>/opencode`;
5. renders [`launcher/opencode.template`](../launcher/opencode.template) into
   `$PREFIX/bin/opencode`, substituting `<bin_subdir>`, `<port>` and the version;
6. runs the binary and asserts it reports the expected version.

Installing a different version later only replaces `$PREFIX/bin/opencode` and adds a new binary
directory — **previously installed versions are left in place**, so switching back is just another
`--version` run.

## Ports

Each version's launcher pre-starts its own service on the port from the manifest. Keep them unique if
you intend to keep two versions installed and running; `OPENCODE_PORT` overrides at runtime.