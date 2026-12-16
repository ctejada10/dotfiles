#!/usr/bin/env bash
# The Dock arranger: a made-up Dock in, the arranged one out, and nothing out
# once it's arranged. Never reads or writes this Mac's Dock.
#
#   bash tests/dock.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

dock=$REPO/home/.chezmoitemplates/dock.py
T=$(mktemp -d "${TMPDIR:-/tmp}/dock-test.XXXXXX")

# A Dock out of order, with apps outside the groups, a big spacer and an app
# found only by its path.
python3 -I - "$T/before.plist" <<'PY'
import plistlib, sys
def app(bundle, name):
    td = {'file-data': {'_CFURLString': f'file:///Applications/{name.replace(" ", "%20")}/', '_CFURLStringType': 15}}
    if bundle: td['bundle-identifier'] = bundle
    return {'tile-data': td, 'tile-type': 'file-tile'}
apps = [app('com.apple.Safari', 'Safari.app'), app('com.mitchellh.ghostty', 'Ghostty.app'),
        {'tile-data': {}, 'tile-type': 'spacer-tile'}, app('md.obsidian', 'Obsidian.app'),
        app('app.zen-browser.zen', 'Zen.app'), app('com.mimestream.Mimestream', 'Mimestream.app'),
        app(None, 'T3 Code (Beta).app'), app('com.tinyspeck.slackmacgap', 'Slack.app')]
plistlib.dump({'persistent-apps': apps, 'tilesize': 36}, open(sys.argv[1], 'wb'))
PY

order() {
  python3 -I -c 'import plistlib, sys
for a in plistlib.load(sys.stdin.buffer)["persistent-apps"]:
    td = a["tile-data"]
    print(td.get("bundle-identifier") or td.get("file-data", {}).get("_CFURLString") or a["tile-type"])'
}

section "dock.py"
mkdir -p "$T/none"
python3 -I "$dock" "$T/none" < "$T/before.plist" > "$T/after.plist"
want="app.zen-browser.zen
small-spacer-tile
com.mimestream.Mimestream
com.tinyspeck.slackmacgap
small-spacer-tile
file:///Applications/T3%20Code%20(Beta).app/
com.mitchellh.ghostty
small-spacer-tile
md.obsidian"
got=$(order < "$T/after.plist")
[ "$got" = "$want" ] && pass "puts the groups in order, split by small spacers, and drops the rest" \
  || fail "puts the groups in order, split by small spacers, and drops the rest" "$got"
python3 -I -c 'import plistlib, sys; sys.exit(plistlib.load(sys.stdin.buffer).get("tilesize") != 36)' < "$T/after.plist" \
  && pass "keeps the Dock's other settings" || fail "keeps the Dock's other settings"

# The Dock gives each spacer a GUID once it has loaded them, which mustn't
# count as out of order.
python3 -I - "$T/after.plist" <<'PY'
import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb'))
for i, a in enumerate(d['persistent-apps']): a['GUID'] = i
plistlib.dump(d, open(sys.argv[1], 'wb'))
PY
out=$(python3 -I "$dock" "$T/none" < "$T/after.plist") && [ -z "$out" ] \
  && pass "writes nothing for a Dock already arranged" || fail "writes nothing for a Dock already arranged"

# A Dock from before Zen: Chrome, which is no longer listed, comes out, and
# Orion, installed but not in the Dock, takes its place. Other listed apps
# that are installed but were taken out of the Dock stay out.
mkdir -p "$T/apps/Orion.app" "$T/apps/Messages.app" "$T/apps/Obsidian.app"
python3 -I - "$T/chrome.plist" <<'PY'
import plistlib, sys
def app(bundle, name):
    return {'tile-data': {'bundle-identifier': bundle, 'file-data': {'_CFURLString': f'file:///Applications/{name}/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}
plistlib.dump({'persistent-apps': [app('com.google.Chrome', 'Google Chrome.app'), app('com.tinyspeck.slackmacgap', 'Slack.app')]}, open(sys.argv[1], 'wb'))
PY
python3 -I "$dock" "$T/apps" < "$T/chrome.plist" > "$T/orion.plist"
got=$(order < "$T/orion.plist" 2>&1)
want="com.kagi.kagimacOS
small-spacer-tile
com.tinyspeck.slackmacgap"
[ "$got" = "$want" ] && pass "puts Orion where Chrome was, and nothing else taken out" \
  || fail "puts Orion where Chrome was, and nothing else taken out" "$got"
python3 -I "$dock" "$T/none" < "$T/chrome.plist" > "$T/noorion.plist"
out=$(order < "$T/noorion.plist" 2>&1)
want_keep="com.google.Chrome
small-spacer-tile
com.tinyspeck.slackmacgap"
[ "$out" = "$want_keep" ] && pass "keeps Chrome until Orion is installed, so a later run can swap it" \
  || fail "keeps Chrome until Orion is installed, so a later run can swap it" "$out"

# A Chrome tile known only by its path, with no bundle ID.
python3 -I - "$T/chrome-url.plist" <<'PY'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'file-data': {'_CFURLString': 'file:///Applications/Google%20Chrome.app/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY
python3 -I "$dock" "$T/apps" < "$T/chrome-url.plist" > "$T/chrome-url-out.plist"
out=$(order < "$T/chrome-url-out.plist" 2>&1)
[ "$out" = "com.kagi.kagimacOS" ] && pass "swaps a Chrome tile known only by its path" || fail "swaps a Chrome tile known only by its path" "$out"

# A Dock that never had Chrome: Orion takes Dia's place too.
python3 -I - "$T/dia.plist" <<'PY2'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'bundle-identifier': 'company.thebrowser.dia', 'file-data': {'_CFURLString': 'file:///Applications/Dia.app/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY2
python3 -I "$dock" "$T/apps" < "$T/dia.plist" > "$T/dia-out.plist"
out=$(order < "$T/dia-out.plist" 2>&1)
[ "$out" = "com.kagi.kagimacOS" ] && pass "puts Orion where Dia was, on a Dock that never had Chrome" || fail "puts Orion where Dia was, on a Dock that never had Chrome" "$out"

# A Dock with no browser at all, as an older dock.py left it after taking
# out a Orion tile it didn't list: Orion goes back in once it's installed.
python3 -I - "$T/nobrowser.plist" <<'PY2'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'bundle-identifier': 'com.tinyspeck.slackmacgap', 'file-data': {'_CFURLString': 'file:///Applications/Slack.app/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY2
python3 -I "$dock" "$T/apps" < "$T/nobrowser.plist" > "$T/nobrowser-out.plist"
out=$(order < "$T/nobrowser-out.plist" 2>&1)
want="com.kagi.kagimacOS
small-spacer-tile
com.tinyspeck.slackmacgap"
[ "$out" = "$want" ] && pass "puts Orion in a Dock with no browser, once it's installed" || fail "puts Orion in a Dock with no browser, once it's installed" "$out"
out=$(python3 -I "$dock" "$T/none" < "$T/nobrowser.plist") && [ -z "$out" ] \
  && pass "leaves a Dock with no browser alone until Orion is installed" || fail "leaves a Dock with no browser alone until Orion is installed" "$out"

# Trying Orion: Zen's tile gives way to Orion once Orion is installed.
python3 -I - "$T/zen.plist" <<'PY2'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'bundle-identifier': 'app.zen-browser.zen', 'file-data': {'_CFURLString': 'file:///Applications/Zen.app/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY2
python3 -I "$dock" "$T/apps" < "$T/zen.plist" > "$T/zen-out.plist"
out=$(order < "$T/zen-out.plist" 2>&1)
[ "$out" = "com.kagi.kagimacOS" ] && pass "puts Orion where Zen was" || fail "puts Orion where Zen was" "$out"
out=$(python3 -I "$dock" "$T/none" < "$T/zen.plist") && [ -z "$out" ] \
  && pass "keeps Zen until Orion is installed" || fail "keeps Zen until Orion is installed" "$out"

rm -rf "$T"
summary
