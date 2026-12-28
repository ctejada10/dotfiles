#!/usr/bin/env bash
# The Macs' ~/.ssh/config.local block: rendered for each role and run in a fake
# HOME with a stand-in op. Never reads 1Password or this Mac's ~/.ssh.
#
#   bash tests/ssh-local.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

if [ "$(uname)" != Darwin ]; then
  echo "ssh-local: the script runs on the Macs only; nothing to check here"
  exit 0
fi

src=$REPO/home/.chezmoiscripts/run_after_66-ssh-local.sh.tmpl

section "roles"
sandbox ci
[ -z "$(cz execute-template < "$src" | tr -d '[:space:]')" ] \
  && pass "renders to nothing in CI" || fail "renders to nothing in CI"
rm -rf "$SANDBOX"

sandbox laptop
script="$SANDBOX/ssh-local.sh"
cz execute-template < "$src" > "$script"
H="$SANDBOX/home"
mkdir -p "$SANDBOX/bin" "$H/.ssh"
answer="$SANDBOX/answer"
cat > "$SANDBOX/bin/op" <<STUB
#!/bin/sh
case "\$1" in
  whoami) exit 0 ;;
  read) [ "\$2" = "op://Private/Rivendell/ip" ] && cat "$answer" && exit 0; exit 1 ;;
esac
exit 1
STUB
chmod +x "$SANDBOX/bin/op"
run() { HOME="$H" PATH="$SANDBOX/bin:$PATH" bash "$script" </dev/null; }
printf '192.0.2.10\n' > "$answer"
printf 'Host extra\n  HostName extra.example\n' > "$H/.ssh/config.local"

section "writes the block"
out=$(run 2>&1)
want='# >>> tilde: server addresses (from 1Password; edits here are replaced)
Host rivendell rivendell.middlearth.io
  HostName 192.0.2.10
  HostKeyAlias [rivendell.middlearth.io]:69
# <<< tilde: server addresses'
got=$(sed -n '1,/^# <<< tilde/p' "$H/.ssh/config.local")
[ "$got" = "$want" ] && pass "puts Rivendell's IP and host key alias first" || fail "puts Rivendell's IP and host key alias first" "$got $out"
grep -qxF 'Host extra' "$H/.ssh/config.local" && pass "keeps the machine's own lines" || fail "keeps the machine's own lines"
[ "$(stat -f %Lp "$H/.ssh/config.local")" = 600 ] && pass "only its owner can read it" || fail "only its owner can read it" "$(stat -f %Lp "$H/.ssh/config.local")"

section "later runs"
before=$(cat "$H/.ssh/config.local")
run >/dev/null 2>&1
[ "$(cat "$H/.ssh/config.local")" = "$before" ] && pass "a second run changes nothing" || fail "a second run changes nothing"
printf '192.0.2.11\n' > "$answer"
run >/dev/null 2>&1
[ "$(grep -c '^# >>> tilde' "$H/.ssh/config.local")" = 1 ] && grep -qxF '  HostName 192.0.2.11' "$H/.ssh/config.local" \
  && pass "a new IP replaces the block, not adds one" || fail "a new IP replaces the block, not adds one" "$(cat "$H/.ssh/config.local")"
printf 'not an address; rm -rf /\n' > "$answer"
out=$(run 2>&1)
grep -qxF '  HostName 192.0.2.11' "$H/.ssh/config.local" \
  && pass "an answer that isn't an IP leaves the file as it was" || fail "an answer that isn't an IP leaves the file as it was" "$out"
printf '#!/bin/sh\nexit 1\n' > "$SANDBOX/bin/op"
out=$(run 2>&1); status=$?
[ "$status" = 0 ] && grep -qxF '  HostName 192.0.2.11' "$H/.ssh/config.local" \
  && grep -q "1Password's CLI isn't available" <<< "$out" \
  && pass "without 1Password it warns and leaves the file" || fail "without 1Password it warns and leaves the file" "$status $out"

section "an end marker that was edited away"
cat > "$SANDBOX/bin/op" <<STUB
#!/bin/sh
case "\$1" in
  whoami) exit 0 ;;
  read) cat "$answer"; exit 0 ;;
esac
exit 1
STUB
printf '192.0.2.12\n' > "$answer"
printf '%s\n' '# >>> tilde: server addresses (from 1Password; edits here are replaced)' 'Host rivendell' '  HostName 192.0.2.11' \
  '# <<< tilde: edited' 'Host mine' '  HostName mine.example' > "$H/.ssh/config.local"
before=$(cat "$H/.ssh/config.local")
out=$(run 2>&1); status=$?
[ "$(cat "$H/.ssh/config.local")" = "$before" ] && pass "leaves the file as it was, the machine's own Host blocks included" \
  || fail "leaves the file as it was, the machine's own Host blocks included" "$(cat "$H/.ssh/config.local")"
grep -q "end marker" <<< "$out" && [ "$status" = 0 ] && pass "and says why" || fail "and says why" "$status $out"
rm -rf "$SANDBOX"

summary
