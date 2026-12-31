#!/usr/bin/env bash
# Runs every test. Nothing here touches the machine running it: chezmoi works
# in throwaway homes, and no test reads 1Password, a key or a server.
#
#   bash tests/run.sh

set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

status=0

printf '\n=== tests/check-secrets.sh\n'
if sh tests/check-secrets.sh; then echo "  ok    no key material, fonts or 1Password templates"; else status=1; fi

tests=(
  tests/migrate-bin.sh
  tests/lib-fail.sh
  tests/lint.sh
  tests/check-roles.sh
  tests/allowed-signers.sh
  tests/guard-git.sh
  tests/guard-t3.sh
  tests/merge-check.sh
  tests/proof.sh
  tests/footguns.sh
  tests/comment-ratchet.sh
  tests/merge-notify.sh
  tests/guard-vault.sh
  tests/mktemp-fails.sh
  tests/warn-risky.sh
  tests/agent-gate.sh
  tests/route-reminder.sh
  tests/check-model-sheet.sh
  tests/check-doia.sh
  tests/check-tstack.sh
  tests/worktree.sh
  tests/worktree-ttl.sh
  tests/timed.sh
  tests/leftovers-sweep.sh
  tests/repo-snapshots.sh
  tests/mac-freeze.sh
  tests/storage-watch.sh
  tests/dock.sh
  tests/amethyst.sh
  tests/retire-orion-router.sh
  tests/hermes.sh
  tests/personal-backup.sh
  tests/amonsul-ssh.sh
  tests/deploy-gate.sh
  tests/rivendell-units.sh
  tests/reboot-check.sh
  tests/ansible.sh
  tests/ansible-no-log.sh
  tests/ansible-scan.sh
  tests/reaches-server-test.sh
  tests/apply-twice.sh
  tests/zsh-baseline.sh
  tests/zsh-trash.sh
  tests/tmux-window-name.sh
  tests/ssh-completion.sh
  tests/finder-view.sh
  tests/downloads-links.sh
  tests/monolisa.sh
  tests/ssh-local.sh
  tests/gmail-rules.sh
  tests/meeting-signal.sh
  tests/wake-signal.sh
  tests/takku-auto.sh
  tests/retire-worktree-clones.sh
  tests/firstmate.sh
  tests/run-dispatch.sh
)

# The tests share nothing, so they run side by side, TEST_JOBS at a time (one per
# core up to four unless set; TEST_JOBS=1 runs them one by one). Twelve at once
# on the mini ran into its 4000-process limit (fork: Resource temporarily
# unavailable) while other sessions were busy. Each one's output is kept
# and printed in the order above once all have finished. A test passes only by
# leaving its .ok behind, so one that never started fails too.
logs=$(mktemp -d) || exit 1
trap 'rm -rf "$logs"' EXIT
jobs=$(getconf _NPROCESSORS_ONLN)
[ "$jobs" -le 4 ] || jobs=4
# shellcheck disable=SC2016
printf '%s\n' "${tests[@]}" | xargs -P "${TEST_JOBS:-$jobs}" -I{} \
  sh -c 'bash "$1" > "$2/${1##*/}.log" 2>&1 < /dev/null && : > "$2/${1##*/}.ok"' _ {} "$logs"
for t in "${tests[@]}"; do
  printf '\n=== %s\n' "$t"
  cat "$logs/${t##*/}.log" 2>/dev/null || echo "  FAIL  never ran"
  [ -e "$logs/${t##*/}.ok" ] || status=1
done

if [ "$status" -eq 0 ]; then printf '\nall passed\n'; else printf '\nSOME FAILED\n'; fi
exit "$status"
