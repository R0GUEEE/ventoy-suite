#!/usr/bin/env bash
# Dispatch ventoy-suite CI and optionally wait for a runner/conclusion.
# Usage: GITHUB_TOKEN=... scripts/ci-dispatch.sh [--runner LABEL] [--wait SECONDS]
set -eu
REPO=${GITHUB_REPO:-R0GUEEE/ventoy-suite}
WORKFLOW=ci.yml
RUNNER=
WAIT=0
while (($#)); do
    case "$1" in
        --runner) RUNNER=${2:-}; shift 2 ;;
        --wait) WAIT=${2:-}; shift 2 ;;
        *) printf 'usage: ci-dispatch.sh [--runner LABEL] [--wait SECONDS]\n' >&2; exit 1 ;;
    esac
done
[ -n "${GITHUB_TOKEN:-}" ] || { printf 'GITHUB_TOKEN missing\n' >&2; exit 1; }
API=https://api.github.com/repos/$REPO/actions
payload='{"ref":"main"}'
[ -n "$RUNNER" ] && payload=$(python3 -c 'import json,sys;print(json.dumps({"ref":"main","inputs":{"runner":sys.argv[1]}}))' "$RUNNER")
curl -fsS -o /dev/null -X POST -H "Authorization: Bearer $GITHUB_TOKEN" \
    -H 'Accept: application/vnd.github+json' "$API/workflows/$WORKFLOW/dispatches" -d "$payload"
printf 'dispatched %s\n' "$REPO"
[ "$WAIT" -gt 0 ] || exit 0
START=$(date +%s)
while :; do
    RUN=$(curl -fsS -H "Authorization: Bearer $GITHUB_TOKEN" "$API/runs?per_page=1" \
        | python3 -c 'import json,sys;d=json.load(sys.stdin);r=d["workflow_runs"][0];print(r["id"],r["status"],r["conclusion"] or "-")')
    set -- $RUN
    printf 'run %s: %s %s\n' "$1" "$2" "$3"
    case "$2" in
        completed) [ "$3" = success ] && exit 0; exit 1 ;;
    esac
    [ $(( $(date +%s) - START )) -lt "$WAIT" ] || { printf 'still running after %ss\n' "$WAIT" >&2; exit 2; }
    sleep 15
done
