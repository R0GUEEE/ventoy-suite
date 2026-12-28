# Ventoy theme management
# shellcheck shell=sh

vs_theme_file() {
    find "$VS_HOST_THEME_DIR" -mindepth 2 -name theme.txt -type f 2>/dev/null | sort
}

vs_theme_active() {
    [ -f "$VS_VENTOY_JSON" ] || { printf '\n'; return 0; }
    python3 - "$VS_VENTOY_JSON" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
t=d.get("theme",{})
f=t.get("file","")
print(f[0] if isinstance(f,list) and f else f if isinstance(f,str) else "")
PY
}

vs_theme_list() {
    _act=$(vs_theme_active)
    printf '%-28s %-8s %s\n' THEME ACTIVE PATH
    for _f in $(vs_theme_file); do
        _rel=$(vs_relpath "$_f")
        _dir=$(basename -- "$(dirname -- "$_f")")
        [ "$_rel" = "$_act" ] && _a=yes || _a=no
        printf '%-28s %-8s %s\n' "$_dir" "$_a" "$_rel"
    done
    [ -n "$(vs_theme_file)" ] || printf '(no themes installed)\n'
}

vs_theme_install() {
    _src=$1; _activate=${2:-0}
    [ -f "$_src/theme.txt" ] || vs_die "not a GRUB theme directory (missing theme.txt): $_src"
    vs_volume_layout
    _name=$(basename -- "$_src")
    _dst="$VS_HOST_THEME_DIR/$_name"
    vs_run mkdir -p "$_dst"
    vs_run cp -a "$_src/." "$_dst/"
    vs_ok "installed theme $_name -> $(vs_relpath "$_dst")"
    [ "$_activate" = 1 ] && vs_theme_set "$_name"
    return 0
}

vs_theme_set() {
    _name=$1; _gfx=${2:-}; _mode=${3:-}
    [ -f "$VS_HOST_THEME_DIR/$_name/theme.txt" ] || vs_die "theme not found: $_name"
    vs_volume_layout
    vs_backup_json
    _vol_file="${VS_THEME_DIR%/}/$_name/theme.txt"
    python3 - "$VS_VENTOY_JSON" "$_vol_file" "$_gfx" "$_mode" <<'PY'
import json,sys
p,theme,gfx,mode=sys.argv[1:5]
d=json.load(open(p,encoding="utf-8")) if __import__("os").path.isfile(p) else {}
t=d.get("theme",{})
t["file"]=theme
if gfx: t["gfxmode"]=gfx
if mode: t["display_mode"]=mode
d["theme"]=t
json.dump(d,open(p,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
PY
    vs_json validate "$VS_VENTOY_JSON" >/dev/null || vs_die "invalid ventoy.json after theme change"
    vs_ok "theme -> $_name"
}
