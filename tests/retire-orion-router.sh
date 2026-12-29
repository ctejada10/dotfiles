#!/usr/bin/env bash
# Retiring Orion Router: on a throwaway laptop home, with stand-ins for
# launchctl and tccutil, so it never stops a real job or resets this Mac's
# permissions.
#
#   bash tests/retire-orion-router.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

# The laptop role is macOS only; chezmoi refuses it anywhere else.
if [ "$(uname)" != Darwin ]; then
  echo "retire-orion-router: the script runs on the laptop only; nothing to check here"
  exit 0
fi

script=$REPO/home/.chezmoiscripts/run_after_58-retire-orion-router.sh.tmpl
T=$(mktemp -d "${TMPDIR:-/tmp}/retire-orion-router-test.XXXXXX")
trap 'rm -rf "$T"; cleanup_sandbox' EXIT

section "retiring Orion Router"
sandbox laptop >/dev/null 2>&1
H=$SANDBOX/home
cz execute-template < "$script" > "$T/retire.sh"
mkdir -p "$T/bin"
# launchctl: the job is loaded until a bootout, unless $T/stuck exists.
cat > "$T/bin/launchctl" <<SH
#!/bin/sh
echo "\$*" >> "$T/launchctl"
case "\$1" in
  print) [ -e "$T/loaded" ] ;;
  bootout) [ -e "$T/stuck" ] || rm -f "$T/loaded" ;;
esac
SH
# tccutil: fails, as macOS does, once the app's bundle is gone.
cat > "$T/bin/tccutil" <<SH
#!/bin/sh
[ -e "$T/tcc-broken" ] && exit 1
[ -d "\$HOME/Applications/Orion Router.app" ] || exit 1
echo "\$*" >> "$T/tccutil"
SH
cat > "$T/bin/pkill" <<SH
#!/bin/sh
echo "\$*" >> "$T/pkill"
[ -e "$T/applet-stuck" ] || rm -f "$T/applet"
SH
printf '#!/bin/sh\n[ -e "%s/applet" ]\n' "$T" > "$T/bin/pgrep"
chmod +x "$T/bin/launchctl" "$T/bin/tccutil" "$T/bin/pkill" "$T/bin/pgrep"
retire() { HOME="$H" PATH="$T/bin:$PATH" bash "$T/retire.sh" 2>&1; }
leftovers=("Applications/Orion Router.app/Contents" "Library/LaunchAgents/com.carlosetejada.orion-router.plist"
  ".local/share/dotfiles/orion-router/rules.txt" ".local/share/dotfiles/orion-router/router.applescript"
  "Library/Logs/orion-router/router.log")
plant() {
  local f
  for f in "${leftovers[@]}"; do mkdir -p "$(dirname "$H/$f")"; touch "$H/$f"; done
  touch "$T/loaded"
}
gone() {
  [ ! -e "$H/Applications/Orion Router.app" ] && [ ! -e "$H/Library/LaunchAgents/com.carlosetejada.orion-router.plist" ] \
    && [ ! -e "$H/.local/share/dotfiles/orion-router" ] && [ ! -e "$H/Library/Logs/orion-router" ]
}

plant
out=$(DOTFILES_CHECK=1 retire)
[ -e "$T/loaded" ] && [ -e "$H/Applications/Orion Router.app" ] && [[ $out == *"would stop Orion Router"* ]] \
  && pass "a check only says what it would do" || fail "a check only says what it would do" "$out"

touch "$T/stuck"
out=$(retire)
[ -e "$H/Applications/Orion Router.app" ] && [[ $out == *"couldn't stop Orion Router"* ]] \
  && pass "keeps the files of a job that won't stop, and says so" || fail "keeps the files of a job that won't stop, and says so" "$out"
rm -f "$T/stuck" "$T/tccutil"

out=$(retire); code=$?
[ "$code" -eq 0 ] && [ ! -e "$T/loaded" ] && gone \
  && pass "stops the job and removes the app, its plist, its rules and its logs" \
  || fail "stops the job and removes the app, its plist, its rules and its logs" "$out"
[ "$(cat "$T/tccutil" 2>/dev/null)" = "reset Accessibility com.carlosetejada.orion-router
reset AppleEvents com.carlosetejada.orion-router" ] \
  && pass "and clears its permissions while the app is still there" || fail "and clears its permissions while the app is still there" "$(cat "$T/tccutil" 2>/dev/null)"
grep -q '^-f ^.*/Applications/Orion Router.app/Contents/MacOS/applet' "$T/pkill" 2>/dev/null \
  && pass "and quits a copy of the app started by hand" || fail "and quits a copy of the app started by hand" "$(cat "$T/pkill" 2>/dev/null)"

rm -f "$T/tccutil"
out=$(retire)
[ -z "$out" ] && [ ! -e "$T/tccutil" ] && pass "a second run does nothing" || fail "a second run does nothing" "$out"

# A reset that fails keeps the app, says so, and the next apply finishes.
plant; touch "$T/tcc-broken"
out=$(retire)
[ -e "$H/Applications/Orion Router.app" ] && [ ! -e "$H/.local/share/dotfiles/orion-router" ] && [[ $out == *"couldn't clear Orion Router's permissions"* ]] \
  && pass "keeps the app when its permissions won't clear, and says so" || fail "keeps the app when its permissions won't clear, and says so" "$out"
rm -f "$T/tcc-broken"
out=$(retire)
[ ! -e "$H/Applications/Orion Router.app" ] && pass "and the next run removes it" || fail "and the next run removes it" "$out"

# A copy started by hand that won't quit keeps the app, and says so.
plant; touch "$T/applet" "$T/applet-stuck"
out=$(retire)
[ -e "$H/Applications/Orion Router.app" ] && [[ $out == *"couldn't quit"* ]] \
  && pass "keeps the app while a copy of it won't quit" || fail "keeps the app while a copy of it won't quit" "$out"
rm -f "$T/applet" "$T/applet-stuck"; retire >/dev/null

# A file of Carlos's own in the source folder stays, and so does the folder.
plant; touch "$H/.local/share/dotfiles/orion-router/my-notes.txt" "$H/Library/Logs/orion-router/capture.txt"
out=$(retire)
[ -e "$H/.local/share/dotfiles/orion-router/my-notes.txt" ] && [ ! -e "$H/.local/share/dotfiles/orion-router/rules.txt" ] \
  && [ -e "$H/Library/Logs/orion-router/capture.txt" ] && [ ! -e "$H/Library/Logs/orion-router/router.log" ] \
  && [ ! -e "$H/Applications/Orion Router.app" ] \
  && pass "keeps a file it didn't write in the source and log folders" || fail "keeps a file it didn't write in the source and log folders" "$out"
cleanup_sandbox

section "only the laptop"
for role in laptop agent-mini; do
  sandbox "$role" >/dev/null 2>&1
  body=$(cz execute-template < "$script" | tr -d '[:space:]')
  got=$(cz managed --include=files,dirs | grep -c 'orion' || true)
  cleanup_sandbox
  if [ "$role" = laptop ]; then
    [ -n "$body" ] && pass "runs on the laptop" || fail "runs on the laptop"
  else
    [ -z "$body" ] && pass "never runs on the mini" || fail "never runs on the mini"
  fi
  [ "$got" = 0 ] && pass "the $role installs nothing of Orion Router's" || fail "the $role installs nothing of Orion Router's" "$got"
done

summary
