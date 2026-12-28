# Ventoy volume discovery and layout helpers
# shellcheck shell=sh

# Detect mounted Ventoy volumes by ventoy.json signature or label.
vs_detect_roots() {
    _found=''
    if [ -r /proc/mounts ]; then
        while read -r _dev _mp _fst _opts _rest; do
            case "$_dev" in
                /dev/*|/devdisk/*) ;;
                *) continue ;;
            esac
            _mp=$(printf '%s' "$_mp" | sed 's/\\040/ /g')
            if [ -f "$_mp/ventoy/ventoy.json" ]; then
                printf '%s\n' "$_mp"
            fi
        done < /proc/mounts | sort -u
    fi
    for _base in /media /mnt /run/media; do
        [ -d "$_base" ] || continue
        for _cand in "$_base"/* "$_base"/*/*; do
            [ -f "$_cand/ventoy/ventoy.json" ] || continue
            printf '%s\n' "$_cand"
        done
    done | sort -u
}

vs_pick_root() {
    [ -n "${VS_ROOT:-}" ] && { printf '%s\n' "$VS_ROOT"; return 0; }
    _roots=$(vs_detect_roots)
    case "$(printf '%s\n' "$_roots" | sed '/^$/d' | wc -l)" in
        0) vs_die "no Ventoy volume found; specify --root DIR or install Ventoy first" ;;
        1) printf '%s\n' "$_roots" ;;
        *) vs_die "multiple Ventoy volumes found; specify --root DIR:\n$_roots" ;;
    esac
}

vs_volume_init() {
    VS_ROOT=$(vs_pick_root)
    # Strip trailing slash, but keep "/"
    while [ "${#VS_ROOT}" -gt 1 ] && [ "${VS_ROOT%/}" != "$VS_ROOT" ]; do
        VS_ROOT=${VS_ROOT%/}
    done
    VS_VENTOY_DIR="$VS_ROOT/ventoy"
    VS_VENTOY_JSON="$VS_VENTOY_DIR/ventoy.json"
    VS_GRUB_CFG="$VS_VENTOY_DIR/ventoy_grub.cfg"
    VS_HOST_PLUGIN_DIR="$VS_ROOT/${VS_PLUGIN_DIR#/}"
    VS_HOST_THEME_DIR="$VS_ROOT/${VS_THEME_DIR#/}"
    VS_HOST_PERSISTENCE_DIR="$VS_ROOT/${VS_PERSISTENCE_DIR#/}"
    if [ -n "$VS_ROOT" ] && [ ! -d "$VS_ROOT" ]; then
        vs_die "volume root does not exist: $VS_ROOT"
    fi
}

vs_is_ventoy() {
    [ -f "$1/ventoy/ventoy.json" ] || return 1
    [ -d "$1/ventoy" ] || return 1
}

vs_volume_layout() {
    vs_need mkdir
    mkdir -p "$VS_VENTOY_DIR" \
             "$VS_VENTOY_DIR/plugins" \
             "$VS_VENTOY_DIR/theme" \
             "$VS_VENTOY_DIR/persistence" \
             "$VS_VENTOY_DIR/script" \
             "$VS_VENTOY_DIR/icons" \
             "$VS_VENTOY_DIR/driver"
    if [ ! -f "$VS_VENTOY_JSON" ]; then
        cp "$VS_TPL/ventoy.json" "$VS_VENTOY_JSON"
        vs_ok "created $VS_VENTOY_JSON"
    fi
}

vs_backup_json() {
    [ "$VS_AUTO_BACKUP" = 1 ] || return 0
    [ -f "$VS_VENTOY_JSON" ] || return 0
    _ts=$(date -u +%Y%m%dT%H%M%SZ)
    _bak="$VS_VENTOY_JSON.bak.$_ts"
    cp "$VS_VENTOY_JSON" "$_bak"
    # prune old backups
    _n=${VS_BACKUP_COUNT:-10}
    _old=$(ls -1 "$VS_VENTOY_JSON".bak.* 2>/dev/null | sort -r | awk -v n="$_n" 'NR>n')
    for _f in $_old; do rm -f -- "$_f"; done
    vs_debug "backup: $_bak"
}

vs_volume_summary() {
    _isos=$(vs_find_images | wc -l)
    _cfg=no
    [ -f "$VS_VENTOY_JSON" ] && _cfg=yes
    printf 'root=%s\nventoy_json=%s\niso_count=%s\n' "$VS_ROOT" "$VS_VENTOY_JSON" "$_isos"
    if command -v df >/dev/null 2>&1; then
        df -Pk "$VS_ROOT" 2>/dev/null | awk 'NR==2{printf "size_kb=%s\nused_kb=%s\nfree_kb=%s\n", $2,$3,$4}'
    fi
    printf 'ventoy_json_present=%s\n' "$_cfg"
}

# Find all Ventoy bootable image files under the volume root.
vs_find_images() {
    [ -d "$VS_ROOT" ] || return 0
    find "$VS_ROOT" -type f \( \
        -iname '*.iso' -o -iname '*.wim' -o -iname '*.img' -o \
        -iname '*.vhd' -o -iname '*.vhdx' -o -iname '*.efi' -o -iname '*.vtoy' \
    \) ! -path "$VS_ROOT/ventoy/*" 2>/dev/null | sort
}

vs_relpath() {
    _p=$1
    case "$_p" in
        "$VS_ROOT"/*) printf '/%s\n' "${_p#"$VS_ROOT"/}" ;;
        /*) printf '%s\n' "$_p" ;;
        *) printf '/%s\n' "$_p" ;;
    esac
}
