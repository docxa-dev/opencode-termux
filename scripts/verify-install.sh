#!/data/data/com.termux/files/usr/bin/bash
# Verify a DOCXA OpenCode Termux installation without changing anything.
# Exit code 0 = all checks passed.

set -uo pipefail

PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
LAUNCHER="$PREFIX/bin/opencode"
MANIFEST="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/versions.tsv"

# Which version is wired up? Read the binary directory out of the installed launcher,
# then map it back to a version through versions.tsv (so any version works).
BIN_SUBDIR="$(sed -n 's|^BIN="\$PREFIX/lib/\([^/]*\)/opencode"$|\1|p' "$LAUNCHER" 2>/dev/null | head -n1)"
[ -n "$BIN_SUBDIR" ] || BIN_SUBDIR="opencode-214"
EXPECT=""
[ -f "$MANIFEST" ] && EXPECT="$(awk -F'\t' -v s="$BIN_SUBDIR" '!/^#/ && $4==s {print $1; exit}' "$MANIFEST")"
[ -n "$EXPECT" ] || EXPECT="$(printf '%s' "${BIN_SUBDIR#opencode-}" | sed 's/^\(.\)\(.*\)$/\1.\2/')"
LD="$PREFIX/glibc/bin/ld.so"
LIB="$PREFIX/glibc/lib"
BIN="$PREFIX/lib/$BIN_SUBDIR/opencode"
FAIL=0

check() { # check <label> <command...>
    local label="$1"; shift
    if "$@" >/dev/null 2>&1; then printf 'PASS  %s\n' "$label"
    else printf 'FAIL  %s\n' "$label"; FAIL=$((FAIL+1)); fi
}

echo "== DOCXA OpenCode Termux — verification =="
echo "prefix: $PREFIX"
echo

echo "-- GLIBC stack"
check "glibc-repo installed"   dpkg -s glibc-repo
check "glibc installed"        dpkg -s glibc
check "glibc-runner installed" dpkg -s glibc-runner
[ -x "$LD" ]  && echo "PASS  loader executable: $LD"  || { echo "FAIL  loader executable: $LD";  FAIL=$((FAIL+1)); }
[ -d "$LIB" ] && echo "PASS  library dir: $LIB"       || { echo "FAIL  library dir: $LIB";       FAIL=$((FAIL+1)); }
echo

echo "-- Payload"
[ -x "$LAUNCHER" ] && echo "PASS  launcher: $LAUNCHER" || { echo "FAIL  launcher: $LAUNCHER"; FAIL=$((FAIL+1)); }
[ -x "$BIN" ]      && echo "PASS  binary: $BIN"        || { echo "FAIL  binary: $BIN";        FAIL=$((FAIL+1)); }
if [ -x "$BIN" ]; then
    printf 'INFO  binary size: %s\n' "$(du -h "$BIN" | cut -f1)"
fi
echo

echo "-- Reported version"
if [ -x "$LD" ] && [ -x "$BIN" ]; then
    GOT="$(env -u LD_PRELOAD TMPDIR="${TMPDIR:-$PREFIX/tmp}" \
        "$LD" --library-path "$LIB" "$BIN" --version 2>&1 | head -1)"
    case "$GOT" in
        *"v$EXPECT"*) echo "PASS  version: $GOT" ;;
        *)            echo "FAIL  version: ${GOT:-<no output>} (expected v$EXPECT)"; FAIL=$((FAIL+1)) ;;
    esac
else
    echo "SKIP  version (loader or binary missing)"
fi
echo

echo "-- Launcher hygiene"
if grep -q 'unset LD_PRELOAD' "$LAUNCHER" 2>/dev/null; then
    echo "PASS  launcher unsets LD_PRELOAD"
else
    echo "FAIL  launcher does not unset LD_PRELOAD (glibc loader will abort)"; FAIL=$((FAIL+1))
fi
echo

echo "-- Coexistence"
if command -v hermes >/dev/null 2>&1; then
    printf 'INFO  Hermes Agent: %s\n' "$(hermes --version 2>/dev/null | head -1)"
    echo "PASS  Hermes present; it is bionic/Termux-native and does not use $PREFIX/glibc"
else
    echo "INFO  Hermes Agent not installed (not required)"
fi
if pgrep -af 'opencode-2.* serve --service' >/dev/null 2>&1; then
    echo "INFO  running opencode service(s):"
    pgrep -af 'opencode-2.* serve --service' | sed 's/^/      /'
fi
echo

if [ "$FAIL" -eq 0 ]; then echo "RESULT: all checks passed"; else echo "RESULT: $FAIL check(s) failed"; fi
exit "$FAIL"