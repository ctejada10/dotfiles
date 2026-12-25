#!/usr/bin/env bash
# deploy's post-quantum age key, the deploy role's own shell step, run on
# throwaway keys files: none yet, a classical key, a classical key with no
# final newline, and one already moved. Every key must still read after, and
# a second run must change nothing. Classical keys are asked for by name,
# since age 1.4 makes a post-quantum one by default. Needs age 1.3 or later;
# elsewhere it says so and skips.
#
#   bash tests/deploy-age-key.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

section "deploy's post-quantum age key"
if ! age-keygen -pq >/dev/null 2>&1; then
  echo "  skip  needs age-keygen -pq (age 1.3 or later)"
  summary
  exit 0
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/deploy-age-key.XXXXXX")"
trap 'rm -rf "$work"' EXIT
pq='AGE-SECRET'"-KEY-PQ-1"
classical='AGE-SECRET'"-KEY-1"

# The task's cmd, as the role has it, with its paths pointed here.
step=$(awk '
  /^- name: Give deploy a post-quantum age key, once$/ { f = 1; next }
  f && /^    cmd: \|$/ { c = 1; next }
  c && /^    [a-z_]+:/ { exit }
  c { sub(/^      /, ""); print }
' "$REPO/ansible/roles/deploy/tasks/main.yml")
[ -n "$step" ] && pass "found the step in the deploy role" || fail "found the step in the deploy role"
kg=$(command -v age-keygen)

# run_step DIR: the step on DIR/keys.txt; prints its output.
home_dir='{{ deploy_user.home }}/.config/sops/age' bin='/usr/local/bin/age-keygen'
run_step() {
  local s=${step//"$home_dir"/$1}
  bash -c "${s//"$bin"/$kg}" 2>&1
}
count() { local n; n=$(grep -c "^$2" "$1/keys.txt" 2>/dev/null); echo "${n:-0}"; }

for case in none classical no-newline moved; do
  d="$work/$case"
  mkdir -p "$d"
  case $case in
    classical) age-keygen -pq=false -o "$d/keys.txt" 2>/dev/null ;;
    no-newline) printf '%s' "$(age-keygen -pq=false 2>/dev/null)" > "$d/keys.txt" ;;
    moved) age-keygen -pq=false -o "$d/keys.txt" 2>/dev/null; age-keygen -pq 2>/dev/null >> "$d/keys.txt" ;;
  esac
  [ -e "$d/keys.txt" ] && chmod 644 "$d/keys.txt"
  before_classical=$(count "$d" "$classical")
  before=$(cat "$d/keys.txt" 2>/dev/null)
  out=$(run_step "$d")
  if [ "$case" = moved ]; then
    [ -z "$out" ] && [ "$(cat "$d/keys.txt")" = "$before" ] \
      && pass "$case: changes nothing" || fail "$case: changes nothing" "$out"
  else
    [ "$out" = added ] && [ "$(count "$d" "$pq")" = 1 ] && [ "$(count "$d" "$classical")" = "$before_classical" ] \
      && pass "$case: adds one post-quantum key and keeps the rest" || fail "$case: adds one post-quantum key and keeps the rest" "$out"
  fi
  pubs=$(age-keygen -y "$d/keys.txt" 2>&1)
  [ "$(grep -c '^age1' <<< "$pubs")" = "$((before_classical + 1))" ] \
    && pass "$case: every key in it reads" || fail "$case: every key in it reads" "$pubs"
  if [ "$case" != moved ]; then
    [ "$(stat -c %a "$d/keys.txt" 2>/dev/null || stat -f %Lp "$d/keys.txt")" = 600 ] \
      && pass "$case: the file it writes is 600" || fail "$case: the file it writes is 600"
  fi
  after=$(cat "$d/keys.txt")
  [ -z "$(run_step "$d")" ] && [ "$(cat "$d/keys.txt")" = "$after" ] \
    && pass "$case: a second run changes nothing" || fail "$case: a second run changes nothing"
  ls "$d"/keys.txt.* >/dev/null 2>&1 && fail "$case: leaves no temporary file" || pass "$case: leaves no temporary file"
done


# An age-keygen whose new key doesn't read: the step fails, and keys.txt is
# as it was, with no temporary file left beside it.
d="$work/bad-key"
mkdir -p "$d"
age-keygen -pq=false -o "$d/keys.txt" 2>/dev/null
before=$(cat "$d/keys.txt")
printf '#!/bin/sh\nif [ "$1" = -pq ]; then echo "%sJUNK"; else exec "%s" "$@"; fi\n' "$pq" "$kg" > "$work/age-keygen"
chmod +x "$work/age-keygen"
real_kg=$kg kg="$work/age-keygen"
if out=$(run_step "$d"); then fail "a new key that doesn't read: the step fails" "$out"; else pass "a new key that doesn't read: the step fails"; fi
kg=$real_kg
if [ "$(cat "$d/keys.txt")" = "$before" ]; then pass "a new key that doesn't read: keys.txt is unchanged"; else fail "a new key that doesn't read: keys.txt is unchanged"; fi
if ls "$d"/keys.txt.* >/dev/null 2>&1; then fail "a new key that doesn't read: leaves no temporary file"; else pass "a new key that doesn't read: leaves no temporary file"; fi

summary
