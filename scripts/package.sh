#!/usr/bin/env bash
# Package ventoy-suite into a distributable tarball.
set -euo pipefail
VS_HOME=$(cd "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
VER=$(sed -n 's/^VS_VERSION=//p' "$VS_HOME/lib/common.sh" | head -1)
OUT=${1:-"$VS_HOME/../ventoy-suite-$VER.tar.gz"}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/ventoy-suite-$VER"
cp -a "$VS_HOME/bin" "$VS_HOME/lib" "$VS_HOME/templates" "$VS_HOME/pack" "$VS_HOME/qemu" "$VS_HOME/README.md" "$TMP/ventoy-suite-$VER/"
chmod +x "$TMP/ventoy-suite-$VER/bin/ventoy-suite" "$TMP/ventoy-suite-$VER/lib/"*.py \
         "$TMP/ventoy-suite-$VER/pack/"*.sh "$TMP/ventoy-suite-$VER/pack/"*.py \
         "$TMP/ventoy-suite-$VER/qemu/"*.sh "$TMP/ventoy-suite-$VER/qemu/lib/"*.py
tar -czf "$OUT" -C "$TMP" "ventoy-suite-$VER"
printf 'packed %s\n' "$OUT"
