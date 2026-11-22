#!/bin/bash
# Run every test with the system bash 3.2 and a minimal PATH.
cd "$(dirname "$0")" || exit 2
rc=0
for t in test_*.sh; do
  PATH=/usr/bin:/bin /bin/bash "$t" || rc=1
done
[ $rc -eq 0 ] && echo "ALL PASS" || echo "SOME FAILED"
exit $rc
