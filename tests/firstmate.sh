#!/usr/bin/env bash
# FirstMate's layout on the mini: rendered for agent-mini and run in a fake
# HOME whose FirstMate checkout is already there, so nothing is cloned.
#
#   bash tests/firstmate.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

if [ "$(uname)" != Darwin ]; then
  echo "firstmate: the script runs on the mini only; nothing to check here"
  exit 0
fi

src=$REPO/home/.chezmoiscripts/run_after_58-firstmate.sh.tmpl
sandbox agent-mini
script="$SANDBOX/firstmate.sh"
H=$(cd "$SANDBOX/home" && pwd -P)
# The script names its folders by chezmoi's homeDir, which comes from HOME:
# rendered with the real one, a run would write this Mac's FirstMate state.
HOME="$H" cz execute-template < "$src" > "$script"
if grep -qF "$HOME/" "$script"; then
  fail "renders for the fake HOME only" "$(grep -F "$HOME/" "$script" | head -n 3)"
  rm -rf "$SANDBOX"
  summary
  exit 1
fi
pass "renders for the fake HOME only"
reg="$H/.local/share/firstmate/data/projects.md"
mkdir -p "$H/firstmate/.git" "$H/src"
run() { HOME="$H" bash "$script" </dev/null 2>&1; }
repos=$(cz execute-template '{{ index .repos "agent-mini" | keys | sortAlpha | join " " }}')

section "a new registry"
out=$(run)
for r in $repos; do
  grep -q "^- $r \[direct-PR\] - " "$reg" || { fail "lists $r" "$(cat "$reg")"; continue; }
  [ "$(readlink "$H/.local/share/firstmate/projects/$r")" = "$H/src/$r" ] || fail "links $r" "$out"
done
[ "$(grep -c . "$reg")" = "$(wc -w <<< "$repos" | tr -d ' ')" ] \
  && pass "lists and links every agent-mini repo once" || fail "lists and links every agent-mini repo once" "$(cat "$reg")"

section "an existing registry"
printf '%s\n' "- rivendell [local-only] - ctejada10/rivendell (added 2026-10-27)" "- notes [direct-PR] - someone/notes (added 2026-11-01)" >"$reg"
before=$(cat "$reg")
out=$(run)
[ "$(head -n 2 "$reg")" = "$before" ] \
  && pass "keeps every line FirstMate has" || fail "keeps every line FirstMate has" "$(cat "$reg")"
grep -q '^- morwen \[direct-PR\] - ctejada10/morwen ' "$reg" && grep -q '^- manwe \[direct-PR\] - ctejada10/manwe ' "$reg" \
  && grep -q "added to FirstMate's project registry:.*morwen" <<< "$out" \
  && pass "adds a listed repo it lacks, and says so" || fail "adds a listed repo it lacks, and says so" "$out"
[ "$(grep -c '^- rivendell ' "$reg")" = 1 ] && pass "never adds a repo twice" || fail "never adds a repo twice" "$(cat "$reg")"
after=$(cat "$reg")
out=$(run)
[ "$(cat "$reg")" = "$after" ] && ! grep -q "added to" <<< "$out" \
  && pass "changes nothing on the next apply" || fail "changes nothing on the next apply" "$out"

section "registries FirstMate wrote by hand"
printf '%s' "- rivendell - ctejada10/rivendell (added 2026-10-27)" >"$reg"
out=$(run)
[ "$(head -n 1 "$reg")" = "- rivendell - ctejada10/rivendell (added 2026-10-27)" ] \
  && pass "ends a last line that has no newline before adding" || fail "ends a last line that has no newline before adding" "$(cat "$reg")"
[ "$(grep -c '^- rivendell ' "$reg")" = 1 ] && grep -q '^- morwen \[direct-PR\] ' "$reg" \
  && pass "counts a line with no mode as listed, as FirstMate does" || fail "counts a line with no mode as listed, as FirstMate does" "$(cat "$reg")"
printf '%s' "$(cat "$reg")" >"$reg"
before=$(md5 -q "$reg")
out=$(run)
[ "$(md5 -q "$reg")" = "$before" ] \
  && pass "leaves a full registry with no final newline as it is" || fail "leaves a full registry with no final newline as it is" "$(tail -c 80 "$reg" | od -c | tail -n 3)"
rm -rf "$SANDBOX"

summary
