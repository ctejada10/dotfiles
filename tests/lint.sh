#!/usr/bin/env bash
# Lints what actually runs: every setup script rendered for every role this OS
# can take, plus the repo's own shell files. A script that renders to nothing
# for a role is skipped for that role, as chezmoi skips it.

set -uo pipefail
. "$(dirname "$0")/lib.sh"

if ! command -v shellcheck >/dev/null 2>&1; then
  echo "lint: shellcheck is not installed" >&2
  exit 1
fi

roles=(ci laptop agent-mini)
[ "$(uname)" = Linux ] && roles=(ci server)

section "setup scripts and hook templates, rendered per role"
for role in "${roles[@]}"; do
  sandbox "$role" >/dev/null 2>&1 || { fail "init as $role"; continue; }
  for script in "$REPO"/home/.chezmoiscripts/*.tmpl "$REPO"/home/dot_claude/hooks/*.sh.tmpl; do
    name="$(basename "$script" .tmpl) as $role"
    rendered="$SANDBOX/rendered.sh"
    if ! cz execute-template < "$script" > "$rendered" 2>"$SANDBOX/err"; then
      fail "$name renders" "$(cat "$SANDBOX/err")"
      continue
    fi
    [ -n "$(tr -d '[:space:]' < "$rendered")" ] || continue
    if ! bash -n "$rendered" 2>"$SANDBOX/err"; then
      fail "$name parses" "$(cat "$SANDBOX/err")"
    elif out=$(shellcheck -S warning -s bash "$rendered" 2>&1); then
      pass "$name"
    else
      fail "$name is shellcheck-clean" "$out"
    fi
  done
  cleanup_sandbox
done

section "repo scripts"
for file in "$REPO"/tests/*.sh "$REPO"/.githooks/pre-commit \
            "$REPO"/home/dot_claude/hooks/*.sh "$REPO"/home/executable_dot_tmux-window-name.sh \
            "$REPO"/home/dot_local/bin/executable_worktree-ttl \
            "$REPO"/home/dot_local/bin/executable_repo-snapshots \
            "$REPO"/home/dot_local/share/dotfiles/hermes/storage-watch.sh \
            "$REPO"/home/dot_local/bin/executable_personal-backup \
            "$REPO"/home/dot_local/bin/executable_hermes-rotate-logs \
            "$REPO"/ansible/install-collections.sh; do
  name="${file#"$REPO"/}"
  if out=$(shellcheck -S warning -x "$file" 2>&1); then pass "$name"; else fail "$name" "$out"; fi
done

# GNU's bare `sed -i script file` fails on a Mac, where -i takes a suffix
# (PR #109 failed four checks on every Mac). A Linux-only test may keep one
# with `# sed-i-ok: <reason>` on its line.
# gnu_sed <file>...: each line with a sed whose -i takes no suffix, one sed at a time.
gnu_sed() {
  perl -ne '
    next if /^\s*#/ || /# sed-i-ok: \S/;
    my $hit;
    for my $part (split /\|\||&&|[|;&]/) {
      $part =~ s/\s#.*//;
      my ($opts) = $part =~ /(?:^|[^\w-])sed((?:\s+-[A-Za-z]+)*\s+-[A-Za-z]*i(?:\s.*)?)$/ or next;
      $hit = 1 unless $opts =~ /-[A-Za-z]*i\s+(?:\x27\x27|"")(?:\s|$)/;
    }
    print "$ARGV:$.:$_" if $hit;
  } continue { close ARGV if eof' "$@"
}

section "tests edit files in place the way both seds take"
cases="${TMPDIR:-/tmp}/lint-sed.$$"
# Built from $S, so these lines don't trip the rule on this file.
S="sed"
printf '%s\n' >"$cases" \
  "$S -i 's/a/b/' f" \
  "$S -i \"\" s/a/b/ a || $S -i s/a/b/ a" \
  "$S -E -i 's/a/b/' f" \
  "ok $S -i '' 's/a/b/' f" \
  "ok $S -i \"\" 's/a/b/' f && $S -i.bak 's/a/b/' f" \
  "ok $S /a/p file > result # use -i for edits" \
  "ok $S 's/a/b/' f | grep -i a" \
  "ok $S -n 1p f  # a comment with $S -i in it" \
  "ok grep -i $S input"
want=$(grep -vc '^ok ' "$cases")
got=$(gnu_sed "$cases" | grep -vc ':ok ')
extra=$(gnu_sed "$cases" | grep ':ok ' || true)
rm -f "$cases"
[ "$got" = "$want" ] && [ -z "$extra" ] && pass "the rule flags each bare in-place sed and nothing else" \
  || fail "the rule flags each bare in-place sed and nothing else" "flagged $got of $want; wrongly flagged: $extra"
hits=$(gnu_sed "$REPO"/tests/*.sh)
[ -z "$hits" ] && pass "no bare GNU sed -i" \
  || fail "no bare GNU sed -i: use edit() from tests/comment-ratchet.sh, -i.bak, or sed -i '' in a Mac-only test" "${hits//"$REPO"\//}"

section "zsh files parse"
for file in "$REPO"/home/dot_zsh/*.zsh; do
  name="${file#"$REPO"/}"
  if out=$(zsh -n "$file" 2>&1); then pass "$name"; else fail "$name" "$out"; fi
done

# The mini's one rules file. Codex reads it as plain text and Claude Code
# imports it, so: no em dashes (Carlos's rule), no HTML comments (Codex would
# read them as text), and no @ outside backticks (Claude would read an import).
section "the shared rules file"
rules="$REPO/home/dot_codex/AGENTS.md"
if [ -f "$rules" ]; then
  pass "exists"
  grep -n '<!--' "$rules" >/dev/null && fail "has no HTML comments" || pass "has no HTML comments"
  odd=$(LC_ALL=C grep -n '[^ -~]' "$rules" || true)
  [ -z "$odd" ] && pass "is plain ASCII: no en dashes or invisible characters" || fail "is plain ASCII: no en dashes or invisible characters" "$odd"
  grep -q 'never co-authored by an AI agent' < <(head -n 8 "$rules") \
    && pass "opens with the no-AI-attribution rule" || fail "opens with the no-AI-attribution rule"
  stray=$(sed 's/`[^`]*`//g' "$rules" | grep -n '@' || true)
  [ -z "$stray" ] && pass "has no @ outside backticks" || fail "has no @ outside backticks" "$stray"
  # A clone you work in stays in ~/worktrees; only a throwaway one goes to scratch.
  clones=$(grep -n 'clone' "$rules" | grep 'scratch' | grep -v -F '/worktrees`' || true)
  [ -z "$clones" ] && pass "sends only throwaway clones to scratch" || fail "sends only throwaway clones to scratch" "$clones"
  lines=$(wc -l < "$rules" | tr -d ' ')
  [ "$lines" -le 200 ] && pass "stays under 200 lines ($lines)" || fail "stays under 200 lines" "$lines lines"
else
  fail "exists" "$rules"
fi

# Claude Code's own rules on the mini, imported after AGENTS.md: the same
# limits, since an @ outside backticks would be read as another import.
section "Claude Code's rules file"
cc="$REPO/home/dot_claude/claude-rules.md"
odd=$(LC_ALL=C grep -n '[^ -~]' "$cc" || true)
[ -z "$odd" ] && pass "is plain ASCII" || fail "is plain ASCII" "$odd"
stray=$(sed 's/`[^`]*`//g' "$cc" | grep -n '@' || true)
[ -z "$stray" ] && pass "has no @ outside backticks" || fail "has no @ outside backticks" "$stray"
for section_name in Asking Routing 'Skills and reviews' Models 'Memory and permission prompts'; do
  grep -qx "## $section_name" "$cc" && pass "has $section_name" || fail "has $section_name"
  grep -qx "### $section_name" "$REPO/home/dot_codex/AGENTS.md" && fail "AGENTS.md no longer has $section_name" || pass "AGENTS.md no longer has $section_name"
done
grep -n $'\xe2\x80\x94' "$REPO/home/dot_claude/routing.md" >/dev/null && fail "routing.md has no em dashes" || pass "routing.md has no em dashes"

# Parsed, not compiled: py_compile would leave a bytecode cache in the source.
section "Python hooks and tools parse with macOS's own python3"
for file in "$REPO"/home/dot_claude/hooks/*.py "$REPO"/home/dot_local/bin/executable_proof "$REPO"/home/dot_local/bin/executable_mac-freeze "$REPO"/home/dot_local/bin/executable_footguns "$REPO"/home/dot_local/bin/executable_comment-ratchet; do
  name="${file#"$REPO"/}"
  if out=$(/usr/bin/python3 -B -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$file" 2>&1); then
    pass "$name"
  else
    fail "$name" "$out"
  fi
done

summary
