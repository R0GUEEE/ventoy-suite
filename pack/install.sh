#!/usr/bin/env bash
# Install the NOCTIS boot plugin pack into a Ventoy volume.
set -eu
PACK_DIR=$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SUITE_HOME=$(cd "$PACK_DIR/.." && pwd)
ROOT=
WITH_EXAMPLES=0
FORCE=0
BACKUP=1

while (($#)); do
    case "$1" in
        --root) ROOT=${2:-}; shift 2 ;;
        --with-examples) WITH_EXAMPLES=1; shift ;;
        --force) FORCE=1; shift ;;
        --no-backup) BACKUP=0; shift ;;
        *) printf 'usage: install.sh --root DIR [--with-examples] [--force] [--no-backup]\n' >&2; exit 1 ;;
    esac
done
[ -n "$ROOT" ] || { printf 'missing --root DIR\n' >&2; exit 1; }
[ -d "$ROOT" ] || { printf 'root not found: %s\n' "$ROOT" >&2; exit 1; }
VS_ROOT="$ROOT"
if [ ! -d "$ROOT/ventoy" ]; then
    printf 'not a Ventoy volume (no /ventoy directory): %s\n' "$ROOT" >&2
    exit 1
fi

python3 "$PACK_DIR/gen-assets.py" "$PACK_DIR/ventoy" >/dev/null
python3 "$PACK_DIR/validate.py" >/dev/null

TS=$(date -u +%Y%m%dT%H%M%SZ)
if [ "$BACKUP" = 1 ]; then
    [ -f "$ROOT/ventoy/ventoy.json" ] && cp "$ROOT/ventoy/ventoy.json" "$ROOT/ventoy/ventoy.json.pack-bak.$TS"
    [ -f "$ROOT/ventoy/ventoy_grub.cfg" ] && cp "$ROOT/ventoy/ventoy_grub.cfg" "$ROOT/ventoy/ventoy_grub.cfg.pack-bak.$TS"
fi

mkdir -p "$ROOT/ventoy/theme/noctis" "$ROOT/ventoy/script" "$ROOT/ventoy/plugin" "$ROOT/ventoy/icons"
cp -a "$PACK_DIR/ventoy/theme/noctis/." "$ROOT/ventoy/theme/noctis/"
cp -a "$PACK_DIR/ventoy/script/." "$ROOT/ventoy/script/"
cp -a "$PACK_DIR/ventoy/plugin/." "$ROOT/ventoy/plugin/"
cp -a "$PACK_DIR/ventoy/icons/." "$ROOT/ventoy/icons/"

if [ "$FORCE" = 1 ] || [ ! -f "$ROOT/ventoy/ventoy_grub.cfg" ]; then
    cp "$PACK_DIR/ventoy/ventoy_grub.cfg" "$ROOT/ventoy/ventoy_grub.cfg"
else
    printf 'keeping existing ventoy_grub.cfg (use --force to replace)\n'
fi

PATCH=$(mktemp)
MERGED=$(mktemp)
cp "$PACK_DIR/ventoy/ventoy.json" "$PATCH"
if [ "$WITH_EXAMPLES" = 1 ]; then
    python3 - "$PATCH" "$PACK_DIR/optional/ventoy.json.examples" <<'PY'
import json,sys
a=json.load(open(sys.argv[1],encoding="utf-8"))
b=json.load(open(sys.argv[2],encoding="utf-8"))
a.update(b)
json.dump(a,open(sys.argv[1],"w",encoding="utf-8"),ensure_ascii=False,indent=2)
PY
fi
# Pack provides defaults; existing user settings win on conflict.
python3 "$SUITE_HOME/lib/vjson.py" merge --check "$PATCH" "$ROOT/ventoy/ventoy.json" > "$MERGED"
# Activate the pack theme regardless of prior theme settings.
python3 - "$MERGED" <<'PY'
import json,sys
p=sys.argv[1]
d=json.load(open(p,encoding="utf-8"))
t=d.get("theme",{})
t["file"]="/ventoy/theme/noctis/theme.txt"
d["theme"]=t
json.dump(d,open(p,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
PY
mv "$MERGED" "$ROOT/ventoy/ventoy.json"
rm -f "$PATCH" "$MERGED"
printf 'installed NOCTIS boot pack into %s\n' "$ROOT"
