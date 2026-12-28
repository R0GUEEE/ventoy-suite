# Status, diagnostics and inventory reports
# shellcheck shell=sh

vs_report_status() {
    _as_json=${1:-0}
    _iso_count=$(vs_find_images | wc -l)
    _cfg_ok=no
    [ -f "$VS_VENTOY_JSON" ] && vs_json validate "$VS_VENTOY_JSON" >/dev/null 2>&1 && _cfg_ok=yes
    _cached=$(vs_release_cached | tr '\n' ' ' | sed 's/ $//')
    _plugins=''
    [ -f "$VS_VENTOY_JSON" ] && _plugins=$(vs_json keys "$VS_VENTOY_JSON" | tr '\n' ' ' | sed 's/ $//')
    _persist=0
    [ -f "$VS_VENTOY_JSON" ] && _persist=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(len(d.get("persistence",[])))' "$VS_VENTOY_JSON" 2>/dev/null || echo 0)
    if [ "$_as_json" = 1 ]; then
        python3 - "$VS_VERSION" "$VS_ROOT" "$_iso_count" "$_cfg_ok" "$_cached" "$_plugins" "$_persist" <<'PY'
import json,sys
ver,root,isos,cfg,cached,plugins,persist=sys.argv[1:8]
print(json.dumps({"suite_version":ver,"root":root,"iso_count":int(isos),
 "ventoy_json_valid":cfg=="yes","cached_releases":cached.split(),
 "plugins":plugins.split(),"persistence_entries":int(persist)},indent=2))
PY
    else
        printf 'ventoy-suite %s\n' "$VS_VERSION"
        printf '  volume root       : %s\n' "$VS_ROOT"
        printf '  ventoy.json       : %s\n' "$_cfg_ok"
        printf '  images            : %s\n' "$_iso_count"
        printf '  persistence       : %s\n' "$_persist"
        printf '  cached releases   : %s\n' "${_cached:-none}"
        printf '  active plugins    : %s\n' "${_plugins:-none}"
    fi
}

vs_report_diag() {
    _as_json=${1:-0}
    _tmp=$(vs_mktemp)
    {
        printf 'suite_version=%s\n' "$VS_VERSION"
        printf 'config=%s\n' "$VS_CONFIG"
        printf 'cache=%s\n' "$VS_CACHE"
        printf 'root=%s\n' "$VS_ROOT"
        printf 'release=%s\n' "${VS_RELEASE:-auto}"
        printf 'uname=%s\n' "$(uname -a 2>/dev/null)"
        printf 'python3=%s\n' "$(python3 --version 2>&1)"
        printf 'cached_releases=%s\n' "$(vs_release_cached | tr '\n' ' ')"
        for _c in curl tar sha256sum bash mount mkfs.ext4 resize2fs truncate dd blkid sfdisk parted exfatprogs; do
            vs_have "$_c" && printf 'tool_%s=yes\n' "$_c" || printf 'tool_%s=no\n' "$_c"
        done
        if [ -f "$VS_VENTOY_JSON" ]; then
            printf 'ventoy_json_valid=%s\n' "$(vs_json validate "$VS_VENTOY_JSON" 2>/dev/null)"
        else
            printf 'ventoy_json_valid=absent\n'
        fi
        printf 'images=%s\n' "$(vs_find_images | wc -l)"
    } > "$_tmp"
    if [ "$_as_json" = 1 ]; then
        python3 - "$_tmp" <<'PY'
import json,sys
d={}
for line in open(sys.argv[1]):
    if "=" in line:
        k,v=line.rstrip("\n").split("=",1)
        d[k]=v
print(json.dumps(d,indent=2))
PY
    else
        cat "$_tmp"
    fi
    rm -f "$_tmp"
}

vs_report_inventory() {
    _fmt=${1:-csv}
    vs_iso_scan "" > "$VS_INV_JSON"
    python3 - "$VS_INV_JSON" "$_fmt" <<'PY'
import csv, json, sys
rows=json.load(open(sys.argv[1],encoding="utf-8"))
fmt=sys.argv[2]
cols=["path","name","family","arch","size","volume_id","bootable","sha256","sidecar"]
if fmt=="json":
    print(json.dumps(rows,ensure_ascii=False,indent=2))
elif fmt=="md":
    print("| " + " | ".join(cols[:7]) + " |")
    print("|" + "|".join(["---"]*len(cols[:7])) + "|")
    for r in rows:
        print("| " + " | ".join(str(r.get(c,"")) for c in cols[:7]) + " |")
else:
    w=csv.DictWriter(sys.stdout,fieldnames=cols,extrasaction="ignore")
    w.writeheader()
    for r in rows: w.writerow(r)
PY
}
