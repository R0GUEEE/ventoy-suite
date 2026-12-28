# shellcheck shell=bash
# QEMU invocation and serial-log assertions

qemu_assert_log() {
    local log=$1 pat missing=0 found=0
    while IFS= read -r pat; do
        [ -n "$pat" ] || continue
        case "$pat" in
            re:*)
                if grep -Eq "${pat#re:}" "$log"; then found=$((found+1)); else
                    qemu_err "expected regex missing: ${pat#re:}"; missing=$((missing+1))
                fi ;;
            *)
                if grep -Fq -- "$pat" "$log"; then found=$((found+1)); else
                    qemu_err "expected string missing: $pat"; missing=$((missing+1))
                fi ;;
        esac
    done <<< "${QP[expect_list]}"
    while IFS= read -r pat; do
        [ -n "$pat" ] || continue
        if grep -Fq -- "$pat" "$log"; then
            qemu_err "forbidden string found: $pat"; missing=$((missing+1))
        fi
    done <<< "${QP[reject_list]}"
    printf '%s\n' "$found $missing"
}

qemu_boot_run() {
    local image=$1 out=$2 cmd=() code_bin firmware code vars rc=0 elapsed=0 t0 t1
    qemu_load_profile "${QP[file]}" || return 1
    mkdir -p "$out"
    : > "$out/serial.log"

    if [ "$QEMU_MOCK" = 1 ]; then
        cat "$image.serial" > "$out/serial.log"
        printf 'mock-qemu: booted %s with %s firmware\n' "$image" "${QP[firmware]}" >> "$out/serial.log"
    else
        code_bin=${QEMU_BIN:-qemu-system-x86_64}
        qemu_have "$code_bin" || { qemu_err "missing $code_bin"; return 1; }
        cmd=("$code_bin" -m "${QP[memory_mb]}" -smp 2 -display none -nographic
             -serial stdio -monitor none -no-reboot)
        if [ "${QP[firmware]}" = uefi ]; then
            firmware=$(qemu_firmware_path) || { qemu_err "OVMF firmware missing"; return 1; }
            cmd+=(-machine q35)
            vars=$(find /usr/share/OVMF /usr/share/qemu /usr/share/edk2-ovmf \
                   -name 'OVMF_VARS*.fd' 2>/dev/null | head -1)
            if [ -n "$vars" ]; then
                cp "$vars" "$out/OVMF_VARS.fd"
                cmd+=(-drive "if=pflash,format=raw,unit=0,file=$firmware,readonly=on"
                      -drive "if=pflash,format=raw,unit=1,file=$out/OVMF_VARS.fd")
            else
                cmd+=(-bios "$firmware")
            fi
        else
            cmd+=(-machine pc)
        fi
        cmd+=(-drive "file=$image,format=raw,if=virtio")
        qemu_info "booting ${QP[name]}: $(${VS_QEMU_BIN:+echo "$VS_QEMU_BIN"} ${QEMU_BIN:-qemu-system-x86_64})"
        t0=$(date +%s)
        timeout -s INT "${QP[timeout_s]}" "${cmd[@]}" > "$out/serial.log" 2>&1 || rc=$?
        t1=$(date +%s)
        elapsed=$((t1 - t0))
    fi

    read -r found missing < <(qemu_assert_log "$out/serial.log")
    local status=PASS
    if [ "$missing" -gt 0 ]; then
        status=FAIL
    elif [ "$rc" -eq 124 ] && [ "${QP[timeout_success]:-no}" != yes ]; then
        qemu_err "QEMU timed out without timeout_success=yes"
        status=FAIL
    elif [ "$rc" -ne 0 ] && [ "$rc" -ne 124 ]; then
        qemu_err "QEMU exited with status $rc"
        status=FAIL
    fi

    python3 - "$out/result.json" "${QP[name]}" "$status" "$rc" "$elapsed" "$found" "$missing" "$out/serial.log" <<'PY'
import json,sys
out,name,status,rc,elapsed,found,missing,log=sys.argv[1:9]
json.dump({"profile":name,"status":status,"qemu_rc":int(rc),"seconds":int(elapsed),
 "expect_matched":int(found),"failures":int(missing),"serial_log":log},
 open(out,"w",encoding="utf-8"),indent=2)
PY
    [ "$status" = PASS ]
}
