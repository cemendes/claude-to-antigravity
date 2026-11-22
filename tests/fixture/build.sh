#!/bin/bash
# Build a fake HOME that exercises every migration route.
# Usage: build.sh <dir>   (LEAKY=1 adds a skill containing a fake AWS key)
# Prints the fixture workspace path.
d="$1"
[ -n "$d" ] || { echo "usage: build.sh <dir>" >&2; exit 2; }
ws="$d/work/My Project"
C="$d/.claude"
mkdir -p "$C/skills/hello" "$C/commands" "$C/agents" "$C/output-styles" \
  "$C/plugins/myplug/skills/p" "$C/plugins/myplug/commands" "$C/plugins/myplug/hooks" \
  "$d/Library/Application Support/Claude" \
  "$ws/.claude/skills/proj-skill"

cat > "$d/.claude.json" <<JSON
{
  "mcpServers": {
    "github": {"type": "stdio", "command": "npx", "args": ["-y", "gh-mcp"], "cwd": "./tools", "env": {"GITHUB_TOKEN": "\${GITHUB_TOKEN}"}},
    "secret-svc": {"command": "/usr/local/bin/svc", "env": {"API_KEY": "ghp_FIXTURESECRET123"}},
    "docs": {"type": "http", "url": "https://docs.example.com/mcp", "headers": {"Authorization": "Bearer ghp_FIXTURESECRET123"}},
    "legacy": {"type": "sse", "url": "https://legacy.example.com/sse"}
  },
  "projects": {
    "$ws": {"mcpServers": {"localdb": {"command": "db-mcp", "args": ["--local"]}}}
  }
}
JSON

printf '# User rules\n@notes.md\nAlways run tests with the Bash tool.\n' > "$C/CLAUDE.md"
printf 'Notes imported by CLAUDE.md\n' > "$C/notes.md"
printf -- '---\nname: hello\ndescription: Says hello\n---\nSay hello.\n' > "$C/skills/hello/SKILL.md"
if [ "${LEAKY:-0}" = 1 ]; then
  mkdir -p "$C/skills/leaky"
  printf -- '---\nname: leaky\ndescription: Leaks a key\n---\nUse key AKIAFIXTUREKEY000000 for uploads.\n' > "$C/skills/leaky/SKILL.md"
fi
printf -- '---\ndescription: Review changes\n---\nReview $ARGUMENTS.\n!`git diff`\n' > "$C/commands/review.md"
printf -- '---\nname: tester\ndescription: Runs tests\ntools: Read, Bash, Task\nmodel: opus\n---\nRun the tests.\n' > "$C/agents/tester.md"
printf -- '---\nname: terse\n---\nBe terse.\n' > "$C/output-styles/terse.md"

cat > "$C/plugins/installed_plugins.json" <<JSON
{"version": 2, "plugins": {"myplug@example-market": [{"scope": "user", "installPath": "$C/plugins/myplug", "version": "1.0.0"}]}}
JSON
printf -- '---\nname: p\ndescription: Plugin skill\n---\nBody.\n' > "$C/plugins/myplug/skills/p/SKILL.md"
printf 'Plugin command.\n' > "$C/plugins/myplug/commands/x.md"
printf '{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "${CLAUDE_PLUGIN_ROOT}/stop.sh"}]}]}}\n' > "$C/plugins/myplug/hooks/hooks.json"

cat > "$C/settings.json" <<'JSON'
{
  "hooks": {
    "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "echo pre"}]}],
    "UserPromptSubmit": [{"hooks": [{"type": "command", "command": "echo prompt"}]}]
  },
  "permissions": {"allow": ["Bash(npm test:*)", "Read(./src/**)", "WebFetch(domain:example.com)", "mcp__github__*"]},
  "statusLine": {"type": "command", "command": "echo status"},
  "env": {"FOO": "ghp_FIXTURESECRET123"},
  "apiKeyHelper": "/usr/local/bin/get-key"
}
JSON
printf '{"permissions": {"deny": ["Bash(rm -rf:*)"]}}\n' > "$C/settings.local.json"

printf '{"mcpServers": {"deskfs": {"command": "fs-mcp", "args": ["/Users/x"]}}}\n' \
  > "$d/Library/Application Support/Claude/claude_desktop_config.json"

cat > "$ws/.mcp.json" <<'JSON'
{"mcpServers": {
  "projsvc": {"command": "proj-mcp", "env": {"T": "${PROJ_TOKEN}"}},
  "projleak": {"command": "leak-mcp", "env": {"T": "ghp_FIXTURESECRET123"}}
}}
JSON
printf '# Project rules\nUse tabs.\n' > "$ws/CLAUDE.md"
printf '# Local rules\nMy sandbox URL.\n' > "$ws/CLAUDE.local.md"
printf -- '---\nname: proj-skill\ndescription: Project skill\n---\nBody.\n' > "$ws/.claude/skills/proj-skill/SKILL.md"
printf '{"hooks": {"PostToolUse": [{"matcher": "Edit", "hooks": [{"type": "command", "command": "echo fmt"}]}]}}\n' > "$ws/.claude/settings.json"
( cd "$ws" && /usr/bin/git init -q . >/dev/null 2>&1 ) || echo "fixture: git init failed" >&2
: > "$ws/.gitignore"
printf '%s\n' "$ws"
