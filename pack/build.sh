#!/usr/bin/env bash
# Build distributable Ventoy boot plugin pack archives.
set -eu
PACK_DIR=$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SUITE_HOME=$(cd "$PACK_DIR/.." && pwd)
VER=$(python3 -c 'import json;print(json.load(open("'"$PACK_DIR"'/manifest.json"))["version"])')
OUT=${1:-"$SUITE_HOME/ventoy-boot-pack-$VER.tar.gz"}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

python3 "$PACK_DIR/gen-assets.py" "$PACK_DIR/ventoy"
python3 "$PACK_DIR/validate.py"

cp -a "$PACK_DIR/ventoy" "$TMP/ventoy"
cat > "$TMP/INSTALL.txt" <<EOF
NOCTIS Ventoy Boot Pack $VER

Extract the contents of this archive into the root of the Ventoy data partition
(the partition that contains /ventoy and your ISO files):

    sudo mount /dev/sdX2 /mnt/ventoy
    sudo tar -xzf ventoy-boot-pack-$VER.tar.gz -C /mnt/ventoy
    sudo umount /mnt/ventoy

Existing ventoy.json is preserved (merged by identity); ventoy_grub.cfg is
overwritten. To merge without overwriting, use:

    $SUITE_HOME/pack/install.sh --root /mnt/ventoy

Optional plugin examples: $PACK_DIR/optional/ventoy.json.examples
EOF
tar -czf "$OUT" -C "$TMP" .
if command -v zip >/dev/null 2>&1; then
    (cd "$TMP" && zip -qr "${OUT%.tar.gz}.zip" .)
    printf 'packed %s and %s\n' "$OUT" "${OUT%.tar.gz}.zip"
else
    printf 'packed %s\n' "$OUT"
fi
