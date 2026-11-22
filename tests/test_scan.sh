#!/bin/bash
. "$(dirname "$0")/lib.sh"
tmp=$(newtmp); trap 'rm -rf "$tmp"' EXIT
/bin/bash "$ROOT/tests/fixture/build.sh" "$tmp/h" >/dev/null
T=scan-clean
out=$(/bin/bash "$S/scan-secrets.sh" --home "$tmp/h"); rc=$?
assert_eq "$rc" 0 "exit code"
assert_not "$out" "HIT"

T=scan-leaky
LEAKY=1 /bin/bash "$ROOT/tests/fixture/build.sh" "$tmp/l" >/dev/null
out=$(/bin/bash "$S/scan-secrets.sh" --home "$tmp/l"); rc=$?
assert_eq "$rc" 1 "exit code"
assert_eq "$(printf '%s\n' "$out" | grep -c '^HIT')" 1 "hit count"
assert_row "$out" "HIT $tmp/l/.claude/skills/leaky/SKILL.md:5 aws-access-key"
assert_not "$out" "AKIAFIXTUREKEY000000"

T=scan-staging
mkdir -p "$tmp/stage"; printf '{"x": 1}\nrun ghp_FIXTURESECRET1234567890 now\n' > "$tmp/stage/settings-user.json"
out=$(/bin/bash "$S/scan-secrets.sh" --home "$tmp/h" --staging "$tmp/stage"); rc=$?
assert_eq "$rc" 1 "exit code"
assert_row "$out" "HIT $tmp/stage/settings-user.json:2 github-token"
assert_not "$out" "ghp_FIXTURESECRET1234567890"

T=scan-patterns
mkdir -p "$tmp/p/.claude"
{
  printf 'a -----BEGIN RSA PRIVATE KEY-----\n'
  printf 'b xoxb-123\n'
  printf 'c AIza%s\n' "$(printf '%035d' 0)"
  printf 'd Authorization: Bearer abcdefghij0123456789xyz\n'
  printf 'e API_KEY = "sk-live-0123456789abc"\n'
  printf 'f token: ${GITHUB_TOKEN}\n'
} > "$tmp/p/.claude/CLAUDE.md"
out=$(/bin/bash "$S/scan-secrets.sh" --home "$tmp/p")
for pr in "1 private-key" "2 slack-token" "3 google-api-key" "4 bearer" "5 generic-assignment"; do
  assert_row "$out" "HIT $tmp/p/.claude/CLAUDE.md:${pr% *} ${pr#* }"
done
assert_not "$out" "CLAUDE.md:6"

T=scan-workspace-and-plugin
LEAKY=0 /bin/bash "$ROOT/tests/fixture/build.sh" "$tmp/w" >/dev/null
printf 'AKIAFIXTUREKEY000000\n' >> "$tmp/w/work/My Project/CLAUDE.local.md"
printf 'AKIAFIXTUREKEY000000\n' >> "$tmp/w/.claude/plugins/myplug/commands/x.md"
out=$(/bin/bash "$S/scan-secrets.sh" --home "$tmp/w")
assert_has "$out" "HIT${TAB}$tmp/w/work/My Project/CLAUDE.local.md:3${TAB}aws-access-key"
assert_row "$out" "HIT $tmp/w/.claude/plugins/myplug/commands/x.md:2 aws-access-key"
T=scan-follows-symlinks
/bin/bash "$ROOT/tests/fixture/build.sh" "$tmp/s" >/dev/null
mkdir -p "$tmp/dot/skills/dotskill"
printf 'AKIAFIXTUREKEY000000\n' > "$tmp/dot/skills/dotskill/SKILL.md"
printf 'AKIAFIXTUREKEY000000\n' > "$tmp/dot/CLAUDE.md"
rm -rf "$tmp/s/.claude/skills" "$tmp/s/.claude/CLAUDE.md"
ln -s "$tmp/dot/skills" "$tmp/s/.claude/skills"; ln -s "$tmp/dot/CLAUDE.md" "$tmp/s/.claude/CLAUDE.md"
out=$(/bin/bash "$S/scan-secrets.sh" --home "$tmp/s" 2>/dev/null); rc=$?
assert_eq "$rc" 1 "exit code"
assert_row "$out" "HIT $tmp/s/.claude/skills/dotskill/SKILL.md:1 aws-access-key"
assert_row "$out" "HIT $tmp/s/.claude/CLAUDE.md:1 aws-access-key"

T=scan-imports-and-hook-scripts
/bin/bash "$ROOT/tests/fixture/build.sh" "$tmp/i" >/dev/null
printf 'AKIAFIXTUREKEY000000\n' >> "$tmp/i/.claude/notes.md"
mkdir -p "$tmp/i/.claude/hooks"; printf '#!/bin/sh\nTOKEN=AKIAFIXTUREKEY000000\n' > "$tmp/i/.claude/hooks/guard.sh"
out=$(/bin/bash "$S/scan-secrets.sh" --home "$tmp/i" 2>/dev/null); rc=$?
assert_eq "$rc" 1 "exit code"
assert_row "$out" "HIT $tmp/i/.claude/notes.md:2 aws-access-key"
assert_row "$out" "HIT $tmp/i/.claude/hooks/guard.sh:2 aws-access-key"
assert_not "$out" "AKIAFIXTUREKEY000000"
finish
