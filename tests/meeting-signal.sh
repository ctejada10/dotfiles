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

# The laptop and the mini are macOS roles: chezmoi init refuses them on Linux.
others=("ci")
[ "$(uname)" = Darwin ] && others=("ci" "agent-mini" "agent-mini arnor" "laptop test-laptop")

section "only arnor"
grep -q 'ctejada10/morwen.*fd64e41' < <(head -4 "$REPO/home/dot_local/bin/executable_meeting-signal" | tr '\n' ' ') \
  && pass "the script names the morwen commit it came from" || fail "the script names the morwen commit it came from"
for who in "${others[@]}"; do
  # shellcheck disable=SC2086
  sandbox $who >/dev/null 2>&1
  [ -z "$(cz execute-template < "$src" | tr -d '[:space:]')" ] \
    && pass "the setup script renders to nothing as $who" || fail "the setup script renders to nothing as $who"
  grep -q 'meeting-signal' < <(cz managed --include=files 2>/dev/null) \
    && fail "manages nothing of it as $who" "$(cz managed --include=files | grep meeting-signal)" || pass "manages nothing of it as $who"
  rm -rf "$SANDBOX"
done

if [ "$(uname)" != Darwin ]; then
  echo "meeting-signal: arnor is a Mac; nothing more to check here"
  summary
  exit
fi

sandbox laptop arnor arnor >/dev/null 2>&1
grep -qx '.local/bin/meeting-signal' < <(cz managed 2>/dev/null) \
  && pass "arnor gets the script in ~/.local/bin" || fail "arnor gets the script in ~/.local/bin" "$(cz managed | grep meeting)"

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
# Files in the sandbox steer the stand-ins: op-fails makes op read print its
# answer and still fail; no-session takes away the login session;
# bootout-fails leaves the job loaded after a bootout.
op_stub() {
  cat > "$SANDBOX/bin/op" <<STUB
#!/bin/sh
case "\$1" in
  whoami) exit 0 ;;
  read)
    [ "\$2" = "op://Morwen/home-assistant-meeting-signal/credential" ] && cat "$token_answer"
    [ "\$2" = "op://Morwen/home-assistant/url" ] && cat "$url_answer"
    [ -e "$SANDBOX/op-fails" ] && exit 1
    exit 0 ;;
esac
exit 1
STUB
  chmod +x "$SANDBOX/bin/op"
}
op_stub
cat > "$SANDBOX/bin/launchctl" <<STUB
#!/bin/sh
echo "\$*" >> "$calls"
case "\$1" in
  print) case "\$2" in */$label) [ -e "$loaded" ] ;; *) [ ! -e "$SANDBOX/no-session" ] ;; esac ;;
  bootout) [ -e "$SANDBOX/bootout-fails" ] && exit 1; rm -f "$loaded" ;;
  bootstrap) [ -e "$loaded" ] && exit 37; touch "$loaded" ;;
esac
STUB
printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/bin/sleep"
chmod +x "$SANDBOX/bin/launchctl" "$SANDBOX/bin/sleep"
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
  && grep -qF "$H/Library/Logs/meeting-signal/meeting-signal.log" <<< "$args" \
  && pass "runs the script with Homebrew's 3.14, by absolute path, into its log" || fail "runs the script with Homebrew's 3.14, by absolute path, into its log" "$args"
{ grep -qF "$token" "$plist" "$calls" || grep -qF "$token" <<< "$out"; } && fail "the token is in no plist, command line or output" || pass "the token is in no plist, command line or output"
grep -qx "bootstrap gui/$(id -u) $plist" "$calls" && pass "loads the job" || fail "loads the job" "$(cat "$calls")"
log="$H/Library/Logs/meeting-signal/meeting-signal.log"
wrapper=$(plutil -extract ProgramArguments.2 raw -o - "$plist")
/bin/sh -c "$wrapper" meeting-signal "$log" /bin/echo first 2>/dev/null
[ "$(cat "$log" 2>/dev/null)" = first ] && pass "the job's command starts its log" || fail "the job's command starts its log" "$(cat "$log" 2>&1)"
seq 1 120000 > "$log"
/bin/sh -c "$wrapper" meeting-signal "$log" /bin/echo last
[ "$(wc -l < "$log" | tr -d ' ')" = 2001 ] && [ "$(tail -1 "$log")" = last ] && [ "$(sed -n 1p "$log")" = 118001 ] \
  && pass "and cuts it to its last 2000 lines once it passes 512 KB" || fail "and cuts it to its last 2000 lines once it passes 512 KB" "$(wc -l < "$log") $(tail -1 "$log")"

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
touch "$SANDBOX/bootout-fails"
printf 'https://ha3.example.net\n' > "$url_answer"
: > "$calls"
run >/dev/null 2>&1
rm -f "$SANDBOX/bootout-fails"
: > "$calls"
run >/dev/null 2>&1
grep -q '^bootout' "$calls" && grep -q '^bootstrap' "$calls" && [ -e "$H/Library/Logs/meeting-signal/.loaded" ] \
  && pass "a reload that failed is tried again on the next run" || fail "a reload that failed is tried again on the next run" "$(cat "$calls")"
chmod 644 "$tokenfile"
run >/dev/null 2>&1
[ "$(stat -f %Lp "$tokenfile")" = 600 ] && pass "puts the token back to mode 600" || fail "puts the token back to mode 600" "$(stat -f %Lp "$tokenfile")"
before=$(cat "$plist" "$tokenfile")
touch "$SANDBOX/op-fails"
printf 'eyJ.partial\n' > "$token_answer"
printf 'https://partial.example\n' > "$url_answer"
run >/dev/null 2>&1
rm -f "$SANDBOX/op-fails"
[ "$(cat "$plist" "$tokenfile")" = "$before" ] && pass "an op read that fails changes nothing, whatever it printed" || fail "an op read that fails changes nothing, whatever it printed"
printf 'https://x"/><key>y</key>\n' > "$url_answer"
printf 'two words\n' > "$token_answer"
before=$(cat "$plist" "$tokenfile")
run >/dev/null 2>&1
[ "$(cat "$plist" "$tokenfile")" = "$before" ] && pass "answers that aren't a URL or a token leave both as they were" || fail "answers that aren't a URL or a token leave both as they were"
touch "$SANDBOX/no-session"
rm -f "$loaded"
: > "$calls"
out=$(run 2>&1); status=$?
rm -f "$SANDBOX/no-session"
[ "$status" = 0 ] && ! grep -q '^bootstrap' "$calls" && grep -q 'no login session' <<< "$out" \
  && pass "with no login session it loads nothing and says so" || fail "with no login session it loads nothing and says so" "$status $out"
printf '#!/bin/sh\nexit 1\n' > "$SANDBOX/bin/op"
chmod 644 "$tokenfile"
chmod 755 "$(dirname "$tokenfile")"
: > "$calls"
out=$(run 2>&1); status=$?
[ "$status" = 0 ] && [ "$(cat "$plist" "$tokenfile")" = "$before" ] && grep -q '^bootstrap' "$calls" \
  && [ "$(stat -f %Lp "$tokenfile")" = 600 ] && [ "$(stat -f %Lp "$(dirname "$tokenfile")")" = 700 ] \
  && pass "without 1Password it keeps what it has, puts back 600 and 700, and still loads the job" || fail "without 1Password it keeps what it has, puts back 600 and 700, and still loads the job" "$status $out"

section "before the token exists"
op_stub
rm -rf "$H/.local/share/meeting-signal" "$H/Library/LaunchAgents/$label.plist" "$H/Library/Logs/meeting-signal" "$loaded"
: > "$token_answer"
printf 'https://ha.example.net\n' > "$url_answer"
: > "$calls"
out=$(run 2>&1); status=$?
[ "$status" = 0 ] && ! grep -q '^bootstrap' "$calls" && [ ! -e "$plist" ] && grep -q 'Long-lived access tokens' <<< "$out" \
  && pass "with no token item it writes no plist, loads nothing and says how to make one" || fail "with no token item it writes no plist, loads nothing and says how to make one" "$status $out"
printf '%s\n' "$token" > "$token_answer"
: > "$calls"
run >/dev/null 2>&1
grep -q '^bootstrap' "$calls" && pass "and loads the job once the token is there" || fail "and loads the job once the token is there" "$(cat "$calls")"
rm -rf "$SANDBOX"

summary
