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

sandbox agent-mini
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
rm -rf "$SANDBOX"

summary
