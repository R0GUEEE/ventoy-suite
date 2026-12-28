# ISO library management: scan, classify, hash, verify, dedupe, download, catalog
# shellcheck shell=sh

vs_iso_sidecar() {
    printf '%s.%s\n' "$1" "$VS_SHA_ALG"
}

vs_iso_sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        python3 -c 'import hashlib,sys; h=hashlib.sha256(); f=open(sys.argv[1],"rb"); [h.update(c) for c in iter(lambda:f.read(1048576),b"")]; print(h.hexdigest())' "$1"
    fi
}

vs_iso_read_sidecar() {
    _f=$(vs_iso_sidecar "$1")
    [ -f "$_f" ] || return 1
    awk -v n="$(basename -- "$1")" '$2==n || $2=="*"n || $2=="./"n {print $1; found=1; exit} END{if(!found) exit 1}' "$_f"
}

vs_iso_hash() {
    if [ "$#" -eq 0 ]; then
        set -- $(vs_find_images)
    fi
    for _f in "$@"; do
        [ -f "$_f" ] || { vs_warn "skip missing: $_f"; continue; }
        _h=$(vs_iso_sha256 "$_f")
        printf '%s  %s\n' "$_h" "$(basename -- "$_f")" > "$(vs_iso_sidecar "$_f")"
        printf '%s  %s\n' "$_h" "$(vs_relpath "$_f")"
    done
}

vs_iso_verify_one() {
    _f=$1; _expect=${2:-}
    _h=$(vs_iso_sha256 "$_f")
    if [ -n "$_expect" ]; then
        if [ "$_h" = "$_expect" ]; then
            printf 'OK      %s\n' "$(vs_relpath "$_f")"
            return 0
        fi
        printf 'FAIL    %s (expected %s got %s)\n' "$(vs_relpath "$_f")" "$_expect" "$_h"
        return 1
    fi
    _want=$(vs_iso_read_sidecar "$_f")
    if [ -z "$_want" ]; then
        printf 'NOSID   %s\n' "$(vs_relpath "$_f")"
        return 2
    fi
    if [ "$_h" = "$_want" ]; then
        printf 'OK      %s\n' "$(vs_relpath "$_f")"
        return 0
    fi
    printf 'FAIL    %s (expected %s got %s)\n' "$(vs_relpath "$_f")" "$_want" "$_h"
    return 1
}

vs_iso_verify() {
    _expect=${VS_EXPECT_SHA256:-}
    _rc=0
    if [ "$#" -gt 0 ]; then
        for _f in "$@"; do
            vs_iso_verify_one "$_f" "$_expect" || _rc=1
        done
    else
        for _f in $(vs_find_images); do
            vs_iso_verify_one "$_f" "" || _rc=1
        done
    fi
    return $_rc
}

vs_iso_scan() {
    vs_need python3
    _hash=${1:-}
    _scan_tmp=$(vs_mktemp)
    : > "$_scan_tmp"
    for _f in $(vs_find_images); do
        vs_probefile "$_f" ${_hash:+--hash} --compact >> "$_scan_tmp"
    done
    python3 - "$VS_ROOT" "$VS_SHA_ALG" "$_scan_tmp" <<'PY'
import json, os, sys
root, alg, tmp = sys.argv[1], sys.argv[2], sys.argv[3]
rows = []
for line in open(tmp, encoding="utf-8"):
    line = line.strip()
    if not line:
        continue
    r = json.loads(line)
    rel = "/" + os.path.relpath(r["path"], root).replace(os.sep, "/")
    sidecar = r["path"] + "." + alg
    h = r.get("sha256") or ""
    if not h and os.path.isfile(sidecar):
        for l in open(sidecar, encoding="utf-8", errors="replace"):
            p = l.split()
            if len(p) >= 2 and p[1].lstrip("./") == os.path.basename(r["path"]):
                h = p[0]
                break
    r.update({"path": rel, "sidecar": os.path.isfile(sidecar), "sha256": h})
    rows.append(r)
print(json.dumps(rows, ensure_ascii=False, indent=2))
PY
    rm -f "$_scan_tmp"
}

vs_iso_table() {
    vs_iso_scan "${1:-}" | python3 -c '
import json,sys
rows=json.load(sys.stdin)
print("%-8s %-14s %-9s %-11s %s" % ("FAMILY","ARCH","SIZE","SIDECAR","IMAGE"))
for r in rows:
    sc = "yes" if r["sidecar"] else "-"
    print("%-8s %-14s %-9s %-11s %s" % (r["family"], r["arch"],
        "%.0fM" % (r["size"]/1048576), sc, r["path"]))'
}

vs_iso_dedupe() {
    _del=$1
    _dedupe_tmp=$(vs_mktemp)
    for _f in $(vs_find_images); do
        _h=$(vs_iso_read_sidecar "$_f" || true)
        [ -n "$_h" ] || _h=$(vs_iso_sha256 "$_f")
        printf '%s|%s\n' "$_h" "$_f" >> "$_dedupe_tmp"
    done
    python3 - "$_dedupe_tmp" "$VS_ROOT" <<'PY'
import os, sys, collections
rows = [l.strip().split("|", 1) for l in open(sys.argv[1]) if l.strip()]
root = sys.argv[2]
groups = collections.defaultdict(list)
for h, p in rows:
    groups[h].append(p)
dups = [(h, ps) for h, ps in groups.items() if len(ps) > 1]
if not dups:
    print("no duplicates")
    sys.exit(0)
for h, ps in dups:
    print("DUPLICATE %s" % h[:16])
    for p in ps:
        print("  " + "/" + os.path.relpath(p, root))
PY
    if [ "$_del" = 1 ]; then
        python3 - "$_dedupe_tmp" "$VS_ROOT" <<'PY'
import os, sys, collections
rows = [l.strip().split("|", 1) for l in open(sys.argv[1]) if l.strip()]
groups = collections.defaultdict(list)
for h, p in rows:
    groups[h].append(p)
removed = []
for h, ps in groups.items():
    if len(ps) < 2:
        continue
    keep = sorted(ps, key=len)[0]
    for p in ps:
        if p == keep:
            continue
        if os.path.exists(p):
            os.unlink(p)
            side = p + ".sha256"
            if os.path.exists(side):
                os.unlink(side)
            removed.append("/" + os.path.relpath(p, sys.argv[2]))
for p in removed:
    print("removed " + p)
PY
    fi
    rm -f "$_dedupe_tmp"
}

vs_iso_download() {
    _url=$1; _expect=${2:-}; _dest=${3:-}
    vs_need curl
    [ -n "$_dest" ] || _dest=$(basename -- "${_url%%\?*}")
    [ -n "$_dest" ] || vs_die "cannot derive destination filename from URL"
    mkdir -p "$VS_ROOT/ISO"
    case "$_dest" in
        /*) ;;
        *) _dest="$VS_ROOT/ISO/$_dest" ;;
    esac
    _tmp=$(vs_mktemp)
    vs_info "downloading $_url"
    curl -fL --retry 2 --max-time 1800 -o "$_tmp" "$_url" || { rm -f "$_tmp"; vs_die "download failed"; }
    _h=$(vs_iso_sha256 "$_tmp")
    if [ -n "$_expect" ] && [ "$_h" != "$_expect" ]; then
        rm -f "$_tmp"
        vs_die "checksum mismatch: got $_h expected $_expect"
    fi
    vs_run mv "$_tmp" "$_dest"
    printf '%s  %s\n' "$_h" "$(basename -- "$_dest")" > "$(vs_iso_sidecar "$_dest")"
    vs_ok "saved $(vs_relpath "$_dest") ($_h)"
}

vs_iso_catalog() {
    _cat_tmp=$(vs_mktemp)
    vs_iso_scan "" > "$_cat_tmp"
    python3 - "$_cat_tmp" "$VS_ROOT" <<'PY' > "$VS_CATALOG_PATCH"
import json, re, sys
rows = json.load(open(sys.argv[1], encoding="utf-8"))
aliases, classes, tips = [], [], []
CLASS_ICON = {
    "ubuntu":"ubuntu","mint":"mint","kali":"kali","debian":"debian","arch":"arch",
    "fedora":"fedora","rhel":"rhel","opensuse":"suse","alpine":"alpine","windows":"windows",
    "vmware":"vmware","proxmox":"proxmox","truenas":"truenas","rescue":"rescue",
    "clonezilla":"clonezilla","systemrescue":"rescue","tails":"tails","linux":"linux",
}
for r in rows:
    p = r["path"]
    base = re.sub(r"\.[^.]+$", "", r["name"])
    alias = re.sub(r"\s+", " ", re.sub(r"[_\-]+", " ", base)).strip()
    aliases.append({"image": p, "alias": alias})
    cls = CLASS_ICON.get(r["family"], r["family"])
    classes.append({"key": r["name"], "class": cls})
    bits = [r["family"].upper(), r["arch"]]
    if r["variants"]:
        bits.append("/".join(v.upper() for v in r["variants"]))
    if r["volume_id"]:
        bits.append("vol=" + r["volume_id"])
    tips.append({"image": p, "tip": " | ".join(bits)})
patch = {"menu_alias": aliases, "menu_class": classes, "menu_tip": {"tips": tips}}
print(json.dumps(patch, ensure_ascii=False, indent=2))
PY
    rm -f "$_cat_tmp"
    cat "$VS_CATALOG_PATCH"
}
