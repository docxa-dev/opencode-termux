#!/data/data/com.termux/files/usr/bin/bash
# DOCXA OpenCode Termux installer
# Installs OpenCode on NATIVE Termux (Android/bionic host, glibc runtime) and lets you
# choose which version to install.
#
# Versions come from versions.tsv, a TSV manifest that ships next to this script.
# Adding a row there is all it takes to offer a new version — there is no
# version-specific code here. Two kinds of row exist:
#   repo-release      an asset attached to this repository's GitHub release
#   upstream-release  an asset from the official sst/opencode release
# `--version latest` asks GitHub for the newest official release at install time, so
# brand-new versions work without editing this script or re-publishing anything.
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
#   --version SPEC      version to install: 2.5.1, latest, or omit for an interactive menu
#   --list              list the versions offered by versions.tsv, then exit
#   --prefix DIR        install into DIR instead of $PREFIX (for testing)
#   --tarball PATH      use a local payload tarball (repo-release versions only)
#   --dry-run           audit environment, version and GLIBC state only; change nothing
#   --bundled-glibc     use the glibc runtime inside the payload instead of pkg packages
#   --no-bundled-glibc  never fall back to a bundled runtime; fail instead
#   --skip-glibc        do not touch the GLIBC stack (you promise it is present)
#   --force             reinstall even if a launcher is already present
#   --no-verify         skip the post-install version check
#   --cli-only          install only the DOCXA package files (updater CLI, version
#                       manifest, docs) and touch neither the launcher nor OpenCode
#   --update            existing install: check both streams and apply them without
#                       prompting (DOCXA package, then OpenCode if one is offered)
#   --reinstall         existing install: deliberately reinstall/repair instead of
#                       offering an update (combine with --version to change build)
#   --no-update-check   existing install: do not contact GitHub at all
#   --no-opencode       existing install: do not check or offer OpenCode updates
#                       (the DOCXA package check still runs)
#   --yes               answer yes to prompts (for non-interactive runs)
#   -h, --help          this text
#
# The script is self-sufficient: when it is downloaded on its own (curl, no clone),
# it fetches the rest of the repository into $PREFIX/var/lib/docxa-opencode/src,
# caches it there and re-executes from there. Run it again later and it detects the
# existing installation, compares the installed DOCXA package version with the
# newest published pkg-v* release and offers the update.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST="$SCRIPT_DIR/versions.tsv"
TEMPLATE="$SCRIPT_DIR/launcher/opencode.template"
UPSTREAM_REPO="sst/opencode"
REPO_SLUG="docxa-dev/opencode-termux"
UPSTREAM_ASSET="opencode-linux-arm64.tar.gz"
AUTO_PORT="43198"
CACHE="${HOME:-/data/data/com.termux/files/home}/.cache/opencode-termux"

TARGET_PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
V_SPEC=""
TARBALL=""
SKIP_GLIBC="false"
BUNDLED_GLIBC="auto"   # auto | true | false(never)
FORCE="false"
VERIFY="true"
DRY_RUN="false"
CLI_ONLY="false"
UPDATE_ONLY="false"
REINSTALL="false"
NO_OPENCODE="false"
UPDATE_CHECK="true"
ASSUME_YES="false"
GLIBC_MODE="unknown"
LIST_ONLY="false"
V_VER="" V_CHANNEL="" V_LABEL="" V_SUBDIR="" V_PORT="" V_KIND="" V_ASSET="" V_SHA="" V_NOTES=""

msg()  { printf '%s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*"; }
step() { printf '  · %s\n' "$*"; }
die()  { printf 'Error: %s\n' "$*" >&2; exit 1; }

ORIG_ARGS=("$@")
while [ $# -gt 0 ]; do
    case "$1" in
        --version)          V_SPEC="${2:?--version needs a value}"; shift 2 ;;
        --list)             LIST_ONLY="true"; shift ;;
        --prefix)           TARGET_PREFIX="${2:?--prefix needs a directory}"; shift 2 ;;
        --tarball)          TARBALL="${2:?--tarball needs a path}"; shift 2 ;;
        --dry-run)          DRY_RUN="true"; shift ;;
        --bundled-glibc)    BUNDLED_GLIBC="true"; shift ;;
        --no-bundled-glibc) BUNDLED_GLIBC="false"; shift ;;
        --skip-glibc)       SKIP_GLIBC="true"; shift ;;
        --force)            FORCE="true"; shift ;;
        --no-verify)        VERIFY="false"; shift ;;
        --cli-only)         CLI_ONLY="true"; shift ;;
        --update)           UPDATE_ONLY="true"; shift ;;
        --no-opencode)      NO_OPENCODE="true"; shift ;;
        --reinstall)        REINSTALL="true"; shift ;;
        --no-update-check)  UPDATE_CHECK="false"; shift ;;
        --yes|-y)           ASSUME_YES="true"; shift ;;
        -h|--help)          sed -n '/^# Usage:/,/^#   -h/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *)                  die "unknown option: $1 (try --help)" ;;
    esac
done

# ------------------------------------------------- standalone bootstrap
# This script has to work when it is the ONLY file a user downloaded, so before
# anything else decide whether the rest of the repository is next to it. If it is
# not, fetch the repository (git when available, tarball otherwise) into an
# application-managed directory, cache it there and re-execute from there.
# The re-exec is guarded: a manifest that is still incomplete after bootstrapping
# stops with an explanation instead of looping.
SCRIPT_REQUIRED="versions.tsv VERSION docxa-opencode launcher/opencode.template install-opencode-termux.sh scripts/verify-install.sh"
BOOTSTRAP_SRC="$TARGET_PREFIX/var/lib/docxa-opencode/src"

repo_missing_in() {  # repo_missing_in <dir> -> the required files absent from <dir>
    local d="$1" f out=""
    for f in $SCRIPT_REQUIRED; do
        [ -e "$d/$f" ] || out="$out $f"
    done
    printf '%s' "$out"
}

bootstrap_repository() {
    local missing; missing="$(repo_missing_in "$SCRIPT_DIR")"
    if [ -n "${DOCXA_BOOTSTRAPPED:-}" ]; then
        die "the standalone bootstrap already ran once, but the repository is still incomplete (missing:$missing)
  Download a complete copy instead:  git clone https://github.com/$REPO_SLUG.git && cd opencode-termux && bash install-opencode-termux.sh"
    fi
    if [ -f "$SCRIPT_DIR/VERSION" ] && [ -f "$SCRIPT_DIR/install-opencode-termux.sh" ]; then
        warn "the copy of the package in $SCRIPT_DIR is incomplete (missing:$missing)"
        warn "the PUBLISHED version is fetched below instead of the files on disk"
    else
        msg "This script was downloaded on its own, so the rest of the repository is not here."
    fi
    msg "Missing:$missing"
    msg ""
    local src="" use_cache="false"
    if [ -d "$BOOTSTRAP_SRC" ] && [ -z "$(repo_missing_in "$BOOTSTRAP_SRC")" ]; then
        # Reuse the cached copy only when it cannot be older than the script the
        # user just ran — otherwise a stale checkout would run old logic and an
        # old versions.tsv.
        if [ "$(cd "$SCRIPT_DIR" && pwd)" = "$(cd "$BOOTSTRAP_SRC" && pwd)" ]; then
            use_cache="true"
        elif [ "$BOOTSTRAP_SRC/install-opencode-termux.sh" -nt "$SCRIPT_DIR/install-opencode-termux.sh" ]; then
            use_cache="true"
        fi
    fi
    if [ "$use_cache" = "true" ]; then
        src="$BOOTSTRAP_SRC"
        ok "using the repository cached at $BOOTSTRAP_SRC (no download needed)"
    else
        command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 \
            || die "need curl or wget to fetch the repository (pkg install curl)"
        local tmp; tmp="$(mktemp -d)"
        if command -v git >/dev/null 2>&1; then
            step "git clone --depth 1 https://github.com/$REPO_SLUG.git"
            if ! git clone --quiet --depth 1 "https://github.com/$REPO_SLUG.git" "$tmp/repo" 2>"$tmp/err"; then
                warn "$(head -n 2 "$tmp/err" 2>/dev/null | tr '\n' ' ')"
                rm -rf "$tmp"
                die 2 "could not clone $REPO_SLUG — check your connection and retry,
  or fetch it yourself:  git clone https://github.com/$REPO_SLUG.git"
            fi
        else
            local url="https://codeload.github.com/$REPO_SLUG/tar.gz/refs/heads/main"
            step "downloading $REPO_SLUG@main"
            if command -v curl >/dev/null 2>&1; then
                curl -fsSL --retry 3 -o "$tmp/repo.tar.gz" "$url" 2>"$tmp/err" \
                    || { warn "$(head -n 2 "$tmp/err" 2>/dev/null | tr '\n' ' ')"; rm -rf "$tmp"; \
                         die 2 "could not download the repository — check your connection and retry"; }
            else
                wget -q -O "$tmp/repo.tar.gz" "$url" 2>"$tmp/err" \
                    || { rm -rf "$tmp"; die 2 "could not download the repository — check your connection and retry"; }
            fi
            mkdir -p "$tmp/x"
            tar -xzf "$tmp/repo.tar.gz" -C "$tmp/x" || { rm -rf "$tmp"; die 1 "the downloaded archive is not readable"; }
            mv "$tmp/x"/* "$tmp/repo" || { rm -rf "$tmp"; die 1 "the downloaded archive is not what was expected"; }
        fi
        local still; still="$(repo_missing_in "$tmp/repo")"
        [ -z "$still" ] || { rm -rf "$tmp"; die 1 "the downloaded repository is incomplete (missing:$still) — please report this"; }
        mkdir -p "$(dirname "$BOOTSTRAP_SRC")"
        rm -rf "$BOOTSTRAP_SRC"
        mv "$tmp/repo" "$BOOTSTRAP_SRC" || { rm -rf "$tmp"; die 1 "could not cache the repository at $BOOTSTRAP_SRC"; }
        rm -rf "$tmp"
        src="$BOOTSTRAP_SRC"
        ok "repository ready: $BOOTSTRAP_SRC"
    fi
    msg ""
    msg "Continuing with the complete repository."
    DOCXA_BOOTSTRAPPED=1 exec bash "$src/install-opencode-termux.sh" ${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}
}

_missing_repo="$(repo_missing_in "$SCRIPT_DIR")"
if [ -n "$_missing_repo" ]; then
    bootstrap_repository
fi
[ -f "$MANIFEST" ] || die "version manifest not found: $MANIFEST (is the repository complete?)"
IS_REAL_PREFIX="false"
[ "$TARGET_PREFIX" = "${PREFIX:-/data/data/com.termux/files/usr}" ] && IS_REAL_PREFIX="true"
GLIBC_DIR="$TARGET_PREFIX/glibc"
GLIBC_LD="$GLIBC_DIR/bin/ld.so"
GLIBC_LIB="$GLIBC_DIR/lib"

# =============================================================== helpers
pkg_installed()    { dpkg -s "$1" >/dev/null 2>&1; }
pkg_available()    { apt-cache policy "$1" 2>/dev/null | grep -qE 'Candidate: [0-9]'; }
refresh_index() {
    local attempt=1
    while [ "$attempt" -le 2 ]; do
        apt update -o Acquire::Retries=2 >/dev/null 2>&1 && return 0
        attempt=$((attempt+1))
        [ "$attempt" -le 2 ] && sleep 2
    done
    return 1
}
install_pkg() { pkg install -y "$1"; }

manifest_rows()    { grep -v '^#' "$MANIFEST" | grep -v '^[[:space:]]*$' | tail -n +2; }
manifest_row()     { manifest_rows | awk -F'\t' -v v="$1" '$1==v {print; exit}'; }
manifest_default() { manifest_rows | head -n1 | cut -f1; }
http_get() {  # http_get <url> <outfile> (quiet)
    if command -v curl >/dev/null 2>&1; then curl -fsSL --retry 3 -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then wget -qO "$2" "$1"
    else return 1; fi
}
download() {  # download <url> <outfile> (progress, resumable)
    if command -v curl >/dev/null 2>&1; then curl -fL --retry 3 -C - -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then wget -c -O "$2" "$1"
    else die "neither curl nor wget is available"; fi
}
sha256_of() { sha256sum "$1" | cut -d' ' -f1; }

# ------------------------------------------------- DOCXA package (updater etc.)
DOCXA_HOME_DIR="$TARGET_PREFIX/etc/docxa-opencode"

# files the package owns, relative to DOCXA_HOME_DIR
package_files_list() {
    cat <<'EOF'
VERSION
versions.tsv
docxa-opencode
install-opencode-termux.sh
CHANGELOG.md
README.md
launcher/opencode.template
scripts/verify-install.sh
scripts/release.sh
docs/GLIBC.md
docs/VERSIONS.md
docs/UPDATES.md
docs/RELEASING.md
docs/ORIGINAL-README.md
EOF
}
detect_launcher_version() {
    local l="$TARGET_PREFIX/bin/opencode"
    [ -f "$l" ] || { printf ''; return; }
    # our rendered template writes "OpenCode 2.5.1 launcher"; hand-written launchers
    # in the wild use "OpenCode v2.2.6 launcher" — accept both
    sed -n 's/.*OpenCode v\{0,1\}\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\) launcher.*/\1/p' "$l" | head -n1
}
# Did WE render this launcher, or did the user write it? Owning a launcher we did not
# write would let --relaunch overwrite their work, so the marker decides, not the version.
launcher_is_docxa() {
    local l="$TARGET_PREFIX/bin/opencode"
    [ -f "$l" ] && grep -q 'Rendered by install-opencode-termux.sh' "$l"
}
detect_launcher_subdir() {
    local l="$TARGET_PREFIX/bin/opencode"
    [ -f "$l" ] || { printf ''; return; }
    sed -n 's|.*lib/\(opencode-[0-9][0-9]*\)/opencode.*|\1|p' "$l" | head -n1
}
detect_launcher_port() {
    local l="$TARGET_PREFIX/bin/opencode" p
    [ -f "$l" ] || { printf ''; return; }
    # our template: PORT="${OPENCODE_PORT:-43198}";   hand-written: PORT=43197
    p="$(sed -n 's/.*OPENCODE_PORT:-\([0-9][0-9]*\)}.*/\1/p' "$l" | head -n1)"
    [ -n "$p" ] || p="$(sed -n 's/^PORT="\{0,1\}\([0-9][0-9]*\)"\{0,1\}[[:space:]]*$/\1/p' "$l" | head -n1)"
    printf '%s' "$p"
}

# install_package <opencode-version> <bin-subdir> <port> <launcher-managed>
# Installs the DOCXA package files, records their hashes and writes state.json.
# It never writes the launcher or any OpenCode binary.
install_package() {
    local ocver="$1" subdir="$2" port="$3" managed="$4"
    local pkgver f src
    pkgver="$(head -n1 "$SCRIPT_DIR/VERSION" 2>/dev/null | tr -d '[:space:]')"
    [ -n "$pkgver" ] || die "VERSION file missing next to the installer — is the repository complete?"
    # The installer runs from a checkout, from the installed package directory, or
    # (for --with-opencode) from $PREFIX/etc/docxa-opencode — find the CLI wherever it lives.
    local cli_src=""
    for c in "$SCRIPT_DIR/docxa-opencode" "$DOCXA_HOME_DIR/docxa-opencode" "$TARGET_PREFIX/bin/docxa-opencode"; do
        [ -f "$c" ] && { cli_src="$c"; break; }
    done
    [ -n "$cli_src" ] || die "docxa-opencode CLI missing (looked next to the installer, in $DOCXA_HOME_DIR and in $TARGET_PREFIX/bin)"

    mkdir -p "$DOCXA_HOME_DIR/launcher" "$DOCXA_HOME_DIR/scripts" "$DOCXA_HOME_DIR/docs" "$TARGET_PREFIX/bin"
    # When this runs from the installed package directory ($PREFIX/etc/docxa-opencode),
    # source and destination are the same files — copying them onto themselves fails.
    local dst
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        src="$SCRIPT_DIR/$f"; dst="$DOCXA_HOME_DIR/$f"
        if [ -f "$src" ] && [ -f "$dst" ] \
           && [ "$(readlink -f "$src" 2>/dev/null)" = "$(readlink -f "$dst" 2>/dev/null)" ]; then
            continue
        fi
        if [ -f "$src" ]; then
            mkdir -p "$DOCXA_HOME_DIR/$(dirname "$f")"
            case "$f" in
                *.sh) install -m 0755 "$src" "$dst" ;;
                *)    install -m 0644 "$src" "$dst" ;;
            esac
        else
            warn "package file not available next to the installer, skipped: $f"
        fi
    done < <(package_files_list)
    local cli_dst="$TARGET_PREFIX/bin/docxa-opencode"
    if [ -f "$cli_dst" ] && [ "$(readlink -f "$cli_src" 2>/dev/null)" = "$(readlink -f "$cli_dst" 2>/dev/null)" ]; then
        ok "CLI already in place: $cli_dst"
    else
        install -m 0755 "$cli_src" "$cli_dst" || die "could not install the docxa-opencode CLI"
    fi
    ok "package $pkgver -> $DOCXA_HOME_DIR"

    : >"$DOCXA_HOME_DIR/managed.sha256"
    while IFS= read -r f; do
        [ -f "$DOCXA_HOME_DIR/$f" ] && printf '%s  %s\n' "$(sha256_of "$DOCXA_HOME_DIR/$f")" "$f" >>"$DOCXA_HOME_DIR/managed.sha256"
    done < <(package_files_list)

    local lhash=""
    [ -f "$TARGET_PREFIX/bin/opencode" ] && lhash="$(sha256_of "$TARGET_PREFIX/bin/opencode")"
    cat >"$DOCXA_HOME_DIR/state.json" <<JSON
{
  "docxa_package_version": "$pkgver",
  "opencode_version": "$ocver",
  "bin_subdir": "$subdir",
  "port": "$port",
  "launcher_managed": $managed,
  "launcher_sha256": "$lhash",
  "prefix": "$TARGET_PREFIX",
  "installed_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "updated_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "last_check": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "update_in_progress": "",
  "last_updated_from": ""
}
JSON
    ok "state recorded (OpenCode: ${ocver:-unknown}, launcher managed: $managed)"
    ok "updater installed: $TARGET_PREFIX/bin/docxa-opencode"
}

STAGE="$(mktemp -d)"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

msg "DOCXA OpenCode Termux installer"
msg "Target prefix: $TARGET_PREFIX"
[ "$DRY_RUN" = "true" ] && msg "Mode: DRY RUN (audit only, nothing will be changed)"
msg ""

# ------------------------------------------------------------- list only
if [ "$LIST_ONLY" = "true" ]; then
    printf '%-9s %-14s %-13s %s\n' VERSION CHANNEL BIN_DIR DESCRIPTION
    manifest_rows | while IFS=$'\t' read -r ver chan label subdir port kind asset sha notes; do
        printf '%-9s %-14s %-13s %s\n' "v$ver" "$chan" "$subdir" "$label"
    done
    printf '\n  --version latest   ask GitHub for the newest official release at install time\n'
    exit 0
fi

# ======================================= is DOCXA already installed here?
# Identify our own installation from the metadata we write, never from "does the
# opencode command exist" — that could belong to another installation entirely.
installed_package_version() {
    local st="$TARGET_PREFIX/etc/docxa-opencode/state.json" v
    if [ -f "$st" ]; then
        v="$(sed -n 's/.*"docxa_package_version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$st" | head -n1)"
        [ -n "$v" ] && { printf '%s' "$v"; return; }
    fi
    if [ -f "$TARGET_PREFIX/etc/docxa-opencode/VERSION" ]; then
        head -n1 "$TARGET_PREFIX/etc/docxa-opencode/VERSION" | tr -d '[:space:]'
    fi
}

ver_gt() {  # ver_gt A B -> true when A is newer than B
    local -a a b; local i x y
    IFS='.' read -r -a a <<<"${1#v}"
    IFS='.' read -r -a b <<<"${2#v}"
    for i in 0 1 2; do
        x="${a[$i]:-0}"; y="${b[$i]:-0}"
        case "$x$y" in *[!0-9]*) return 1 ;; esac
        [ "$x" -gt "$y" ] && return 0
        [ "$x" -lt "$y" ] && return 1
    done
    return 1
}

ask() {  # ask <question> -> 0 = yes. Never answers yes without a human, unless --yes.
    if [ "$ASSUME_YES" = "true" ]; then
        printf '  %s [Y/n] yes (--yes)\n' "$1"
        return 0
    fi
    if [ -t 0 ]; then
        printf '  %s [Y/n] ' "$1"
        local a; read -r a || a=""
        case "$a" in ""|y|Y|yes|YES|Yes) return 0 ;; *) return 1 ;; esac
    fi
    msg "  $1 [Y/n] — stdin is not a terminal, so nothing was applied"
    return 1
}

# ------------------------------------------------- OpenCode stream (versions.tsv)
oc_manifest_latest() {  # newest non-prerelease build listed in versions.tsv
    local ver chan rest best=""
    while IFS=$'\t' read -r ver chan rest; do
        [ -n "$ver" ] || continue
        case "$chan" in *pre*|*beta*|*rc*) continue ;; esac
        if [ -z "$best" ] || ver_gt "$ver" "$best"; then best="$ver"; fi
    done < <(manifest_rows)
    printf '%s' "$best"
}
oc_label_for() { manifest_rows | awk -F'\t' -v v="$1" '$1==v {print $3; exit}'; }
oc_local_builds() {  # every OpenCode build present on this device, newest first
    local d
    for d in "$TARGET_PREFIX"/lib/opencode-[0-9]*; do
        [ -x "$d/opencode" ] && basename "$d"
    done | sort -Vr
}
oc_dir_version() {  # ask a build on disk what version it is (authoritative)
    [ -x "$GLIBC_LD" ] || return 1
    env -u LD_PRELOAD TMPDIR="${TMPDIR:-$TARGET_PREFIX/tmp}" \
        "$GLIBC_LD" --library-path "$GLIBC_LIB" "$1/opencode" --version 2>/dev/null \
        | sed -n 's/.*v\{0,1\}\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' | head -n1
}

# Both streams, reported side by side. The DOCXA package version and the OpenCode
# version are independent: a current package says nothing about OpenCode.
package_check() {  # sets PKG_RC (0 up to date / 10 update / 2 offline / 99 unknown) and PKG_LATEST
    local cli="$1" out rc latest
    step "asking GitHub for the newest published DOCXA package release"
    # NOTE: a failing command substitution in a plain assignment aborts the script
    # under `set -e`, so capture the status through an OR list.
    #
    # The CLI exits 10 when *either* stream has an update, so the package stream is
    # read from its own line instead of from the exit code — that also keeps this
    # working with an older CLI in the prefix, which only knows about packages.
    rc=0
    out="$(env -u LD_PRELOAD "$cli" check --prefix "$TARGET_PREFIX" 2>&1)" || rc=$?
    latest="$(printf '%s' "$out" | sed -n 's/.*latest published: \([0-9][0-9.]*\).*/\1/p' | head -n1)"
    [ -n "$latest" ] || latest="$(printf '%s' "$out" | sed -n 's/.*DOCXA package [0-9.]* → \([0-9][0-9.]*\).*/\1/p' | head -n1)"
    PKG_LATEST="$latest"
    if printf '%s' "$out" | grep -q 'update available: DOCXA package'; then
        PKG_RC=10
        msg "DOCXA package update available: $PKG_NOW → ${latest:-?}"
    elif printf '%s' "$out" | grep -q 'up to date: DOCXA package'; then
        PKG_RC=0
        ok "DOCXA package: v$PKG_NOW is the newest published release (${latest:-$PKG_NOW})"
    elif [ "$rc" = 2 ] || printf '%s' "$out" | grep -q 'could not reach GitHub'; then
        PKG_RC=2
        warn "cannot reach GitHub — package status unknown (this does NOT mean you are up to date)"
    else
        PKG_RC=99
        warn "could not determine the package status (exit $rc)"
        printf '%s\n' "$out" | sed 's/^/  /'
    fi
    return 0
}

opencode_check() {  # sets OC_AVAIL (true|false), OC_LATEST, OC_LATEST_LABEL
    local label
    OC_LATEST="$(oc_manifest_latest)"
    OC_LATEST_LABEL=""; [ -n "$OC_LATEST" ] && OC_LATEST_LABEL="$(oc_label_for "$OC_LATEST")"
    OC_AVAIL="false"
    msg ""
    if [ -z "$OC_LATEST" ]; then
        warn "no compatible OpenCode build found in versions.tsv ($MANIFEST)"
        return 0
    fi
    if [ -z "$OC_DISPLAY" ] || [ "$OC_DISPLAY" = "unknown" ]; then
        msg "OpenCode: not installed (no launcher at $TARGET_PREFIX/bin/opencode)"
        msg "  available build: v$OC_LATEST ($OC_LATEST_LABEL)"
        OC_AVAIL="true"
        return 0
    fi
    if ver_gt "$OC_LATEST" "$OC_NOW"; then
        msg "OpenCode update available: v$OC_NOW → v$OC_LATEST  ($OC_LATEST_LABEL)"
        OC_AVAIL="true"
    else
        ok "OpenCode is already running the latest compatible version (v$OC_NOW)"
    fi
    [ -n "$(oc_local_builds)" ] && step "builds installed here: $(oc_local_builds | tr '\n' ' ')"
    return 0
}

installed_opencode_version() {
    local st="$TARGET_PREFIX/etc/docxa-opencode/state.json" v
    if [ -f "$st" ]; then
        v="$(sed -n 's/.*"opencode_version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$st" | head -n1)"
        [ -n "$v" ] && { printf '%s' "$v"; return; }
    fi
    detect_launcher_version
}

docxa_cli_path() {
    if [ -x "$TARGET_PREFIX/bin/docxa-opencode" ]; then
        printf '%s' "$TARGET_PREFIX/bin/docxa-opencode"
    elif [ -x "$SCRIPT_DIR/docxa-opencode" ]; then
        printf '%s' "$SCRIPT_DIR/docxa-opencode"
    fi
}

PKG_NOW="$(installed_package_version)"
OC_NOW=""
[ -n "$PKG_NOW" ] && OC_NOW="$(installed_opencode_version)" || true
OC_DISPLAY="${OC_NOW:+v$OC_NOW}"
[ -n "$OC_DISPLAY" ] || OC_DISPLAY="unknown"
DOCXA_CLI="$(docxa_cli_path)"
PKG_RC=99; PKG_LATEST=""
OC_LATEST=""; OC_LATEST_LABEL=""; OC_AVAIL="false"

if [ "$UPDATE_ONLY" = "true" ] && [ -z "$PKG_NOW" ]; then
    die "no DOCXA package is installed in $TARGET_PREFIX — there is nothing to update
  Install it first:  bash install-opencode-termux.sh"
fi

# Enter the "existing installation" path when the user explicitly asked to update,
# or when they just re-ran the installer with no explicit target.
if [ -n "$PKG_NOW" ] && { [ "$UPDATE_ONLY" = "true" ] \
    || { [ "$CLI_ONLY" != "true" ] && [ "$REINSTALL" != "true" ] && [ -z "$V_SPEC" ] && [ "$DRY_RUN" != "true" ]; }; }; then
    PKG_ACCEPTED="false"; OC_ACCEPTED="false"
    msg "Existing installation detected in $TARGET_PREFIX"
    msg "  DOCXA package: ${PKG_NOW}    OpenCode: $OC_DISPLAY"
    msg ""
    [ -n "$DOCXA_CLI" ] || die "no docxa-opencode CLI found under $TARGET_PREFIX — repair it with --cli-only, or use --reinstall"

    if [ "$UPDATE_CHECK" = "true" ]; then
        package_check "$DOCXA_CLI"
    else
        msg "Update check skipped (--no-update-check)."
        msg "  Check anytime:  $DOCXA_CLI check"
    fi

    if [ "$NO_OPENCODE" = "true" ]; then
        msg ""
        step "OpenCode not checked (--no-opencode)"
    else
        opencode_check
    fi

    # -------- ask, one stream at a time
    if [ "$PKG_RC" = "10" ]; then
        msg ""
        msg "Only DOCXA package files (installer, updater, docs, compatibility layer) are updated."
        msg "Your OpenCode build, its binary and your configuration are left exactly as they are."
        ask "Update the DOCXA package now?" && PKG_ACCEPTED="true"
    fi
    if [ "$OC_AVAIL" = "true" ]; then
        msg ""
        msg "An OpenCode update is available!"
        msg "  current version:   ${OC_NOW:+v$OC_NOW}"
        msg "  available version: v$OC_LATEST  ($OC_LATEST_LABEL)"
        msg "The current build stays installed, so you can switch back at any time."
        ask "Would you like to update OpenCode now?" && OC_ACCEPTED="true"
    fi

    # -------- apply
    if [ "$PKG_ACCEPTED" = "true" ]; then
        msg ""
        msg "Updating the DOCXA package (OpenCode is not touched)…"
        if ! "$DOCXA_CLI" update --prefix "$TARGET_PREFIX"; then
            die "the update did not complete — your previous package files are intact
  Undo it with:  $DOCXA_CLI rollback      Diagnose with:  $DOCXA_CLI verify"
        fi
        ok "DOCXA package updated to $(installed_package_version)."
    fi

    if [ "$OC_ACCEPTED" = "true" ]; then
        msg ""
        ok "Installing OpenCode v$OC_LATEST — the previous build stays on disk."
        V_SPEC="$OC_LATEST"; REINSTALL="true"
        # fall through into the normal installation path below
    else
        msg ""
        if [ "$PKG_ACCEPTED" != "true" ] && [ "$PKG_RC" = "0" ] && [ "$OC_AVAIL" != "true" ] && [ -n "$OC_LATEST" ]; then
            msg "Everything is up to date: DOCXA package ${PKG_NOW} and OpenCode v${OC_NOW:-unknown}."
        else
            msg "Left everything as it was."
        fi
        msg ""
        msg "  Update the DOCXA package:  $DOCXA_CLI update-package"
        msg "  Update OpenCode:           $DOCXA_CLI update-opencode${OC_AVAIL:+ ${OC_LATEST:+v$OC_LATEST}}"
        msg "  Update both:               $DOCXA_CLI update"
        msg "  Change OpenCode version:   bash install-opencode-termux.sh --version <x.y.z>"
        msg "  Reinstall this package:    bash install-opencode-termux.sh --reinstall"
        exit 0
    fi
fi

# =============================================================== preflight
msg "[1/6] Preflight"
[ -n "${PREFIX:-}" ] || die "PREFIX is not set — this must run inside Termux."
case "$(uname -m)" in
    aarch64|arm64) ok "architecture: $(uname -m)" ;;
    *) die "architecture is $(uname -m) — only aarch64 builds are offered; refusing to install" ;;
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

# ------------------------------------------- package-only mode (--cli-only)
if [ "$CLI_ONLY" = "true" ]; then
    msg "[2/2] DOCXA package files"
    L_VER="$(detect_launcher_version)"; L_SUB="$(detect_launcher_subdir)"; L_PORT="$(detect_launcher_port)"
    if [ -f "$TARGET_PREFIX/bin/opencode" ] && launcher_is_docxa; then
        ok "existing launcher: OpenCode ${L_VER:+v$L_VER }(lib/$L_SUB, port ${L_PORT:-?}) — DOCXA-managed"
        install_package "$L_VER" "$L_SUB" "$L_PORT" "true"
    elif [ -f "$TARGET_PREFIX/bin/opencode" ]; then
        ok "existing launcher: OpenCode ${L_VER:+v$L_VER }(lib/${L_SUB:-?}) — not written by DOCXA, left exactly as it is"
        install_package "$L_VER" "$L_SUB" "$L_PORT" "false"
    else
        install_package "" "" "" "false"
    fi
    msg ""
    msg "✅ DOCXA package $(head -n1 "$SCRIPT_DIR/VERSION" | tr -d '[:space:]') installed (package files only)."
    msg "   No launcher and no OpenCode binary was written or modified."
    msg "   Update later with: $TARGET_PREFIX/bin/docxa-opencode update"
    exit 0
fi

# ================================================================ version
msg "[2/6] Version"
DEFAULT_V="$(manifest_default)"
if [ -z "$V_SPEC" ]; then
    if [ -t 0 ] || [ "${OPENCODE_MENU:-}" = "always" ]; then
        msg ""
        msg "  Which OpenCode version do you want to install?"
        msg ""
        n=0
        while IFS=$'\t' read -r ver chan label subdir port kind asset sha notes; do
            n=$((n+1))
            [ "$ver" = "$DEFAULT_V" ] && def=" [default]" || def=""
            msg "    $n) v$ver — $label$def"
        done < <(manifest_rows)
        latest_opt=$((n+1))
        msg "    $latest_opt) latest — auto-detect the newest official release now"
        msg ""
        printf '  Choice [1]: '
        read -r choice || choice=""
        case "$choice" in
            ""|1)          V_SPEC="$DEFAULT_V" ;;
            "$latest_opt") V_SPEC="latest" ;;
            *[!0-9]*)      V_SPEC="$choice" ;;
            *)             V_SPEC="$(manifest_rows | sed -n "${choice}p" | cut -f1)" ;;
        esac
        msg ""
        [ -n "$V_SPEC" ] || die "no version selected"
    else
        V_SPEC="$DEFAULT_V"
        msg "  no --version given and stdin is not a terminal — using the default v$V_SPEC"
    fi
fi

if [ "$V_SPEC" = "latest" ]; then
    step "asking GitHub for the newest official $UPSTREAM_REPO release"
    tag=""
    if command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1; then
        if http_get "https://api.github.com/repos/$UPSTREAM_REPO/releases/latest" "$STAGE/latest.json" 2>/dev/null; then
            tag="$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$STAGE/latest.json" | head -n1)"
        fi
    fi
    if [ -n "$tag" ]; then
        V_SPEC="${tag#v}"
        ok "newest official release: v$V_SPEC"
    else
        warn "could not reach the GitHub API — falling back to the newest entry in versions.tsv"
        V_SPEC="$(manifest_rows | tail -n1 | cut -f1)"
        ok "using v$V_SPEC"
    fi
fi

ROW="$(manifest_row "$V_SPEC" || true)"
if [ -n "$ROW" ]; then
    IFS=$'\t' read -r V_VER V_CHANNEL V_LABEL V_SUBDIR V_PORT V_KIND V_ASSET V_SHA V_NOTES <<<"$ROW"
    ok "v$V_VER — $V_LABEL"
    step "source: $([ "$V_KIND" = repo-release ] && echo "release asset on $REPO_SLUG" || echo "official $UPSTREAM_REPO release")"
else
    case "$V_SPEC" in
        [0-9]*.[0-9]*) : ;;
        *) die "'$V_SPEC' is neither a known version nor a version number (try --list)" ;;
    esac
    V_VER="$V_SPEC"; V_CHANNEL="custom"; V_LABEL="Official build v$V_VER (not in versions.tsv)"
    V_SUBDIR="opencode-$(printf '%s' "$V_VER" | tr -cd '0-9')"
    V_PORT="$AUTO_PORT"; V_KIND="upstream-release"; V_ASSET="$UPSTREAM_ASSET"; V_SHA=""
    warn "v$V_VER is not listed in versions.tsv — installing straight from the official release"
fi
ok "binary dir: lib/$V_SUBDIR   service port: $V_PORT"

# ================================================================== glibc
msg "[3/6] GLIBC runtime"
glibc_state() {
    local s="absent"
    if [ -x "$GLIBC_LD" ] && [ -f "$GLIBC_LIB/libc.so.6" ]; then s="ready"
    elif [ -x "$GLIBC_LD" ] || [ -d "$GLIBC_DIR" ]; then s="incomplete"
    fi
    printf '%s' "$s"
}

PAYLOAD_FILE=""
payload_repo() {  # resolve/download the repo-release payload; sets PAYLOAD_FILE
    [ -n "$PAYLOAD_FILE" ] && [ -f "$PAYLOAD_FILE" ] && return 0
    local tb=""
    if [ -n "$TARBALL" ] && [ -f "$TARBALL" ]; then
        tb="$TARBALL"
        step "using the payload given with --tarball: $tb"
    elif [ -f "$SCRIPT_DIR/$V_ASSET" ]; then
        tb="$SCRIPT_DIR/$V_ASSET"
    else
        tb="$(ls -t "$SCRIPT_DIR"/opencode-termux-backup-*.tar.gz 2>/dev/null | head -n1 || true)"
    fi
    if [ -z "$tb" ]; then
        mkdir -p "$CACHE"
        if [ -f "$CACHE/$V_ASSET" ]; then
            tb="$CACHE/$V_ASSET"
            step "using the payload already downloaded: $tb"
        else
            step "downloading $V_ASSET for v$V_VER (~236 MB, once — cached in $CACHE)"
            if ! download "https://github.com/$REPO_SLUG/releases/download/v$V_VER/$V_ASSET" "$CACHE/$V_ASSET"; then
                die "could not download the v$V_VER payload ($V_ASSET)
  Nothing was installed. Check your connection and re-run, or fetch it yourself:
      curl -fL -o \"$V_ASSET\" https://github.com/$REPO_SLUG/releases/download/v$V_VER/$V_ASSET
      bash install-opencode-termux.sh --tarball \"$V_ASSET\""
            fi
            tb="$CACHE/$V_ASSET"
        fi
    fi
    gzip -t "$tb" 2>/dev/null || die "the payload at $tb is not a complete gzip archive
  That is what an interrupted download looks like. Delete it and re-run:
      rm -f \"$tb\""
    if [ -n "$V_SHA" ]; then
        local got; got="$(sha256_of "$tb")"
        [ "$got" = "$V_SHA" ] || die "the payload's sha256 does not match versions.tsv
  file      $tb
  expected  $V_SHA
  got       $got
  Delete the file and re-run to download it again:  rm -f \"$tb\""
        ok "sha256 verified against versions.tsv: $got"
    fi
    ok "payload: $(basename "$tb") ($(du -h "$tb" | cut -f1))"
    PAYLOAD_FILE="$tb"
}

use_bundled() {
    local why="$1"
    if [ "$V_KIND" != "repo-release" ]; then
        die "GLIBC setup failed ($why).
  v$V_VER is an official upstream build and carries no bundled glibc runtime, so there is
  nothing to fall back to. Fix the packages and re-run:
      pkg update && pkg install glibc-repo && pkg install glibc-runner
  (v2.1.4 is the version whose payload can supply a bundled glibc runtime.)"
    fi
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
    warn "no usable GLIBC runtime here: $why"
    msg "  v$V_VER ships a complete glibc snapshot inside its payload, so the installer fetches"
    msg "  that payload first and installs the runtime from it. Only $GLIBC_DIR is written;"
    msg "  Android's bionic libc is not modified and nothing is installed as root."
    if [ "$IS_REAL_PREFIX" = "true" ]; then
        msg "  To use the packages instead:  pkg update && pkg install glibc-repo && pkg install glibc-runner"
    else
        msg "  (Custom prefix: package installs always target \$PREFIX, so they would not help here.)"
    fi
    step "fetching the v$V_VER payload first — it contains usr/glibc"
    payload_repo
    local tb="$PAYLOAD_FILE"
    step "extracting usr/glibc from the payload"
    tar -xzf "$tb" -C "$STAGE" "usr/glibc" \
        || die "the v$V_VER payload at $tb has no usr/glibc tree, so it cannot supply a bundled runtime
  Install into the Termux prefix, or set up glibc there:  pkg install glibc-repo && pkg install glibc-runner"
    mkdir -p "$GLIBC_DIR"
    cp -a "$STAGE/usr/glibc/." "$GLIBC_DIR/"
    [ -x "$GLIBC_LD" ] || die "the bundled glibc snapshot did not provide $GLIBC_LD
  The payload at $tb looks incomplete. Delete it and re-run to download it again."
    [ -f "$GLIBC_LIB/libc.so.6" ] || die "the bundled glibc snapshot did not provide $GLIBC_LIB/libc.so.6
  The payload at $tb looks incomplete. Delete it and re-run to download it again."
    GLIBC_MODE="bundled"
    ok "bundled glibc runtime installed from the payload: $GLIBC_DIR"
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
    if [ "$V_KIND" = "repo-release" ]; then
        use_bundled "custom prefix ($TARGET_PREFIX) — package installs target \$PREFIX only"
    else
        die "prefix $TARGET_PREFIX has no glibc runtime and v$V_VER carries none.
  Install into the Termux prefix, point --prefix at one that has glibc, or use
  --version 2.1.4 (its payload can supply a bundled glibc runtime)."
    fi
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
        fi
    fi

    if [ "$GLIBC_MODE" = "bundled" ]; then
        warn "package path abandoned — continuing with the bundled runtime"
    else
        if pkg_installed glibc-repo; then
            ok "glibc-repo already installed ($(dpkg-query -W -f='${Version}' glibc-repo 2>/dev/null)) — skipping"
        elif [ "$DRY_RUN" = "true" ]; then
            step "   [dry-run] would run: pkg install glibc-repo"
        else
            step "3. pkg install glibc-repo (enables the Termux GLIBC repo)"
            install_pkg glibc-repo || use_bundled "'pkg install glibc-repo' failed"
        fi
    fi

    if [ "$GLIBC_MODE" = "bundled" ]; then
        warn "package path abandoned — continuing with the bundled runtime"
    else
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

STATE="$(glibc_state)"
[ "$STATE" = "ready" ] || [ "$SKIP_GLIBC" = "true" ] || [ "$DRY_RUN" = "true" ] \
    || die "GLIBC runtime is not usable ($STATE) — aborting rather than installing an OpenCode that cannot start"
ok "glibc state: $STATE (mode: $GLIBC_MODE)"

if [ "$DRY_RUN" = "true" ]; then
    msg ""
    msg "Dry run complete — nothing was installed or modified."
    msg "Would install: OpenCode v$V_VER -> $TARGET_PREFIX/lib/$V_SUBDIR/"
    msg "Would install: the DOCXA package (updater CLI, manifest, docs) -> $DOCXA_HOME_DIR/ and $TARGET_PREFIX/bin/docxa-opencode"
    [ -e "$TARGET_PREFIX/bin/opencode" ] && msg "Existing launcher: $TARGET_PREFIX/bin/opencode" \
        || msg "Existing launcher: none (a real run would install it)"
    exit 0
fi

# ================================================================ payload
msg "[4/6] Payload v$V_VER"
BINSTAGE=""
if [ "$V_KIND" = "repo-release" ]; then
    payload_repo
    TARBALL="$PAYLOAD_FILE"
    tar -xzf "$TARBALL" -C "$STAGE" "usr/lib/$V_SUBDIR/opencode" || die "payload extraction failed"
    BINSTAGE="$STAGE/usr/lib/$V_SUBDIR/opencode"
    [ -f "$BINSTAGE" ] || die "payload lacks usr/lib/$V_SUBDIR/opencode"
else
    mkdir -p "$CACHE"
    FILE="$CACHE/$V_ASSET"
    if [ -f "$FILE" ] && [ -n "$V_SHA" ] && [ "$(sha256_of "$FILE")" = "$V_SHA" ]; then
        ok "using cached $(basename "$FILE") (sha256 already verified)"
    else
        step "downloading the official aarch64 build for v$V_VER"
        download "https://github.com/$UPSTREAM_REPO/releases/download/v$V_VER/$V_ASSET" "$FILE" \
            || die "download failed for v$V_VER — does that release exist? is the network up?"
    fi
    got="$(sha256_of "$FILE")"
    if [ -n "$V_SHA" ]; then
        [ "$got" = "$V_SHA" ] || die "sha256 mismatch for $(basename "$FILE")
  expected $V_SHA
  got      $got
  (delete $FILE and retry if the download was interrupted)"
        ok "sha256 verified against versions.tsv: $got"
    else
        step "no pinned hash for v$V_VER — verifying against the release's SHA256SUMS"
        if http_get "https://github.com/$UPSTREAM_REPO/releases/download/v$V_VER/SHA256SUMS" "$STAGE/SHA256SUMS" 2>/dev/null; then
            exp="$(grep -E "[[:space:]]\*?${V_ASSET//./\\.}\$" "$STAGE/SHA256SUMS" | awk '{print $1}' | head -n1)"
            if [ -n "$exp" ]; then
                [ "$got" = "$exp" ] \
                    && ok "sha256 verified against upstream SHA256SUMS: $got" \
                    || die "sha256 mismatch against upstream SHA256SUMS
  expected $exp
  got      $got"
            else
                warn "upstream SHA256SUMS has no entry for $V_ASSET — could not verify"
            fi
        else
            warn "could not fetch upstream SHA256SUMS — could not verify the download"
        fi
    fi
    ok "payload: $(basename "$FILE") ($(du -h "$FILE" | cut -f1))"
    tar -xzf "$FILE" -C "$STAGE" opencode || die "payload extraction failed"
    BINSTAGE="$STAGE/opencode"
    [ -f "$BINSTAGE" ] || die "payload does not contain an 'opencode' binary"
fi
[ -x "$BINSTAGE" ] || chmod +x "$BINSTAGE"

# =============================================================== install
msg "[5/6] Installing v$V_VER"
mkdir -p "$TARGET_PREFIX/lib/$V_SUBDIR"
# The binary goes to its own versioned directory first: installing it cannot affect
# the OpenCode that is currently active, and the launcher only moves once the new
# binary has proven that it runs.
install -m 0755 "$BINSTAGE" "$TARGET_PREFIX/lib/$V_SUBDIR/opencode"
ok "binary:   $TARGET_PREFIX/lib/$V_SUBDIR/opencode ($(du -h "$BINSTAGE" | cut -f1))"

# ================================================================ verify
msg "[6/6] Verification"
if [ "$VERIFY" != "true" ]; then
    warn "skipped (--no-verify)"
elif [ ! -x "$GLIBC_LD" ]; then
    die "installed, but $GLIBC_LD is missing — OpenCode cannot start (see docs/GLIBC.md)"
else
    GOT="$(env -u LD_PRELOAD TMPDIR="${TMPDIR:-$TARGET_PREFIX/tmp}" \
        "$GLIBC_LD" --library-path "$GLIBC_LIB" \
        "$TARGET_PREFIX/lib/$V_SUBDIR/opencode" --version 2>&1 | head -1 || true)"
    case "$GOT" in
        *"v$V_VER"*) ok "the new binary reports: $GOT" ;;
        *) die "version check failed — expected v$V_VER, got: ${GOT:-<no output>}
  Nothing was switched: your launcher and the active OpenCode are unchanged.
  The partially installed build is at $TARGET_PREFIX/lib/$V_SUBDIR (remove it if you want)." ;;
    esac
    [ -f "$GLIBC_LIB/libc.so.6" ] && ok "host bionic libc untouched: glibc confined to $GLIBC_DIR"
fi

# ================================================================ switch the launcher
# Only now, with the new build verified. The previous launcher is backed up first.
if [ -e "$TARGET_PREFIX/bin/opencode" ]; then
    BACKUP="$TARGET_PREFIX/bin/opencode.bak-$(date +%Y%m%d-%H%M%S)"
    cp -p "$TARGET_PREFIX/bin/opencode" "$BACKUP"
    ok "previous launcher backed up to $(basename "$BACKUP")"
fi
[ -f "$TEMPLATE" ] || die "launcher template missing: $TEMPLATE"
mkdir -p "$TARGET_PREFIX/bin"
sed -e "s/@@BIN_SUBDIR@@/$V_SUBDIR/g" -e "s/@@PORT@@/$V_PORT/g" -e "s/@@VERSION@@/$V_VER/g" \
    "$TEMPLATE" > "$STAGE/launcher"
install -m 0755 "$STAGE/launcher" "$TARGET_PREFIX/bin/opencode"
ok "launcher: rendered launcher/opencode.template -> $TARGET_PREFIX/bin/opencode (now v$V_VER)"

msg ""
msg "DOCXA package (updater, version manifest, docs, compatibility layer)"
install_package "$V_VER" "$V_SUBDIR" "$V_PORT" "true"

msg ""
msg "✅ OpenCode v$V_VER installed."
msg "   GLIBC:   $GLIBC_MODE"
msg "   Source:  $([ "$V_KIND" = repo-release ] && echo "this repository's release asset" || echo "official $UPSTREAM_REPO release")"
msg "   Launch:  $TARGET_PREFIX/bin/opencode"
msg "   Check:   opencode --version"
msg "   Update:  docxa-opencode update    (package, then offers the newest OpenCode)"
msg "   Status:  docxa-opencode status"
msg ""
msg "Installed versions under $TARGET_PREFIX/lib/:"
for d in "$TARGET_PREFIX"/lib/opencode-*; do
    [ -x "$d/opencode" ] || continue
    printf '   v%s  (%s)\n' \
        "$(basename "$d" | sed -n 's/^opencode-\([0-9]\)\([0-9]\)\([0-9][0-9]*\)$/\1.\2.\3/p')" \
        "$(du -h "$d/opencode" | cut -f1)"
done
msg ""
msg "Switch versions with --version <x.y.z>; list them with --list."
msg "If 'opencode: command not found', ensure $TARGET_PREFIX/bin is in your PATH."