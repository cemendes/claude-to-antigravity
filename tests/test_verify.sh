#!/bin/bash
. "$(dirname "$0")/lib.sh"
tmp=$(newtmp); trap 'rm -rf "$tmp"' EXIT
V="$S/verify.sh"
good_tree() { # dir: <dir>/config (gemini), <dir>/antigravity-cli, <dir>/ws (git repo)
  local d="$1" g="$1/config" w="$1/ws"
  mkdir -p "$g/skills/hello" "$g/rules" "$g/plugins/p/skills/ps" "$d/antigravity-cli" "$w/.agents/skills/wsk" "$w/.agents/rules"
  ( umask 077; printf '{"mcpServers": {"github": {"command": "npx", "env": {"GITHUB_TOKEN": "${GITHUB_TOKEN}"}}}}\n' > "$g/mcp_config.json"
    printf '{"mcpServers": {"psvc": {"command": "p-mcp"}}}\n' > "$g/plugins/p/mcp_config.json"
    printf '{"mcpServers": {"projsvc": {"command": "proj-mcp", "env": {"T": "${PROJ_TOKEN}"}}}}\n' > "$w/.agents/mcp_config.json" )
  printf -- '---\nname: hello\ndescription: Says hello\n---\nSay hello.\n' > "$g/skills/hello/SKILL.md"
  printf -- '---\nname: ps\ndescription: Plugin skill\n---\nBody.\n' > "$g/plugins/p/skills/ps/SKILL.md"
  printf -- '---\nname: wsk\ndescription: Workspace skill\n---\nBody.\n' > "$w/.agents/skills/wsk/SKILL.md"
  printf '# Rules\nUse tabs.\n' > "$g/rules/core.md"
  printf '# Project\n' > "$w/AGENTS.md"; printf 'local\n' > "$w/.agents/rules/local.md"
  printf '{"name": "p", "version": "1.0.0"}\n' > "$g/plugins/p/plugin.json"
  printf '{"guard": {"PreToolUse": [{"matcher": "run_command", "hooks": [{"type": "command", "command": "./check.sh"}]}]}}\n' > "$g/plugins/p/hooks.json"
  printf '{"fmt": {"enabled": true, "PostToolUse": [{"matcher": "write_to_file", "hooks": [{"type": "command", "command": "fmt"}]}], "PostInvocation": [{"type": "command", "command": "log"}]}}\n' > "$g/hooks.json"
  printf '{"permissions": {"deny": ["read_file(~/.claude.json)", "read_file(~/.gemini/config/mcp_config.json)"], "ask": ["command(*)"]}}\n' > "$d/antigravity-cli/settings.json"
  ( cd "$w" && /usr/bin/git init -q . >/dev/null 2>&1 ); printf '.agents/mcp_config.json\n.agents/rules/local.md\n' > "$w/.gitignore"
}
run_v() { out=$(/bin/bash "$V" --gemini "$1/config" --workspace "$1/ws" 2>&1); rc=$?; }
case_dir() { local c="$tmp/cases/$1"; mkdir -p "$tmp/cases"; cp -Rp "$tmp/a b/good" "$c" 2>/dev/null; printf '%s\n' "$c"; }
good_tree "$tmp/a b/good"

T=good
run_v "$tmp/a b/good"
assert_eq "$rc" 0 "exit code"
assert_not "$out" "FAIL"
assert_row "$out" "PASS mode $tmp/a"
assert_row "$out" "WARN env-expansion-unverified github"
assert_not "$out" "lockdown-missing"
assert_not "$out" "not-gitignored"
assert_not "$out" "hooks-not-loaded"
assert_not "$out" "hook-event-unknown"
assert_not "$out" "hook-matcher"
assert_not "$out" "plugin-disabled-until-variables-set"

T=hook-matcher
c=$(case_dir hook-matcher)
printf '{"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "x"}]}], "PostToolUse": [{"matcher": "Edit|write_to_file", "hooks": [{"type": "command", "command": "y"}]}]}}\n' > "$c/config/hooks.json"
run_v "$c"
assert_eq "$rc" 0 "warnings only"
assert_row "$out" "WARN hook-matcher" "PreToolUse matcher Bash"
assert_row "$out" "WARN hook-matcher" "PostToolUse matcher Edit"
assert_not "$out" "matcher write_to_file"

T=bad-json
c=$(case_dir bad-json); printf '{"mcpServers": {' > "$c/config/plugins/p/mcp_config.json"; chmod 600 "$c/config/plugins/p/mcp_config.json"
run_v "$c"
assert_eq "$rc" 1 "exit code"
assert_has "$out" "FAIL${TAB}json${TAB}$c/config/plugins/p/mcp_config.json"

T=mode
c=$(case_dir mode); chmod 644 "$c/ws/.agents/mcp_config.json"
run_v "$c"
assert_eq "$rc" 1 "exit code"
assert_has "$out" "FAIL${TAB}mode${TAB}$c/ws/.agents/mcp_config.json"

T=skill-name
c=$(case_dir skill-name); mkdir -p "$c/config/skills/foo"; printf -- '---\nname: bar\ndescription: x\n---\n' > "$c/config/skills/foo/SKILL.md"
run_v "$c"
assert_eq "$rc" 1 "exit code"
assert_row "$out" "FAIL skill-name foo"

T=skill-description
c=$(case_dir skill-description); printf -- '---\nname: wsk\ndescription:\n---\nBody.\n' > "$c/ws/.agents/skills/wsk/SKILL.md"
run_v "$c"
assert_eq "$rc" 1 "exit code"
assert_row "$out" "FAIL skill-description wsk"

T=rule-size
c=$(case_dir rule-size); head -c 24576 /dev/zero | tr '\0' a > "$c/config/rules/big.md"
run_v "$c"
assert_eq "$rc" 0 "24576 bytes passes"
assert_not "$out" "FAIL${TAB}rule-size"
head -c 24577 /dev/zero | tr '\0' a > "$c/ws/AGENTS.md"
run_v "$c"
assert_eq "$rc" 1 "24577 bytes fails"
assert_has "$out" "FAIL${TAB}rule-size${TAB}$c/ws/AGENTS.md"

T=hook-event
c=$(case_dir hook-event); printf '{"hooks": {"UserPromptSubmit": [{"hooks": [{"type": "command", "command": "x"}]}]}}\n' > "$c/config/hooks.json"
run_v "$c"
assert_eq "$rc" 1 "exit code"
assert_row "$out" "FAIL hook-event" "UserPromptSubmit"
printf '{"guard": {"enabled": true, "UserPromptSubmit": [{"type": "command", "command": "x"}], "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "y"}]}]}}\n' > "$c/config/hooks.json"
run_v "$c"
assert_eq "$rc" 1 "documented shape: exit code"
assert_row "$out" "FAIL hook-event" "UserPromptSubmit"
assert_row "$out" "WARN hook-matcher" "PreToolUse matcher Bash"
assert_not "$out" "hook-event-unknown"

T=warns
c=$(case_dir warns)
( umask 077; printf '{"mcpServers": {"github": {"command": "npx", "env": {"GITHUB_TOKEN": "${GITHUB_TOKEN}"}}, "secret-svc": {"command": "s", "env": {"API_KEY": "ghp_FIXTURESECRET123"}}}}\n' > "$c/config/mcp_config.json"
  printf '{"mcpServers": {"github": {"serverUrl": "https://x", "headers": {"Authorization": "Bearer ghp_FIXTURESECRET123"}}, "api": {"serverUrl": "${API_URL}", "variables": {"API_URL": {"description": "x"}}}}}\n' > "$c/config/plugins/p/mcp_config.json" )
mkdir -p "$c/config/plugins/p/hooks"; mv "$c/config/plugins/p/hooks.json" "$c/config/plugins/p/hooks/hooks.json"
: > "$c/ws/.gitignore"
printf '{"permissions": {"deny": ["read_file(~/.claude.json)"]}}\n' > "$c/antigravity-cli/settings.json"
run_v "$c"
assert_eq "$rc" 0 "warnings only"
assert_row "$out" "WARN literal-secret secret-svc" "move to your secret store"
assert_row "$out" "WARN literal-secret github" "move to your secret store"
assert_row "$out" "WARN env-expansion-unverified github"
assert_row "$out" "WARN plugin-disabled-until-variables-set p"
assert_row "$out" "WARN duplicate-server github"
assert_row "$out" "WARN hooks-not-loaded p"
assert_row "$out" "WARN not-gitignored" ".agents/mcp_config.json"
assert_row "$out" "WARN lockdown-missing"
assert_not "$out" "ghp_FIXTURESECRET123"
rm "$c/antigravity-cli/settings.json"
run_v "$c"
assert_row "$out" "WARN lockdown-missing"
T=literal-secret-in-url-or-args
c=$(case_dir url-secret)
( umask 077; printf '{"mcpServers": {"pg": {"command": "pg", "args": ["postgresql://admin:Sup3rFixturePw@db/prod"]}, "api": {"serverUrl": "https://x.example.com/mcp?token=FIXTUREQUERYKEY123"}}}\n' > "$c/config/mcp_config.json" )
run_v "$c"
assert_row "$out" "WARN literal-secret pg" "pg args in"
assert_row "$out" "WARN literal-secret api" "api serverUrl in"
assert_not "$out" "Sup3rFixturePw"
assert_not "$out" "FIXTUREQUERYKEY123"
finish
