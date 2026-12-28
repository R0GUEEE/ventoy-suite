# shellcheck shell=bash
# Disk image construction and Ventoy seeding

qemu_ensure_fixtures() {
    local kind=$1 dir="$QEMU_HOME/fixtures/$1"
    mkdir -p "$dir"
    if [ "$kind" = minimal ]; then
        python3 "$SUITE_HOME/tests/mkiso.py" "$dir/ubuntu-24.04.1-desktop-amd64.iso" "UBUNTU 24.04"
    elif [ "$kind" = library ]; then
        python3 "$SUITE_HOME/tests/mkiso.py" "$dir/ubuntu-24.04.1-desktop-amd64.iso" "UBUNTU 24.04"
        python3 "$SUITE_HOME/tests/mkiso.py" "$dir/archlinux-2026.12.01-x86_64.iso" "ARCH_202612"
        python3 "$SUITE_HOME/tests/mkiso.py" "$dir/en_windows_11_pro_x64.iso" "WIN11"
        python3 "$SUITE_HOME/tests/mkiso.py" "$dir/alpine-3.21.0-aarch64.iso" "ALPINE" noboot
    fi
    printf '%s\n' "$dir"
}

qemu_seed_volume() {
    local mnt=$1 kind=${QP[iso_fixture]:-minimal} fdir patch
    [ "$kind" = none ] || {
        fdir=$(qemu_ensure_fixtures "$kind")
        mkdir -p "$mnt/ISO"
        cp -a "$fdir/." "$mnt/ISO/"
    }
    if [ "${QP[pack]:-none}" = boot-pack ]; then
        bash "$SUITE_HOME/pack/install.sh" --root "$mnt" --force >/dev/null
    fi
    if [ "${QP[catalog]:-no}" = yes ]; then
        bash "$SUITE_HOME/bin/ventoy-suite" --root "$mnt" iso catalog --apply >/dev/null
    fi
    if [ -n "${QP[persistence_image]:-}" ]; then
        bash "$SUITE_HOME/bin/ventoy-suite" --root "$mnt" \
            --release "${QEMU_RELEASE}" persistence add \
            "${QP[persistence_image]}" "${QP[persistence_mb]:-16}" >/dev/null
    fi
    if [ -n "${QP[config_patch]:-}" ]; then
        patch=${QP[config_patch]}
        case "$patch" in /*) ;; *) patch="$(dirname "${QP[file]}")/$patch" ;; esac
        [ -f "$patch" ] || { qemu_err "config_patch not found: $patch"; return 1; }
        python3 "$SUITE_HOME/lib/vjson.py" merge "$mnt/ventoy/ventoy.json" "$patch" >/dev/null
    fi
    python3 "$SUITE_HOME/lib/vjson.py" validate "$mnt/ventoy/ventoy.json" >/dev/null
}

qemu_mount_data_partition() {
    local loop=$1 mnt=$2 p fs mounted=
    mkdir -p "$mnt"
    for p in "${loop}"p* "${loop}"[0-9]*; do
        [ -b "$p" ] || continue
        for fs in exfat vfat ntfs3 ntfs; do
            if mount -t "$fs" "$p" "$mnt" 2>/dev/null; then
                mounted=$p
                break 2
            fi
        done
        if command -v mount.exfat-fuse >/dev/null 2>&1 && mount.exfat-fuse "$p" "$mnt" 2>/dev/null; then
            mounted=$p
            break
        fi
    done
    [ -n "$mounted" ] || { qemu_err "could not mount a Ventoy data partition on $loop"; return 1; }
    printf '%s\n' "$mounted"
}

qemu_image_build() {
    local image=$1 profile=$2 vdir installer loop mnt part opts=()
    qemu_load_profile "$profile" || return 1
    [ -d "$(dirname -- "$image")" ] || mkdir -p "$(dirname -- "$image")"

    if [ "$QEMU_MOCK" = 1 ]; then
        python3 "$QEMU_HOME/lib/mkimage.py" "$image" \
            --size-mb "${QEMU_SIZE_MB}" --style "${QP[partition_style]}" \
            ${QP[secure_boot]:+--secure} >/dev/null || return 1
        printf '%s\n' "${QP[mock_serial]:-Ventoy boot menu}" > "$image.serial"
        qemu_info "mock image ready: $image (${QP[partition_style]})"
    else
        [ "$(id -u)" = 0 ] || { qemu_err "real image build requires root"; return 1; }
        qemu_have losetup || { qemu_err "losetup missing"; return 1; }
        vdir=$(bash "$SUITE_HOME/bin/ventoy-suite" --release "$QEMU_RELEASE" release fetch "$QEMU_RELEASE") || return 1
        installer="$vdir/Ventoy2Disk.sh"
        [ -f "$installer" ] || { qemu_err "Ventoy2Disk.sh missing in $vdir"; return 1; }
        truncate -s "${QEMU_SIZE_MB}M" "$image" 2>/dev/null \
            || dd if=/dev/zero of="$image" bs=1M count=0 seek="$QEMU_SIZE_MB" 2>/dev/null
        loop=$("$VS_LOSETUP_BIN" -f --show "$image") || { qemu_err "losetup attach failed"; return 1; }
        [ "${QP[partition_style]}" = gpt ] && opts+=(-g)
        [ "${QP[secure_boot]}" = yes ] && opts+=(-s) || opts+=(-S)
        (cd "$vdir" && bash Ventoy2Disk.sh -i "${opts[@]}" -L VENTOY "$loop") \
            || { "$VS_LOSETUP_BIN" -d "$loop"; qemu_err "Ventoy2Disk.sh install failed"; return 1; }
        "$VS_LOSETUP_BIN" -d "$loop"
        loop=$("$VS_LOSETUP_BIN" -P -f --show "$image") || { qemu_err "losetup -P failed"; return 1; }
        mnt=$(vs_mktemp -d)
        part=$(qemu_mount_data_partition "$loop" "$mnt") || { "$VS_LOSETUP_BIN" -d "$loop"; rmdir "$mnt"; return 1; }
        qemu_seed_volume "$mnt" || { umount "$mnt"; "$VS_LOSETUP_BIN" -d "$loop"; rmdir "$mnt"; return 1; }
        umount "$mnt" || { qemu_err "umount failed"; return 1; }
        "$VS_LOSETUP_BIN" -d "$loop"
        rmdir "$mnt" 2>/dev/null || true
    fi

    python3 "$QEMU_HOME/lib/probe_image.py" "$image" --compact > "$image.probe.json" || return 1
    python3 - "$image.probe.json" "${QP[partition_style]}" <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
want=sys.argv[2]
if not d.get("ventoy_installed"):
    print("error: Ventoy boot marker absent", file=sys.stderr); sys.exit(1)
if d.get("style") != want:
    print("error: expected %s style, got %s" % (want, d.get("style")), file=sys.stderr); sys.exit(1)
parts = d["gpt_partitions"] if want == "gpt" else d["mbr_partitions"]
if len(parts) < 2:
    print("error: expected >= 2 partitions, got %d" % len(parts), file=sys.stderr); sys.exit(1)
PY
}
