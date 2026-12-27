#!/usr/bin/env bash
# The Gmail rules and engine, run in Node with stand-ins for Google's services:
# both accounts' templates load, and the weekly review's own rules stay inside
# Carlos's limits. Reaches no account.
#
#   bash tests/gmail-rules.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

if ! command -v node >/dev/null 2>&1; then
  echo "gmail-rules: needs node; nothing checked"
  exit 0
fi

node "$REPO/tests/fixtures/gmail-rules.js"
