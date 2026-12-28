# Ventoy release discovery, download and verification
# shellcheck shell=sh

VS_RELEASE_REPO=ventoy/Ventoy
VS_RELEASE_CACHE=${VS_CACHE}/releases

vs_release_resolve() {
    _v=${VS_RELEASE:-auto}
    if [ "$_v" = auto ]; then
        vs_release_latest
    else
        printf '%s\n' "$_v" | sed 's/^v//'
    fi
}

vs_release_index() {
    _idx="$VS_CACHE/releases.json"
    _fetch=0
    if [ ! -f "$_idx" ]; then
        _fetch=1
    elif [ -n "$(find "$_idx" -mmin +360 2>/dev/null)" ]; then
        _fetch=1
    fi
    if [ "$_fetch" = 1 ]; then
        vs_need curl python3
        _tmp=$(vs_mktemp)
        if curl -fsSL --retry 2 --max-time 45 \
            -H 'Accept: application/vnd.github+json' \
            "$VS_GITHUB_API/repos/$VS_RELEASE_REPO/releases?per_page=30" > "$_tmp"; then
            python3 -c '
import json,sys
d=json.load(open(sys.argv[1]))
if not isinstance(d,list): raise SystemExit("bad API response")
out=[{"tag":r["tag_name"].lstrip("v"),"date":r.get("published_at",""),
      "assets":[a["name"] for a in r.get("assets",[])]} for r in d]
json.dump(out,open(sys.argv[2],"w"))' "$_tmp" "$_idx" || { rm -f "$_idx"; return 1; }
            vs_debug "refreshed release index"
        else
            vs_warn "GitHub API unavailable; using cached release index if present"
            [ -f "$_idx" ] || return 1
        fi
        rm -f "$_tmp"
    fi
    cat "$_idx"
}

vs_release_latest() {
    vs_release_index | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d[0]["tag"] if d else "")'
}

vs_release_list() {
    _n=${1:-15}
    vs_release_index | python3 -c '
import json,sys
d=json.load(sys.stdin)[:int(sys.argv[1])]
print("VERSION       DATE                LINUX_TARBALL")
for r in d:
    t=[a for a in r["assets"] if a.startswith("ventoy-") and a.endswith("-linux.tar.gz")]
    print("%-13s %-19s %s" % (r["tag"], r["date"][:10], t[0] if t else "-"))' "$_n"
}

vs_release_url() {
    _v=$(printf '%s' "$1" | sed 's/^v//')
    printf '%s/%s/releases/download/v%s/ventoy-%s-linux.tar.gz\n' \
        "$VS_GITHUB_DOWNLOAD" "$VS_RELEASE_REPO" "$_v" "$_v"
}

vs_release_sha256_url() {
    _v=$(printf '%s' "$1" | sed 's/^v//')
    printf '%s/%s/releases/download/v%s/sha256.txt\n' \
        "$VS_GITHUB_DOWNLOAD" "$VS_RELEASE_REPO" "$_v"
}

# Download and verify the official Linux tarball, then unpack into cache.
vs_release_fetch() {
    _v=$(printf '%s' "${1:-}" | sed 's/^v//')
    _force=${2:-}
    [ -n "$_v" ] || vs_die "no Ventoy version specified"
    mkdir -p "$VS_RELEASE_CACHE"
    _tar="$VS_RELEASE_CACHE/ventoy-$_v-linux.tar.gz"
    _dir="$VS_RELEASE_CACHE/$_v"
    _sha="$VS_RELEASE_CACHE/ventoy-$_v-linux.tar.gz.sha256"

    if [ ! -f "$_tar" ] || [ "$_force" = "--force" ]; then
        vs_need curl
        _url=$(vs_release_url "$_v")
        vs_info "downloading $_url"
        curl -fL --retry 2 --max-time 600 -o "$_tar" "$_url" \
            || vs_die "download failed: $_url"
    fi

    if [ ! -f "$_sha" ] || [ "$_force" = "--force" ]; then
        curl -fsSL --retry 2 --max-time 30 "$(vs_release_sha256_url "$_v")" > "$_sha" \
            || vs_die "checksum file unavailable for $_v"
    fi
    _want=$(awk -v f="ventoy-$_v-linux.tar.gz" '$2==f {print $1}' "$_sha")
    [ -n "$_want" ] || vs_die "no checksum entry for ventoy-$_v-linux.tar.gz"
    _got=$(sha256sum "$_tar" | awk '{print $1}')
    [ "$_got" = "$_want" ] || vs_die "checksum mismatch for $_v: got $_got want $_want"
    vs_ok "verified Ventoy $_v ($_got)"

    if [ ! -f "$_dir/Ventoy2Disk.sh" ] || [ "$_force" = "--force" ]; then
        _ext=$(vs_mktemp -d)
        tar -xzf "$_tar" -C "$_ext" || { rm -rf "$_ext"; vs_die "failed to extract $_tar"; }
        _inner="$_ext"
        if [ -d "$_ext/ventoy-$_v" ]; then
            _inner="$_ext/ventoy-$_v"
        else
            _sub=$(find "$_ext" -mindepth 1 -maxdepth 1 -type d -name 'ventoy-*' 2>/dev/null | head -1)
            [ -n "$_sub" ] && _inner="$_sub"
        fi
        mkdir -p "$_dir"
        cp -a "$_inner/." "$_dir/"
        rm -rf "$_ext"
    fi
    for _f in Ventoy2Disk.sh VentoyPlugson.sh VentoyWeb.sh VentoyVlnk.sh \
              CreatePersistentImg.sh ExtendPersistentImg.sh tool/VentoyWorker.sh \
              tool/ventoy_lib.sh boot/boot.img ventoy/version; do
        [ -f "$_dir/$_f" ] || vs_die "incomplete Ventoy release $_v: missing $_f"
    done
    printf '%s\n' "$_dir"
}

vs_release_installer() {
    _v=$(printf '%s' "$1" | sed 's/^v//')
    printf '%s\n' "$VS_RELEASE_CACHE/$_v/Ventoy2Disk.sh"
}

vs_release_cached() {
    if [ -d "$VS_RELEASE_CACHE" ]; then
        find "$VS_RELEASE_CACHE" -mindepth 1 -maxdepth 1 -type d 2>/dev/null \
            | while IFS= read -r _d; do basename -- "$_d"; done \
            | grep -E '^[0-9]+\.[0-9]+' | sort
    fi
}

vs_release_plugson() {
    _v=$(printf '%s' "$1" | sed 's/^v//')
    printf '%s\n' "$VS_RELEASE_CACHE/$_v/VentoyPlugson.sh"
}
