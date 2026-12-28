#!/usr/bin/env bash
# allowed_signers: a retired signing key stays so old signatures still verify,
# but only with a valid-before date, or it would vouch for new commits too.
#
#   bash tests/allowed-signers.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

src="$REPO/home/private_dot_ssh/allowed_signers.tmpl"
retired=$(sed -n '/^  retiredSigning:/,/^  [a-z]/s/^    - public: "\(.*\)"$/\1/p' "$REPO/home/.chezmoidata/keys.yaml")
[ -n "$retired" ] && pass "keys.yaml lists a retired signing key" || fail "keys.yaml lists a retired signing key"

# Every role renders the retired keys, and agent-mini renders on macOS only.
role=agent-mini
[ "$(uname)" = Linux ] && role=ci
sandbox "$role"
out=$(cz execute-template < "$src" 2>&1)
while IFS= read -r key; do
  [ -n "$key" ] || continue
  line=$(grep -F "$key" <<< "$out")
  if grep -qE ' valid-before="[0-9]{8}([0-9]{4}([0-9]{2})?)?Z?" ' <<< "$line"; then
    pass "the retired key ${key: -12} carries a valid-before date"
  else
    fail "the retired key ${key: -12} carries a valid-before date" "$line"
  fi
done <<< "$retired"

# The rendered line's options, with a throwaway key in place of the retired
# one (whose private half is gone), run through ssh-keygen: a signature made
# before the date verifies, one made after it doesn't. 20261030Z is the date
# in keys.yaml; change the two verify times with it.
key=$(head -n 1 <<< "$retired")
line=$(grep -F "$key" <<< "$out" | head -n 1)
principal=${line%% *}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/allowed-signers.XXXXXX") || { fail "a temp folder for the verify check"; summary; exit 1; }
ssh-keygen -q -t ed25519 -N '' -f "$tmp/k" -C throwaway
printf 'a commit\n' > "$tmp/data"
ssh-keygen -q -Y sign -f "$tmp/k" -n git "$tmp/data" 2>/dev/null
printf '%s\n' "${line/"$key"/$(cut -d' ' -f1,2 "$tmp/k.pub")}" > "$tmp/signers"
verify() { ssh-keygen -Y verify -f "$tmp/signers" -I "$principal" -n git -s "$tmp/data.sig" -Overify-time="$1" < "$tmp/data" >/dev/null 2>&1; }
if verify 20261029Z && ! verify 20261031Z; then
  pass "ssh-keygen accepts a signature before valid-before and rejects one after it"
else
  fail "ssh-keygen accepts a signature before valid-before and rejects one after it" "$line"
fi
rm -rf "$tmp"
rm -rf "$SANDBOX"

summary
