#!/usr/bin/env bash
# The mini's leftovers job, leftovers-sweep, in a throwaway home: what it
# deletes, what it keeps, and that a dry run changes nothing.
#
#   bash tests/leftovers-sweep.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"
if [ "$(uname)" != Darwin ]; then
  echo "leftovers-sweep: the job runs on the mini only; nothing to check here"
  exit 0
fi

job="$REPO/home/dot_local/bin/executable_leftovers-sweep"
work="$(mktemp -d "${TMPDIR:-/tmp}/leftovers-sweep.XXXXXX")" || exit 1
work="$(cd "$work" && pwd -P)"
trap 'kill "${holder:-}" 2>/dev/null; rm -rf "$work"' EXIT
export HOME="$work/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
W="$HOME/worktrees/app" D="$HOME/agent-drafts/app"

env_in() { mkdir -p "$1/.venv/lib" "$1/node_modules/x" "$1/.pytest_cache"; touch "$1/.venv/pyvenv.cfg" "$1/.venv/lib/a.py" "$1/node_modules/x/b.js"; }
checkout() {
  git init -q "$1"; echo code > "$1/app.py"; git -C "$1" add app.py
  git -C "$1" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -qm x
  env_in "$1"
}
age() { find "$2" -exec touch -h -t "$(date -v-"$1"d +%Y%m%d%H%M)" {} +; }
gone() { [ ! -e "$1" ] && pass "deletes $2" || fail "deletes $2"; }
kept() { [ -e "$1" ] && pass "keeps $2" || fail "keeps $2"; }

checkout "$W/old"; echo wip > "$W/old/notes.txt"
checkout "$W/fresh"; checkout "$W/locked"; checkout "$W/busy"
mkdir -p "$W/old/venv" && echo mine > "$W/old/venv/readme"
checkout "$W/tracked"; echo '{}' > "$W/tracked/node_modules/x/keep.json"
git -C "$W/tracked" add -f node_modules
touch "$W/locked/.git/locked"
mkdir -p "$work/outside"; touch "$work/outside/pyvenv.cfg"; mkdir -p "$W/link"; ln -s "$work/outside" "$W/link/.venv"
mkdir -p "$D/fix/proof" "$D/fix/scratch"; env_in "$D/fix/scratch"
touch "$D/fix/plan.md" "$D/fix/scratch/m.db" "$D/fix/scratch/m.db-wal" "$D/fix/proof/p.db" "$D/fix/scratch/w.db" "$D/fix/scratch/w.db-wal" "$D/fix/scratch/new.db"
for d in "$W/old" "$W/locked" "$W/busy" "$W/tracked" "$W/link" "$D"; do age 20 "$d"; done
touch "$D/fix/scratch/w.db-wal" "$D/fix/scratch/new.db"
age 20 "$D/fix/scratch/.venv"; touch -t "$(date -v-20d +%Y%m%d%H%M)" "$D/fix/scratch"
(cd "$W/busy" && exec sleep 120) & holder=$!; disown
sleep 0.3

section "a dry run"
before=$(find "$HOME" | sort)
out=$(/usr/bin/python3 -I "$job" --dry-run)
[ "$before" = "$(find "$HOME" | sort)" ] && pass "changes nothing" || fail "changes nothing"
grep -q "WOULD $W/old/.venv" <<< "$out" && pass "names what it would delete" || fail "names what it would delete" "$out"

section "a real run"
expect_exit 0 "exits 0" /usr/bin/python3 -I "$job"
gone "$W/old/.venv" "an unused worktree's environment"
gone "$W/old/node_modules" "its node_modules"
gone "$W/old/.pytest_cache" "its caches"
kept "$W/old/notes.txt" "its untracked notes"
kept "$W/old/venv/readme" "a folder named venv that is no environment"
kept "$W/fresh/.venv" "an environment used lately"
kept "$W/locked/.venv" "a locked worktree's environment"
kept "$W/busy/.venv" "an environment a process runs beside"
kept "$W/tracked/node_modules/x/keep.json" "a cache folder Git tracks"
kept "$work/outside/pyvenv.cfg" "what a link points to"
gone "$D/fix/scratch/m.db" "an old draft database"
gone "$D/fix/scratch/m.db-wal" "its write-ahead log"
kept "$D/fix/scratch/w.db" "a database whose log was written lately"
kept "$D/fix/scratch/new.db" "a new database"
kept "$D/fix/proof/p.db" "a database kept as proof"
kept "$D/fix/plan.md" "a plan"
grep -q "DELETED $W/old/.venv" "$HOME/Library/Logs/leftovers-sweep/leftovers-sweep.log" && pass "logs each deletion" || fail "logs each deletion"

printf '\n%s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
