#!/usr/bin/env bash
# Ansible's no_log hides a task's whole result, `msg` included, so an assert with
# a fail_msg and no_log shows the operator "the output has been hidden" in place
# of its message. The no_log checks that compute a verdict and the task that
# refuses on it are also run, on localhost. Needs the pinned Ansible but no
# collections.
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

# A verdict computed under no_log and the task that refuses on it, taken from
# the role as written and run on localhost: the refusal's message must show and
# the secret must not.
section "a refusal shows its message and not the secret"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# playbook <tasks file> <task name>...
playbook() {
  (cd "$dir" && uv run --offline --quiet python - "$@" <<'PYEOF'
import sys, yaml

def find(node, name):
    if isinstance(node, list):
        for item in node:
            if hit := find(item, name):
                return hit
    elif isinstance(node, dict):
        if node.get("name") == name:
            return node
        for value in node.values():
            if hit := find(value, name):
                return hit

path, *names = sys.argv[1:]
tasks = yaml.safe_load(open(path))
print(yaml.safe_dump([{"hosts": "localhost", "gather_facts": False,
                       "tasks": [find(tasks, name) for name in names]}]))
PYEOF
  )
}
# run <playbook> <extra vars as JSON>
run() { (cd "$dir" && uv run --offline --quiet ansible-playbook -i localhost, -c local "$1" -e "$2" 2>&1); }
# case <label> <accept|refuse> <playbook> <extra vars> <the secret> <the message it shows>
case_() {
  local out rc
  out=$(run "$3" "$4"); rc=$?
  if [ "$2" = accept ]; then
    [ "$rc" = 0 ] && ! grep -qF "$5" <<< "$out" && pass "$1" || fail "$1" "exit $rc: $out"
  else
    [ "$rc" != 0 ] && grep -qF "$6" <<< "$out" && ! grep -qF "$5" <<< "$out" && pass "$1" || fail "$1" "exit $rc: $out"
  fi
}

playbook roles/sudo_password/tasks/main.yml \
  "Check the two entries against the playbook's floor" \
  "Refuse a mismatch, or a password below the playbook's floor" > "$work/sudo.yml"
case_ "sudo_password accepts two matching strong entries" accept "$work/sudo.yml" \
  '{"first_entry": {"user_input": "Aaaaaaaaaaa1!"}, "second_entry": {"user_input": "Aaaaaaaaaaa1!"}}' "Aaaaaaaaaaa1" ""
case_ "sudo_password refuses entries that differ, with its message" refuse "$work/sudo.yml" \
  '{"first_entry": {"user_input": "Aaaaaaaaaaa1!"}, "second_entry": {"user_input": "Bbbbbbbbbbb2?"}}' "Bbbbbbbbbbb2" "The two didn't match"
case_ "sudo_password refuses a short password, with its message" refuse "$work/sudo.yml" \
  '{"first_entry": {"user_input": "Aaaaaaaa1"}, "second_entry": {"user_input": "Aaaaaaaa1"}}' "Aaaaaaaa1" "The two didn't match"

playbook roles/deploy/tasks/main.yml \
  "Check the token read and the file to write it to" \
  "Refuse an empty token or no file to write it to" > "$work/deploy.yml"
case_ "deploy accepts a token and a file" accept "$work/deploy.yml" \
  '{"deploy_op_token": "tok-aaaaaaaa", "deploy_op_token_file": "/etc/x/token", "deploy_op_token_ref": "op://v/i/f"}' "tok-aaaaaaaa" ""
case_ "deploy refuses an empty token, with its message" refuse "$work/deploy.yml" \
  '{"deploy_op_token": "", "deploy_op_token_file": "/etc/x/token", "deploy_op_token_ref": "op://v/i/f"}' "tok-" "read as empty"
case_ "deploy refuses no file, with its message and without the token" refuse "$work/deploy.yml" \
  '{"deploy_op_token": "tok-aaaaaaaa", "deploy_op_token_file": "", "deploy_op_token_ref": "op://v/i/f"}' "tok-aaaaaaaa" "read as empty"

summary
