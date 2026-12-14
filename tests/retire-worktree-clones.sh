#!/usr/bin/env bash
# The one-shot sweep of the old morwen and manwe clones in ~/worktrees:
# rendered for each role, run in a fake HOME with a stand-in worktree-ttl
# that records how it was called. Never touches this Mac's ~/worktrees.
#
#   bash tests/retire-worktree-clones.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

if [ "$(uname)" != Darwin ]; then
  echo "retire-worktree-clones: the script runs on the mini only; nothing to check here"
  exit 0
fi

src=$REPO/home/.chezmoiscripts/run_after_51-retire-worktree-clones.sh.tmpl

section "roles"
sandbox laptop
[ -z "$(cz execute-template < "$src" | tr -d '[:space:]')" ] \
  && pass "renders to nothing on the laptop" || fail "renders to nothing on the laptop"
rm -rf "$SANDBOX"

# A fake mini whose worktree-ttl is a stand-in that records its arguments,
# then behaves as $SANDBOX/mode says.
fresh() {
  sandbox agent-mini
  script="$SANDBOX/retire.sh"
  cz execute-template < "$src" > "$script"
  H="$SANDBOX/home"
  mkdir -p "$H/.local/bin" "$H/worktrees/morwen/base" "$H/worktrees/manwe/main" "$H/src"
  # The stand-in: records its arguments, then behaves as $SANDBOX/mode says.
  cat > "$H/.local/bin/worktree-ttl" <<STUB
#!/bin/bash
printf '%s\n' "\$*" >>"$SANDBOX/calls"
log=""; att=""; prev=""
for a in "\$@"; do
  [ "\$prev" = --log ] && log=\$a
  [ "\$prev" = --attention-file ] && att=\$a
  prev=\$a
done
case \$(cat "$SANDBOX/mode" 2>/dev/null) in
  fail) exit 1 ;;
  unknown)
    echo "2026-12-14T04:00:00-0500 KEEP    $H/worktrees/morwen/base | T3's state is unknown (t3 failed), idle 3d" >>"\$log"
    echo "2026-12-14T04:00:00-0500 DONE    removed=0 kept=1 failed=0 left_to_tools=0 attention=1 dry_run=0" >>"\$log"
    echo "holds | T3's state is unknown (t3 failed), so nothing is removed; check t3 service status" >"\$att" ;;
  denied)
    echo "2026-12-14T04:00:00-0500 DONE    removed=0 kept=1 failed=0 left_to_tools=0 attention=1 dry_run=0" >>"\$log"
    echo "holds | pending steps in 1 path(s) under ~/agent-drafts can't be read, so they hold nothing (first: x); check the permissions there" >"\$att" ;;
  title) echo "2026-12-14T04:00:00-0500 KEEP    $H/worktrees/morwen/base | open T3 thread \"Mark it DONE today\" holds it" >>"\$log" ;;
  locked) echo "2026-12-14T04:00:00-0500 SKIP    another run holds the lock" >>"\$log" ;;
  *) echo "2026-12-14T04:00:00-0500 DONE    removed=3 kept=1 failed=0 left_to_tools=0 attention=0 dry_run=0" >>"\$log" ;;
esac
exit 0
STUB
  chmod +x "$H/.local/bin/worktree-ttl"
  clone() { # dir origin
    GIT_CONFIG_GLOBAL=/dev/null git init -q "$H/src/$1"
    GIT_CONFIG_GLOBAL=/dev/null git -C "$H/src/$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m first
    git -C "$H/src/$1" remote add origin "$2"
  }
  run() { : >"$SANDBOX/calls"; HOME="$H" XDG_STATE_HOME="$H/.local/state" GIT_CONFIG_GLOBAL=/dev/null bash "$script" </dev/null 2>&1; }
  calls() { grep -c "worktrees/$1 " "$SANDBOX/calls"; }
  marker="$H/.local/state/dotfiles/worktree-clones-retired"
}
fresh

section "before the clones in ~/src"
out=$(run)
[ ! -s "$SANDBOX/calls" ] && [ ! -e "$marker-morwen" ] && grep -q "next apply tries again" <<< "$out" \
  && pass "sweeps nothing while ~/src has no clone, and says so" || fail "sweeps nothing while ~/src has no clone, and says so" "$out"
GIT_CONFIG_GLOBAL=/dev/null git init -q "$H/src/morwen"
git -C "$H/src/morwen" remote add origin https://github.com/ctejada10/morwen.git
out=$(run)
[ ! -s "$SANDBOX/calls" ] && pass "nor while the clone has no commit" || fail "nor while the clone has no commit" "$out"
rm -rf "$H/src/morwen"
clone morwen https://github.com/someone/else.git
out=$(run)
[ ! -s "$SANDBOX/calls" ] && pass "nor while ~/src/morwen is another repo" || fail "nor while ~/src/morwen is another repo" "$out"
rm -rf "$H/src/morwen"
ln -s "$H/worktrees/morwen/base" "$H/src/morwen"
GIT_CONFIG_GLOBAL=/dev/null git init -q "$H/worktrees/morwen/base"
GIT_CONFIG_GLOBAL=/dev/null git -C "$H/worktrees/morwen/base" -c user.name=t -c user.email=t@t commit -q --allow-empty -m first
git -C "$H/worktrees/morwen/base" remote add origin https://github.com/ctejada10/morwen.git
out=$(run)
[ ! -s "$SANDBOX/calls" ] && pass "nor while ~/src/morwen is a link to one of the old copies" || fail "nor while ~/src/morwen is a link to one of the old copies" "$out"
rm "$H/src/morwen"
rm -rf "$H/worktrees/morwen/base/.git"
GIT_CONFIG_GLOBAL=/dev/null git init -q "$H/src"
GIT_CONFIG_GLOBAL=/dev/null git -C "$H/src" -c user.name=t -c user.email=t@t commit -q --allow-empty -m first
git -C "$H/src" remote add origin https://github.com/ctejada10/morwen.git
mkdir -p "$H/src/morwen"
out=$(run)
[ ! -s "$SANDBOX/calls" ] && pass "nor while ~/src/morwen is a folder in some other checkout" || fail "nor while ~/src/morwen is a folder in some other checkout" "$out"
rm -rf "$H/src/.git" "$H/src/morwen"

section "a sweep that doesn't finish"
clone morwen https://github.com/ctejada10/morwen.git
for m in fail locked unknown denied title; do
  echo "$m" >"$SANDBOX/mode"
  out=$(run)
  [ "$(calls morwen)" = 1 ] && [ ! -e "$marker-morwen" ] && grep -q "next apply tries again" <<< "$out" \
    && pass "$m: tried, no marker, and says the next apply tries again" \
    || fail "$m: tried, no marker, and says the next apply tries again" "$out"
done

section "a retry once agents work there"
echo locked >"$SANDBOX/mode"
GIT_CONFIG_GLOBAL=/dev/null git -C "$H/src/morwen" worktree add -q "$H/worktrees/morwen/new-work" 2>/dev/null
out=$(run)
[ ! -s "$SANDBOX/calls" ] && [ -e "$marker-morwen" ] && grep -q "daily job's 14 days" <<< "$out" \
  && pass "leaves the folder to the daily job once ~/src/morwen has worktrees in it" \
  || fail "leaves the folder to the daily job once ~/src/morwen has worktrees in it" "$out"
GIT_CONFIG_GLOBAL=/dev/null git -C "$H/src/morwen" worktree remove "$H/worktrees/morwen/new-work"
rm "$marker-morwen"

section "the sweep"
echo ok >"$SANDBOX/mode"
out=$(run)
grep -q -- "--root $H/worktrees/morwen --ttl-days 1 --keep-branches" "$SANDBOX/calls" \
  && pass "sweeps ~/worktrees/morwen at one day, keeping branches" || fail "sweeps ~/worktrees/morwen at one day, keeping branches" "$(cat "$SANDBOX/calls")"
[ -e "$marker-morwen" ] && grep -q "removed=3 kept=1" <<< "$out" \
  && pass "marks it done and says what went" || fail "marks it done and says what went" "$out"
[ "$(calls manwe)" = 0 ] && [ ! -e "$marker-manwe" ] \
  && pass "leaves manwe until its clone is there" || fail "leaves manwe until its clone is there"

section "no old copies"
rm -rf "$H/worktrees/manwe"
out=$(run)
[ -e "$marker-manwe" ] && [ ! -s "$SANDBOX/calls" ] \
  && pass "marks a repo with no folder in ~/worktrees done without a sweep" || fail "marks a repo with no folder in ~/worktrees done without a sweep" "$out"
mkdir -p "$H/worktrees/manwe/later"
clone manwe https://github.com/ctejada10/manwe.git
out=$(run)
[ ! -s "$SANDBOX/calls" ] \
  && pass "so worktrees made there later are never swept at one day" || fail "so worktrees made there later are never swept at one day" "$(cat "$SANDBOX/calls")"
rm -rf "$SANDBOX"

section "later applies"
fresh
clone morwen https://github.com/ctejada10/morwen.git
out=$(run)
clone manwe https://github.com/ctejada10/manwe.git
out=$(run)
[ "$(calls morwen)" = 0 ] && [ "$(calls manwe)" = 1 ] && [ -e "$marker-manwe" ] \
  && pass "sweeps each repo once" || fail "sweeps each repo once" "$(cat "$SANDBOX/calls")"
out=$(run)
[ ! -s "$SANDBOX/calls" ] && [ -z "$out" ] \
  && pass "then never again, so later worktrees keep the daily job's 14 days" \
  || fail "then never again, so later worktrees keep the daily job's 14 days" "$out"
rm -rf "$SANDBOX"

summary
