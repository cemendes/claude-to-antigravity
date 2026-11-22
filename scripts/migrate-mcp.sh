#!/bin/bash
# Convert Claude Code MCP servers into an Antigravity mcp_config.json.
# Parsing, merging and writing happen inside one JXA call: server values
# (including any literal secrets) never pass through shell variables or the
# terminal. Output is one line per server, key names only:
#   WROTE|SKIP|CLASH<TAB>server<TAB>reason
# Exit 1 on any CLASH (nothing is written) or unreadable JSON; 2 on usage.
# Usage: migrate-mcp.sh --scope user|project [--home DIR] [--workspace DIR]
#                       [--gemini DIR] [--dry-run]
LIB="$(cd "$(dirname "$0")" && pwd)/lib"
. "$LIB/json.sh"
H="$HOME"; SCOPE=""; W=""; G=""; DRY=0
usage() { echo "usage: migrate-mcp.sh --scope user|project [--home DIR] [--workspace DIR] [--gemini DIR] [--dry-run]" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --scope) SCOPE="$2"; shift 2 ;;
    --home) H="$2"; shift 2 ;;
    --workspace) W=$(abs_dir "$2"); shift 2 ;;
    --gemini) G="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    *) usage ;;
  esac
done
H="${H%/}"
case "$SCOPE" in
  user) SRC="$H/.claude.json"; BASE="$H"; G="${G:-$H/.gemini/config}"; DIR="${G%/}" ;;
  project) [ -n "$W" ] && [ -d "$W" ] || usage
           SRC="$W/.mcp.json"; BASE="$W"; DIR="$W/.agents" ;;
  *) usage ;;
esac
TGT="$DIR/mcp_config.json"
umask 077
mode=write; [ "$DRY" -eq 1 ] && mode=dry
if [ "$mode" = write ] && [ ! -d "$DIR" ]; then mkdir -p "$DIR" || exit 1; fi
TMP="$TGT.tmp.$$"
trap 'rm -f "$TMP"' EXIT

res=$(json_run 'function run(a) {
  var mode = a[0], scope = a[1], src = a[2], tgt = a[3], base = a[4], home = a[5], tmp = a[6];
  var KEEP = ["command", "args", "env", "cwd", "headers", "disabled"];
  function absPath(p) {
    if (p === "~" || p.indexOf("~/") === 0) p = home + p.slice(1);
    else if (p.charAt(0) !== "/") p = base + "/" + p;
    var out = [];
    p.split("/").forEach(function (c) {
      if (c === "" || c === ".") return;
      if (c === "..") out.pop(); else out.push(c);
    });
    return "/" + out.join("/");
  }
  function isObj(x) { return x !== null && typeof x === "object" && !Array.isArray(x); }
  var s = readJSON(src);
  if (s !== undefined && !isObj(s)) throw new Error("invalid JSON: " + src);
  var servers = (s && isObj(s.mcpServers)) ? s.mcpServers : {};
  var names = Object.keys(servers);
  if (!names.length) return "OK\nNONE\t-\tno mcpServers in " + src;
  var t = readJSON(tgt), existed = t !== undefined;
  if (!existed) t = {};
  if (!isObj(t) || (t.mcpServers !== undefined && !isObj(t.mcpServers))) throw new Error("invalid JSON: " + tgt);
  if (!t.mcpServers) t.mcpServers = {};
  var lines = [], clash = false, wrote = 0;
  names.forEach(function (n) {
    var v = servers[n];
    if (!isObj(v)) { lines.push("SKIP\t" + n + "\tnot an object"); return; }
    var url = v.url || v.serverUrl;
    if (v.type === "sse" || (typeof url === "string" && /\/sse\/?$/.test(url))) {
      lines.push("SKIP\t" + n + "\tSSE transport; Antigravity supports Streamable HTTP only"); return;
    }
    if (!v.command && !url) { lines.push("SKIP\t" + n + "\tno command or url"); return; }
    var literal = [];
    ["env", "headers"].forEach(function (k) {
      if (isObj(v[k])) Object.keys(v[k]).forEach(function (key) { if (!isPlaceholder(v[k][key])) literal.push(key); });
    });
    if (scope === "project" && literal.length) {
      lines.push("SKIP\t" + n + "\tliteral secret at project scope: " + literal.join(",") + "; use ${VAR} or move to user scope"); return;
    }
    if (Object.prototype.hasOwnProperty.call(t.mcpServers, n)) {
      lines.push("CLASH\t" + n + "\talready in " + tgt); clash = true; return;
    }
    var o = {}, dropped = [];
    Object.keys(v).forEach(function (k) {
      if (k === "url" || k === "serverUrl") o.serverUrl = url;
      else if (k === "cwd" && typeof v.cwd === "string") o.cwd = absPath(v.cwd);
      else if (KEEP.indexOf(k) >= 0) o[k] = v[k];
      else if (k !== "type") dropped.push(k);
    });
    var note = o.serverUrl ? "http" : "stdio";
    if (literal.length) note += "; literal secret: " + literal.join(",");
    if (dropped.length) note += "; dropped: " + dropped.join(",");
    t.mcpServers[n] = o; wrote++;
    lines.push("WROTE\t" + n + "\t" + note);
  });
  if (clash) return "CLASH\n" + lines.join("\n");
  if (mode === "write" && wrote) {
    var text = $.NSString.alloc.initWithUTF8String(JSON.stringify(t, null, 2) + "\n");
    if (!text.writeToFileAtomicallyEncodingError(tmp, false, $.NSUTF8StringEncoding, null)) throw new Error("cannot write " + tmp);
  }
  return (existed && wrote ? "OK-BACKUP" : "OK") + "\n" + lines.join("\n");
}' "$mode" "$SCOPE" "$SRC" "$TGT" "$BASE" "$H" "$TMP" 2>&1)
rc=$?
if [ $rc -ne 0 ]; then
  case "$res" in
    *"invalid JSON: "*) printf 'ERROR\t-\tinvalid JSON: %s\n' "${res#*invalid JSON: }" | sed 's/ (-[0-9]*)$//' >&2 ;;
    *) printf 'ERROR\t-\tconversion failed\n' >&2 ;;
  esac
  exit 1
fi
status=${res%%$'\n'*}
printf '%s\n' "${res#*$'\n'}"
[ "$status" = CLASH ] && { echo "migrate-mcp: name clash, nothing written; rename or remove the server in $TGT" >&2; exit 1; }
if [ "$mode" = write ] && [ -f "$TMP" ]; then
  if [ "$status" = OK-BACKUP ]; then
    bak="$TGT.bak-$(date +%Y%m%d-%H%M%S)"
    cp -p "$TGT" "$bak" && chmod 600 "$bak" || exit 1
    printf 'BACKUP\t-\t%s\n' "$bak"
  fi
  mv -f "$TMP" "$TGT" && chmod 600 "$TGT" || exit 1
fi
if [ "$SCOPE" = project ]; then
  rel=".agents/mcp_config.json"
  if [ -e "$W/.git" ] && /usr/bin/xcrun --find git >/dev/null 2>&1; then
    /usr/bin/git -C "$W" check-ignore -q "$rel" 2>/dev/null; g=$?
    if [ $g -eq 1 ]; then printf 'WARN\tnot-gitignored\t%s\n' "$rel"
    elif [ $g -ne 0 ]; then printf 'WARN\tgitignore-unchecked\t%s\n' "$rel"; fi
  else
    printf 'WARN\tgitignore-unchecked\t%s\n' "$rel"
  fi
fi
exit 0
