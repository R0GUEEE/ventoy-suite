#!/usr/bin/env bash
# Tag and push a ventoy-suite release matching VS_VERSION in lib/common.sh.
set -eu
cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
VER=$(sed -n 's/^VS_VERSION=//p' lib/common.sh | head -1)
TAG="v$VER"
if [ -n "${1:-}" ]; then
    TAG=${1#v}
    VER=$TAG
fi
printf 'tagging %s\n' "$TAG"
git tag -a "$TAG" -m "ventoy-suite $VER"
git push origin "$TAG"
printf 'release workflow: https://github.com/R0GUEEE/ventoy-suite/actions/workflows/release.yml\n'
