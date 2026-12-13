#!/bin/sh
# ss-run.sh [-t SECS] [-b LOGFILE] -- CMD ARGS...
# Run CMD under a timeout (default 300). Exit status is CMD's, or 124.
# -b: detach; prints "pid<TAB>logfile"; writes LOGFILE.done (exit code) at end.
set -u
SS_DIR=$(dirname -- "$0")
# shellcheck source=ss-lib.sh
. "$SS_DIR/ss-lib.sh"

usage() {
    echo "usage: ss-run.sh [-t SECS] [-b LOGFILE] -- CMD ARGS..." >&2
    exit 2
}

T=300
LOG=
while [ $# -gt 0 ]; do
    case $1 in
    -t)
        [ $# -ge 2 ] || usage
        T=$2
        shift 2
        ;;
    -b)
        [ $# -ge 2 ] || usage
        LOG=$2
        shift 2
        ;;
    --)
        shift
        break
        ;;
    *) usage ;;
    esac
done
[ $# -gt 0 ] || usage
case $T in '' | *[!0-9]*) usage ;; esac
[ "$T" -gt 0 ] || usage

if [ -z "$LOG" ]; then
    ss_timeout "$T" "$@"
    exit $?
fi

rm -f "$LOG.done" "$LOG.done.tmp"
: >"$LOG" || {
    ss_err "cannot write $LOG"
    exit 2
}
(
    trap '' HUP
    ss_timeout "$T" "$@"
    rc=$?
    printf '%s\n' "$rc" >"$LOG.done.tmp"
    mv "$LOG.done.tmp" "$LOG.done"
) >"$LOG" 2>&1 </dev/null &
printf '%s\t%s\n' "$!" "$LOG"
exit 0
