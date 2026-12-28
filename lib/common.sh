# ventoy-suite common helpers (POSIX sh)
# shellcheck shell=sh

VS_VERSION=1.0.0

vs_color() {
    [ -t 2 ] || return 0
    case "$1" in
        info) printf '\033[1;34m' ;;
        ok)   printf '\033[1;32m' ;;
        warn) printf '\033[1;33m' ;;
        err)  printf '\033[1;31m' ;;
        *)    printf '\033[0m'  ;;
    esac
}

vs_log() {
    lvl=$1; shift
    [ "$VS_QUIET" = 1 ] && [ "$lvl" != "err" ] && return 0
    [ "$VS_DEBUG" = 1 ] || [ "$lvl" != "debug" ] || return 0
    case "$lvl" in
        err)  printf '%sinfo: %s\n' "$(vs_color err)" "$*" >&2 ;;
        warn) printf '%sinfo: %s\n' "$(vs_color warn)" "$*" >&2 ;;
        info) printf '%sinfo: %s\n' "$(vs_color info)" "$*" >&2 ;;
        ok)   printf '%sinfo: %s\n' "$(vs_color ok)" "$*" >&2 ;;
        debug) printf 'info: %s\n' "$*" >&2 ;;
    esac
    [ -t 2 ] && printf '\033[0m' >&2
    return 0
}

vs_info() { vs_log info "$@"; }
vs_warn() { vs_log warn "$@"; }
vs_err()  { vs_log err "$@"; }
vs_ok()   { vs_log ok "$@"; }
vs_debug(){ vs_log debug "$@"; }

vs_die() {
    vs_err "$@"
    exit 1
}

vs_need() {
    for _cmd in "$@"; do
        command -v "$_cmd" >/dev/null 2>&1 || vs_die "missing required command: $_cmd"
    done
}

vs_have() {
    command -v "$1" >/dev/null 2>&1
}

vs_ask() {
    [ "$VS_YES" = 1 ] && return 0
    [ -t 0 ] || vs_die "no TTY for confirmation; pass --yes to proceed: $1"
    printf 'confirm: %s [y/N] ' "$1" >&2
    IFS= read -r _ans || return 1
    case "$_ans" in
        y|Y|yes|YES) return 0 ;;
        *) return 1 ;;
    esac
}

# Execute a command, honouring --dry-run.
vs_run() {
    if [ "$VS_DRY_RUN" = 1 ]; then
        printf 'dry-run:' >&2
        printf ' %s' "$@" >&2
        printf '\n' >&2
        return 0
    fi
    "$@"
}

# POSIX single-quote escaping.
vs_q() {
    printf "%s" "$1" | sed "s/'/'\\\\''/g;1s/^/'/;\$s/\$/'/"
}

# JSON string escaping using python3 (stdin).
vs_json_escape() {
    python3 -c 'import json,sys; sys.stdout.write(json.dumps(sys.stdin.read(), ensure_ascii=False))'
}

vs_mktemp() {
    _dirflag=
    [ "${1:-}" = "-d" ] && { _dirflag=-d; shift; }
    if [ -n "${TMPDIR:-}" ] && [ -d "${TMPDIR:-}" ]; then
        mktemp $_dirflag "${TMPDIR}/vs.XXXXXX"
    else
        mktemp $_dirflag /tmp/vs.XXXXXX
    fi
}

# Conservative numeric guard: accept only digits, optional decimal and unit suffix.
vs_parse_size() {
    _s=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed 's/[[:space:]]//g')
    case "$_s" in
        ''|*[!0-9a-z.]*) return 1 ;;
    esac
    _num=$(printf '%s' "$_s" | sed 's/[^0-9.].*$//')
    [ -n "$_num" ] || return 1
    case "$_s" in
        *g|*gb|*gib) printf '%.0f\n' "$(awk -v n="$_num" 'BEGIN{print n*1024}')" ;;
        *m|*mb|*mib) printf '%.0f\n' "$(awk -v n="$_num" 'BEGIN{print n}')" ;;
        *k|*kb|*kib) printf '%.0f\n' "$(awk -v n="$_num" 'BEGIN{print n/1024}')" ;;
        *t|*tb|*tib) printf '%.0f\n' "$(awk -v n="$_num" 'BEGIN{print n*1024*1024}')" ;;
        '') return 1 ;;
        *) printf '%.0f\n' "$(awk -v n="$_num" 'BEGIN{print n/1024/1024}')" ;;
    esac
}

vs_fmt_size() {
    awk -v b="${1:-0}" 'BEGIN{
        if (b+0 < 1024) { printf "%d B\n", b; exit }
        if (b+0 < 1048576) { printf "%.1f KiB\n", b/1024; exit }
        if (b+0 < 1073741824) { printf "%.1f MiB\n", b/1048576; exit }
        printf "%.2f GiB\n", b/1073741824
    }'
}

vs_iso_ext() {
    case "$1" in
        *.iso|*.ISO) return 0 ;;
        *) return 1 ;;
    esac
}

vs_image_ext() {
    case "$1" in
        *.iso|*.ISO|*.wim|*.WIM|*.img|*.IMG|*.vhd|*.VHD|*.vhdx|*.VHDX|*.efi|*.EFI|*.vtoy|*.VTOY) return 0 ;;
        *) return 1 ;;
    esac
}

vs_basename() { basename -- "$1"; }
vs_dirname()  { dirname -- "$1"; }

# Canonical in-volume path starting with / (Ventoy image paths are volume-relative).
vs_volpath() {
    _p=$1
    case "$_p" in
        /*) printf '%s\n' "$_p" ;;
        *)  printf '/%s\n' "$_p" ;;
    esac
}

vs_table() {
    # args: header1|width, ... then rows delimited by | on stdin
    awk -F'|' -v hdr="$*" 'BEGIN{
        n=split(hdr, h, ",");
        for (i=1;i<=n;i++) {
            split(h[i], p, ":");
            name[i]=p[1]; width[i]=p[2]+0;
            printf "%-*s  ", width[i], name[i];
            for (j=1;j<=width[i];j++) printf "-";
            printf "  ";
        }
        print "";
    }
    { for (i=1;i<=NF && i<=n;i++) printf "%-*s  ", width[i], $i; print "" }'
}

vs_json() {
    python3 "$VS_LIB/vjson.py" "$@"
}

vs_probefile() {
    python3 "$VS_LIB/isoprobe.py" "$@"
}
