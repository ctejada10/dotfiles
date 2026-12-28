#!/usr/bin/env bash
# The public-port scan in site.yml must fail when nmap scanned no host (an
# address that doesn't resolve), not pass on an empty list of open ports. Runs
# the inventory play and the scan play alone, with a fake nmap and a host list
# of TEST-NET addresses, so it needs the pinned Ansible but no collections and
# logs in to nothing.
#
#   bash tests/ansible-scan.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

dir="$REPO/ansible"
work="$(mktemp -d "${TMPDIR:-/tmp}/ansible-scan.XXXXXX")" || exit 1
trap 'rm -rf "$work"' EXIT

(cd "$dir" && uv run --offline --quiet python - "$work/scan.yml" <<'PYEOF'
import sys, yaml
plays = yaml.safe_load(open("site.yml"))
keep = [p for p in plays if p["name"].startswith(("Build the inventory", "Scan each public server"))]
yaml.safe_dump(keep, open(sys.argv[1], "w"))
PYEOF
) || { fail "the two plays were extracted"; summary; exit 1; }

mkdir -p "$work/bin"
ln -s "$dir/hosts" "$work/hosts"
cat > "$work/bin/nmap" <<'NMAP'
#!/bin/sh
for a; do last=$a; done
if [ "${FAKE_SCANNED:-1}" = 0 ]; then
  echo "Failed to resolve \"$last\"." >&2
  echo "# Nmap done at Sat Dec 26 00:00:00 2026 -- 0 IP addresses (0 hosts up) scanned in 0.03 seconds"
  exit 0
fi
printf 'Host: %s ()\tPorts: %s\n' "$last" "$FAKE_OPEN"
echo "# Nmap done at Sat Dec 26 00:00:00 2026 -- 1 IP address (1 host up) scanned in 5.00 seconds"
NMAP
chmod +x "$work/bin/nmap"
printf 'hosts:\n  dor-lomin:\n    display: D\n    address: 192.0.2.10\n    port: 6969\n    user: admin\n    deploy: true\n' > "$work/hosts.yaml"

scan() {
  (cd "$dir" && PATH="$work/bin:$PATH" FAKE_OPEN="$1" FAKE_SCANNED="$2" \
    uv run --offline --quiet ansible-playbook "$work/scan.yml" --tags scan -e target=all -e "hosts_file=$work/hosts.yaml" 2>&1)
}

section "the scan"
if out=$(scan '6969/open/tcp//ssh///' 1); then pass "passes when the host was scanned and only declared ports answer"
else fail "passes when the host was scanned and only declared ports answer" "$out"; fi
if out=$(scan '' 0); then fail "fails when nmap scanned no host" "$out"
else
  grep -qF "scanned no host" <<< "$out" && pass "fails when nmap scanned no host, at its own check" \
    || fail "fails when nmap scanned no host, at its own check" "$out"
fi

summary
