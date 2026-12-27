#!/usr/bin/env bash
# The server playbook, without a server: it parses, cloud-init's user-data
# renders, and every server in hosts.yaml has its settings. Needs the pinned
# Ansible and collections (see the README); it fails rather than skips
# without them, so a green run is never hollow.
#
#   bash tests/ansible.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

dir="$REPO/ansible"
ap() { (cd "$dir" && uv run --quiet ansible-playbook "$@"); }

section "the pinned tools are there"
if [ -d "$dir/collections/ansible_collections/devsec/hardening" ]; then
  pass "devsec.hardening is installed"
else
  fail "devsec.hardening is installed" "run: cd ansible && uv run ansible-galaxy collection install -r requirements.yml"
  summary
  exit 1
fi

# install-collections.sh falls back to requirements-github.yml when Galaxy is
# down. It installs with --no-deps, so it lists the three pinned collections at
# requirements.yml's versions and the four they depend on, each from its own repo.
section "the GitHub fallback pins what Galaxy does"
pins=$(cd "$dir" && uv run --quiet python -c '
import yaml
repos = {
    "devsec.hardening": "dev-sec/ansible-collection-hardening",
    "community.general": "ansible-collections/community.general",
    "ansible.posix": "ansible-collections/ansible.posix",
    "community.crypto": "ansible-collections/community.crypto",
    "community.mysql": "ansible-collections/community.mysql",
    "community.library_inventory_filtering_v1": "ansible-collections/community.library_inventory_filtering",
    "ansible.mysql": "ansible-collections/ansible.mysql",
}
url = {name: f"https://github.com/{repo}.git" for name, repo in repos.items()}
github = {c["name"]: c["version"] for c in yaml.safe_load(open("requirements-github.yml"))["collections"]}
galaxy = {c["name"]: c["version"] for c in yaml.safe_load(open("requirements.yml"))["collections"]}
problems = [f"{n} is not from {url[n]}" for n in repos if url[n] not in github]
problems += [f"{n} is {github.get(url[n])} on GitHub, {v} on Galaxy" for n, v in galaxy.items() if github.get(url[n]) != v]
problems += [f"{u} is not a known collection repo" for u in github if u not in url.values()]
print("; ".join(problems) or "same")
' 2>&1)
[ "$pins" = same ] && pass "requirements-github.yml pins requirements.yml's versions and their dependencies" \
  || fail "requirements-github.yml pins requirements.yml's versions and their dependencies" "$pins"

section "playbooks parse"
for book in site.yml cloud-init.yml bootstrap.yml; do
  if out=$(ap --syntax-check "$book" -e target=all 2>&1); then pass "$book"; else fail "$book" "$out"; fi
done

# ansible/.ansible-lint sets the profile, the two skipped rules and strict, so
# a warning fails here too.
section "ansible-lint at the production profile"
if out=$(cd "$dir" && uv run --quiet ansible-lint --nocolor 2>&1); then
  pass "no findings"
else
  fail "no findings" "$out"
fi

section "cloud-init's user-data"
work="$(mktemp -d "${TMPDIR:-/tmp}/ansible-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT
key="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestKeyOnlyNotARealOneAtAll000000000000 test"
if out=$(ap cloud-init.yml -e "out=$work/user-data" -e "{\"login_key\": \"$key\"}" 2>&1); then
  pass "renders"
  grep -qx '#cloud-config' < <(head -n 1 "$work/user-data") && pass "starts with #cloud-config" || fail "starts with #cloud-config"
  grep -qF "$key" "$work/user-data" && pass "carries the login key" || fail "carries the login key"
  grep -qx 'ssh_pwauth: false' "$work/user-data" && pass "turns password login off" || fail "turns password login off"
  (cd "$dir" && uv run --quiet python -c 'import sys, yaml; yaml.safe_load(open(sys.argv[1]))' "$work/user-data") \
    && pass "is valid YAML" || fail "is valid YAML"
  # cloud-init itself is on Ubuntu only, so CI checks this and a Mac skips it.
  if command -v cloud-init >/dev/null 2>&1; then
    out=$(cloud-init schema -c "$work/user-data" 2>&1) && pass "passes cloud-init's own schema" || fail "passes cloud-init's own schema" "$out"
  else
    printf '  skip  %s\n' "cloud-init's schema check (cloud-init isn't installed here)"
  fi
else
  fail "renders" "$out"
fi
if ap cloud-init.yml -e "out=$work/empty" -e '{"login_key": ""}' >/dev/null 2>&1; then
  fail "refuses to render without the login key"
else
  pass "refuses to render without the login key"
fi
[ ! -e "$work/empty" ] && pass "writes nothing when it refuses" || fail "writes nothing when it refuses"

# bootstrap.yml's first play runs on the laptop, so a bad call stops there,
# before it connects to anything.
section "bootstrap.yml refuses a bad call"
admin=$(sed -n '/^hosts:/,$s/^    user: *//p' "$REPO/home/.chezmoidata/hosts.yaml" | head -n 1)
some=$(sed -n '/^hosts:/,/^[a-z]/s/^  \([a-z0-9-]*\):$/\1/p' "$REPO/home/.chezmoidata/hosts.yaml" | head -n 1)
refuses() {
  local what=$1; shift
  if out=$(ap bootstrap.yml "$@" 2>&1); then
    fail "refuses $what" "$out"
  elif grep -q "Name one server from hosts.yaml" <<< "$out"; then
    pass "refuses $what"
  else
    fail "refuses $what, at its own check" "$out"
  fi
}
refuses "all servers at once" -e target=all -e first_user=ubuntu
refuses "a server not in the list" -e target=no-such-server -e first_user=ubuntu
refuses "no default user" -e "target=$some"
refuses "the admin user as the default user" -e "target=$some" -e "first_user=$admin"
refuses "root as the default user" -e "target=$some" -e first_user=root
printf 'ssh:\n  login:\n    public: ""\n' > "$work/keys.yaml"
refuses "no login key" -e "target=$some" -e first_user=ubuntu -e "keys_file=$work/keys.yaml"

# passwdqc's default, enforce=everyone, refuses a weak password even from root,
# so the sudo_password role's chpasswd couldn't set the admin user's chosen
# password. With enforce=users it warns root and still checks users' own changes.
section "passwdqc lets root set the sudo password"
grep -qE '^    os_auth_pam_passwdqc_options: "min=disabled,disabled,16,12,8 enforce=users"$' "$dir/roles/os/tasks/main.yml" \
  && pass "the OS role passes enforce=users to passwdqc" || fail "the OS role passes enforce=users to passwdqc"

# devsec's OS role turns unprivileged user namespaces off in 90-dev-sec.conf,
# which sorts after any other sysctl file, so a host that needs them for a
# sandboxed Chromium (Morwen on dor-lomin) gets them through sysctl_overwrite.
section "only a host that sets unprivileged_userns keeps user namespaces"
overwrite=$(cd "$dir" && uv run --quiet python -c '
import yaml
for task in yaml.safe_load(open("roles/os/tasks/main.yml")):
    if task.get("ansible.builtin.include_role", {}).get("name") == "devsec.hardening.os_hardening":
        print(task["vars"]["sysctl_overwrite"])
')
for host in "$dir"/hosts/*.yml; do
  name=$(basename "$host" .yml)
  out=$(cd "$dir" && uv run --quiet ansible localhost -o -m ansible.builtin.debug -a "msg=$overwrite" -e "@$host" 2>&1)
  grep -q 'localhost | SUCCESS =>' <<< "$out" || { fail "$name renders its sysctls" "$out"; continue; }
  if grep -q "^unprivileged_userns: true$" "$host"; then
    grep -qF '"kernel.unprivileged_userns_clone": 1' <<< "$out" && pass "$name keeps user namespaces" || fail "$name keeps user namespaces" "$out"
  else
    grep -q 'unprivileged_userns_clone' <<< "$out" && fail "$name leaves them to devsec" "$out" || pass "$name leaves them to devsec"
  fi
done

# The checks role's own read and assert, with systemd-sysctl stubbed to print
# what it would load at boot.
section "the checks fail when another sysctl file sets user namespaces"
userns_read="" userns_assert=""
eval "$(cd "$dir" && uv run --quiet python -c '
import json, shlex, yaml
tasks = {t["name"]: t for t in yaml.safe_load(open("roles/checks/tasks/main.yml"))}
read = tasks["Read which sysctl files set unprivileged user namespaces"]["ansible.builtin.shell"]
check = tasks["Check that devsec alone sets unprivileged user namespaces, as the host wants"]
args = {k: v for k, v in check["ansible.builtin.assert"].items() if k != "quiet"}
print("userns_read=" + shlex.quote(read))
print("userns_assert=" + shlex.quote(json.dumps({"args": args, "vars": check["vars"]})))')"
mkdir -p "$work/stub"
printf '#!/bin/sh\ncase "$*" in "--cat-config --tldr") [ -e "%s/old-systemd" ] && exit 1 ;; --cat-config) ;; *) exit 2 ;; esac\ncat "%s/cat-config"\n' "$work" "$work" > "$work/stub/systemd-sysctl"
chmod +x "$work/stub/systemd-sysctl"
userns_read_stub=${userns_read//\/usr\/lib\/systemd\/systemd-sysctl/$work/stub/systemd-sysctl}
[ "$userns_read_stub" != "$userns_read" ] && pass "the read calls systemd-sysctl, which the test stubs" || fail "the read calls systemd-sysctl, which the test stubs" "$userns_read"
# userns_case <unprivileged_userns: true, false or unset> <unprivileged_userns_clone
# in /proc> <apparmor_restrict_unprivileged_userns in /proc> <cat-config>, with
# "absent" for a /proc file the kernel lacks and "denied" for one it can't
# read: exits 0 when the checks pass. The cat-config is --tldr's, with no
# comments.
userns_case() {
  printf '%s' "$4" > "$work/cat-config"
  local lines
  lines=$(bash -c "$userns_read_stub") || { echo "the read failed: $lines"; return 2; }
  local spec
  spec=$(python3 -c '
import json, sys
spec = json.loads(sys.argv[1])
def proc(v):
    if v == "absent":
        return {"rc": 1, "stdout": "", "stderr": "cat: /proc/sys/kernel/x: No such file or directory"}
    if v == "denied":
        return {"rc": 1, "stdout": "", "stderr": "cat: /proc/sys/kernel/x: Permission denied"}
    return {"rc": 0, "stdout": v, "stderr": ""}
extra = dict(spec["vars"], userns_sysctl={"stdout_lines": [l for l in sys.argv[2].splitlines() if l]},
             userns_now=proc(sys.argv[3]), userns_apparmor=proc(sys.argv[4]))
if sys.argv[5] != "unset":
    extra["unprivileged_userns"] = sys.argv[5] == "true"
print(json.dumps(spec["args"]) + "\n" + json.dumps(extra))' "$userns_assert" "$lines" "$2" "$3" "$1")
  (cd "$dir" && uv run --quiet ansible localhost -o -m ansible.builtin.assert -a "$(head -1 <<< "$spec")" -e "$(tail -1 <<< "$spec")" 2>&1)
}
# A false assertion, with its message rendered, not an error evaluating it.
refused() { local out; out=$(cat); grep -qF '"evaluated_to": false' <<< "$out" && grep -qF 'Remove the setting from any other file' <<< "$out"; }
devsec() { printf '# /etc/sysctl.d/90-dev-sec.conf\nkernel.kptr_restrict=2\nkernel.unprivileged_userns_clone=%s\n\n' "$1"; }
ubuntu='# /usr/lib/sysctl.d/10-apparmor.conf
kernel.apparmor_restrict_unprivileged_userns = 1

# /usr/lib/sysctl.d/50-default.conf
kernel.core_uses_pid = 1

'
expect_pass() { local name=$1; shift; out=$(userns_case "$@") && pass "$name" || fail "$name" "$out"; }
expect_refused() { local name=$1; shift; out=$(userns_case "$@"); refused <<< "$out" && pass "$name" || fail "$name" "$out"; }
expect_pass "devsec's 1 alone passes where the host wants them" true 1 1 "$ubuntu$(devsec 1)"
expect_refused "devsec's 0 fails where the host wants them" true 1 1 "$ubuntu$(devsec 0)"
expect_refused "a 0 in /proc fails where the host wants them" true 0 1 "$ubuntu$(devsec 1)"
expect_refused "a kernel without the setting fails where the host wants them" true absent 1 "$ubuntu$(devsec 1)"
expect_refused "AppArmor's restriction off fails where the host wants them" true 1 0 "$ubuntu$(devsec 1)"
expect_refused "AppArmor's restriction missing fails where the host wants them" true 1 absent "$ubuntu$(devsec 1)"
expect_refused "AppArmor's restriction off at boot fails where the host wants them" true 1 1 "$ubuntu$(devsec 1)
# /etc/sysctl.d/99-chrome.conf
kernel.apparmor_restrict_unprivileged_userns=0
"
expect_pass "no file setting AppArmor's restriction passes where the host wants them" true 1 1 "$(devsec 1)"
expect_refused "a second file in a path with a space fails" true 1 1 "$ubuntu$(devsec 1)
# /etc/sysctl.d/99 local.conf
kernel.unprivileged_userns_clone=1
"
expect_refused "a second file fails, even with the same value" true 1 1 "$ubuntu$(devsec 1)
# /etc/sysctl.d/99-morwen.conf
kernel.unprivileged_userns_clone = 1
"
expect_refused "a second file fails as -kernel/..." true 1 1 "# /etc/sysctl.d/80-userns.conf
-kernel/unprivileged_userns_clone=1

$(devsec 1)"
expect_refused "a second file fails as - kernel...." true 1 1 "$(devsec 1)

# /etc/sysctl.d/99-userns.conf
- kernel.unprivileged_userns_clone=0
"
expect_pass "devsec's 0 alone passes where the host leaves them off" false 0 0 "$ubuntu$(devsec 0)"
expect_pass "a host that doesn't name the setting leaves them off" unset 0 1 "$ubuntu$(devsec 0)"
expect_pass "a kernel without the setting passes where the host leaves them off" unset absent absent "$ubuntu$(devsec 0)"
expect_refused "an unreadable /proc fails where the host leaves them off" unset denied 1 "$ubuntu$(devsec 0)"
expect_refused "a 1 in /proc fails where the host leaves them off" false 1 1 "$ubuntu$(devsec 0)"
# systemd before 255, as on Debian 12, has no --tldr and prints the files'
# comments, a path or the key among them.
touch "$work/old-systemd"
old_devsec='# /etc/sysctl.d/90-dev-sec.conf
# /proc/sys/kernel/unprivileged_userns_clone, see devsec
; kernel.unprivileged_userns_clone=0
kernel.unprivileged_userns_clone=1

'
old_sysctl_conf='# /etc/sysctl.d/99-sysctl.conf
# /etc/sysctl.conf - Configuration file for setting system variables
#kernel.unprivileged_userns_clone=0

'
expect_pass "without --tldr, devsec's 1 alone passes past the comments" true 1 1 "$ubuntu$old_devsec$old_sysctl_conf"
expect_refused "without --tldr, a second file still fails" true 1 1 "$ubuntu$old_devsec# /etc/sysctl.d/99 local.conf
kernel.unprivileged_userns_clone=1
"
rm "$work/old-systemd"

# A declared port with nothing behind it yet, such as 443 before a server's
# proxy runs, is closed, not exposed. Only a port that answers undeclared is.
section "the scan fails only on a port that answers undeclared"
scan_that=$(cd "$dir" && uv run --quiet python -c '
import yaml
play = next(p for p in yaml.safe_load(open("site.yml")) if "scan" in p.get("tags", []))
task = next(t for t in play["tasks"] if t.get("name") == "Fail when a port answers that isn'"'"'t declared")
print(task["ansible.builtin.assert"]["that"])')
scan() { (cd "$dir" && uv run --quiet ansible localhost -o -m ansible.builtin.assert -a "that='$scan_that'" -e "{\"open\": $1, \"expected\": $2}" 2>&1); }
out=$(scan '[6969]' '[80, 443, 6969]') && pass "passes with a declared port closed" || fail "passes with a declared port closed" "$out"
out=$(scan '[80, 443, 6969]' '[80, 443, 6969]') && pass "passes with every declared port open" || fail "passes with every declared port open" "$out"
# A false assertion, not an error evaluating it.
out=$(scan '[6969, 8080]' '[80, 443, 6969]')
grep -qF '"evaluated_to": false' <<< "$out" && pass "fails on an undeclared port that answers" || fail "fails on an undeclared port that answers" "$out"

# A run with --tags still needs the servers, or the scan checks none and passes.
section "a run with --tags still builds the inventory"
for tag in scan sudo_password; do
  out=$(ap site.yml -e target=all --tags "$tag" --list-tasks 2>&1)
  grep -qE '^ +Add each server\s+TAGS: \[.*always' <<< "$out" \
    && pass "--tags $tag adds the servers" || fail "--tags $tag adds the servers" "$out"
  # sudo-rs's prompt times Ansible out, so every run picks its sudo first.
  grep -qE '^ +Become through sudo.ws where sudo is sudo-rs\s+TAGS: \[.*always' <<< "$out" \
    && pass "--tags $tag picks the server's sudo" || fail "--tags $tag picks the server's sudo" "$out"
done

# --tags scan runs from the laptop alone: it logs in to no server, reads each
# server's ports from its host file, and skips a tailnet-only one. A fake nmap
# stands in, and the addresses are TEST-NET ones nothing answers on.
section "--tags scan scans from the laptop alone"
mkdir -p "$work/bin"
cat > "$work/bin/nmap" <<'NMAP'
#!/bin/sh
for a; do last=$a; done
echo "$last" >> "$FAKE_NMAP_LOG"
printf 'Host: %s ()\tPorts: %s\n' "$last" "$FAKE_OPEN"
echo "# Nmap done at Sat Dec 26 00:00:00 2026 -- 1 IP address (1 host up) scanned in 5.00 seconds"
NMAP
chmod +x "$work/bin/nmap"
printf 'hosts:\n  dor-lomin:\n    display: D\n    address: 192.0.2.10\n    port: 6969\n    user: admin\n    deploy: true\n  esgaroth:\n    display: E\n    address: 192.0.2.11\n    port: 22\n    user: admin\n    deploy: false\n' > "$work/scan-hosts.yaml"
scan_run() {
  : > "$work/nmap.log"
  (cd "$dir" && PATH="$work/bin:$PATH" FAKE_NMAP_LOG="$work/nmap.log" FAKE_OPEN="$1" \
    uv run --quiet ansible-playbook site.yml --tags scan -e target=all -e "hosts_file=$work/scan-hosts.yaml" 2>&1)
}
if out=$(scan_run '6969/open/tcp//ssh///, 443/open/tcp//https///'); then
  pass "passes when only declared ports answer"
else
  fail "passes when only declared ports answer" "$out"
fi
[ "$(cat "$work/nmap.log")" = 192.0.2.10 ] && pass "scans the public server and skips the tailnet-only one" \
  || fail "scans the public server and skips the tailnet-only one" "$(cat "$work/nmap.log")"
grep -qE '(ok|changed|fatal): \[(dor-lomin|esgaroth)\]|UNREACHABLE' <<< "$out" \
  && fail "logs in to no server" "$out" || pass "logs in to no server"
if out=$(scan_run '6969/open/tcp//ssh///, 8080/open/tcp//http///'); then
  fail "fails when an undeclared port answers" "$out"
else
  grep -qF "answers on 8080" <<< "$out" && pass "fails when an undeclared port answers" \
    || fail "fails when an undeclared port answers, at its own check" "$out"
fi

section "every server has its settings"
for name in $(sed -n '/^hosts:/,/^[a-z]/s/^  \([a-z0-9-]*\):$/\1/p' "$REPO/home/.chezmoidata/hosts.yaml"); do
  [ -f "$dir/hosts/$name.yml" ] && pass "$name has ansible/hosts/$name.yml" || fail "$name has ansible/hosts/$name.yml"
  grep -q "^  $name:" "$dir/packages.yml" && pass "$name has a package list" || fail "$name has a package list"
  # A server that deploys needs the repo its checkout comes from.
  deploys=$(awk -v n="  $name:" '$0 == n { s = 1; next } s && /^  [a-z0-9-]+:$/ { s = 0 } s && $1 == "deploy:" { print $2 }' "$REPO/home/.chezmoidata/hosts.yaml")
  if [ "$deploys" = true ]; then
    grep -qE '^deploy_github_repo: [a-z0-9-]+/[A-Za-z0-9._-]+$' "$dir/hosts/$name.yml" \
      && pass "$name names the repo deploy fetches" || fail "$name names the repo deploy fetches"
  fi
  # Deploy keys live in 1Password; a host file names them, never holds one.
  found=$(grep -nE 'ssh-[a-z0-9-]+ AAAA' "$dir/hosts/$name.yml")
  [ -z "$found" ] && pass "$name holds no SSH key" || fail "$name holds no SSH key" "$found"
  # Keys, aliases and markers are named by a repo's last segment, so a retired
  # repo sharing it with a fetched one would delete that one's key and alias.
  list() { sed -n "s/^$1: *//p" "$dir/hosts/$name.yml" | tr -d '[]' | tr ',' '\n' | tr -d ' ' | grep . | sed 's#.*/##' | sort -u; }
  both=$(comm -12 <({ list deploy_github_repo; list deploy_submodule_repos; } | sort -u) <(list deploy_retired_repos))
  [ -z "$both" ] && pass "$name retires no repo name it still fetches" || fail "$name retires no repo name it still fetches" "$both"
done

# The site deploys from arwen's image since rivendell#106, so Rivendell keeps
# no read key or alias for the old arwen submodule.
section "Rivendell has no submodule deploy keys"
grep -qx 'deploy_submodule_repos: \[\]' "$dir/hosts/rivendell.yml" \
  && pass "Rivendell fetches no submodule" || fail "Rivendell fetches no submodule" "$(grep '^deploy_submodule_repos' "$dir/hosts/rivendell.yml")"
grep -qE '^deploy_retired_repos: \[(.*, *)?ctejada10/arwen(,.*)?\]$' "$dir/hosts/rivendell.yml" \
  && pass "Rivendell retires arwen's read key and alias" || fail "Rivendell retires arwen's read key and alias"
for task in "Stop rewriting retired repos' URLs to their alias" "Take out retired repos' Host aliases" "Delete retired repos' read keys"; do
  grep -qF -- "- name: $task" "$dir/roles/deploy/tasks/main.yml" \
    && pass "the deploy role has: $task" || fail "the deploy role has: $task"
done

# Prometheus on taniquetil finds every machine on the tailnet and scrapes
# node_exporter on its :9100. On a server it listens on every address, so UFW
# is what keeps it to the tailnet, and a server is on the tailnet only with
# tailscale on. The one way to leave it out is hosts.yaml's nodeExporterOptOut.
section "node_exporter on every server, for the tailnet only"
grep -qxF '        node_exporter: "{{ item.key not in hosts_data.nodeExporterOptOut | default([], true) }}"' "$dir/site.yml" \
  && pass "every server runs it unless hosts.yaml opts it out" || fail "every server runs it unless hosts.yaml opts it out"
tasks=$(cat "$dir/roles/node_exporter/tasks/main.yml")
fw=$(grep -nx -- '    - firewall' "$dir/site.yml" | cut -d: -f1)
ne=$(grep -nx -- '    - node_exporter' "$dir/site.yml" | cut -d: -f1)
[ -n "$fw" ] && [ -n "$ne" ] && [ "$ne" -gt "$fw" ] \
  && pass "it starts only after UFW is on" || fail "it starts only after UFW is on" "firewall at line $fw, node_exporter at line $ne"
grep -qF "state: \"{{ 'present' if node_exporter | bool else 'absent' }}\"" <<< "$tasks" \
  && grep -qxF '      ARGS=""' <<< "$tasks" && grep -qxF '    enabled: true' <<< "$tasks" \
  && pass "its role installs it, on its default address, started at boot" \
  || fail "its role installs it, on its default address, started at boot" "$tasks"
whens=$(grep -E '^ +(when:|- )' <<< "$tasks" | grep -v '^- name:' | sort -u)
[ "$whens" = "$(printf '%s\n' '    - node_exporter | bool' '    - not (ansible_check_mode and node_exporter_package is changed)' '  when:' '  when: node_exporter | bool' | sort)" ] \
  && pass "and nothing but the opt-out skips it" || fail "and nothing but the opt-out skips it" "$whens"
found=$(grep -rnE -- '^[^#]*web\.listen-address' "$dir/site.yml" "$dir/packages.yml" "$dir/roles" "$dir/hosts")
[ -z "$found" ] && pass "nothing sets its listen address" || fail "nothing sets its listen address" "$found"
grep -qx '    default: deny' < <(grep -A3 -- '- name: Deny incoming by default' "$dir/roles/firewall/tasks/main.yml") \
  && grep -qx '    rule: allow' < <(grep -B2 -- '    interface: tailscale0' "$dir/roles/firewall/tasks/main.yml") \
  && pass "UFW denies incoming and allows the tailnet" || fail "UFW denies incoming and allows the tailnet"
# Read as Ansible reads them, so a quoted port or a range counts too.
# include_vars would win over the opt-out list, so no host file sets it.
out=$(cd "$dir" && uv run --quiet python -c '
import sys, yaml
def covers(p):
    a, _, b = str(p).partition(":")
    return int(a) <= 9100 <= int(b or a)
for name in yaml.safe_load(open(sys.argv[1]))["hosts"]:
    h = yaml.safe_load(open(f"hosts/{name}.yml"))
    print(name, "tailnet", h.get("tailscale") is True)
    print(name, "own", "node_exporter" not in h)
    print(name, "internet", not any(covers(r["port"]) for r in h.get("public_ports") or []))
    print(name, "lan", name == "taniquetil" or not any(covers(r["port"]) for r in h.get("lan_ports") or []))
' "$REPO/home/.chezmoidata/hosts.yaml" 2>&1)
[ -n "$out" ] || fail "reads every server's settings" "$out"
while read -r name what ok; do
  case $what in
    tailnet) label="$name is on the tailnet" ;;
    own) label="$name leaves node_exporter to hosts.yaml" ;;
    internet) label="$name keeps 9100 off the internet" ;;
    lan) label="$name keeps 9100 off its LAN" ;;
    *) fail "reads every server's settings" "$name $what $ok"; continue ;;
  esac
  [ "$ok" = True ] && pass "$label" || fail "$label"
done <<< "$out"
# Prometheus runs in Docker on taniquetil, so its scrape of its own host comes
# from a Docker bridge's private address, not over tailscale0.
grep -qF -- '- { port: 9100, proto: tcp,' "$dir/hosts/taniquetil.yml" \
  && pass "taniquetil's own containers can scrape it" || fail "taniquetil's own containers can scrape it"

section "GitHub's pinned host keys"
keys=$(sed -n '/^  github_ssh_host_keys:/,/^  [a-z]/s/^    - //p' "$dir/pins.yml")
[ "$(wc -l <<< "$keys" | tr -d ' ')" = 3 ] && pass "three are pinned" || fail "three are pinned" "$keys"
while read -r key; do
  [ -n "$key" ] || continue
  printf 'github.com %s\n' "$key" | ssh-keygen -lf - >/dev/null 2>&1 \
    && pass "the ${key%% *} key parses" || fail "the ${key%% *} key parses" "$key"
done <<< "$keys"

summary
