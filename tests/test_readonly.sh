#!/bin/bash
. "$(dirname "$0")/lib.sh"
tmp=$(newtmp); trap 'rm -rf "$tmp"' EXIT
F="$tmp/h"; T_="$tmp/out"; mkdir -p "$T_"
ws=$(/bin/bash "$ROOT/tests/fixture/build.sh" "$F")
snap() {
  find "$F/.claude" "$F/.claude.json" "$F/work" "$F/Library" -type f ! -path "$ws/.agents/*" -exec stat -f '%m %z %N' {} + | sort
  find "$F/.claude" "$F/.claude.json" "$F/work" "$F/Library" -type f ! -path "$ws/.agents/*" -exec shasum {} + | sort
}
paths() { (cd "$F" && find . -type f ! -path './work/My Project/.git/*' ! -path './work/My Project/.agents/*' | sort); }
before=$(snap); paths_before=$(paths)
/bin/bash "$S/inventory.sh" --home "$F" --workspace "$ws" >/dev/null 2>&1
/bin/bash "$S/scan-secrets.sh" --home "$F" --workspace "$ws" --staging "$T_/s" >/dev/null 2>&1
/bin/bash "$S/stage-settings.sh" --home "$F" --workspace "$ws" --out "$T_/s" >/dev/null 2>&1
/bin/bash "$S/migrate-mcp.sh" --scope user --home "$F" --gemini "$T_/g" >/dev/null 2>&1
/bin/bash "$S/migrate-mcp.sh" --scope project --home "$F" --workspace "$ws" >/dev/null 2>&1
/bin/bash "$S/migrate-mcp.sh" --scope user --home "$F" --gemini "$T_/g" >/dev/null 2>&1
/bin/bash "$S/verify.sh" --gemini "$T_/g" --workspace "$ws" >/dev/null 2>&1
T=readonly
after=$(snap)
assert_eq "$after" "$before" "Claude config and workspace files changed"
[ -f "$T_/g/mcp_config.json" ] && [ -f "$ws/.agents/mcp_config.json" ] && [ -f "$T_/s/index.tsv" ] && ok || bad "scripts did not produce their outputs"
assert_eq "$(find "$F" -path '*/.claude/*' -name '.agents' | wc -l | tr -d ' ')" 0 ".agents inside .claude"
assert_eq "$(paths)" "$paths_before" "new files outside .agents"
finish
