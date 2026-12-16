#!/usr/bin/env bash
# DOCXA OpenCode Termux — package release builder
# ---------------------------------------------------------------------------
# Publishes a DOCXA *package* release (tag pkg-vX.Y.Z) to GitHub:
#
#   scripts/release.sh 1.0.0 [--notes-file F] [--bump] [--dry-run] [--no-push]
#
# The package version is independent of the OpenCode version: this publishes the
# installer, the Termux compatibility layer, the version manifest and the docs.
# OpenCode itself is never rebuilt here.
#
# What it does
#   1. checks VERSION, docxa-opencode's PKG_VERSION and the CHANGELOG agree
#   2. builds dist/docxa-opencode-<v>.tar.gz from the package file list
#   3. writes dist/SHA256SUMS
#   4. assembles release notes (header + CHANGELOG section + install/update help)
#   5. tags pkg-v<v>, pushes, and creates the GitHub release with both assets
#
# Old releases are never touched: a version that already has a tag or release
# stops the script instead of being overwritten.
# ---------------------------------------------------------------------------
set -euo pipefail

SLUG="docxa-dev/opencode-termux"
TAG_PREFIX="pkg-v"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

msg()  { printf '%s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
step() { printf '  · %s\n' "$*"; }
die()  { printf 'Error: %s\n' "$*" >&2; exit 1; }

VER=""; NOTES_FILE=""; BUMP=false; DRY_RUN=false; PUSH=true
while [ $# -gt 0 ]; do
    case "$1" in
        --notes-file) NOTES_FILE="${2:?--notes-file needs a path}"; shift 2 ;;
        --bump)       BUMP=true; shift ;;
        --dry-run)    DRY_RUN=true; shift ;;
        --no-push)    PUSH=false; shift ;;
        -h|--help)    sed -n '/^# DOCXA/,/^# ----/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*)           die "unknown option: $1" ;;
        *)            VER="$1"; shift ;;
    esac
done

[ -n "$VER" ] || die "usage: scripts/release.sh <version> [--bump] [--dry-run] [--no-push]"
VER="${VER#v}"                        # tolerate v1.0.0
[ "$VER" = "$(printf '%s' "$VER" | sed 's/[^0-9A-Za-z.-]//g')" ] || die "version '$VER' has invalid characters"
case "$VER" in *.*.*) ;; *) die "version '$VER' must look like X.Y.Z" ;; esac

cd "$REPO_DIR"
[ -f VERSION ] || die "VERSION not found — run this from the repository"
[ -f docxa-opencode ] || die "docxa-opencode CLI not found in the repository"
[ -f versions.tsv ] || die "versions.tsv not found"

if [ "$BUMP" = true ]; then
    printf '%s\n' "$VER" >VERSION
    sed -i 's/^PKG_VERSION="[^"]*"/PKG_VERSION="'"$VER"'"/' docxa-opencode
    # keep the README's summary table in step, so a published package never ships
    # a README claiming the previous version
    sed -i 's/| \*\*DOCXA package version\*\* | `[^`]*`/| **DOCXA package version** | `'"$VER"'`/' README.md
    grep -q "DOCXA package version\*\* | \`$VER\`" README.md || die "could not update the README version table"
    ok "bumped VERSION, docxa-opencode PKG_VERSION and README to $VER"
fi

# ---- consistency checks
FILE_VER="$(head -n1 VERSION | tr -d '[:space:]')"
CLI_VER="$(sed -n 's/^PKG_VERSION="\([^"]*\)".*/\1/p' docxa-opencode | head -n1)"
[ "$FILE_VER" = "$VER" ] || die "VERSION says '$FILE_VER' but you asked for '$VER' (use --bump to update it)"
[ "$CLI_VER" = "$VER" ]  || die "docxa-opencode PKG_VERSION says '$CLI_VER' but you asked for '$VER' (use --bump)"
ok "version metadata agrees: $VER"
grep -q "^## \[$VER\]" CHANGELOG.md || printf '  ! CHANGELOG.md has no "## [%s]" section — the release notes will be thin\n' "$VER"

TAG="$TAG_PREFIX$VER"
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    die "tag $TAG already exists — releases are never overwritten. Bump the version instead."
fi
if command -v gh >/dev/null 2>&1 && gh release view "$TAG" -R "$SLUG" >/dev/null 2>&1; then
    die "release $TAG already exists on GitHub — bump the version instead."
fi

# ---- build the asset
DIST="$REPO_DIR/dist"
rm -rf "$DIST"; mkdir -p "$DIST"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ROOT="$STAGE/docxa-opencode-$VER"; mkdir -p "$ROOT/docs" "$ROOT/launcher" "$ROOT/scripts"

FILES="docxa-opencode VERSION versions.tsv install-opencode-termux.sh CHANGELOG.md README.md LICENSE THIRD-PARTY-NOTICES.md"
for f in $FILES; do
    [ -f "$f" ] || die "package file missing: $f"
    cp -p "$f" "$ROOT/$f"
done
for f in launcher/opencode.template scripts/verify-install.sh scripts/release.sh \
         docs/GLIBC.md docs/VERSIONS.md docs/UPDATES.md docs/RELEASING.md docs/ORIGINAL-README.md; do
    [ -f "$f" ] || die "package file missing: $f"
    cp -p "$f" "$ROOT/$f"
done
chmod 0755 "$ROOT/docxa-opencode" "$ROOT/install-opencode-termux.sh" \
           "$ROOT/scripts/verify-install.sh" "$ROOT/scripts/release.sh"
ok "staged $(find "$ROOT" -type f | wc -l | tr -d ' ') files"

ASSET="docxa-opencode-$VER.tar.gz"
tar -czf "$DIST/$ASSET" -C "$STAGE" "docxa-opencode-$VER"
( cd "$DIST" && sha256sum "$ASSET" >SHA256SUMS )
ok "built dist/$ASSET ($(du -h "$DIST/$ASSET" | cut -f1))"
ok "sha256: $(cut -d' ' -f1 <"$DIST/SHA256SUMS")"

# ---- release notes
OPCODES="$(grep -v '^#' versions.tsv | grep -v '^[[:space:]]*$' | tail -n +2 | cut -f1 | paste -sd, - | sed 's/,/, /g' 2>/dev/null || true)"
[ -n "$OPCODES" ] || OPCODES="n/a"
NOTES="$DIST/release-notes-$VER.md"

if [ -n "$NOTES_FILE" ]; then
    cp "$NOTES_FILE" "$NOTES"
else
    {
        printf '# DOCXA OpenCode Termux — package v%s\n\n' "$VER"
        printf '| Field | Value |\n|---|---|\n'
        printf '| DOCXA package version | **%s** |\n' "$VER"
        printf '| Compatible OpenCode versions | %s |\n' "$OPCODES"
        printf '| Release date | %s |\n' "$(date -u +%Y-%m-%d)"
        printf '| Minimum Termux | aarch64, native (no proot) |\n\n'
        if grep -q "^## \[$VER\]" CHANGELOG.md; then
            awk -v v="$VER" '
                $0 ~ ("^## \\[" v "\\]") {found=1; next}
                found && /^## \[/ {exit}
                found {print}
            ' CHANGELOG.md
        else
            printf 'No changelog section was written for this version.\n'
        fi
        printf '\n---\n\n## Install (new users)\n\n'
        printf '```bash\ncd ~\ncurl -fsSL https://raw.githubusercontent.com/%s/main/install-opencode-termux.sh -o install-opencode-termux.sh\nbash install-opencode-termux.sh\n```\n\n' "$SLUG"
        printf '## Update (existing users)\n\n'
        printf '```bash\ndocxa-opencode update\n```\n\n'
        printf 'Your OpenCode install, its binaries and your configuration are left untouched; only the\n'
        printf 'DOCXA package files are updated. `docxa-opencode rollback` undoes the last update.\n\n'
        printf '## Assets\n\n'
        printf '| File | What it is |\n|---|---|\n'
        printf '| `%s` | the DOCXA package (installer, updater CLI, version manifest, docs) |\n' "$ASSET"
        printf '| `SHA256SUMS` | checksum of the package above |\n\n'
        printf 'The OpenCode application itself is **not** attached to this release: the installer fetches\n'
        printf 'the official builds listed in `versions.tsv` (and, for v2.1.4, the payload from its own tag).\n'
    } >"$NOTES"
fi
ok "release notes: $NOTES ($(wc -l <"$NOTES" | tr -d ' ') lines)"

if [ "$DRY_RUN" = true ]; then
    msg ""
    msg "Dry run — nothing was tagged, pushed or published."
    msg "Would publish: $TAG with dist/$ASSET and dist/SHA256SUMS"
    msg ""
    sed 's/^/  | /' "$NOTES" | head -40
    exit 0
fi

# ---- tag, push, publish
git add -A
if ! git diff --cached --quiet; then
    git commit -q -m "release(pkg): DOCXA package v$VER"
    ok "committed release metadata"
fi
git tag -a "$TAG" -m "DOCXA OpenCode Termux package v$VER"
ok "tagged $TAG"

if [ "$PUSH" = true ]; then
    git push -q origin HEAD
    git push -q origin "$TAG"
    ok "pushed branch and tag"
    gh release create "$TAG" "$DIST/$ASSET" "$DIST/SHA256SUMS" \
        -R "$SLUG" --title "DOCXA OpenCode Termux package v$VER" --notes-file "$NOTES" >/dev/null
    ok "release published: https://github.com/$SLUG/releases/tag/$TAG"
    gh release view "$TAG" -R "$SLUG" --json tagName,assets \
        --jq '"  verified: " + .tagName + " → " + ([.assets[].name] | join(", "))'
else
    ok "--no-push: tag created locally, nothing published"
fi
