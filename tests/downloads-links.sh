#!/usr/bin/env bash
# The laptop's ~/Downloads links: rendered for the laptop role, run in a fake
# HOME with a stand-in Dropbox and a stand-in trash that moves files into a
# fake Trash. Never reads or writes this Mac's Downloads.
#
#   bash tests/downloads-links.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

# The laptop role is macOS only; chezmoi refuses it anywhere else.
if [ "$(uname)" != Darwin ]; then
  echo "downloads-links: the script runs on the laptop only; nothing to check here"
  exit 0
fi

src=$REPO/home/.chezmoiscripts/run_after_64-downloads-links.sh.tmpl

section "roles"
sandbox agent-mini
[ -z "$(cz execute-template < "$src" | tr -d '[:space:]')" ] \
  && pass "renders to nothing on the mini, which files into Dropbox itself" \
  || fail "renders to nothing on the mini, which files into Dropbox itself"
rm -rf "$SANDBOX"

section "the macOS settings script leaves ~/Downloads to the links on the laptop"
settings=$REPO/home/.chezmoiscripts/run_after_30-macos-settings.sh.tmpl
sandbox laptop
cz execute-template < "$settings" | grep -q 'Downloads/Media\|Downloads/Documents' \
  && fail "makes no folders in ~/Downloads on the laptop" || pass "makes no folders in ~/Downloads on the laptop"
rm -rf "$SANDBOX"
sandbox agent-mini
cz execute-template < "$settings" | grep -q 'mkdir -p "\$HOME/Downloads/Documents"' \
  && pass "still makes them on the mini, where Hazel files into them" || fail "still makes them on the mini, where Hazel files into them"
rm -rf "$SANDBOX"

sandbox laptop
script="$SANDBOX/downloads-links.sh"
cz execute-template < "$src" > "$script"
H="$SANDBOX/home"
db="$H/Library/CloudStorage/Dropbox"
mkdir -p "$SANDBOX/bin" "$H/.Trash" "$H/Downloads/old folder" "$db/media"
printf '#!/bin/sh\nmv "$@" "%s/.Trash/"\n' "$H" > "$SANDBOX/bin/trash"
chmod +x "$SANDBOX/bin/trash"
touch "$H/Downloads/old.pdf" "$H/Downloads/.hidden"

run() { HOME="$H" XDG_STATE_HOME="$H/.local/state" PATH="$SANDBOX/bin:$PATH" bash "$script" </dev/null; }

section "first run"
out=$(run 2>&1)
[ -e "$H/.Trash/old.pdf" ] && [ -e "$H/.Trash/old folder" ] && [ -e "$H/.Trash/.hidden" ] \
  && pass "moves everything in ~/Downloads to the Trash, dotfiles too" \
  || fail "moves everything in ~/Downloads to the Trash, dotfiles too" "$out"
want="Documents=$db/documents
Images=$db/media/images
Videos=$db/media/video
Work Orders=$db/documents/karejucar/work-orders"
got=$(cd "$H/Downloads" && for l in *; do printf '%s=%s\n' "$l" "$(readlink "$l")"; done)
[ "$got" = "$want" ] \
  && pass "leaves only the links to the folders Hazel keeps" \
  || fail "leaves only the links to the folders Hazel keeps" "$got"
up=("$H/Downloads/"*[Uu]pload*)
[ -e "${up[0]}" ] && fail "links no upload queue" || pass "links no upload queue"

section "later runs"
touch "$H/Downloads/new.zip"
rm "$H/Downloads/Images"
out=$(run 2>&1)
[ -e "$H/Downloads/new.zip" ] && pass "trashes nothing after the first run" || fail "trashes nothing after the first run" "$out"
[ "$(readlink "$H/Downloads/Images")" = "$db/media/images" ] \
  && pass "puts back a missing link" || fail "puts back a missing link" "$out"
out=$(run 2>&1)
[ -z "$out" ] && pass "says nothing when everything is in place" || fail "says nothing when everything is in place" "$out"
rm "$H/Downloads/Videos" && mkdir "$H/Downloads/Videos"
out=$(run 2>&1)
[ -d "$H/Downloads/Videos" ] && [ ! -L "$H/Downloads/Videos" ] && grep -q "not a link" <<< "$out" \
  && pass "leaves a real folder in a link's place alone, and says so" \
  || fail "leaves a real folder in a link's place alone, and says so" "$out"
rm -rf "$SANDBOX"

section "no Dropbox yet"
SANDBOX_DROPBOX=none sandbox laptop
script="$SANDBOX/downloads-links.sh"
cz execute-template < "$src" > "$script"
mkdir -p "$SANDBOX/home/Downloads" && touch "$SANDBOX/home/Downloads/keep.pdf"
HOME="$SANDBOX/home" XDG_STATE_HOME="$SANDBOX/home/.local/state" bash "$script" </dev/null >/dev/null 2>&1
[ -e "$SANDBOX/home/Downloads/keep.pdf" ] && [ ! -e "$SANDBOX/home/.local/state/dotfiles/downloads-cleared" ] \
  && pass "clears nothing until Dropbox is there" || fail "clears nothing until Dropbox is there"
rm -rf "$SANDBOX"

summary
