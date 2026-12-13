#!/bin/sh
# ss-list.sh [-0] [-d MAXDEPTH] [-m MIN_BYTES] [-a OLDER_THAN_DAYS] [-n N]
#            [-t SECS] [--sort size|mtime] [--include-hidden] [--no-sync-skip]
#            ROOT [-- NAME_GLOB...]
# Lists regular files: size_bytes<TAB>mtime_epoch<TAB>alloc_bytes<TAB>path
set -u
SS_DIR=$(dirname -- "$0")
# shellcheck source=ss-lib.sh
. "$SS_DIR/ss-lib.sh"

usage() {
    echo "usage: ss-list.sh [-0] [-d DEPTH] [-m MIN_BYTES] [-a DAYS] [-n N] [-t SECS] [--sort size|mtime] [--include-hidden] [--no-sync-skip] ROOT [-- NAME_GLOB...]" >&2
    exit 2
}
num() { case $1 in '' | *[!0-9]*) usage ;; esac; }

ZERO=0 MAXD='' MIN=0 AGE=0 N='' T=120 SORT=size INCH=0 SYNC=1
while [ $# -gt 0 ]; do
    case $1 in
    -0)
        ZERO=1
        shift
        ;;
    -d | -m | -a | -n | -t)
        [ $# -ge 2 ] || usage
        num "$2"
        case $1 in
        -d) MAXD=$2 ;;
        -m) MIN=$2 ;;
        -a) AGE=$2 ;;
        -n) N=$2 ;;
        -t) T=$2 ;;
        esac
        shift 2
        ;;
    --sort)
        [ $# -ge 2 ] || usage
        case $2 in size | mtime) SORT=$2 ;; *) usage ;; esac
        shift 2
        ;;
    --include-hidden)
        INCH=1
        shift
        ;;
    --no-sync-skip)
        SYNC=0
        shift
        ;;
    --)
        shift
        break
        ;;
    -?*) usage ;;
    *) break ;;
    esac
done
[ $# -ge 1 ] || usage
ROOT=$1
shift
if [ $# -gt 0 ]; then
    [ "$1" = -- ] || usage
    shift
fi
[ -d "$ROOT" ] || {
    ss_err "not a directory: $ROOT"
    exit 2
}
cd -P -- "$ROOT" || exit 2
SS_ROOT=$(pwd -P)
if [ "$SYNC" = 1 ] && ss_is_synced "$SS_ROOT"; then
    ss_err "synced-skip $SS_ROOT"
    exit 0
fi
[ "$SS_ROOT" = / ] && SS_ROOT=
ss_stat_flavor

SS_TMP=$(ss_mktmpdir) || exit 2
trap 'rm -rf "$SS_TMP"' EXIT
trap 'exit 130' INT TERM
OUT=$SS_TMP/out
ERRS=$SS_TMP/errs

# ---- per-file worker, run by find -exec sh -c ... {} + --------------------
# shellcheck disable=SC2016 # single quotes are intentional: this is code for sh -c
INNER='
NL="
"
TAB=$(printf "\t")
SOH=$(printf "\001")
emit() {
    [ "$2" -ge "$SS_MIN" ] || return 0
    if [ "$SS_AGE" -gt 0 ] && [ $((SS_NOW - $3)) -lt $((SS_AGE * 86400)) ]; then return 0; fi
    _p="$SS_ROOT/${1#./}"
    case $_p in
    *"$NL"* | *"$SOH"*)
        if [ "$SS_ZERO" != 1 ]; then
            echo "ss: skipped path containing a newline (use -0): $(printf %s "$_p" | tr "\n" "?")" >&2
            return 0
        fi
        case $_p in *"$SOH"*) echo "ss: skipped path containing control char" >&2; return 0 ;; esac
        _p=$(printf %s "$_p" | tr "\n" "\001"; printf x)
        _p=${_p%x}
        ;;
    esac
    printf "%s\t%s\t%s\t%s\n" "$2" "$3" "$(($4 * 512))" "$_p"
}
if [ "$SS_STATF" = gnu ]; then
    FMT="%s${TAB}%Y${TAB}%b${TAB}%n"
else
    FMT="%z${TAB}%m${TAB}%b${TAB}%N"
fi
stat_batch() {
    if [ "$SS_STATF" = gnu ]; then stat -c "$FMT" "$@"; else stat -f "$FMT" "$@"; fi
}
n=$#
i=0
while [ "$i" -lt "$n" ]; do
    f=$1
    shift
    case $f in
    *"$NL"*)
        # one-off: numbers only, name taken from $f
        if [ "$SS_STATF" = gnu ]; then v=$(stat -c "%s${TAB}%Y${TAB}%b" "$f"); else v=$(stat -f "%z${TAB}%m${TAB}%b" "$f"); fi || true
        if [ -n "$v" ]; then
            s=${v%%"$TAB"*}; v=${v#*"$TAB"}
            m=${v%%"$TAB"*}; b=${v#*"$TAB"}
            emit "$f" "$s" "$m" "$b"
        fi
        ;;
    *) set -- "$@" "$f" ;;
    esac
    i=$((i + 1))
done
[ $# -gt 0 ] || exit 0
stat_batch "$@" | while IFS= read -r line; do
    s=${line%%"$TAB"*}; line=${line#*"$TAB"}
    m=${line%%"$TAB"*}; line=${line#*"$TAB"}
    b=${line%%"$TAB"*}; f=${line#*"$TAB"}
    emit "$f" "$s" "$m" "$b"
done
'
# shellcheck disable=SC2016
SYNCMSG='printf "ss: synced-skip %s/%s\n" "$SS_ROOT" "${1#./}" >&2'

SS_NOW=$(date +%s)
SS_MIN=$MIN SS_AGE=$AGE SS_ZERO=$ZERO
export SS_ROOT SS_STATF SS_NOW SS_MIN SS_AGE SS_ZERO

# ---- build the find expression in "$@" ------------------------------------
# 1. name globs -> ( -iname g1 -o -iname g2 )
n=$#
i=0
first=1
while [ "$i" -lt "$n" ]; do
    g=$1
    shift
    if [ "$first" = 1 ]; then
        set -- "$@" '(' -iname "$g"
        first=0
    else
        set -- "$@" -o -iname "$g"
    fi
    i=$((i + 1))
done
[ "$n" -gt 0 ] && set -- "$@" ')'
m=$#
# 2. prefix (appended, then name items rotated behind it)
set -- "$@" .
[ -n "$MAXD" ] && set -- "$@" -maxdepth "$MAXD"
if [ "$INCH" = 0 ] || [ "$SYNC" = 1 ]; then
    set -- "$@" '('
    sep=0
    if [ "$INCH" = 0 ]; then
        set -- "$@" '(' ! -name . -name '.*' ')' -prune
        sep=1
    fi
    if [ "$SYNC" = 1 ]; then
        [ "$sep" = 1 ] && set -- "$@" -o
        set -- "$@" '(' -type d '(' -name 'iCloud*' -o -name 'Dropbox*' -o -name 'Google Drive*' \
            -o -name 'OneDrive*' -o -name 'Mobile Documents' -o -name CloudStorage ')' \
            -exec sh -c "$SYNCMSG" _ '{}' ';' -prune ')'
    fi
    set -- "$@" ')' -o
fi
set -- "$@" '(' -type f
i=0
while [ "$i" -lt "$m" ]; do
    a=$1
    shift
    set -- "$@" "$a"
    i=$((i + 1))
done
set -- "$@" -exec sh -c "$INNER" _ '{}' + ')'

ss_timeout "$T" find "$@" >"$OUT" 2>"$ERRS"
frc=$?

if [ "$SORT" = size ]; then KEY='-k1,1nr'; else KEY='-k2,2nr'; fi
sort_out() { LC_ALL=C sort -t "$SS_TAB" "$KEY" "$OUT"; }
post() { if [ "$ZERO" = 1 ]; then LC_ALL=C tr '\n\001' '\000\n'; else cat; fi; }
if [ -n "$N" ]; then
    sort_out | head -n "$N" | post
else
    sort_out | post
fi

errc=0
shown=0
while IFS= read -r line; do
    case $line in
    "ss: synced-skip "*) printf '%s\n' "$line" >&2 ;;
    "ss: "*) printf '%s\n' "$line" >&2 ;;
    *)
        errc=$((errc + 1))
        if [ "$shown" -lt 5 ]; then
            printf 'ss: %s\n' "$line" >&2
            shown=$((shown + 1))
        fi
        ;;
    esac
done <"$ERRS"
[ "$errc" -gt 0 ] && ss_err "$errc errors"
if [ "$frc" -eq 124 ]; then
    ss_err "timed out after ${T}s; output is partial"
    exit 124
fi
[ "$errc" -gt 0 ] && exit 1
exit 0
