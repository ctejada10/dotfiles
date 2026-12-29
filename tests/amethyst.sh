#!/usr/bin/env bash
# Amethyst's config and the macOS shortcuts it leans on: every key bound once,
# no built-in key left to come back, every layout it names exists, each
# Space's default is in its list, and the Switch to Desktop shortcuts match
# the Spaces it throws windows to. Then the apps pinned to Spaces, from a
# copy of the laptop's com.apple.spaces, and the fork's installer, run on a
# throwaway laptop with stand-ins for every tool that would change this Mac.
# Never reads or writes this Mac's settings.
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

out=$(python3 -I - "$config" "$layouts" "$builtin" "$pins" <<'PY'
import ast, os, re, sys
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
# Each Space's main app has to live there: space-pins.py pins it to that number.
pinned = next(ast.literal_eval(n.value) for n in ast.parse(open(sys.argv[4]).read()).body
              if isinstance(n, ast.Assign) and getattr(n.targets[0], 'id', '') == 'PINS')
mains = conf.get('space-main-windows', [])
print('first=' + ''.join(mains[:1]))
print('mains=' + str(len(mains)) + ' of ' + str(max(pinned)))
print('unpinned=' + ' '.join(f'{i}:{a}' for i, a in enumerate(mains, 1) if a.lower() not in pinned.get(i, [])))
print('hud=' + ' '.join(f"{k}:{bound[k]['mod']}+{bound[k]['key']}" for k in ('display-current-layout', 'relaunch-amethyst') if k in bound))
PY
) || fail "the rules ran" "python exited $?"
val() { sed -n "s/^$1=//p" <<< "$out"; }
[ -z "$(val dupes)" ] && pass "binds every key once" || fail "binds every key once" "$(val dupes)"
m=$(val mains); [ "${m% of *}" = "${m#* of }" ] && [ -z "$(val unpinned)" ] \
  && pass "names a main app for each Space it pins there" || fail "names a main app for each Space it pins there" "mains: $(val mains), not pinned: $(val unpinned)"
[ "$(val first)" = com.apple.Safari ] && pass "gives Safari Space 1's main pane, not Zen, which is pinned there too" \
  || fail "gives Safari Space 1's main pane, not Zen, which is pinned there too" "$(val first)"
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

# Center's frame, from the script itself, on a 2560-point external display
# and the laptop's 1512-point screen: capped and centred on the wide one,
# 90% of the narrow one, full height on both.
if command -v node >/dev/null 2>&1; then
  frames=$(node -e '
    eval(require("fs").readFileSync(process.argv[1], "utf8") + ";globalThis.layout = layout;");
    for (const width of [2560, 1512]) {
      const f = layout().getFrameAssignments([{ id: "w" }], { x: 0, y: 25, width, height: 1415 }).w;
      console.log(`${width}: ${f.x} ${f.y} ${f.width} ${f.height}`);
    }' "$layouts/center.js" 2>&1)
  expected=$'2560: 389 25 1782 1415\n1512: 76 25 1361 1415'
  [ "$frames" = "$expected" ] && pass "center caps a window's width for reading and centres it" \
    || fail "center caps a window's width for reading and centres it" "$frames"
else
  echo "  skip  center's frames need node"
fi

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
want="app.zen-browser.zen=
com.apple.mobilesms=$s2
com.apple.safari=
com.automattic.beeper.desktop=$s2
com.flexibits.fantastical2.mac=$s4
com.mimestream.mimestream=$s2
com.mitchellh.ghostty=$s3
com.t3tools.t3code=$s3
com.tinyspeck.slackmacgap=$s2
com.todoist.mac.todoist=$s4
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

edit "$T/pinned.plist" "$T/chrome.plist" "d['app-bindings']['com.google.chrome'] = ''; d['app-bindings']['com.kagi.kagimacos'] = ''"
out=$(python3 -I "$pins" < "$T/chrome.plist")
[ -n "$out" ] && ! grep -qE '^(com.google.chrome|com.kagi.kagimacos)=' <<< "$out" \
  && pass "takes out Chrome's and Orion's pins, which are no longer used" || fail "takes out Chrome's and Orion's pins, which are no longer used" "$out"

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

# A Main display with no Spaces listed is still the one read: it never falls
# back to another display's desktops.
edit "$fixture" "$T/mainempty.plist" "mons[0]['Spaces'] = []; mons.reverse(); mons[0]['Spaces'] = [{'type': 0, 'uuid': 'X%d' % i} for i in range(5)]"
out=$(python3 -I "$pins" < "$T/mainempty.plist" 2>&1); code=$?
[ "$code" -ne 0 ] && grep -q ' 0 ' <<< "$out" && ! grep -q '=' <<< "$out" \
  && pass "reads Main even when it lists no desktops" || fail "reads Main even when it lists no desktops" "exit $code: $out"

# The settings script counts the Spaces it adds with the same code, so the
# count and the pins read the same display.
edit "$fixture" "$T/mainfew.plist" "mons[0]['Spaces'] = mons[0]['Spaces'][:3]; mons.insert(0, {'Display Identifier': 'ABCD', 'Spaces': [{'type': 0, 'uuid': 'X%d' % i} for i in range(5)]})"
c5=$(python3 -I "$pins" count < "$fixture" 2>&1) c3=$(python3 -I "$pins" count < "$T/mainfew.plist" 2>&1)
[ "$c5" = 5 ] && [ "$c3" = 3 ] && pass "counts the main display's desktops" || fail "counts the main display's desktops" "fixture: $c5; main with 3: $c3"
settings=$REPO/home/.chezmoiscripts/run_after_30-macos-settings.sh.tmpl
grep -q '"$pins_py" count' "$settings" && ! grep -q 'Monitors' "$settings" \
  && pass "the settings script counts Spaces with them" || fail "the settings script counts Spaces with them"

# Malformed input stops it with one line, before any pin is printed.
malformed() { # <what> <python edit of d and mons>
  edit "$fixture" "$T/bad.plist" "$2"
  out=$(python3 -I "$pins" < "$T/bad.plist" 2>&1); code=$?
  [ "$code" -ne 0 ] && [ "$(wc -l <<< "$out" | tr -d ' ')" = 1 ] && grep -q 'malformed' <<< "$out" && ! grep -q '=' <<< "$out" \
    && pass "refuses $1" || fail "refuses $1" "exit $code: $out"
}
malformed "a desktop with no UUID" "del mons[0]['Spaces'][1]['uuid']"
malformed "a desktop whose UUID isn't one" "mons[0]['Spaces'][2]['uuid'] = 'not-a-uuid'"
malformed "a desktop past the first whose UUID is empty" "mons[0]['Spaces'][1]['uuid'] = ''"
malformed "a UUID that isn't a string" "mons[0]['Spaces'][3]['uuid'] = 7"
malformed "a pin whose app has an =" "d['app-bindings']['com.example=x'] = ''"
malformed "a pin with a newline" "d['app-bindings']['com.example.mine'] = 'a\nb'"
malformed "a pin that isn't a string" "d['app-bindings']['com.example.mine'] = 3"
malformed "app-bindings that aren't a dictionary" "d['app-bindings'] = ['x']"
malformed "Monitors that aren't a list" "d['SpacesDisplayConfiguration']['Management Data']['Monitors'] = 'x'"
out=$(printf 'not a plist' | python3 -I "$pins" 2>&1); code=$?
[ "$code" -ne 0 ] && [ "$(wc -l <<< "$out" | tr -d ' ')" = 1 ] && grep -q 'malformed' <<< "$out" \
  && pass "refuses input that isn't a plist" || fail "refuses input that isn't a plist" "exit $code: $out"

grep -q 'space-pins.py' "$settings" && pass "the settings script writes them" || fail "the settings script writes them"
# With separate Spaces, a clamshell undock hands the desktops to the other
# screen and macOS drops some pinned windows on Desktop 1.
grep -qx 'defaults_set com.apple.spaces spans-displays bool true' "$settings" \
  && pass "the settings script shares Spaces across displays" || fail "the settings script shares Spaces across displays"

section "the fork's installer"
# Run against a throwaway laptop: the app path, the home folder, Homebrew's
# prefix and TMPDIR all point into $T, and curl, brew, launchctl, pgrep,
# pkill, osascript, open, codesign, mv and sleep are stand-ins on PATH that
# keep their state in files. Nothing reaches /Applications or this Mac's
# services.
if [ "$(uname)" = Darwin ]; then
  ftag=v0.25.0-ct.1
  # mkapp <dir> <AmethystForkTag, or "" for stock> [bad]: codesign's
  # stand-in rejects an app that holds Contents/bad-signature.
  mkapp() {
    mkdir -p "$1/Contents"
    python3 -I -c 'import plistlib, sys
d = {"CFBundleIdentifier": "com.amethyst.Amethyst"}
if sys.argv[2]: d["AmethystForkTag"] = sys.argv[2]
plistlib.dump(d, open(sys.argv[1] + "/Contents/Info.plist", "wb"))' "$1" "$2"
    [ "${3:-}" = bad ] && touch "$1/Contents/bad-signature"
    return 0
  }
  Z=$T/zips; mkdir -p "$Z/good" "$Z/badsig" "$Z/link"
  mkapp "$Z/good/Amethyst.app" "$ftag" && ditto -c -k --keepParent "$Z/good/Amethyst.app" "$Z/good.zip"
  mkapp "$Z/badsig/Amethyst.app" "$ftag" bad && ditto -c -k --keepParent "$Z/badsig/Amethyst.app" "$Z/badsig.zip"
  mkapp "$Z/link/real.app" "$ftag" && ln -s "$Z/link/real.app" "$Z/link/Amethyst.app" \
    && (cd "$Z/link" && zip -qy ../link.zip Amethyst.app)
  sha_of() { shasum -a 256 "$1" | awk '{print $1}'; }

  sandbox laptop >/dev/null 2>&1
  render() { # <out> [sha256]: the installer with no release pinned, or this one
    # The pins are given here, not read from pins.yaml, which names a real release.
    local tag=$ftag sha=${2:-PLACEHOLDER}
    [ -n "${2:-}" ] || tag=PLACEHOLDER
    cz --override-data '{"pins":{"amethyst":{"repo":"ctejada10/Amethyst","tag":"'$tag'","sha256":"'$sha'"}}}' \
      execute-template < "$installer" > "$1" 2>&1
  }
  render "$T/placeholder.sh"
  render "$T/good.sh" "$(sha_of "$Z/good.zip")"
  render "$T/wronghash.sh" "$(printf 'a%.0s' $(seq 64))"
  render "$T/badsig.sh" "$(sha_of "$Z/badsig.zip")"
  render "$T/link.sh" "$(sha_of "$Z/link.zip")"
  cleanup_sandbox
  out=$(bash -n "$T/good.sh" 2>&1) && pass "renders a script bash can parse" || fail "renders a script bash can parse" "$out"
  # The runs below are safe only when every rendered script takes its app
  # path from DOTFILES_AMETHYST_APP and names /Applications nowhere else.
  safe=1
  for f in "$T"/placeholder.sh "$T"/good.sh "$T"/wronghash.sh "$T"/badsig.sh "$T"/link.sh; do
    grep -q '^app=${DOTFILES_AMETHYST_APP:-/Applications/Amethyst.app}$' "$f" \
      && [ "$(grep -v '^ *#' "$f" | grep -c '/Applications')" = 1 ] || safe=0
  done
fi
if [ "$(uname)" = Darwin ] && [ "$safe" = 0 ]; then
  fail "takes its app path from DOTFILES_AMETHYST_APP, so the runs can't reach /Applications" "not run"
elif [ "$(uname)" = Darwin ]; then
  pass "takes its app path from DOTFILES_AMETHYST_APP, so the runs can't reach /Applications"

  mkdir -p "$T/bin"
  stub() { printf '#!/bin/bash\n%s\n' "$2" > "$T/bin/$1"; chmod +x "$T/bin/$1"; }
  stub curl 'echo "curl $*" >> "$LOG"; while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
[ -n "${FAKE_ZIP:-}" ] && cp "$FAKE_ZIP" "$out"'
  # Like Homebrew, uninstalling a cask deletes its app, wherever it came from.
  stub brew 'echo "brew $*" >> "$LOG"; [ -n "${BREW_FAILS:-}" ] && exit 1
[ "$1 $2" = "uninstall --cask" ] || exit 0
name=${*: -1}
[ "$name" = amethyst ] && rm -rf "$DOTFILES_AMETHYST_APP"
rm -rf "$HOMEBREW_PREFIX/Caskroom/$name"'
  stub launchctl 'echo "launchctl $*" >> "$LOG"
case $1 in
  print) case $2 in gui/*/*) [ -e "$STATE/loaded.${2##*/}" ] ;; *) [ -e "$STATE/gui" ] ;; esac ;;
  bootout) [ -n "${BOOTOUT_FAILS:-}" ] && exit 5
    [ -n "${BOOTOUT_FAILS_FOR:-}" ] && [ "${2##*/}" = "$BOOTOUT_FAILS_FOR" ] && exit 5
    rm -f "$STATE/loaded.${2##*/}"
    [ "${2##*/}" = com.carlosetejada.amethyst ] && [ -z "${STUCK:-}" ] && rm -f "$STATE/running"
    exit 0 ;;
  bootstrap) touch "$STATE/loaded.$(basename "$3" .plist)" ;;
esac'
  stub pgrep '[ -e "$STATE/running" ]'
  stub pkill 'echo "pkill $*" >> "$LOG"; [ "${*: -1}" = Amethyst ] && [ -z "${STUCK:-}" ] && rm -f "$STATE/running"; exit 0'
  stub osascript 'echo "osascript $*" >> "$LOG"
case "$*" in
  *" to quit"*) [ -z "${STUCK:-}" ] && rm -f "$STATE/running" ;;
  *"get the path of every login item"*) cat "$STATE/login-items" 2>/dev/null ;;
  *"make login item"*) [ -n "${LOGIN_FAILS:-}" ] && exit 1; echo "$DOTFILES_AMETHYST_APP" >> "$STATE/login-items" ;;
esac
exit 0'
  stub open 'echo "open $*" >> "$LOG"; touch "$STATE/running"'
  stub codesign 'echo "codesign $*" >> "$LOG"; app=${*: -1}; [ -d "$app" ] && [ ! -e "$app/Contents/bad-signature" ]'
  stub mv 'if [ -n "${MV_FAILS_FROM:-}" ]; then case $1 in *"$MV_FAILS_FROM") exit 1 ;; esac; fi; exec /bin/mv "$@"'
  stub sleep 'exit 0'

  retired=(.hammerspoon/init.lua "Library/Application Support/Amethyst/Layouts/float.js"
    Library/LaunchAgents/com.carlosetejada.amethyst.plist Library/LaunchAgents/com.carlosetejada.layout-hud.plist
    .local/bin/layout-hud Library/Logs/amethyst.log Library/Logs/layout-hud.stderr.log)
  n=0
  # A laptop on the old setup: stock Amethyst from Homebrew, running from its
  # LaunchAgent, with Hammerspoon, the layout HUD and their files.
  old_laptop() {
    n=$((n + 1)); S=$T/laptop$n; A=$S/apps/Amethyst.app
    mkdir -p "$S/home" "$S/tmp" "$S/state" "$S/brew/Caskroom/amethyst" "$S/brew/Caskroom/hammerspoon"
    mkapp "$A" "" && touch "$A/Contents/stock"
    touch "$S/state/running" "$S/state/gui" "$S/state/loaded.com.carlosetejada.amethyst" "$S/state/loaded.com.carlosetejada.layout-hud"
    for f in "${retired[@]}"; do mkdir -p "$S/home/$(dirname "$f")" && touch "$S/home/$f"; done
    : > "$S/log"
  }
  run() { # <script> [VAR=value ...]
    local script=$1; shift
    out=$(env -i HOME="$S/home" TMPDIR="$S/tmp" PATH="$T/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
      HOMEBREW_PREFIX="$S/brew" DOTFILES_AMETHYST_APP="$A" STATE="$S/state" LOG="$S/log" "$@" bash "$script" 2>&1)
    code=$?
  }
  stock() { [ -e "$A/Contents/stock" ] && [ ! -L "$A" ]; }
  fork() { [ "$(/usr/libexec/PlistBuddy -c 'Print :AmethystForkTag' "$A/Contents/Info.plist" 2>/dev/null)" = "$ftag" ] && [ ! -L "$A" ]; }
  # The old setup as it was, and the stock app running: nothing was torn down.
  kept() {
    local f
    stock && [ -e "$S/state/running" ] && [ -d "$S/brew/Caskroom/hammerspoon" ] \
      && [ -e "$S/state/loaded.com.carlosetejada.layout-hud" ] && [ ! -e "$S/state/login-items" ] || return 1
    for f in "${retired[@]}"; do [ -e "$S/home/$f" ] || return 1; done
  }
  gone() { local f; for f in "${retired[@]}"; do [ ! -e "$S/home/$f" ] || return 1; done; [ ! -e "$S/home/.hammerspoon" ]; }
  why() { printf 'exit %s\n%s\n--- calls\n%s\n--- state\n%s' "$code" "$out" "$(cat "$S/log")" "$(ls "$S/state" "$S/brew/Caskroom" "$A/Contents" 2>&1)"; }

  old_laptop; run "$T/placeholder.sh" FAKE_ZIP="$Z/good.zip"
  [ "$code" = 0 ] && grep -q 'no release' <<< "$out" && ! grep -q '^curl' "$S/log" && kept \
    && pass "with no release pinned, downloads nothing and leaves the old setup alone" \
    || fail "with no release pinned, downloads nothing and leaves the old setup alone" "$(why)"

  old_laptop; run "$T/wronghash.sh" FAKE_ZIP="$Z/good.zip"
  [ "$code" != 0 ] && grep -q 'sha256' <<< "$out" && kept && [ -d "$S/brew/Caskroom/amethyst" ] && ! grep -q '^brew uninstall' "$S/log" \
    && pass "a zip with the wrong sha256 installs nothing, changes nothing and fails" \
    || fail "a zip with the wrong sha256 installs nothing, changes nothing and fails" "$(why)"

  old_laptop; run "$T/link.sh" FAKE_ZIP="$Z/link.zip"
  [ "$code" != 0 ] && kept && [ -d "$S/brew/Caskroom/amethyst" ] \
    && pass "refuses a zip whose Amethyst.app is a symlink" || fail "refuses a zip whose Amethyst.app is a symlink" "$(why)"

  old_laptop; run "$T/badsig.sh" FAKE_ZIP="$Z/badsig.zip"
  [ "$code" != 0 ] && kept && [ -d "$S/brew/Caskroom/amethyst" ] && grep -q '^codesign --verify --strict' "$S/log" \
    && pass "refuses an app whose signature doesn't verify" || fail "refuses an app whose signature doesn't verify" "$(why)"

  old_laptop; run "$T/good.sh" FAKE_ZIP="$Z/good.zip" BOOTOUT_FAILS=1
  [ "$code" != 0 ] && kept && [ -d "$S/brew/Caskroom/amethyst" ] && ! grep -q '^brew uninstall' "$S/log" \
    && pass "gives up, changing nothing, when the old LaunchAgent won't stop" \
    || fail "gives up, changing nothing, when the old LaunchAgent won't stop" "$(why)"

  old_laptop; run "$T/good.sh" FAKE_ZIP="$Z/good.zip" STUCK=1
  [ "$code" != 0 ] && stock && [ -d "$S/brew/Caskroom/amethyst" ] && ! grep -q '^brew uninstall' "$S/log" \
    && [ -e "$S/home/.hammerspoon/init.lua" ] \
    && pass "gives up, leaving the app alone, when Amethyst won't quit" \
    || fail "gives up, leaving the app alone, when Amethyst won't quit" "$(why)"

  old_laptop; run "$T/good.sh" FAKE_ZIP="$Z/good.zip" BREW_FAILS=1
  [ "$code" != 0 ] && fork && ! grep -q '^brew uninstall --cask --force amethyst' "$S/log" && [ ! -d "$S/brew/Caskroom/amethyst" ] \
    && [ -d "$S/brew/Caskroom/hammerspoon" ] \
    && pass "keeps the fork, never uninstalls the stock cask through brew, and fails when Hammerspoon won't uninstall" \
    || fail "keeps the fork, never uninstalls the stock cask through brew, and fails when Hammerspoon won't uninstall" "$(why)"

  old_laptop; run "$T/good.sh" FAKE_ZIP="$Z/good.zip" BOOTOUT_FAILS_FOR=com.carlosetejada.layout-hud
  [ "$code" != 0 ] && fork && [ -e "$S/home/Library/LaunchAgents/com.carlosetejada.layout-hud.plist" ] \
    && [ -e "$S/home/.local/bin/layout-hud" ] && [ -e "$S/home/Library/Logs/layout-hud.stderr.log" ] \
    && pass "fails, keeping its files, when an old LaunchAgent won't stop after the install" \
    || fail "fails, keeping its files, when an old LaunchAgent won't stop after the install" "$(why)"

  old_laptop; run "$T/good.sh" FAKE_ZIP="$Z/good.zip" LOGIN_FAILS=1
  [ "$code" != 0 ] && fork && pass "fails when the login item can't be made" || fail "fails when the login item can't be made" "$(why)"

  old_laptop; run "$T/good.sh" FAKE_ZIP="$Z/good.zip" MV_FAILS_FROM=/unzipped/Amethyst.app
  [ "$code" != 0 ] && stock && [ -e "$S/state/running" ] && [ -e "$S/home/.hammerspoon/init.lua" ] \
    && [ -d "$S/brew/Caskroom/hammerspoon" ] && [ ! -e "$S/state/login-items" ] \
    && [ -d "$S/brew/Caskroom/amethyst" ] && [ -e "$S/state/loaded.com.carlosetejada.amethyst" ] \
    && pass "puts the old app back and starts it when the fork can't be moved in" \
    || fail "puts the old app back and starts it when the fork can't be moved in" "$(why)"

  old_laptop; run "$T/good.sh" FAKE_ZIP="$Z/good.zip" MV_FAILS_FROM=/apps/Amethyst.app
  [ "$code" != 0 ] && stock && [ -e "$S/state/loaded.com.carlosetejada.amethyst" ] && [ -d "$S/brew/Caskroom/amethyst" ] \
    && pass "starts the old LaunchAgent again when the old app can't be moved aside" \
    || fail "starts the old LaunchAgent again when the old app can't be moved aside" "$(why)"

  old_laptop; run "$T/good.sh" FAKE_ZIP="$Z/good.zip" DOTFILES_CHECK=1
  [ "$code" = 0 ] && grep -q "would install Amethyst $ftag" <<< "$out" && ! grep -q '^curl' "$S/log" && kept \
    && [ -d "$S/brew/Caskroom/amethyst" ] && [ -e "$S/state/loaded.com.carlosetejada.amethyst" ] \
    && pass "with DOTFILES_CHECK=1, says what it would do and changes nothing" \
    || fail "with DOTFILES_CHECK=1, says what it would do and changes nothing" "$(why)"

  old_laptop; run "$T/good.sh" FAKE_ZIP="$Z/good.zip"
  [ "$code" = 0 ] && fork && [ ! -e "$A/Contents/stock" ] && [ -e "$S/state/running" ] \
    && pass "installs the fork in place of stock Amethyst and starts it" \
    || fail "installs the fork in place of stock Amethyst and starts it" "$(why)"
  grep -q '^curl .*--max-filesize' "$S/log" && pass "caps the download's size" || fail "caps the download's size" "$(grep '^curl' "$S/log")"
  [ ! -d "$S/brew/Caskroom/amethyst" ] && [ ! -d "$S/brew/Caskroom/hammerspoon" ] && gone \
    && [ ! -e "$S/state/loaded.com.carlosetejada.amethyst" ] && [ ! -e "$S/state/loaded.com.carlosetejada.layout-hud" ] \
    && pass "then ends the old setup: its agents, casks and files" || fail "then ends the old setup: its agents, casks and files" "$(why)"
  [ "$(cat "$S/state/login-items" 2>/dev/null)" = "$A" ] && pass "and starts the fork at login" || fail "and starts the fork at login" "$(why)"
  [ -z "$(ls -A "$S/tmp")" ] && pass "and leaves nothing in TMPDIR" || fail "and leaves nothing in TMPDIR" "$(ls -A "$S/tmp")"

  : > "$S/log"; run "$T/good.sh" FAKE_ZIP="$Z/good.zip"
  [ "$code" = 0 ] && fork && ! grep -q '^curl' "$S/log" && ! grep -q 'make login item' "$S/log" \
    && pass "run again, finds the fork installed and does nothing" || fail "run again, finds the fork installed and does nothing" "$(why)"

  touch "$A/Contents/bad-signature"; : > "$S/log"; run "$T/good.sh" FAKE_ZIP="$Z/good.zip"
  [ "$code" = 0 ] && fork && [ ! -e "$A/Contents/bad-signature" ] && grep -q '^curl' "$S/log" \
    && pass "reinstalls a fork whose signature no longer verifies" || fail "reinstalls a fork whose signature no longer verifies" "$(why)"

  for role in agent-mini ci; do
    sandbox "$role" >/dev/null 2>&1
    rendered=$(cz --override-data '{"pins":{"amethyst":{"repo":"ctejada10/Amethyst","tag":"'$ftag'","sha256":"'"$(sha_of "$Z/good.zip")"'"}}}' execute-template < "$installer" 2>&1)
    cleanup_sandbox
    [ -z "$(tr -d '[:space:]' <<< "$rendered")" ] && pass "renders nothing as $role" || fail "renders nothing as $role" "$rendered"
  done
else
  echo "  skip  the installer runs only on macOS"
fi

summary
