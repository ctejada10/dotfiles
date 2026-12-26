#!/usr/bin/env bash
# The shell's trash function, run in a throwaway HOME. A server has no
# ~/.Trash, so it must make one rather than fail.
#
#   bash tests/zsh-trash.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

if ! command -v zsh >/dev/null 2>&1; then
  echo "zsh-trash: zsh is not installed; nothing to check here"
  exit 0
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/zsh-trash.XXXXXX")" || exit 1
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home"
echo n > "$work/home/notes.txt"

section "trash with no ~/.Trash yet"
out=$(cd "$work/home" && HOME="$work/home" zsh -f -c '. "$1"; trash notes.txt' _ "$REPO/home/dot_zsh/functions.zsh" 2>&1)
[ ! -e "$work/home/notes.txt" ] && [ -f "$work/home/.Trash/notes.txt" ] \
  && pass "moves the file into a ~/.Trash it makes" || fail "moves the file into a ~/.Trash it makes" "$out"

summary
