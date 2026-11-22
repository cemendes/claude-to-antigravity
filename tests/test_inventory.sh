#!/bin/bash
. "$(dirname "$0")/lib.sh"
tmp=$(newtmp); trap 'rm -rf "$tmp"' EXIT
LEAKY=1 /bin/bash "$ROOT/tests/fixture/build.sh" "$tmp/h" >/dev/null
out=$(/bin/bash "$S/inventory.sh" --home "$tmp/h"); rc=$?
T=inventory
assert_eq "$rc" 0 "exit code"
assert_row "$out" "mcp user github SCRIPT"
assert_row "$out" "mcp user secret-svc SCRIPT" "literal secret: API_KEY"
assert_row "$out" "mcp user docs SCRIPT"
assert_row "$out" "mcp user legacy MANUAL" "SSE"
assert_row "$out" "mcp local localdb MANUAL"
assert_row "$out" "mcp project projsvc SCRIPT"
assert_row "$out" "mcp project projleak MANUAL" "literal secret"
assert_row "$out" "mcp desktop deskfs MANUAL"
assert_row "$out" "skill user hello SKILL"
assert_row "$out" "skill project proj-skill AGENT"
assert_row "$out" "command user review SKILL" "!bash"
assert_row "$out" "agent user tester SKILL" "model dropped; Task dropped"
assert_row "$out" "rules user CLAUDE.md SKILL" "@import"
assert_row "$out" "rules project CLAUDE.md AGENT"
assert_row "$out" "rules project CLAUDE.local.md AGENT"
assert_row "$out" "hooks user PreToolUse AGENT"
assert_row "$out" "hooks user UserPromptSubmit MANUAL"
assert_row "$out" "permissions user allow AGENT" "4 rules"
assert_row "$out" "permissions user deny AGENT" "1 rules"
assert_row "$out" "env user FOO MANUAL"
assert_row "$out" "other user apiKeyHelper NONE"
assert_row "$out" "other user statusLine NONE"
assert_row "$out" "other user output-styles NONE"
assert_row "$out" "plugin user myplug MANUAL"
assert_eq "$(printf '%s\n' "$out" | tail -n 1)" "$(tsv 'tool host agy - missing')" "last line"
assert_not "$out" "ghp_FIXTURESECRET123"
assert_not "$out" "AKIAFIXTUREKEY000000"

T=inventory-workspace-arg
out2=$(/bin/bash "$S/inventory.sh" --home "$tmp/h" --workspace "$tmp/h/work/My Project/")
assert_eq "$(printf '%s\n' "$out2" | grep -c "$(tsv 'mcp project projsvc')")" 1 "workspace deduped"

T=inventory-empty
mkdir -p "$tmp/empty"
out=$(/bin/bash "$S/inventory.sh" --home "$tmp/empty"); rc=$?
assert_eq "$rc" 0 "exit code"
assert_has "$out" "none found"

T=inventory-bad-json
mkdir -p "$tmp/bad"; printf '{"mcpServers": {"x": "ghp_FIXTURESECRET123",' > "$tmp/bad/.claude.json"
out=$(/bin/bash "$S/inventory.sh" --home "$tmp/bad" 2>&1); rc=$?
assert_eq "$rc" 0 "exit code"
assert_has "$out" "invalid JSON"
assert_not "$out" "ghp_FIXTURESECRET123"

T=inventory-agy
mkdir -p "$tmp/bin"; ln -s "$tmp/nowhere/agy" "$tmp/bin/agy"
out=$(PATH="$tmp/bin:/usr/bin:/bin" /bin/bash "$S/inventory.sh" --home "$tmp/h")
assert_eq "$(printf '%s\n' "$out" | tail -n 1)" "$(tsv 'tool host agy - broken')" "broken symlink"
rm "$tmp/bin/agy"; printf '#!/bin/bash\nexit 0\n' > "$tmp/bin/agy"; chmod +x "$tmp/bin/agy"
out=$(PATH="$tmp/bin:/usr/bin:/bin" /bin/bash "$S/inventory.sh" --home "$tmp/h")
assert_eq "$(printf '%s\n' "$out" | tail -n 1)" "$(tsv 'tool host agy - ok')" "working stub"
assert_row "$out" "plugin user myplug IMPORT"
T=inventory-secret-in-args
/bin/bash "$ROOT/tests/fixture/build.sh" "$tmp/a" >/dev/null
printf '{"mcpServers": {"pg": {"command": "pg-mcp", "args": ["postgresql://admin:Sup3rFixturePw@db/prod"]}}}\n' > "$tmp/a/work/My Project/.mcp.json"
out=$(/bin/bash "$S/inventory.sh" --home "$tmp/a")
assert_row "$out" "mcp project pg MANUAL" "literal secret: args"
assert_not "$out" "Sup3rFixturePw"
finish
