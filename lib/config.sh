# ventoy-suite configuration (POSIX sh key=value file)
# shellcheck shell=sh

VS_CFG_DEFAULTS='root=
cache=
release=auto
sha_alg=sha256
iso_dirs=
backup_count=10
github_api=https://api.github.com
github_download=https://github.com
plugin_dir=/ventoy/plugins
theme_dir=/ventoy/theme
persistence_dir=/ventoy/persistence
auto_backup=1
color=auto'

vs_cfg_default() {
    printf '%s\n' "$VS_CFG_DEFAULTS" | awk -F= -v k="$1" '$1==k{print substr($0,index($0,"=")+1); f=1; exit} END{exit !f}'
}

vs_cfg_known() {
    printf '%s\n' "$VS_CFG_DEFAULTS" | awk -F= -v k="$1" '$1==k{f=1} END{exit !f}'
}

vs_config_init() {
    VS_CONFIG=${VS_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/ventoy-suite/config}
    if [ -z "${VS_CACHE:-}" ]; then
        VS_CACHE=$(vs_cfg_default cache)
        VS_CACHE=${VS_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/ventoy-suite}
    fi
    mkdir -p "$VS_CACHE" 2>/dev/null || true
    if [ -f "$VS_CONFIG" ]; then
        # shellcheck disable=SC1090
        . "$VS_CONFIG"
    fi
    VS_CONFIG_ROOT=${root:-}
    VS_CONFIG_CACHE=${cache:-$VS_CACHE}
    VS_CACHE=${VS_CONFIG_CACHE}
    VS_ROOT=${VS_ROOT:-${VS_CONFIG_ROOT:-}}
    VS_RELEASE=${VS_RELEASE:-$(vs_cfg_default release)}
    VS_SHA_ALG=${VS_SHA_ALG:-$(vs_cfg_default sha_alg)}
    VS_BACKUP_COUNT=${VS_BACKUP_COUNT:-$(vs_cfg_default backup_count)}
    VS_GITHUB_API=${VS_GITHUB_API:-$(vs_cfg_default github_api)}
    VS_GITHUB_DOWNLOAD=${VS_GITHUB_DOWNLOAD:-$(vs_cfg_default github_download)}
    VS_PLUGIN_DIR=${VS_PLUGIN_DIR:-$(vs_cfg_default plugin_dir)}
    VS_THEME_DIR=${VS_THEME_DIR:-$(vs_cfg_default theme_dir)}
    VS_PERSISTENCE_DIR=${VS_PERSISTENCE_DIR:-$(vs_cfg_default persistence_dir)}
    VS_AUTO_BACKUP=${VS_AUTO_BACKUP:-$(vs_cfg_default auto_backup)}
}

vs_cfg_get() {
    _k=$1
    vs_cfg_known "$_k" || { vs_err "unknown config key: $_k"; return 1; }
    _env=$(printf 'VS_%s' "$_k" | tr '[:lower:]' '[:upper:]')
    eval "_v=\${$_env+set}"
    if [ "$_v" = set ]; then
        eval "printf '%s\n' \"\${$_env}\""
        return 0
    fi
    eval "_v=\${$_k-}"
    [ -n "$_v" ] && { printf '%s\n' "$_v"; return 0; }
    vs_cfg_default "$_k" || printf '\n'
}

vs_cfg_set() {
    _k=$1; _v=$2
    vs_cfg_known "$_k" || vs_die "unknown config key: $_k"
    mkdir -p "$(dirname -- "$VS_CONFIG")"
    _tmp=$(vs_mktemp)
    if [ -f "$VS_CONFIG" ]; then
        awk -v k="$_k" -v val="$_v" '
            BEGIN { found=0 }
            index($0, "=") > 0 {
                key=substr($0, 1, index($0,"=")-1)
                if (key == k) { print k "=" val; found=1; next }
            }
            { print }
            END { if (!found) print k "=" val }
        ' "$VS_CONFIG" > "$_tmp"
    else
        printf '# ventoy-suite config\n%s=%s\n' "$_k" "$_v" > "$_tmp"
    fi
    mv "$_tmp" "$VS_CONFIG"
    vs_ok "config: $_k=$(vs_cfg_get "$_k")"
}

vs_cfg_list() {
    printf '%-20s %s\n' KEY VALUE
    printf '%s\n' "$VS_CFG_DEFAULTS" | while IFS='=' read -r k v; do
        printf '%-20s %s\n' "$k" "$(vs_cfg_get "$k")"
    done
}
