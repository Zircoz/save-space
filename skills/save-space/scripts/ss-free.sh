#!/bin/sh
# ss-free.sh [-t SECS] PATH
# Prints: avail_bytes<TAB>total_bytes<TAB>mountpoint<TAB>purgeable_bytes_or_-
set -u
SS_DIR=$(dirname -- "$0")
# shellcheck source=ss-lib.sh
. "$SS_DIR/ss-lib.sh"

usage() {
    echo "usage: ss-free.sh [-t SECS] PATH" >&2
    exit 2
}

T=30
while [ $# -gt 0 ]; do
    case $1 in
    -t)
        [ $# -ge 2 ] || usage
        T=$2
        shift 2
        ;;
    --)
        shift
        break
        ;;
    -?*) usage ;;
    *) break ;;
    esac
done
[ $# -eq 1 ] || usage
case $T in '' | *[!0-9]*) usage ;; esac
P=$1
if [ ! -e "$P" ]; then
    ss_err "no such path: $P"
    exit 2
fi

SS_TMP=$(ss_mktmpdir) || exit 2
trap 'rm -rf "$SS_TMP"' EXIT
trap 'exit 130' INT TERM

ss_timeout "$T" df -Pk "$P" >"$SS_TMP/df" 2>"$SS_TMP/df.err"
rc=$?
if [ "$rc" -eq 124 ]; then
    ss_err "df timed out after ${T}s"
    exit 124
fi
if [ "$rc" -ne 0 ]; then
    cat "$SS_TMP/df.err" >&2
    exit 2
fi
line=$(tail -n 1 "$SS_TMP/df")
# Columns from the right of the "NN%" field survive spaces in fs/mount names.
parsed=$(printf '%s\n' "$line" | awk '{
    for (i = 3; i <= NF; i++) if ($i ~ /^[0-9]+%$/) break
    if (i > NF) exit 1
    m = $(i + 1)
    for (j = i + 2; j <= NF; j++) m = m " " $j
    printf "%s\t%s\t%s\n", $(i - 1), $(i - 3), m
}') || {
    ss_err "cannot parse df output"
    exit 2
}
availk=${parsed%%"$SS_TAB"*}
rest=${parsed#*"$SS_TAB"}
totalk=${rest%%"$SS_TAB"*}
mount=${rest#*"$SS_TAB"}
purge=-

if [ "$(ss_os)" = macos ] && command -v diskutil >/dev/null 2>&1; then
    if ss_timeout "$T" diskutil info "$mount" >"$SS_TMP/du" 2>"$SS_TMP/du.err"; then
        avail_b=$(sed -n 's/^ *Volume Available Space:.*(\([0-9]*\) Bytes).*/\1/p' "$SS_TMP/du" | head -n 1)
        free_b=$(sed -n 's/^ *Volume Free Space:.*(\([0-9]*\) Bytes).*/\1/p' "$SS_TMP/du" | head -n 1)
        if [ -n "$avail_b" ] && [ -n "$free_b" ] && [ "$avail_b" -ge "$free_b" ]; then
            purge=$((avail_b - free_b))
        fi
    else
        ss_err "diskutil info failed: $(head -n 1 "$SS_TMP/du.err")"
    fi
fi

printf '%s\t%s\t%s\t%s\n' "$((availk * 1024))" "$((totalk * 1024))" "$mount" "$purge"
