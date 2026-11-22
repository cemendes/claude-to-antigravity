#!/bin/bash
. "$(dirname "$0")/lib.sh"
tmp=$(newtmp); trap 'rm -rf "$tmp"' EXIT
FORBID='readlink -f|sed -i|grep -P|date -d|stat -c|declare -A|mapfile|jq |python|node |\$\{[a-zA-Z_]+,,\}'
files=$(cd "$ROOT" && find scripts tests -type f -name '*.sh' ! -name test_portability.sh | sort)
T=portability
[ -n "$(cd "$ROOT" && find scripts -name '*.sh')" ] && ok || bad "no scripts found"
while IFS= read -r f; do
  [ -n "$f" ] || continue
  hit=$(grep -nE -- "$FORBID" "$ROOT/$f") && bad "$f non-portable: $hit" || ok
  [ "$(head -n 1 "$ROOT/$f")" = "#!/bin/bash" ] && ok || bad "$f: shebang"
  /bin/bash -n "$ROOT/$f" 2>/dev/null && ok || bad "$f: bash -n"
done <<LIST
$files
LIST
WRITES='(>|(^|[;&|[:space:](])(cp|mv|rm|tee)[[:space:]]).*(\.claude|\.mcp\.json)'
hit=$(cd "$ROOT" && grep -rnE -- "$WRITES" scripts | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#') && bad "writes to Claude config: $hit" || ok
if [ -f "$ROOT/RUNBOOK.md" ]; then
  awk '/^```bash/{on=1;next} /^```/{on=0} on' "$ROOT/RUNBOOK.md" > "$tmp/rb.sh"
  hit=$(grep -nE -- "$FORBID" "$tmp/rb.sh") && bad "RUNBOOK non-portable: $hit" || ok
  /bin/bash -n "$tmp/rb.sh" 2>/dev/null && ok || bad "RUNBOOK: bash -n"
fi
finish
