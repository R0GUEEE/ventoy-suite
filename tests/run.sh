#!/usr/bin/env bash
# Functional test suite for ventoy-suite.
set -u
SUITE_HOME=$(cd "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
VS="$SUITE_HOME/bin/ventoy-suite"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK/tmp"
mkdir -p "$TMPDIR"
ROOT="$WORK/volume"
CFG="$WORK/config"
CACHE="$WORK/cache"
PASS=0 FAIL=0

check() {
    local name=$1; shift
    if "$@" >"$WORK/out" 2>"$WORK/err"; then
        PASS=$((PASS+1))
    else
        FAIL=$((FAIL+1))
        printf 'FAIL: %s\n' "$name"
        sed 's/^/  out: /' "$WORK/out" | head -10
        sed 's/^/  err: /' "$WORK/err" | head -10
    fi
}
eq() { # eq NAME EXPECTED ACTUAL
    if [ "$2" = "$3" ]; then PASS=$((PASS+1)); else
        FAIL=$((FAIL+1)); printf 'FAIL: %s (got %q want %q)\n' "$1" "$3" "$2"
    fi
}
contains() {
    grep -Fq -- "$2" "$1"
}
V() { "$VS" --config "$CFG" --cache "$CACHE" --root "$ROOT" "$@"; }

# --- Fixture: synthetic Ventoy volume ---
mkdir -p "$ROOT/ventoy" "$ROOT/ISO/Linux" "$ROOT/ISO/Windows"
cp "$SUITE_HOME/templates/ventoy.json" "$ROOT/ventoy/ventoy.json"
python3 "$SUITE_HOME/tests/mkiso.py" "$ROOT/ISO/Linux/ubuntu-24.04.1-desktop-amd64.iso" "UBUNTU 24.04"
python3 "$SUITE_HOME/tests/mkiso.py" "$ROOT/ISO/Linux/archlinux-2026.12.01-x86_64.iso" "ARCH_202612"
python3 "$SUITE_HOME/tests/mkiso.py" "$ROOT/ISO/Windows/en_windows_11_pro_x64.iso" "WIN11"
python3 "$SUITE_HOME/tests/mkiso.py" "$ROOT/ISO/Linux/alpine-3.21.0-aarch64.iso" "ALPINE" noboot
printf 'duplicate content' > "$ROOT/ISO/Linux/dup-a.iso"
printf 'duplicate content' > "$ROOT/ISO/dup-b.iso"

# --- CLI basics ---
check "version" "$VS" --version
check "help" "$VS" help
check "help install" "$VS" help install
check "status" V status
check "status json" V --json status
check "diag" V diag
check "diag json" V --json diag
check "list volumes" "$VS" --cache "$CACHE" list --volumes
eq "version string" "ventoy-suite 1.0.0" "$("$VS" --version)"

# --- Config ---
check "config list" V config list
eq "config default sha_alg" "sha256" "$(V config get sha_alg)"
check "config set" V config set iso_dirs /ISO
eq "config get iso_dirs" "/ISO" "$(V config get iso_dirs)"
check "config init" V config init
check "config validate" V config validate
check "config diff" V config diff "$SUITE_HOME/templates/ventoy.json"

# --- Common helpers ---
. "$SUITE_HOME/lib/common.sh"
. "$SUITE_HOME/lib/device.sh"
eq "parse_size 512M" "512" "$(vs_parse_size 512M)"
eq "parse_size 2G" "2048" "$(vs_parse_size 2G)"
eq "fmt_size 1048576" "1.0 MiB" "$(vs_fmt_size 1048576)"
eq "shell quote" "'a b'" "$(vs_q 'a b')"
eq "dev_base sdb1" "sdb" "$(vs_dev_base /dev/sdb1)"
eq "dev_base nvme0n1p3" "nvme0n1" "$(vs_dev_base /dev/nvme0n1p3)"

# --- vjson.py ---
J="$WORK/test.json"
printf '{"control":[{"VTOY_DEFAULT_MENU_MODE":"0"}],"menu_alias":[{"image":"/a.iso","alias":"A"}]}' > "$J"
check "vjson validate" python3 "$SUITE_HOME/lib/vjson.py" validate "$J"
printf '{ bad json' > "$WORK/bad.json"
check "vjson reject bad" sh -c "! python3 '$SUITE_HOME/lib/vjson.py' validate '$WORK/bad.json'"
printf '{"control":[{"A":"1"}],"future_key":42}' > "$J"
check "vjson strict reject unknown" sh -c "! python3 '$SUITE_HOME/lib/vjson.py' validate --strict '$J'"
printf '{"control":[{"image":"/a","alias":1}]}' > "$J"
check "vjson reject extra key in control" sh -c "! python3 '$SUITE_HOME/lib/vjson.py' validate '$J'"
printf '{"menu_alias":[{"image":"/a.iso","alias":"A"},{"image":"/b.iso","alias":"B"}]}' > "$J"
printf '{"menu_alias":[{"image":"/b.iso","alias":"B2"}]}' > "$WORK/p.json"
check "vjson merge" python3 "$SUITE_HOME/lib/vjson.py" merge "$J" "$WORK/p.json"
eq "vjson merge identity" "2" "$(python3 -c 'import json;print(len(json.load(open("'"$J"'"))["menu_alias"]))')"
eq "vjson merged B2" "B2" "$(python3 -c 'import json;print([x for x in json.load(open("'"$J"'"))["menu_alias"] if x["image"]=="/b.iso"][0]["alias"])')"
printf '\xef\xbb\xbf{"control":[]}' > "$WORK/bom.json"
check "vjson reject BOM" sh -c "! python3 '$SUITE_HOME/lib/vjson.py' validate '$WORK/bom.json'"

# --- isoprobe.py ---
check "isoprobe" V iso info ISO/Linux/ubuntu-24.04.1-desktop-amd64.iso
eq "probe volume id" "UBUNTU 24.04" "$(V iso info ISO/Linux/ubuntu-24.04.1-desktop-amd64.iso | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["volume_id"])')"
eq "probe family" "ubuntu" "$(V iso info ISO/Linux/ubuntu-24.04.1-desktop-amd64.iso | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["family"])')"
eq "probe arch" "aarch64" "$(V iso info ISO/Linux/alpine-3.21.0-aarch64.iso | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["arch"])')"
eq "probe not bootable" "False" "$(V iso info ISO/Linux/alpine-3.21.0-aarch64.iso | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["bootable"])')"

# --- ISO library ---
check "iso scan json" V --json iso scan
check "iso table" V iso table
check "iso scan --hash" V --json iso scan --hash
check "iso hash" V iso hash
eq "sidecar created" "yes" "$([ -f "$ROOT/ISO/Linux/ubuntu-24.04.1-desktop-amd64.iso.sha256" ] && echo yes)"
check "iso verify" V iso verify
printf '0000000000000000000000000000000000000000000000000000000000000000  dup-a.iso\n' > "$ROOT/ISO/Linux/dup-a.iso.sha256"
check "iso verify detect failure" sh -c "! '$VS' --config '$CFG' --cache '$CACHE' --root '$ROOT' iso verify '$ROOT/ISO/Linux/dup-a.iso'"
V iso hash "$ROOT/ISO/Linux/dup-a.iso"
check "iso verify explicit expect" V --expect "$(sha256sum "$ROOT/ISO/dup-b.iso" | awk '{print $1}')" iso verify "$ROOT/ISO/dup-b.iso"
check "iso dedupe" V iso dedupe
check "iso dedupe --delete --yes" V --yes iso dedupe --delete
eq "dedupe removed one" "1" "$(for f in "$ROOT/ISO/Linux/dup-a.iso" "$ROOT/ISO/dup-b.iso"; do [ -f "$f" ] && echo x; done | wc -l)"
check "iso catalog" V iso catalog
check "iso catalog --apply" V iso catalog --apply
eq "catalog alias count" "5" "$(python3 -c 'import json;print(len(json.load(open("'"$ROOT"'/ventoy/ventoy.json"))["menu_alias"]))')"
check "inventory csv" V inventory
check "inventory json" V inventory --format json
check "inventory md" V inventory --format md

# --- Control keys ---
check "control keys" V control keys
check "control list" V control list
check "control get" V control get VTOY_DEFAULT_MENU_MODE
eq "control get value" "0" "$(V control get VTOY_DEFAULT_MENU_MODE)"
check "control set" V control set VTOY_MENU_TIMEOUT 15
eq "control set value" "15" "$(V control get VTOY_MENU_TIMEOUT)"
check "control reject unknown" sh -c "! '$VS' --config '$CFG' --cache '$CACHE' --root '$ROOT' control set BOGUS_KEY 1"

# --- Plugins ---
check "plugin list" V plugin list
check "plugin enable control" V plugin enable control
check "plugin disable control" V plugin disable control
check "plugin template" V plugin template
eq "grub menu created" "yes" "$([ -f "$ROOT/ventoy/ventoy_grub.cfg" ] && echo yes)"
check "plugin enable grub_menu" V plugin enable grub_menu
check "plugin disable grub_menu" V plugin disable grub_menu
eq "grub menu removed" "no" "$(if [ -f "$ROOT/ventoy/ventoy_grub.cfg" ]; then echo yes; else echo no; fi)"

# --- Themes ---
mkdir -p "$WORK/mytheme"
printf 'title: "NOCTIS"\n' > "$WORK/mytheme/theme.txt"
check "theme list" V theme list
check "theme install" V theme install "$WORK/mytheme" --set
eq "theme active file" "/ventoy/theme/mytheme/theme.txt" "$(V theme list | awk '$2=="yes"{print $3}')"
check "theme set gfxmode" V theme set mytheme --gfxmode 1920x1080 --display-mode GUI
eq "theme gfxmode" "1920x1080" "$(python3 -c 'import json;print(json.load(open("'"$ROOT"'/ventoy/ventoy.json"))["theme"]["gfxmode"])')"

# --- Persistence ---
check "persistence list empty" V persistence list
check "persistence add" V --release 1.1.19 persistence add /ISO/Linux/ubuntu-24.04.1-desktop-amd64.iso 16
eq "persistence backend size" "16" "$(python3 -c 'import os,sys;print(os.path.getsize(sys.argv[1])//1048576)' "$ROOT/ventoy/persistence/ubuntu-24.04.1-desktop-amd64.dat")"
eq "persistence entry" "/ventoy/persistence/ubuntu-24.04.1-desktop-amd64.dat" "$(python3 -c 'import json;print(json.load(open("'"$ROOT"'/ventoy/ventoy.json"))["persistence"][0]["backend"])')"
check "persistence list" V persistence list
check "persistence extend" V --release 1.1.19 persistence extend /ISO/Linux/ubuntu-24.04.1-desktop-amd64.iso 4
eq "persistence extended size" "20" "$(python3 -c 'import os,sys;print(os.path.getsize(sys.argv[1])//1048576)' "$ROOT/ventoy/persistence/ubuntu-24.04.1-desktop-amd64.dat")"
check "persistence remove" V persistence remove /ISO/Linux/ubuntu-24.04.1-desktop-amd64.iso --delete-file
eq "persistence backend gone" "no" "$(if [ -f "$ROOT/ventoy/persistence/ubuntu-24.04.1-desktop-amd64.dat" ]; then echo yes; else echo no; fi)"

# --- Release plumbing with local file:// GitHub mirror (no loopback TCP needed) ---
FAKE="$WORK/fake-github"
REL="$FAKE/ventoy/Ventoy/releases/download/v1.1.19"
mkdir -p "$FAKE/api/repos/ventoy/Ventoy" "$REL" "$FAKE/src/tool" "$FAKE/src/boot" "$FAKE/src/ventoy"
for f in Ventoy2Disk.sh VentoyPlugson.sh VentoyWeb.sh VentoyVlnk.sh CreatePersistentImg.sh ExtendPersistentImg.sh tool/VentoyWorker.sh tool/ventoy_lib.sh; do
    printf '#!/bin/sh\necho fake\n' > "$FAKE/src/$f"
done
printf 'boot' > "$FAKE/src/boot/boot.img"
printf '1.1.19\n' > "$FAKE/src/ventoy/version"
tar -czf "$REL/ventoy-1.1.19-linux.tar.gz" -C "$FAKE/src" .
python3 -c '
import hashlib,sys
p=sys.argv[1]; h=hashlib.sha256(open(p,"rb").read()).hexdigest()
open(sys.argv[2],"w").write("%s  ventoy-1.1.19-linux.tar.gz\n" % h)' \
    "$REL/ventoy-1.1.19-linux.tar.gz" "$REL/sha256.txt"
python3 -c '
import json,sys
json.dump([{"tag_name":"v1.1.19","published_at":"2026-12-04T00:00:00Z",
 "assets":[{"name":"ventoy-1.1.19-linux.tar.gz"},{"name":"sha256.txt"}]}],open(sys.argv[1],"w"))' \
    "$FAKE/api/repos/ventoy/Ventoy/releases"
RAPI="file://$FAKE/api"
RDL="file://$FAKE"
C2="$WORK/cache2"
eq "release latest via local API" "1.1.19" "$(
    VS_GITHUB_API="$RAPI" VS_GITHUB_DOWNLOAD="$RDL" \
    "$VS" --config "$CFG" --cache "$C2" release latest)"
check "release list via API" sh -c '
    VS_GITHUB_API="'"$RAPI"'" VS_GITHUB_DOWNLOAD="'"$RDL"'" \
    '"$VS"' --config "'"$CFG"'" --cache "'"$C2"'" release list | grep -q 1.1.19'
check "release fetch verified" sh -c '
    VS_GITHUB_API="'"$RAPI"'" VS_GITHUB_DOWNLOAD="'"$RDL"'" \
    '"$VS"' --config "'"$CFG"'" --cache "'"$C2"'" release fetch 1.1.19 >/dev/null'
eq "release installer extracted" "yes" "$(if [ -f "$C2/releases/1.1.19/Ventoy2Disk.sh" ]; then echo yes; else echo no; fi)"
check "release cached" sh -c '
    '"$VS"' --config "'"$CFG"'" --cache "'"$C2"'" release cached | grep -q 1.1.19'
printf 'corrupt' > "$C2/releases/ventoy-1.1.19-linux.tar.gz"
check "release reject corrupt" sh -c '
    ! VS_GITHUB_API="'"$RAPI"'" VS_GITHUB_DOWNLOAD="'"$RDL"'" \
      '"$VS"' --config "'"$CFG"'" --cache "'"$C2"'" --force release fetch 1.1.19 >/dev/null 2>&1'

# Restore valid tarball and use local mirror for dry-run device checks
cp "$REL/ventoy-1.1.19-linux.tar.gz" "$C2/releases/ventoy-1.1.19-linux.tar.gz"

# --- Device operation guards / dry run ---
check "install dry-run" sh -c '
    VS_GITHUB_API="'"$RAPI"'" VS_GITHUB_DOWNLOAD="'"$RDL"'" \
    '"$VS"' --config "'"$CFG"'" --cache "'"$C2"'" --release 1.1.19 \
      --dry-run --yes install /dev/null --gpt --no-secure 2>&1 | grep -q "Ventoy2Disk.sh -i -g -S /dev/null"'
check "install dry-run options" sh -c '
    '"$VS"' --config "'"$CFG"'" --cache "'"$C2"'" --release 1.1.19 \
      --dry-run --yes install /dev/null --gpt --reserve 1024 --label NOCTIS --nondestructive 2>&1 \
      | grep -q "Ventoy2Disk.sh -i -g -r 1024 -L NOCTIS -n /dev/null"'
check "update dry-run" sh -c '
    VS_GITHUB_API="'"$RAPI"'" VS_GITHUB_DOWNLOAD="'"$RDL"'" \
    '"$VS"' --config "'"$CFG"'" --cache "'"$C2"'" --release 1.1.19 \
      --dry-run --yes update /dev/null 2>&1 | grep -q "Ventoy2Disk.sh -u /dev/null"'
check "plugson dry-run" sh -c '
    VS_GITHUB_API="'"$RAPI"'" VS_GITHUB_DOWNLOAD="'"$RDL"'" \
    '"$VS"' --config "'"$CFG"'" --cache "'"$C2"'" --release 1.1.19 \
      --dry-run plugson '"$ROOT"' 2>&1 | grep -q "VentoyPlugson.sh"'
check "unknown command fails" sh -c '
    ! '"$VS"' --config "'"$CFG"'" --cache "'"$CACHE"'" boguscmd >/dev/null 2>&1'

# --- Integrated pack + qemu tracks ---
check "pack validate via CLI" "$VS" pack validate
check "pack test via CLI" "$VS" pack test
check "qemu list via CLI" "$VS" --mock qemu list
check "qemu mock all via CLI" "$VS" --mock --out "$WORK/cli-qemu" qemu all
check "qemu junit report via CLI" sh -c '
    '"$VS"' --mock --out "'"$WORK/cli-qemu"'" qemu report junit | grep -qF failures=\"0\"'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
