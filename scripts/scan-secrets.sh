#!/bin/bash
# Read-only scan for secret-shaped strings in content that an agent will read.
# Prints file:line and the pattern name, never the match. Exit 1 on any hit.
# Usage: scan-secrets.sh [--home DIR] [--workspace DIR]... [--staging DIR]
LIB="$(cd "$(dirname "$0")" && pwd)/lib"
. "$LIB/json.sh"; . "$LIB/patterns.sh"
H="$HOME"; WS=(); STAGE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --home) H="$2"; shift 2 ;;
    --workspace) WS[${#WS[@]}]=$(abs_dir "$2"); shift 2 ;;
    --staging) STAGE="$2"; shift 2 ;;
    *) echo "usage: scan-secrets.sh [--home DIR] [--workspace DIR]... [--staging DIR]" >&2; exit 2 ;;
  esac
done
H="${H%/}"
targets() {
  local w
  printf '%s\n' "$H/.claude/skills" "$H/.claude/commands" "$H/.claude/agents" "$H/.claude/CLAUDE.md"
  plugin_paths "$H"
  list_workspaces "$H" "${WS[@]}" | while IFS= read -r w; do
    [ -n "$w" ] && printf '%s\n' "$w/CLAUDE.md" "$w/CLAUDE.local.md" "$w/.claude/CLAUDE.md" \
      "$w/.claude/skills" "$w/.claude/commands" "$w/.claude/agents"
  done
  [ -n "$STAGE" ] && printf '%s\n' "$STAGE"
}
hits=$(targets | while IFS= read -r t; do
  [ -e "$t" ] || continue
  find "$t" -type f | sort | while IFS= read -r f; do scan_file "$f"; done
done)
if [ -n "$hits" ]; then
  printf '%s\n' "$hits"
  echo "Secret-shaped strings found. Move them to your secret store before migrating." >&2
  exit 1
fi
echo "scan: no secret-shaped strings found"
