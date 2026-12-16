#!/usr/bin/env bash
# DOCXA OpenCode Termux — end-to-end tests for the update system.
#
#   bash scripts/test-update-system.sh
#
# Everything here runs for real, in a throwaway prefix: an existing OpenCode installation is
# simulated, the package is adopted, updated from the published GitHub release, upgraded from a
# locally built newer package, rolled back, and pushed through the failure paths.
#
# Nothing outside the temporary directory is touched. Set DOCXA_KEEP_TEST_DIR=1 to keep it.
# Exit status is the number of failed checks (0 = all passed).
#
# Requirements: network access to api.github.com and github.com for the published-release case.
set -u

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLI_SRC="$REPO/docxa-opencode"
PKGVER="$(head -n1 "$REPO/VERSION" | tr -d '[:space:]')"
OLD="0.9.0"          # pretend the sandbox is on an older package
FAKE="99.0.0"        # a locally built package newer than anything published
S="${DOCXA_TEST_DIR:-$(mktemp -d)}"
SBX="$S/sandbox"

PASS=0; FAIL=0
chk()   { if [ "$2" = "$3" ]; then printf '  PASS  %s\n' "$1"; PASS=$((PASS+1));
          else printf '  FAIL  %s\n        expected: %s\n        actual:   %s\n' "$1" "$2" "$3"; FAIL=$((FAIL+1)); fi; }
hdr()   { printf '\n=== %s ===\n' "$*"; }
chk_has() {  # chk_has <label> <text-that-must-appear> <haystack>
    if printf '%s' "$3" | grep -qi -- "$2"; then printf '  PASS  %s\n' "$1"; PASS=$((PASS+1));
    else printf '  FAIL  %s\n        wanted /%s/ in:\n%s\n' "$1" "$2" "$3"; FAIL=$((FAIL+1)); fi; }
chk_not_has() {  # chk_not_has <label> <text-that-must-NOT-appear> <haystack>
    if printf '%s' "$3" | grep -qi -- "$2"; then printf '  FAIL  %s\n        /%s/ should not appear in:\n%s\n' "$1" "$2" "$3"; FAIL=$((FAIL+1));
    else printf '  PASS  %s\n' "$1"; PASS=$((PASS+1)); fi; }
h()     { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }
field() { sed -n "s/.*\"$2\": \"\{0,1\}\([^\",]*\)\"\{0,1\}.*/\1/p" "$1" | head -n1; }

cleanup() { [ "${DOCXA_KEEP_TEST_DIR:-0}" = "1" ] || rm -rf "$S"; }
trap cleanup EXIT

rm -rf "$S"; mkdir -p "$SBX/bin" "$SBX/lib/opencode-226"

# ---- simulate an existing OpenCode installation that DOCXA did not install
cat >"$SBX/bin/opencode" <<'EOF'
#!/data/data/com.termux/files/usr/bin/bash
BIN="$PREFIX/lib/opencode-226/opencode"
PORT="${OPENCODE_PORT:-43197}"
run() { exec "$BIN" "$@"; }
run "$@"
EOF
printf 'FAKE-OPENCODE-BINARY\n' >"$SBX/lib/opencode-226/opencode"
chmod 0755 "$SBX/bin/opencode" "$SBX/lib/opencode-226/opencode"
ln -s "$PREFIX/glibc" "$SBX/glibc"
LAUNCHER="$(h "$SBX/bin/opencode")"
BINARY="$(h "$SBX/lib/opencode-226/opencode")"
STATE="$SBX/etc/docxa-opencode/state.json"

# =================================================================== 1. adoption
hdr "1. --cli-only adoption of an existing installation"
bash "$REPO/install-opencode-termux.sh" --prefix "$SBX" --cli-only >"$S/1.log" 2>&1
chk "installer exit code" 0 $?
grep -q "not written by DOCXA" "$S/1.log" && chk "foreign launcher recognised" yes yes || chk "foreign launcher recognised" yes no
chk "CLI installed"          yes "$([ -x "$SBX/bin/docxa-opencode" ] && echo yes || echo no)"
chk "package version"        "$PKGVER" "$(cat "$SBX/etc/docxa-opencode/VERSION")"
chk "state written"          "$PKGVER" "$(field "$STATE" docxa_package_version)"
chk "launcher not managed"   false "$(field "$STATE" launcher_managed)"
chk "launcher untouched"     "$LAUNCHER" "$(h "$SBX/bin/opencode")"
chk "OpenCode binary untouched" "$BINARY" "$(h "$SBX/lib/opencode-226/opencode")"
chk "no OpenCode binary written" "" "$(ls "$SBX/lib" | grep -v '^opencode-226$')"

# =================================================================== 2. status/verify/check
hdr "2. status, verify, check"
"$SBX/bin/docxa-opencode" status --prefix "$SBX" >"$S/2status.log" 2>&1
chk "status exit" 0 $?
grep -q "DOCXA package:     $PKGVER" "$S/2status.log" && chk "status shows the package version" yes yes || chk "status shows the package version" yes no
grep -q "not DOCXA-managed" "$S/2status.log" && chk "status flags the foreign launcher" yes yes || chk "status flags the foreign launcher" yes no
"$SBX/bin/docxa-opencode" verify --prefix "$SBX" >"$S/2verify.log" 2>&1
chk "verify exit" 0 $?
"$SBX/bin/docxa-opencode" check --prefix "$SBX" >"$S/2check.log" 2>&1
chk "check exit (up to date)" 0 $?

# =================================================================== 3. real update
hdr "3. real update from the published GitHub release"
printf '%s\n' "$OLD" >"$SBX/etc/docxa-opencode/VERSION"
sed -i "s/\"docxa_package_version\": \"[^\"]*\"/\"docxa_package_version\": \"$OLD\"/" "$STATE"
printf 'my local changelog note\n' >>"$SBX/etc/docxa-opencode/CHANGELOG.md"
printf 'CHANNEL=stable\nAUTO_CHECK=1\n' >"$SBX/etc/docxa-opencode/docxa-opencode.conf"
CONF="$(h "$SBX/etc/docxa-opencode/docxa-opencode.conf")"

"$SBX/bin/docxa-opencode" update --prefix "$SBX" >"$S/3.log" 2>&1
chk "update exit" 0 $?
chk "saw the old package version" yes "$(grep -q "installed package: $OLD" "$S/3.log" && echo yes || echo no)"
chk "resolved $PKGVER from GitHub" yes "$(grep -q "target package:    $PKGVER" "$S/3.log" && echo yes || echo no)"
chk "checksum verified"            yes "$(grep -qi "sha256 verified" "$S/3.log" && echo yes || echo no)"
chk "local edit detected"          yes "$(grep -q "you edited CHANGELOG.md" "$S/3.log" && echo yes || echo no)"
chk "reports OpenCode untouched"   yes "$(grep -q "OpenCode was not modified" "$S/3.log" && echo yes || echo no)"
chk "package now $PKGVER"          "$PKGVER" "$(cat "$SBX/etc/docxa-opencode/VERSION")"
chk "state now $PKGVER"            "$PKGVER" "$(field "$STATE" docxa_package_version)"
chk "last_updated_from"            "$OLD"    "$(field "$STATE" last_updated_from)"
chk "CLI reports $PKGVER"          "$PKGVER" "$("$SBX/bin/docxa-opencode" --version-cli)"
chk "config preserved"             "$CONF"   "$(h "$SBX/etc/docxa-opencode/docxa-opencode.conf")"
chk "in-progress marker cleared"   ""        "$(field "$STATE" update_in_progress)"
chk "launcher untouched"           "$LAUNCHER" "$(h "$SBX/bin/opencode")"
chk "OpenCode binary untouched"    "$BINARY"   "$(h "$SBX/lib/opencode-226/opencode")"
BK="$(ls -1 "$SBX/etc/docxa-opencode/backups" | head -n1)"
chk "edited file backed up"        yes "$([ -f "$SBX/etc/docxa-opencode/backups/$BK/files/CHANGELOG.md" ] && echo yes || echo no)"
chk "backup has the user's text"   yes "$(grep -q 'my local changelog note' "$SBX/etc/docxa-opencode/backups/$BK/files/CHANGELOG.md" 2>/dev/null && echo yes || echo no)"
chk "pre-update state backed up"   yes "$([ -f "$SBX/etc/docxa-opencode/backups/$BK/state.json" ] && echo yes || echo no)"
chk "pre-update hashes backed up"  yes "$([ -f "$SBX/etc/docxa-opencode/backups/$BK/managed.sha256" ] && echo yes || echo no)"

hdr "3b. update again -> nothing to do"
"$SBX/bin/docxa-opencode" update --prefix "$SBX" >"$S/3b.log" 2>&1
chk "no-op update exit" 0 $?
chk "says already current" yes "$(grep -q "already at DOCXA package $PKGVER" "$S/3b.log" && echo yes || echo no)"
chk "no-op changed nothing" "$PKGVER" "$(cat "$SBX/etc/docxa-opencode/VERSION")"

# =================================================================== 4. check finds an update
hdr "4. check reports an available update"
printf '%s\n' "$OLD" >"$SBX/etc/docxa-opencode/VERSION"
sed -i "s/\"docxa_package_version\": \"[^\"]*\"/\"docxa_package_version\": \"$OLD\"/" "$STATE"
"$SBX/bin/docxa-opencode" check --prefix "$SBX" >"$S/4.log" 2>&1
chk "check exit 10" 10 $?
chk "says update available" yes "$(grep -q "update available" "$S/4.log" && echo yes || echo no)"
printf '%s\n' "$PKGVER" >"$SBX/etc/docxa-opencode/VERSION"
sed -i "s/\"docxa_package_version\": \"[^\"]*\"/\"docxa_package_version\": \"$PKGVER\"/" "$STATE"

# =================================================================== 5. newer package, offline
hdr "5. offline upgrade to a locally built newer package ($FAKE)"
B="$S/build"; rm -rf "$B"; mkdir -p "$B/root"
( cd "$REPO" && for f in docxa-opencode VERSION versions.tsv install-opencode-termux.sh CHANGELOG.md \
      README.md LICENSE THIRD-PARTY-NOTICES.md launcher/opencode.template scripts/verify-install.sh \
      scripts/release.sh docs/GLIBC.md docs/VERSIONS.md docs/UPDATES.md docs/RELEASING.md \
      docs/ORIGINAL-README.md; do
    mkdir -p "$B/root/$(dirname "$f")"; cp -p "$f" "$B/root/$f"; done )
printf '%s\n' "$FAKE" >"$B/root/VERSION"
sed -i 's/^PKG_VERSION="[^"]*"/PKG_VERSION="'"$FAKE"'"/' "$B/root/docxa-opencode"
printf '\n## [%s] — synthetic test build\n' "$FAKE" >>"$B/root/CHANGELOG.md"
( cd "$B/root" && tar -czf "$B/pkg.tar.gz" --transform "s,^,docxa-opencode-$FAKE/," . )
SHA="$(h "$B/pkg.tar.gz")"
"$SBX/bin/docxa-opencode" update --prefix "$SBX" --offline-tarball "$B/pkg.tar.gz" \
    --release-version "$FAKE" --sha256 "$SHA" >"$S/5.log" 2>&1
chk "offline upgrade exit" 0 $?
chk "package now $FAKE" "$FAKE" "$(cat "$SBX/etc/docxa-opencode/VERSION")"
chk "CLI now $FAKE"     "$FAKE" "$("$SBX/bin/docxa-opencode" --version-cli)"
chk "launcher untouched" "$LAUNCHER" "$(h "$SBX/bin/opencode")"
chk "binary untouched"   "$BINARY"   "$(h "$SBX/lib/opencode-226/opencode")"
"$SBX/bin/docxa-opencode" verify --prefix "$SBX" >"$S/5v.log" 2>&1
chk "verify after upgrade" 0 $?

# =================================================================== 6. rollback
hdr "6. rollback"
"$SBX/bin/docxa-opencode" rollback --prefix "$SBX" >"$S/6.log" 2>&1
chk "rollback exit" 0 $?
chk "rolled back to $PKGVER" "$PKGVER" "$(cat "$SBX/etc/docxa-opencode/VERSION")"
chk "config intact after rollback" "CHANNEL=stable" "$(head -n1 "$SBX/etc/docxa-opencode/docxa-opencode.conf")"
chk "launcher untouched by rollback" "$LAUNCHER" "$(h "$SBX/bin/opencode")"

# =================================================================== 7. failure paths
hdr "7. failure paths"
: >"$S/7.log"
DOCXA_API_BASE="http://127.0.0.1:9" DOCXA_RAW_BASE="http://127.0.0.1:9" \
  "$SBX/bin/docxa-opencode" update --prefix "$SBX" --force >>"$S/7.log" 2>&1
chk "unreachable API -> exit 2" 2 $?
chk "unreachable API wrote nothing" "$PKGVER" "$(cat "$SBX/etc/docxa-opencode/VERSION")"

printf 'not a real tarball\n' >"$S/bad.tar.gz"
"$SBX/bin/docxa-opencode" update --prefix "$SBX" --force --offline-tarball "$S/bad.tar.gz" \
  --release-version 98.0.0 --sha256 "$(printf '0%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64)" >>"$S/7.log" 2>&1
chk "not-a-tarball -> exit 1" 1 $?
chk "not-a-tarball named the cause" yes "$(grep -q "not a valid gzip" "$S/7.log" && echo yes || echo no)"
chk "not-a-tarball changed nothing" "$PKGVER" "$(cat "$SBX/etc/docxa-opencode/VERSION")"

"$SBX/bin/docxa-opencode" update --prefix "$SBX" --force --offline-tarball "$B/pkg.tar.gz" \
  --release-version 98.0.0 --sha256 "$(printf '1%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64)" >>"$S/7.log" 2>&1
chk "tampered payload -> exit 1" 1 $?
chk "sha256 mismatch reported" yes "$(grep -q "sha256 mismatch" "$S/7.log" && echo yes || echo no)"
chk "tampered payload changed nothing" "$PKGVER" "$(cat "$SBX/etc/docxa-opencode/VERSION")"

BROKEN="$S/broken"; rm -rf "$BROKEN"; cp -a "$B/root" "$BROKEN"
printf '99.0.1\n' >"$BROKEN/VERSION"
sed -i 's/^PKG_VERSION="[^"]*"/PKG_VERSION="99.0.1"/' "$BROKEN/docxa-opencode"
printf 'if [ -z "$x" ; then\n' >"$BROKEN/scripts/verify-install.sh"
( cd "$BROKEN" && tar -czf "$S/broken.tar.gz" --transform 's,^,docxa-opencode-99.0.1/,' . )
BSHA="$(h "$S/broken.tar.gz")"
"$SBX/bin/docxa-opencode" update --prefix "$SBX" --force --offline-tarball "$S/broken.tar.gz" \
  --release-version 99.0.1 --sha256 "$BSHA" >>"$S/7.log" 2>&1
chk "broken payload script -> exit 1" 1 $?
chk "syntax check caught it" yes "$(grep -q "failed a syntax check" "$S/7.log" && echo yes || echo no)"
chk "broken payload changed nothing" "$PKGVER" "$(cat "$SBX/etc/docxa-opencode/VERSION")"

( exec 9>>"$SBX/etc/docxa-opencode/.lock"; flock -n 9 || exit 1; printf 'held\n' >&9; sleep 6 ) &
LOCKPID=$!
sleep 1
"$SBX/bin/docxa-opencode" update --prefix "$SBX" --force >>"$S/7.log" 2>&1
chk "concurrent update -> exit 3" 3 $?
chk "lock contention reported" yes "$(grep -q "already running" "$S/7.log" && echo yes || echo no)"
wait "$LOCKPID" 2>/dev/null

# =================================================================== 8. interruption
hdr "8. interrupted update is detected and repairable"
sed -i 's/"update_in_progress": "[^"]*"/"update_in_progress": "99.0.0"/' "$STATE"
"$SBX/bin/docxa-opencode" verify --prefix "$SBX" >"$S/8.log" 2>&1
chk "verify fails on interrupted state" 1 $?
chk "verify names the interruption" yes "$(grep -q "interrupted" "$S/8.log" && echo yes || echo no)"
"$SBX/bin/docxa-opencode" update --prefix "$SBX" --force --offline-tarball "$B/pkg.tar.gz" \
  --release-version "$FAKE" --sha256 "$SHA" >"$S/8b.log" 2>&1
chk "repair update exit" 0 $?
chk "in-progress marker cleared" "" "$(field "$STATE" update_in_progress)"
"$SBX/bin/docxa-opencode" verify --prefix "$SBX" >"$S/8c.log" 2>&1
chk "verify healthy after repair" 0 $?

# =================================================================== 9. dry run
hdr "9. dry run changes nothing"
BEFORE="$(h "$SBX/etc/docxa-opencode/VERSION")"
"$SBX/bin/docxa-opencode" update --prefix "$SBX" --force --dry-run --offline-tarball "$B/pkg.tar.gz" \
  --release-version "$FAKE" --sha256 "$SHA" >"$S/9.log" 2>&1
chk "dry run exit" 0 $?
chk "dry run changed nothing" "$BEFORE" "$(h "$SBX/etc/docxa-opencode/VERSION")"
chk "dry run says so" yes "$(grep -q "nothing was changed" "$S/9.log" && echo yes || echo no)"

# =================================================================== 10. release safety
hdr "10. release tooling refuses to reuse a published version"
( cd "$REPO" && bash scripts/release.sh "$PKGVER" --dry-run ) >"$S/10.log" 2>&1
chk "duplicate tag refused" 1 $?
chk "duplicate tag explained" yes "$(grep -q "already exists" "$S/10.log" && echo yes || echo no)"

# =================================================================== 11. --with-opencode
# Network- and disk-heavy (~130 MB download, ~256 MB installed), so it is opt-in.
if [ "${DOCXA_TEST_WITH_OPENCODE:-0}" = "1" ]; then
    hdr "11. --with-opencode installs an OpenCode build in the sandbox"
    WO="$S/wo"; rm -rf "$WO"; mkdir -p "$WO/bin"; ln -s "$PREFIX/glibc" "$WO/glibc"
    bash "$REPO/install-opencode-termux.sh" --prefix "$WO" --cli-only >"$S/11i.log" 2>&1
    "$WO/bin/docxa-opencode" update --prefix "$WO" --force --with-opencode 2.5.1 >"$S/11.log" 2>&1
    chk "with-opencode exit" 0 $?
    chk "OpenCode binary installed"      yes "$([ -f "$WO/lib/opencode-251/opencode" ] && echo yes || echo no)"
    chk "launcher points at opencode-251" opencode-251 "$(sed -n 's|.*lib/\(opencode-[0-9]*\)/opencode.*|\1|p' "$WO/bin/opencode" | head -1)"
    chk "state records OpenCode 2.5.1"   2.5.1 "$(field "$WO/etc/docxa-opencode/state.json" opencode_version)"
    chk "state marks the launcher managed" true "$(field "$WO/etc/docxa-opencode/state.json" launcher_managed)"
    chk "verify in the sandbox" 0 "$("$WO/bin/docxa-opencode" verify --prefix "$WO" >/dev/null 2>&1; echo $?)"
    SVCPID="$(ps -eo pid,args 2>/dev/null | awk '/opencode-251\/opencode serve --service/ && !/awk/ {print $1; exit}')"
    [ -n "$SVCPID" ] && kill "$SVCPID" 2>/dev/null
    sleep 1
fi

# =================================================================== 12. argument validation
hdr "12. bad input is rejected with a readable message"
B="$S/bad"; mkdir -p "$B/bin"
run_bad() {  # run_bad <label> <expected-exit> <expected-text> <args...>
    local label="$1" want="$2" text="$3" out rc; shift 3
    out="$("$CLI_SRC" "$@" 2>&1)"; rc=$?
    chk "$label -> exit $want" "$want" "$rc"
    chk_has "$label named the cause" "$text" "$out"
}
run_bad "package version 'banana'"    1 "not a version"   update --prefix "$B" --version banana --dry-run
run_bad "with-opencode 'nope'"        1 "not a version"   update --prefix "$B" --with-opencode nope --dry-run
run_bad "unknown option"              1 "unknown option"  update --prefix "$B" --nonsense
run_bad "unknown command"             1 "unknown command" frobnicate
run_bad "update, nothing installed"  20 "not installed"  update --prefix "$B"
run_bad "rollback, nothing installed" 20 "not installed" rollback --prefix "$B"
chk "nothing was created" "" "$(find "$B" -mindepth 1 ! -name bin)"

# ======================================== 13. installer detects an existing install
hdr "13. the installer detects an existing installation instead of reinstalling"
D="$S/detect"; mkdir -p "$D/bin"; ln -sfn "$PREFIX/glibc" "$D/glibc"
bash "$REPO/install-opencode-termux.sh" --prefix "$D" --cli-only </dev/null >"$S/13a.log" 2>&1
chk "sandbox primed with package files" 0 $?
"$CLI_SRC" update --prefix "$D" --version 1.0.0 --force >>"$S/13a.log" 2>&1
chk "pinned the sandbox to package 1.0.0" "1.0.0" "$(field "$D/etc/docxa-opencode/state.json" docxa_package_version)"
before="$(h "$D/bin/docxa-opencode")"
out="$(bash "$REPO/install-opencode-termux.sh" --prefix "$D" </dev/null 2>&1)"; rc=$?
chk "installer exit" 0 "$rc"
chk_has "installer reported the existing installation" "Existing installation detected" "$out"
chk_has "installer found the update"                   "DOCXA package update available"  "$out"
chk_has "installer did not update without a terminal"  "stdin is not a terminal"        "$out"
chk "nothing was installed or changed" "$before" "$(h "$D/bin/docxa-opencode")"
chk "still the old package version" "1.0.0" "$(field "$D/etc/docxa-opencode/state.json" docxa_package_version)"

# ======================================== 14. standalone bootstrap (direct curl)
hdr "14. a lone install-opencode-termux.sh bootstraps the repository"
LONE="$S/lone"; rm -rf "$LONE"; mkdir -p "$LONE/home"
cp "$REPO/install-opencode-termux.sh" "$LONE/home/install-opencode-termux.sh"   # as downloaded by curl
chk "only one file is present" "1" "$(ls -A "$LONE/home" | wc -l | tr -d ' ')"
out="$(cd "$LONE/home" && HOME="$LONE/home" bash ./install-opencode-termux.sh \
        --prefix "$LONE/sbx" --cli-only </dev/null 2>&1)"; rc=$?
chk "standalone install exit" 0 "$rc"
chk_has "it said the repository was missing" "downloaded on its own" "$out"
chk_has "it fetched the repository"          "repository ready"      "$out"
chk "package installed from the fetched copy" yes \
    "$([ -f "$S/lone/sbx/etc/docxa-opencode/VERSION" ] && echo yes || echo no)"
chk "updater CLI installed" yes \
    "$([ -x "$S/lone/sbx/bin/docxa-opencode" ] && echo yes || echo no)"
chk "repository cached for next time" yes \
    "$([ -f "$LONE/sbx/var/lib/docxa-opencode/src/versions.tsv" ] && echo yes || echo no)"
out="$(cd "$LONE/home" && HOME="$LONE/home" bash ./install-opencode-termux.sh \
        --prefix "$LONE/sbx" --cli-only </dev/null 2>&1)"
chk_has "second run reuses the cache (no second download)" "no download needed" "$out"

# ============== 15. custom prefix with no GLIBC runtime (bundled payload snapshot)
# The full case downloads the v2.1.4 payload (~236 MB, cached afterwards), so it is
# opt-in; 15b covers the same fallback's diagnostics without any download.
hdr "15. a custom prefix with no GLIBC runtime gets the payload's bundled snapshot"
G="$S/bundled"; rm -rf "$G"; mkdir -p "$G/bin" "$G/home"
chk "sandbox really has no glibc runtime" "" "$(ls -A "$G" | grep -x glibc || true)"
out="$(HOME="$G/home" bash "$REPO/install-opencode-termux.sh" --prefix "$G" --version 2.1.4 \
        </dev/null 2>&1)"; rc=$?
if [ "${DOCXA_TEST_BUNDLED:-0}" = "1" ]; then
    chk "bundled install exit" 0 "$rc"
    chk_has "it explained why it fell back"      "no usable GLIBC runtime here"        "$out"
    chk_has "it said it fetches the payload"     "fetching the v2.1.4 payload first"   "$out"
    chk_not_has "the old dead end is gone"       "bundled runtime requested but no repo-release payload" "$out"
    chk "loader came from the payload" yes "$([ -x "$G/glibc/bin/ld.so" ] && echo yes || echo no)"
    chk "libc came from the payload"   yes "$([ -f "$G/glibc/lib/libc.so.6" ] && echo yes || echo no)"
    chk "OpenCode version recorded"  "2.1.4" "$(field "$G/etc/docxa-opencode/state.json" opencode_version)"
    chk "launcher installed"         yes "$([ -x "$G/bin/opencode" ] && echo yes || echo no)"
    chk "the installed build runs" "opencode v2.1.4" \
        "$(PREFIX="$G" OPENCODE_PORT=43391 timeout 120 "$G/bin/opencode" --version 2>&1 | head -1)"
    BPID="$(ps -eo pid,args 2>/dev/null | awk '/opencode-214\/opencode serve --service/ && !/awk/ {print $1; exit}')"
    [ -n "$BPID" ] && kill "$BPID" 2>/dev/null
    sleep 1
else
    chk "skipped (set DOCXA_TEST_BUNDLED=1 to run the real 236 MB payload case)" 0 0
fi

hdr "15b. the bundled fallback explains an unusable payload"
# Run the copy on its own, so no payload can be found next to the script: the only
# candidate left is the damaged one in the cache.
G2="$S/bundled-bad"; rm -rf "$G2"; mkdir -p "$G2/bin" "$G2/home" "$G2/home/.cache/opencode-termux"
cp "$REPO/install-opencode-termux.sh" "$G2/home/install-opencode-termux.sh"
head -c 4096 /dev/urandom >"$G2/home/.cache/opencode-termux/opencode-termux-backup-20261102-152451.tar.gz"
out="$(cd "$G2/home" && HOME="$G2/home" bash ./install-opencode-termux.sh --prefix "$G2" \
        --version 2.1.4 </dev/null 2>&1)"; rc=$?
chk "refuses to install" 1 "$rc"
chk_has "names the unusable payload"   "not a complete gzip archive" "$out"
chk_has "says how to recover"          "Delete it and re-run"        "$out"
chk_not_has "no mystery message"       "bundled runtime requested but no repo-release payload" "$out"
chk "no package files were installed" "no" "$([ -d "$G2/etc" ] && echo yes || echo no)"
chk "no OpenCode was installed"       "no" "$([ -d "$G2/lib" ] && echo yes || echo no)"

# ======================================== 16. OpenCode version detection
# A second, independent version stream: the package can be current while OpenCode
# is behind, and that must be reported instead of "everything is up to date".
hdr "16. the updater sees OpenCode as well as the DOCXA package"
O="$S/octest"; rm -rf "$O"; mkdir -p "$O/bin" "$O/etc/docxa-opencode"
cp "$CLI_SRC" "$O/bin/docxa-opencode"; chmod +x "$O/bin/docxa-opencode"
cp "$REPO/versions.tsv" "$O/etc/docxa-opencode/versions.tsv"
printf '%s\n' "$PKGVER" >"$O/etc/docxa-opencode/VERSION"
printf '#!/bin/sh\necho "opencode v2.1.4"\n' >"$O/bin/opencode"; chmod +x "$O/bin/opencode"
LOCALCLI="$O/bin/docxa-opencode"
cat >"$O/etc/docxa-opencode/state.json" <<EOF
{
  "docxa_package_version": "$PKGVER",
  "opencode_version": "2.1.4",
  "bin_subdir": "opencode-214",
  "port": "43197",
  "launcher_managed": false,
  "launcher_sha256": "",
  "prefix": "$O",
  "installed_at": "2026-01-01T00:00:00Z",
  "updated_at": "2026-01-01T00:00:00Z",
  "last_check": "2026-01-01T00:00:00Z",
  "update_in_progress": "",
  "last_updated_from": "$PKGVER"
}
EOF
H0="$(h "$O/bin/opencode")"
out="$("$LOCALCLI" check --prefix "$O" 2>&1)"; rc=$?
chk "check exit with an OpenCode update" 10 "$rc"
chk_has "names the OpenCode upgrade"      "OpenCode v2.1.4 → v2.5.1" "$out"
chk_has "still reports the package stream" "DOCXA package"             "$out"
chk_has "says how to apply it"            "update-opencode"            "$out"
j="$("$LOCALCLI" check --prefix "$O" --json 2>&1)"
chk_has "check --json has the opencode block" \
    '"opencode":{"installed":"2.1.4","latest":"2.5.1","update":true}' "$j"
out="$("$LOCALCLI" status --prefix "$O" 2>&1)"
chk_has "status shows the available upgrade" "OpenCode update available: v2.1.4 → v2.5.1" "$out"
out="$("$LOCALCLI" versions --prefix "$O" 2>&1)"
chk_has "versions marks the newest build" "newest" "$out"

hdr "16b. an unlisted build is refused, and nothing is guessed"
out="$("$LOCALCLI" update-opencode 9.9.9 --prefix "$O" 2>&1)"; rc=$?
chk "unlisted version refused" 1 "$rc"
chk_has "explains the manifest"          "not in the compatibility manifest" "$out"
chk_has "lists what is compatible"       "v2.1.4 v2.5.1"                     "$out"
out="$("$LOCALCLI" update-opencode --dry-run --prefix "$O" 2>&1)"
chk_has "dry run says what it would do"  "would install OpenCode v2.5.1"      "$out"
chk "dry run changed nothing" "$H0" "$(h "$O/bin/opencode")"
out="$("$LOCALCLI" update-opencode 2.1.4 --prefix "$O" 2>&1)"
chk_has "asking for the active build is a no-op" "already v2.1.4" "$out"
chk "still the same launcher" "$H0" "$(h "$O/bin/opencode")"

hdr "16c. re-running the installer reports both streams"
out="$(cd "$O" && bash "$REPO/install-opencode-termux.sh" --prefix "$O" </dev/null 2>&1)"; rc=$?
chk "installer exit" 0 "$rc"
chk_has "reports the OpenCode upgrade"   "OpenCode update available: v2.1.4 → v2.5.1" "$out"
chk_has "offers it explicitly"            "Would you like to update OpenCode now"      "$out"
chk_has "does not apply it unattended"    "stdin is not a terminal"                    "$out"
chk_has "reports the package separately"  "is the newest published release"            "$out"
chk_not_has "never claims everything is current" "Everything is up to date"             "$out"
chk "no launcher change" "$H0" "$(h "$O/bin/opencode")"
chk "no OpenCode build was installed" no "$([ -d "$O/lib" ] && echo yes || echo no)"

# ======================================== 17. real OpenCode upgrade (opt-in)
hdr "17. OpenCode upgrade keeps the old build and switches after verifying"
if [ "${DOCXA_TEST_UPGRADE:-0}" = "1" ] && [ -x "$PREFIX/glibc/bin/ld.so" ]; then
    U="$S/upgrade"; rm -rf "$U"; mkdir -p "$U/home/.config/opencode"
    ln -s "$PREFIX/glibc" "$U/glibc"
    printf '{"apiKey":"keep-me","model":"x"}\n' >"$U/home/.config/opencode/config.json"
    CFG="$(h "$U/home/.config/opencode/config.json")"
    HOME="$U/home" bash "$REPO/install-opencode-termux.sh" --prefix "$U" --version 2.1.4 \
        >"$U/install.log" 2>&1
    chk "2.1.4 installed" "opencode v2.1.4" \
        "$(PREFIX="$U" HOME="$U/home" "$U/bin/opencode" --version 2>&1 | head -1)"
    out="$("$U/bin/docxa-opencode" check --prefix "$U" 2>&1)"; rc=$?
    chk "detects the newer build" 10 "$rc"
    "$U/bin/docxa-opencode" update-opencode --prefix "$U" >"$U/up.log" 2>&1; rc=$?
    chk "upgrade exit" 0 "$rc"
    chk "launcher now on 2.5.1" "opencode v2.5.1" \
        "$(PREFIX="$U" HOME="$U/home" "$U/bin/opencode" --version 2>&1 | head -1)"
    chk "old build preserved"      yes "$([ -x "$U/lib/opencode-214/opencode" ] && echo yes || echo no)"
    chk "new build in its own dir" yes "$([ -x "$U/lib/opencode-251/opencode" ] && echo yes || echo no)"
    chk "state records 2.5.1" "2.5.1" "$(field "$U/etc/docxa-opencode/state.json" opencode_version)"
    chk "previous launcher backed up" 1 "$(ls "$U"/bin/opencode.bak-* 2>/dev/null | wc -l | tr -d ' ')"
    chk "config untouched" "$CFG" "$(h "$U/home/.config/opencode/config.json")"
    "$U/bin/docxa-opencode" update-opencode 2.1.4 --prefix "$U" >"$U/back.log" 2>&1
    chk "switch back works" "opencode v2.1.4" \
        "$(PREFIX="$U" HOME="$U/home" "$U/bin/opencode" --version 2>&1 | head -1)"
    chk "both builds still there" 2 "$(ls -d "$U"/lib/opencode-*/opencode 2>/dev/null | wc -l | tr -d ' ')"
    chk "config still untouched" "$CFG" "$(h "$U/home/.config/opencode/config.json")"
else
    chk "skipped (set DOCXA_TEST_UPGRADE=1 to install and upgrade real OpenCode builds)" 0 0
fi

# ======================================== 18. the package directory stays self-contained
# The OpenCode install path runs $PREFIX/etc/docxa-opencode/install-opencode-termux.sh.
# If the CLI is missing from that directory, the installer decides it was downloaded
# on its own and replaces the package with the published one.
hdr "18. a package update keeps the package directory self-contained"
D="$S/selfcontained"; rm -rf "$D"; mkdir -p "$D/bin" "$D/etc/docxa-opencode"
cp "$CLI_SRC" "$D/bin/docxa-opencode"; chmod +x "$D/bin/docxa-opencode"
cp "$REPO/versions.tsv" "$REPO/VERSION" "$D/etc/docxa-opencode/"
printf '#!/bin/sh\necho "opencode v2.1.4"\n' >"$D/bin/opencode"; chmod +x "$D/bin/opencode"
cat >"$D/etc/docxa-opencode/state.json" <<EOF
{
  "docxa_package_version": "1.0.0",
  "opencode_version": "2.1.4",
  "bin_subdir": "opencode-214",
  "port": "43197",
  "launcher_managed": false,
  "launcher_sha256": "",
  "prefix": "$D",
  "installed_at": "2026-01-01T00:00:00Z",
  "updated_at": "2026-01-01T00:00:00Z",
  "last_check": "2026-01-01T00:00:00Z",
  "update_in_progress": "",
  "last_updated_from": "1.0.0"
}
EOF
out="$("$D/bin/docxa-opencode" update --prefix "$D" --force --no-opencode 2>&1)"; rc=$?
chk "update exit" 0 "$rc"
chk "CLI installed into the package directory" yes \
    "$([ -f "$D/etc/docxa-opencode/docxa-opencode" ] && echo yes || echo no)"
chk_has "package version applied" "applied" "$out"
out="$(cd "$D/etc/docxa-opencode" && bash ./install-opencode-termux.sh --cli-only --prefix "$D" 2>&1)"
chk_not_has "the package directory is not treated as a lone download" "downloaded on its own" "$out"
chk_not_has "and is not called incomplete"                          "is incomplete"       "$out"
chk "no bootstrap checkout was made" no "$([ -d "$D/var/lib/docxa-opencode/src" ] && echo yes || echo no)"

printf '\n================ SUMMARY ================\n'
printf 'PASS: %s   FAIL: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] && printf 'RESULT: all checks passed\n' || printf 'RESULT: %s failure(s)\n' "$FAIL"
exit "$FAIL"