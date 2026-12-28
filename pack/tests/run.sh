#!/usr/bin/env bash
# Functional tests for the Ventoy boot plugin pack.
set -u
PACK=$(cd "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
SUITE=$(cd "$PACK/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
PASS=0 FAIL=0
check() { local name=$1; shift
    if "$@" >"$WORK/out" 2>"$WORK/err"; then PASS=$((PASS+1)); else
        FAIL=$((FAIL+1)); printf 'FAIL: %s\n' "$name"; sed 's/^/  out: /' "$WORK/out" | head -8; sed 's/^/  err: /' "$WORK/err" | head -8; fi; }
eq() { if [ "$2" = "$3" ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL: %s (got %q want %q)\n' "$1" "$3" "$2"; fi; }

check "generate assets" python3 "$PACK/gen-assets.py" "$PACK/ventoy"
check "validate pack" python3 "$PACK/validate.py"
eq "background exists" "yes" "$(if [ -f "$PACK/ventoy/theme/noctis/background.png" ]; then echo yes; else echo no; fi)"
eq "icon count" "20" "$(find "$PACK/ventoy/theme/noctis/icons" -name '*.png' | wc -l)"
eq "selection pixmaps" "9" "$(find "$PACK/ventoy/theme/noctis" -maxdepth 1 -name 'select_*.png' | wc -l)"
check "pack build" bash "$PACK/build.sh" "$WORK/pack.tar.gz"
eq "archive built" "yes" "$(if [ -f "$WORK/pack.tar.gz" ]; then echo yes; else echo no; fi)"
check "archive contains ventoy.json" sh -c "tar -tzf '$WORK/pack.tar.gz' | grep -q './ventoy/ventoy.json'"
check "archive contains theme" sh -c "tar -tzf '$WORK/pack.tar.gz' | grep -q './ventoy/theme/noctis/theme.txt'"

# Synthetic volume install/merge
ROOT="$WORK/volume"
mkdir -p "$ROOT/ventoy"
printf '{"control":[{"VTOY_MENU_TIMEOUT":"30"}],"theme":{"gfxmode":"1024x768"}}\n' > "$ROOT/ventoy/ventoy.json"
printf '#!/bin/sh\necho custom\n' > "$ROOT/ventoy/ventoy_grub.cfg"
check "install into volume" bash "$PACK/install.sh" --root "$ROOT"
eq "theme set by pack" "/ventoy/theme/noctis/theme.txt" "$(python3 -c 'import json;print(json.load(open("'"$ROOT"'/ventoy/ventoy.json"))["theme"]["file"])')"
eq "custom control preserved" "30" "$(python3 -c 'import json;d=json.load(open("'"$ROOT"'/ventoy/ventoy.json"));print([x["VTOY_MENU_TIMEOUT"] for x in d["control"] if "VTOY_MENU_TIMEOUT" in x][0])')"
eq "backup created" "yes" "$(ls "$ROOT/ventoy"/ventoy.json.pack-bak.* >/dev/null 2>&1 && echo yes)"
eq "grub cfg preserved" "#!/bin/sh
echo custom" "$(cat "$ROOT/ventoy/ventoy_grub.cfg")"
check "install --force --with-examples" bash "$PACK/install.sh" --root "$ROOT" --force --with-examples
eq "grub cfg replaced" "vtoyret" "$(grep -o vtoyret "$ROOT/ventoy/ventoy_grub.cfg" | head -1)"
eq "examples merged" "yes" "$(python3 -c 'import json;d=json.load(open("'"$ROOT"'/ventoy/ventoy.json"));print("yes" if "auto_install" in d else "no")')"
check "validate merged json" python3 "$SUITE/lib/vjson.py" validate "$ROOT/ventoy/ventoy.json"

# Validation must catch breakage
cp -a "$PACK/ventoy" "$WORK/broken"
printf 'menuentry "broken" {\n' > "$WORK/broken/ventoy_grub.cfg"
check "reject unbalanced grub cfg" sh -c "! python3 -c 'import sys;sys.path.insert(0,\"'"$PACK"'\");import validate;validate.check_grub(\"'"$WORK"'/broken/ventoy_grub.cfg\")'"
printf '{"theme":[]}' > "$WORK/broken/ventoy.json"
check "reject bad ventoy.json" sh -c "! python3 '$SUITE/lib/vjson.py' validate '$WORK/broken/ventoy.json'"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
