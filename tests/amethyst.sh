#!/usr/bin/env bash
# Amethyst's config and the macOS shortcuts it leans on: every key bound once,
# no built-in key left to come back, every layout it names exists, each
# Space's default is in its list, and the Switch to Desktop shortcuts match
# the Spaces it throws windows to. Then the apps pinned to Spaces, from a
# copy of the laptop's com.apple.spaces, and the fork's installer as each
# role renders it. Never reads or writes this Mac's settings.
#
#   bash tests/amethyst.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

config=$REPO/home/dot_amethyst.yml
layouts=$REPO/home/private_Library/private_Application\ Support/Amethyst/Layouts
hotkeys=$REPO/home/.chezmoitemplates/symbolic-hotkeys.plist
pins=$REPO/home/.chezmoitemplates/space-pins.py
installer=$REPO/home/.chezmoiscripts/run_after_25-amethyst.sh.tmpl
T=$(mktemp -d "${TMPDIR:-/tmp}/amethyst-test.XXXXXX")
trap 'rm -rf "$T"; cleanup_sandbox' EXIT

section "amethyst.yml"
# The commands Amethyst gives a key of its own (Amethyst/default.amethyst).
# Left out of the config, each would come back with the config's modifiers.
builtin="cycle-layout cycle-layout-backward select-tall-layout select-wide-layout
select-fullscreen-layout select-column-layout focus-screen-ccw focus-screen-cw
focus-screen-1 focus-screen-2 focus-screen-3 focus-screen-4 focus-screen-5
throw-screen-1 throw-screen-2 throw-screen-3 throw-screen-4 throw-screen-5
shrink-main expand-main increase-main decrease-main focus-ccw focus-cw focus-main
swap-screen-ccw swap-screen-cw swap-ccw swap-cw swap-main throw-space-1
throw-space-2 throw-space-3 throw-space-4 throw-space-5 throw-space-6
throw-space-7 throw-space-8 throw-space-9 throw-space-10 throw-space-left
throw-space-right toggle-float toggle-tiling display-current-layout
reevaluate-windows toggle-focus-follows-mouse relaunch-amethyst"

out=$(python3 -I - "$config" "$layouts" "$builtin" <<'PY'
import os, re, sys
from collections import Counter
# Top-level keys, each a scalar, a list, a mod/key pair, or a mapping of
# flow lists (space-layouts).
conf, cur = {}, None
for line in open(sys.argv[1]):
    line = line.split(' #')[0].rstrip()
    if not line or line.startswith('#'): continue
    m = re.match(r'^([a-z0-9-]+):\s*(.*)$', line)
    if m:
        cur = m.group(1); conf[cur] = m.group(2) or {}
        continue
    m = re.match(r'^\s+(mod|key):\s*(.+)$', line)
    if m and isinstance(conf[cur], dict):
        conf[cur][m.group(1)] = m.group(2).strip("'\""); continue
    m = re.match(r'^\s+([a-z0-9-]+):\s*\[(.*)\]$', line)
    if m and isinstance(conf[cur], dict):
        conf[cur][m.group(1)] = [v.strip() for v in m.group(2).split(',') if v.strip()]; continue
    m = re.match(r'^\s+-\s*(.+)$', line)
    if m:
        conf[cur] = (conf[cur] if isinstance(conf[cur], list) else []) + [m.group(1)]
bound = {k: v for k, v in conf.items() if isinstance(v, dict) and 'key' in v}
dupes = [f'{m}+{k}' for (m, k), n in Counter((v['mod'], v['key']) for v in bound.values()).items() if n > 1]
print('dupes=' + ' '.join(dupes))
print('leaks=' + ' '.join(c for c in sys.argv[3].split() if c not in conf))
builtin = {'tall', 'tall-right', 'wide', 'two-pane', 'two-pane-right', '3column-left', 'middle-wide',
           '3column-right', '4column-left', '4column-right', 'fullscreen', 'column', 'row', 'floating',
           'widescreen-tall', 'widescreen-tall-right', 'bsp'}
custom = {f[:-3] for f in os.listdir(sys.argv[2]) if f.endswith('.js')}
listed = conf.get('layouts', [])
print('unknown=' + ' '.join(l for l in listed if l not in builtin | custom))
print('selects=' + ' '.join(k[7:-7] for k in bound if k.startswith('select-') and k[7:-7] not in listed))
print('unselected=' + ' '.join(l for l in listed if f'select-{l}-layout' not in bound))
print('spaces=' + ' '.join(f"{k[12:]}:{v['key']}" for k, v in bound.items() if re.match(r'throw-space-\d+$', k)))
space = conf.get('space-layouts', {})
print('kinds=' + ' '.join(sorted(space)))
print('defaults=' + ' '.join(f'{kind}:{l}' for kind, ls in space.items() for l in ls if l not in listed))
print('counts=' + ' '.join(f'{kind}:{len(ls)}' for kind, ls in sorted(space.items())))
print('hud=' + ' '.join(f"{k}:{bound[k]['mod']}+{bound[k]['key']}" for k in ('display-current-layout', 'relaunch-amethyst') if k in bound))
PY
)
val() { sed -n "s/^$1=//p" <<< "$out"; }
[ -z "$(val dupes)" ] && pass "binds every key once" || fail "binds every key once" "$(val dupes)"
[ -z "$(val leaks)" ] && pass "leaves no built-in key to come back" || fail "leaves no built-in key to come back" "$(val leaks)"
[ -z "$(val unknown)" ] && pass "names only layouts that exist" || fail "names only layouts that exist" "$(val unknown)"
[ -z "$(val selects)" ] && pass "has a key only for layouts in its list" || fail "has a key only for layouts in its list" "$(val selects)"
[ -z "$(val unselected)" ] && pass "has a key for every layout in its list" || fail "has a key for every layout in its list" "$(val unselected)"
[ "$(val kinds)" = "built-in external" ] && pass "has Space defaults for the built-in display and any external one" \
  || fail "has Space defaults for the built-in display and any external one" "$(val kinds)"
[ -z "$(val defaults)" ] && pass "gives each Space a default from its list" || fail "gives each Space a default from its list" "$(val defaults)"
[ "$(val counts)" = "built-in:5 external:5" ] && pass "has a default for each of the five Spaces" \
  || fail "has a default for each of the five Spaces" "$(val counts)"
[ "$(val hud)" = "display-current-layout:mod1+i relaunch-amethyst:mod1+/" ] \
  && pass "shows the layout on ⌥⌃I and restarts on ⌥⌃/" || fail "shows the layout on ⌥⌃I and restarts on ⌥⌃/" "$(val hud)"

section "the layouts"
# Nothing reads Amethyst's log any more, and a custom layout that places no
# window ({}) sent stock Amethyst's windows to the screen's corner: Floating
# is Amethyst's own.
logs=$(grep -l 'console\.log' "$layouts"/*.js 2>/dev/null | xargs -n1 basename 2>/dev/null)
[ -z "$logs" ] && pass "no layout writes to Amethyst's log" || fail "no layout writes to Amethyst's log" "$logs"
[ ! -e "$layouts/float.js" ] && pass "has no custom float layout" || fail "has no custom float layout"

section "the Switch to Desktop shortcuts"
# Desktop n is symbolic hot key 117 + n.
desktops=$(python3 -I - "$hotkeys" <<'PY'
import plistlib, sys
hk = plistlib.load(open(sys.argv[1], 'rb'))['AppleSymbolicHotKeys']
print(' '.join(str(int(k) - 117) for k, v in sorted(hk.items(), key=lambda kv: int(kv[0]))
               if 118 <= int(k) <= 133 and v['enabled']))
print('off' if hk.get('61', {}).get('enabled') is False else 'on')
PY
)
want=$(val spaces | tr ' ' '\n' | cut -d: -f1 | sort -n | xargs)
[ "$(head -1 <<< "$desktops")" = "$want" ] && pass "turn on a shortcut for each Space Amethyst throws to" \
  || fail "turn on a shortcut for each Space Amethyst throws to" "on: $(head -1 <<< "$desktops"); throws to: $want"
[ "$(tail -1 <<< "$desktops")" = off ] && pass "turn off ⌃⌥Space for input sources" || fail "turn off ⌃⌥Space for input sources"

section "the apps pinned to Spaces"
# The laptop's com.apple.spaces before this change: Messages, Beeper,
# Mimestream and Slack pinned to a desktop that no longer exists.
fixture=$REPO/tests/fixtures/spaces-before.plist
s2=96429144-27F1-4E35-BE65-7B716C835451 s3=F6F44D6A-C625-F5A8-AF6F-4B20D8B12D98 s4=386A9315-7424-2518-29FF-5A5781D69DB0
want="com.apple.mobilesms=$s2
com.automattic.beeper.desktop=$s2
com.flexibits.fantastical2.mac=$s4
com.mimestream.mimestream=$s2
com.mitchellh.ghostty=$s3
com.t3tools.t3code=$s3
com.tinyspeck.slackmacgap=$s2
com.todoist.mac.todoist=$s4
company.thebrowser.dia=
md.obsidian=$s4"
got=$(python3 -I "$pins" < "$fixture")
[ "$got" = "$want" ] && pass "pins each app to its Space's desktop as it is now, Space 1 as \"\"" \
  || fail "pins each app to its Space's desktop as it is now, Space 1 as \"\"" "$got"

# edit <in> <out> <python>: the plist in, as d, changed, and written out.
edit() { python3 -I -c "import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb'))
mons = d['SpacesDisplayConfiguration']['Management Data']['Monitors']
$3
plistlib.dump(d, open(sys.argv[2], 'wb'))" "$1" "$2"; }

edit "$fixture" "$T/pinned.plist" "d['app-bindings'] = dict(l.split('=', 1) for l in sys.stdin.read().splitlines())" <<< "$got"
out=$(python3 -I "$pins" < "$T/pinned.plist" 2>&1) && [ -z "$out" ] && pass "prints nothing once they're pinned" || fail "prints nothing once they're pinned" "$out"

edit "$T/pinned.plist" "$T/other.plist" "d['app-bindings']['com.example.mine'] = '$s3'; d['app-bindings']['md.obsidian'] = '$s2'"
out=$(python3 -I "$pins" < "$T/other.plist")
grep -qx "com.example.mine=$s3" <<< "$out" && grep -qx "md.obsidian=$s4" <<< "$out" \
  && pass "puts a moved app back and keeps a pin of its own" || fail "puts a moved app back and keeps a pin of its own" "$out"

edit "$fixture" "$T/second.plist" "mons.insert(0, {'Display Identifier': 'ABCD', 'Spaces': [{'type': 0, 'uuid': 'X%d' % i} for i in range(5)]})"
out=$(python3 -I "$pins" < "$T/second.plist")
[ "$out" = "$want" ] && pass "reads the main display's Spaces, not the first listed" \
  || fail "reads the main display's Spaces, not the first listed" "$out"

edit "$fixture" "$T/nomain.plist" "mons[0]['Display Identifier'] = 'ABCD'; mons.reverse()"
out=$(python3 -I "$pins" < "$T/nomain.plist")
[ "$out" = "$want" ] && pass "falls back to the display that has Spaces when none is Main" \
  || fail "falls back to the display that has Spaces when none is Main" "$out"

# A fullscreen app's Space (type 4) isn't a desktop and doesn't count.
edit "$fixture" "$T/three.plist" "sp = mons[0]['Spaces']; mons[0]['Spaces'] = sp[:3] + [{'type': 4, 'uuid': 'FS'}]"
out=$(python3 -I "$pins" < "$T/three.plist" 2>&1); code=$?
[ "$code" -ne 0 ] && grep -q '3 ' <<< "$out" && ! grep -q '=FS' <<< "$out" \
  && pass "refuses with fewer than four desktops, and says how many" || fail "refuses with fewer than four desktops, and says how many" "exit $code: $out"

grep -q 'space-pins.py' "$REPO/home/.chezmoiscripts/run_after_30-macos-settings.sh.tmpl" \
  && pass "the settings script writes them" || fail "the settings script writes them"

section "the fork's installer"
if [ "$(uname)" = Darwin ]; then
  sha=$(printf 'a%.0s' $(seq 64))
  real='{"pins":{"amethyst":{"repo":"ctejada10/Amethyst","tag":"v0.25.0-ct.1","sha256":"'$sha'"}}}'
  sandbox laptop >/dev/null 2>&1
  placeholder=$(cz execute-template < "$installer" 2>&1)
  pinned=$(cz --override-data "$real" execute-template < "$installer" 2>&1)
  cleanup_sandbox
  grep -q "no release" <<< "$placeholder" && ! grep -q 'curl' <<< "$placeholder" \
    && pass "with the release still a placeholder, says so and downloads nothing" \
    || fail "with the release still a placeholder, says so and downloads nothing" "$placeholder"
  grep -qF 'https://github.com/ctejada10/Amethyst/releases/download/v0.25.0-ct.1/Amethyst.zip' <<< "$pinned" \
    && grep -qF "tag='v0.25.0-ct.1'" <<< "$pinned" && grep -qF "$sha" <<< "$pinned" \
    && grep -qF ':AmethystForkTag' <<< "$pinned" \
    && pass "with a release, downloads it and checks its sha256 and fork tag" \
    || fail "with a release, downloads it and checks its sha256 and fork tag" "$pinned"
  printf '%s\n' "$pinned" > "$T/installer.sh"
  out=$(bash -n "$T/installer.sh" 2>&1) && pass "renders a script bash can parse" || fail "renders a script bash can parse" "$out"
  for role in agent-mini ci; do
    sandbox "$role" >/dev/null 2>&1
    rendered=$(cz --override-data "$real" execute-template < "$installer" 2>&1)
    cleanup_sandbox
    [ -z "$(tr -d '[:space:]' <<< "$rendered")" ] && pass "renders nothing as $role" || fail "renders nothing as $role" "$rendered"
  done
else
  echo "  skip  the installer renders only on macOS"
fi

summary
