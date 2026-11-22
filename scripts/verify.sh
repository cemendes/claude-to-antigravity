#!/bin/bash
# Read-only checks of a migrated Antigravity setup. Prints key, server and file
# names only, never values. Output: PASS|WARN|FAIL<TAB>check<TAB>detail
# Exit 1 on any FAIL.
# Usage: verify.sh [--gemini DIR] [--workspace DIR]...
LIB="$(cd "$(dirname "$0")" && pwd)/lib"
. "$LIB/json.sh"
G="$HOME/.gemini/config"; WS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --gemini) G="$2"; shift 2 ;;
    --workspace) WS[${#WS[@]}]=$(abs_dir "$2"); shift 2 ;;
    *) echo "usage: verify.sh [--gemini DIR] [--workspace DIR]..." >&2; exit 2 ;;
  esac
done
G="${G%/}"
CLI="$(dirname "$G")/antigravity-cli/settings.json"
MAX=24576
OUT=""
emit() { OUT="$OUT$1	$2	$3
"; }

# Files handed to the JSON checker as role<TAB>path pairs.
J=()
add() { [ -f "$2" ] && { J[${#J[@]}]="$1"; J[${#J[@]}]="$2"; }; }
mcp_mode() {
  [ -f "$1" ] || return
  if [ "$(stat -f %Lp "$1")" = 600 ]; then emit PASS mode "$1"; else emit FAIL mode "$1"; fi
}
add global "$G/mcp_config.json"; mcp_mode "$G/mcp_config.json"
add hooks "$G/hooks.json"
for d in "$G"/plugins/*/; do
  [ -d "$d" ] || continue; d="${d%/}"
  p=$(basename "$d")
  add "plugin:$p" "$d/mcp_config.json"; mcp_mode "$d/mcp_config.json"
  add hooks "$d/hooks.json"
  add "manifest:$p" "$d/plugin.json"
  [ -f "$d/hooks/hooks.json" ] && [ ! -f "$d/hooks.json" ] && emit WARN hooks-not-loaded "$p (move hooks/hooks.json to the plugin root)"
done
for w in "${WS[@]}"; do
  add ws "$w/.agents/mcp_config.json"; mcp_mode "$w/.agents/mcp_config.json"
  add hooks "$w/.agents/hooks.json"
  if [ -f "$w/.agents/mcp_config.json" ]; then
    s=$(git_ignore_state "$w" .agents/mcp_config.json)
    [ "$s" = ignored ] || emit WARN "$s" "$w/.agents/mcp_config.json"
  fi
done
if [ -f "$CLI" ]; then add cli "$CLI"; else emit WARN lockdown-missing "$CLI not found (App users: check Global Permissions by hand)"; fi

if [ ${#J[@]} -gt 0 ]; then
  res=$(json_run 'function run(a) {
    var out = [], servers = {}, vars = {};
    var CLAUDE_ONLY = ["UserPromptSubmit", "Notification", "SubagentStop", "PreCompact", "SessionEnd", "PermissionRequest"];
    var KNOWN = ["PreToolUse", "PostToolUse", "SessionStart", "Stop", "PreInvocation", "PostInvocation"];
    var CLAUDE_TOOLS = ["Bash", "Read", "Edit", "Write", "MultiEdit", "Glob", "Grep", "LS", "WebFetch", "WebSearch", "Task", "NotebookEdit", "TodoWrite"];
    function isObj(x) { return x !== null && typeof x === "object" && !Array.isArray(x); }
    function literals(v) {
      var l = [];
      ["env", "headers"].forEach(function (k) {
        if (isObj(v[k])) Object.keys(v[k]).forEach(function (key) {
          var x = v[k][key];
          if (typeof x === "string" && x !== "" && !isPlaceholder(x)) l.push(key);
        });
      });
      return l;
    }
    for (var i = 0; i < a.length; i += 2) {
      var role = a[i], p = a[i + 1], d;
      try { d = readJSON(p); } catch (e) { out.push("FAIL\tjson\t" + p); continue; }
      if (!isObj(d)) { out.push("FAIL\tjson\t" + p); continue; }
      if (role === "global" || role === "ws" || role.indexOf("plugin:") === 0) {
        var s = isObj(d.mcpServers) ? d.mcpServers : {};
        Object.keys(s).forEach(function (n) {
          var v = s[n];
          if (!isObj(v)) { out.push("FAIL\tmcp-server\t" + n + " is not an object in " + p); return; }
          var l = literals(v);
          if (l.length) out.push("WARN\tliteral-secret\t" + n + " " + l.join(",") + " in " + p + " (move to your secret store)");
          if (role === "global" && /\$\{/.test(JSON.stringify(v))) out.push("WARN\tenv-expansion-unverified\t" + n + " (confirm ${VAR} expands, or use a wrapper)");
          if (role !== "ws") (servers[n] = servers[n] || []).push(role === "global" ? "global" : role);
          if (role.indexOf("plugin:") === 0 && isObj(v.variables) && Object.keys(v.variables).length && !vars[role]) {
            vars[role] = 1; out.push("WARN\tplugin-disabled-until-variables-set\t" + role.slice(7));
          }
        });
      } else if (role === "hooks") {
        // Documented shape: {"<hook-name>": {"enabled"?: bool, "<Event>": [...]}}.
        // A Claude-style {"hooks": {...}} is read as a hook named "hooks".
        Object.keys(d).forEach(function (name) {
        var h = isObj(d[name]) ? d[name] : {};
        Object.keys(h).forEach(function (ev) {
          if (ev === "enabled") return;
          if (CLAUDE_ONLY.indexOf(ev) >= 0) out.push("FAIL\thook-event\t" + p + ": " + ev + " has no Antigravity equivalent");
          else if (KNOWN.indexOf(ev) < 0) out.push("WARN\thook-event-unknown\t" + p + ": " + ev);
          (Array.isArray(h[ev]) ? h[ev] : []).forEach(function (e) {
            if (!isObj(e) || typeof e.matcher !== "string") return;
            e.matcher.split("|").forEach(function (m) {
              if (CLAUDE_TOOLS.indexOf(m) >= 0 || m.indexOf("mcp__") === 0)
                out.push("WARN\thook-matcher\t" + p + ": " + ev + " matcher " + m + " is a Claude tool name (see Hook map)");
            });
          });
        });
        });
      } else if (role.indexOf("manifest:") === 0) {
        // Parsed for JSON validity only; variables are declared per server in mcp_config.json.
      } else if (role === "cli") {
        var deny = (isObj(d.permissions) && Array.isArray(d.permissions.deny)) ? d.permissions.deny : [];
        function covers(t) { return deny.some(function (x) { return typeof x === "string" && x.indexOf(t) >= 0; }); }
        if (covers(".claude.json") && covers("mcp_config.json")) out.push("PASS\tlockdown\t" + p);
        else out.push("WARN\tlockdown-missing\t" + p + " (deny read_file on .claude.json and mcp_config.json)");
      }
    }
    Object.keys(servers).forEach(function (n) {
      if (servers[n].length > 1) out.push("WARN\tduplicate-server\t" + n + " (" + servers[n].join(", ") + ")");
    });
    return out.join("\n");
  }' "${J[@]}" 2>/dev/null) || res="FAIL	json	checker failed"
  [ -n "$res" ] && OUT="$OUT$res
"
fi

# Skills: folder name must equal frontmatter name; description must be non-empty.
nsk=0
skill() {
  local f="$1" dir fm name desc
  [ -f "$f" ] || return
  dir=$(basename "$(dirname "$f")")
  if [ "$(head -n 1 "$f")" != "---" ]; then emit FAIL skill-name "$dir (no frontmatter)"; return; fi
  fm=$(sed -n '2,/^---$/p' "$f")
  name=$(printf '%s\n' "$fm" | sed -n 's/^name:[[:space:]]*//p' | head -n 1 | sed -e 's/[[:space:]]*$//' -e 's/^["'"'"']//' -e 's/["'"'"']$//')
  desc=$(printf '%s\n' "$fm" | sed -n 's/^description:[[:space:]]*//p' | head -n 1 | sed 's/[[:space:]]*$//')
  [ "$name" = "$dir" ] || { emit FAIL skill-name "$dir (frontmatter name: ${name:-missing})"; return; }
  [ -n "$desc" ] && [ "$desc" != '""' ] && [ "$desc" != "''" ] || { emit FAIL skill-description "$dir"; return; }
  nsk=$((nsk+1))
}
for f in "$G"/skills/*/SKILL.md "$G"/plugins/*/skills/*/SKILL.md; do skill "$f"; done
for w in "${WS[@]}"; do for f in "$w"/.agents/skills/*/SKILL.md; do skill "$f"; done; done
emit PASS skills "$nsk valid"

# Rules: each file at most 24576 bytes.
nr=0
rule() {
  [ -f "$1" ] || return
  if [ "$(stat -f %z "$1")" -gt $MAX ]; then emit FAIL rule-size "$1"; else nr=$((nr+1)); fi
}
for f in "$G"/rules/*.md; do rule "$f"; done
for w in "${WS[@]}"; do rule "$w/AGENTS.md"; for f in "$w"/.agents/rules/*.md; do rule "$f"; done; done
emit PASS rules "$nr within $MAX bytes"

printf '%s' "$OUT"
printf '%s' "$OUT" | grep -q '^FAIL' && exit 1
exit 0
