#!/bin/sh
# test.sh - self-test for the save-space scripts. Uses a temp HOME and forces
# SS_TRASH_METHOD=holding-dir, so the real Trash is never touched.
# Run: sh test.sh   (or dash test.sh). Scripts run under $SS_TEST_SH (default sh).
set -u
HERE=$(cd -P -- "$(dirname -- "$0")" && pwd -P)
SH=${SS_TEST_SH:-sh}
T=$(mktemp -d "${TMPDIR:-/tmp}/save-space.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT
HOME=$T/home
export HOME
SS_TRASH_METHOD=holding-dir
export SS_TRASH_METHOD
TAB=$(printf '\t')
NL='
'
PASS=0
FAILN=0
ok() { PASS=$((PASS + 1)); }
bad() {
    FAILN=$((FAILN + 1))
    printf 'FAIL: %s\n' "$1"
}
check() { # check NAME CMD ARGS... (passes when CMD succeeds)
    _n=$1
    shift
    if "$@"; then ok; else bad "$_n"; fi
}
eq() { if [ "$2" = "$3" ]; then ok; else bad "$1 (got '$2', want '$3')"; fi; }
has() { case $2 in *"$3"*) ok ;; *) bad "$1 (missing '$3' in: $2)" ;; esac; }
hasnt() { case $2 in *"$3"*) bad "$1 (unexpected '$3')" ;; *) ok ;; esac; }

mkdir -p "$HOME" "$T/data/sub dir" "$T/data/.hidden" "$T/data2" "$T/outside" \
    "$T/data/proj/.git" "$T/data/Pics.photoslibrary" "$T/data/keys"
printf 'aaaaaaaa' >"$T/data/plain file"
printf 'bb' >"$T/data/sub dir/tab${TAB}name"
printf 'c' >"$T/data/new${NL}line"
printf 'hh' >"$T/data/.hidden/h"
printf 'old' >"$T/data/old file"
touch -t 202001010000 "$T/data/old file"
printf 'x' >"$T/data/proj/.git/config"
printf 'x' >"$T/data/Pics.photoslibrary/a.jpg"
printf 'x' >"$T/data/keys/server.pem"
printf 'x' >"$T/data2/f"
printf 'x' >"$T/outside/f"
printf 'target' >"$T/outside/target"
ln -s "$T/outside/target" "$T/data/link"
mkdir -p "$HOME/.ssh"
printf 'k' >"$HOME/.ssh/id"

# ---- ss-list ---------------------------------------------------------------
$SH "$HERE/ss-list.sh" -0 "$T/data" >"$T/l0" 2>"$T/l0.err"
eq "list -0 exit" "$?" 0
nuls=$(tr -dc '\000' <"$T/l0" | wc -c)
eq "list -0 record count" "$((nuls + 0))" 6
check "list -0 contains newline-named file" grep -q 'new$' "$T/l0"
check "list -0 keeps tab name" grep -q "tab${TAB}name" "$T/l0"
out=$($SH "$HERE/ss-list.sh" "$T/data" 2>"$T/l.err")
hasnt "list excludes hidden" "$out" "/h"
has "list warns on newline path" "$(cat "$T/l.err")" "newline"
first=$(printf '%s\n' "$out" | head -n 1)
has "list sorted by size desc" "$first" "plain file"
fields=$(printf '%s\n' "$first" | awk -F'\t' '{print NF}')
eq "list 4 fields" "$fields" 4
out=$($SH "$HERE/ss-list.sh" -a 30 "$T/data" 2>"$T/l.err")
has "list -a includes old" "$out" "old file"
hasnt "list -a excludes new" "$out" "plain file"
out=$($SH "$HERE/ss-list.sh" --include-hidden "$T/data" 2>"$T/l.err")
has "list --include-hidden" "$out" ".hidden/h"
out=$($SH "$HERE/ss-list.sh" -m 5 "$T/data" 2>"$T/l.err")
has "list -m min bytes" "$out" "plain file"
hasnt "list -m excludes small" "$out" "old file"
out=$($SH "$HERE/ss-list.sh" -n 1 "$T/data" 2>"$T/l.err")
eq "list -n 1" "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" 1
out=$($SH "$HERE/ss-list.sh" "$T/data" -- '*.PEM' 2>"$T/l.err")
has "list name glob (case-insens)" "$out" "server.pem"
hasnt "list name glob filters" "$out" "plain file"
out=$($SH "$HERE/ss-list.sh" -d 1 "$T/data" 2>"$T/l.err")
hasnt "list -d 1" "$out" "server.pem"
mkdir -p "$T/data/Dropbox/inner"
printf 'd' >"$T/data/Dropbox/inner/f"
out=$($SH "$HERE/ss-list.sh" "$T/data" 2>"$T/l.err")
hasnt "list prunes synced" "$out" "Dropbox"
has "list reports synced-skip" "$(cat "$T/l.err")" "synced-skip"
out=$($SH "$HERE/ss-list.sh" --no-sync-skip "$T/data" 2>"$T/l.err")
has "list --no-sync-skip" "$out" "Dropbox/inner/f"
rm -rf "$T/data/Dropbox"
$SH "$HERE/ss-list.sh" "$T/nonexistent" >/dev/null 2>&1
eq "list bad root exit" "$?" 2

# ---- ss-protected ----------------------------------------------------------
for p in "$HOME/.ssh/id" "$T/data/proj/.git/config" "$T/data/keys/server.pem" \
    "$T/data/Pics.photoslibrary/a.jpg" "$HOME" "/usr/bin" "$HOME/.git"; do
    out=$($SH "$HERE/ss-protected.sh" "$p")
    rc=$?
    eq "protected rc: $p" "$rc" 4
    has "protected output: $p" "$out" "PROTECTED${TAB}"
done
$SH "$HERE/ss-protected.sh" "$T/data/plain file" >/dev/null
eq "plain file is safe" "$?" 0
$SH "$HERE/ss-protected.sh" "$T/data/sub dir" >/dev/null
eq "plain dir is safe" "$?" 0
mkdir -p "$HOME/.config/save-space"
printf '# comment\n%s\n*.secretext\n' "$T/data/sub dir" >"$HOME/.config/save-space/protected"
$SH "$HERE/ss-protected.sh" "$T/data/sub dir/tab${TAB}name" >/dev/null
eq "user glob (path prefix)" "$?" 4
$SH "$HERE/ss-protected.sh" "$T/data/x.secretext" >/dev/null
eq "user glob (name)" "$?" 4
rm -f "$HOME/.config/save-space/protected"

# ---- ss-trash --------------------------------------------------------------
eq "probe forced" "$($SH "$HERE/ss-trash.sh" --probe)" holding-dir
SESS=$T/sess

out=$($SH "$HERE/ss-trash.sh" --root "$T/data" --session "$SESS" --dry-run \
    "$T/data/plain file" "$T/outside/f" "$T/data2/f" "$T/data/proj/.git/config" "$T/data")
rc=$?
eq "dry-run exit (refusals)" "$rc" 4
has "dry-run WOULD" "$out" "WOULD${TAB}holding-dir${TAB}8${TAB}$T/data/plain file"
has "REFUSED outside root" "$out" "REFUSED${TAB}outside root${TAB}$T/outside/f"
has "REFUSED sibling prefix" "$out" "REFUSED${TAB}outside root${TAB}$T/data2/f"
has "REFUSED protected .git" "$out" "REFUSED${TAB}protected"
has "REFUSED root itself" "$out" "root itself"
check "dry-run left file" test -f "$T/data/plain file"
check "dry-run created no session" test ! -e "$SESS"

out=$($SH "$HERE/ss-trash.sh" --root "$T/data" --session "$SESS" \
    "$T/data/keys/server.pem" "$T/outside/f" "$T/data/Pics.photoslibrary")
eq "refused exit" "$?" 4
check "refused kept pem" test -f "$T/data/keys/server.pem"
check "refused kept outside" test -f "$T/outside/f"
has "summary refused" "$out" "refused=3"

# symlink: link moves, target stays
out=$($SH "$HERE/ss-trash.sh" --root "$T/data" --session "$SESS" "$T/data/link")
eq "symlink exit" "$?" 0
check "symlink gone" test ! -L "$T/data/link"
check "symlink target intact" test -f "$T/outside/target"
check "held is a symlink" test -L "$SESS/held$T/data/link"
has "symlink OK line" "$out" "OK${TAB}holding-dir"

# real move with spaces, via args
out=$($SH "$HERE/ss-trash.sh" --root "$T/data" --session "$SESS" "$T/data/plain file")
eq "move exit" "$?" 0
check "moved away" test ! -e "$T/data/plain file"
check "held exists" test -f "$SESS/held$T/data/plain file"
has "SESSION line first" "$(printf '%s\n' "$out" | head -n 1)" "SESSION${TAB}$SESS"
has "summary" "$out" "SUMMARY${TAB}ok=1${TAB}fail=0${TAB}refused=0${TAB}bytes=8"
has "manifest" "$(cat "$SESS/manifest.tsv")" "$T/data/plain file${TAB}$SESS/held$T/data/plain file${TAB}8${TAB}"
has "manifest method" "$(cat "$SESS/manifest.tsv")" "${TAB}holding-dir"

# NUL-separated stdin incl. newline and tab names, and a directory
printf '%s\0%s\0%s\0' "$T/data/new${NL}line" "$T/data/sub dir" "$T/data/old file" |
    $SH "$HERE/ss-trash.sh" -0 --root "$T/data" --session "$SESS" >"$T/t0.out"
eq "stdin -0 exit" "$?" 0
check "newline file moved" test ! -e "$T/data/new${NL}line"
check "newline file held" test -f "$SESS/held$T/data/new${NL}line"
check "dir moved" test ! -e "$T/data/sub dir"
check "dir held with content" test -f "$SESS/held$T/data/sub dir/tab${TAB}name"
has "stdin summary" "$(cat "$T/t0.out")" "ok=3"

# newline-separated stdin, missing path => FAIL
out=$(printf '%s\n' "$T/data/nothing" | $SH "$HERE/ss-trash.sh" --root "$T/data" --session "$SESS")
eq "missing exit" "$?" 1
has "FAIL not found" "$out" "FAIL${TAB}not found"

# no root => usage
$SH "$HERE/ss-trash.sh" "$T/data/x" >/dev/null 2>&1
eq "no --root exit" "$?" 2

# permanent only with flag
printf 'p' >"$T/data/perm"
$SH "$HERE/ss-trash.sh" --root "$T/data" --session "$SESS" "$T/data/perm" >/dev/null
check "no permanent by default" test ! -e "$T/data/perm"
check "default kept in held" test -f "$SESS/held$T/data/perm"
printf 'p' >"$T/data/perm2"
out=$($SH "$HERE/ss-trash.sh" --root "$T/data" --session "$SESS" --allow-permanent "$T/data/perm2")
check "permanent removed" test ! -e "$T/data/perm2"
has "permanent manifest" "$(cat "$SESS/manifest.tsv")" "PERMANENT"
check "permanent not held" test ! -e "$SESS/held$T/data/perm2"

# ---- ss-run ----------------------------------------------------------------
$SH "$HERE/ss-run.sh" -t 1 -- sleep 5
eq "run timeout 124" "$?" 124
out=$($SH "$HERE/ss-run.sh" -t 5 -- sh -c 'echo hi; exit 3')
eq "run exit code" "$?" 3
eq "run stdout" "$out" hi
out=$($SH "$HERE/ss-run.sh" -b "$T/bg.log" -- sh -c 'echo bgout; exit 7')
has "run -b prints pid and log" "$out" "${TAB}$T/bg.log"
i=0
while [ ! -e "$T/bg.log.done" ] && [ "$i" -lt 50 ]; do
    sleep 0.2 2>/dev/null || sleep 1
    i=$((i + 1))
done
check "run -b .done exists" test -e "$T/bg.log.done"
eq "run -b .done code" "$(cat "$T/bg.log.done")" 7
eq "run -b log" "$(cat "$T/bg.log")" bgout
$SH "$HERE/ss-run.sh" -b "$T/bg2.log" -t 1 -- sleep 5 >/dev/null
i=0
while [ ! -e "$T/bg2.log.done" ] && [ "$i" -lt 50 ]; do
    sleep 0.2 2>/dev/null || sleep 1
    i=$((i + 1))
done
eq "run -b timeout code" "$(cat "$T/bg2.log.done" 2>/dev/null)" 124

# ---- ss-free ---------------------------------------------------------------
out=$($SH "$HERE/ss-free.sh" "$T")
eq "free exit" "$?" 0
fmt=$(printf '%s\n' "$out" | awk -F'\t' 'NF==4 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^\// && ($4 == "-" || $4 ~ /^[0-9]+$/) {print "ok"}')
eq "free format" "$fmt" ok
$SH "$HERE/ss-free.sh" "$T/nonexistent" >/dev/null 2>&1
eq "free bad path" "$?" 2

printf '%s passed, %s failed\n' "$PASS" "$FAILN"
[ "$FAILN" -eq 0 ]
