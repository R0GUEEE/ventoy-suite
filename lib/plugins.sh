# Ventoy plugin configuration helpers
# shellcheck shell=sh

VS_CONTROL_KEYS='VTOY_MENU_LANGUAGE VTOY_DEFAULT_MENU_MODE VTOY_TREE_VIEW_MENU_STYLE
VTOY_FILT_DOT_UNDERSCORE_FILE VTOY_SORT_CASE_SENSITIVE VTOY_MAX_SEARCH_LEVEL
VTOY_DEFAULT_SEARCH_ROOT VTOY_MENU_TIMEOUT VTOY_DEFAULT_IMAGE VTOY_FILE_FLT_EFI
VTOY_DEFAULT_KBD_LAYOUT VTOY_WIN11_BYPASS_CHECK VTOY_WIN11_BYPASS_NRO
VTOY_HELP_TXT_LANGUAGE VTOY_SECONDARY_BOOT_MENU VTOY_SECONDARY_TIMEOUT
VTOY_WIN_UEFI_RES_LOCK VTOY_SECURE_BOOT_POLICY VTOY_EXTRACT_ISO_FILE
VTOY_CHAINBOOT_TO_LOCAL_OS VTOY_HIDE_HDD_ON_BOOT VTOY_MENU_MEMDISK
VTOY_MENU_CLASSIC_MODE VTOY_USE_GRUB2_MODE VTOY_ISO_RAW VTOY_CHECK_IMAGE
VTOY_ALL_SUPPORTED_PATTERN'

vs_control_valid() {
    case " $VS_CONTROL_KEYS " in
        *" $1 "*) return 0 ;;
        *) return 1 ;;
    esac
}

vs_control_list() {
    [ -f "$VS_VENTOY_JSON" ] || { printf '(no ventoy.json)\n'; return 0; }
    python3 - "$VS_VENTOY_JSON" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
for item in d.get("control",[]):
    for k,v in item.items():
        print("%-34s %s" % (k,v))
PY
}

vs_control_get() {
    [ -f "$VS_VENTOY_JSON" ] && python3 - "$VS_VENTOY_JSON" "$1" <<'PY'
import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8"))
for item in d.get("control",[]):
    if sys.argv[2] in item:
        print(item[sys.argv[2]])
        sys.exit(0)
sys.exit(1)
PY
}

vs_control_set() {
    _k=$1; _v=$2
    vs_control_valid "$_k" || vs_die "unknown control key: $_k (see 'control keys')"
    [ -f "$VS_VENTOY_JSON" ] || cp "$VS_TPL/ventoy.json" "$VS_VENTOY_JSON"
    vs_backup_json
    python3 - "$VS_VENTOY_JSON" "$_k" "$_v" <<'PY'
import json,sys
p,k,v=sys.argv[1:4]
d=json.load(open(p,encoding="utf-8"))
ctrl=d.get("control",[])
for item in ctrl:
    if k in item:
        item[k]=v
        break
else:
    ctrl.append({k:v})
d["control"]=ctrl
json.dump(d,open(p,"w",encoding="utf-8"),ensure_ascii=False,indent=2)
PY
    vs_ok "control: $_k=$_v"
}

vs_plugin_list() {
    printf '%-24s %-10s %s\n' PLUGIN STATE LOCATION
    if [ -f "$VS_VENTOY_JSON" ]; then
        python3 - "$VS_VENTOY_JSON" "$VS_VENTOY_DIR" <<'PY'
import json,sys,os
d=json.load(open(sys.argv[1],encoding="utf-8"))
vdir=sys.argv[2]
known=["control","theme","menu_alias","menu_class","menu_label","menu_tip",
       "menu_priority","menu_hide","menu_show","auto_install","persistence",
       "injection","conf_replace","password","exclusion","image_chain","boot_log"]
for k in known:
    state="on" if k in d else "off"
    print("%-24s %-10s %s" % (k, state, "/ventoy/ventoy.json"))
PY
    fi
    if [ -f "$VS_GRUB_CFG" ]; then
        printf '%-24s %-10s %s\n' grub_menu on /ventoy/ventoy_grub.cfg
    else
        printf '%-24s %-10s %s\n' grub_menu off /ventoy/ventoy_grub.cfg
    fi
    if [ -d "$VS_HOST_PLUGIN_DIR" ]; then
        for _p in "$VS_HOST_PLUGIN_DIR"/*; do
            [ -f "$_p" ] || continue
            printf '%-24s %-10s %s\n' "$(basename -- "$_p")" on "$(vs_relpath "$_p")"
        done
    fi
    return 0
}

vs_plugin_toggle() {
    _name=$1; _on=$2
    case "$_name" in
        grub_menu)
            if [ "$_on" = 1 ]; then
                vs_volume_layout
                [ -f "$VS_GRUB_CFG" ] || cp "$VS_TPL/ventoy_grub.cfg" "$VS_GRUB_CFG"
                vs_ok "enabled /ventoy/ventoy_grub.cfg (F6 custom menu)"
            else
                [ -f "$VS_GRUB_CFG" ] && vs_run rm -f -- "$VS_GRUB_CFG"
                vs_ok "disabled grub_menu"
            fi
            ;;
        *)
            vs_json validate "$VS_VENTOY_JSON" >/dev/null || vs_die "invalid ventoy.json"
            vs_backup_json
            if [ "$_on" = 1 ]; then
                case "$_name" in
                    control) _val='[]' ;;
                    theme|menu_tip|password) _val='{}' ;;
                    *) _val='[]' ;;
                esac
                vs_json set "$VS_VENTOY_JSON" "$_name" "$_val" || vs_die "cannot enable $_name"
                vs_ok "enabled $_name"
            else
                vs_json delete "$VS_VENTOY_JSON" "$_name"
                vs_ok "disabled $_name"
            fi
            ;;
    esac
}
