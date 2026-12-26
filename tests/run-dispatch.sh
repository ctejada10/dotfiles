#!/usr/bin/env bash
# tests/run.sh fails when its tests never start: a TEST_JOBS that xargs
# refuses runs none of them, and that must not read as all passed.
#
#   bash tests/run-dispatch.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

section "tests/run.sh when no test starts"
out="$(TEST_JOBS=bad bash "$REPO/tests/run.sh" 2>&1)"
rc=$?
[ "$rc" -ne 0 ] && pass "exits non-zero" || fail "exits non-zero" "exit $rc"
grep -q 'SOME FAILED' <<< "$out" && pass "says some failed" || fail "says some failed" "$(tail -5 <<< "$out")"
! grep -q 'all passed' <<< "$out" && pass "never says all passed" || fail "never says all passed"

summary
