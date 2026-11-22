# Security policy

## Reporting a vulnerability

Report privately through **GitHub Security Advisories**: on this repository, open **Security > Report a vulnerability**. Please don't open a public issue for a security problem.

Include the affected tag, the script or runbook step, and how to reproduce it. Never include real secrets; use fixture values.

## Supported versions

Only the **latest tag** gets fixes. Pin to a tag, and move to the newest one when a fix is released.

## Scope

In scope:
- The scripts in `scripts/`: for example a secret value reaching stdout, stderr, a log or a world-readable file; a write outside the documented targets; or a write to `~/.claude*`, `.claude/` or `.mcp.json`.
- The guidance in `RUNBOOK.md` and `MIGRATION_PROMPT.md`: for example a lockdown rule that doesn't cover a file it claims to, or a step that exposes a secret-bearing file to the agent.

Out of scope: vulnerabilities in Claude Code, Antigravity, or MCP servers themselves. Report those to their vendors.
