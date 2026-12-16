#!/data/data/com.termux/files/usr/bin/bash
# DOCXA OpenCode Termux installer
# Installs OpenCode v2.1.4 with the CORRECT GLIBC prerequisites.
#
# Original backup instructed `pkg install glibc`, which does not exist in
# termux-main. The supported bootstrap is glibc-repo -> glibc-runner.
#
# Usage: bash install-opencode-termux.sh [options]
#   --prefix DIR     install into DIR instead of $PREFIX (for testing)
#   --tarball PATH   use a local payload tarball
#   --skip-glibc     do not touch the GLIBC stack (you promise it is present)
#   --force          proceed even if a launcher is already present
#   --no-verify      skip the post-install version check
#   -h, --help       this text

set -euo pipefail

VERSION="2.1.4"
BIN_SUBDIR="opencode-214"
ASSET="opencode-termux-backup-20261102-152451.tar.gz"
RELEASE_URL="https://github.com/docxa-dev/opencode-termux/releases/download/v${VERSION}/${ASSET}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
TARBALL=""
SKIP_GLIBC="false"
FORCE="false"
VERIFY="true"

msg()  { printf '%s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*"; }
die()  { printf 'Error: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --prefix)    TARGET_PREFIX="${2:?--prefix needs a directory}"; shift 2 ;;
        --tarball)   TARBALL="${2:?--tarball needs a path}"; shift 2 ;;
        --skip-glibc) SKIP_GLIBC="true"; shift ;;
        --force)     FORCE="true"; shift ;;
        --no-verify) VERIFY="false"; shift ;;
        -h|--help)   sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *)           die "unknown option: $1 (try --help)" ;;
    esac
done

IS_REAL_PREFIX="false"
[ "$TARGET_PREFIX" = "${PREFIX:-/data/data/com.termux/files/usr}" ] && IS_REAL_PREFIX="true"

msg "DOCXA OpenCode Termux installer — OpenCode v${VERSION}"
msg "Target prefix: $TARGET_PREFIX"
msg ""

# ---------------------------------------------------------------- preflight
msg "[1/5] Preflight"
[ -n "${PREFIX:-}" ] || die "PREFIX is not set — this must run inside Termux."
case "$(uname -m)" in
    aarch64|arm64) ok "architecture: $(uname -m)" ;;
    *) warn "architecture is $(uname -m); the shipped binary is aarch64 only — it will not run" ;;
esac
if [ -n "${PROOT_TMP_DIR:-}" ] || grep -qa 'proot' /proc/1/cmdline 2>/dev/null; then
    warn "proot detected — this package targets NATIVE Termux, not a proot distro"
fi
case "$(uname -o 2>/dev/null)" in
    Android) ok "native Android/Termux" ;;
    *) warn "uname -o reports '$(uname -o 2>/dev/null)'; expected Android" ;;
esac

# ------------------------------------------------------------------- glibc
msg "[2/5] GLIBC runtime"
GLIBC_LD="$TARGET_PREFIX/glibc/bin/ld.so"
GLIBC_LIB="$TARGET_PREFIX/glibc/lib"

if [ -x "$GLIBC_LD" ]; then
    ok "glibc loader present: $GLIBC_LD"
elif [ "$SKIP_GLIBC" = "true" ]; then
    warn "--skip-glibc given but $GLIBC_LD is missing; OpenCode will not start"
elif [ "$IS_REAL_PREFIX" != "true" ]; then
    warn "$GLIBC_LD missing in a custom prefix — skipping package install (test mode)"
else
    msg "  glibc loader missing — installing the correct packages:"
    msg "    pkg install glibc-repo   (enables the Termux GLIBC repo)"
    msg "    pkg install glibc-runner (pulls in glibc + loader)"
    pkg install -y glibc-repo || die "pkg install glibc-repo failed"
    # glibc-repo's postinst runs apt update; make sure the index really refreshed.
    apt update >/dev/null 2>&1 || warn "apt update failed; continuing"
    pkg install -y glibc-runner || die "pkg install glibc-runner failed"
    [ -x "$GLIBC_LD" ] || die "glibc loader still missing after install: $GLIBC_LD"
    ok "glibc stack installed: $(glibc-runner --info 2>/dev/null | head -1 || echo 'glibc present')"
fi

# ----------------------------------------------------------------- payload
msg "[3/5] Payload"
[ -n "$TARBALL" ] || TARBALL="$SCRIPT_DIR/$ASSET"
if [ ! -f "$TARBALL" ]; then
    for cand in "$SCRIPT_DIR"/opencode-termux-backup-*.tar.gz; do
        [ -f "$cand" ] && { TARBALL="$cand"; break; }
    done
fi
if [ ! -f "$TARBALL" ]; then
    msg "  payload not found locally — downloading from the GitHub release"
    mkdir -p "$SCRIPT_DIR"
    if command -v curl >/dev/null 2>&1; then
        curl -fL --retry 3 -o "$SCRIPT_DIR/$ASSET" "$RELEASE_URL"
    elif command -v wget >/dev/null 2>&1; then
        wget -O "$SCRIPT_DIR/$ASSET" "$RELEASE_URL"
    else
        die "neither curl nor wget available to download the payload"
    fi
    TARBALL="$SCRIPT_DIR/$ASSET"
fi
ok "payload: $(basename "$TARBALL") ($(du -h "$TARBALL" | cut -f1))"
gzip -t "$TARBALL" || die "payload is not a valid gzip archive"

# ----------------------------------------------------------------- install
msg "[4/5] Installing"
if [ -e "$TARGET_PREFIX/bin/opencode" ] && [ "$FORCE" != "true" ]; then
    BACKUP="$TARGET_PREFIX/bin/opencode.bak-$(date +%Y%m%d-%H%M%S)"
    cp -p "$TARGET_PREFIX/bin/opencode" "$BACKUP"
    ok "existing launcher backed up to $(basename "$BACKUP")"
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
tar -xzf "$TARBALL" -C "$STAGE" "usr/lib/${BIN_SUBDIR}/opencode" || die "payload extraction failed"
[ -f "$STAGE/usr/lib/${BIN_SUBDIR}/opencode" ] || die "payload does not contain usr/lib/${BIN_SUBDIR}/opencode"

mkdir -p "$TARGET_PREFIX/bin" "$TARGET_PREFIX/lib/${BIN_SUBDIR}"
if [ -f "$SCRIPT_DIR/launcher/opencode" ]; then
    install -m 0755 "$SCRIPT_DIR/launcher/opencode" "$TARGET_PREFIX/bin/opencode"
    ok "launcher: launcher/opencode -> $TARGET_PREFIX/bin/opencode"
else
    tar -xzf "$TARBALL" -C "$STAGE" "usr/bin/opencode"
    install -m 0755 "$STAGE/usr/bin/opencode" "$TARGET_PREFIX/bin/opencode"
    ok "launcher: from payload -> $TARGET_PREFIX/bin/opencode"
fi
install -m 0755 "$STAGE/usr/lib/${BIN_SUBDIR}/opencode" "$TARGET_PREFIX/lib/${BIN_SUBDIR}/opencode"
ok "binary:   $TARGET_PREFIX/lib/${BIN_SUBDIR}/opencode ($(du -h "$STAGE/usr/lib/${BIN_SUBDIR}/opencode" | cut -f1))"

# ------------------------------------------------------------------ verify
msg "[5/5] Verification"
if [ "$VERIFY" != "true" ]; then
    warn "skipped (--no-verify)"
else
    [ -x "$GLIBC_LD" ] || { warn "cannot verify without $GLIBC_LD"; exit 0; }
    GOT="$(env -u LD_PRELOAD TMPDIR="${TMPDIR:-$TARGET_PREFIX/tmp}" \
        "$GLIBC_LD" --library-path "$GLIBC_LIB" \
        "$TARGET_PREFIX/lib/${BIN_SUBDIR}/opencode" --version 2>&1 | head -1)"
    case "$GOT" in
        *"v${VERSION}"*) ok "reported version: $GOT" ;;
        *) die "version check failed — expected v${VERSION}, got: ${GOT:-<no output>}" ;;
    esac
fi

msg ""
msg "✅ OpenCode v${VERSION} installed."
msg "   Launch:  $TARGET_PREFIX/bin/opencode"
msg "   Check:   opencode --version"
msg ""
msg "If 'opencode: command not found', ensure $TARGET_PREFIX/bin is in your PATH."