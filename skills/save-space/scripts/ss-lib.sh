#!/bin/sh
# ss-lib.sh - shared helpers for save-space scripts. Source it; do not run it.
# Defines: ss_os, ss_is_synced, ss_is_protected (return 0 = PROTECTED, sets
# SS_REASON), ss_canon, ss_lc, ss_mktmpdir, ss_timeout, ss_stat_flavor,
# ss_size, ss_mtime.

# shellcheck disable=SC2034 # these are used by the scripts that source this file
SS_NL='
'
# shellcheck disable=SC2034
SS_TAB=$(printf '\t')

ss_err() { printf 'ss: %s\n' "$*" >&2; }

# ss_os -> macos | linux | wsl
ss_os() {
    case $(uname -s) in
    Darwin) echo macos ;;
    Linux)
        if [ -n "${WSL_DISTRO_NAME:-}" ]; then
            echo wsl
        elif [ -r /proc/version ] && grep -qi microsoft /proc/version; then
            echo wsl
        else
            echo linux
        fi
        ;;
    *) echo linux ;;
    esac
}

# ss_mktmpdir -> prints a fresh private temp dir (caller removes its own).
ss_mktmpdir() {
    mktemp -d "${TMPDIR:-/tmp}/save-space.XXXXXX"
}

# ss_lc STRING -> sets SS_LC to lower-cased STRING (newline-safe).
ss_lc() {
    SS_LC=$(printf '%sx' "$1" | tr '[:upper:]' '[:lower:]')
    SS_LC=${SS_LC%x}
}

# ss_stat_flavor -> sets SS_STATF to gnu or bsd.
ss_stat_flavor() {
    [ -n "${SS_STATF:-}" ] && return 0
    # deliberate probe: BSD stat rejects -c
    if stat -c %s /dev/null >/dev/null 2>&1; then
        SS_STATF=gnu
    else
        SS_STATF=bsd
    fi
}

# ss_size PATH -> size in bytes of the entry itself (symlink not followed).
ss_size() {
    ss_stat_flavor
    if [ "$SS_STATF" = gnu ]; then stat -c %s "$1"; else stat -f %z "$1"; fi
}

# ss_mtime PATH -> mtime epoch (symlink not followed).
ss_mtime() {
    ss_stat_flavor
    if [ "$SS_STATF" = gnu ]; then stat -c %Y "$1"; else stat -f %m "$1"; fi
}

# ss_timeout SECS CMD ARGS... -> runs CMD; returns its status, or 124 on timeout.
ss_timeout() {
    _st=$1
    shift
    if command -v timeout >/dev/null 2>&1; then
        timeout "$_st" "$@"
        return $?
    fi
    if command -v gtimeout >/dev/null 2>&1; then
        gtimeout "$_st" "$@"
        return $?
    fi
    _wd=$(ss_mktmpdir) || return 125
    "$@" &
    _cp=$!
    (
        sleep "$_st" &
        _sp=$!
        trap 'kill "$_sp"; exit 0' TERM
        wait "$_sp"
        : >"$_wd/fired"
        if command -v pkill >/dev/null 2>&1; then
            pkill -P "$_cp" || true
        fi
        kill "$_cp"
    ) &
    _wp=$!
    wait "$_cp"
    _rc=$?
    kill "$_wp" 2>/dev/null || true # deliberate: watchdog may already be gone
    wait "$_wp" || true
    if [ -e "$_wd/fired" ]; then _rc=124; fi
    rm -rf "$_wd"
    return "$_rc"
}

# ss_canon PATH -> sets SS_CANON to the absolute physical path with the parent
# directory resolved but the final component NOT followed (symlinks stay put).
# Returns 1 if the parent directory cannot be resolved.
ss_canon() {
    SS_CANON=
    _p=$1
    case $_p in
    /*) ;;
    *) _p=$PWD/$_p ;;
    esac
    while [ "${#_p}" -gt 1 ] && [ "${_p%/}" != "$_p" ]; do _p=${_p%/}; done
    if [ "$_p" = / ]; then
        SS_CANON=/
        return 0
    fi
    _base=${_p##*/}
    _dir=${_p%/*}
    [ -n "$_dir" ] || _dir=/
    case $_base in
    . | ..)
        _dir=$_p
        _base=
        ;;
    esac
    [ -d "$_dir" ] || return 1
    _d=$(cd -P -- "$_dir" && pwd -P && printf x) || return 1
    _d=${_d%x}
    _d=${_d%?}
    if [ -z "$_base" ]; then
        SS_CANON=$_d
    elif [ "$_d" = / ]; then
        SS_CANON=/$_base
    else
        SS_CANON=$_d/$_base
    fi
    return 0
}

# ss_is_synced PATH -> 0 if PATH is in/under a cloud-synced folder.
ss_is_synced() {
    ss_lc "$1"
    case $SS_LC in
    */library/"mobile documents" | */library/"mobile documents"/*) return 0 ;;
    */library/cloudstorage | */library/cloudstorage/*) return 0 ;;
    */icloud* | */dropbox* | */"google drive"* | */onedrive*) return 0 ;; # also covers /mnt/?/Users/*/OneDrive*
    esac
    if [ -d "$1" ] && [ -e "$1/.dropbox" ]; then return 0; fi
    return 1
}

# ss_prot_comp LOWERCASE_COMPONENT -> 0 if the name alone makes a path protected.
ss_prot_comp() {
    case $1 in
    .git) SS_REASON="git repository (.git component)" ;;
    .ssh | .aws | .gnupg | .kube | .password-store)
        SS_REASON="credentials directory ($1)"
        ;;
    .netrc | .env*) SS_REASON="credentials file ($1)" ;;
    *.pem | *.key | *.p12 | *.pfx | *.kdbx | id_rsa* | id_ed25519* | id_ecdsa*)
        SS_REASON="key or credential file ($1)"
        ;;
    *.qcow2 | *.vmdk | *.vhd | *.vhdx | *.vdi | docker.raw)
        SS_REASON="VM or container disk image ($1)"
        ;;
    *.photoslibrary | *.aplibrary | *.lrcat | *.lrdata | *.lrlibrary | *.imovielibrary | *.fcpbundle | *.musiclibrary | *.tvlibrary)
        SS_REASON="media library bundle ($1)"
        ;;
    *) return 1 ;;
    esac
    return 0
}

# ss_prot_check ABS_PATH -> 0 if protected (sets SS_REASON).
ss_prot_check() {
    ss_lc "$1"
    _l=$SS_LC
    case $_l in
    / | /system | /system/* | /usr | /usr/* | /etc | /etc/* | /private/etc | /private/etc/* | /bin | /bin/* | /sbin | /sbin/* | /var | /var/lib | /var/lib/* | /var/log | /var/log/*)
        SS_REASON="system path"
        return 0
        ;;
    esac
    for _h in "$HOME" "${SS_HOME_C:-}"; do
        [ -n "$_h" ] || continue
        ss_lc "$_h"
        _hl=${SS_LC%/}
        if [ "$_l" = "$_hl" ]; then
            SS_REASON="home directory"
            return 0
        fi
        for _rel in .config/gcloud .docker/config.json library/keychains \
            "library/application support/google/chrome" \
            "library/application support/firefox" library/safari .mozilla \
            .config/google-chrome .config/chromium .config/bravesoftware \
            .local/share/containers/podman/machine \
            library/containers/com.docker.docker library/mail library/messages \
            .trash .local/share/trash .save-space-held; do
            case $_l in
            "$_hl/$_rel" | "$_hl/$_rel"/*)
                SS_REASON="protected location (~/$_rel)"
                return 0
                ;;
            esac
        done
    done
    _r=${_l#/}
    while [ -n "$_r" ]; do
        case $_r in
        */*)
            _c=${_r%%/*}
            _r=${_r#*/}
            ;;
        *)
            _c=$_r
            _r=
            ;;
        esac
        if [ -n "$_c" ] && ss_prot_comp "$_c"; then return 0; fi
    done
    # user extension file: one glob per line, '#' comments
    _uf=$HOME/.config/save-space/protected
    _tilde='~'
    if [ -r "$_uf" ]; then
        while IFS= read -r _g || [ -n "$_g" ]; do
            case $_g in
            '' | '#'*) continue ;;
            "$_tilde"/*) _g=$HOME/${_g#"$_tilde"/} ;;
            esac
            case $_g in
            */*)
                # shellcheck disable=SC2254 # glob from file is intended
                case $1 in
                $_g | $_g/*)
                    SS_REASON="user protected glob ($_g)"
                    return 0
                    ;;
                esac
                ;;
            *)
                _r=${1#/}
                while [ -n "$_r" ]; do
                    case $_r in
                    */*)
                        _c=${_r%%/*}
                        _r=${_r#*/}
                        ;;
                    *)
                        _c=$_r
                        _r=
                        ;;
                    esac
                    # shellcheck disable=SC2254 # glob from file is intended
                    case $_c in
                    $_g)
                        SS_REASON="user protected glob ($_g)"
                        return 0
                        ;;
                    esac
                done
                ;;
            esac
        done <"$_uf"
    fi
    return 1
}

# ss_is_protected PATH -> return 0 if PATH is PROTECTED (reason in SS_REASON).
ss_is_protected() {
    # shellcheck disable=SC2034 # read by callers
    SS_REASON=
    _a=$1
    case $_a in
    /*) ;;
    *) _a=$PWD/$_a ;;
    esac
    if [ -z "${SS_HOME_C:-}" ] && [ -n "${HOME:-}" ]; then
        SS_HOME_C=$(cd -P -- "$HOME" && pwd -P) || SS_HOME_C=
    fi
    if ss_canon "$1" && ss_prot_check "$SS_CANON"; then return 0; fi
    if ss_prot_check "$_a"; then return 0; fi
    return 1
}
