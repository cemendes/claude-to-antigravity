#!/bin/bash
# Assertion helpers sourced by tests/test_*.sh
ROOT=$(cd "$(dirname "$0")/.." && pwd)
S="$ROOT/scripts"
PASS=0; FAIL=0
TAB=$(printf '\t')
ok()  { PASS=$((PASS+1)); }
bad() { FAIL=$((FAIL+1)); printf 'FAIL %s: %s\n' "${T:-$0}" "$1"; }
tsv() { printf '%s' "$*" | tr ' ' '\t'; }
# assert_row OUTPUT "c s n r" [note-substring]: a line starts with the tab-joined prefix
assert_row() {
  local p; p=$(tsv "$2")
  if printf '%s\n' "$1" | awk -v p="$p" -v n="${3:-}" 'index($0,p)==1 && index($0,n)>0 {f=1} END {exit !f}'
  then ok; else bad "no row [$2]${3:+ with note [$3]}"; fi
}
assert_has() { if printf '%s\n' "$1" | grep -qF -- "$2"; then ok; else bad "missing [$2]"; fi; }
assert_not() { if printf '%s\n' "$1" | grep -qF -- "$2"; then bad "unexpected [$2]"; else ok; fi; }
assert_eq()  { if [ "$1" = "$2" ]; then ok; else bad "$3: got [$1] want [$2]"; fi; }
newtmp() { t=${TMPDIR:-/tmp}; mktemp -d "${t%/}/agmig.XXXXXX"; }
finish() { printf '%s: %d passed, %d failed\n' "$(basename "$0")" "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]; }
