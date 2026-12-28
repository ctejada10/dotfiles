#!/usr/bin/env bash
# The tmux window label for an ssh window: the host, not the value of an
# option such as -p or -i. pgrep and ps are stand-ins that report the ssh
# command line under test.
#
#   bash tests/tmux-window-name.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

script="$REPO/home/executable_dot_tmux-window-name.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/tmux-window-name.XXXXXX")" || exit 1
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
printf '#!/bin/sh\necho 4242\n' > "$work/bin/pgrep"
printf '#!/bin/sh\ncat "%s/args"\n' "$work" > "$work/bin/ps"
chmod +x "$work/bin/pgrep" "$work/bin/ps"

# label ARGS: the window label for an ssh window running ARGS.
label() {
  printf '%s\n' "$1" > "$work/args"
  PATH="$work/bin:$PATH" bash "$script" ssh 1
}
expect() {
  local got
  got=$(label "$1")
  [ "$got" = "$2" ] && pass "$1 -> $2" || fail "$1 -> $2" "got $got"
}

section "ssh windows"
expect "ssh myhost" myhost
expect "ssh admin@myhost" myhost
expect "ssh -p 2222 myhost" myhost
expect "ssh -i /home/me/.ssh/key myhost" myhost
expect "ssh -o StrictHostKeyChecking=no -l admin myhost" myhost
expect "ssh -J jump.example -p 22 admin@myhost uptime" myhost
expect "ssh -v -A myhost" myhost
expect "ssh -p2222 myhost" myhost

section "other windows"
[ "$(PATH="$work/bin:$PATH" bash "$script" vim 1)" = vim ] && pass "a command's own name" || fail "a command's own name"

summary
