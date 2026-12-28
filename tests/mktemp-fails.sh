#!/usr/bin/env bash
# A test whose mktemp fails must stop, not carry on in the folder it was started
# from: `cd ""` succeeds without moving, so its scratch folder would be the
# checkout and its EXIT trap would rm -rf it.
#
#   bash tests/mktemp-fails.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

scratch="$(mktemp -d "${TMPDIR:-/tmp}/mktemp-fails.XXXXXX")" || exit 1
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/bin"
printf '#!/bin/sh\necho "mktemp: stand-in that always fails" >&2\nexit 1\n' > "$scratch/bin/mktemp"
# Off macOS most of these tests stop before their mktemp, and personal-backup's
# stops without age. These stand-ins get every one of them there.
printf '#!/bin/sh\necho Darwin\n' > "$scratch/bin/uname"
printf '#!/bin/sh\nexit 1\n' | tee "$scratch/bin/age" > "$scratch/bin/age-keygen"
chmod +x "$scratch/bin/"*

section "tests that make their own scratch folder"
for name in guard-vault personal-backup repo-snapshots worktree-ttl mac-freeze storage-watch; do
  dir="$scratch/$name"
  mkdir "$dir" && : > "$dir/sentinel"
  (cd "$dir" && PATH="$scratch/bin:$PATH" timeout -s KILL 30 bash "$REPO/tests/$name.sh" >/dev/null 2>&1 </dev/null)
  rc=$?
  [ -f "$dir/sentinel" ] && pass "$name leaves the folder it started in alone when mktemp fails" \
    || fail "$name deleted the folder it started in when mktemp failed"
  [ "$rc" != 0 ] && pass "$name stops with an error" || fail "$name carried on and exited 0"
done

summary
