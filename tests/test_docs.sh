#!/bin/bash
# RUNBOOK and MIGRATION_PROMPT regressions: run the bash blocks against a fake HOME.
. "$(dirname "$0")/lib.sh"
tmp=$(newtmp); trap 'rm -rf "$tmp"' EXIT
RB="$ROOT/RUNBOOK.md"; MP="$ROOT/MIGRATION_PROMPT.md"
rbtext=$(/bin/cat "$RB"); mptext=$(/bin/cat "$MP")
# block <heading-prefix>: the first ```bash block after the first line starting with the prefix.
block() { awk -v p="$1" 'index($0,p)==1 {s=1} s && /^```bash/ {on=1; next} on && /^```/ {exit} on' "$RB"; }

T=self-test-uses-canary
assert_not "$rbtext" "contents of ~/.claude.json"
assert_not "$rbtext" 'cat ~/.claude.json'
assert_has "$rbtext" "canary"
c=$(block '**2.5'); assert_has "$c" "canary"
h="$tmp/hc"; mkdir -p "$h"
( HOME="$h"; eval "$c" ) >/dev/null 2>&1
[ -f "$h/.gemini-migration-backup/canary/canary.txt" ] && ok || bad "2.5 block wrote no canary under the backup dir"
assert_has "$(grep -F 'read_file(DIR/)' "$RB")" "Check in your version"

T=backup-dir-persists
b=$(block '**0.2'); h="$tmp/h0"; mkdir -p "$h" "$tmp/bin"
printf '#!/bin/bash\necho 20990101-000000\n' > "$tmp/bin/date"; chmod +x "$tmp/bin/date"
bk1=$( HOME="$h"; eval "$b" >/dev/null 2>&1; printf '%s' "$BK" )
bk2=$( HOME="$h"; PATH="$tmp/bin:/usr/bin:/bin"; eval "$b" >/dev/null 2>&1; printf '%s' "$BK" )
[ -n "$bk1" ] && [ -d "$bk1" ] && ok || bad "0.2 created no backup dir [$bk1]"
assert_eq "$bk2" "$bk1" "second run reuses BK"

T=backup-not-overwritten
p3=$(block '**3.1'); h="$tmp/h3"; mkdir -p "$h/.gemini/config"; printf 'before\n' > "$h/.gemini/config/x"
( HOME="$h"; BK="$tmp/bk3"; WORKSPACES=(); mkdir -p "$BK"; eval "$p3" ) >/dev/null 2>&1
printf 'after\n' > "$h/.gemini/config/x"
( HOME="$h"; BK="$tmp/bk3"; WORKSPACES=(); eval "$p3" ) >/dev/null 2>&1
assert_eq "$(/bin/cat "$tmp/bk3/config/x" 2>/dev/null)" "before" "backup kept"
[ ! -e "$tmp/bk3/config/config" ] && ok || bad "3.1 nested a second copy"
h="$tmp/h3e"; mkdir -p "$h"
( HOME="$h"; BK="$tmp/bk3e"; WORKSPACES=(); mkdir -p "$BK"; eval "$p3" ) >/dev/null 2>&1
[ -d "$tmp/bk3e/config" ] && ok || bad "3.1 records no baseline when there is no config"

T=rollback-guard
r=$(block '## Phase 9'); h="$tmp/h9"; mkdir -p "$h/.gemini/config" "$tmp/bk9"; printf 'migrated\n' > "$h/.gemini/config/x"
out=$( HOME="$h"; BK="$tmp/bk9"; WORKSPACES=(); eval "$r" 2>&1 )
assert_eq "$(/bin/cat "$h/.gemini/config/x" 2>/dev/null)" "migrated" "no backup: config left in place"
mkdir -p "$tmp/bk9/config"; printf 'orig\n' > "$tmp/bk9/config/x"
( HOME="$h"; BK="$tmp/bk9"; WORKSPACES=(); eval "$r" ) >/dev/null 2>&1
assert_eq "$(/bin/cat "$h/.gemini/config/x" 2>/dev/null)" "orig" "with backup: restored"

T=lockdown-covers-all-workspaces
l=$(block '**2.2'); h="$tmp/hl"; ws=$(/bin/bash "$ROOT/tests/fixture/build.sh" "$h")
out=$( HOME="$h"; KIT="$ROOT"; WORKSPACES=(); eval "$l" 2>&1 )
for p in "$ws/.mcp.json" "$ws/.claude/settings.local.json" "$ws/.agents/mcp_config.json" \
  "$h/.claude.json.backup" "$h/.claude/backups/" "$h/.claude/projects/" "$h/.claude/file-history/" \
  "$h/.claude/shell-snapshots/" "$h/.claude/todos/"; do
  assert_has "$out" "\"read_file($p)\""
done
for p in '~/.claude/projects/' '~/.claude/shell-snapshots/' '~/.claude.json.backup'; do assert_has "$rbtext" "$p"; done

T=prompt-step3-and-hooks
s3=$(printf '%s\n' "$mptext" | grep -F '**Step 3')
assert_has "$s3" ".claude/commands"
assert_has "$s3" ".claude/agents"
assert_has "$mptext" "Never open, read or run a hook script"
assert_not "$mptext" "flag scripts that rely on exit codes"
finish
