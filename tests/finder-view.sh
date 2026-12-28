#!/usr/bin/env bash
# Finder's view settings: the merger writes the wanted values into a made-up
# Finder plist and leaves the rest alone, and the saved settings hold nothing
# tied to one Mac. Writes nothing to this Mac's Finder; the sidebar section
# only reads its Favorites.
#
#   bash tests/finder-view.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

merge=$REPO/home/.chezmoitemplates/defaults-merge.py
saved=$REPO/home/.chezmoitemplates/finder-view.plist
T=$(mktemp -d "${TMPDIR:-/tmp}/finder-view-test.XXXXXX")

python3 -I - "$T/now.plist" "$T/want.plist" <<'PY'
import plistlib, sys
now = {'FXRecentFolders': ['kept'], 'FXPreferredViewStyle': 'icnv',
       'StandardViewSettings': {'ListViewSettings': {'textSize': 13.0, 'scrollPositionX': -1.0},
                                'IconViewSettings': {'iconSize': 64.0}}}
want = {'FXPreferredViewStyle': 'clmv', 'ShowStatusBar': True,
        'StandardViewSettings': {'ListViewSettings': {'textSize': 11.0}}}
plistlib.dump(now, open(sys.argv[1], 'wb'))
plistlib.dump(want, open(sys.argv[2], 'wb'))
PY

section "defaults-merge.py"
python3 -I "$merge" "$(cat "$T/want.plist")" < "$T/now.plist" > "$T/after.plist"
python3 -I - "$T/after.plist" <<'PY' && pass "writes the wanted values, nested ones too" || fail "writes the wanted values, nested ones too"
import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb'))
sys.exit(not (d['FXPreferredViewStyle'] == 'clmv' and d['ShowStatusBar'] is True
              and d['StandardViewSettings']['ListViewSettings']['textSize'] == 11.0))
PY
python3 -I - "$T/after.plist" <<'PY' && pass "leaves every other key alone" || fail "leaves every other key alone"
import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb'))
s = d['StandardViewSettings']
sys.exit(not (d['FXRecentFolders'] == ['kept'] and s['ListViewSettings']['scrollPositionX'] == -1.0
              and s['IconViewSettings']['iconSize'] == 64.0))
PY
out=$(python3 -I "$merge" "$(cat "$T/want.plist")" < "$T/after.plist") && [ -z "$out" ] \
  && pass "writes nothing when Finder already has the values" || fail "writes nothing when Finder already has the values"

section "the saved settings"
grep -qE 'WindowBounds|scrollPosition' "$saved" \
  && fail "hold no window positions or scroll offsets" || pass "hold no window positions or scroll offsets"
# Set by its own line in the settings script; set here too, the two could disagree.
grep -q '<key>_FXSortFoldersFirst</key>' "$saved" \
  && fail "leave _FXSortFoldersFirst to its own line" || pass "leave _FXSortFoldersFirst to its own line"

# Lists and compares the real Favorites; set only ever runs against a stand-in.
if [ "$(uname)" = Darwin ]; then
  section "sidebar.py"
  sidebar=$REPO/home/.chezmoitemplates/sidebar.py
  if now=$(/usr/bin/python3 -I "$sidebar" list); then pass "lists the Favorites"; else fail "lists the Favorites"; fi
  # Folders only, with ~ expanded, as check takes them.
  folders=()
  while IFS= read -r f; do folders+=("$f"); done < <(grep -v '://' <<< "$now" | sed "s|^~|$HOME|")
  out=$(/usr/bin/python3 -I "$sidebar" check "${folders[@]}" /nonexistent-dotfiles-test)
  [ -z "$out" ] && pass "finds nothing to change when they match, skipping a folder that doesn't exist" \
    || fail "finds nothing to change when they match, skipping a folder that doesn't exist" "$out"
  out=$(/usr/bin/python3 -I "$sidebar" check "$T")
  # The helper resolves /var to /private/var, as Finder does.
  grep -qF -- "-> $(cd "$T" && pwd -P)" <<< "$out" && pass "says what would change when they don't" \
    || fail "says what would change when they don't" "$out"
  mkdir "$T/locked" && chmod 000 "$T/locked"
  out=$(/usr/bin/python3 -I -c 'import runpy, sys; m = runpy.run_path(sys.argv[1]); print(m["unreachable"](sys.argv[2:]))' \
    "$sidebar" "$T" "$T/locked" 2>&1)
  [ "$out" = "['$T/locked']" ] && pass "names a folder it can't read" || fail "names a folder it can't read" "$out"
  # set runs against a stand-in for the Favorites list, so even a guard that
  # regressed could not change this Mac's sidebar.
  set_calls() {
    /usr/bin/python3 -I - "$sidebar" "$@" <<'PYEOF' 2>&1 | tail -n 1
import sys
g = {"__name__": "sidebar_under_test"}
exec(compile(open(sys.argv[1]).read(), sys.argv[1], "exec"), g)
calls = []
class Fake:
    def items(self): return [(1, "/old", True)]
    def remove(self, item): calls.append("remove"); return True
    def add(self, path): calls.append("add"); return True
g["Favorites"] = Fake
print(g["main"](["set"] + sys.argv[2:]), calls)
PYEOF
  }
  out=$(set_calls "$T" "$T/locked")
  [ "$out" = "3 []" ] && pass "set changes nothing when it can't read a folder" \
    || fail "set changes nothing when it can't read a folder" "$out"
  chmod 700 "$T/locked"
  out=$(set_calls "$T" "$T/locked")
  [ "$out" = "0 ['remove', 'add', 'add']" ] && pass "and replaces the Favorites when it can read them all" \
    || fail "and replaces the Favorites when it can read them all" "$out"
fi

rm -rf "$T"
summary
