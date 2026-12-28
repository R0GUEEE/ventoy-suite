#!/usr/bin/env bash
# Functional self-tests for the QEMU boot-test harness (no QEMU/root required).
set -u
QEMU=$(cd "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
PASS=0 FAIL=0
check() { local name=$1; shift
    if "$@" >"$WORK/out" 2>"$WORK/err"; then PASS=$((PASS+1)); else
        FAIL=$((FAIL+1)); printf 'FAIL: %s\n' "$name"; sed 's/^/  out: /' "$WORK/out" | head -8; sed 's/^/  err: /' "$WORK/err" | head -8; fi; }
eq() { if [ "$2" = "$3" ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL: %s (got %q want %q)\n' "$1" "$3" "$2"; fi; }
probe_field() { python3 "$QEMU/lib/probe_image.py" "$1" --compact | python3 -c 'import json,sys;print(json.load(sys.stdin)["'"$2"'"])'; }

# --- Image builder + probe ---
check "mkimage mbr" python3 "$QEMU/lib/mkimage.py" "$WORK/mbr.img" --size-mb 64 --style mbr
check "mkimage gpt" python3 "$QEMU/lib/mkimage.py" "$WORK/gpt.img" --size-mb 64 --style gpt --secure
check "probe mbr" python3 "$QEMU/lib/probe_image.py" "$WORK/mbr.img" --compact
eq "mbr style" "mbr" "$(probe_field "$WORK/mbr.img" style)"
eq "mbr ventoy installed" "True" "$(probe_field "$WORK/mbr.img" ventoy_installed)"
eq "mbr partitions" "2" "$(python3 "$QEMU/lib/probe_image.py" "$WORK/mbr.img" --compact | python3 -c 'import json,sys;print(len(json.load(sys.stdin)["mbr_partitions"]))')"
eq "gpt style" "gpt" "$(probe_field "$WORK/gpt.img" style)"
eq "gpt partitions" "2" "$(python3 "$QEMU/lib/probe_image.py" "$WORK/gpt.img" --compact | python3 -c 'import json,sys;print(len(json.load(sys.stdin)["gpt_partitions"]))')"
eq "gpt ventoy installed" "True" "$(probe_field "$WORK/gpt.img" ventoy_installed)"
check "probe nonexistent fails" sh -c "! python3 '$QEMU/lib/probe_image.py' '$WORK/nope.img'"

# --- CLI ---
check "list profiles" bash "$QEMU/run.sh" --mock list
eq "profile count" "6" "$(bash "$QEMU/run.sh" --mock list | wc -l)"
check "env check reports" sh -c "bash '$QEMU/run.sh' env | grep -F COMPONENT"
check "mock build" bash "$QEMU/run.sh" --mock --out "$WORK/res" build bios-mbr
eq "built image exists" "yes" "$(if [ -f "$WORK/res/bios-mbr/disk.img" ]; then echo yes; else echo no; fi)"
check "mock build gpt" bash "$QEMU/run.sh" --mock --out "$WORK/res" build uefi-gpt

# --- Mock boot + assertions ---
check "mock run all" bash "$QEMU/run.sh" --mock --out "$WORK/all" all
eq "all passed" "6" "$(python3 "$QEMU/lib/qemu-report.py" "$WORK/all" json | python3 -c 'import json,sys;print(json.load(sys.stdin)["passed"])')"
check "report text" bash "$QEMU/run.sh" --mock --out "$WORK/all" report text
check "report json" bash "$QEMU/run.sh" --mock --out "$WORK/all" report json
check "report junit" sh -c "bash '$QEMU/run.sh' --mock --out '$WORK/all' report junit | grep -q '<testsuite'"
eq "junit failures=0" "0" "$(bash "$QEMU/run.sh" --mock --out "$WORK/all" report junit | grep -o 'failures="[0-9]*"' | head -1 | grep -o '[0-9]*')"

# --- Negative assertion test ---
cat > "$QEMU/profiles/zz-fail-test.conf" <<'EOF'
name=zz-fail-test
description=Negative assertion test
partition_style=mbr
firmware=bios
expect=IMPOSSIBLE_STRING
mock_serial=Ventoy boot ok
EOF
check "negative profile fails" sh -c "! bash '$QEMU/run.sh' --mock --out '$WORK/bad' run zz-fail-test"
eq "junit records failure" "1" "$(bash "$QEMU/run.sh" --mock --out "$WORK/bad" report junit | grep -o 'failures="[0-9]*"' | head -1 | grep -o '[0-9]*')"
rm -f "$QEMU/profiles/zz-fail-test.conf"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
