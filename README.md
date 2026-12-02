# Claude Code → Antigravity migration kit (macOS)

A runbook, a migration prompt, and five read-only or deterministic Bash scripts for moving a Claude Code setup (skills, commands, rules, plugins, MCP servers, permissions, hooks) to Google Antigravity on any macOS version. The scripts use only `/bin/bash` 3.2 and tools that ship with macOS.

**Status: pre-release (0.x).** The scripts are tested; a full end-to-end run in the Antigravity app has not been done yet. Expect changes before 1.0.0.

**Start at [RUNBOOK.md](RUNBOOK.md).** It tells you when to use [MIGRATION_PROMPT.md](MIGRATION_PROMPT.md).

Guarantees:
- Nothing under `~/.claude*`, a project's `.claude/`, or `.mcp.json` is modified. Claude Code keeps working.
- No secret is shown to a model. MCP values are copied by script, never printed; the agent is locked out of every file that can hold one.
- Removing secrets from your Claude config afterwards is recommended, never automated.

**Enterprise use: fork into your org, review `scripts/`, and run from a pinned tag.**

Run the tests with `/bin/bash tests/run.sh`. MIT licensed; see [SECURITY.md](SECURITY.md) to report a vulnerability.
