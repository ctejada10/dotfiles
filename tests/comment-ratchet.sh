#!/usr/bin/env bash
# The comment ratchet: runs it in a throwaway repo and checks what it counts,
# what it lets through, and that the baseline only goes down.
#
#   bash tests/comment-ratchet.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

script="$REPO/home/dot_local/bin/executable_comment-ratchet"
work="$(mktemp -d "${TMPDIR:-/tmp}/comment-ratchet.XXXXXX")"
trap 'rm -rf "$work"' EXIT
repo="$work/repo"
git init -q -b main "$repo"
commit() { git -C "$repo" add -A && git -C "$repo" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -q -m "$1"; }
cr() { (cd "$repo" && /usr/bin/python3 -B "$script" "$@"); }

expect() {
  local want="$1" label="$2" got; shift 2
  "$@" >/dev/null 2>&1; got=$?
  [ "$got" = "$want" ] && pass "$label" || fail "$label" "exit $got, wanted $want"
}

mkdir -p "$repo/src" "$repo/vendor/lib" "$repo/web"
cat > "$repo/src/app.py" <<'EOF'
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# SPDX-License-Identifier: MIT
import os  # noqa: F401

# Loop over the items.
def run(items):
    url = "http://example.com/#not-a-comment"
    # simplified for now, fix later
    for item in items:  # type: ignore[attr-defined]
        print(item)  # print it
    # See docs/adr/0003-retry-budget.md
    # Upstream bug: https://github.com/psf/requests/issues/1234
    return url
EOF
cat > "$repo/src/job.sh" <<'EOF'
#!/bin/bash
# shellcheck disable=SC2086
# Run the job.
echo "a # not a comment"
  # indented comment
EOF
cat > "$repo/web/app.ts" <<'EOF'
// eslint-disable-next-line no-console
// add one
/* a block
   that spans lines */
const x = 1; // trailing is not counted outside Python
EOF
printf '# vendored\n' > "$repo/vendor/lib/x.py"
printf '# Title\n\nA markdown heading is not a comment.\n' > "$repo/README.md"
commit init

section "counting"
out=$(cr count)
grep -qx $'3\tsrc/app.py' <<< "$out" && pass "Python: comments that restate, excuse or trail code count; directives, licenses, ADR pointers and links don't" \
  || fail "Python counts" "$out"
grep -qx $'2\tsrc/job.sh' <<< "$out" && pass "shell: whole-line comments count, the shebang and shellcheck don't" || fail "shell counts" "$out"
grep -qx $'3\tweb/app.ts' <<< "$out" && pass "TypeScript: // and every line of a /* */ block count" || fail "TypeScript counts" "$out"
grep -q 'vendor/' <<< "$out" && fail "skips vendored code" "$out" || pass "skips vendored code"
grep -q 'README' <<< "$out" && fail "skips Markdown" || pass "skips Markdown"
grep -qx $'8\ttotal' <<< "$out" && pass "totals them" || fail "totals them" "$out"

section "a Raycast script command's header"
cat > "$repo/src/today.sh" <<'EOF2'
#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Today
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 📓

# Documentation:
# @raycast.description Opens today's note.
# @raycast.author Carlos E. Tejada

# Open the note.
exec scripts today
EOF2
git -C "$repo" add src/today.sh
out=$(cr count)
grep -qx $'1\tsrc/today.sh' <<< "$out" && pass "counts only the comment under a Raycast header" || fail "counts only the comment under a Raycast header" "$out"
printf '# Required parameters: the base URL and the key\n' > "$repo/src/other.sh"; git -C "$repo" add src/other.sh
grep -qx $'1\tsrc/other.sh' < <(cr count) && pass "a label with more text after it still counts" || fail "a label with more text after it still counts" "$(cr count)"
git -C "$repo" rm -q -f src/today.sh src/other.sh

# edit <sed script> <file>: in place. macOS's sed and GNU's take -i differently.
edit() { local new; new=$(sed "$1" "$2") && printf '%s\n' "$new" > "$2"; }

section "the ratchet"
expect 1 "check needs a baseline" cr check
expect 0 "baseline --init writes one" cr baseline --init
expect 1 "baseline --init won't overwrite it" cr baseline --init
expect 0 "check passes at the baseline" cr check
printf '# Retry three times.\n' >> "$repo/src/job.sh"
expect 1 "a new comment in a counted file fails" cr check
out=$(cr check 2>&1); grep -q 'src/job.sh: 3 comments, baseline 2' <<< "$out" && pass "and names the file and counts" || fail "and names the file and counts" "$out"
git -C "$repo" checkout -q src/job.sh
printf 'x = 1  # set x\n' > "$repo/src/new.py"; git -C "$repo" add src/new.py
expect 1 "a comment in a file the baseline doesn't name fails" cr check
git -C "$repo" rm -q -f src/new.py
edit '/Loop over the items/d' "$repo/src/app.py"
expect 0 "fewer comments pass" cr check
grep -q 'under their baseline' < <(cr check) && pass "and it says to lock that in" || fail "and it says to lock that in"
expect 0 "baseline lowers the count" cr baseline
grep -q '"src/app.py": 2' "$repo/.comment-baseline.json" && pass "to today's count" || fail "to today's count" "$(cat "$repo/.comment-baseline.json")"
git -C "$repo" checkout -q src/app.py
expect 0 "baseline never raises a count back" cr baseline
grep -q '"src/app.py": 2' "$repo/.comment-baseline.json" && pass "so the total only goes down" || fail "so the total only goes down"
expect 1 "and check then fails on the comment that came back" cr check
git -C "$repo" checkout -q .comment-baseline.json 2>/dev/null || true

section "excludes"
printf '{"files": {}, "exclude": ["web/*"]}\n' > "$repo/.comment-baseline.json"
edit '/Loop over the items/d' "$repo/src/app.py"
grep -q 'web/app.ts' < <(cr count) && fail "an exclude glob skips its files" || pass "an exclude glob skips its files"

section "diff"
git -C "$repo" checkout -q src/app.py
rm -f "$repo/.comment-baseline.json"
git -C "$repo" switch -q -c work
printf '\n# Now handle the empty case.\ndef empty():\n    return []  # nothing\n    # ruff: noqa: E501\n' >> "$repo/src/app.py"
commit work
out=$(cr diff main 2>&1)
grep -q 'src/app.py:16: # Now handle the empty case.' <<< "$out" && pass "names each added comment with its line" || fail "names each added comment with its line" "$out"
grep -q '# nothing' <<< "$out" && pass "includes a trailing Python comment" || fail "includes a trailing Python comment" "$out"
grep -q 'ruff: noqa' <<< "$out" && fail "leaves out directives" "$out" || pass "leaves out directives"
grep -q 'simplified for now' <<< "$out" && fail "leaves out comments that were already there" "$out" || pass "leaves out comments that were already there"
grep -q '^2 counted comment' <<< "$out" && pass "and counts them" || fail "and counts them" "$out"

section "a Python file that doesn't parse"
printf 'def broken(:\n    # still counted\n' > "$repo/src/broken.py"; commit broken
grep -qx $'1\tsrc/broken.py' < <(cr count) && pass "falls back to whole-line comments" || fail "falls back to whole-line comments" "$(cr count)"

section "diff: file names git quotes or tab-pads"
printf '# Add one for a space.\n' > "$repo/src/my file.py"
printf '# Add one for an accent.\n' > "$repo/src/café.py"
commit names
out=$(cr diff main 2>&1)
grep -qF 'src/my file.py:1: # Add one for a space.' <<< "$out" && pass "lists a comment added in a file whose name has a space" || fail "lists a comment added in a file whose name has a space" "$out"
grep -qF 'src/café.py:1: # Add one for an accent.' <<< "$out" && pass "lists a comment added in a file whose name has a non-ASCII character" || fail "lists a comment added in a file whose name has a non-ASCII character" "$out"

section "same: only comments changed"
git -C "$repo" switch -q main
git -C "$repo" switch -q -c audit
edit '/simplified for now/d; s/  # print it//' "$repo/src/app.py"
edit '/Run the job/d' "$repo/src/job.sh"
commit audit
expect 0 "deleting comments only passes" cr same main
printf 'echo extra\n' >> "$repo/src/job.sh"; commit code
expect 1 "a code change fails" cr same main
out=$(cr same main 2>&1); grep -q 'src/job.sh: its code changed' <<< "$out" && pass "and names the file" || fail "and names the file" "$out"

section "same: files the ratchet does not count"
git -C "$repo" switch -q main
for file in config.json src/App.swift src/tool; do
  git -C "$repo" switch -q main; git -C "$repo" switch -q -c "uncounted-${file//\//-}"
  printf 'changed\n' > "$repo/$file"; commit "$file"
  expect 1 "a change to $file fails" cr same main
  out=$(cr same main 2>&1); grep -q "$file: its code changed" <<< "$out" && pass "and names it" || fail "and names it" "$out"
done

section "same: JavaScript lines that start like a comment"
git -C "$repo" switch -q main; git -C "$repo" switch -q -c slashbase
printf 'class A {\n  *items() { return 1; }\n}\nconst t = a\n  * rate;\n/* a */ send();\n/** doc\n * body\n */\nrun();\nconst open = "/*";\nlet x = 1;\nconst tick = `//`;\nlet y = 1;\nconst q = "it'\''s"; // note\nlet z = 1;\nconst nest = `a ${`//`} b`;\n' > "$repo/web/gen.js"
commit slashbase
slash_case() {
  local label="$1" from="$2" to="$3" want="$4"
  git -C "$repo" switch -q slashbase; git -C "$repo" switch -q -c "slash-case"
  edit "s|$from|$to|" "$repo/web/gen.js"; commit slash-case
  expect "$want" "$label" cr same slashbase
  git -C "$repo" switch -q slashbase; git -C "$repo" branch -q -D slash-case
}
slash_case "a generator method line that changed fails" '\*items() {' '*other() {' 1
slash_case "a continuation line starting with * that changed fails" '  \* rate;' '  * rate2;' 1
slash_case "code after a one-line block comment that changed fails" '/\* a \*/ send();' '/* a */ drop();' 1
slash_case "a changed doc comment body still passes" ' \* body' ' * other body' 0
slash_case "code after a /* inside a double-quoted string that changed fails" 'let x = 1;' 'let x = 2;' 1
slash_case "code after a // inside a template string that changed fails" 'let y = 1;' 'let y = 2;' 1
slash_case "code after an apostrophe inside a string that changed fails" 'let z = 1;' 'let z = 2;' 1
slash_case "code after a // inside a nested template literal that changed fails" '} b`;' '} c`;' 1
slash_case "a changed comment after a string still passes" '// note' '// other note' 0

section "next and audited"
git -C "$repo" switch -q main
cr baseline --init >/dev/null 2>&1
out=$(cr next); [ "$(cut -f1 <<< "$out")" = "web" ] || [ "$(cut -f1 <<< "$out")" = "src" ] && pass "next names a folder with comments" || fail "next names a folder with comments" "$out"
first=$(cut -f1 <<< "$out")
cr audited "$first/" >/dev/null
grep -q "\"$first\"" "$repo/.comment-baseline.json" && pass "audited records it, without the slash" || fail "audited records it" "$(cat "$repo/.comment-baseline.json")"
second=$(cr next | cut -f1)
[ -n "$second" ] && [ "$second" != "$first" ] && pass "next skips an audited folder" || fail "next skips an audited folder" "$second"
cr audited "$second" >/dev/null
[ -z "$(cr next)" ] && pass "next prints nothing once every folder is audited" || fail "next prints nothing once every folder is audited" "$(cr next)"
cr baseline >/dev/null && grep -q '"audited"' "$repo/.comment-baseline.json" && pass "baseline keeps the audited list" || fail "baseline keeps the audited list"

section "usage"
expect 2 "no subcommand" cr
expect 1 "diff with no base" cr diff

summary
