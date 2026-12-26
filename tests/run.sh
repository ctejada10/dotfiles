#!/usr/bin/env bash
# Runs every test. Nothing here touches the machine running it: chezmoi works
# in throwaway homes, and no test reads 1Password, a key or a server.
#
#   bash tests/run.sh

set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

status=0
run() {
  printf '\n=== %s\n' "$1"
  bash "$1" || status=1
}

printf '\n=== tests/check-secrets.sh\n'
if sh tests/check-secrets.sh; then echo "  ok    no key material, fonts or 1Password templates"; else status=1; fi

run tests/migrate-bin.sh
run tests/lib-fail.sh
run tests/lint.sh
run tests/check-roles.sh
run tests/allowed-signers.sh
run tests/guard-git.sh
run tests/guard-t3.sh
run tests/merge-check.sh
run tests/proof.sh
run tests/footguns.sh
run tests/comment-ratchet.sh
run tests/merge-notify.sh
run tests/guard-vault.sh
run tests/mktemp-fails.sh
run tests/warn-risky.sh
run tests/agent-gate.sh
run tests/route-reminder.sh
run tests/check-model-sheet.sh
run tests/check-doia.sh
run tests/check-tstack.sh
run tests/worktree.sh
run tests/worktree-ttl.sh
run tests/repo-snapshots.sh
run tests/mac-freeze.sh
run tests/storage-watch.sh
run tests/dock.sh
run tests/amethyst.sh
run tests/orion-router.sh
run tests/hermes.sh
run tests/personal-backup.sh
run tests/amonsul-ssh.sh
run tests/deploy-gate.sh
run tests/deploy-age-key.sh
run tests/rivendell-units.sh
run tests/reboot-check.sh
run tests/ansible.sh
run tests/ansible-no-log.sh
run tests/ansible-scan.sh
run tests/reaches-server-test.sh
run tests/apply-twice.sh
run tests/zsh-baseline.sh
run tests/zsh-trash.sh
run tests/tmux-window-name.sh
run tests/ssh-completion.sh
run tests/finder-view.sh
run tests/downloads-links.sh
run tests/monolisa.sh
run tests/ssh-local.sh
run tests/gmail-rules.sh
run tests/meeting-signal.sh
run tests/wake-signal.sh
run tests/takku-auto.sh
run tests/retire-worktree-clones.sh
run tests/firstmate.sh

if [ "$status" -eq 0 ]; then printf '\nall passed\n'; else printf '\nSOME FAILED\n'; fi
exit "$status"
