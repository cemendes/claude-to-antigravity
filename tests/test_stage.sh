#!/bin/bash
. "$(dirname "$0")/lib.sh"
tmp=$(newtmp); trap 'rm -rf "$tmp"' EXIT
/bin/bash "$ROOT/tests/fixture/build.sh" "$tmp/h" >/dev/null
T=stage
/bin/bash "$S/stage-settings.sh" --home "$tmp/h" --out "$tmp/out"; rc=$?
assert_eq "$rc" 0 "exit code"
all=$(cat "$tmp"/out/settings-*.json)
assert_has "$all" '"permissions"'
assert_has "$all" '"hooks"'
for bad in env apiKeyHelper statusLine ghp_FIXTURESECRET123; do assert_not "$all" "$bad"; done
for f in "$tmp"/out/settings-*.json; do
  keys=$(/usr/bin/osascript -l JavaScript -e 'function run(a){var t=ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(a[0],4,null));return Object.keys(JSON.parse(t)).filter(function(k){return k!=="permissions"&&k!=="hooks"}).join(",")}' "$f")
  assert_eq "$keys" "" "extra keys in $(basename "$f")"
  assert_eq "$(stat -f '%Lp' "$f")" 600 "mode of $(basename "$f")"
done
assert_eq "$(stat -f '%Lp' "$tmp/out")" 700 "staging dir mode"
idx=$(cat "$tmp/out/index.tsv")
assert_row "$idx" "settings-user.json $tmp/h/.claude/settings.json"
assert_row "$idx" "settings-local.json $tmp/h/.claude/settings.local.json"
assert_has "$idx" "settings-project.json${TAB}$tmp/h/work/My Project/.claude/settings.json"

T=stage-bad-json
mkdir -p "$tmp/b/.claude"; printf '{"env": {"K": "ghp_FIXTURESECRET123"}' > "$tmp/b/.claude/settings.json"
out=$(/bin/bash "$S/stage-settings.sh" --home "$tmp/b" --out "$tmp/out2" 2>&1); rc=$?
assert_eq "$rc" 1 "exit code"
assert_has "$out" "invalid JSON"
assert_not "$out" "ghp_FIXTURESECRET123"
finish
