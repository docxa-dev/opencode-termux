#!/data/data/com.termux/files/usr/bin/bash
# DOCXA OpenCode Termux installer
# Installs OpenCode v2.1.4 on NATIVE Termux (Android/bionic host, glibc runtime).
#
# GLIBC — the documented sequence, performed automatically on a real Termux prefix:
#     pkg update
#     pkg install glibc-repo      # enables the Termux GLIBC repo; its postinst runs apt update
#     pkg install glibc-runner    # pulls in `glibc` + the loader as dependencies
#   These three packages are NOT interchangeable:
#     glibc-repo   - the repository descriptor (only glibc package in termux-main)
#     glibc-runner - launcher/patcher helper; DEPENDS on glibc
#     glibc        - the actual C library + dynamic loader ($PREFIX/glibc)
#   `pkg install glibc` alone FAILS on a clean Termux: it is not in termux-main.
#
# No proot, no second Linux distribution, no replacement of Android's bionic libc:
# the glibc runtime stays isolated under $PREFIX/glibc and is only reached via its
# loader. Nothing is installed as root and no system library is overwritten.
#
# Usage: bash install-opencode-termux.sh [options]
#   --prefix DIR        install into DIR instead of $PREFIX (for testing)
#   --tarball PATH      use a local payload tarball (otherwise repo-local, then the release)
#   --dry-run           audit the environment and GLIBC state only; change nothing
#   --bundled-glibc     use the glibc runtime inside the payload instead of pkg packages
#   --no-bundled-glibc  never fall back to the bundled runtime; fail instead
#   --skip-glibc        do not touch the GLIBC stack (you promise it is present)
#   --force             reinstall even if a launcher is already present
#   --no-verify         skip the post-install version check
#   -h, --help          this text

set -euo pipefail

VERSION="2.1.4"
BIN_SUBDIR="opencode-214"
ASSET="opencode-termux-backup-20261102-152451.tar.gz"
RELEASE_URL="https://github.com/docxa-dev/opencode-termux/releases/download/v${VERSION}/${ASSET}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
TARBALL=""
SKIP_GLIBC="false"
BUNDLED_GLIBC="auto"   # auto | true | false(never)
FORCE="false"
VERIFY="true"
DRY_RUN="false"
GLIBC_MODE="unknown"

msg()  { printf '%s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*"; }
step() { printf '  · %s\n' "$*"; }
die()  { printf 'Error: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --prefix)          TARGET_PREFIX="${2:?--prefix needs a directory}"; shift 2 ;;
        --tarball)         TARBALL="${2:?--tarball needs a path}"; shift 2 ;;
        --dry-run)         DRY_RUN="true"; shift ;;
        --bundled-glibc)   BUNDLED_GLIBC="true"; shift ;;
        --no-bundled-glibc) BUNDLED_GLIBC="false"; shift ;;
        --skip-glibc)      SKIP_GLIBC="true"; shift ;;
        --force)           FORCE="true"; shift ;;
        --no-verify)       VERIFY="false"; shift ;;
        -h|--help)         sed -n '/^# Usage:/,/^#   -h/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *)                 die "unknown option: $1 (try --help)" ;;
    esac
done

IS_REAL_PREFIX="false"
[ "$TARGET_PREFIX" = "${PREFIX:-/data/data/com.termux/files/usr}" ] && IS_REAL_PREFIX="true"

GLIBC_DIR="$TARGET_PREFIX/glibc"
GLIBC_LD="$GLIBC_DIR/bin/ld.so"
GLIBC_LIB="$GLIBC_DIR/lib"
PKG_PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"

msg "DOCXA OpenCode Termux installer — OpenCode v${VERSION}"
msg "Target prefix: $TARGET_PREFIX"
[ "$DRY_RUN" = "true" ] && msg "Mode: DRY RUN (audit only, nothing will be changed)"
msg ""

# =============================================================== helpers
pkg_installed()    { dpkg -s "$1" >/dev/null 2>&1; }
pkg_available()    { apt-cache policy "$1" 2>/dev/null | grep -qE 'Candidate: [0-9]'; }
refresh_index() {   # bounded retry; returns non-zero on failure
    local attempt=1
    while [ "$attempt" -le 2 ]; do
        apt update -o Acquire::Retries=2 >/dev/null 2>&1 && return 0
        attempt=$((attempt+1))
        [ "$attempt" -le 2 ] && sleep 2
    done
    return 1
}
install_pkg() {     # install_pkg <name>; returns non-zero on failure
    pkg install -y "$1"
}

STAGE="$(mktemp -d)"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

ensure_payload() {
    [ -n "$TARBALL" ] && [ -f "$TARBALL" ] && return 0
    [ -n "$TARBALL" ] || TARBALL="$SCRIPT_DIR/$ASSET"
    if [ ! -f "$TARBALL" ]; then
        for cand in "$SCRIPT_DIR"/opencode-termux-backup-*.tar.gz; do
            [ -f "$cand" ] && { TARBALL="$cand"; break; }
        done
    fi
    if [ ! -f "$TARBALL" ]; then
        msg "  payload not found locally — downloading from the GitHub release"
        if command -v curl >/dev/null 2>&1; then
            curl -fL --retry 3 -o "$SCRIPT_DIR/$ASSET" "$RELEASE_URL" \
                || die "payload download failed (network?) — fetch it manually and pass --tarball"
        elif command -v wget >/dev/null 2>&1; then
            wget -O "$SCRIPT_DIR/$ASSET" "$RELEASE_URL" \
                || die "payload download failed (network?) — fetch it manually and pass --tarball"
        else
            die "neither curl nor wget available to download the payload"
        fi
        TARBALL="$SCRIPT_DIR/$ASSET"
    fi
    gzip -t "$TARBALL" || die "payload is not a valid gzip archive"
}

# =============================================================== preflight
msg "[1/5] Preflight"
[ -n "${PREFIX:-}" ] || die "PREFIX is not set — this must run inside Termux."
case "$(uname -m)" in
    aarch64|arm64) ok "architecture: $(uname -m) (aarch64 payload)" ;;
    *) die "architecture is $(uname -m) — the OpenCode payload is aarch64 only; refusing to install" ;;
esac
if [ -n "${PROOT_TMP_DIR:-}" ] || grep -qa 'proot' /proc/1/cmdline 2>/dev/null; then
    die "proot detected — this package targets NATIVE Termux (bionic), not a proot distro"
fi
case "$(uname -o 2>/dev/null)" in
    Android) ok "host libc: bionic, native Android/Termux" ;;
    *) warn "uname -o reports '$(uname -o 2>/dev/null)'; expected Android — continuing" ;;
esac
if [ "$(id -u)" = "0" ]; then
    warn "running as root — native Termux packages should be installed as the normal Termux user"
fi
command -v pkg    >/dev/null 2>&1 || die "'pkg' not found — is this really Termux?"
command -v dpkg   >/dev/null 2>&1 || die "'dpkg' not found — is this really Termux?"
ok "package manager present: pkg + dpkg"

# ================================================================ glibc
msg "[2/5] GLIBC runtime"
# State we want at the end: a working loader + libraries under $GLIBC_DIR, with
# the packages that own them, without touching Android's bionic libc.
glibc_state() {
    local s="absent"
    if [ -x "$GLIBC_LD" ] && [ -f "$GLIBC_LIB/libc.so.6" ]; then s="ready"
    elif [ -x "$GLIBC_LD" ] || [ -d "$GLIBC_DIR" ]; then s="incomplete"
    fi
    printf '%s' "$s"
}

use_bundled() {
    local why="$1"
    if [ "$BUNDLED_GLIBC" = "false" ]; then
        die "GLIBC setup failed ($why) and --no-bundled-glibc was given.
  Fix the package install and re-run, or allow the bundled runtime (drop --no-bundled-glibc).
  Manual procedure: pkg update && pkg install glibc-repo && pkg install glibc-runner"
    fi
    if [ "$DRY_RUN" = "true" ]; then
        warn "would fall back to the bundled glibc runtime ($why)"
        GLIBC_MODE="bundled (dry-run)"
        return 0
    fi
    warn "falling back to the bundled glibc runtime ($why)"
    ensure_payload
    step "extracting usr/glibc from the payload (~459 MB, original backup behaviour)"
    tar -xzf "$TARBALL" -C "$STAGE" "usr/glibc" || die "payload has no usr/glibc tree"
    mkdir -p "$GLIBC_DIR"
    cp -a "$STAGE/usr/glibc/." "$GLIBC_DIR/"
    [ -x "$GLIBC_LD" ] || die "bundled glibc did not provide $GLIBC_LD"
    GLIBC_MODE="bundled"
    ok "bundled glibc runtime installed: $GLIBC_DIR"
    warn "bundled copy shadows package-owned files; prefer glibc-repo + glibc-runner where possible"
}

STATE="$(glibc_state)"

if [ "$SKIP_GLIBC" = "true" ]; then
    warn "--skip-glibc: not touching the GLIBC stack (state: $STATE)"
    GLIBC_MODE="skipped"
elif [ "$STATE" = "ready" ]; then
    ok "glibc runtime already complete — nothing to install: $GLIBC_LD"
    if pkg_installed glibc; then
        ok "glibc package: $(dpkg-query -W -f='${Version}' glibc 2>/dev/null || echo installed)"
    else
        warn "loader present but the 'glibc' package is not registered with dpkg (bundled/manual runtime)"
    fi
    pkg_installed glibc-runner && ok "glibc-runner: $(dpkg-query -W -f='${Version}' glibc-runner 2>/dev/null)" \
        || warn "glibc-runner not installed (optional: only needed for the glibc-runner helper)"
    GLIBC_MODE="already present"
elif [ "$BUNDLED_GLIBC" = "true" ]; then
    use_bundled "explicit --bundled-glibc"
elif [ "$IS_REAL_PREFIX" != "true" ]; then
    use_bundled "custom prefix ($TARGET_PREFIX) — package installs target \$PREFIX only"
else
    # ---- automated package path (the documented three-command sequence) ----
    step "1. pkg update (refresh package lists)"
    if [ "$DRY_RUN" = "true" ]; then
        step "   [dry-run] would run: pkg update"
    elif refresh_index; then
        ok "package index refreshed"
    else
        warn "pkg update failed (network or mirror problem) — continuing with the existing index"
    fi

    step "2. check the GLIBC repository package is available"
    if pkg_available glibc-repo; then
        ok "glibc-repo is available in the current index"
    else
        warn "glibc-repo not in the index — refreshing once more"
        [ "$DRY_RUN" = "true" ] || refresh_index || true
        if pkg_available glibc-repo; then
            ok "glibc-repo is available after refresh"
        else
            use_bundled "glibc-repo is not available from any enabled repository"
            STATE="bypassed"
        fi
    fi

    if [ "$STATE" != "bypassed" ]; then
        if pkg_installed glibc-repo; then
            ok "glibc-repo already installed ($(dpkg-query -W -f='${Version}' glibc-repo 2>/dev/null)) — skipping"
        elif [ "$DRY_RUN" = "true" ]; then
            step "   [dry-run] would run: pkg install glibc-repo"
        else
            step "3. pkg install glibc-repo (enables the Termux GLIBC repo)"
            install_pkg glibc-repo || use_bundled "'pkg install glibc-repo' failed"
        fi

        # If the fallback already ran, skip the remaining package steps.
        if [ "$GLIBC_MODE" = "bundled" ]; then
            warn "package path abandoned — continuing with the bundled runtime"
        else
            # The repo is enabled by glibc-repo's sources.list entry + its apt update.
            if [ "$DRY_RUN" != "true" ] && ! pkg_available glibc; then
                step "4. completing repository index update for the GLIBC repo"
                refresh_index || warn "index refresh after glibc-repo failed"
                pkg_available glibc || use_bundled "glibc still not available after enabling glibc-repo"
            fi

            if [ "$GLIBC_MODE" != "bundled" ]; then
                step "5. pkg install glibc-runner (pulls in glibc + loader)"
                if pkg_installed glibc-runner; then
                    ok "glibc-runner already installed ($(dpkg-query -W -f='${Version}' glibc-runner 2>/dev/null)) — skipping"
                elif [ "$DRY_RUN" = "true" ]; then
                    step "   [dry-run] would run: pkg install glibc-runner"
                else
                    install_pkg glibc-runner || use_bundled "'pkg install glibc-runner' failed"
                fi
            fi

            if [ "$GLIBC_MODE" = "bundled" ]; then
                warn "package path abandoned — continuing with the bundled runtime"
            elif [ "$DRY_RUN" != "true" ]; then
                # ---- step 6: verify what actually landed ----
                step "6. verify glibc, loader and runner"
                if pkg_installed glibc; then
                    ok "glibc package: $(dpkg-query -W -f='${Version}' glibc 2>/dev/null)"
                else
                    use_bundled "the 'glibc' package is not installed after glibc-runner"
                fi
                if [ "$GLIBC_MODE" != "bundled" ]; then
                    if [ -x "$GLIBC_LD" ] && [ -f "$GLIBC_LIB/libc.so.6" ]; then
                        ok "loader: $GLIBC_LD"
                    else
                        use_bundled "loader/libraries missing after package install"
                    fi
                fi
                if command -v glibc-runner >/dev/null 2>&1; then
                    ok "runner: $(command -v glibc-runner)"
                else
                    warn "glibc-runner command not on PATH (the loader above is what OpenCode uses)"
                fi
                [ "$GLIBC_MODE" = "unknown" ] && GLIBC_MODE="packages"
            else
                GLIBC_MODE="packages (dry-run)"
            fi
        fi
    fi
fi

STATE="$(glibc_state)"
[ "$STATE" = "ready" ] || [ "$SKIP_GLIBC" = "true" ] || [ "$DRY_RUN" = "true" ] \
    || die "GLIBC runtime is not usable ($STATE) — aborting rather than installing an OpenCode that cannot start"
ok "glibc state: $STATE (mode: $GLIBC_MODE)"

if [ "$DRY_RUN" = "true" ]; then
    msg ""
    msg "Dry run complete — nothing was installed or modified."
    [ -e "$TARGET_PREFIX/bin/opencode" ] && msg "Existing launcher: $TARGET_PREFIX/bin/opencode" \
        || msg "Existing launcher: none (a real run would install it)"
    exit 0
fi

# ================================================================ payload
msg "[3/5] Payload"
ensure_payload
ok "payload: $(basename "$TARBALL") ($(du -h "$TARBALL" | cut -f1))"
ok "checksum checkable against SHA256SUMS in the repo"

# =============================================================== install
msg "[4/5] Installing"
if [ -e "$TARGET_PREFIX/bin/opencode" ]; then
    BACKUP="$TARGET_PREFIX/bin/opencode.bak-$(date +%Y%m%d-%H%M%S)"
    cp -p "$TARGET_PREFIX/bin/opencode" "$BACKUP"
    ok "existing launcher backed up to $(basename "$BACKUP")"
    [ "$FORCE" = "true" ] || msg "  (the backup is kept either way; --force only suppresses this notice)"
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

# ================================================================ verify
msg "[5/5] Verification"
if [ "$VERIFY" != "true" ]; then
    warn "skipped (--no-verify)"
elif [ ! -x "$GLIBC_LD" ]; then
    die "installed, but $GLIBC_LD is missing — OpenCode cannot start (see docs/GLIBC.md)"
else
    GOT="$(env -u LD_PRELOAD TMPDIR="${TMPDIR:-$TARGET_PREFIX/tmp}" \
        "$GLIBC_LD" --library-path "$GLIBC_LIB" \
        "$TARGET_PREFIX/lib/${BIN_SUBDIR}/opencode" --version 2>&1 | head -1 || true)"
    case "$GOT" in
        *"v${VERSION}"*) ok "reported version: $GOT" ;;
        *) die "version check failed — expected v${VERSION}, got: ${GOT:-<no output>}" ;;
    esac
    [ -f "$GLIBC_LIB/libc.so.6" ] && ok "host bionic libc untouched: glibc confined to $GLIBC_DIR"
fi

msg ""
msg "✅ OpenCode v${VERSION} installed."
msg "   GLIBC:   $GLIBC_MODE"
msg "   Launch:  $TARGET_PREFIX/bin/opencode"
msg "   Check:   opencode --version"
msg ""
msg "If 'opencode: command not found', ensure $TARGET_PREFIX/bin is in your PATH."