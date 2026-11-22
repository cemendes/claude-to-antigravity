#!/bin/bash
# Secret patterns: name<TAB>extended regex. generic-assignment is case-insensitive.
SECRET_PATTERNS='github-token	gh[pousr]_[A-Za-z0-9]{20,}
aws-access-key	AKIA[0-9A-Z]{16}
private-key	-----BEGIN [A-Z ]*PRIVATE KEY-----
slack-token	xox[abposr]-
google-api-key	AIza[0-9A-Za-z_-]{35}
bearer	[Bb]earer [A-Za-z0-9._-]{20,}
generic-assignment	(api[_-]?key|secret|token|password)["'"'"' ]*[:=]["'"'"' ]*[^"'"'"' $\{]{12,}'
# scan_file <file>: prints HIT<TAB>file:line<TAB>name per match; never the matched text.
scan_file() {
  local f="$1" name re flag n
  while IFS='	' read -r name re; do
    [ -n "$name" ] || continue
    flag=-nE; [ "$name" = generic-assignment ] && flag=-niE
    for n in $(/usr/bin/grep -I $flag -- "$re" "$f" 2>/dev/null | /usr/bin/cut -d: -f1); do
      printf 'HIT\t%s:%s\t%s\n' "$f" "$n" "$name"
    done
  done <<LIST
$SECRET_PATTERNS
LIST
}
