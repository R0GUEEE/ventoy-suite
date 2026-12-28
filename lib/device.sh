# Block device discovery and Ventoy2Disk wrappers
# shellcheck shell=sh

vs_dev_is_block() {
    [ -b "$1" ] || return 1
}

vs_dev_base() {
    # /dev/nvme0n1p2 -> nvme0n1 ; /dev/sdb1 -> sdb ; /dev/mmcblk0p1 -> mmcblk0
    _b=$(basename -- "$1")
    printf '%s\n' "$_b" | sed -E 's/(p[0-9]+|[0-9]+)$//'
}

vs_dev_size_bytes() {
    _d=$1
    if [ -r "/sys/block/$(vs_dev_base "$_d")/size" ]; then
        awk -v s="$(cat "/sys/block/$(vs_dev_base "$_d")/size")" 'BEGIN{print s*512}'
    elif command -v blockdev >/dev/null 2>&1; then
        blockdev --getsize64 "$_d" 2>/dev/null
    fi
}

vs_dev_mounted_at() {
    _base=$(vs_dev_base "$1")
    [ -r /proc/mounts ] || return 1
    awk -v b="$_base" '$1 ~ "/dev/" b "([0-9]|p[0-9])?$" {print $2}' /proc/mounts
}

vs_dev_is_system() {
    _mounts=$(vs_dev_mounted_at "$1")
    for _m in $VS_SYSTEM_MOUNTS; do
        case "$_mounts" in
            *" $_m"*|"$_m"|*"$_m "*|*"$_m"*) return 0 ;;
        esac
    done
    return 1
}

VS_SYSTEM_MOUNTS='/ /boot /boot/efi /usr /var /home /etc /opt /lib /sys /proc'

vs_dev_list() {
    [ -d /sys/block ] || { vs_warn "no /sys/block on this platform"; return 0; }
    printf 'DEVICE            SIZE       REMOVABLE  MODEL                       MOUNTS\n'
    for _d in /sys/block/*; do
        _name=$(basename -- "$_d")
        case "$_name" in
            loop*|ram*|dm-*|zram*) continue ;;
        esac
        _dev=/dev/$_name
        [ -b "$_dev" ] || continue
        _sz=$(vs_fmt_size "$(vs_dev_size_bytes "$_dev")")
        _rem=$(cat "$_d/removable" 2>/dev/null || echo 0)
        [ "$_rem" = 1 ] && _rem=yes || _rem=no
        _model=$(cat "$_d/device/model" 2>/dev/null | tr -s ' ' | sed 's/^ *//;s/ *$//')
        [ -n "$_model" ] || _model=$(cat "$_d/model" 2>/dev/null || echo '-')
        _mnt=$(vs_dev_mounted_at "$_dev" | tr '\n' ',' | sed 's/,$//')
        [ -z "$_mnt" ] && _mnt='-'
        printf '%-17s %-10s %-10s %-27s %s\n' "$_dev" "$_sz" "$_rem" "$_model" "$_mnt"
    done
}

vs_dev_validate() {
    _dev=$1
    if ! vs_dev_is_block "$_dev"; then
        [ "$VS_DRY_RUN" = 1 ] && { vs_warn "dry-run: not a block device: $_dev"; return 0; }
        vs_die "not a block device: $_dev"
    fi
    if [ "$VS_FORCE" != 1 ]; then
        if vs_dev_is_system "$_dev"; then
            vs_die "device $_dev hosts system mounts; refusing (use --force only if certain)"
        fi
        _m=$(vs_dev_mounted_at "$_dev")
        [ -z "$_m" ] || vs_die "device $_dev has mounted partitions: $_m (unmount first)"
    fi
}

vs_dev_ventoy_info() {
    _dev=$1
    _ver=${2:-}
    if [ -n "$_ver" ] && [ -f "$(vs_release_installer "$_ver")" ]; then
        (cd "$(dirname -- "$(vs_release_installer "$_ver")")" && bash Ventoy2Disk.sh -l "$_dev")
        return $?
    fi
    if command -v blkid >/dev/null 2>&1; then
        blkid "$_dev"* 2>/dev/null || true
    fi
    if command -v sfdisk >/dev/null 2>&1; then
        sfdisk -l "$_dev" 2>/dev/null || true
    fi
    return 0
}

# Mount the Ventoy data partition (contains /ventoy/ventoy.json).
vs_dev_mount() {
    _dev=$1
    _mnt=${2:-}
    vs_need mkdir mount
    [ -n "$_mnt" ] || _mnt=$(vs_mktemp -d)
    mkdir -p "$_mnt"
    _parts=$(ls -1 "${_dev}"* 2>/dev/null | grep -E "${_dev}(p)?[0-9]+$" | sort -V)
    for _p in $_parts; do
        mount "$_p" "$_mnt" 2>/dev/null || continue
        if [ -f "$_mnt/ventoy/ventoy.json" ]; then
            printf '%s\n' "$_mnt"
            return 0
        fi
        umount "$_mnt" 2>/dev/null || true
    done
    vs_err "no Ventoy data partition found on $_dev"
    rmdir "$_mnt" 2>/dev/null || true
    return 1
}

# Run Ventoy2Disk.sh with the resolved command and options.
vs_disk_op() {
    _cmd=$1; _dev=$2; _ver=$3; shift 3
    _dir=$(vs_release_fetch "$_ver") || return 1
    [ -f "$_dir/Ventoy2Disk.sh" ] || vs_die "missing Ventoy2Disk.sh for $_ver"
    vs_dev_validate "$_dev"
    vs_info "running Ventoy $_ver: Ventoy2Disk.sh $_cmd $* $_dev"
    (cd "$_dir" && vs_run bash Ventoy2Disk.sh "$_cmd" "$@" "$_dev")
}
