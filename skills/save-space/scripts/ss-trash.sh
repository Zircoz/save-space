#!/bin/sh
# ss-trash.sh [-0] [--root ROOT] [--session DIR] [--allow-permanent] [--dry-run] [--probe] [PATH...]
# Recoverable deletion with root-containment and protected-path checks.
# Paths from args, or stdin (newline- or, with -0, NUL-separated) when none.
# Env SS_TRASH_METHOD forces a method (for tests).
set -u
SS_DIR=$(dirname -- "$0")
# shellcheck source=ss-lib.sh
. "$SS_DIR/ss-lib.sh"

usage() {
    echo "usage: ss-trash.sh [-0] [--root ROOT] [--session DIR] [--allow-permanent] [--dry-run] [--probe] [PATH...]" >&2
    exit 2
}

ZERO=0 ROOT='' SESSION='' PERM=0 DRY=0 PROBE=0
while [ $# -gt 0 ]; do
    case $1 in
    -0)
        ZERO=1
        shift
        ;;
    --root | --session)
        [ $# -ge 2 ] || usage
        if [ "$1" = --root ]; then ROOT=$2; else SESSION=$2; fi
        shift 2
        ;;
    --allow-permanent)
        PERM=1
        shift
        ;;
    --dry-run)
        DRY=1
        shift
        ;;
    --probe)
        PROBE=1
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

OS=$(ss_os)
[ -n "${HOME:-}" ] || {
    ss_err "HOME is not set"
    exit 2
}
SS_HOME_C=$(cd -P -- "$HOME" && pwd -P) || exit 2

# ---- method probing --------------------------------------------------------
probe_method() {
    if [ -n "${SS_TRASH_METHOD:-}" ]; then
        case $SS_TRASH_METHOD in
        macos-trash | trash-cli | gio | kio | winbin | finder | holding-dir) ;;
        *)
            ss_err "unknown SS_TRASH_METHOD: $SS_TRASH_METHOD"
            exit 2
            ;;
        esac
        echo "$SS_TRASH_METHOD"
        return 0
    fi
    if [ "$OS" = macos ] && [ -x /usr/bin/trash ]; then
        echo macos-trash
    elif command -v trash-put >/dev/null 2>&1; then
        echo trash-cli
    elif [ "$OS" != macos ] && command -v trash >/dev/null 2>&1; then
        echo trash-cli
    elif command -v gio >/dev/null 2>&1; then
        echo gio
    elif command -v kioclient5 >/dev/null 2>&1 || command -v kioclient >/dev/null 2>&1; then
        echo kio
    elif [ "$OS" = macos ] && command -v osascript >/dev/null 2>&1; then
        echo finder
    else
        echo holding-dir
    fi
}

if [ "$PROBE" = 1 ]; then
    probe_method
    exit 0
fi

if [ -z "$ROOT" ]; then
    ss_err "--root is required"
    usage
fi
[ -d "$ROOT" ] || {
    ss_err "root is not a directory: $ROOT"
    exit 2
}
ROOT_C=$(cd -P -- "$ROOT" && pwd -P) || exit 2
if [ "$ROOT_C" = / ]; then ROOT_PFX=/; else ROOT_PFX=$ROOT_C/; fi

SS_TMP=$(ss_mktmpdir) || exit 3
trap 'rm -rf "$SS_TMP"' EXIT
trap 'exit 130' INT TERM

# ---- session dir -----------------------------------------------------------
if [ "$DRY" = 1 ]; then
    if [ -n "$SESSION" ]; then printf 'SESSION\t%s\n' "$SESSION"; else printf 'SESSION\t-\n'; fi
else
    if [ -z "$SESSION" ]; then
        mkdir -p "$HOME/.save-space-held" || {
            ss_err "cannot create $HOME/.save-space-held"
            exit 3
        }
        SESSION=$(mktemp -d "$HOME/.save-space-held/XXXXXX") || {
            ss_err "cannot create session dir"
            exit 3
        }
    else
        mkdir -p "$SESSION" || {
            ss_err "cannot create session dir $SESSION"
            exit 3
        }
    fi
    SESSION=$(cd -P -- "$SESSION" && pwd -P) || exit 3
    printf 'SESSION\t%s\n' "$SESSION"
fi

if [ "$PERM" = 1 ]; then
    METHOD=permanent
elif [ "$DRY" = 0 ] && [ -r "$SESSION/method" ] && [ -z "${SS_TRASH_METHOD:-}" ]; then
    METHOD=$(cat "$SESSION/method")
else
    METHOD=$(probe_method) || exit 2
    if [ "$DRY" = 0 ]; then echo "$METHOD" >"$SESSION/method"; fi
fi

# ---- helpers ---------------------------------------------------------------
# tsv_esc STRING -> sets ESC (newline/tab/backslash escaped, for the manifest)
tsv_esc() {
    case $1 in
    *"$SS_NL"* | *"$SS_TAB"*)
        ESC=$(printf '%s' "$1" | awk 'BEGIN{ORS=""} {gsub(/\\/,"\\\\"); gsub(/\t/,"\\t"); if (NR>1) printf "\\n"; print}')
        ;;
    *) ESC=$1 ;;
    esac
}

# item_size PATH -> bytes (dirs via du -sk)
item_size() {
    if [ -d "$1" ] && [ ! -L "$1" ]; then
        _o=$(du -sk "$1") || _o=
        _k=${_o%%"$SS_TAB"*}
        case $_k in '' | *[!0-9]*) echo 0 ;; *) echo $((_k * 1024)) ;; esac
    else
        ss_size "$1" || echo 0
    fi
}

hold() { # hold PATH -> echoes held path on success
    _dest=$SESSION/held$1
    _n=0
    while [ -e "$_dest" ] || [ -L "$_dest" ]; do
        _n=$((_n + 1))
        _dest=$SESSION/held$1.$_n
    done
    mkdir -p "$(dirname -- "$_dest")" || return 1
    mv -- "$1" "$_dest" || return 1
    HELD=$_dest
}

do_method() { # do_method METHOD PATH -> 0 on success
    case $1 in
    macos-trash) /usr/bin/trash "$2" </dev/null ;;
    trash-cli)
        if command -v trash-put >/dev/null 2>&1; then
            trash-put -- "$2" </dev/null
        else
            trash "$2" </dev/null
        fi
        ;;
    gio) gio trash "$2" </dev/null ;;
    kio)
        if command -v kioclient5 >/dev/null 2>&1; then
            kioclient5 move "$2" trash:/ </dev/null
        else
            kioclient move "$2" trash:/ </dev/null
        fi
        ;;
    winbin)
        _w=$(wslpath -w "$2") || return 1
        # path travels in an environment variable, never inside the code string
        # shellcheck disable=SC2016 # PowerShell code, no shell expansion wanted
        SS_WINPATH=$_w WSLENV="SS_WINPATH${WSLENV:+:$WSLENV}" powershell.exe -NoProfile -NonInteractive -Command \
            '$p = $env:SS_WINPATH; Add-Type -AssemblyName Microsoft.VisualBasic; if (Test-Path -LiteralPath $p -PathType Container) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($p, "OnlyErrorDialogs", "SendToRecycleBin") } else { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($p, "OnlyErrorDialogs", "SendToRecycleBin") }' </dev/null
        ;;
    finder)
        osascript -e 'on run argv' \
            -e 'tell application "Finder" to delete (POSIX file (item 1 of argv))' \
            -e 'end run' "$2" </dev/null >/dev/null
        ;;
    holding-dir) hold "$2" ;;
    permanent) rm -rf -- "$2" ;;
    *) return 1 ;;
    esac
}

OK=0 FAIL=0 REF=0 BYTES=0
refuse() { # refuse REASON PATH
    printf 'REFUSED\t%s\t%s\n' "$1" "$2"
    REF=$((REF + 1))
}
fail() {
    printf 'FAIL\t%s\t%s\n' "$1" "$2"
    FAIL=$((FAIL + 1))
}

process_path() {
    pth=$1
    if [ -z "$pth" ]; then return 0; fi
    if [ ! -e "$pth" ] && [ ! -L "$pth" ]; then
        fail "not found" "$pth"
        return 0
    fi
    if ! ss_canon "$pth"; then
        fail "cannot resolve parent directory" "$pth"
        return 0
    fi
    _cp=$SS_CANON
    if [ "$_cp" = "$ROOT_C" ]; then
        refuse "is the root itself" "$pth"
        return 0
    fi
    case $_cp in
    "$ROOT_PFX"*) ;;
    *)
        refuse "outside root" "$pth"
        return 0
        ;;
    esac
    if ss_is_protected "$_cp"; then
        refuse "protected: $SS_REASON" "$pth"
        return 0
    fi
    case $SS_HOME_C/ in
    "$_cp"/*)
        refuse "contains home directory" "$pth"
        return 0
        ;;
    esac
    if [ "$DRY" = 0 ]; then
        case $SESSION/ in
        "$_cp"/*)
            refuse "contains session directory" "$pth"
            return 0
            ;;
        esac
    fi
    _size=$(item_size "$_cp")
    _m=$METHOD
    if [ "$PERM" = 0 ]; then
        case $_cp in
        /mnt/?/*)
            if [ "$OS" = wsl ] && [ -z "${SS_TRASH_METHOD:-}" ] && command -v powershell.exe >/dev/null 2>&1 && command -v wslpath >/dev/null 2>&1; then
                _m=winbin
            fi
            ;;
        esac
        # Finder/Windows would resolve a symlink to its target: hold links instead.
        if [ -L "$_cp" ]; then
            case $_m in finder | winbin) _m=holding-dir ;; esac
        fi
    fi
    if [ "$DRY" = 1 ]; then
        printf 'WOULD\t%s\t%s\t%s\n' "$_m" "$_size" "$_cp"
        OK=$((OK + 1))
        BYTES=$((BYTES + _size))
        return 0
    fi
    _mt=$(ss_mtime "$_cp") || _mt=0
    HELD=-
    if ! do_method "$_m" "$_cp"; then
        fail "method $_m failed" "$_cp"
        return 0
    fi
    tsv_esc "$_cp"
    _e1=$ESC
    tsv_esc "$HELD"
    _e2=$ESC
    if [ "$_m" = permanent ]; then _lm=PERMANENT; else _lm=$_m; fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$_e1" "$_e2" "$_size" "$_mt" "$_lm" >>"$SESSION/manifest.tsv"
    printf 'OK\t%s\t%s\t%s\n' "$_m" "$_size" "$_cp"
    OK=$((OK + 1))
    BYTES=$((BYTES + _size))
}

# ---- input -----------------------------------------------------------------
if [ $# -gt 0 ]; then
    for a in "$@"; do process_path "$a"; done
else
    if [ "$ZERO" = 1 ]; then
        cat >"$SS_TMP/in.raw"
        _cnt=$(tr -dc '\001' <"$SS_TMP/in.raw" | wc -c)
        if [ $((_cnt + 0)) -gt 0 ]; then
            ss_err "input contains control character 0x01; refusing"
            exit 2
        fi
        # NUL -> newline record separator; embedded newline -> SOH
        LC_ALL=C tr '\n\000' '\001\n' <"$SS_TMP/in.raw" >"$SS_TMP/in"
    else
        cat >"$SS_TMP/in"
    fi
    while IFS= read -r line || [ -n "$line" ]; do
        case $line in
        *"$(printf '\001')"*)
            line=$(printf '%s' "$line" | tr '\001' '\n'; printf x)
            line=${line%x}
            ;;
        esac
        process_path "$line"
    done <"$SS_TMP/in"
fi

printf 'SUMMARY\tok=%s\tfail=%s\trefused=%s\tbytes=%s\n' "$OK" "$FAIL" "$REF" "$BYTES"
if [ "$FAIL" -gt 0 ]; then exit 1; fi
if [ "$REF" -gt 0 ]; then exit 4; fi
exit 0
