#!/bin/bash
. "$(dirname "$0")/lib.sh"
. "$S/lib/json.sh"
tmp=$(newtmp); trap 'rm -rf "$tmp"' EXIT
ws=$(/bin/bash "$ROOT/tests/fixture/build.sh" "$tmp/h")
M="$S/migrate-mcp.sh"
same_value() { # file1 file2 server field key -> same|diff (values never printed)
  json_run 'function run(a) { var x = readJSON(a[0]).mcpServers[a[2]][a[3]][a[4]], y = readJSON(a[1]).mcpServers[a[2]][a[3]][a[4]];
    return (x !== undefined && x === y) ? "same" : "diff"; }' "$@"
}

T=user-empty
out=$(/bin/bash "$M" --scope user --home "$tmp/h" --gemini "$tmp/g" 2>&1); rc=$?
G="$tmp/g/mcp_config.json"
assert_eq "$rc" 0 "exit code"
assert_row "$out" "WROTE github"
assert_row "$out" "WROTE secret-svc"
assert_row "$out" "WROTE docs"
assert_row "$out" "SKIP legacy" "SSE"
assert_not "$out" "ghp_FIXTURESECRET123"
assert_eq "$(json_eval "$G" 'Object.keys(d.mcpServers).sort().join(",")')" "docs,github,secret-svc" "servers"
assert_eq "$(stat -f '%Lp' "$G")" 600 "target mode"
assert_eq "$(same_value "$tmp/h/.claude.json" "$G" secret-svc env API_KEY)" same "secret-svc value byte-equal"
assert_eq "$(json_eval "$G" 'd.mcpServers.docs.serverUrl + "|" + (d.mcpServers.docs.url === undefined) + "|" + Object.keys(d.mcpServers.docs.headers).join(",")')" \
  "https://docs.example.com/mcp|true|Authorization" "docs serverUrl+headers"
assert_eq "$(same_value "$tmp/h/.claude.json" "$G" docs headers Authorization)" same "docs header value kept"
assert_eq "$(json_eval "$G" 'd.mcpServers.github.env.GITHUB_TOKEN')" '${GITHUB_TOKEN}' "placeholder kept"
assert_eq "$(json_eval "$G" 'd.mcpServers.github.cwd')" "$tmp/h/tools" "cwd absolute"
extra=$(json_eval "$G" 'Object.keys(d.mcpServers).map(function (n) { return Object.keys(d.mcpServers[n]).filter(function (k) {
  return ["command","args","env","cwd","serverUrl","headers","disabled"].indexOf(k) < 0; }).map(function (k) { return n + "." + k; }).join(","); }).filter(String).join(",")' 2>&1)
assert_eq "$extra" "" "only allowed keys"
[ -z "$(ls "$tmp/g" | grep -v '^mcp_config.json$')" ] && ok || bad "stray files in target dir: $(ls "$tmp/g")"

T=user-rerun-clash
before=$(shasum "$G")
out=$(/bin/bash "$M" --scope user --home "$tmp/h" --gemini "$tmp/g" 2>&1); rc=$?
assert_eq "$rc" 1 "exit code"
assert_row "$out" "CLASH github"
assert_eq "$(shasum "$G")" "$before" "target unchanged"

T=user-merge
mkdir -p "$tmp/g3"; printf '{"mcpServers": {"foo": {"command": "foo"}}}\n' > "$tmp/g3/mcp_config.json"
/bin/bash "$M" --scope user --home "$tmp/h" --gemini "$tmp/g3" >/dev/null 2>&1; rc=$?
assert_eq "$rc" 0 "exit code"
assert_eq "$(json_eval "$tmp/g3/mcp_config.json" 'Object.keys(d.mcpServers).sort().join(",")')" "docs,foo,github,secret-svc" "merged"
bak=$(ls "$tmp/g3" | grep -E '^mcp_config\.json\.bak-[0-9]{8}-[0-9]{6}$')
[ -n "$bak" ] && ok || bad "no timestamped backup"
[ -n "$bak" ] && assert_eq "$(json_eval "$tmp/g3/$bak" 'Object.keys(d.mcpServers).join(",")')" "foo" "backup content"

T=project
out=$(/bin/bash "$M" --scope project --home "$tmp/h" --workspace "$ws" 2>&1); rc=$?
P="$ws/.agents/mcp_config.json"
assert_eq "$rc" 0 "exit code"
assert_row "$out" "WROTE projsvc"
assert_row "$out" "SKIP projleak" "literal secret at project scope"
assert_not "$out" "ghp_FIXTURESECRET123"
assert_eq "$(json_eval "$P" 'Object.keys(d.mcpServers).join(",") + "|" + d.mcpServers.projsvc.env.T')" 'projsvc|${PROJ_TOKEN}' "project target"
assert_eq "$(stat -f '%Lp' "$P")" 600 "project target mode"
assert_row "$out" "WARN not-gitignored .agents/mcp_config.json"

T=project-ignored
ws2=$(/bin/bash "$ROOT/tests/fixture/build.sh" "$tmp/h2"); printf '.agents/mcp_config.json\n' > "$ws2/.gitignore"
out=$(/bin/bash "$M" --scope project --home "$tmp/h2" --workspace "$ws2" 2>&1)
assert_not "$out" "not-gitignored"

T=dry-run
first=$(/bin/bash "$M" --scope user --home "$tmp/h" --gemini "$tmp/g" 2>/dev/null)
out=$(/bin/bash "$M" --scope user --home "$tmp/h" --gemini "$tmp/g4" --dry-run 2>/dev/null); rc=$?
assert_eq "$rc" 0 "exit code"
[ ! -e "$tmp/g4" ] && ok || bad "dry run wrote $(ls -A "$tmp/g4")"
assert_row "$out" "WROTE github"
assert_row "$out" "SKIP legacy"
ref=$(/bin/bash "$M" --scope user --home "$tmp/h" --gemini "$tmp/g5" 2>/dev/null)
assert_eq "$out" "$ref" "dry run prints the same lines"

T=bad-source
mkdir -p "$tmp/b"; printf '{"mcpServers": {"x": {"env": {"K": "ghp_FIXTURESECRET123"}}' > "$tmp/b/.claude.json"
out=$(/bin/bash "$M" --scope user --home "$tmp/b" --gemini "$tmp/g6" 2>&1); rc=$?
assert_eq "$rc" 1 "exit code"
assert_has "$out" "invalid JSON"
assert_not "$out" "ghp_FIXTURESECRET123"
[ ! -e "$tmp/g6/mcp_config.json" ] && ok || bad "wrote despite bad source"

T=project-secret-in-args-or-url
w3="$tmp/w3"; mkdir -p "$w3"
cat > "$w3/.mcp.json" <<'JSON'
{"mcpServers": {
  "pg": {"command": "pg-mcp", "args": ["--dsn", "postgresql://admin:Sup3rFixturePw@db/prod"]},
  "api": {"type": "http", "url": "https://x.example.com/mcp?api_key=FIXTUREQUERYKEY123"},
  "awsarg": {"command": "aws-mcp", "args": ["--key", "AKIAFIXTUREKEY000000"]},
  "clean": {"command": "ok-mcp", "args": ["--port", "5432", "https://ok.example.com/a@b"]}
}}
JSON
out=$(/bin/bash "$M" --scope project --home "$tmp/h" --workspace "$w3" 2>&1); rc=$?
assert_eq "$rc" 0 "exit code"
assert_row "$out" "SKIP pg" "literal secret at project scope: args"
assert_row "$out" "SKIP api" "literal secret at project scope: url"
assert_row "$out" "SKIP awsarg" "literal secret at project scope: args"
assert_row "$out" "WROTE clean"
for v in Sup3rFixturePw FIXTUREQUERYKEY123 AKIAFIXTUREKEY000000; do
  assert_not "$out" "$v"
  grep -q "$v" "$w3/.agents/mcp_config.json" 2>/dev/null && bad "$v written to project file" || ok
done

T=user-secret-in-args-flagged
mkdir -p "$tmp/u3"; cp "$w3/.mcp.json" "$tmp/u3/.claude.json"
out=$(/bin/bash "$M" --scope user --home "$tmp/u3" --gemini "$tmp/g7" 2>&1); rc=$?
assert_eq "$rc" 0 "exit code"
assert_row "$out" "WROTE pg" "literal secret: args"
assert_row "$out" "WROTE api" "literal secret: url"
assert_not "$out" "Sup3rFixturePw"

T=unreadable-target-not-overwritten
mkdir -p "$tmp/g8"; printf '{"mcpServers": {"keepme": {"command": "k"}}}\n\377\n' > "$tmp/g8/mcp_config.json"
before=$(shasum "$tmp/g8/mcp_config.json")
out=$(/bin/bash "$M" --scope user --home "$tmp/h" --gemini "$tmp/g8" 2>&1); rc=$?
assert_eq "$rc" 1 "exit code"
assert_has "$out" "ERROR"
assert_eq "$(shasum "$tmp/g8/mcp_config.json")" "$before" "target unchanged"
finish
