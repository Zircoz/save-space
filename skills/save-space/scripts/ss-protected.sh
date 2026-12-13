#!/bin/sh
# ss-protected.sh PATH -> exit 0 safe; exit 4 + "PROTECTED<TAB>reason" if protected.
set -u
SS_DIR=$(dirname -- "$0")
# shellcheck source=ss-lib.sh
. "$SS_DIR/ss-lib.sh"

if [ $# -ne 1 ] || [ -z "$1" ]; then
    echo "usage: ss-protected.sh PATH" >&2
    exit 2
fi
if ss_is_protected "$1"; then
    printf 'PROTECTED\t%s\n' "$SS_REASON"
    exit 4
fi
exit 0
