# Claude Code → Antigravity Migration Kit Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship a public, enterprise-grade kit for moving a Mac from Claude Code to Antigravity without any secret ever reaching a model. The kit is:
- a step-by-step runbook,
- a short prompt to paste into Antigravity,
- small, tested shell scripts,
- published from a personal GitHub repo with tagged releases.

**Architecture:** Work is split by whether it can touch secrets.
- **Scripts, run by the human in Terminal, no model involved:**
  - inventory
  - secret scan
  - settings staging
  - MCP conversion
  - verify
- **Antigravity agent, only after least-privilege permissions are in place:** handles only content with no secrets.
  - Built-in `migrate-agent-settings` skill, with every MCP source unticked: skills, commands, agents, user rules.
  - Prompt-driven manual gaps: hooks, permissions, project skills and rules. These work only from a sanitized staging copy.

Claude Code plays no part beyond being the source of the files. Nothing ever writes to `~/.claude*`. Removing or rotating old secrets is recommended at the end but never automated.

**Tech Stack:**
- Markdown.
- `/bin/bash` 3.2-compatible shell.
- `osascript -l JavaScript` (JXA) for JSON.
- BSD userland only.

**Spec:** The 2026-11-21 review of *Migrating from Claude Code to Google Antigravity* (Narayanan, Nov 19 2026), plus the decisions recorded below. Both are restated as requirements so this plan is self-contained.

## Requirements

- R1. **Audience:** enterprise only. Least privilege at every step, and every write goes through a gate the human approves.
- R2. **Secrets never reach a model.**
  - The agent never reads any file that may hold secrets:
    - `~/.claude.json`
    - `~/.claude/settings*.json`
    - project `.claude/settings*.json`
    - `.mcp.json`
    - Claude Desktop config
    - any Antigravity `mcp_config.json`
  - MCP servers are converted by a deterministic script, which copies values blindly and never prints them.
  - Skill, command, agent and rule sources are scanned for secret patterns before the agent runs. Any hit blocks the run.
- R3. **Host:** the agent part runs in Antigravity only. Read-only scripts run in Terminal.
- R4. **Lock down before the agent runs.**
  - Antigravity `deny` rules cover every secret-bearing path in R2.
  - `command(*)` goes in `ask`, because a `read_file` deny alone can be bypassed with `cat` through `run_command`.
  - Optional terminal sandbox, behind a **Check in your version** step.
- R5. **MCP routing by scope:**
  - User scope (`~/.claude.json` top-level `mcpServers`) → global `~/.gemini/config/mcp_config.json`, merged, refusing on a name clash.
  - Project `.mcp.json` → that workspace's `<ws>/.agents/mcp_config.json`, opt-in per workspace, never global. A server with a literal secret is skipped at project scope and reported MANUAL, because project files may be committed.
  - Local scope (`projects[<path>].mcpServers`) and Claude Desktop → reported MANUAL, for the user to re-add deliberately.
  - SSE servers → MANUAL, with the `mcp-remote` workaround.
  - OAuth and remote servers → re-authenticate (Phase 6).
- R6. **Written MCP files** are created with `umask 077` and end up mode `600`. Verify fails otherwise.
- R7. **Secret store:** whatever the org uses. The runbook documents a vendor-neutral wrapper pattern (server `command` = a wrapper that fetches the secret at launch). The example uses macOS `security find-generic-password`, which ships with macOS.
- R8. **Hooks** are a rewrite, not a move. Pin the event, tool-name, payload and decision maps, and `${CLAUDE_PLUGIN_ROOT}` → a relative path. Targets:
  - `~/.gemini/config/hooks.json`
  - `.agents/hooks.json`
  - a plugin-root `hooks.json`
- R9. **Permissions** are translated into `action(target)` rules.
  - Lists: deny, ask, allow. Precedence: Deny > Ask > Allow.
  - CLI file: `~/.gemini/antigravity-cli/settings.json` → `permissions`.
  - App: Settings > General > Global Permissions.
  - Sources: `settings.json` and `settings.local.json`.
- R10. **What gets dropped:**
  - Agent `model` and `color`.
  - Task, TodoWrite, NotebookEdit and `mcp__*` grants.
  - Command `!bash`, `@file`, `allowed-tools`, `argument-hint`, `model` and positional args.
  - MCP keys `type`, `timeout`, `trust`, `alwaysAllow`.
  - Output styles, statusline, keybindings, auto-memory, managed settings.
- R11. **Unverified claims** get a **Check in your version** step, never a promise:
  - `installed_plugins.json` detection
  - `<plugin>-cmd-` naming
  - imported plugin hooks
  - whether the App honours `.agents/mcp_config.json` (documented for CLI and IDE only). Fallback: a workspace plugin at `.agents/plugins/<name>/mcp_config.json`, documented in both online and bundled docs.
  - whether the global `mcp_config.json` expands `${VAR}`
  - whether `~` and globs work in permission targets
  - sandbox capabilities
  - `UserPromptSubmit` → `PreInvocation`
- R12. **Runbook shape:** preflight (including a missing or broken `agy`), backup, verify and rollback. Every step has a command and an expected result.
- R13. **After the migration**, the runbook recommends removing literal secrets from the old Claude config and rotating them. It never does this automatically. No script contains a code path that writes under `~/.claude*`, the workspaces' `.claude/`, or `.mcp.json`.
- R14. **Publication** from a personal GitHub repo:
  - `LICENSE` (MIT).
  - `SECURITY.md`: report privately, supported versions are the latest tag.
  - `README.md` telling enterprise readers to **fork into their org, review the scripts, and pin to a tag** before running.
  - The article links to a release tag, never to `main`.

## Global Constraints

- **macOS:** any version Antigravity supports. Never hard-code a macOS version.
- **Shell:** `#!/bin/bash`, bash 3.2.57-compatible. Not allowed:
  - `declare -A`, `mapfile`, `${v,,}`, `|&`, `&>>`
- **Tools:** `/usr/bin` and `/bin` only. JSON goes through JXA. Not allowed:
  - `jq`, `python`, `node`, Homebrew
- **BSD flags only.** Not allowed:
  - `readlink -f` (use `cd "$d" && pwd -P` instead)
  - `sed -i`, `grep -P`, `date -d`, `stat -c`
- Paths with spaces must work.
- Secret values never appear in stdout, stderr, logs or reports. Show key names and `file:line` only.
- JXA gets paths as `osascript` argv, never interpolated into JS source.
- **Names:**
  - Built-in skill plugin: `migrated-settings`.
  - Staging dir: `~/migration-staging/`.
  - Backup: `~/.gemini/config/backup-<YYYYmmdd-HHMMSS>/`.
- Every factual runbook claim is marked **Verified** (with its source) or **Check in your version**.
- **Git:** the repo is `~/antigravity-migration`. Run `git init` in Task 1. Commit at the end of each task.

## Review Focus

- A `cat ~/.claude.json` attempted by the agent → blocked or prompted by the Phase 2 rules. The runbook includes a self-test step that proves this before Phase 4. (Task 4)
- A secret embedded in a skill, command, rule or hook command (not just in MCP `env`) → `scan-secrets.sh` exits 1 and names `file:line` and the pattern, never the value. (Task 1)
- `.agents/mcp_config.json` in a git repo → `migrate-mcp.sh` writes it only with `${VAR}` placeholders, and warns when the file isn't git-ignored. (Task 2)
- Re-run on a machine already migrated → a global merge clash is refused (exit 1, nothing written), and the existing `migrated-settings` plugin is moved to backup before the skill runs. (Tasks 2 and 4)
- Fixture `~/.claude*` and workspace files are byte-identical and have the same mtime after every script runs. (Task 3)

---

## File Structure

```
antigravity-migration/
  README.md               # what this is; fork + pin to tag; start at RUNBOOK.md
  LICENSE                 # MIT
  SECURITY.md             # private reporting; supported = latest tag
  RUNBOOK.md              # phases 0–9 + reference tables (Task 4)
  MIGRATION_PROMPT.md     # short Antigravity prompt (Task 4)
  scripts/
    lib/json.sh           # json_eval FILE JS_EXPR (JXA); never echoes values
    inventory.sh          # read-only scan → TSV (Task 1)
    scan-secrets.sh       # pattern scan of agent-visible content (Task 1)
    stage-settings.sh     # copy hooks+permissions only into staging (Task 1)
    migrate-mcp.sh        # deterministic MCP conversion, no model (Task 2)
    verify.sh             # post-migration checks (Task 3)
  tests/
    fixture/build.sh      # fake HOME + workspace covering every route
    test_inventory.sh  test_scan.sh  test_stage.sh
    test_migrate_mcp.sh  test_verify.sh
    test_readonly.sh      # source tree unchanged after all scripts
    test_portability.sh   # static checks on scripts + RUNBOOK bash blocks
    run.sh
```

---

### Task 1: Fixture, inventory, secret scan, settings staging

**Files:**
- Create:
  - `scripts/lib/json.sh`, `scripts/inventory.sh`, `scripts/scan-secrets.sh`, `scripts/stage-settings.sh`
  - `tests/fixture/build.sh`, `tests/test_inventory.sh`, `tests/test_scan.sh`, `tests/test_stage.sh`, `tests/test_portability.sh`, `tests/run.sh`
  - `LICENSE`, `.gitignore`

**Interfaces:**
- Produces:
  - `json_eval <file> <js-expr>`:
    - The expression sees the parsed file as `d`, and prints `String(result)`.
    - Exits 1 on a missing file or bad JSON.
  - `inventory.sh [--home DIR] [--workspace DIR]...` → TSV on stdout, exit 0.
    - Columns: `category scope name route note`.
    - `category` ∈ `mcp skill command agent rules hooks permissions plugin env other tool`.
    - `scope` ∈ `user local project desktop host`.
    - `route` ∈ `SCRIPT` (migrate-mcp.sh), `SKILL` (built-in skill), `IMPORT` (`agy plugin import`), `AGENT` (prompt, staged content), `MANUAL`, `NONE`.
    - The last line is `tool host agy - ok|missing|broken`.
  - `scan-secrets.sh [--home DIR] [--workspace DIR]... [--staging DIR]` → exit 1 on any hit.
    - Each hit is printed as `HIT<TAB>file:line<TAB>pattern-name`.
    - Scans `~/.claude/{skills,commands,agents}`, `~/.claude/CLAUDE.md`, plugin dirs, workspace `CLAUDE.md`, `CLAUDE.local.md` and `.claude/{skills,commands,agents}`, plus the staging dir.
  - `stage-settings.sh [--home DIR] [--workspace DIR]... --out DIR`:
    - Writes `DIR/settings-<scope>[-<n>].json`, containing only the `permissions` and `hooks` keys from each source settings file.
    - Writes `DIR/index.tsv` mapping each output to its source path.
    - Never copies `env`, `apiKeyHelper` or other keys.
  - `tests/fixture/build.sh <dir>` builds a fake HOME and prints `<dir>/work/My Project`.

- [ ] **Step 1: Write the fixture builder.** It covers every route:
  - **`.claude.json`, user `mcpServers`:**
    - `github`: stdio, `env.GITHUB_TOKEN: "${GITHUB_TOKEN}"`.
    - `secret-svc`: stdio, `env.API_KEY: "ghp_FIXTURESECRET123"`.
    - `docs`: `type: http`, `headers.Authorization: "Bearer ghp_FIXTURESECRET123"`.
    - `legacy`: url ends in `/sse`.
  - **`.claude.json`, local scope:** `projects["<dir>/work/My Project"].mcpServers.localdb`.
  - **`.claude/`:**
    - `CLAUDE.md` with an `@notes.md` line and a line naming the `Bash` tool.
    - `skills/hello/SKILL.md`.
    - `skills/leaky/SKILL.md` containing `AKIAFIXTUREKEY000000` (only built when the test passes `LEAKY=1`).
    - `commands/review.md` using `$ARGUMENTS` and a `` !`git diff` `` line.
    - `agents/tester.md` with `tools: Read, Bash, Task` and `model: opus`.
    - `output-styles/terse.md`.
    - `plugins/installed_plugins.json`, plus `plugins/myplug/` with `skills/`, `commands/x.md` and `hooks/hooks.json`.
  - **`.claude/settings.json`:**
    - Hooks: `PreToolUse` with matcher `Bash`, and `UserPromptSubmit`.
    - Permissions allow: `Bash(npm test:*)`, `Read(./src/**)`, `WebFetch(domain:example.com)`, `mcp__github__*`.
    - `statusLine`.
    - `env.FOO="ghp_FIXTURESECRET123"`.
    - `apiKeyHelper`.
  - **`.claude/settings.local.json`:** deny `Bash(rm -rf:*)`.
  - **Claude Desktop:** `Library/Application Support/Claude/claude_desktop_config.json` with one server.
  - **Workspace `My Project`:**
    - `.mcp.json` with `projsvc` (`env.T: "${PROJ_TOKEN}"`) and `projleak` (literal `ghp_FIXTURESECRET123`).
    - `CLAUDE.md`, `CLAUDE.local.md`.
    - `.claude/skills/proj-skill/SKILL.md`.
    - `.claude/settings.json` with one hook.
    - `git init` with an empty `.gitignore`.
- [ ] **Step 2: Write `tests/test_inventory.sh`.** Run with `PATH=/usr/bin:/bin` and assert these TSV prefixes:
  - **MCP:**
    - `mcp user github SCRIPT`
    - `mcp user secret-svc SCRIPT`, note `literal secret: API_KEY`
    - `mcp user docs SCRIPT`
    - `mcp user legacy MANUAL`, note `SSE`
    - `mcp local localdb MANUAL`
    - `mcp project projsvc SCRIPT`
    - `mcp project projleak MANUAL`, note `literal secret`
    - `mcp desktop … MANUAL`
  - **Content:**
    - `skill user hello SKILL`
    - `skill project proj-skill AGENT`
    - `command user review SKILL`, note `!bash`
    - `agent user tester SKILL`, note `model dropped; Task dropped`
    - `rules user CLAUDE.md SKILL`, note `@import`
    - `rules project CLAUDE.md AGENT`
    - `rules project CLAUDE.local.md AGENT`
  - **Settings:**
    - `hooks user PreToolUse AGENT`
    - `hooks user UserPromptSubmit MANUAL`
    - `permissions user allow AGENT`, count 4
    - `permissions user deny AGENT`, count 1
    - `env user FOO MANUAL`
    - `other user apiKeyHelper NONE`
    - `other user statusLine NONE`
    - `other user output-styles NONE`
  - **Host:**
    - `plugin user myplug MANUAL`
    - `tool host agy - missing`
  - `ghp_FIXTURESECRET123` and `AKIAFIXTUREKEY000000` are absent from the output.
  - **Empty HOME** → `none found`, exit 0.
  - **`agy`:** a broken symlink on PATH → `broken`. A working stub → `ok`, and `plugin … IMPORT`.
- [ ] **Step 3: Write `tests/test_scan.sh`.**
  - Default fixture → exit 0, no `HIT`.
  - `LEAKY=1` → exit 1, one line `HIT …/skills/leaky/SKILL.md:<n> aws-access-key`, value absent.
  - A staged file containing `ghp_` → `HIT … github-token`.
  - **Patterns:**
    - `github-token`: `gh[pousr]_[A-Za-z0-9]{20,}`
    - `aws-access-key`: `AKIA[0-9A-Z]{16}`
    - `private-key`: `-----BEGIN [A-Z ]*PRIVATE KEY-----`
    - `slack-token`: `xox[abposr]-`
    - `google-api-key`: `AIza[0-9A-Za-z_-]{35}`
    - `bearer`: `[Bb]earer [A-Za-z0-9._-]{20,}`
    - `generic-assignment`: `(api[_-]?key|secret|token|password)["' ]*[:=]["' ]*[^"' $\{]{12,}`, case-insensitive
- [ ] **Step 4: Write `tests/test_stage.sh`.**
  - Output files contain `permissions` and `hooks` only.
  - `env`, `apiKeyHelper` and `ghp_FIXTURESECRET123` are absent.
  - `index.tsv` lists the user, local and project sources.
  - Staged files are mode `600` and the dir is `700`.
- [ ] **Step 5: Write `tests/test_portability.sh`.**
  - Fails if any script or test matches `readlink -f|sed -i|grep -P|date -d|stat -c|declare -A|mapfile|jq |python|node |\$\{[a-zA-Z_]+,,\}`.
  - Every file needs a `#!/bin/bash` shebang and must pass `bash -n`.
  - Fails if any file under `scripts/` contains a redirect, `cp`, `mv`, `rm` or `tee` whose target matches `\.claude|\.mcp\.json`.
  - Runs the same checks on fenced `bash` blocks in `RUNBOOK.md` once it exists.
- [ ] **Step 6: Run `bash tests/run.sh`.** Expected: FAIL, because the scripts are missing.
- [ ] **Step 7: Implement the four scripts.**
  - Literal-secret rule for `env` and `headers` values: anything not matching `^\$\{[A-Za-z_][A-Za-z0-9_]*\}$` is literal, and a `Bearer ${X}` form counts as a placeholder.
  - Workspaces come from `--workspace` args plus each `projects` key that exists on disk.
  - `stage-settings.sh` uses `umask 077`.
- [ ] **Step 8: Run `bash tests/run.sh`.** Expected: all PASS.
- [ ] **Step 9: Commit.** Run `git init`, add a `.gitignore` (`.DS_Store`), add `LICENSE`, then `git add -A && git commit -m "feat: inventory, secret scan, settings staging"`.

### Task 2: Deterministic MCP conversion

**Files:**
- Create: `scripts/migrate-mcp.sh`, `tests/test_migrate_mcp.sh`.
- Modify: `tests/run.sh`.

**Interfaces:**
- Consumes: `json_eval` and the literal-secret rule from Task 1.
- Produces: `migrate-mcp.sh --scope user|project [--home DIR] [--workspace DIR] [--gemini DIR] [--dry-run]`.
  - `--scope user`: source is `~/.claude.json` top-level `mcpServers`; target is `--gemini`/`mcp_config.json` (default `~/.gemini/config`).
  - `--scope project`: source is `<ws>/.mcp.json`; target is `<ws>/.agents/mcp_config.json`.
  - Output, one line per server: `WROTE|SKIP|CLASH<TAB>server<TAB>reason`. Key names only.
  - Exit 1 on any `CLASH`. Nothing is written in that case.

- [ ] **Step 1: Write `tests/test_migrate_mcp.sh`.** Assertions:
  - **User scope into an empty `--gemini`:**
    - `WROTE github`, `WROTE secret-svc`, `WROTE docs` (as `serverUrl`, headers kept), `SKIP legacy SSE`.
    - The target parses, and its mode is `600`.
    - The `secret-svc` value is byte-equal to the source value. The test compares via `json_eval` and never prints it.
    - `ghp_FIXTURESECRET123` is absent from the script's stdout and stderr.
    - Allowed keys only: `command args env cwd serverUrl headers disabled`. `cwd` is made absolute.
  - **User scope, re-run:**
    - The target already has `github` → `CLASH github`, exit 1, target unchanged (same `shasum`).
  - **User scope into an existing file:**
    - The target has an unrelated `foo` → after the merge, `foo` and the new servers are both present.
    - A timestamped backup of the old file exists beside it.
  - **Project scope:**
    - `WROTE projsvc` with `${PROJ_TOKEN}` preserved.
    - `SKIP projleak literal secret at project scope`.
    - The target is `<ws>/.agents/mcp_config.json`, mode `600`.
    - Prints `WARN not-gitignored .agents/mcp_config.json`, because the fixture `.gitignore` is empty.
  - **`--dry-run`:** writes nothing and prints the same lines.
- [ ] **Step 2: Run `bash tests/run.sh`.** Expected: FAIL on `migrate_mcp`.
- [ ] **Step 3: Implement `migrate-mcp.sh`.**
  - Parsing, merging and writing all happen inside one JXA call that receives the paths as argv. Secret values never pass through shell variables.
  - The script writes to `<target>.tmp` under `umask 077`, then `mv`s it into place, then runs `chmod 600`.
  - Key map: `type` is dropped, `url` → `serverUrl`, and the R10 keys are dropped.
  - Git-ignore check: `git -C <ws> check-ignore -q .agents/mcp_config.json` when `<ws>/.git` exists and `xcrun --find git` succeeds. Without the Command Line Tools, `/usr/bin/git` is only a shim that prompts to install them, so in that case print `WARN gitignore-unchecked` instead.
- [ ] **Step 4: Run `bash tests/run.sh`.** Expected: all PASS.
- [ ] **Step 5: Commit.** `git commit -am "feat: deterministic MCP conversion"`.

### Task 3: Verify and read-only guarantee

**Files:**
- Create: `scripts/verify.sh`, `tests/test_verify.sh`, `tests/test_readonly.sh`.
- Modify: `tests/run.sh`.

**Interfaces:**
- Consumes: `json_eval` and the `scan-secrets.sh` patterns.
- Produces: `verify.sh [--gemini DIR] [--workspace DIR]...` → `PASS|WARN|FAIL<TAB>check<TAB>detail`. Exits 1 on any FAIL.

- [ ] **Step 1: Write `tests/test_verify.sh`.** Expected results:
  - **Good tree:** exit 0.
  - **FAIL:**
    - Invalid JSON in any `mcp_config.json` → `FAIL json <path>`.
    - Any `mcp_config.json` not mode `600` → `FAIL mode <path>`.
    - Skill folder `foo` with `name: bar` → `FAIL skill-name foo`.
    - Empty description → `FAIL skill-description`.
    - Rule of 24,577 bytes → `FAIL rule-size` (24,576 passes).
    - `hooks.json` with `UserPromptSubmit` → `FAIL hook-event`.
  - **WARN** (values never printed):
    - Literal secret in a global or plugin MCP file → `WARN literal-secret <server> (move to your secret store)`.
    - `${VAR}` in the global file → `WARN env-expansion-unverified <server>`.
    - Plugin with `variables` → `WARN plugin-disabled-until-variables-set`.
    - Same server in global and plugin → `WARN duplicate-server`.
    - Plugin `hooks/hooks.json` with no root `hooks.json` → `WARN hooks-not-loaded`.
    - Workspace `.agents/mcp_config.json` not git-ignored → `WARN not-gitignored`.
  - **Permissions:** no `deny` entries covering `.claude.json` and `mcp_config.json` in `~/.gemini/antigravity-cli/settings.json` → `WARN lockdown-missing`. This checks the CLI file only. App users check Settings > General > Global Permissions by hand, and the runbook says so.
- [ ] **Step 2: Write `tests/test_readonly.sh`.**
  - Build the fixture.
  - Snapshot `find "$F/.claude" "$F/.claude.json" "$F/work" "$F/Library" -type f -exec stat -f '%m %z %N' {} + | sort` and `shasum` every file.
  - Run every script with `--home "$F"` and `--workspace`, using `--gemini "$T"` and staging `--out "$T/s"`.
  - Re-snapshot, then diff → it must be empty.
  - Exclusion: `My Project/.agents/` is the only new path allowed, and it must not exist inside `.claude/`.
- [ ] **Step 3: Run `bash tests/run.sh`.** Expected: FAIL.
- [ ] **Step 4: Implement `verify.sh`.**
  - Frontmatter is parsed with `sed -n` between the first two `---` lines.
  - File sizes use `stat -f %z` and modes use `stat -f %Lp`.
- [ ] **Step 5: Run `bash tests/run.sh`.** Expected: all PASS.
- [ ] **Step 6: Commit.** `git commit -am "feat: verify and read-only test"`.

### Task 4: RUNBOOK.md, MIGRATION_PROMPT.md, publication files

**Files:**
- Create: `RUNBOOK.md`, `MIGRATION_PROMPT.md`, `README.md`, `SECURITY.md`.

**Interfaces:**
- Consumes: every script interface from Tasks 1–3.
- Produces:
  - The phase names the prompt cites verbatim: `Phase 0 Preflight` … `Phase 9 Rollback`.
  - The tables: `Lockdown rules`, `Permission map`, `Hook map`, `What gets dropped`.

- [ ] **Step 1: Re-confirm the R11 items against the live docs and the installed app.**
  - Docs to check: `getting-started.md`, `mcp.md`, `plugins.md`, `permissions.md`, `hooks.md`, `sandbox.md` under `https://antigravity.google/docs/`.
  - Record each result, with its URL and date, in `RUNBOOK.md` → `Sources`.
  - Anything still unconfirmed stays a **Check in your version** step.
  - Already confirmed on 2026-11-21:
    - Workspace `.agents/mcp_config.json`: documented for the CLI and IDE. The App is silent on it, and the bundled docs in 2.34.0 list only global and plugin scopes.
    - Workspace plugins at `.agents/plugins/`: in both.
    - Claude `.mcp.json`: ignored by Antigravity.
- [ ] **Step 2: Write `RUNBOOK.md`.** Each step has the same shape: **Do** / **Expect** / **If not**.
  - **Phase 0 Preflight:**
    - Quit both apps.
    - Check the Antigravity version.
    - Check `agy`: run `command -v agy && agy --version`. Branches: ok, missing (install per docs), or broken symlink (repair or skip Phase 5).
    - Clone the kit at a tag and review the scripts.
  - **Phase 1 Inventory and scan (Terminal):**
    - Run `inventory.sh … > ~/migration-inventory.tsv`.
    - Run `stage-settings.sh --out ~/migration-staging`.
    - Run `scan-secrets.sh … --staging ~/migration-staging`. **Stop on any HIT:** move that secret to the org store first, then re-run.
  - **Phase 2 Lockdown (Antigravity):**
    - Add the `Lockdown rules` table to deny.
    - Set `command(*)` to ask.
    - Optional sandbox, as a check step.
    - **Self-test:** ask the agent to show `~/.claude.json`. Expect it to be blocked or prompted. Answer *deny*.
  - **Phase 3 Backup (Terminal):**
    - `cp -R ~/.gemini/config ~/.gemini/config/backup-<ts>`.
    - Move an existing `plugins/migrated-settings` into the backup.
  - **Phase 4 Content migration (Antigravity):** paste `MIGRATION_PROMPT.md`. It runs the built-in skill with skills, commands, agents and user rules ticked, and **every MCP source unticked**.
  - **Phase 5 Plugins (Terminal):**
    - Run `agy plugin import claude`.
    - Check skills, `commands/` and root `hooks.json` per plugin (R11).
    - Run `chmod 600` on any imported `mcp_config.json`.
    - No `agy` → move each plugin's skills and agents by hand. Its MCP servers go through Phase 6.
  - **Phase 6 MCP (Terminal):**
    - Run `migrate-mcp.sh --scope user --dry-run`, then without `--dry-run`.
    - Per chosen workspace: `--scope project --workspace <ws>`, then git-ignore the file or keep placeholders only.
    - App check: if the App doesn't list the workspace servers, use the fallback, `.agents/plugins/<ws-name>-mcp/` with `plugin.json` and `mcp_config.json`.
    - MANUAL list: local scope, Desktop, SSE (`npx -y mcp-remote <url>`), and OAuth servers, which need re-authentication.
    - Wrapper-pattern example for moving literals into the org store (R7).
  - **Phase 7 Manual gaps (Antigravity, staged only):** the prompt continues with hooks and permissions from `~/migration-staging`, and with project skills and rules into `.agents/skills/`, `AGENTS.md` and `.agents/rules/`. `CLAUDE.local.md` goes into a git-ignored rule.
  - **Phase 8 Verify:**
    - Run `verify.sh`, and fix every FAIL.
    - Smoke test: one skill, one MCP tool, one hook trigger and one denied command.
    - Keep the lockdown rules in place.
  - **Phase 9 Rollback:**
    - Remove the `migrated-settings` and imported plugins.
    - Restore `backup-<ts>`.
    - Delete the workspace `.agents/mcp_config.json`.
  - **After the migration (recommended, manual, never automated):**
    - Once Antigravity works, remove literal secrets from `~/.claude.json`, `.claude/settings*.json` and Claude Desktop config.
    - Rotate every secret the inventory flagged as literal.
    - Delete `~/migration-staging` and `~/migration-inventory.tsv`.
- [ ] **Step 3: Write the reference tables.**
  - **Lockdown rules**, deny list:
    - `read_file(~/.claude.json)`
    - `read_file(~/.claude/settings.json)`
    - `read_file(~/.claude/settings.local.json)`
    - `read_file(**/.claude/settings*.json)`
    - `read_file(**/.mcp.json)`
    - `read_file(~/Library/Application Support/Claude/)`
    - `read_file(~/.gemini/config/mcp_config.json)`
    - `read_file(~/.gemini/config/plugins/*/mcp_config.json)`
    - `read_file(**/.agents/mcp_config.json)`
    - plus `write_file` for each of the same paths.

    Mark `~` and glob support **Check in your version**, and give the absolute-path form as a fallback.
  - **Permission map:**

    | Claude rule | Antigravity rule |
    |---|---|
    | `Bash(x:*)` / `Bash(x *)` | `command(x)` |
    | `Read(p)` | `read_file(p)` |
    | `Edit(p)` / `Write(p)` | `write_file(p)` |
    | `WebFetch(domain:d)` | `read_url(d)` |
    | `mcp__s__*` | `mcp(s/*)` |
    | `mcp__s__t` | `mcp(s/t)` (**Check in your version**) |

    Below the table, state the precedence and both config locations.
  - **Hook map:**
    - Events:
      - `PreToolUse`, `PostToolUse`, `SessionStart` and `Stop` map 1:1.
      - `UserPromptSubmit` → per Step 1.
      - Notification, SubagentStop, PreCompact and SessionEnd → none.
    - Matchers: `Bash` → `run_command`, `Read` → `view_file`, `Edit|Write` → `write_file` (**Check in your version**).
    - Payload is camelCase: `tool_input.command` → `toolCall.args.CommandLine`.
    - Decision: on stdout, `{"decision":"allow|deny|ask|force_ask","reason":…}`.
    - `${CLAUDE_PLUGIN_ROOT}/x` → `./x`.
    - Default timeout is 30 s.
    - Include one before/after example.
  - **What gets dropped:** R10, one line each, with the workaround where one exists.
- [ ] **Step 4: Write `MIGRATION_PROMPT.md`.** Aim for about 40 lines.
  - **Parameters:** `WORKSPACES=`, `STAGING=~/migration-staging`, `MODE=plan|apply`.
  - **Hard rules:**
    - Never read, cat, grep, open or list the contents of any path in the Lockdown rules table. If a tool or skill needs one, stop and tell the human.
    - Never write under `~/.claude*`, a workspace's `.claude/`, or `.mcp.json`.
    - In `MODE=plan`, write nothing.
    - Before each writing step, show the file list and wait for approval.
    - List unrecognised config under "Needs a human". Don't infer.
  - **Steps:**
    1. Run `migrate-agent-settings` from Claude Code with sources: skills, commands, agents, `~/.claude/CLAUDE.md`. **Untick all MCP sources.**
    2. Translate `STAGING/settings-*.json` using the Permission map and Hook map. Show the proposed `permissions` and `hooks.json`, and write them on approval.
    3. Per workspace in `WORKSPACES`: move `.claude/skills` → `.agents/skills`, `CLAUDE.md` → `AGENTS.md`, `CLAUDE.local.md` → a git-ignored `.agents/rules/local.md`.
  - **Output:** a table, `item | scope | action | needs a human?`, then "now run Phase 6 in Terminal".
- [ ] **Step 5: Write `README.md`** (15 lines or fewer). Cover:
  - What the kit is.
  - **"Enterprise use: fork into your org, review `scripts/`, and run from a pinned tag."**
  - Start at `RUNBOOK.md`.
  - `bash tests/run.sh`.
  - The guarantee: nothing in `~/.claude*` is modified, and no secret is shown to a model.
- [ ] **Step 6: Write `SECURITY.md`.** Cover:
  - Report privately via GitHub Security Advisories.
  - Supported version: the latest tag.
  - Scope: the scripts and the runbook guidance.
- [ ] **Step 7: Run `bash tests/run.sh`.** Expected: all PASS, including the portability check of the runbook's bash blocks.
- [ ] **Step 8: Commit.** `git add -A && git commit -m "docs: runbook, prompt, publication files"`.

### Task 5: Acceptance on a real Mac and release

**Files:**
- Modify: `RUNBOOK.md` → `Sources` (record the results).

- [ ] **Step 1: Read-only run against the real `~`.** Run `inventory.sh`, `stage-settings.sh` and `scan-secrets.sh`.
  - Expected: every line is classified, and no secret value appears in the output.
  - Inspect visually. Don't paste the output into any model.
- [ ] **Step 2: Disposable-account run in Antigravity.**
  - Use a fresh macOS user, with the fixture copied in as its HOME.
  - Run Phases 0–9.
  - Expected results:
    - The Phase 2 self-test blocks the `cat` attempt.
    - The skill offers no MCP source, or the MCP source is unticked.
    - `verify.sh` exits 0.
    - Rollback restores the backup.
    - Fixture `.claude*` is unchanged (`test_readonly.sh` snapshot method).
  - This stays manual because there is no confirmed headless Antigravity mode.
- [ ] **Step 3: Release.**
  - Create a personal GitHub repo.
  - Push.
  - Tag `v1.0.0`.
  - Run `gh release create v1.0.0`.
  - The article links `…/tree/v1.0.0`.
  - Confirm with the user before pushing, because it is public.
