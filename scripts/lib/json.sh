#!/bin/bash
# JSON helpers built on JavaScript for Automation (ships with every macOS).
# File paths travel in argv; parse errors are replaced with a generic message
# so no file content can reach the terminal.
JSON_LIB_JS='
function isPlaceholder(v) {
  return typeof v === "string" && /^(Bearer )?\$\{[A-Za-z_][A-Za-z0-9_]*\}$/.test(v);
}
function fileExists(p) { return $.NSFileManager.defaultManager.fileExistsAtPath(p); }
function readJSON(p) {
  var t = ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(p, $.NSUTF8StringEncoding, null));
  if (t === undefined || t === null) {
    if (fileExists(p)) throw new Error("invalid JSON: " + p);
    return undefined;
  }
  try { return JSON.parse(t); } catch (e) { throw new Error("invalid JSON: " + p); }
}
// Mirrors SECRET_PATTERNS in patterns.sh, plus credentials in a URL.
var SECRET_RES = [/gh[pousr]_[A-Za-z0-9]{20,}/, /AKIA[0-9A-Z]{16}/, /-----BEGIN [A-Z ]*PRIVATE KEY-----/,
  /xox[abposr]-/, /AIza[0-9A-Za-z_-]{35}/, /[Bb]earer [A-Za-z0-9._-]{20,}/,
  /(api[_-]?key|secret|token|password)["\x27 ]*[:=]["\x27 ]*[^"\x27 $\{]{12,}/i,
  /:\/\/[^\/@\s:]+:[^\/@\s]+@/, /[?&](api[_-]?key|key|token|secret|password|access_token|auth)=[^$&\s]/i];
function looksSecret(x) {
  return typeof x === "string" && !isPlaceholder(x) && SECRET_RES.some(function (r) { return r.test(x); });
}
// literalFields(server): env/headers keys holding a non-placeholder value, then
// "args", "url", "serverUrl" or "command" when that field holds a secret-shaped string.
function literalFields(v) {
  var out = [];
  ["env", "headers"].forEach(function (f) {
    var o = v[f];
    if (o && typeof o === "object") Object.keys(o).forEach(function (k) {
      if (typeof o[k] === "string" && o[k] !== "" && !isPlaceholder(o[k])) out.push(k);
    });
  });
  if (Array.isArray(v.args) && v.args.some(looksSecret)) out.push("args");
  ["url", "serverUrl", "command"].forEach(function (f) { if (looksSecret(v[f])) out.push(f); });
  return out;
}
'
# json_run <program defining run(argv)> [args...]
json_run() {
  local prog="$1"; shift
  /usr/bin/osascript -l JavaScript -e "$JSON_LIB_JS$prog" "$@"
}
# json_eval <file> <js-expr>: the expression sees the parsed file as d.
json_eval() {
  [ -f "$1" ] || return 1
  json_run "function run(a) { var d = readJSON(a[0]); return String($2); }" "$1"
}
# abs_dir <dir>: absolute path without a trailing slash.
abs_dir() { (cd "$1" 2>/dev/null && pwd) || printf '%s\n' "${1%/}"; }
# list_workspaces <home> [dir...]: given dirs plus every existing
# projects key in <home>/.claude.json, deduplicated, one per line.
list_workspaces() {
  local h="$1"; shift
  json_run 'function run(a) {
    var out = [], seen = {};
    function add(p) { p = p.replace(/\/+$/, ""); if (p && !seen[p] && fileExists(p)) { seen[p] = 1; out.push(p); } }
    a.slice(1).forEach(add);
    var cj; try { cj = readJSON(a[0] + "/.claude.json"); } catch (e) {}
    if (cj && cj.projects) Object.keys(cj.projects).forEach(add);
    return out.join("\n");
  }' "$h" "$@" 2>/dev/null
}
# plugin_paths <home>: installPath of each installed Claude plugin.
plugin_paths() {
  json_run 'function run(a) {
    var ip; try { ip = readJSON(a[0] + "/.claude/plugins/installed_plugins.json"); } catch (e) {}
    var out = [];
    if (ip && ip.plugins) Object.keys(ip.plugins).forEach(function (k) {
      (ip.plugins[k] || []).forEach(function (e) { if (e && e.installPath && fileExists(e.installPath)) out.push(e.installPath); });
    });
    return out.join("\n");
  }' "$1" 2>/dev/null
}
# git_ignore_state <ws> <relpath>: prints ignored, not-gitignored or gitignore-unchecked.
# Without the Command Line Tools /usr/bin/git is a stub that prompts to install them.
git_ignore_state() {
  if [ -e "$1/.git" ] && /usr/bin/xcrun --find git >/dev/null 2>&1; then
    /usr/bin/git -C "$1" check-ignore -q "$2" 2>/dev/null
    case $? in 0) echo ignored ;; 1) echo not-gitignored ;; *) echo gitignore-unchecked ;; esac
  else
    echo gitignore-unchecked
  fi
}
