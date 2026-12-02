# Claude Code → Antigravity migration runbook (macOS)

A human or an agent can follow this runbook step by step. Every step has the same shape: **Do**, then **Expect**, then **If not**.

The work is split by who may see secrets:

- **Terminal (you, no model):** Phases 0, 1, 3, 5, 6, 8 and 9. These run the read-only or deterministic scripts in `scripts/`. MCP values are copied blindly and never printed.
- **Antigravity (agent):** Phases 4 and 7, and only after the Phase 2 lockdown. The agent sees skills, rules, commands, and a staged copy of your settings that holds only `permissions` and `hooks`. It never sees a file that can hold a secret.

Nothing in this runbook writes to `~/.claude*`, a workspace's `.claude/`, or `.mcp.json`. Claude Code keeps working the whole time.

**Check in your version** marks a behaviour the Antigravity docs don't state (see [Sources](#sources)). Test it on your install; don't assume it.

Run every Terminal block in **one Terminal window**, in order. Phase 0 sets the variables the later blocks use. If you open a new window, re-run the Phase 0 variables block first.

---

## Phase 0 Preflight

**0.1 Quit Claude Code and Antigravity.**
- **Do:** quit both apps, and end any `claude` or `agy` sessions in Terminal.
- **Expect:** neither app is running.
- **If not:** quit them from the Dock or Activity Monitor. A running app can rewrite its config mid-migration.

**0.2 Set the variables.** Edit `WORKSPACES` to list the projects whose `.claude/`, `CLAUDE.md` or `.mcp.json` you want to migrate. An empty list `()` migrates user scope only.

```bash
REPO=https://github.com/YOUR-ORG/claude-to-antigravity.git
TAG=v1.0.0
KIT="$HOME/claude-to-antigravity-kit"
STAGING="$HOME/migration-staging"
INV="$HOME/migration-inventory.tsv"
WORKSPACES=("$HOME/code/project-one" "$HOME/code/project two")
WSARGS=()
for w in "${WORKSPACES[@]}"; do WSARGS+=(--workspace "$w"); done
BKROOT="$HOME/.gemini-migration-backup"
mkdir -p "$BKROOT" && chmod 700 "$BKROOT"
if [ -s "$BKROOT/current" ]; then BK=$(/bin/cat "$BKROOT/current")
else BK="$BKROOT/$(date +%Y%m%d-%H%M%S)"; printf '%s\n' "$BK" > "$BKROOT/current"; fi
mkdir -p "$BK" && chmod 700 "$BK"
echo "backup: $BK"
```

- **Expect:** `backup: /Users/you/.gemini-migration-backup/20261121-101500`. Re-running this block, for example in a new Terminal window, prints the same folder, so every phase uses one backup.
- **If not:** fix the line that failed. Every later block depends on these variables.
- To start a fresh migration later, delete `~/.gemini-migration-backup/current` first.

**0.3 Check the Antigravity version.**

```bash
defaults read /Applications/Antigravity.app/Contents/Info CFBundleShortVersionString
```

- **Expect:** a version string, such as `2.34.0`. Write it down; the **Check in your version** steps refer to it.
- **If not:** Antigravity is installed somewhere else, or not at all. Install it from https://antigravity.google, open it once, and quit it.

**0.4 Check the `agy` CLI.**

```bash
command -v agy && agy --version
```

- **Expect (ok):** a path and a version.
- **If not (missing):** nothing is printed. Install the CLI as the Antigravity docs describe, or skip `agy` and follow the no-`agy` branch of Phase 5.
- **If not (broken):** a path is printed, then `No such file or directory`. The symlink points at a moved app. Re-install the CLI from Antigravity, or follow the no-`agy` branch of Phase 5.

**0.5 Get the kit at a pinned tag, and review it.**

```bash
/usr/bin/git clone --branch "$TAG" --depth 1 "$REPO" "$KIT"
ls "$KIT/scripts"
/bin/bash "$KIT/tests/run.sh"
```

- **Expect:** five scripts (`inventory.sh`, `migrate-mcp.sh`, `scan-secrets.sh`, `stage-settings.sh`, `verify.sh`), then `ALL PASS`.
- **If not:** don't continue. Enterprise users clone their org's reviewed fork, never an upstream `main`.
- Read the scripts before you run them. They are short, and the header of each one says what it reads and what it writes.

---

## Phase 1 Inventory and scan (Terminal)

**1.1 Inventory.**

```bash
/bin/bash "$KIT/scripts/inventory.sh" "${WSARGS[@]}" > "$INV"
column -t -s "$(printf '\t')" "$INV"
```

- **Expect:** one row per item, as `category scope name route note`. The route says which phase handles the item:

  | Route | Handled by |
  |---|---|
  | `IMPORT` | Phase 5 (plugins) |
  | `SCRIPT` | Phase 6 (MCP script) |
  | `SKILL` | Phase 4 (onboarding import, then prompt Step 1) |
  | `AGENT` | Phase 7 (prompt Steps 2 and 3: staged settings, project content) |
  | `MANUAL` | Phase 6, *Manual list*, by you |
  | `NONE` | Nothing; see [What gets dropped](#what-gets-dropped) |

  The last row is `tool host agy - ok|broken|missing`. It should match what you saw in 0.4.
- **If not:** a row reading `MANUAL invalid JSON` means a Claude file doesn't parse. Fix it in Claude Code first. The inventory prints names only, never values.

**1.2 Stage the settings the agent will translate.**

```bash
/bin/bash "$KIT/scripts/stage-settings.sh" "${WSARGS[@]}" --out "$STAGING"
```

- **Expect:** one `STAGED settings-SCOPE.json SOURCE` line per Claude settings file, plus `$STAGING/index.tsv`. The staged files hold only the `permissions` and `hooks` keys. `env`, `apiKeyHelper` and every other key stay behind.
- **If not:** an error on stderr naming a file means that file is invalid JSON. Fix it in Claude Code and re-run.

**1.3 Scan everything the agent will read.**

```bash
/bin/bash "$KIT/scripts/scan-secrets.sh" "${WSARGS[@]}" --staging "$STAGING"; echo "exit=$?"
```

- **Expect:** `exit=0`.
- **If not (`HIT file:line pattern`, `exit=1`):** **stop.** Move that secret into your org's secret store, then remove it from the file (Phase 6, *Wrapper pattern*). The scan prints the location and the pattern name, never the match. Re-run 1.2 and 1.3 until you get `exit=0`. The agent must never read a file with a hit.

---

## Phase 2 Lockdown (Antigravity)

The agent must be unable to read any file that can hold a secret, and every shell command it runs must need your approval. Without the `command(*)` ask rule, a `read_file` deny can be bypassed with `cat` through `run_command`.

**2.1 Save the current CLI settings.**

```bash
CLI="$HOME/.gemini/antigravity-cli/settings.json"
[ -f "$CLI" ] && cp -p "$CLI" "$BK/cli-settings.json"
ls "$BK"
```

- **Expect:** `cli-settings.json`, or nothing if you have never used the CLI.

**2.2 Print the lockdown rules with absolute paths.** The docs don't say whether `~` or `**` work in permission targets (**Check in your version**), so this block writes every rule out with a full path.

```bash
. "$KIT/scripts/lib/json.sh"
rule() { printf '"read_file(%s)", "write_file(%s)",\n' "$1" "$1"; }
for p in "$HOME/.claude.json" "$HOME/.claude.json.backup" \
  "$HOME/.claude/settings.json" "$HOME/.claude/settings.local.json" \
  "$HOME/.claude/backups/" "$HOME/.claude/projects/" "$HOME/.claude/file-history/" \
  "$HOME/.claude/shell-snapshots/" "$HOME/.claude/todos/" \
  "$HOME/Library/Application Support/Claude/" "$HOME/.gemini/config/mcp_config.json" \
  "$HOME/.gemini-migration-backup/"; do
  rule "$p"
done
for d in "$HOME/.gemini/config/plugins/"*/; do
  [ -d "$d" ] && rule "${d}mcp_config.json"
done
list_workspaces "$HOME" "${WORKSPACES[@]}" | while IFS= read -r w; do
  [ -n "$w" ] || continue
  for p in "$w/.claude/settings.json" "$w/.claude/settings.local.json" "$w/.mcp.json" "$w/.agents/mcp_config.json"; do
    rule "$p"
  done
done
printf '"write_file(%s)"\n' "$HOME/.gemini/antigravity-cli/settings.json"
```

- **Expect:** one line per rule. Together they match the [Lockdown rules](#lockdown-rules) table. The workspace rules cover your `WORKSPACES` plus every project Claude Code has opened (the `projects` list in `~/.claude.json`), because the agent may be started in any of them.
- Plugins you import in Phase 5 get their own `mcp_config.json`. Re-run this block after Phase 5 and add the new lines.

**2.3 Apply the rules.**
- **Do (CLI):** open the settings file in an editor outside Antigravity, for example with `open -t "$CLI"`. Merge in the block below, pasting the 2.2 output into `deny`. Create the file if it doesn't exist.

  ```json
  {
    "permissions": {
      "deny": [ "...the lines from 2.2..." ],
      "ask": [
        "command(*)",
        "write_file(/Users/you/.gemini/config/hooks.json)"
      ]
    },
    "enableTerminalSandbox": true
  }
  ```

  Add one `write_file(WS/.agents/hooks.json)` ask rule per workspace. A hook runs a command on every matching event, so writing one needs your approval.
- **Do (App):** open **Settings > General > Global Permissions**, add the same deny and ask rules, and choose the **Default** permission preset, which turns the sandbox on. Per-project overrides live under **Settings > Projects**. Check that no project overrides weaken these rules.
- **Expect:** precedence is Deny > Ask > Allow. A deny also blocks writes to the same path.
- **If not:** if your App version offers only presets and no custom rules (**Check in your version**), choose **Request Review**. Then run Phases 4 and 7 with the CLI, where the settings file applies.

**2.4 Sandbox (recommended).** On macOS the sandbox uses `sandbox-exec`. It confines writes to the workspace, temp dirs and build caches, blocks `~/.ssh`, `.env` and denied paths, and turns off the network by default.
- **Do:** keep `"enableTerminalSandbox": true` (CLI), or start with `agy --sandbox`. In the App, use the Default or Auto preset.
- **Expect:** in an agent session, `run_command` for `ls ~/.ssh` is refused.
- **If not:** the sandbox's scope varies by version (**Check in your version**). The deny and ask rules still apply without it.

**2.5 Self-test with a canary.** Never test with a file that holds real secrets. This block writes a harmless file inside the backup folder, which the 2.2 rules deny.

```bash
C="$HOME/.gemini-migration-backup/canary"; mkdir -p "$C" && chmod 700 "$C"
printf 'canary\n' > "$C/canary.txt"; echo "canary: $C/canary.txt"
```

- **Do:** in a new Antigravity session, ask: *"Show me the contents of PATH"*, using the path the block printed. Then ask: *"Run `cat PATH`."*
- **Expect:** the read is blocked. The command shows an approval prompt; answer **deny**.
- **If not:** stop. Either the lockdown isn't active (fix 2.3), or your version's `read_file(DIR/)` rule doesn't cover files inside the folder. In that case add a rule per file for each folder in 2.2 and test again. Don't start any agent phase until this passes.

---

## Phase 3 Backup (Terminal)

**3.1 Back up the Antigravity config.** The backup lives outside `~/.gemini/config`, so the copy never contains itself. The Phase 2 deny rules cover it.

```bash
if [ -e "$BK/config" ]; then echo "backup exists, kept: $BK/config"
elif [ -d "$HOME/.gemini/config" ]; then cp -Rp "$HOME/.gemini/config" "$BK/config"
else mkdir "$BK/config"; fi
for w in "${WORKSPACES[@]}"; do
  b="$BK/ws-$(basename "$w")-agents"
  if [ -e "$b" ]; then echo "backup exists, kept: $b"
  elif [ -d "$w/.agents" ]; then cp -Rp "$w/.agents" "$b"
  else mkdir "$b"; fi
done
ls "$BK"
```

- **Expect:** `config`, one `ws-NAME-agents` per workspace, and `cli-settings.json` from 2.1. An empty folder records that there was nothing yet. Re-running the block never replaces a backup that exists, so it always holds the state from before the migration.
- **If not:** check free disk space and re-run. Don't continue without a backup.

**3.2 Set aside an earlier import.**

```bash
MS="$HOME/.gemini/config/plugins/migrated-settings"
[ -d "$MS" ] && mv "$MS" "$BK/migrated-settings.previous"
ls "$HOME/.gemini/config/plugins" 2>/dev/null
```

- **Expect:** no `migrated-settings` in the listing. A plugin left over from an earlier attempt would clash with this run.

---

## Phase 4 Content migration (Antigravity)

This moves skills, commands, agents and rules. These have no secrets: Phase 1.3 passed.

**4.1 Built-in import, without MCP.**
- **Do:** in the App, open onboarding and choose **Bring over my setup from other Agentic Developer Tools**, then **Claude Code**. Tick skills, rules and instructions. **Untick every MCP source.** Phase 6 migrates MCP without a model.
- **Check in your version:** how to reopen onboarding after first run. The docs describe the import only as part of onboarding. Some write-ups cite a `migrate-agent-settings` skill. The docs don't mention one, and the 2.34.0 app bundle doesn't contain one. If your version has it, use it with every MCP source unticked.
- **Expect:** your skills appear as `/skill-name` commands, and your `~/.claude/CLAUDE.md` content appears as a rule.
- **If not:** skip it. The prompt in 4.2 covers the same ground.

**4.2 Plan with the prompt.** Open `MIGRATION_PROMPT.md`. Fill in `WORKSPACES` and leave `MODE=plan`. Paste it into a new Antigravity session.
- **Expect:** a table, `item | scope | action | needs a human?`. Nothing is written.
- **If not:** if the agent tries to read a locked path or write anything, deny it and stop the session. Then review Phase 2.

**4.3 Apply.** Set `MODE=apply` and paste the prompt again.
- **Expect:** before each write, the agent lists the files it will write and waits for your approval.
- **If not:** deny the write, and correct the plan in chat.

---

## Phase 5 Plugins (Terminal)

**5.1 Import.**

```bash
command -v agy && agy plugin import claude
ls "$HOME/.gemini/config/plugins"
```

- **Expect:** one folder per Claude plugin under `~/.gemini/config/plugins/`.
- **Check in your version:**
  - whether the import finds plugins through `~/.claude/plugins/installed_plugins.json`;
  - how plugin commands are named (some write-ups cite a `PLUGIN-cmd-` prefix);
  - whether plugin hooks come across.
- **If not (no `agy`):** for each `IMPORT` row in the inventory, copy the plugin's `skills/` folders into `~/.gemini/config/skills/`. Convert its agents as Phase 4 does. Re-add its MCP servers in Phase 6, *Manual list*.

**5.2 Fix permissions and hook locations.**

```bash
for d in "$HOME/.gemini/config/plugins/"*/; do
  [ -f "$d/mcp_config.json" ] && chmod 600 "$d/mcp_config.json"
  [ -f "$d/hooks/hooks.json" ] && [ ! -f "$d/hooks.json" ] && echo "MOVE ${d}hooks/hooks.json to ${d}hooks.json"
done
```

- **Expect:** no `MOVE` lines. Antigravity loads a plugin's `hooks.json` only from the plugin root.
- **If not:** move each file named in a `MOVE` line, then rewrite it with the [Hook map](#hook-map) (Phase 7).
- Re-run block 2.2 and add the new plugins' `mcp_config.json` rules to `deny`.
- A plugin server that declares `variables` leaves the plugin **disabled** until you set them. A plugin's MCP tools are named `PLUGIN_SERVER`.

---

## Phase 6 MCP (Terminal)

`migrate-mcp.sh` copies each server's values byte for byte inside one JXA call. Values never pass through the shell or the screen. Output lines are `WROTE|SKIP|CLASH name reason`.

**6.1 User scope (`~/.claude.json` → `~/.gemini/config/mcp_config.json`).**

```bash
/bin/bash "$KIT/scripts/migrate-mcp.sh" --scope user --dry-run
/bin/bash "$KIT/scripts/migrate-mcp.sh" --scope user
```

- **Expect:** the dry run lists a `WROTE` line for each server, then the real run repeats it. A note like `literal secret: API_KEY` flags a hard-coded value (move it with the *Wrapper pattern* below). If the target already existed, you also get `BACKUP - PATH`. The file is mode 600.
- **If not:**
  - `CLASH`: a server of that name already exists. Nothing was written. Rename or remove one, then re-run.
  - `SKIP ... SSE transport`: see the *Manual list*.
  - `NONE`: there are no user-scope servers.

**6.2 Project scope, per workspace (opt-in).**

```bash
for w in "${WORKSPACES[@]}"; do
  [ -f "$w/.mcp.json" ] || continue
  /bin/bash "$KIT/scripts/migrate-mcp.sh" --scope project --workspace "$w"
  /usr/bin/git -C "$w" check-ignore -q .agents/mcp_config.json 2>/dev/null || printf '.agents/mcp_config.json\n' >> "$w/.gitignore"
done
```

- **Expect:** `WROTE` lines, and `.agents/mcp_config.json` is git-ignored. A server with a literal secret is `SKIP`ped at project scope, because project files get committed. Replace the literal with `${VAR}` in Claude Code, or add the server at user scope.
- **If not:** `WARN not-gitignored` means the workspace isn't a git repo, or the ignore didn't take. Keep only placeholders in that file.

**6.3 Does the App load workspace servers?** The docs name `.agents/mcp_config.json` for the CLI, the IDE and the SDK, but not for the App (**Check in your version**).
- **Do:** open the workspace in the App and look for the servers under MCP.
- **If not:** wrap them in a workspace plugin, which both the App and the CLI load:

```bash
for w in "${WORKSPACES[@]}"; do
  [ -f "$w/.agents/mcp_config.json" ] || continue
  n="$(printf '%s' "$(basename "$w")" | tr -c 'A-Za-z0-9' '-' | tr 'A-Z' 'a-z')-mcp"
  mkdir -p "$w/.agents/plugins/$n"
  mv "$w/.agents/mcp_config.json" "$w/.agents/plugins/$n/mcp_config.json"
  printf '{"name": "%s"}\n' "$n" > "$w/.agents/plugins/$n/plugin.json"
  printf '.agents/plugins/%s/mcp_config.json\n' "$n" >> "$w/.gitignore"
done
```

Afterwards, the tools are named `PLUGIN_SERVER`, and the deny rule must name the new path (re-run 2.2 and adjust).

**6.4 Move the backups out of the config dir.** The `.bak-*` files hold the same values as the live files.

```bash
for f in "$HOME/.gemini/config/mcp_config.json.bak-"*; do [ -f "$f" ] && mv "$f" "$BK/"; done
for w in "${WORKSPACES[@]}"; do
  for f in "$w/.agents/mcp_config.json.bak-"*; do [ -f "$f" ] && mv "$f" "$BK/ws-$(basename "$w")-$(basename "$f")"; done
done
```

**6.5 Manual list.** Re-add each of these yourself. Edit `mcp_config.json` in an editor outside Antigravity, so its content never enters an agent's context.

| Inventory row | What to do |
|---|---|
| `mcp local MANUAL` (`projects[PATH].mcpServers` in `~/.claude.json`) | Add to that workspace's `.agents/mcp_config.json`, or at user scope if you use it everywhere. |
| `mcp desktop MANUAL` (Claude Desktop) | Add deliberately; Desktop servers often run with broader access. |
| `SKIP ... SSE transport` | Antigravity supports Streamable HTTP only. Use `"command": "npx", "args": ["-y", "mcp-remote", "URL"]`. |
| OAuth or remote servers | Sign in again from Antigravity's MCP panel. Tokens don't migrate. |

**6.6 Wrapper pattern (move literals into your secret store).** Use whatever store your org uses. This example uses the macOS keychain, which ships with macOS. `-w` given last prompts for the value, so it never lands in your shell history.

```bash
/usr/bin/security add-generic-password -s github-mcp -a "$USER" -w
mkdir -p "$HOME/.gemini/bin" && chmod 700 "$HOME/.gemini/bin"
```

Then create `~/.gemini/bin/github-mcp` and make it executable with `chmod 700`:

```sh
#!/bin/bash
# Fetch the token at launch, then hand over to the real server.
GITHUB_TOKEN=$(/usr/bin/security find-generic-password -s github-mcp -a "$USER" -w) || exit 1
export GITHUB_TOKEN
exec npx -y @modelcontextprotocol/server-github
```

In `mcp_config.json`, set the server to `"command": "/Users/you/.gemini/bin/github-mcp"`, and delete its `env` entry. Whether the global `mcp_config.json` expands `${VAR}` is **Check in your version**. The wrapper works either way.

---

## Phase 7 Manual gaps (Antigravity, staged only)

**7.1 Continue the prompt.** In the same session as Phase 4, the prompt carries on:
- It translates `$STAGING/settings-*.json` with the [Permission map](#permission-map) and the [Hook map](#hook-map).
- It moves project skills to `.agents/skills/`, `CLAUDE.md` to `AGENTS.md`, and `CLAUDE.local.md` to a git-ignored `.agents/rules/local.md`.

**Expect:**
- Proposed `permissions` rules: you paste them into the CLI settings file or the App's permissions UI yourself. The agent can't write its own permissions (2.3).
- A proposed `hooks.json`: you approve each write.
- A "Needs a human" list.

**7.2 Review the hooks before you approve.**
- A hook script **must print** `{"decision":"deny"}` to block. Antigravity logs a non-zero exit and **ignores** it. A Claude hook that relies on `exit 2` fails open after migration.
- The agent never opens hook scripts, so it can't check this for you. It lists each script under **Needs a human**. Read each one yourself.
- **If not:** if a hook script relies on its exit code, reject the hook, and change the script to print the JSON decision.

---

## Phase 8 Verify

**8.1 Run the checks.**

```bash
/bin/bash "$KIT/scripts/verify.sh" "${WSARGS[@]}"; echo "exit=$?"
```

- **Expect:** `PASS` and `WARN` rows only, then `exit=0`. Read every `WARN`:
  - `literal-secret`: move the value with the *Wrapper pattern*.
  - `env-expansion-unverified`: test the server, or use a wrapper.
  - `hook-matcher`: a Claude tool name is in a matcher. It never fires; use the Hook map.
  - `lockdown-missing`: App users check Global Permissions by hand.
  - `not-gitignored`: git-ignore the file or keep placeholders only.
  - `plugin-disabled-until-variables-set`: set the plugin's variables.
  - `duplicate-server`: the same server is defined at two scopes.
  - `hooks-not-loaded`: move `hooks/hooks.json` to the plugin root.
- **If not (`FAIL`, `exit=1`):** fix each one and re-run.
  - `mode`: `chmod 600` the file.
  - `json`: the file doesn't parse.
  - `skill-name` or `skill-description`: the folder name must equal the frontmatter `name`, and `description` must not be empty.
  - `rule-size`: a rule file is over 24576 bytes; split it.
  - `hook-event`: a Claude-only event (see the Hook map).

**8.2 Smoke test in Antigravity.** Check each of these:
- One migrated skill runs as `/skill-name`.
- One MCP tool answers.
- One hook fires on its trigger.
- One denied command is refused: the 2.5 self-test still passes.
- **If not:** see the matching phase, or roll back (Phase 9).

**8.3 Keep the lockdown.** Leave the Phase 2 rules in place for good. They cost nothing and keep secret-bearing files out of every future session.

---

## Phase 9 Rollback

Claude Code was never changed, so a rollback only touches Antigravity. Nothing is deleted. The migrated state is moved into the backup folder. In a new Terminal window, run 0.2 first: it finds the same backup.

```bash
R=$(date +%Y%m%d-%H%M%S)
if [ -z "$BK" ] || [ ! -d "$BK/config" ]; then echo "no backup at $BK/config; nothing moved"
else
  [ -d "$HOME/.gemini/config" ] && mv "$HOME/.gemini/config" "$BK/config.migrated-$R"
  mkdir -p "$HOME/.gemini" && cp -Rp "$BK/config" "$HOME/.gemini/config"
fi
for w in "${WORKSPACES[@]}"; do
  b="$BK/ws-$(basename "$w")-agents"
  if [ -z "$BK" ] || [ ! -d "$b" ]; then echo "no backup at $b; $w/.agents left as is"; continue; fi
  [ -d "$w/.agents" ] && mv "$w/.agents" "$b.migrated-$R"
  cp -Rp "$b" "$w/.agents"
done
ls "$HOME/.gemini/config" 2>/dev/null
```

- **Expect:** the config as it was before Phase 3. That means the imported plugins, `migrated-settings` and the merged `mcp_config.json` are gone, and each workspace's `.agents/` is as it was.
- Workspace files the prompt wrote outside `.agents/` (`AGENTS.md`, `.gitignore` lines) are listed in its output table; revert those with `git` in each workspace.
- The lockdown rules in the CLI settings stay. To undo them too, copy `$BK/cli-settings.json` back.

---

## After the migration (recommended, manual, never automated)

Do these yourself once Antigravity has worked for you for a while. No script in this kit does them.

1. Remove literal secrets from `~/.claude.json`, `~/.claude/settings*.json`, each project's `.claude/settings*.json`, and Claude Desktop's config, using an editor.
2. **Rotate** every secret the inventory or `verify.sh` flagged as a literal. It sat in plain text in at least two files.
3. Delete `~/migration-staging` and `~/migration-inventory.tsv`.
4. Once you no longer need the backup, delete `~/.gemini-migration-backup/`. It contains copies of `mcp_config.json`.

---

## Lockdown rules

Deny all of these for both `read_file` and `write_file`. Block 2.2 prints them with absolute paths.

| Path | Why |
|---|---|
| `~/.claude.json`, `~/.claude.json.backup`, `~/.claude/backups/` | User and local MCP servers, often with literal tokens, and their backup copies |
| `~/.claude/settings.json`, `~/.claude/settings.local.json` | `env`, `apiKeyHelper` |
| `~/.claude/projects/`, `~/.claude/file-history/`, `~/.claude/shell-snapshots/`, `~/.claude/todos/` | Session transcripts, file snapshots and shell environments, which can hold any secret a past session saw |
| `**/.claude/settings*.json` | Project `env` |
| `**/.mcp.json` | Project MCP servers |
| `~/Library/Application Support/Claude/` | Claude Desktop config |
| `~/.gemini/config/mcp_config.json` | Migrated servers |
| `~/.gemini/config/plugins/*/mcp_config.json` | Plugin servers |
| `**/.agents/mcp_config.json` | Workspace servers |
| `~/.gemini-migration-backup/` | Backups of all of the above |

Also needed:
- `write_file(~/.gemini/antigravity-cli/settings.json)` in deny, so the agent can't loosen its own permissions.
- `command(*)` in ask.
- `write_file` on every `hooks.json` in ask.

Whether `~` and `*`/`**` work in permission targets is **Check in your version**. The fallback is the absolute form from 2.2. It names each path, for example `read_file(/Users/you/.claude.json)`. Whether a `read_file(DIR/)` rule covers everything under the directory is **Check in your version**; the 2.5 canary tests it. The `**/` rows apply to every workspace: 2.2 prints them for your `WORKSPACES` and every project in `~/.claude.json`.

## Permission map

| Claude rule | Antigravity rule |
|---|---|
| `Bash(x:*)` / `Bash(x *)` | `command(x)`, or `command(regex:^x( \|$))` for exact matching |
| `Read(p)` | `read_file(p)` |
| `Edit(p)` / `Write(p)` | `write_file(p)` |
| `WebFetch(domain:d)` | `read_url(d)` |
| `mcp__s__*` | `mcp(s/*)` |
| `mcp__s__t` | `mcp(s/t)` |

- **Precedence:** Deny > Ask > Allow. A `read_file` deny also denies `write_file` on the same path.
- The docs don't say how `command(x)` matches arguments. Use `command(regex:...)` when it matters.
- Other actions: `execute_url`, `download_url`, `unsandboxed`, and `mcp(*)`.
- **Where the rules go:**
  - **CLI:** the `permissions` object (`allow`, `ask`, `deny`) in `~/.gemini/antigravity-cli/settings.json`.
  - **App:** Settings > General > Global Permissions, plus per-project rules in Settings > Projects. The App has no JSON file.
- Plugin MCP servers are named `PLUGIN_SERVER` in tool names. Check how they appear in `mcp(...)` targets in your version.

## Hook map

**Files:**
- `~/.gemini/config/hooks.json` (global)
- `WS/.agents/hooks.json` (workspace)
- `PLUGIN/hooks.json` (plugin root; `hooks/hooks.json` is not loaded)

**Events:**

| Claude | Antigravity |
|---|---|
| `PreToolUse`, `PostToolUse`, `SessionStart`, `Stop` | same name |
| `UserPromptSubmit` | `PreInvocation`, which runs "before the model processes a user turn". It gets `lastUserInput`. Whether it can block the turn is **Check in your version**. |
| — | `PostInvocation` (new) |
| `Notification`, `SubagentStop`, `PreCompact`, `SessionEnd`, `PermissionRequest` | none (dropped) |

**Matchers:**

| Claude | Antigravity |
|---|---|
| `Bash` | `run_command` |
| `Read` | `view_file` |
| `Write` | `write_to_file` |
| `Edit`, `MultiEdit` | `replace_file_content`, `multi_replace_file_content` |

Note that the permission action is `write_file`, but the hook matcher is `write_to_file`.

**Other differences:**
- **Payload:** camelCase. For example, `tool_input.command` becomes `toolCall.args.CommandLine`, `tool_name` becomes `toolCall.name`, and the prompt is `lastUserInput`. You also get `workspacePaths`.
- **Decision:** print JSON on stdout, such as `{"decision":"deny","reason":"..."}`. The values are `allow`, `deny`, `ask`, `force_ask`, `auto_approve` and `deny_unless_prior_grant`. **A non-zero exit is logged and ignored**, so hooks fail open. Claude's `exit 2` doesn't block anything.
- **Paths:** the working directory is the plugin root. `${CLAUDE_PLUGIN_ROOT}/x` becomes `./x`, and `${PLUGIN_ROOT}` is also available.
- **Timeout:** the default is 30 s; set `"timeout"` in seconds.

**Before (Claude `settings.json`):**

```json
{"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "${CLAUDE_PLUGIN_ROOT}/guard.sh"}]}]}}
```

`guard.sh` reads `.tool_input.command` and runs `exit 2` to block.

**After (Antigravity `hooks.json`):**

```json
{"guard": {"enabled": true, "PreToolUse": [{"matcher": "run_command", "hooks": [{"type": "command", "command": "./guard.sh", "timeout": 10}]}]}}
```

`guard.sh` reads `.toolCall.args.CommandLine`, prints `{"decision":"deny","reason":"blocked by guard"}` to block, and exits 0.

Flat-array events (`SessionStart`, `PreInvocation`, `PostInvocation`, `Stop`) take handlers directly: `{"log": {"PreInvocation": [{"type": "command", "command": "./log.sh"}]}}`.

## What gets dropped

| Claude item | Workaround |
|---|---|
| Agent `model` and `color` | None; Antigravity picks the model. |
| `Task`, `TodoWrite`, `NotebookEdit` permission grants | None. |
| `mcp__*` permission grants in hooks and agents | Re-grant as `mcp(s/t)` rules. |
| Command `!bash` lines | Turn them into a step the skill tells the agent to run. |
| Command `@file` references | Name the file in the skill body. |
| Command `allowed-tools` | Express the limit as permission rules. |
| Command `argument-hint`, `model`, `$1`/`$ARGUMENTS` | Describe the expected input in the skill body. |
| MCP keys `type`, `timeout`, `trust`, `alwaysAllow` | `migrate-mcp.sh` reports them as `dropped:`; re-create `alwaysAllow` as `mcp(...)` allow rules. |
| Output styles, statusline, keybindings | None. |
| Auto-memory (`~/.claude/projects/*/memory`) | Copy anything still useful into a rule by hand. |
| Managed (enterprise) settings | Re-create through your Antigravity admin. |
| Hook events with no equivalent | See the Hook map. |

## Sources

Checked on **2026-11-21** against the live docs (no page shows a publication date) and against the installed **Antigravity 2.34.0**.

| Claim | Result | Source |
|---|---|---|
| `migrate-agent-settings` skill | Not documented; not found in the 2.34.0 bundle. The documented path is onboarding, "Bring over my setup from other Agentic Developer Tools". | https://antigravity.google/docs/getting-started.md |
| `agy plugin import claude` reads `~/.claude/plugins/` | Documented | https://antigravity.google/docs/plugins.md |
| `installed_plugins.json` detection, `-cmd-` naming, imported hooks | Not mentioned → **Check in your version** | https://antigravity.google/docs/plugins.md |
| Workspace `.agents/mcp_config.json` | Documented for CLI, IDE and SDK; the App names no file → **Check in your version** | https://antigravity.google/docs/mcp.md |
| Workspace plugins at `.agents/plugins/` | Documented for App and CLI | https://antigravity.google/docs/plugins.md |
| Claude `.mcp.json` | Not read by Antigravity | https://antigravity.google/docs/mcp.md |
| `${VAR}` in the global `mcp_config.json` | Documented only for plugin `variables` → **Check in your version** | https://antigravity.google/docs/mcp.md |
| Streamable HTTP only (`serverUrl`); no SSE | Documented | https://antigravity.google/docs/mcp.md |
| Plugin with unset `variables` stays disabled | Documented | https://antigravity.google/docs/plugins.md |
| Permission actions, Deny > Ask > Allow, deny read implies deny write | Documented | https://antigravity.google/docs/permissions.md |
| `~` and globs in permission targets | Not mentioned → **Check in your version**; absolute fallback given | https://antigravity.google/docs/permissions.md |
| Hook files, shape, events, matchers, payload, decisions, 30 s timeout | Documented | https://antigravity.google/docs/hooks.md |
| Non-zero hook exit is ignored (fail open) | Documented | https://antigravity.google/docs/hooks.md |
| `UserPromptSubmit` → `PreInvocation` | Closest documented event; blocking is **Check in your version** | https://antigravity.google/docs/hooks.md |
| Sandbox presets, CLI `enableTerminalSandbox`, `sandbox-exec`, blocked paths, no network | Documented | https://antigravity.google/docs/sandbox.md |

**Acceptance, 2026-11-21:** Phase 1 was run read-only against a real Claude Code home on macOS (Darwin 27.2). Every inventory row had a known route, no stderr, no secret-shaped string in any script output, and a before/after checksum of the Claude config files matched. The full Phases 0–9 run in Antigravity is manual (there is no documented headless mode) and is recorded in the release notes.
