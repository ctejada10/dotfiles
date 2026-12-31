#!/usr/bin/env bash
# tests/reaches-server.sh, on throwaway copies of this repo with one change
# each. Linux only, as the server role is.
#
#   bash tests/reaches-server-test.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

[ "$(uname)" = Linux ] || { echo "  skip  chezmoi renders a server's home on Linux only"; exit 0; }

T="$(mktemp -d "${TMPDIR:-/tmp}/reaches-server-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT
r="$T/repo"
mkdir "$r"
# The files as they are here, uncommitted ones too.
git -C "$REPO" ls-files -z --cached --others --exclude-standard | tar -C "$REPO" --null --ignore-failed-read -T - -cf - | tar -x -C "$r"
g() { git -C "$r" -c user.name=t -c user.email=t@localhost -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
g init -q -b main
g add -A
g commit -q -m base
base=$(g rev-parse HEAD)

# expect <true|false> <what> <shell run in the copy>
expect() {
  local out
  g reset -q --hard "$base" && g clean -qfd
  (cd "$r" && eval "$3") || { fail "$2" "the change itself failed"; return; }
  g add -A
  g commit -q -m change || { fail "$2" "the change changed nothing"; return; }
  out=$(bash "$r/tests/reaches-server.sh" HEAD^ 2>"$T/err")
  [ "$out" = "server=$1" ] && pass "$2" || fail "$2" "$out: $(cat "$T/err")"
}

section "a change to the Macs alone skips the playbook"
expect false "the Brewfile" 'echo "# x" >> Brewfile'
expect false "the Dock" 'echo "# x" >> home/.chezmoitemplates/dock.py'
expect false "a Mac's setup script" 'sed -i "2a # x" home/.chezmoiscripts/run_after_30-macos-settings.sh.tmpl'  # sed-i-ok: this test runs on Linux only
expect false "a new setup script for a Mac" 'printf "{{ if .isMac }}\n#!/bin/bash\n{{ end }}\n" > home/.chezmoiscripts/run_after_99-x.sh.tmpl'
expect false "docs and other tests" 'echo x >> README.md; echo "# x" >> tests/dock.sh'
expect false "a Mac's line in .chezmoiignore" 'printf "\n{{ if .isMac }}\n.x\n{{ end }}\n" >> home/.chezmoiignore'

section "a change that reaches a server runs it"
expect true "the playbook" 'echo "# x" >> ansible/site.yml'
expect true "the playbook's test" 'echo "# x" >> tests/server-playbook.sh'
expect true "the workflow" 'echo "# x" >> .github/workflows/tests.yml'
for data in hosts keys kex; do
  expect true "$data.yaml, which the playbook reads" "echo '# x' >> home/.chezmoidata/$data.yaml"
done
for file in .gitattributes home/.chezmoi.toml.tmpl home/.chezmoiversion tests/lib.sh tests/reaches-server.sh; do
  expect true "$file" "echo '# x' >> $file"
done
expect true "a file in a server's home" 'echo "# x" >> home/dot_zshrc.tmpl'
expect true "a server's setup script" 'sed "s/check-hostname: this/check-hostname: x this/" home/.chezmoiscripts/run_before_10-check-hostname.sh.tmpl > x && mv x home/.chezmoiscripts/run_before_10-check-hostname.sh.tmpl'
expect true "a shared template a server's script uses" 'echo "# x" >> home/.chezmoitemplates/script-lib.sh'
expect true "a file .chezmoiignore starts keeping from a server" 'echo .zshrc >> home/.chezmoiignore'
expect true "a file to delete from a server" 'echo .x >> home/.chezmoiremove'
expect true "a setup script moved from before to after" 'git mv home/.chezmoiscripts/run_before_25-claude-code.sh.tmpl home/.chezmoiscripts/run_after_25-claude-code.sh.tmpl'
expect true "a folder made exact" 'git mv home/dot_zsh home/exact_dot_zsh'
expect true "a file to remove" 'touch home/remove_dot_bashrc'
expect true "a download for a server" 'mkdir home/.chezmoiexternals; printf "[\".x\"]\ntype = \"file\"\nurl = \"https://example.com\"\n" > home/.chezmoiexternals/x.toml'
expect true "a download in a symlinked file" 'printf "[\".x\"]\ntype = \"file\"\nurl = \"https://example.com\"\n" > x.toml; g add x.toml; g commit -q -m x; ln -s ../x.toml home/.chezmoiexternal.toml'
g reset -q --hard "$base" && g clean -qfd
echo .x >> "$r/home/.chezmoiremove"
g add -A && g commit -q -m "remove .x" && base=$(g rev-parse HEAD)
expect true "an ignore rule that keeps a file from being removed" 'echo .x >> home/.chezmoiignore'
echo '  x: "{{ lookup(\"file\", playbook_dir ~ \"/../home/.chezmoidata/pins.yaml\") }}"' >> "$r/ansible/site.yml"
g add -A && g commit -q -m "read pins.yaml" && base=$(g rev-parse HEAD)
expect true "a data file the playbook has come to read" 'echo "# x" >> home/.chezmoidata/pins.yaml'

section "what it can't tell runs it"
expect true "a home that doesn't render" 'echo "{{ x" >> home/dot_zshrc.tmpl'
out=$(bash "$r/tests/reaches-server.sh" no-such-commit 2>/dev/null)
[ "$out" = server=true ] && pass "a base that isn't there" || fail "a base that isn't there" "$out"
out=$(TMPDIR="$T/missing" bash "$r/tests/reaches-server.sh" "$base" 2>/dev/null)
[ "$out" = server=true ] && pass "no temp folder to work in" || fail "no temp folder to work in" "$out"

section "the caller's own SANDBOX"
mkdir "$T/mine"
g reset -q --hard "$base" && echo x >> "$r/README.md" && g add -A && g commit -q -m change
out=$(SANDBOX="$T/mine" bash "$r/tests/reaches-server.sh" HEAD^ 2>/dev/null)
[ "$out" = server=false ] && [ -d "$T/mine" ] && pass "is left alone" || fail "is left alone" "$out"

summary
