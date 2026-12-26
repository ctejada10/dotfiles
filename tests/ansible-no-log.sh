#!/usr/bin/env bash
# Ansible's no_log hides a task's whole result, `msg` included, so an assert with
# a fail_msg and no_log shows the operator "the output has been hidden" in place
# of its message. Needs the pinned Ansible's Python (PyYAML) but no collections.
#
#   bash tests/ansible-no-log.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

dir="$REPO/ansible"

section "no assert hides its own fail_msg behind no_log"
out=$(cd "$dir" && uv run --offline --quiet python - roles/*/tasks/*.yml site.yml bootstrap.yml <<'PYEOF'
import sys, yaml

def walk(node, path):
    if isinstance(node, list):
        for item in node:
            yield from walk(item, path)
    elif isinstance(node, dict):
        if node.get("no_log") and any(
            k in ("assert", "ansible.builtin.assert") and isinstance(v, dict) and "fail_msg" in v
            for k, v in node.items()
        ):
            yield f"{path}: {node.get('name', '(unnamed)')}"
        for value in node.values():
            yield from walk(value, path)

bad = []
for path in sys.argv[1:]:
    with open(path) as f:
        bad += list(walk(yaml.safe_load(f), path))
print("\n".join(bad))
PYEOF
)
rc=$?
[ "$rc" = 0 ] && pass "the scan ran" || fail "the scan ran" "exit $rc"
[ -z "$out" ] && pass "none found" || fail "an assert with a fail_msg is under no_log" "$out"

summary
