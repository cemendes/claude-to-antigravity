#!/bin/bash
# Read-only inventory of Claude Code configuration, with the migration route
# for each item. Prints names and counts only, never values.
# Usage: inventory.sh [--home DIR] [--workspace DIR]...
# Output (TSV): category  scope  name  route  note
LIB="$(cd "$(dirname "$0")" && pwd)/lib"
. "$LIB/json.sh"
H="$HOME"; WS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --home) H="$2"; shift 2 ;;
    --workspace) WS[${#WS[@]}]=$(abs_dir "$2"); shift 2 ;;
    *) echo "usage: inventory.sh [--home DIR] [--workspace DIR]..." >&2; exit 2 ;;
  esac
done
H="${H%/}"
row() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5"; }

# agy: ok, broken (dangling link or fails to run) or missing.
AGY=missing
IFS=: ; for p in $PATH; do
  [ -n "$p" ] || continue
  if [ -L "$p/agy" ] && [ ! -e "$p/agy" ]; then AGY=broken; break; fi
  if [ -x "$p/agy" ]; then
    if "$p/agy" --version >/dev/null 2>&1; then AGY=ok; else AGY=broken; fi
    break
  fi
done; unset IFS
PLUGIN_ROUTE=MANUAL; [ "$AGY" = ok ] && PLUGIN_ROUTE=IMPORT

WSL=()
while IFS= read -r l; do [ -n "$l" ] && WSL[${#WSL[@]}]="$l"; done <<EOF2
$(list_workspaces "$H" "${WS[@]}")
EOF2

json_rows() {
  json_run 'function run(a) {
  var h = a[0], plugRoute = a[1], wss = a.slice(2), out = [];
  function L(c, s, n, r, note) { out.push([c, s, n, r, note || ""].join("\t")); }
  function safe(p) { try { return readJSON(p); } catch (e) { L("other", "host", p, "MANUAL", "invalid JSON, fix by hand"); } }
  function secretKeys(s) {
    var k = [];
    ["env", "headers"].forEach(function (f) {
      var o = s[f];
      if (o && typeof o === "object") Object.keys(o).forEach(function (x) { if (!isPlaceholder(o[x])) k.push(x); });
    });
    return k;
  }
  function mcp(servers, scope, where) {
    if (!servers || typeof servers !== "object") return;
    Object.keys(servers).forEach(function (n) {
      var s = servers[n] || {}, notes = [], route = (scope === "user" || scope === "project") ? "SCRIPT" : "MANUAL";
      var u = String(s.url || s.serverUrl || "");
      if (s.type === "sse" || /\/sse\/?$/.test(u)) { route = "MANUAL"; notes.push("SSE transport unsupported, needs Streamable HTTP"); }
      var k = secretKeys(s);
      if (k.length) { notes.push("literal secret: " + k.join(",")); if (scope === "project") route = "MANUAL"; }
      if (scope === "local") notes.push("private to " + where + "; recreate by hand");
      if (scope === "desktop") notes.push("Claude Desktop config");
      if (scope === "project") notes.push(where);
      L("mcp", scope, n, route, notes.join("; "));
    });
  }
  function settings(p, scope, label) {
    var s = safe(p); if (!s || typeof s !== "object") return;
    var mapped = ["PreToolUse", "PostToolUse", "SessionStart", "Stop"];
    Object.keys(s.hooks || {}).forEach(function (e) { L("hooks", scope, e, mapped.indexOf(e) >= 0 ? "AGENT" : "MANUAL", label); });
    var pm = s.permissions || {};
    Object.keys(pm).forEach(function (k) {
      if (["allow", "ask", "deny"].indexOf(k) >= 0) L("permissions", scope, k, "AGENT", (pm[k] || []).length + " rules; " + label);
      else L("other", scope, "permissions." + k, "NONE", label);
    });
    Object.keys(s.env || {}).forEach(function (k) { L("env", scope, k, "MANUAL", "use your secret store wrapper; " + label); });
    Object.keys(s).forEach(function (k) { if (["hooks", "permissions", "env"].indexOf(k) < 0) L("other", scope, k, "NONE", label); });
  }
  var cj = safe(h + "/.claude.json") || {};
  mcp(cj.mcpServers, "user");
  var pr = cj.projects || {};
  Object.keys(pr).forEach(function (p) { mcp((pr[p] || {}).mcpServers, "local", p); });
  wss.forEach(function (w) { var m = safe(w + "/.mcp.json"); if (m) mcp(m.mcpServers, "project", w); });
  var dc = safe(h + "/Library/Application Support/Claude/claude_desktop_config.json");
  if (dc) mcp(dc.mcpServers, "desktop");
  settings(h + "/.claude/settings.json", "user", "settings.json");
  settings(h + "/.claude/settings.local.json", "user", "settings.local.json");
  wss.forEach(function (w) {
    settings(w + "/.claude/settings.json", "project", w + "/.claude/settings.json");
    settings(w + "/.claude/settings.local.json", "project", w + "/.claude/settings.local.json");
  });
  var ip = safe(h + "/.claude/plugins/installed_plugins.json");
  if (ip && ip.plugins) Object.keys(ip.plugins).forEach(function (k) {
    L("plugin", "user", k.split("@")[0], plugRoute, plugRoute === "IMPORT" ? "agy plugin import" : "import once agy works");
  });
  return out.join("\n");
}' "$H" "$PLUGIN_ROUTE" "${WSL[@]}"
}

# content <base dir> <scope> <route>: skills, commands, agents under base.
content() {
  local b="$1" s="$2" r="$3" d f n note
  for d in "$b"/skills/*/; do
    [ -f "$d/SKILL.md" ] && row skill "$s" "$(basename "$d")" "$r" ""
  done
  if [ -d "$b/commands" ]; then
    find "$b/commands" -type f -name '*.md' | sort | while IFS= read -r f; do
      n=${f#"$b/commands/"}; n=${n%.md}; note=""
      grep -q '!`' "$f" && note='!bash: becomes an explicit step'
      grep -q '\$ARGUMENTS' "$f" && note="${note:+$note; }\$ARGUMENTS"
      row command "$s" "$n" "$r" "$note"
    done
  fi
  if [ -d "$b/agents" ]; then
    find "$b/agents" -type f -name '*.md' | sort | while IFS= read -r f; do
      n=${f#"$b/agents/"}; n=${n%.md}; note=""
      grep -qE '^model:' "$f" && note="model dropped"
      grep -E '^tools:' "$f" | grep -qw Task && note="${note:+$note; }Task dropped"
      row agent "$s" "$n" "$r" "$note"
    done
  fi
}
rules() { # file scope route
  local note=""
  [ -f "$1" ] || return 0
  grep -qE '(^|[[:space:]])@[^[:space:]]+' "$1" && note="@import"
  grep -qwE 'Bash|Read|Edit|Write|Grep|Glob|Task|WebFetch|TodoWrite' "$1" && note="${note:+$note; }names Claude tools"
  row rules "$2" "$(basename "$1")" "$3" "$note"
}

rows=$({
  json_rows 2>/dev/null
  content "$H/.claude" user SKILL
  rules "$H/.claude/CLAUDE.md" user SKILL
  [ -n "$(ls -A "$H/.claude/output-styles" 2>/dev/null)" ] && row other user output-styles NONE "no Antigravity equivalent"
  for w in "${WSL[@]}"; do
    content "$w/.claude" project AGENT
    rules "$w/CLAUDE.md" project AGENT
    rules "$w/CLAUDE.local.md" project AGENT
    rules "$w/.claude/CLAUDE.md" project AGENT
  done
} | grep -v "^$")
if [ -n "$rows" ]; then printf '%s\n' "$rows"; else row - - "none found" NONE "no Claude Code configuration found"; fi
row tool host agy - "$AGY"
