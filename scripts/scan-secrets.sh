#!/bin/bash
# Read-only scan for secret-shaped strings in content that an agent will read.
# Prints file:line and the pattern name, never the match. Exit 1 on any hit.
# Follows symlinks, @imports in CLAUDE.md files (5 levels) and hook scripts.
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
  printf '%s\n' "$H/.claude/skills" "$H/.claude/commands" "$H/.claude/agents" "$H/.claude/hooks" "$H/.claude/CLAUDE.md"
  plugin_paths "$H"
  list_workspaces "$H" "${WS[@]}" | while IFS= read -r w; do
    [ -n "$w" ] && printf '%s\n' "$w/CLAUDE.md" "$w/CLAUDE.local.md" "$w/.claude/CLAUDE.md" \
      "$w/.claude/skills" "$w/.claude/commands" "$w/.claude/agents" "$w/.claude/hooks"
  done
  [ -n "$STAGE" ] && printf '%s\n' "$STAGE"
}
# imports <file>: existing files named by @path imports (relative to the file, ~/ or absolute).
imports() {
  local d p; d=$(dirname "$1")
  grep -oE '(^|[[:space:]])@[^[:space:]]+' "$1" 2>/dev/null | sed -E 's/^[[:space:]]*@//' | while IFS= read -r p; do
    case "$p" in
      "~/"*) p="$H/${p#??}" ;;
      /*) ;;
      *) p="$d/$p" ;;
    esac
    [ -f "$p" ] && printf '%s\n' "$p"
  done
}
# expand <depth>: pass targets through, adding the imports of each .md file.
expand() {
  local t
  while IFS= read -r t; do
    printf '%s\n' "$t"
    case "$t" in
      *.md) [ "$1" -lt 5 ] && [ -f "$t" ] && imports "$t" | expand $(($1 + 1)) ;;
    esac
  done
}
hits=$(targets | expand 0 | awk '!s[$0]++' | while IFS= read -r t; do
  [ -e "$t" ] || continue
  find -L "$t" -type f 2>/dev/null | sort | while IFS= read -r f; do scan_file "$f"; done
done)
if [ -n "$hits" ]; then
  printf '%s\n' "$hits"
  echo "Secret-shaped strings found. Move them to your secret store before migrating." >&2
  exit 1
fi
echo "scan: no secret-shaped strings found"
