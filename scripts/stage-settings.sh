#!/bin/bash
# Copy only the permissions and hooks keys of each Claude settings file into a
# private staging dir (700/600) for the agent to translate. env, apiKeyHelper
# and every other key are never copied.
# Usage: stage-settings.sh [--home DIR] [--workspace DIR]... --out DIR
LIB="$(cd "$(dirname "$0")" && pwd)/lib"
. "$LIB/json.sh"
H="$HOME"; WS=(); OUT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --home) H="$2"; shift 2 ;;
    --workspace) WS[${#WS[@]}]=$(abs_dir "$2"); shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    *) OUT=""; break ;;
  esac
done
[ -n "$OUT" ] || { echo "usage: stage-settings.sh [--home DIR] [--workspace DIR]... --out DIR" >&2; exit 2; }
H="${H%/}"
umask 077
mkdir -p "$OUT" && chmod 700 "$OUT" || exit 1
: > "$OUT/index.tsv"; chmod 600 "$OUT/index.tsv"
nu=0; nl=0; np=0; rc=0
stage() { # scope source
  local scope="$1" src="$2" n name json
  [ -f "$src" ] || return 0
  case "$scope" in user) nu=$((nu+1)); n=$nu ;; local) nl=$((nl+1)); n=$nl ;; *) np=$((np+1)); n=$np ;; esac
  name="settings-$scope.json"; [ "$n" -gt 1 ] && name="settings-$scope-$n.json"
  if ! json=$(json_eval "$src" 'JSON.stringify((function () { var o = {};
      if (d && d.permissions !== undefined) o.permissions = d.permissions;
      if (d && d.hooks !== undefined) o.hooks = d.hooks; return o; })(), null, 2)' 2>/dev/null); then
    printf 'SKIP\t%s\tinvalid JSON, fix by hand\n' "$src" >&2; rc=1; return 0
  fi
  printf '%s\n' "$json" > "$OUT/$name" && chmod 600 "$OUT/$name"
  printf '%s\t%s\n' "$name" "$src" >> "$OUT/index.tsv"
  printf 'STAGED\t%s\t%s\n' "$name" "$src"
}
stage user "$H/.claude/settings.json"
stage local "$H/.claude/settings.local.json"
while IFS= read -r w; do
  [ -n "$w" ] || continue
  stage project "$w/.claude/settings.json"
  stage local "$w/.claude/settings.local.json"
done <<EOF2
$(list_workspaces "$H" "${WS[@]}")
EOF2
exit $rc
