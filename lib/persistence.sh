# Ventoy persistence backend and ventoy.json plugin management
# shellcheck shell=sh

vs_persistence_label_for() {
    case "$1" in
        arch|manjaro|fedora|rhel) printf 'vtoycow\n' ;;
        mx) printf 'MX-Persist\n' ;;
        kali|clonezilla) printf 'persistence\n' ;;
        *) printf 'casper-rw\n' ;;
    esac
}

vs_persistence_sanitize() {
    printf '%s' "$1" | sed 's/[^A-Za-z0-9._-]/_/g' | sed 's/^\.*//'
}

vs_persistence_list() {
    if [ ! -f "$VS_VENTOY_JSON" ]; then
        printf '(no ventoy.json)\n'; return 0
    fi
    python3 - "$VS_VENTOY_JSON" "$VS_ROOT" <<'PY'
import json, os, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
root = sys.argv[2]
items = d.get("persistence", [])
if not items:
    print("(no persistence entries)")
    sys.exit(0)
print("%-42s %-46s %-8s %s" % ("IMAGE","BACKEND","AUTOSEL","STATE"))
for it in items:
    back = it["backend"]
    backs = back if isinstance(back, list) else [back]
    states = []
    for b in backs:
        full = os.path.join(root, b.lstrip("/"))
        if os.path.isfile(full):
            states.append("%.0fM" % (os.path.getsize(full)/1048576))
        else:
            states.append("MISSING")
    print("%-42s %-46s %-8s %s" % (it["image"], ", ".join(backs),
          it.get("autosel", "-"), ", ".join(states)))
PY
}

vs_persistence_create_backend() {
    _dest=$1; _mb=$2; _label=$3
    _dir=$(dirname -- "$_dest"); mkdir -p "$_dir"
    _ver=$(vs_release_resolve 2>/dev/null || true)
    _base=""
    if [ -n "$_ver" ] && [ -f "$VS_RELEASE_CACHE/$_ver/CreatePersistentImg.sh" ]; then
        _base="$VS_RELEASE_CACHE/$_ver"
    fi
    if [ -n "$_base" ]; then
        _t=$(vs_mktemp -d)
        (cd "$_t" && vs_run bash "$_base/CreatePersistentImg.sh" -s "$_mb" -t ext4 -l "$_label") \
            || { rm -rf "$_t"; vs_die "CreatePersistentImg.sh failed"; }
        vs_run mv "$_t/persistence.dat" "$_dest"
        rm -rf "$_t"
    else
        vs_need dd
        vs_run dd if=/dev/zero of="$_dest" bs=1M count="$_mb" 2>/dev/null \
            || vs_die "failed to create $_dest"
        if command -v mkfs.ext4 >/dev/null 2>&1; then
            vs_run mkfs.ext4 -F -q -L "$_label" "$_dest" || vs_die "mkfs.ext4 failed"
        else
            vs_warn "mkfs.ext4 not found; backend created unformatted (format before boot)"
        fi
    fi
    vs_ok "backend $(vs_relpath "$_dest") (${_mb} MiB, label $_label)"
}

vs_persistence_add() {
    _iso=$(vs_volpath "$1")
    _mb=$2
    _label=${3:-}
    case "$_mb" in
        ''|*[!0-9]*) vs_die "size must be an integer in MiB" ;;
    esac
    [ "$_mb" -ge 16 ] || vs_die "persistence size must be >= 16 MiB"
    [ -f "$VS_ROOT/${_iso#/}" ] || vs_warn "ISO not present yet: $_iso"
    vs_volume_layout
    _name=$(vs_persistence_sanitize "$(basename -- "$_iso" | sed 's/\.[^.]*$//')")
    _backend_vol="${VS_PERSISTENCE_DIR%/}/$_name.dat"
    _backend="$VS_ROOT${_backend_vol}"
    if [ -z "$_label" ]; then
        _probe=$(vs_probefile "$VS_ROOT/${_iso#/}" --compact 2>/dev/null || true)
        _fam=$(printf '%s' "$_probe" | python3 -c 'import json,sys; s=sys.stdin.read(); print(json.loads(s)["family"] if s.strip() else "other")' 2>/dev/null || echo other)
        _label=$(vs_persistence_label_for "$_fam")
    fi
    if [ ! -f "$_backend" ] || [ "$VS_FORCE" = 1 ]; then
        vs_persistence_create_backend "$_backend" "$_mb" "$_label"
    else
        vs_warn "backend exists, keeping: $(vs_relpath "$_backend") (use --force to recreate)"
    fi
    vs_backup_json
    _patch=$(vs_mktemp)
    python3 - "$VS_VENTOY_JSON" "$_iso" "$_backend_vol" "$_patch" <<'PY'
import json,sys
p,img,backend,out=sys.argv[1:5]
d=json.load(open(p,encoding="utf-8")) if __import__("os").path.isfile(p) else {}
items=[i for i in d.get("persistence",[]) if i.get("image")!=img]
items.append({"image":img,"backend":backend})
d["persistence"]=items
json.dump({"persistence":items},open(out,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
PY
    vs_json merge "$VS_VENTOY_JSON" "$_patch" >/dev/null || { rm -f "$_patch"; vs_die "failed to update persistence plugin"; }
    rm -f "$_patch"
    vs_ok "persistence: $_iso -> $_backend_vol"
}

vs_persistence_remove() {
    _iso=$(vs_volpath "$1")
    _del=$2
    [ -f "$VS_VENTOY_JSON" ] || vs_die "no ventoy.json"
    vs_backup_json
    python3 - "$VS_VENTOY_JSON" "$_iso" <<'PY'
import json,sys
p,img=sys.argv[1:3]
d=json.load(open(p,encoding="utf-8"))
d["persistence"]=[i for i in d.get("persistence",[]) if i.get("image")!=img]
json.dump(d,open(p,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
PY
    if [ "$_del" = 1 ]; then
        _name=$(vs_persistence_sanitize "$(basename -- "$_iso" | sed 's/\.[^.]*$//')")
        vs_run rm -f -- "$VS_HOST_PERSISTENCE_DIR/$_name.dat"
    fi
    vs_ok "removed persistence for $_iso"
}

vs_persistence_extend() {
    _iso=$(vs_volpath "$1"); _extra=$2
    case "$_extra" in ''|*[!0-9]*) vs_die "extra size must be integer MiB" ;; esac
    _backend=$(python3 - "$VS_VENTOY_JSON" "$_iso" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
for i in d.get("persistence",[]):
    if i.get("image")==sys.argv[2]:
        b=i["backend"]; print(b if isinstance(b,str) else b[0]); sys.exit(0)
sys.exit(1)
PY
) || vs_die "no persistence backend for $_iso"
    _file="$VS_ROOT/${_backend#/}"
    [ -f "$_file" ] || vs_die "backend missing: $_backend"
    _ver=$(vs_release_resolve 2>/dev/null || true)
    if [ -n "$_ver" ] && [ -f "$VS_RELEASE_CACHE/$_ver/ExtendPersistentImg.sh" ]; then
        vs_run bash "$VS_RELEASE_CACHE/$_ver/ExtendPersistentImg.sh" "$_file" "$_extra"
    else
        vs_need python3
        vs_run python3 - "$_file" "$_extra" <<'PY'
import sys
p, mb = sys.argv[1], int(sys.argv[2])
with open(p, "r+b") as fh:
    fh.seek(0, 2)
    fh.truncate(fh.tell() + mb * 1048576)
PY
        if command -v resize2fs >/dev/null 2>&1; then
            vs_run resize2fs -f "$_file" || vs_warn "resize2fs failed; filesystem not grown"
        fi
    fi
    vs_ok "extended $_backend by ${_extra} MiB"
}
