#!/data/data/com.termux/files/usr/bin/bash
# DOCXA OpenCode Termux installer
# Installs OpenCode v2.1.4 on NATIVE Termux (Android/bionic host, glibc runtime).
#
# GLIBC precondition (the thing the original backup got wrong):
#   `pkg install glibc` does NOT exist in termux-main. The supported bootstrap is
#       pkg install glibc-repo      (enables the Termux GLIBC repo, postinst runs apt update)
#       pkg install glibc-runner    (pulls in glibc + loader as dependencies)
#   This installer does that for you, and can fall back to the glibc runtime bundled
#   in the payload (the original backup's behaviour) when packages are unavailable.
#
# No proot, no second Linux distribution, no replacement of Android's bionic libc:
# the glibc runtime is isolated under $PREFIX/glibc and only reachable via its loader.
#
# Usage: bash install-opencode-termux.sh [options]
#   --prefix DIR     install into DIR instead of $PREFIX (for testing)
#   --tarball PATH   use a local payload tarball (otherwise repo-local, then the release)
#   --bundled-glibc  use the glibc runtime inside the payload instead of pkg packages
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
BUNDLED_GLIBC="auto"   # auto | true | false
FORCE="false"
VERIFY="true"

msg()  { printf '%s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*"; }
die()  { printf 'Error: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --prefix)        TARGET_PREFIX="${2:?--prefix needs a directory}"; shift 2 ;;
        --tarball)       TARBALL="${2:?--tarball needs a path}"; shift 2 ;;
        --bundled-glibc) BUNDLED_GLIBC="true"; shift ;;
        --skip-glibc)    SKIP_GLIBC="true"; shift ;;
        --force)         FORCE="true"; shift ;;
        --no-verify)     VERIFY="false"; shift ;;
        -h|--help)       sed -n '/^# Usage:/,/^#   -h/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *)               die "unknown option: $1 (try --help)" ;;
    esac
done

IS_REAL_PREFIX="false"
[ "$TARGET_PREFIX" = "${PREFIX:-/data/data/com.termux/files/usr}" ] && IS_REAL_PREFIX="true"

GLIBC_LD="$TARGET_PREFIX/glibc/bin/ld.so"
GLIBC_LIB="$TARGET_PREFIX/glibc/lib"

msg "DOCXA OpenCode Termux installer — OpenCode v${VERSION}"
msg "Target prefix: $TARGET_PREFIX"
msg ""

# ---------------------------------------------------------------- preflight
msg "[1/5] Preflight"
[ -n "${PREFIX:-}" ] || die "PREFIX is not set — this must run inside Termux."
case "$(uname -m)" in
    aarch64|arm64) ok "architecture: $(uname -m) (aarch64 payload)" ;;
    *) warn "architecture is $(uname -m); the shipped binary is aarch64 only — it will not run" ;;
esac
if [ -n "${PROOT_TMP_DIR:-}" ] || grep -qa 'proot' /proc/1/cmdline 2>/dev/null; then
    warn "proot detected — this package targets NATIVE Termux, not a proot distro"
fi
case "$(uname -o 2>/dev/null)" in
    Android) ok "host libc: bionic (native Termux — glibc is used only via its own loader)" ;;
    *) warn "uname -o reports '$(uname -o 2>/dev/null)'; expected Android" ;;
esac

# ----------------------------------------------------------------- payload
msg "[2/5] Payload"
[ -n "$TARBALL" ] || TARBALL="$SCRIPT_DIR/$ASSET"
if [ ! -f "$TARBALL" ]; then
    for cand in "$SCRIPT_DIR"/opencode-termux-backup-*.tar.gz; do
        [ -f "$cand" ] && { TARBALL="$cand"; break; }
    done
fi
if [ ! -f "$TARBALL" ]; then
    msg "  payload not found locally — downloading from the GitHub release"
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

STAGE="$(mktemp -d)"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

# ------------------------------------------------------------------- glibc
msg "[3/5] GLIBC runtime (isolated under $TARGET_PREFIX/glibc)"
use_bundled() {
    [ "$SKIP_GLIBC" = "true" ] && return 0
    msg "  extracting the bundled glibc runtime from the payload (~459 MB, original backup behaviour)"
    tar -xzf "$TARBALL" -C "$STAGE" "usr/glibc" || die "payload has no usr/glibc tree"
    mkdir -p "$TARGET_PREFIX/glibc"
    cp -a "$STAGE/usr/glibc/." "$TARGET_PREFIX/glibc/"
    [ -x "$GLIBC_LD" ] || die "bundled glibc did not provide $GLIBC_LD"
    ok "bundled glibc runtime installed: $TARGET_PREFIX/glibc"
    warn "bundled copy shadows package-owned files; prefer glibc-repo + glibc-runner where possible"
}

if [ -x "$GLIBC_LD" ]; then
    ok "glibc loader present: $GLIBC_LD"
elif [ "$SKIP_GLIBC" = "true" ]; then
    warn "--skip-glibc given but $GLIBC_LD is missing; OpenCode will not start"
elif [ "$BUNDLED_GLIBC" = "true" ]; then
    use_bundled
elif [ "$IS_REAL_PREFIX" != "true" ]; then
    warn "$GLIBC_LD missing in a custom prefix — using the bundled runtime (no pkg changes)"
    use_bundled
else
    msg "  glibc loader missing — installing the correct packages:"
    msg "    pkg install glibc-repo   (enables the Termux GLIBC repo)"
    msg "    pkg install glibc-runner (pulls in glibc + loader)"
    if pkg install -y glibc-repo && { apt update >/dev/null 2>&1 || true; } \
       && pkg install -y glibc-runner && [ -x "$GLIBC_LD" ]; then
        ok "glibc stack installed via packages"
    else
        warn "package installation did not provide $GLIBC_LD — falling back to the bundled runtime"
        use_bundled
    fi
fi

# ----------------------------------------------------------------- install
msg "[4/5] Installing"
if [ -e "$TARGET_PREFIX/bin/opencode" ]; then
    BACKUP="$TARGET_PREFIX/bin/opencode.bak-$(date +%Y%m%d-%H%M%S)"
    cp -p "$TARGET_PREFIX/bin/opencode" "$BACKUP"
    ok "existing launcher backed up to $(basename "$BACKUP")"
    [ "$FORCE" = "true" ] || msg "  (use --force to skip this notice; the backup is kept either way)"
fi

tar -xzf "$TARBALL" -C "$STAGE" "usr/lib/${BIN_SUBDIR}/opencode" || die "payload extraction failed"
[ -f "$STAGE/usr/lib/${BIN_SUBDIR}/opencode" ] || die "payload lacks usr/lib/${BIN_SUBDIR}/opencode"

mkdir -p "$TARGET_PREFIX/bin" "$TARGET_PREFIX/lib/${BIN_SUBDIR}"
if [ -f "$SCRIPT_DIR/launcher/opencode" ]; then
    install -m 0755 "$SCRIPT_DIR/launcher/opencode" "$TARGET_PREFIX/bin/opencode"
    ok "launcher: repo launcher/opencode -> $TARGET_PREFIX/bin/opencode"
else
    tar -xzf "$TARBALL" -C "$STAGE" "usr/bin/opencode"
    install -m 0755 "$STAGE/usr/bin/opencode" "$TARGET_PREFIX/bin/opencode"
    ok "launcher: payload usr/bin/opencode -> $TARGET_PREFIX/bin/opencode"
fi
install -m 0755 "$STAGE/usr/lib/${BIN_SUBDIR}/opencode" "$TARGET_PREFIX/lib/${BIN_SUBDIR}/opencode"
ok "binary:   $TARGET_PREFIX/lib/${BIN_SUBDIR}/opencode ($(du -h "$STAGE/usr/lib/${BIN_SUBDIR}/opencode" | cut -f1))"

# ------------------------------------------------------------------ verify
msg "[5/5] Verification"
if [ "$VERIFY" != "true" ]; then
    warn "skipped (--no-verify)"
elif [ ! -x "$GLIBC_LD" ]; then
    warn "cannot verify: $GLIBC_LD missing (OpenCode is installed but will not start)"
else
    GOT="$(env -u LD_PRELOAD TMPDIR="${TMPDIR:-$TARGET_PREFIX/tmp}" \
        "$GLIBC_LD" --library-path "$GLIBC_LIB" \
        "$TARGET_PREFIX/lib/${BIN_SUBDIR}/opencode" --version 2>&1 | head -1)"
    case "$GOT" in
        *"v${VERSION}"*) ok "reported version: $GOT" ;;
        *) die "version check failed — expected v${VERSION}, got: ${GOT:-<no output>}" ;;
    esac
    if [ -f "$TARGET_PREFIX/glibc/lib/libc.so.6" ]; then
        ok "host bionic libc untouched: glibc lives in $TARGET_PREFIX/glibc only"
    fi
fi

msg ""
msg "✅ OpenCode v${VERSION} installed."
msg "   Launch:  $TARGET_PREFIX/bin/opencode"
msg "   Check:   opencode --version"
msg ""
msg "If 'opencode: command not found', ensure $TARGET_PREFIX/bin is in your PATH."