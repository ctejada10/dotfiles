#!/usr/bin/env bash
# The proof recorder: runs it in a throwaway repo with a throwaway home and
# checks what it records and when `proof check` calls the head proven.
#
#   bash tests/proof.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

script="$REPO/home/dot_local/bin/executable_proof"
work="$(mktemp -d "${TMPDIR:-/tmp}/proof.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home"

git init -q -b main "$work/repo"
commit() { git -C "$work/repo" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q "$@"; }
echo one > "$work/repo/a.txt"; git -C "$work/repo" add a.txt; commit -m init
git -C "$work/repo" switch -q -c fix

proof() { (cd "$work/repo" && HOME="$work/home" /usr/bin/python3 -B "$script" "$@"); }
index="$work/home/agent-drafts/repo/fix/proof/index.tsv"

section "recording"
expect_exit 2 "no proof yet: check fails" proof check
expect_exit 0 "a passing run exits 0" proof run suite -- sh -c 'echo $((1+2)) passed'
[ -f "$index" ] && pass "writes the index under agent-drafts/<repo>/<branch>/proof" || fail "writes the index" "$index"
head=$(git -C "$work/repo" rev-parse HEAD)
grep -q "$head" "$index" && pass "records the full head SHA" || fail "records the full head SHA"
log=$(find "$work/home/agent-drafts/repo/fix/proof" -name '001-suite.log')
[ -n "$log" ] && grep -q '3 passed' "$log" && pass "keeps the output in its own log" || fail "keeps the output in its own log"
expect_exit 0 "a clean, green head passes the check" proof check
grep -q 'suite' < <(proof summary) && pass "summary names the label" || fail "summary names the label"
grep -q '3 passed' < <(proof summary) && pass "summary shows the output's last lines" || fail "summary shows the output's last lines"

section "what doesn't count"
expect_exit 7 "a failing run exits with its own code" proof run ui -- sh -c 'exit 7'
expect_exit 2 "a label whose latest run failed fails the check" proof check
expect_exit 0 "rerunning the label green" proof run ui -- true
expect_exit 0 "then the check passes" proof check
echo two >> "$work/repo/a.txt"
expect_exit 0 "a run with uncommitted changes still runs" proof run suite -- true
expect_exit 2 "but fails the check" proof check
out=$(proof check 2>&1); grep -q uncommitted <<< "$out" && pass "and says why" || fail "and says why" "$out"
git -C "$work/repo" add a.txt; commit -m more
expect_exit 2 "a new commit has no proof until it runs again" proof check
expect_exit 0 "a run on the new commit" proof run suite -- true
expect_exit 0 "proves the new commit" proof check
expect_exit 127 "a command that doesn't exist" proof run missing -- /nonexistent/command
expect_exit 2 "fails the check" proof check
expect_exit 0 "rerun it with a real command" proof run missing -- true

section "files"
printf 'png' > "$work/shot.png"
expect_exit 0 "keeps a screenshot" proof add home-screen "$work/shot.png" the home page after the fix
[ -n "$(find "$work/home/agent-drafts/repo/fix/proof" -name '*home-screen.png')" ] && pass "under its label" || fail "under its label"
grep -q "sha256 $(sha256sum "$work/shot.png" | cut -d' ' -f1)" "$index" && pass "with its sha256" || fail "with its sha256"
expect_exit 1 "a missing file" proof add nothing "$work/nope.png"

section "the repo's name"
git -C "$work/repo" switch -q fix
git -C "$work/repo" remote add origin git@github.com:ctejada10/hurin.git
expect_exit 0 "a run in a clone of a GitHub repo" proof run suite -- true
[ -f "$work/home/agent-drafts/hurin/fix/proof/index.tsv" ] && pass "files it under the GitHub repo's name" \
  || fail "files it under the GitHub repo's name" "$(find "$work/home/agent-drafts" -name index.tsv)"
git -C "$work/repo" remote set-url origin https://github.com/ctejada10/hurin
expect_exit 0 "an https origin" proof check

section "usage"
expect_exit 2 "no subcommand" proof
expect_exit 1 "run without --" proof run suite true
git -C "$work/repo" switch -q --detach
expect_exit 1 "a detached HEAD" proof run suite -- true

summary
