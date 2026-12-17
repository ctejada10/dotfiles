#!/usr/bin/env bash
# arnor's meeting signal: the vendored script and its setup script, rendered
# for each role and run in a fake HOME with a stand-in op and launchctl. Never
# reads 1Password or touches this Mac's launchd.
#
#   bash tests/meeting-signal.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

src=$REPO/home/.chezmoiscripts/run_after_67-meeting-signal.sh.tmpl
label=com.carlosetejada.meeting-signal

section "only arnor"
for who in "ci" "agent-mini" "laptop test-laptop"; do
  # shellcheck disable=SC2086
  sandbox $who >/dev/null 2>&1
  [ -z "$(cz execute-template < "$src" | tr -d '[:space:]')" ] \
    && pass "the setup script renders to nothing as $who" || fail "the setup script renders to nothing as $who"
  cz managed --include=files 2>/dev/null | grep -q 'meeting-signal' \
    && fail "manages nothing of it as $who" "$(cz managed --include=files | grep meeting-signal)" || pass "manages nothing of it as $who"
  rm -rf "$SANDBOX"
done

sandbox laptop arnor arnor >/dev/null 2>&1
cz managed 2>/dev/null | grep -qx '.local/bin/meeting-signal' \
  && pass "arnor gets the script in ~/.local/bin" || fail "arnor gets the script in ~/.local/bin" "$(cz managed | grep meeting)"
head -4 "$REPO/home/dot_local/bin/executable_meeting-signal" | tr '\n' ' ' | grep -q 'ctejada10/morwen.*ef19579' \
  && pass "the script names the morwen commit it came from" || fail "the script names the morwen commit it came from"

if [ "$(uname)" != Darwin ]; then
  echo "meeting-signal: the setup script runs on arnor only; nothing more to check here"
  rm -rf "$SANDBOX"
  summary
  exit
fi

script="$SANDBOX/meeting-signal.sh"
cz execute-template < "$src" > "$script"
# lint.sh renders the laptop under another name, so it never sees this one.
if command -v shellcheck >/dev/null 2>&1; then
  out=$(shellcheck -S warning -s bash "$script" 2>&1) && pass "the setup script is shellcheck-clean for arnor" \
    || fail "the setup script is shellcheck-clean for arnor" "$out"
fi
H="$SANDBOX/home"
mkdir -p "$SANDBOX/bin" "$H/Library/LaunchAgents"
token_answer="$SANDBOX/token-answer"
url_answer="$SANDBOX/url-answer"
calls="$SANDBOX/launchctl-calls"
loaded="$SANDBOX/loaded"
cat > "$SANDBOX/bin/op" <<STUB
#!/bin/sh
case "\$1" in
  whoami) exit 0 ;;
  read)
    [ "\$2" = "op://Morwen/home-assistant-meeting-signal/credential" ] && cat "$token_answer" && exit 0
    [ "\$2" = "op://Morwen/home-assistant/url" ] && cat "$url_answer" && exit 0
    exit 1 ;;
esac
exit 1
STUB
cat > "$SANDBOX/bin/launchctl" <<STUB
#!/bin/sh
echo "\$*" >> "$calls"
case "\$1" in
  print) case "\$2" in */$label) [ -e "$loaded" ] ;; *) exit 0 ;; esac ;;
  bootout) rm -f "$loaded" ;;
  bootstrap) touch "$loaded" ;;
esac
STUB
chmod +x "$SANDBOX/bin/op" "$SANDBOX/bin/launchctl"
run() { HOME="$H" PATH="$SANDBOX/bin:$PATH" bash "$script" </dev/null; }
token=eyJhbGciOiJIUzI1NiJ9.test-token.signature_1
printf '%s\n' "$token" > "$token_answer"
printf 'https://ha.example.net:8123\n' > "$url_answer"
plist="$H/Library/LaunchAgents/$label.plist"
tokenfile="$H/.local/share/meeting-signal/token"

section "first run"
out=$(run 2>&1)
[ "$(cat "$tokenfile" 2>/dev/null)" = "$token" ] && pass "writes the token from 1Password" || fail "writes the token from 1Password" "$out"
[ "$(stat -f %Lp "$tokenfile" 2>/dev/null)" = 600 ] && pass "only its owner can read the token" || fail "only its owner can read the token" "$(stat -f %Lp "$tokenfile")"
[ "$(stat -f %Lp "$(dirname "$tokenfile")" 2>/dev/null)" = 700 ] && pass "nor list its folder" || fail "nor list its folder"
plutil -lint "$plist" >/dev/null 2>&1 && pass "writes a valid plist" || fail "writes a valid plist" "$out"
env_of() { plutil -extract "EnvironmentVariables.$1" raw -o - "$plist" 2>/dev/null; }
[ "$(env_of HA_URL)" = "https://ha.example.net:8123" ] && [ "$(env_of HA_TOKEN_FILE)" = "$tokenfile" ] \
  && [ "$(env_of MEETING_ENTITY)" = binary_sensor.mac_in_meeting ] && [ "$(env_of MEETING_PROCESSES)" = CptHost ] \
  && pass "gives the script its settings" || fail "gives the script its settings" "$(plutil -p "$plist")"
[ "$(plutil -extract StartInterval raw -o - "$plist")" = 60 ] && [ "$(plutil -extract RunAtLoad raw -o - "$plist")" = true ] \
  && pass "runs at load and every 60 seconds" || fail "runs at load and every 60 seconds"
args=$(for i in 0 1 2 3 4 5 6; do plutil -extract "ProgramArguments.$i" raw -o - "$plist"; echo; done)
grep -qF '/opt/homebrew/opt/python@3.14/bin/python3.14' <<< "$args" && grep -qF "$H/.local/bin/meeting-signal" <<< "$args" \
  && grep -qF "$H/Library/Logs/meeting-signal.log" <<< "$args" \
  && pass "runs the script with Homebrew's 3.14, by absolute path, into its log" || fail "runs the script with Homebrew's 3.14, by absolute path, into its log" "$args"
{ grep -qF "$token" "$plist" "$calls" || grep -qF "$token" <<< "$out"; } && fail "the token is in no plist, command line or output" || pass "the token is in no plist, command line or output"
grep -qx "bootstrap gui/$(id -u) $plist" "$calls" && pass "loads the job" || fail "loads the job" "$(cat "$calls")"

section "later runs"
: > "$calls"
before=$(cat "$plist" "$tokenfile")
out=$(run 2>&1)
[ "$(cat "$plist" "$tokenfile")" = "$before" ] && ! grep -qE '^(bootout|bootstrap)' "$calls" && [ -z "$out" ] \
  && pass "a second run changes nothing" || fail "a second run changes nothing" "$(cat "$calls") $out"
printf 'https://ha2.example.net\n' > "$url_answer"
: > "$calls"
run >/dev/null 2>&1
[ "$(env_of HA_URL)" = https://ha2.example.net ] && grep -q '^bootout' "$calls" && grep -q '^bootstrap' "$calls" \
  && pass "a new URL rewrites the plist and reloads the job" || fail "a new URL rewrites the plist and reloads the job" "$(cat "$calls")"
printf 'https://x"/><key>y</key>\n' > "$url_answer"
printf 'two words\n' > "$token_answer"
before=$(cat "$plist" "$tokenfile")
run >/dev/null 2>&1
[ "$(cat "$plist" "$tokenfile")" = "$before" ] && pass "answers that aren't a URL or a token leave both as they were" || fail "answers that aren't a URL or a token leave both as they were"
printf '#!/bin/sh\nexit 1\n' > "$SANDBOX/bin/op"
rm -f "$loaded"
: > "$calls"
out=$(run 2>&1); status=$?
[ "$status" = 0 ] && [ "$(cat "$plist" "$tokenfile")" = "$before" ] && grep -q '^bootstrap' "$calls" \
  && pass "without 1Password it keeps what it has and still loads the job" || fail "without 1Password it keeps what it has and still loads the job" "$status $out"
rm -rf "$SANDBOX"

summary
