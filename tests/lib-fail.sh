#!/usr/bin/env bash
# fail() must return 0, so "cond && fail ... || pass ..." reports a failing
# case once, as FAIL, and never also as ok.

set -uo pipefail
. "$(dirname "$0")/lib.sh"

section "fail() in a cond && fail || pass chain"
for detail in "" "some detail"; do
  out=$(bash -c '. "$1/tests/lib.sh"; true && fail "case" "$2" || pass "case"; echo "counts $PASS $FAIL"' _ "$REPO" "$detail")
  case "$out" in
    *"  ok    case"*) fail "a failing case is not also reported ok (detail='$detail')" "$out" ;;
    *"counts 0 1") pass "a failing case counts one FAIL and no PASS (detail='$detail')" ;;
    *) fail "unexpected output (detail='$detail')" "$out" ;;
  esac
done

summary
