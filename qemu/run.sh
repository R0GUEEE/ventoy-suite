#!/usr/bin/env bash
# QEMU boot-test harness for Ventoy disks and configs.
set -u
QEMU_HOME=$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SUITE_HOME=$(cd "$QEMU_HOME/.." && pwd)
. "$SUITE_HOME/lib/common.sh"
. "$QEMU_HOME/lib/qemu-common.sh"
. "$QEMU_HOME/lib/qemu-image.sh"
. "$QEMU_HOME/lib/qemu-boot.sh"

QEMU_MOCK=0
QEMU_OUT="$QEMU_HOME/results"
QEMU_SIZE_MB=96
QEMU_RELEASE=1.1.19
QEMU_BIN=qemu-system-x86_64
VS_LOSETUP_BIN=losetup
QEMU_KEEP=0
ARGS=()

while (($#)); do
    case "$1" in
        --mock) QEMU_MOCK=1; shift ;;
        --out) QEMU_OUT=${2:-}; shift 2 ;;
        --size-mb) QEMU_SIZE_MB=${2:-}; shift 2 ;;
        --release) QEMU_RELEASE=${2:-}; shift 2 ;;
        --qemu-bin|--vs-qemu-bin) QEMU_BIN=${2:-}; shift 2 ;;
        --losetup-bin|--vs-losetup-bin) VS_LOSETUP_BIN=${2:-}; shift 2 ;;
        --keep) QEMU_KEEP=1; shift ;;
        -h|--help) ARGS=(help); break ;;
        *) ARGS+=("$1"); shift ;;
    esac
done
[ "${VS_QEMU_BIN:-}" ] && QEMU_BIN=$VS_QEMU_BIN

usage() {
    cat <<EOF
ventoy-suite qemu harness

Usage: qemu/run.sh [OPTIONS] COMMAND [PROFILE]

Commands:
  list                 List test profiles
  env                  Check QEMU/OVMF/loop prerequisites
  build PROFILE        Build a Ventoy disk image for a profile
  run PROFILE          Build and boot a profile, assert serial output
  all                  Run every profile
  report [text|json|junit]
  image PROFILE        Print the disk image path for a profile

Options:
  --mock               Use synthetic disk image + stub QEMU (no root/loop needed)
  --out DIR            Results directory (default qemu/results)
  --size-mb N          Disk image size in MiB (default 96)
  --release VER        Ventoy release for real image builds (default 1.1.19)
  --qemu-bin PATH      QEMU binary
  --losetup-bin PATH   losetup binary
  --keep               Keep disk images after running
EOF
}

qemu_profile_path() {
    local name=$1
    [ -f "$QEMU_HOME/profiles/$name.conf" ] || { qemu_err "unknown profile: $name"; return 1; }
    printf '%s\n' "$QEMU_HOME/profiles/$name.conf"
}

qemu_run_one() {
    local name=$1 pdir="$QEMU_OUT/$1" profile img rc=0
    profile=$(qemu_profile_path "$name") || return 1
    qemu_load_profile "$profile" || return 1
    img="$pdir/disk.img"
    qemu_info "profile $name (${QP[partition_style]}, ${QP[firmware]}, pack=${QP[pack]:-none})"
    qemu_image_build "$img" "$profile" || { qemu_err "image build failed: $name"; return 1; }
    qemu_boot_run "$img" "$pdir" || rc=1
    [ "$QEMU_KEEP" = 1 ] || { rm -f "$img" "$img.serial" "$img.probe.json"; }
    if [ "$rc" = 0 ]; then qemu_ok "PASS $name"; else qemu_err "FAIL $name"; fi
    return $rc
}

CMD=${ARGS[0]:-help}
ARGS=("${ARGS[@]:1}")
case "$CMD" in
    help|--help) usage ;;
    list) qemu_profile_names ;;
    env) qemu_env_check ;;
    build)
        [ -n "${ARGS[0]:-}" ] || { usage; exit 1; }
        profile=$(qemu_profile_path "${ARGS[0]}") || exit 1
        mkdir -p "$QEMU_OUT/${ARGS[0]}"
        qemu_image_build "$QEMU_OUT/${ARGS[0]}/disk.img" "$profile"
        ;;
    image)
        [ -n "${ARGS[0]:-}" ] || { usage; exit 1; }
        printf '%s\n' "$QEMU_OUT/${ARGS[0]}/disk.img"
        ;;
    run)
        [ -n "${ARGS[0]:-}" ] || { usage; exit 1; }
        qemu_run_one "${ARGS[0]}"
        ;;
    all)
        rc=0
        for name in $(qemu_profile_names); do
            qemu_run_one "$name" || rc=1
        done
        python3 "$QEMU_HOME/lib/qemu-report.py" "$QEMU_OUT" text
        exit $rc
        ;;
    report)
        python3 "$QEMU_HOME/lib/qemu-report.py" "$QEMU_OUT" "${ARGS[0]:-text}"
        ;;
    *) qemu_err "unknown command: $CMD"; usage; exit 1 ;;
esac
