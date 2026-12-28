# shellcheck shell=bash
# Common helpers for the QEMU boot-test harness

declare -A QP=()

qemu_profile_files() {
    find "$QEMU_HOME/profiles" -maxdepth 1 -name '*.conf' | sort
}

qemu_profile_names() {
    qemu_profile_files | while IFS= read -r f; do basename "$f" .conf; done
}

qemu_load_profile() {
    local file=$1 key val
    [ -f "$file" ] || { printf 'profile not found: %s\n' "$file" >&2; return 1; }
    QP=()
    QP[file]="$file"
    QP[expect_list]=""
    QP[reject_list]=""
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in ''|'#'*) continue ;; esac
        key=${line%%=*}; val=${line#*=}
        case "$key" in
            expect) QP[expect_list]+="${QP[expect_list]:+$'\n'}$val" ;;
            reject) QP[reject_list]+="${QP[reject_list]:+$'\n'}$val" ;;
            *) QP[$key]=$val ;;
        esac
    done < "$file"
    QP[name]=${QP[name]:-$(basename "$file" .conf)}
    QP[description]=${QP[description]:-unnamed}
    QP[arch]=${QP[arch]:-x86_64}
    QP[firmware]=${QP[firmware]:-bios}
    QP[partition_style]=${QP[partition_style]:-mbr}
    QP[memory_mb]=${QP[memory_mb]:-1024}
    QP[timeout_s]=${QP[timeout_s]:-90}
    return 0
}

qemu_have() { command -v "$1" >/dev/null 2>&1; }

qemu_firmware_path() {
    local f
    for f in /usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/x64/OVMF_CODE.fd \
             /usr/share/qemu/OVMF.fd /usr/share/edk2-ovmf/OVMF_CODE.fd; do
        [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }
    done
    return 1
}

qemu_env_check() {
    local ok=0 c
    printf '%-24s %s\n' COMPONENT STATUS
    for c in qemu-system-x86_64 qemu-img losetup sfdisk mkfs.vfat tar python3; do
        if qemu_have "$c"; then printf '%-24s ok\n' "$c"; else printf '%-24s MISSING\n' "$c"; ok=1; fi
    done
    if qemu_firmware_path >/dev/null; then
        printf '%-24s %s\n' OVMF "$(qemu_firmware_path)"
    else
        printf '%-24s MISSING\n' OVMF; ok=1
    fi
    if [ -e /dev/loop-control ]; then
        printf '%-24s ok\n' '/dev/loop-control'
    else
        printf '%-24s MISSING\n' '/dev/loop-control'; ok=1
    fi
    if [ "$(id -u)" = 0 ]; then
        printf '%-24s ok\n' 'root'
    else
        printf '%-24s MISSING (need root for loop/Ventoy2Disk)\n' 'root'; ok=1
    fi
    return $ok
}

qemu_info() { printf '\033[1;34mqemu: %s\033[0m\n' "$*" >&2; }
qemu_ok()   { printf '\033[1;32mqemu: %s\033[0m\n' "$*" >&2; }
qemu_err()  { printf '\033[1;31mqemu: %s\033[0m\n' "$*" >&2; }
