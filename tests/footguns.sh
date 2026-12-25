#!/usr/bin/env bash
# The footgun log: runs it with a throwaway home and checks which kinds it
# calls due for a check.
#
#   bash tests/footguns.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

script="$REPO/home/dot_local/bin/executable_footguns"
work="$(mktemp -d "${TMPDIR:-/tmp}/footguns.XXXXXX")"
trap 'rm -rf "$work"' EXIT
fg() { HOME="$work" /usr/bin/python3 -B "$script" "$@"; }

expect() {
  local want="$1" label="$2" got; shift 2
  "$@" >/dev/null 2>&1; got=$?
  [ "$got" = "$want" ] && pass "$label" || fail "$label" "exit $got, wanted $want"
}

section "logging"
expect 0 "logs a finding" fg add hurin untimed-subprocess '#12' none 'subprocess.run with no timeout in the sync job'
[ -f "$work/agent-drafts/hurin/footguns.md" ] && pass "in agent-drafts/<repo>/footguns.md" || fail "in agent-drafts/<repo>/footguns.md"
grep -q '| #12 | untimed-subprocess | none | subprocess.run with no timeout' "$work/agent-drafts/hurin/footguns.md" \
  && pass "as one line with every field" || fail "as one line with every field" "$(cat "$work/agent-drafts/hurin/footguns.md")"
expect 1 "refuses a kind that isn't kebab-case" fg add hurin "Untimed Subprocess" '#12' none x
expect 1 "refuses a repo name with a slash" fg add ../etc untimed '#1' none x
expect 1 "refuses too few arguments" fg add hurin untimed-subprocess '#12'
fg add hurin pipe-in-note '#13' none 'a | b' && grep -q 'a / b' "$work/agent-drafts/hurin/footguns.md" \
  && pass "keeps a pipe in a note from splitting the line" || fail "keeps a pipe in a note from splitting the line"

section "due"
[ -z "$(fg due)" ] && pass "one occurrence is not due" || fail "one occurrence is not due" "$(fg due)"
fg add hurin untimed-subprocess '#20' none 'the same in the backup job'
grep -q $'^hurin\tuntimed-subprocess\t2\t' < <(fg due) && pass "two with no check are due" || fail "two with no check are due" "$(fg due)"
grep -q 'backup job' < <(fg due) && pass "with their notes" || fail "with their notes"
[ -z "$(fg due --min 3)" ] && pass "--min 3 waits for a third" || fail "--min 3 waits for a third"
fg mark hurin untimed-subprocess 'ruff S603 in pyproject.toml (PR #21)'
[ -z "$(fg due)" ] && pass "a check marked clears it" || fail "a check marked clears it" "$(fg due)"
fg add hurin untimed-subprocess '#30' none 'again, through a wrapper'
[ -z "$(fg due)" ] && pass "one repeat after a check is not due yet" || fail "one repeat after a check is not due yet"
fg add hurin untimed-subprocess '#31' none 'and again'
grep -q $'^hurin\tuntimed-subprocess\t2\t' < <(fg due) && pass "two repeats after a check are due again" \
  || fail "two repeats after a check are due again" "$(fg due)"
fg add scripts bad-nonce '#3' 'a test in tests/test_api.py' 'fixed with its test in the same PR'
fg add scripts bad-nonce '#4' none 'came back'
[ -z "$(fg due | grep scripts)" ] && pass "a finding fixed with a check counts as a check" || fail "a finding fixed with a check counts as a check"

section "kinds and show"
grep -q $'^hurin\tuntimed-subprocess\t5$' < <(fg kinds hurin) && pass "kinds counts each kind" || fail "kinds counts each kind" "$(fg kinds hurin)"
grep -q '^scripts' < <(fg kinds) && pass "kinds with no repo lists every repo" || fail "kinds with no repo lists every repo"
grep -q 'No footguns' < <(fg show nothing-here) && pass "show on an empty repo says so" || fail "show on an empty repo says so"
expect 2 "an unknown command" fg frobnicate
expect 1 "due with a bad option" fg due --max 3

summary
