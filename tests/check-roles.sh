#!/usr/bin/env bash
# What each role gets, and what it must never get. Checks the target state
# chezmoi computes, not the source files, so a template mistake shows up here.

set -uo pipefail
. "$(dirname "$0")/lib.sh"

# managed <role>: the target paths that role would get.
managed() {
  sandbox "$1" >/dev/null 2>&1
  cz managed --include=all --path-style=relative 2>/dev/null | sort
  cleanup_sandbox
}

# Paths no role may ever manage: written by tools, or holding secrets.
never='^((\.claude\.json|\.claude/(\.credentials\.json|backups|cache|file-history|history\.jsonl|ide|MAINTENANCE\.md|paste-cache|plans|plugins|projects|scheduled-tasks|session-env|sessions|settings\.local\.json|setup-intake\.md|shell-snapshots|skills/synced|spares|state|statsig|telemetry|todos|uploads)|\.claude/\.ponytail-[^/]*|\.claude/ponytail-statusline\.sh|\.claude/skills/no-mistakes|\.agents|\.no-mistakes|\.colima|\.docker/config\.json|firstmate|\.local/share/firstmate|\.treehouse|worktrees|Library/Application Support/email-workflow|\.claude-api|\.t3|\.codex/auth\.json|\.hermes/\.env|\.local/share/(meeting|wake)-signal|\.config/(gh|op|rclone|sops)|Library/Application Support/sops|\.ssh/known_hosts|\.ssh/[^/]*_signing|\.ssh/id_[^/]*|\.ssh/arnor(_claude)?)(/.*)?|agent-drafts/.+)$'

has()   { grep -qxF "$2" <<< "$1"; }
lacks() { ! grep -qxF "$2" <<< "$1"; }

roles=(ci laptop agent-mini)
[ "$(uname)" = Linux ] && roles=(ci server)

for role in "${roles[@]}"; do
  section "role $role"
  list=$(managed "$role")
  bad=$(grep -E "$never" <<< "$list" || true)
  if [ -z "$bad" ]; then pass "manages nothing on the never list"; else fail "manages nothing on the never list" "$bad"; fi
  if [ "$role" = agent-mini ]; then
    has "$list" ".claude/hooks/route-reminder.sh" && has "$list" ".claude/routing.md" \
      && pass "has the router and its rules" || fail "has the router and its rules"
    has "$list" ".claude/agents/adversarial-reviewer.md" && has "$list" ".claude/skills/pack-threat-model/SKILL.md" \
      && pass "has the adversarial reviewer and its packs" || fail "has the adversarial reviewer and its packs"
    has "$list" ".local/bin/proof" && has "$list" ".claude/skills/verify/SKILL.md" && has "$list" ".claude/skills/gardener/SKILL.md" \
      && has "$list" ".local/bin/footguns" && has "$list" ".claude/skills/footgun-sweep/SKILL.md" \
      && has "$list" ".local/bin/comment-ratchet" && has "$list" ".claude/skills/comment-audit/SKILL.md" \
      && pass "has the proof recorder, the verify skill and the gardener" \
      || fail "has the proof recorder, the verify skill and the gardener"
  else
    lacks "$list" ".claude/hooks/route-reminder.sh" && lacks "$list" ".claude/routing.md" \
      && pass "has no router" || fail "has no router" "$(grep -E 'route-reminder|routing\.md' <<< "$list")"
    grep -qE '^(\.local/bin/(proof|footguns|comment-ratchet)|\.claude/skills/(verify|gardener|footgun-sweep|comment-audit)/)' <<< "$list" \
      && fail "has no proof recorder, verify skill or gardener" "$(grep -E '^(\.local/bin/(proof|footguns|comment-ratchet)|\.claude/skills/(verify|gardener|footgun-sweep|comment-audit)/)' <<< "$list")" \
      || pass "has no proof recorder, verify skill or gardener"
    grep -qE '^\.claude/(agents/adversarial-reviewer\.md|skills/pack-)' <<< "$list" \
      && fail "has no adversarial reviewer" "$(grep -E '^\.claude/(agents/adversarial-reviewer|skills/pack-)' <<< "$list")" \
      || pass "has no adversarial reviewer"
  fi

  case "$role" in
    laptop)
      lacks "$list" ".claude/pstack-models.md" && pass "has no pstack model sheet" || fail "has no pstack model sheet"
      has "$list" ".claude/rules/job-search.md" && pass "has the job-search rules" || fail "has the job-search rules"
      lacks "$list" ".claude/claude-rules.md" && lacks "$list" ".local/share/dotfiles/t3-pstack/models.md" \
        && pass "has no agent rules or t3-pstack sheet" || fail "has no agent rules or t3-pstack sheet"
      bad=$(grep -E '^\.codex|^\.claude/(skills/(rpi-|grill|to-spec|i-have-adhd|github-actions|openscad|read-only-log|frontend-e2e|codebase-design|domain-modeling|improve-codebase|writing-for-agents|go/|pack-)|agents/(rpi-|ecc-|adversarial-reviewer))|^\.local/share/(openscad|georgeskills|dotfiles/git/read)' <<< "$list" | grep -v '^\.local/share/dotfiles/git/read-only-hooks' || true)
      [ -z "$bad" ] && pass "has no development rules, skills, agents or tools" || fail "has no development rules, skills, agents or tools" "$bad"
      has "$list" "Library/CloudStorage/Dropbox/config-files/1Password/ssh/agent.toml" \
        && pass "writes 1Password's agent.toml into Dropbox's config-files" || fail "writes 1Password's agent.toml into Dropbox's config-files"
      has "$list" ".amethyst.yml" \
        && has "$list" "Library/Application Support/Amethyst/Layouts/center.js" \
        && has "$list" "Library/Application Support/Amethyst/Layouts/tall-left.js" \
        && has "$list" "Library/Application Support/Amethyst/Layouts/grid.js" \
        && has "$list" "Library/Application Support/Amethyst/Layouts/bsp-left.js" \
        && pass "has Amethyst's config and custom layouts" || fail "has Amethyst's config and custom layouts"
      old=$(grep -E '^(\.hammerspoon|\.local/bin/layout-hud|Library/LaunchAgents/com\.carlosetejada\.(amethyst|layout-hud)|Library/Application Support/Amethyst/Layouts/float\.js)' <<< "$list" || true)
      [ -z "$old" ] && pass "has no Hammerspoon, layout HUD, float layout or Amethyst LaunchAgent" \
        || fail "has no Hammerspoon, layout HUD, float layout or Amethyst LaunchAgent" "$old"
      has "$list" ".config" && pass "manages the ~/.config link" || fail "manages the ~/.config link"
      grep -q '^\.config/' <<< "$list" && fail "manages nothing inside ~/.config" "$(grep '^\.config/' <<< "$list")" || pass "manages nothing inside ~/.config"
      lacks "$list" ".ssh/authorized_keys" && pass "has no authorized_keys" || fail "has no authorized_keys"
      lacks "$list" "agent-drafts" && pass "has no agent-drafts" || fail "has no agent-drafts"
      ;;
    agent-mini)
      lacks "$list" ".claude/pstack-models.md" && pass "has no pstack model sheet" || fail "has no pstack model sheet"
      grep -q 'Dropbox/config-files' <<< "$list" && fail "writes nothing into Dropbox's config-files" || pass "writes nothing into Dropbox's config-files"
      grep -qE '^(\.amethyst\.yml|\.hammerspoon|Library/Application Support/Amethyst|Library/LaunchAgents/com\.carlosetejada\.(amethyst|layout-hud))' <<< "$list" && fail "has no Amethyst, Hammerspoon or layout HUD" || pass "has no Amethyst, Hammerspoon or layout HUD"
      grep -q '^\.config' <<< "$list" && fail "keeps a local ~/.config, untouched" || pass "keeps a local ~/.config, untouched"
      has "$list" "agent-drafts" && pass "has agent-drafts" || fail "has agent-drafts"
      # The laptop logs in to the mini with its 1Password login key, and the
      # phone and the iPad each with their own key once keys.yaml holds it.
      login_pub=$(sed -n '/^  login:/,/^  signing:/s/^    public: "\(.*\)"$/\1/p' "$REPO/home/.chezmoidata/keys.yaml")
      sandbox agent-mini >/dev/null 2>&1
      ak=$(cz --override-data '{"ssh":{"devices":{"iphone":"","ipad":""}}}' cat "$SANDBOX/home/.ssh/authorized_keys" 2>/dev/null)
      ak_device=$(cz --override-data '{"ssh":{"devices":{"iphone":"ecdsa-sha2-nistp256 AAAAtest iphone","ipad":""}}}' \
        cat "$SANDBOX/home/.ssh/authorized_keys" 2>/dev/null)
      # sshd reads it whatever its mode, so only the owner may write it, and
      # nobody else needs to read it either.
      cz apply --recursive=false "$SANDBOX/home/.ssh" "$SANDBOX/home/.ssh/authorized_keys" >/dev/null 2>&1
      ak_mode=$(stat -f %Lp "$SANDBOX/home/.ssh/authorized_keys" 2>/dev/null)
      cleanup_sandbox
      [ "$ak_mode" = 600 ] && pass "writes authorized_keys as 0600" || fail "writes authorized_keys as 0600" "mode: ${ak_mode:-not written}"
      [ -n "$login_pub" ] && [ "$ak" = "$login_pub" ] \
        && pass "authorizes only the laptop's login key while no device has one" \
        || fail "authorizes only the laptop's login key while no device has one" "$ak"
      [ "$ak_device" = "$login_pub"$'\n'"ecdsa-sha2-nistp256 AAAAtest iphone" ] \
        && pass "authorizes a device's key once keys.yaml holds it" \
        || fail "authorizes a device's key once keys.yaml holds it" "$ak_device"
      grep -q '^src/' <<< "$list" && fail "has no ~/src externals" || pass "has no ~/src externals"
      lacks "$list" ".claude/skills/draft-email-reply/SKILL.md" && pass "has no personal skills" || fail "has no personal skills"
      lacks "$list" ".claude/rules/job-search.md" && pass "has no job-search rules" || fail "has no job-search rules"
      for path in .codex/AGENTS.md .claude/skills/rpi-create-plan/SKILL.md \
                  .claude/skills/grill-me/SKILL.md .claude/agents/ecc-python-reviewer.md \
                  .claude/skills/github-actions-hardening/SKILL.md .claude/skills/openscad-bosl2 .claude/claude-rules.md \
                  .local/share/dotfiles/t3-pstack/models.md \
                  .local/share/openscad/libraries/BOSL2 .local/share/georgeskills; do
        has "$list" "$path" && pass "has $path" || fail "has $path"
      done
      grep -q '^\.claude/skills/go' <<< "$list" && fail "has no /go skill" "$(grep '^\.claude/skills/go' <<< "$list")" || pass "has no /go skill"
      ;;
    server)
      has "$list" ".claude/pstack-models.md" && pass "has the pstack model sheet" || fail "has the pstack model sheet"
      grep -q '^\.ssh' <<< "$list" && fail "has nothing under ~/.ssh" || pass "has nothing under ~/.ssh"
      grep -q '^src/' <<< "$list" && fail "has no ~/src repos" || pass "has no ~/src repos"
      ;;
  esac
done

if [ "$(uname)" = Darwin ]; then
  section "the mini's remote access"
  settings_tmpl="$REPO/home/.chezmoiscripts/run_after_30-macos-settings.sh.tmpl"
  sandbox agent-mini >/dev/null 2>&1
  mini=$(cz execute-template < "$settings_tmpl" 2>/dev/null)
  cleanup_sandbox
  sandbox laptop >/dev/null 2>&1
  laptop=$(cz execute-template < "$settings_tmpl" 2>/dev/null)
  cleanup_sandbox
  for line in "PasswordAuthentication no" "KbdInteractiveAuthentication no" "PermitRootLogin no" \
              "AuthenticationMethods publickey" "MaxAuthTries 3" "LoginGraceTime 30" \
              "ClientAliveInterval 300" "ClientAliveCountMax 2" "AllowTcpForwarding local" \
              "AllowAgentForwarding no" "AllowUsers \$me\""; do
    grep -qxF "$line" <<< "$mini" && pass "the mini's sshd drop-in sets $line" || fail "the mini's sshd drop-in sets $line"
  done
  # The account the apply runs as, which is the one the laptop's key is in.
  grep -qxF "me=\"$(id -un)\"" <<< "$mini" && pass "the drop-in and both lists name the account the apply runs as" \
    || fail "the drop-in and both lists name the account the apply runs as" "$(grep '^me=' <<< "$mini")"
  grep -qx 'UsePAM.*' <<< "$mini" && fail "the mini leaves UsePAM to Apple" || pass "the mini leaves UsePAM to Apple"
  # sshd reads sshd_config.d in lexical order and keeps the first value.
  dropin=$(sed -n 's|^keyonly=/etc/ssh/sshd_config.d/||p' <<< "$mini")
  [ -n "$dropin" ] && [ "$(printf '%s\n' "$dropin" 100-macos.conf | LC_ALL=C sort | head -1)" = "$dropin" ] \
    && pass "the drop-in sorts before Apple's 100-macos.conf" || fail "the drop-in sorts before Apple's 100-macos.conf" "$dropin"
  for group in ssh screensharing; do
    grep -qx "only_me $group .*" <<< "$mini" && pass "the mini limits com.apple.access_$group to its account" \
      || fail "the mini limits com.apple.access_$group to its account"
  done
  # The calls whole, in order: block-all off, then the firewall and stealth
  # mode on, each with the text socketfilterfw prints when it's right.
  calls=$(grep '^fw_ensure ' <<< "$mini")
  want_calls='fw_ensure --getblockall --setblockall off "set to disabled" "the firewall'"'"'s block-all"
fw_ensure --getglobalstate --setglobalstate on "State = [12]" "the firewall"
fw_ensure --getstealthmode --setstealthmode on "mode is on" "stealth mode"'
  [ "$calls" = "$want_calls" ] \
    && pass "the mini turns block-all off before the firewall on, then stealth mode" \
    || fail "the mini turns block-all off before the firewall on, then stealth mode" "$calls"
  grep -q -- '--setblockall on' <<< "$mini" && fail "the mini never turns block-all on" || pass "the mini never turns block-all on"
  # Stealth mode set while the firewall's own change is still landing never
  # takes effect, so every change waits before the next.
  grep -qE '^ +sleep [1-9]' < <(sed -n '/^fw_ensure() {$/,/^}$/p' <<< "$mini") \
    && pass "the mini lets each firewall change land before the next" \
    || fail "the mini lets each firewall change land before the next"
  # Code, not comments: the laptop renders none of it.
  [ -n "$laptop" ] && ! grep -qE '^ *(only_me|fw_ensure) |dseditgroup|socketfilterfw|keyonly=' <<< "$laptop" \
    && pass "the laptop's SSH, sharing lists and firewall are left alone" \
    || fail "the laptop's SSH, sharing lists and firewall are left alone"

  # The playbook connects to each server's address, so the laptop's Host line
  # has to match it too, or the run offers every key the agent holds.
  section "the laptop's SSH config"
  sandbox laptop >/dev/null 2>&1
  config=$(cz execute-template < "$REPO/home/private_dot_ssh/config.tmpl" 2>/dev/null)
  pairs=$(cz execute-template '{{ range $n, $h := .hosts }}{{ $n }} {{ $h.address }}{{ "\n" }}{{ end }}' 2>/dev/null)
  cleanup_sandbox
  while read -r name address; do
    [ -n "$name" ] || continue
    if [ "$name" = "$address" ]; then want="Host $name"; else want="Host $name $address"; fi
    grep -qxF "$want" <<< "$config" && pass "$name's Host line matches what the playbook connects to" \
      || fail "$name's Host line matches what the playbook connects to" "$(grep "^Host $name" <<< "$config")"
  done <<< "$pairs"
  # A server whose public name fronts Cloudflare (rivendell) is reached by the
  # address in ~/.ssh/config.local, which comes before every generated Host.
  first_host=$(grep -n '^Host ' <<< "$config" | head -n 1 | cut -d: -f1)
  local_at=$(grep -nxF 'Include ~/.ssh/config.local' <<< "$config" | head -n 1 | cut -d: -f1)
  [ -n "$local_at" ] && [ -n "$first_host" ] && [ "$local_at" -lt "$first_host" ] \
    && pass "the laptop reads ~/.ssh/config.local before its servers" \
    || fail "the laptop reads ~/.ssh/config.local before its servers" "$(head -n 12 <<< "$config")"

  # The drop-in's list, run with a stand-in ssh that knows what Ubuntu
  # 24.04's OpenSSH 9.6 knows: no ML-KEM, and sntrup only by its old name.
  section "the mini's sshd key exchange"
  kexdir=$(mktemp -d)
  printf '#!/bin/sh\nprintf "%%s\\n" diffie-hellman-group14-sha256 curve25519-sha256 curve25519-sha256@libssh.org sntrup761x25519-sha512@openssh.com\n' > "$kexdir/ssh"
  chmod +x "$kexdir/ssh"
  snippet=$(sed -n '/^kex_known=/,/^done$/p' <<< "$mini")
  got=$(bash -c "${snippet//\/usr\/bin\/ssh/$kexdir/ssh}"$'\nprintf %s "$kex"')
  [ "$got" = "sntrup761x25519-sha512@openssh.com,curve25519-sha256,curve25519-sha256@libssh.org" ] \
    && pass "keeps kex.yaml's order and only what sshd knows" || fail "keeps kex.yaml's order and only what sshd knows" "$got"
  rm -rf "$kexdir"
  grep -qxF 'KexAlgorithms $kex"' <<< "$mini" && pass "the drop-in sets KexAlgorithms, when there's one to set" || fail "the drop-in sets KexAlgorithms, when there's one to set"

  # The drop-in's whole flow, with /etc/ssh in a throwaway folder and ssh,
  # sshd, sudo and launchctl stood in for. sshd -t refuses a bare
  # KexAlgorithms, as the real one does.
  dropin_run() { # <kex names or ""> <can_root 0|1> <installed: none|old|stale>
    local w; w=$(mktemp -d)
    mkdir -p "$w/etc/ssh/sshd_config.d" "$w/home/.ssh"
    echo 'ssh-ed25519 AAAAtest laptop' > "$w/home/.ssh/authorized_keys"
    : > "$w/etc/ssh/ssh_host_ed25519_key.pub"
    printf '#!/bin/sh\nfor k in %s; do echo "$k"; done\n' "$1" > "$w/kexlist"; chmod +x "$w/kexlist"
    if [ "$3" != none ]; then # old: before key exchange was in it; stale: with an older list
      sed -n '/^keyonly_want="/,/^AllowUsers \$me"$/p' <<< "$mini" > "$w/want.sh"
      # shellcheck disable=SC2034,SC2154 # want.sh is the script's own assignment, which reads me
      (me=$(id -un); . "$w/want.sh"; printf '%s\n' "$keyonly_want") > "$w/etc/ssh/sshd_config.d/010-dotfiles-keyonly.conf"
      [ "$3" = old ] || echo 'KexAlgorithms curve25519-sha256@libssh.org' >> "$w/etc/ssh/sshd_config.d/010-dotfiles-keyonly.conf"
    fi
    { printf '%s\n' 'set -uo pipefail' "HOME=$w/home CHECK=0 CHANGED=0 UNCHANGED=0 SKIPPED=0 FAILED=0 me=$(id -un)" \
        'say() { echo "say: $*"; }; warn() { echo "warn: $*"; }; listening() { return 0; }' \
        'stat() { echo "root:wheel 644"; }' "can_root() { [ $2 = 1 ]; }" \
        "ssh() { touch $w/live; echo 'x: Permission denied (publickey).'; }" \
        'as_root() { case $1 in /usr/sbin/sshd) ! grep -qx "KexAlgorithms *" "$keyonly" ;; install) cp "${@: -2:1}" "${@: -1}" ;; launchctl) : ;; mktemp) mktemp "$2" ;; *) "$@" ;; esac; }'
      { sed -n '/^kex_known=/,/^done$/p' <<< "$mini"; sed -n '/^keyonly=/,/^# The application firewall/p' <<< "$mini"; } \
        | sed "s|/usr/bin/ssh -Q kex|$w/kexlist|; s|/etc/ssh|$w/etc/ssh|g"
      echo 'echo "keyonly_in=$keyonly_in"'
    } > "$w/s.sh"
    /bin/bash "$w/s.sh" 2>&1
    [ -e "$w/live" ] && echo "live check ran"
    cat "$w/etc/ssh/sshd_config.d/010-dotfiles-keyonly.conf" 2>/dev/null
    rm -rf "$w"
  }
  out=$(dropin_run "curve25519-sha256" 0 old)
  grep -qx 'keyonly_in=1' <<< "$out" && grep -qx 'live check ran' <<< "$out" && ! grep -q 'still takes passwords' <<< "$out" \
    && pass "a hardened mini without sudo stays key-only and checked" || fail "a hardened mini without sudo stays key-only and checked" "$out"
  out=$(dropin_run "curve25519-sha256" 0 stale)
  grep -qx 'keyonly_in=1' <<< "$out" && grep -qx 'live check ran' <<< "$out" && ! grep -q 'still takes passwords' <<< "$out" \
    && pass "so does one whose key exchange list is older" || fail "so does one whose key exchange list is older" "$out"
  out=$(dropin_run "" 1 none)
  grep -qx 'PasswordAuthentication no' <<< "$out" && ! grep -q '^KexAlgorithms' <<< "$out" \
    && pass "with no key exchange to set, the mini still turns key-only" || fail "with no key exchange to set, the mini still turns key-only" "$out"
  out=$(dropin_run "curve25519-sha256" 1 old)
  grep -qx 'KexAlgorithms curve25519-sha256' <<< "$out" && grep -q 'say: made SSH key-only' <<< "$out" \
    && pass "with sudo, the drop-in gains KexAlgorithms" || fail "with sudo, the drop-in gains KexAlgorithms" "$out"
fi

# ~/.ssh/config takes its KexAlgorithms from ~/.ssh/kex.conf, which the
# macOS settings script writes, and ssh must take the config with or without
# that file.
section "SSH key exchange in ~/.ssh/config"
sandbox ci >/dev/null 2>&1
cz apply --exclude=scripts,externals >/dev/null 2>&1
cfg="$SANDBOX/home/.ssh/config"
# shellcheck disable=SC2088 # the config holds the ~ as written
grep -qxF '~/.ssh/kex.conf' < <(awk '/^Host \*$/ { f = 1; next } /^(Host|Match) / { f = 0 } f && $1 == "Include" { print $2 }' "$cfg") \
  && pass "Host * includes ~/.ssh/kex.conf" || fail "Host * includes ~/.ssh/kex.conf" "$(cat "$cfg")"
# ssh expands ~ from the account, not HOME, so the copy it reads names the
# sandbox's kex.conf instead.
sed "s|~/.ssh/kex.conf|$SANDBOX/home/.ssh/kex.conf|" "$cfg" > "$SANDBOX/ssh-config"
cfg="$SANDBOX/ssh-config"
out=$(ssh -F "$cfg" -G example.invalid 2>&1) \
  && pass "ssh takes the config without kex.conf" || fail "ssh takes the config without kex.conf" "$out"
if [ "$(uname)" = Darwin ]; then
  # The settings script's own SSH section, with this Mac's ssh, in the
  # sandbox's home: a dry run writes nothing, a run writes kex.conf 644 even
  # under a loose umask, and a second run changes nothing.
  block=$(sed -n '/^kex_known=/,/^fi$/p' <<< "$laptop")
  run_kex() {
    HOME="$SANDBOX/home" CHECK=$1 bash -c 'umask 002; CHANGED=0 UNCHANGED=0 SKIPPED=0 FAILED=0
      say() { :; }; warn() { echo "warn: $*"; }
      '"$block"'
      echo "$CHANGED $UNCHANGED $SKIPPED $FAILED"'
  }
  [ "$(run_kex 1)" = "1 0 0 0" ] && [ ! -e "$SANDBOX/home/.ssh/kex.conf" ] \
    && pass "a dry run writes no kex.conf" || fail "a dry run writes no kex.conf"
  [ "$(run_kex 0)" = "1 0 0 0" ] && [ "$(stat -f %Lp "$SANDBOX/home/.ssh/kex.conf")" = 644 ] \
    && pass "a run writes kex.conf, 644" || fail "a run writes kex.conf, 644" "$(ls -l "$SANDBOX/home/.ssh")"
  [ "$(run_kex 0)" = "0 1 0 0" ] && pass "a second run changes nothing" || fail "a second run changes nothing"
  ls "$SANDBOX/home/.ssh"/.kex.conf.* >/dev/null 2>&1 && fail "leaves no temporary file" || pass "leaves no temporary file"
  kex=$(sed -n 's/^KexAlgorithms //p' "$SANDBOX/home/.ssh/kex.conf")
  out=$(ssh -F "$cfg" -G example.invalid 2>&1)
  got=$(awk '$1 == "kexalgorithms" { print $2 }' <<< "$out")
  [ -n "$kex" ] && [ "$got" = "$kex" ] \
    && pass "ssh uses kex.conf's list" || fail "ssh uses kex.conf's list" "kex.conf: $kex"$'\n'"$out"
  case ${kex%%,*} in
    mlkem768x25519-sha256 | sntrup761x25519-sha512 | sntrup761x25519-sha512@openssh.com)
      pass "this Mac's list starts with a post-quantum exchange" ;;
    *) fail "this Mac's list starts with a post-quantum exchange" "$kex" ;;
  esac
  [ "$block" = "$(sed -n '/^kex_known=/,/^fi$/p' <<< "$mini")" ] \
    && pass "the mini writes kex.conf the same way" || fail "the mini writes kex.conf the same way"
fi
cleanup_sandbox

# Hand checks pasted from the READMEs expect plain cat on the servers. Each
# role inits only on its own OS, and a template that didn't render would pass
# the server's check unseen, so both count as failures.
section "cat is plain on servers"
for role in "${roles[@]}"; do
  if ! sandbox "$role" >/dev/null 2>&1; then
    fail "init as $role"
    cleanup_sandbox
    continue
  fi
  if ! aliases=$(cz execute-template < "$REPO/home/dot_zsh/aliases.zsh.tmpl" 2>&1); then
    fail "aliases.zsh renders as $role" "$aliases"
    cleanup_sandbox
    continue
  fi
  cleanup_sandbox
  if [ "$role" = server ]; then
    grep -q 'alias cat=' <<< "$aliases" && fail "the server role has no cat alias" || pass "the server role has no cat alias"
  else
    grep -q 'alias cat="bat"' <<< "$aliases" && pass "the $role role keeps cat as bat" || fail "the $role role keeps cat as bat"
  fi
done

section "Claude Code plugins per role"
for role in "${roles[@]}"; do
  sandbox "$role" >/dev/null 2>&1
  settings=$(cz cat "$SANDBOX/home/.claude/settings.json" 2>/dev/null)
  list=$(cz managed --include=all --path-style=relative 2>/dev/null)
  cleanup_sandbox
  plugins=$(jq -r '(.enabledPlugins // {}) | to_entries | map(select(.value == true) .key) | join(" ")' <<< "$settings")
  [ "$(jq -c '.attribution' <<< "$settings")" = '{"commit":"","pr":"","sessionUrl":false}' ] \
    && pass "$role: Claude Code adds no AI attribution" || fail "$role: Claude Code adds no AI attribution" "$(jq -c '.attribution' <<< "$settings")"
  [ "$(jq -r '.model' <<< "$settings")" = opusplan ] \
    && pass "$role: sessions plan on Opus and build on Sonnet" || fail "$role: sessions plan on Opus and build on Sonnet" "$(jq -c '.model' <<< "$settings")"
  jq -e 'has("advisorModel") or (.env // {} | has("CLAUDE_CODE_SUBAGENT_MODEL")) | not' <<< "$settings" >/dev/null \
    && pass "$role: no always-on advisor and no global subagent model" || fail "$role: no always-on advisor and no global subagent model" "$(jq -c '{advisorModel, env}' <<< "$settings")"
  has "$list" ".claude/agents/opus-escalation.md" && has "$list" ".claude/agents/repo-scout.md" \
    && pass "$role: has the Opus escalation and Haiku scout agents" || fail "$role: has the Opus escalation and Haiku scout agents"
  case "$role" in
    laptop)
      # Personal work and job hunting only; development happens on the mini.
      lacks "$list" ".claude/hooks/guard-git.py" && pass "laptop has no git guard" || fail "laptop has no git guard"
      grep -q 'claude/hooks/merge-' <<< "$list" && fail "laptop has no merge hooks" || pass "laptop has no merge hooks"
      grep -q 'claude-plugins\|agent-gate\|attended.md' <<< "$list" && fail "laptop has no superpowers" || pass "laptop has no superpowers"
      grep -qE '^\.local/bin/worktree-ttl$|LaunchAgents/com\.carlosetejada\.worktree-ttl' <<< "$list" \
        && fail "laptop has no worktree cleanup job" || pass "laptop has no worktree cleanup job"
      grep -qE '^\.local/bin/repo-snapshots$|LaunchAgents/com\.carlosetejada\.repo-snapshots' <<< "$list" \
        && fail "laptop has no snapshot job" || pass "laptop has no snapshot job"
      grep -q 'storage-watch' <<< "$list" \
        && fail "laptop has no storage job" "$(grep storage-watch <<< "$list")" || pass "laptop has no storage job"
      grep -qE '^\.local/bin/git$|read-only-hooks|agent-owned' <<< "$list" \
        && fail "laptop has no read-only guard left" || pass "laptop has no read-only guard left"
      [ "$plugins" = "career-ops@career-ops freehire@freehire humanizer@humanizer obsidian@obsidian-skills playwright@claude-plugins-official" ] \
        && pass "laptop enables only job-hunting and personal plugins" || fail "laptop enables only job-hunting and personal plugins" "$plugins"
      [ "$(jq -r '.extraKnownMarketplaces["career-ops"].source.repo' <<< "$settings")" = career-ops-hq/career-ops ] \
        && pass "career-ops comes from its own marketplace" || fail "career-ops comes from its own marketplace"
      jq -e '.env.CAREER_OPS_ROOT | endswith("/.local/share/career-ops")' <<< "$settings" >/dev/null \
        && pass "career-ops keeps its files in ~/.local/share/career-ops" || fail "career-ops keeps its files in ~/.local/share/career-ops" "$(jq -c '.env' <<< "$settings")"
      jq -e '[.permissions.additionalDirectories[] | select(endswith("/.local/share/career-ops"))] | length == 1' <<< "$settings" >/dev/null \
        && pass "Claude Code may read and edit that folder from anywhere" || fail "Claude Code may read and edit that folder from anywhere" "$(jq -c '.permissions.additionalDirectories' <<< "$settings")"
      ;;
    agent-mini)
      on=$(jq -r '(.enabledPlugins // {}) | to_entries | map(select(.value == true) .key) | join(" ")' <<< "$settings")
      for p in ponytail@ponytail andrej-karpathy-skills@karpathy-skills \
               agnix@agentsys property-based-testing@trailofbits supply-chain-risk-auditor@trailofbits \
               ty-python-lsp@claude-community; do
        grep -qw "$p" <<< "$on" && pass "the mini enables $p" || fail "the mini enables $p" "$on"
      done
      # t3-pstack routes; superpowers is a skill library from the local marketplace.
      [ "$(jq -r '.enabledPlugins["superpowers@sp-gated"]' <<< "$settings")" = true ] \
        && pass "the mini enables superpowers from its local marketplace" || fail "the mini enables superpowers from its local marketplace"
      [ "$(jq -r '.enabledPlugins["superpowers@claude-plugins-official"]' <<< "$settings")" = false ] \
        && pass "the mini keeps the official superpowers off" || fail "the mini keeps the official superpowers off"
      jq -e '.extraKnownMarketplaces["sp-gated"].source | .source == "directory" and (.path | endswith("/.local/share/claude-plugins/sp-gated"))' <<< "$settings" >/dev/null \
        && pass "the local marketplace is declared" || fail "the local marketplace is declared"
      jq -e '.permissions.deny | index("Skill(superpowers:using-superpowers)")' <<< "$settings" >/dev/null \
        && pass "superpowers' bootstrap skill is denied" || fail "superpowers' bootstrap skill is denied"
      jq -e '.hooks.SessionStart[].hooks[] | select(.command | endswith("/agent-gate.sh"))' <<< "$settings" >/dev/null \
        && jq -e '.hooks.PreToolUse[] | select(.matcher == "Skill|AskUserQuestion") | .hooks[] | select(.command | endswith("/agent-gate.sh"))' <<< "$settings" >/dev/null \
        && pass "the gate runs at session start and before Skill and AskUserQuestion" || fail "the gate runs at session start and before Skill and AskUserQuestion"
      jq -e '.hooks.PreToolUse[] | select(.matcher == "Edit|Write|MultiEdit|NotebookEdit") | .hooks[] | select(.command | endswith("/agent-gate.sh"))' <<< "$settings" >/dev/null \
        && pass "the gate runs before every edit tool, for review children" || fail "the gate runs before every edit tool, for review children"
      jq -e '[.permissions.deny[] | select(endswith("/.claude/claude-rules.md)") or endswith("/.claude/routing.md)"))] | length == 2' <<< "$settings" >/dev/null \
        && pass "agents may not edit the deployed claude-rules.md or routing.md" || fail "agents may not edit the deployed claude-rules.md or routing.md"
      jq -e '.hooks.UserPromptSubmit[].hooks[] | select(.command | endswith("/route-reminder.sh"))' <<< "$settings" >/dev/null \
        && pass "the router runs on every message" || fail "the router runs on every message"
      has "$list" ".local/share/claude-plugins/sp-gated/.claude-plugin/marketplace.json" \
        && pass "the mini has the local marketplace" || fail "the mini has the local marketplace"
      mkt="$REPO/home/dot_local/share/claude-plugins/sp-gated/dot_claude-plugin/marketplace.json"
      jq -e '.plugins[0].hooks.SessionStart[0].hooks[0].command | startswith("[ \"${SP_BOOTSTRAP:-0}\" = 1 ] || exit 0;")' "$mkt" >/dev/null \
        && pass "the marketplace entry silences superpowers' session hook" || fail "the marketplace entry silences superpowers' session hook"
      jq -e '.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[] | select(.command | endswith("/guard-git.py"))' <<< "$settings" >/dev/null \
        && pass "the mini runs the git guard" || fail "the mini runs the git guard"
      has "$list" ".claude/hooks/guard-git.py" && pass "the mini has the git guard" || fail "the mini has the git guard"
      jq -e '.hooks.PreToolUse[] | select(.matcher == "mcp__t3.*__pull_request_.*") | .hooks[] | select(.command | endswith("/guard-t3.py")) | select(.onFailure == "block")' <<< "$settings" >/dev/null \
        && pass "the mini guards T3's PR tools, blocking when the guard fails" || fail "the mini guards T3's PR tools, blocking when the guard fails"
      has "$list" ".claude/hooks/guard-t3.py" && pass "the mini has the T3 guard" || fail "the mini has the T3 guard"
      jq -e '.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[] | select(.command | endswith("/guard-git.py")) | select(.onFailure == "block" and .timeout == 60)' <<< "$settings" >/dev/null \
        && pass "a git guard that fails or times out blocks the command" || fail "a git guard that fails or times out blocks the command"
      jq -e '.hooks.PostToolUse[] | select(.matcher == "Bash") | .hooks[] | select(.command | endswith("/merge-notify.py"))' <<< "$settings" >/dev/null \
        && pass "the mini tells Carlos after a merge" || fail "the mini tells Carlos after a merge"
      has "$list" ".claude/hooks/merge-check.py" && has "$list" ".claude/hooks/merge-wait.json" && has "$list" ".claude/hooks/merge-notify.py" \
        && pass "the mini has the merge check, its wait list and the merge notice" || fail "the mini has the merge check, its wait list and the merge notice"
      # Every deployed agent or shell file is behind an Edit deny.
      uncovered=$(grep -E '^(\.codex/|\.claude/(settings\.json|CLAUDE\.md|attended\.md|hooks/|skills/|agents/)|\.local/share/claude-plugins/|\.gitconfig$|\.zshrc$|\.zshenv$|\.zprofile$|\.zsh/)' <<< "$list" | while read -r path; do
        jq -e --arg p "$path" --arg h "$HOME" '[.permissions.deny[] | select(startswith("Edit(/"))
          | ltrimstr("Edit(/") | rtrimstr(")") | ltrimstr($h + "/")] as $rules
          | any($rules[]; . == $p or (endswith("/**") and ($p | startswith(rtrimstr("/**")))))' <<< "$settings" >/dev/null || echo "$path"
      done)
      [ -z "$uncovered" ] && pass "agents can't edit the deployed config" || fail "agents can't edit the deployed config" "$uncovered"
      jq -e '[.permissions.deny[] | select(startswith("Write("))] | length == 0' <<< "$settings" >/dev/null \
        && pass "no Write deny rules, which match nothing" || fail "no Write deny rules, which match nothing"
      jq -e '.permissions.deny | index("Bash(gh repo view:*)") | not' <<< "$settings" >/dev/null \
        && pass "gh can still read" || fail "gh can still read"
      jq -e '.permissions.deny | index("Bash(op:*)")' <<< "$settings" >/dev/null \
        && pass "agents can't read 1Password, so never the personal age key" || fail "agents can't read 1Password, so never the personal age key"
      sandbox agent-mini >/dev/null 2>&1
      sshcfg=$(cz cat "$SANDBOX/home/.ssh/config" 2>/dev/null)
      cz cat "$SANDBOX/home/.claude/hooks/guard-paths.sh" > "$SANDBOX/guard-paths.sh" 2>/dev/null
      # Rendered from a dotfiles worktree, as `chezmoi --source <worktree> diff`
      # does, the hook must come out the same, or every such diff shows it.
      elsewhere=$(mktemp -d)
      tmpl="$REPO/home/dot_claude/hooks/executable_guard-paths.sh.tmpl"
      [ "$(cz execute-template < "$tmpl")" = "$(cz --working-tree "$elsewhere" execute-template < "$tmpl")" ] \
        && pass "the path guard renders the same from a worktree" || fail "the path guard renders the same from a worktree"
      rmdir "$elsewhere"
      # With a final "." kept, so a trailing blank line shows: it is one line.
      mini_claude=$(cz cat "$SANDBOX/home/.claude/CLAUDE.md" 2>/dev/null; echo .)
      gp() { printf '{"tool_input":{"file_path":"%s"}}' "$1" | AGENT_ATTENDED="$2" bash "$SANDBOX/guard-paths.sh" >/dev/null 2>&1; }
      gp "$HOME/.local/share/chezmoi/home/dot_zshrc" 0 && fail "the mini never edits the dotfiles checkout" || pass "the mini never edits the dotfiles checkout"
      gp "$HOME/worktrees/dotfiles/fix/home/dot_zshrc" 0 && pass "it edits a dotfiles worktree" || fail "it edits a dotfiles worktree"
      gp "$HOME/src/hurin/x.py" 0 && fail "the mini never edits its own repos' main checkouts" || pass "the mini never edits its own repos' main checkouts"
      gp "$HOME/src/hurin/x.py" 1 && fail "not even when Carlos is there" || pass "not even when Carlos is there"
      gp "$HOME/SRC/Hurin/x.py" 0 && fail "nor through a differently cased path" || pass "nor through a differently cased path"
      gp "$HOME/worktrees/hurin/fix/x.py" 0 && pass "it edits them in a worktree" || fail "it edits them in a worktree"
      has "$list" ".local/bin/worktree-ttl" && has "$list" "Library/LaunchAgents/com.carlosetejada.worktree-ttl.plist" \
        && pass "the mini has the worktree cleanup job" || fail "the mini has the worktree cleanup job"
      has "$list" ".local/bin/repo-snapshots" && has "$list" "Library/LaunchAgents/com.carlosetejada.repo-snapshots.plist" \
        && pass "the mini has the snapshot job" || fail "the mini has the snapshot job"
      has "$list" ".local/share/dotfiles/hermes/storage-watch.sh" && has "$list" ".local/share/dotfiles/hermes/storage-watch/SKILL.md" \
        && pass "the mini has the storage job's Hermes script and skill" || fail "the mini has the storage job's Hermes script and skill"
      grep -qE '^\.local/bin/storage-watch$|LaunchAgents/com\.carlosetejada\.storage-watch' <<< "$list" \
        && fail "the mini runs the storage job from Hermes, not launchd" "$(grep storage-watch <<< "$list")" \
        || pass "the mini runs the storage job from Hermes, not launchd"
      grep -qE 'personal-backup' <<< "$list" && fail "the mini has no personal backup" "$(grep personal-backup <<< "$list")" || pass "the mini has no personal backup"
      jq -e '.env.CAREER_OPS_ROOT' <<< "$settings" >/dev/null && fail "nor career-ops" || pass "nor career-ops"
      dbx="$HOME/Library/CloudStorage/Dropbox/repositories"
      gp "$dbx/career-ops/x.md" 0 && fail "the mini never edits a repo in Dropbox's old repositories folder" || pass "the mini never edits a repo in Dropbox's old repositories folder"
      gp "${dbx/CloudStorage/cloudstorage}/career-ops/x.md" 0 && fail "nor through a differently cased path there" || pass "nor through a differently cased path there"
      gp "$HOME/worktrees/career-ops/fix/x.md" 0 && pass "a clone of another repo in ~/worktrees is fine" || fail "a clone of another repo in ~/worktrees is fine"
      [ "$mini_claude" = "@~/.codex/AGENTS.md"$'\n'"@~/.claude/claude-rules.md"$'\n'"." ] \
        && pass "the mini's CLAUDE.md only imports the shared rules, then Claude Code's own" \
        || fail "the mini's CLAUDE.md only imports the shared rules, then Claude Code's own" "${mini_claude%.}"
      cleanup_sandbox
      [ "$(grep -v '^#' <<< "$sshcfg" | grep -v '^$' | head -n 1)" = "Include ~/.colima/ssh_config" ] \
        && pass "the mini's SSH config starts with Colima's Include" || fail "the mini's SSH config starts with Colima's Include" "$sshcfg"
      # Hazel on the mini rsyncs to rivendell by name, so the server's port has to come from here.
      [ "$(awk '/^Host rivendell( |$)/{f=1;next} /^Host /{f=0} f && $1=="Port"{print $2}' <<< "$sshcfg")" = 69 ] \
        && pass "the mini reaches rivendell on its port" || fail "the mini reaches rivendell on its port" "$sshcfg"
      grep -q 'login.pub' <<< "$sshcfg" && fail "the mini offers no laptop key" "$sshcfg" || pass "the mini offers no laptop key"
      jq -e '.hooks.WorktreeCreate[0].hooks[0].command | endswith("/.claude/hooks/worktree.sh create")' <<< "$settings" >/dev/null \
        && pass "the mini's Claude Code worktrees go through the worktree hook" || fail "the mini's Claude Code worktrees go through the worktree hook" "$(jq -c .hooks <<< "$settings")"
      ask=$(jq -r '.permissions.ask | join(" ")' <<< "$settings")
      grep -q 'git commit\|git push\|gh pr create' <<< "$ask" \
        && fail "the mini's own-branch git work never waits on a prompt" "$ask" || pass "the mini's own-branch git work never waits on a prompt"
      grep -qw 'pstack@pstack-claude' <<< "$plugins" && fail "the mini leaves pstack to T3's t3-pstack" || pass "the mini leaves pstack to T3's t3-pstack"
      [ "$(jq -r '.env.PONYTAIL_DEFAULT_MODE' <<< "$settings")" = full ] \
        && pass "the mini runs Ponytail's full ruleset" || fail "the mini runs Ponytail's full ruleset"
      ;;
    server)
      [ "$plugins" = "pstack@pstack-claude" ] && pass "servers enable pstack only" || fail "servers enable pstack only" "$plugins"
      ;;
    ci)
      [ -z "$plugins" ] && pass "ci enables no plugins" || fail "ci enables no plugins" "$plugins"
      ;;
  esac
done

section "the laptop's settings keep what other tools wrote"
if [ "$(uname)" = Darwin ]; then
sandbox laptop arnor arnor >/dev/null 2>&1
mkdir -p "$SANDBOX/home/.claude"
printf '%s' '{"enabledPlugins":{"obsidian@obsidian-skills":true,"ty-python-lsp@claude-community":true},"hooks":{"PreToolUse":[{"matcher":"Read","hooks":[{"type":"command","command":"/opt/other/hook.sh"}]}],"Stop":[{"hooks":[{"type":"command","command":"/opt/other/stop.sh"}]}]}}' \
  > "$SANDBOX/home/.claude/settings.json"
settings=$(cz cat "$SANDBOX/home/.claude/settings.json" 2>/dev/null)
mkdir -p "$SANDBOX/again" && printf '%s' "$settings" > "$SANDBOX/home/.claude/settings.json"
again=$(cz cat "$SANDBOX/home/.claude/settings.json" 2>/dev/null)
cleanup_sandbox
[ "$(jq -r '.enabledPlugins["ty-python-lsp@claude-community"]' <<< "$settings")" = false ] \
  && pass "switches the old setup's development plugin off" || fail "switches the old setup's development plugin off"
jq -e '.hooks.PreToolUse[] | select(.matcher == "Read")' <<< "$settings" >/dev/null \
  && pass "keeps another tool's PreToolUse hook" || fail "keeps another tool's PreToolUse hook"
jq -e '.hooks.Stop' <<< "$settings" >/dev/null && pass "keeps another tool's Stop hook" || fail "keeps another tool's Stop hook"
[ "$(jq -c '.hooks' <<< "$settings")" = "$(jq -c '.hooks' <<< "$again")" ] \
  && pass "a second apply leaves the hooks as they are" || fail "a second apply leaves the hooks as they are"
[ "$(jq '[.hooks.PreToolUse[] | select(.matcher == "Bash")] | length' <<< "$again")" = 1 ] \
  && pass "a second apply adds no duplicate hook" || fail "a second apply adds no duplicate hook"
fi

section "the mini keeps what t3-pstack's installer writes"
if [ "$(uname)" = Darwin ]; then
sandbox agent-mini >/dev/null 2>&1
mkdir -p "$SANDBOX/home/.claude"
printf '%s' '{"enabledPlugins":{"t3-pstack@t3-pstack":true},"extraKnownMarketplaces":{"t3-pstack":{"source":{"source":"github","repo":"chhoumann/t3-pstack"},"autoUpdate":true}}}' \
  > "$SANDBOX/home/.claude/settings.json"
settings=$(cz cat "$SANDBOX/home/.claude/settings.json" 2>/dev/null)
cleanup_sandbox
[ "$(jq -r '.enabledPlugins["t3-pstack@t3-pstack"]' <<< "$settings")" = true ] \
  && pass "t3-pstack stays enabled" || fail "t3-pstack stays enabled"
[ "$(jq -r '.extraKnownMarketplaces["t3-pstack"].source.repo' <<< "$settings")" = chhoumann/t3-pstack ] \
  && pass "its marketplace source stays" || fail "its marketplace source stays"
[ "$(jq -r '.extraKnownMarketplaces["t3-pstack"].autoUpdate' <<< "$settings")" = false ] \
  && pass "its auto-update is off" || fail "its auto-update is off"
fi

section "the pstack model sheet"
sheet="$REPO/home/dot_claude/pstack-models.md"
grep -qx 'session hook: off' "$sheet" && pass "says session hook: off" || fail "says session hook: off"
grep -qi 'fable' "$sheet" && fail "has no fable line" "$(grep -i fable "$sheet")" || pass "has no fable line"

section "chezmoi update pulls fast-forward only"
for role in "${roles[@]}"; do
  sandbox "$role" >/dev/null 2>&1
  update=$(cz dump-config --format json 2>/dev/null | jq -c '.update | [.command, .args]')
  cleanup_sandbox
  [ "$update" = '["git",["pull","--ff-only"]]' ] \
    && pass "$role runs git pull --ff-only" || fail "$role runs git pull --ff-only" "$update"
done

section "the CLAUDE.md include"
for role in "${roles[@]}"; do
  sandbox "$role" >/dev/null 2>&1
  out=$(cz cat "$SANDBOX/home/.claude/CLAUDE.md" 2>/dev/null)
  cleanup_sandbox
  case "$role" in
    server) grep -qx '@~/.claude/pstack-models.md' <<< "$out" && pass "$role includes the sheet" || fail "$role includes the sheet" ;;
    agent-mini) grep -qx '@~/.claude/claude-rules.md' <<< "$out" && grep -qx '@~/.codex/AGENTS.md' <<< "$out" \
                  && pass "$role includes AGENTS.md and claude-rules.md" || fail "$role includes AGENTS.md and claude-rules.md" "$out"
                grep -q 'pstack-models' <<< "$out" && fail "$role leaves the sheet out" || pass "$role leaves the sheet out" ;;
    *)             grep -q 'pstack-models' <<< "$out" && fail "$role leaves the sheet out" || pass "$role leaves the sheet out" ;;
  esac
  # The mini imports AGENTS.md instead of carrying the rule; the rest carry it themselves.
  if [ "$role" != agent-mini ]; then
    grep -qiE 'attribution.*unless|unless.*(repo|file).*(says|asks)' <<< "$out" \
      && fail "$role lets no repo file ask for an attribution trailer" "$(grep -iE 'attribution|Co-Authored' <<< "$out")" \
      || pass "$role lets no repo file ask for an attribution trailer"
    grep -qi 'Co-Authored-By' <<< "$out" && pass "$role forbids a Co-Authored-By trailer" || fail "$role forbids a Co-Authored-By trailer"
  fi
done

section "the mini's Git config"
if [ "$(uname)" = Darwin ]; then
  sandbox agent-mini >/dev/null 2>&1
  gitconfig=$(cz cat "$SANDBOX/home/.gitconfig" 2>/dev/null)
  clone=$(cz execute-template < "$REPO/home/.chezmoiscripts/run_after_50-clone-repos.sh.tmpl" 2>/dev/null)
  cleanup_sandbox
  grep -qx 'github=https://github.com/' <<< "$clone" && grep -qF '"$github$2.git"' <<< "$clone" \
    && pass "clones over HTTPS, through gh" || fail "clones over HTTPS, through gh"
  # `gh auth setup-git` writes an empty helper as "helper = " with a trailing
  # space. If the template loses it, every apply after gh runs shows a diff.
  [ "$(grep -c $'^\thelper = $' <<< "$gitconfig")" = 2 ] \
    && pass "keeps gh's empty helper lines exactly" || fail "keeps gh's empty helper lines exactly"
  grep -qx $'\thelper = !/opt/homebrew/bin/gh auth git-credential' <<< "$gitconfig" \
    && pass "uses gh as the credential helper" || fail "uses gh as the credential helper"
  grep -qx 1 < <(grep -c -F '[includeIf "gitdir/i:' <<< "$gitconfig") \
    && pass "has one includeIf, for Dropbox's old repositories folder" || fail "has one includeIf, for Dropbox's old repositories folder" "$(grep -A1 -F '[includeIf' <<< "$gitconfig")"
  grep -qx $'\tinsteadOf = git@github.com:' <<< "$gitconfig" \
    && pass "rewrites SSH GitHub URLs to HTTPS" || fail "rewrites SSH GitHub URLs to HTTPS"
  grep -qx $'\tprogram = ssh-keygen' <<< "$gitconfig" \
    && pass "signs with ssh-keygen, not 1Password" || fail "signs with ssh-keygen, not 1Password"

  # With real Git: a repo still in a stand-in Dropbox repositories folder, and
  # a clone in ~/src. Physical paths, because Git matches includeIf against
  # the resolved .git path and expands ~ from HOME.
  sandbox agent-mini >/dev/null 2>&1
  cz apply --exclude=scripts,externals >/dev/null 2>&1
  home="$(cd "$SANDBOX/home" && pwd -P)"
  old="$home/Library/CloudStorage/Dropbox/repositories"
  mkdir -p "$old" "$home/src"
  GIT_CONFIG_GLOBAL=/dev/null git -C "$old" init -q oldrepo
  GIT_CONFIG_GLOBAL=/dev/null git -C "$home/src" init -q clone
  gcv() { HOME="$home" GIT_CONFIG_NOSYSTEM=1 git -C "$1" config --get "$2"; }
  [ "$(gcv "$old/oldrepo" gc.auto)" = 0 ] && pass "no automatic gc in a repo still in Dropbox" || fail "no automatic gc in a repo still in Dropbox" "$(gcv "$old/oldrepo" gc.auto)"
  [ "$(gcv "$old/oldrepo" core.fsmonitor)" = false ] && pass "nor an fsmonitor daemon there" || fail "nor an fsmonitor daemon there"
  [ -z "$(gcv "$home/src/clone" gc.auto)" ] && pass "gc runs as usual in a clone in ~/src" || fail "gc runs as usual in a clone in ~/src" "$(gcv "$home/src/clone" gc.auto)"
  list=$(cz managed --include=all --path-style=relative 2>/dev/null)
  cleanup_sandbox
  lacks "$list" "src" && lacks "$list" "Repositories" \
    && pass "the mini's ~/src and ~/Repositories aren't links chezmoi makes" || fail "the mini's ~/src and ~/Repositories aren't links chezmoi makes"
fi

section "the Brewfile on every apply"
if [ "$(uname)" = Darwin ]; then
  # An entry the first apply skipped, an App Store app before signing in or a
  # cask whose download failed, is installed by a later apply, not only after
  # the Brewfile changes.
  [ -f "$REPO/home/.chezmoiscripts/run_before_20-packages.sh.tmpl" ] \
    && [ -z "$(find "$REPO/home/.chezmoiscripts" -name 'run_onchange_*packages*')" ] \
    && pass "the package script runs on every apply" || fail "the package script runs on every apply"
  # With every Homebrew entry in and only App Store apps missing, nothing is
  # reinstalled: the stand-in brew's check passes only without the App Store.
  sandbox laptop arnor arnor >/dev/null 2>&1
  script=$(cz execute-template < "$REPO/home/.chezmoiscripts/run_before_20-packages.sh.tmpl" 2>/dev/null)
  printf '#!/bin/sh\necho "brew $* MAS=${HOMEBREW_TILDE_MAS:-}" >> "%s/brew-called"\n[ "$1 $2" = "bundle check" ] && [ "${HOMEBREW_TILDE_MAS:-}" != 0 ] && exit 1\nexit 0\n' "$SANDBOX" > "$SANDBOX/stub/brew"
  printf '#!/bin/sh\nexit 0\n' > "$SANDBOX/stub/mas"
  chmod +x "$SANDBOX/stub/brew" "$SANDBOX/stub/mas"
  PATH="$SANDBOX/stub:$PATH" bash -c "$script" >/dev/null 2>&1 </dev/null
  calls=$(cat "$SANDBOX/brew-called" 2>/dev/null)
  cleanup_sandbox
  ! grep -q "MAS=0" <<< "$(grep 'bundle install' <<< "$calls")" \
    && pass "missing App Store apps alone don't reinstall the rest" || fail "missing App Store apps alone don't reinstall the rest" "$calls"
fi

section "Rust on both Macs"
if [ "$(uname)" = Darwin ]; then
  grep -qx 'brew "rust"' < <(awk '/^if role ==/ {exit} 1' "$REPO/Brewfile") \
    && pass "the Brewfile installs rust on both Macs" || fail "the Brewfile installs rust on both Macs"
  sandbox agent-mini >/dev/null 2>&1
  cz apply --exclude=scripts,externals >/dev/null 2>&1
  home="$SANDBOX/home"
  p=$(HOME="$home" PATH=/usr/bin:/bin zsh -fc 'source $HOME/.zsh/path.zsh; print -r -- $PATH' 2>&1)
  cleanup_sandbox
  [[ ":$p:" == *":$home/.cargo/bin:"* ]] && [[ ":$p:" == *":/opt/homebrew/bin:"* ]] \
    && pass "puts cargo's bin folder and Homebrew's on PATH" || fail "puts cargo's bin folder and Homebrew's on PATH" "$p"
fi

# Prometheus on taniquetil finds every machine on the tailnet and scrapes its
# :9100, so every role runs node_exporter: the macOS roles through the
# LaunchAgent below, server through the playbook (tests/ansible.sh), and ci
# is no machine. A role the template adds is in neither until it gets one.
section "node_exporter on every Mac"
tmpl="$REPO/home/.chezmoi.toml.tmpl"
all_roles=$(sed -n 's/^{{- \$roles := list \(.*\) -}}$/\1/p' "$tmpl" | tr -d '"')
mac_roles=$(sed -n 's/^{{- if and (has \$role (list \(.*\))) (ne \$os "darwin") -}}$/\1/p' "$tmpl" | tr -d '"')
[ -n "$all_roles" ] && [ -n "$mac_roles" ] \
  && pass "reads the roles and the macOS roles from the template" || fail "reads the roles and the macOS roles from the template" "roles=$all_roles macOS=$mac_roles"
for role in $all_roles; do
  case " $mac_roles server ci " in
    *" $role "*) pass "role $role has node_exporter, or is ci" ;;
    *) fail "role $role has node_exporter, or is ci" "give it node_exporter on :9100 for the tailnet only, then list it here" ;;
  esac
done
grep -qx 'brew "node_exporter"' < <(awk '/^if role ==/ {exit} 1' "$REPO/Brewfile") \
  && pass "the Brewfile installs node_exporter on every Mac" || fail "the Brewfile installs node_exporter on every Mac"
if [ "$(uname)" = Darwin ]; then
  for role in $mac_roles; do
    sandbox "$role" >/dev/null 2>&1
    # A Mac hosts.yaml opts out has neither the LaunchAgent nor the serve, and
    # an apply removes a LaunchAgent an earlier one left.
    optout=(--override-data "{\"nodeExporterOptOut\":[\"test-$role\"]}")
    out=$(cz "${optout[@]}" cat "$SANDBOX/home/Library/LaunchAgents/com.carlosetejada.node-exporter.plist" 2>/dev/null)
    removes=$(cz "${optout[@]}" execute-template < "$REPO/home/.chezmoiremove" 2>/dev/null)
    loader=$(cz "${optout[@]}" execute-template < "$REPO/home/.chezmoiscripts/run_after_59-launch-agents.sh.tmpl" 2>/dev/null)
    script=$(cz "${optout[@]}" execute-template < "$REPO/home/.chezmoiscripts/run_after_65-tailscale-serve.sh.tmpl" 2>/dev/null)
    [ -z "$out" ] && [ -z "$script" ] && ! grep -q node-exporter <<< "$loader" \
      && grep -qx 'Library/LaunchAgents/com.carlosetejada.node-exporter.plist' <<< "$removes" \
      && pass "$role leaves it out when hosts.yaml opts the Mac out" \
      || fail "$role leaves it out when hosts.yaml opts the Mac out" "plist=${out:0:40} removes=$removes $(grep -E '^(jobs=|load )' <<< "$loader") serve=${script:0:40}"
    grep -q node-exporter <<< "$(cz execute-template < "$REPO/home/.chezmoiremove" 2>/dev/null)" \
      && fail "$role keeps its LaunchAgent while not opted out" || pass "$role keeps its LaunchAgent while not opted out"
    plist=$(cz cat "$SANDBOX/home/Library/LaunchAgents/com.carlosetejada.node-exporter.plist" 2>/dev/null)
    loader=$(cz execute-template < "$REPO/home/.chezmoiscripts/run_after_59-launch-agents.sh.tmpl" 2>/dev/null)
    script=$(cz execute-template < "$REPO/home/.chezmoiscripts/run_after_65-tailscale-serve.sh.tmpl" 2>/dev/null)
    [ "$(grep -c -- '--web.listen-address' <<< "$plist")" = 1 ] \
      && grep -qF '<string>--web.listen-address=127.0.0.1:9100</string>' <<< "$plist" \
      && pass "$role runs it on loopback only" || fail "$role runs it on loopback only" "$plist"
    grep -qE '^jobs=".*node-exporter' <<< "$loader" && grep -q '^load node-exporter ' <<< "$loader" \
      && pass "$role loads it" || fail "$role loads it" "$(grep -E '^(jobs=|load )' <<< "$loader")"
    # A stand-in tailscale, first on PATH so the app's own is never reached:
    # it records what it is asked to set, and says what is served now.
    printf '#!/bin/sh\n[ "$1 $2" = "serve status" ] && { cat "%s/served"; exit 0; }\necho "$*" >> "%s/ts-called"\n[ ! -e "%s/ts-down" ]\n' \
      "$SANDBOX" "$SANDBOX" "$SANDBOX" > "$SANDBOX/stub/tailscale"
    chmod +x "$SANDBOX/stub/tailscale"
    publish() { : > "$SANDBOX/ts-called"; out=$(PATH="$SANDBOX/stub:$PATH" bash -c "$script" 2>&1); rc=$?; calls=$(cat "$SANDBOX/ts-called"); }
    echo '{}' > "$SANDBOX/served"
    publish
    [ "$rc" = 0 ] && [ "$calls" = "serve --bg --tcp 9100 tcp://127.0.0.1:9100" ] \
      && pass "$role publishes it on the tailnet" || fail "$role publishes it on the tailnet" "rc=$rc calls=$calls $out"
    echo '{"TCP":{"9100":{"TCPForward":"127.0.0.1:9100"}}}' > "$SANDBOX/served"
    publish
    [ "$rc" = 0 ] && [ -z "$calls" ] && [ -z "$out" ] \
      && pass "$role leaves it alone once published" || fail "$role leaves it alone once published" "rc=$rc calls=$calls $out"
    echo '{}' > "$SANDBOX/served"; touch "$SANDBOX/ts-down"
    publish
    [ "$rc" = 0 ] && grep -q "run chezmoi apply" <<< "$out" \
      && pass "$role says so when Tailscale won't, without failing the apply" || fail "$role says so when Tailscale won't, without failing the apply" "rc=$rc $out"
    cleanup_sandbox
  done
  sandbox ci >/dev/null 2>&1
  out=$(cz cat "$SANDBOX/home/Library/LaunchAgents/com.carlosetejada.node-exporter.plist" 2>/dev/null)
  [ -z "$out" ] && pass "ci, no machine, has none" || fail "ci, no machine, has none" "$out"
  cleanup_sandbox
fi

section "the laptop's Tailscale name"
if [ "$(uname)" = Darwin ]; then
  sandbox laptop arnor arnor >/dev/null 2>&1
  script=$(cz execute-template < "$REPO/home/.chezmoiscripts/run_before_10-machine-name.sh.tmpl" 2>/dev/null)
  # Only the helpers and the Tailscale part: the rest would rename this Mac.
  # The stand-in tailscale keeps arnor-1, as Tailscale does while another
  # machine on the tailnet holds the name.
  ts=$(awk '/^smb=/ {skip=1} /^ts=""/ {skip=0} !skip' <<< "$script")
  printf '#!/bin/sh\n[ "$1" = status ] && echo %s\nexit 0\n' "'{\"Self\":{\"DNSName\":\"arnor-1.example.ts.net.\"}}'" > "$SANDBOX/stub/tailscale"
  chmod +x "$SANDBOX/stub/tailscale"
  out=$(PATH="$SANDBOX/stub:$PATH" bash -c "$ts" 2>&1)
  cleanup_sandbox
  ! grep -q "set the Tailscale name to arnor" <<< "$out" && grep -q "another machine on the tailnet holds arnor" <<< "$out" \
    && pass "says when another machine holds the Tailscale name" || fail "says when another machine holds the Tailscale name" "$out"
fi

section "the laptop's repos and personal files"
if [ "$(uname)" = Darwin ]; then
  sandbox laptop arnor arnor >/dev/null 2>&1
  list=$(cz managed --include=all --path-style=relative 2>/dev/null)
  settings=$(cz cat "$SANDBOX/home/.claude/settings.json" 2>/dev/null)
  clone=$(cz execute-template < "$REPO/home/.chezmoiscripts/run_after_50-clone-repos.sh.tmpl" 2>/dev/null)
  conf=$(cz cat "$SANDBOX/home/.local/share/dotfiles/personal-backup.conf" 2>/dev/null)
  loader=$(cz execute-template < "$REPO/home/.chezmoiscripts/run_after_59-launch-agents.sh.tmpl" 2>/dev/null)
  cleanup_sandbox
  ! grep -q "career-ops-hq/career-ops" <<< "$clone" \
    && pass "career-ops isn't cloned: it's a plugin" || fail "career-ops isn't cloned: it's a plugin"
  grep -q 'personal-backup" restore' <<< "$clone" \
    && pass "a fresh clone gets its personal files back from the newest backup" || fail "a fresh clone gets its personal files back from the newest backup"
  has "$list" ".local/bin/personal-backup" && has "$list" "Library/LaunchAgents/com.carlosetejada.personal-backup.plist" \
    && has "$list" ".local/share/dotfiles/personal-backup.conf" \
    && pass "the laptop has the weekly personal backup" || fail "the laptop has the weekly personal backup"
  grep -qx 'jobs="personal-backup mac-freeze orion-router takku-auto node-exporter"' <<< "$loader" \
    && pass "and loads it, the freeze job, Orion Router and arnor's Takku job, and nothing of the mini's" || fail "and loads it, the freeze job, Orion Router and arnor's Takku job, and nothing of the mini's" "$(grep '^jobs=' <<< "$loader")"
  grep -qx 'REPOS=ai-job-search cv' <<< "$conf" && grep -qx 'DATA=career-ops' <<< "$conf" \
    && pass "its settings list what personal.yaml does" || fail "its settings list what personal.yaml does" "$conf"
  # The post-quantum key once its public half is in keys.yaml, the previous
  # one until then.
  sandbox laptop arnor arnor >/dev/null 2>&1
  cur=$(cz execute-template '{{ .age.public }}|{{ .age.item }}|{{ .age.previous.public }}|{{ .age.previous.item }}' 2>/dev/null)
  IFS='|' read -r age_pub age_item prev_pub prev_item <<< "$cur"
  pq_conf=$(cz --override-data '{"age":{"public":"age1pq1test"}}' cat "$SANDBOX/home/.local/share/dotfiles/personal-backup.conf" 2>/dev/null)
  prev_conf=$(cz --override-data '{"age":{"public":""}}' cat "$SANDBOX/home/.local/share/dotfiles/personal-backup.conf" 2>/dev/null)
  cleanup_sandbox
  [ "$age_item" = "Age Key - Dotfiles" ] && [[ $age_pub =~ ^age1pq1[a-z0-9]+$ ]] && [ "${#age_pub}" -gt 1900 ] \
    && [ "$prev_item" = "Age Key - Dotfiles Classic" ] && [[ $prev_pub =~ ^age1[a-z0-9]{58}$ ]] \
    && pass "keys.yaml names the post-quantum key and keeps the previous one" || fail "keys.yaml names the post-quantum key and keeps the previous one" "$cur"
  grep -qx "RECIPIENT=age1pq1test" <<< "$pq_conf" && grep -qx "KEY_ITEM=$age_item" <<< "$pq_conf" \
    && pass "with its public half set, it encrypts to the post-quantum key and restores with its item" \
    || fail "with its public half set, it encrypts to the post-quantum key and restores with its item" "$pq_conf"
  grep -qx "RECIPIENT=$prev_pub" <<< "$prev_conf" && grep -qx "KEY_ITEM=$prev_item" <<< "$prev_conf" \
    && pass "without it, it keeps the previous key" || fail "without it, it keeps the previous key" "$prev_conf"
  if [ -n "$age_pub" ]; then want_pub=$age_pub want_item=$age_item; else want_pub=$prev_pub want_item=$prev_item; fi
  grep -qx "RECIPIENT=$want_pub" <<< "$conf" && grep -qx "KEY_ITEM=$want_item" <<< "$conf" \
    && grep -qx 'KEY_VAULT=Private' <<< "$conf" && grep -qx 'KEY_FIELD=password' <<< "$conf" \
    && pass "as written now, it encrypts to the personal age key and restores with its 1Password item" \
    || fail "as written now, it encrypts to the personal age key and restores with its 1Password item" "$conf"
  lacks "$list" "src" && pass "chezmoi no longer links ~/src into Dropbox" || fail "chezmoi no longer links ~/src into Dropbox"
  grep -q "ctejada10/cv" <<< "$clone" && grep -q "ctejada10/scripts" <<< "$clone" && ! grep -q "ctejada10/rivendell" <<< "$clone" \
    && pass "it clones cv and scripts, and none of the mini's other repos" || fail "it clones cv and scripts, and none of the mini's other repos"
  # The laptop's Git has no credential helper: scripts is private, and only
  # SSH through 1Password's agent gets it.
  grep -qx 'github=git@github.com:' <<< "$clone" && grep -qF '"$github$2.git"' <<< "$clone" \
    && pass "it clones over SSH, through 1Password's agent" || fail "it clones over SSH, through 1Password's agent"
  jq -e '.permissions.allow | index("Bash(git fetch:*)")' <<< "$settings" >/dev/null \
    && pass "Claude Code may fetch, with no .git shared through Dropbox" || fail "Claude Code may fetch, with no .git shared through Dropbox"
fi

section "a wiped laptop, before Dropbox has synced"
if [ "$(uname)" = Darwin ]; then
  SANDBOX_DROPBOX=none sandbox laptop arnor arnor >/dev/null 2>&1
  list=$(cz managed --include=all --path-style=relative 2>/dev/null)
  lacks "$list" ".config" && pass "holds the ~/.config link back" || fail "holds the ~/.config link back"
  grep -q '^Library/CloudStorage/Dropbox' <<< "$list" && fail "writes nothing into Dropbox yet" || pass "writes nothing into Dropbox yet"
  cleanup_sandbox

  # Dropbox has synced, but ~/.config is still the real folder init wrote,
  # with what a wiped laptop has there: chezmoi's config, which replaces an
  # earlier install's, gh's folder from logging in, which config-files
  # already holds, op's socket, and a tool's folder config-files doesn't
  # have yet. The preflight links it, and nothing is lost: what config-files
  # already had stays, and the duplicates go to the Trash.
  sandbox laptop arnor arnor >/dev/null 2>&1
  cz execute-template < "$REPO/home/.chezmoiscripts/run_before_00-preflight.sh.tmpl" > "$SANDBOX/preflight.sh"
  dropbox="$SANDBOX/home/Library/CloudStorage/Dropbox/config-files"
  config="$SANDBOX/home/.config"
  mkdir -p "$config/chezmoi" "$config/gh" "$config/op" "$config/newtool" "$dropbox/gh" "$dropbox/chezmoi" "$SANDBOX/home/.Trash"
  touch "$config/chezmoi/chezmoi.toml" "$config/gh/hosts.yml" "$config/op/op-daemon.sock" "$config/newtool/settings" \
    "$dropbox/chezmoi/old-state.boltdb" "$dropbox/gh/config.yml"
  # A stand-in for macOS's trash, into the sandbox's Trash.
  printf '#!/bin/sh\nmv "$1" "%s/home/.Trash/"\n' "$SANDBOX" > "$SANDBOX/stub/trash" && chmod +x "$SANDBOX/stub/trash"
  out=$(HOME="$SANDBOX/home" PATH="$SANDBOX/stub:$PATH" bash "$SANDBOX/preflight.sh" 2>&1)
  [ $? = 0 ] && [ -L "$config" ] && [ "$(cd "$config" && pwd -P)" = "$(cd "$dropbox" && pwd -P)" ] \
    && pass "the preflight links a real ~/.config into Dropbox and lets the apply go on" \
    || fail "the preflight links a real ~/.config into Dropbox and lets the apply go on" "$out"
  [ -f "$dropbox/chezmoi/chezmoi.toml" ] && [ ! -e "$dropbox/chezmoi/old-state.boltdb" ] && [ -f "$dropbox/newtool/settings" ] \
    && [ -f "$dropbox/gh/config.yml" ] && [ ! -e "$dropbox/gh/hosts.yml" ] && [ ! -e "$dropbox/op" ] \
    && pass "chezmoi's config and a new tool's move there, and config-files keeps its own copies" \
    || fail "chezmoi's config and a new tool's move there, and config-files keeps its own copies" "$(ls -R "$dropbox")"
  [ -f "$SANDBOX/home/.Trash/gh/hosts.yml" ] && [ -f "$SANDBOX/home/.Trash/chezmoi/old-state.boltdb" ] \
    && pass "and the copies it replaced are in the Trash" || fail "and the copies it replaced are in the Trash" "$(ls -R "$SANDBOX/home/.Trash")"
  rm -rf "$dropbox/chezmoi" "$dropbox/newtool" "$dropbox/gh"
  rm -rf "$SANDBOX/home/.config"
  mkdir -p "$SANDBOX/home/src/cv"
  HOME="$SANDBOX/home" bash "$SANDBOX/preflight.sh" >/dev/null 2>&1 \
    && pass "the preflight passes a real ~/src with repos in it" || fail "the preflight passes a real ~/src with repos in it"
  rm -rf "$SANDBOX/home/src"
  ln -s "$SANDBOX/home/Library/CloudStorage/Dropbox" "$SANDBOX/home/src"
  HOME="$SANDBOX/home" bash "$SANDBOX/preflight.sh" >/dev/null 2>&1 \
    && fail "the preflight stops while ~/src is still a link" || pass "the preflight stops while ~/src is still a link"
  [ -L "$SANDBOX/home/src" ] && [ -d "$SANDBOX/home/Library/CloudStorage/Dropbox/config-files" ] \
    && pass "and touches neither the link nor what it points to" || fail "and touches neither the link nor what it points to"
  rm "$SANDBOX/home/src"
  HOME="$SANDBOX/home" bash "$SANDBOX/preflight.sh" >/dev/null 2>&1 \
    && pass "the preflight passes once nothing would be replaced" || fail "the preflight passes once nothing would be replaced"

  # Folders macOS keeps private stay private.
  for d in Library "Library/Application Support" Library/CloudStorage/Dropbox Library/CloudStorage/Dropbox/config-files; do
    mkdir -p "$SANDBOX/home/$d" && chmod 700 "$SANDBOX/home/$d"
  done
  cz apply --exclude=scripts,externals >/dev/null 2>&1
  for d in Library "Library/Application Support" Library/CloudStorage/Dropbox Library/CloudStorage/Dropbox/config-files; do
    [ "$(stat -f %Lp "$SANDBOX/home/$d")" = 700 ] && pass "$d stays 0700" || fail "$d stays 0700" "$(stat -f %Lp "$SANDBOX/home/$d")"
  done
  cleanup_sandbox
fi

section "init refuses bad input"
SANDBOX="$(mktemp -d)"; mkdir -p "$SANDBOX/home"
cz init --promptChoice role=desktop --promptString hostname=x,displayName=x >/dev/null 2>&1 \
  && fail "an unknown role" || pass "an unknown role"
rm -f "$SANDBOX/chezmoi.toml"
cz init --promptChoice role=ci --promptString 'hostname=Dor-Lómin,displayName=x' >/dev/null 2>&1 \
  && fail "a hostname with capitals or accents" || pass "a hostname with capitals or accents"
rm -f "$SANDBOX/chezmoi.toml"
cz init --promptChoice role=ci --promptString 'hostname=a-name-that-is-too-long,displayName=x' >/dev/null 2>&1 \
  && fail "a hostname over 15 characters" || pass "a hostname over 15 characters"
rm -f "$SANDBOX/chezmoi.toml"
cz init --promptChoice role=ci --promptString 'hostname=amon-sul,displayName=Amon Sûl' >/dev/null 2>&1 \
  && pass "an accented display name" || fail "an accented display name"
cleanup_sandbox

summary
