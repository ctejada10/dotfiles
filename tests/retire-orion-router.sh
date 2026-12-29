#!/usr/bin/env bash
# Retiring Orion Router: on a throwaway laptop home, with stand-ins for
# launchctl and tccutil, so it never stops a real job or resets this Mac's
# permissions.
#
#   bash tests/retire-orion-router.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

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
printf '#!/bin/sh\necho "$*" >> "%s/tccutil"\n' "$T" > "$T/bin/tccutil"
chmod +x "$T/bin/launchctl" "$T/bin/tccutil"
retire() { HOME="$H" PATH="$T/bin:$PATH" bash "$T/retire.sh" 2>&1; }
leftovers=("Applications/Orion Router.app/Contents" "Library/LaunchAgents/com.carlosetejada.orion-router.plist"
  ".local/share/dotfiles/orion-router/rules.txt" "Library/Logs/orion-router/router.log")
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
  && pass "and clears its permissions" || fail "and clears its permissions" "$(cat "$T/tccutil" 2>/dev/null)"

rm -f "$T/tccutil"
out=$(retire)
[ -z "$out" ] && [ ! -e "$T/tccutil" ] && pass "a second run does nothing" || fail "a second run does nothing" "$out"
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
