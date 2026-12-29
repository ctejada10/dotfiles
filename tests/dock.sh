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
want="com.apple.Safari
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
# Only Safari's address counts: a spacer the Dock gave an empty address is still arranged.
python3 -I - "$T/after.plist" "$T/spacer-url.plist" <<'PY'
import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb'))
for a in d['persistent-apps']:
    if a['tile-type'] == 'small-spacer-tile': a['tile-data'] = {'file-data': {'_CFURLString': ''}}
plistlib.dump(d, open(sys.argv[2], 'wb'))
PY
out=$(python3 -I "$dock" "$T/none" < "$T/spacer-url.plist") && [ -z "$out" ] \
  && pass "ignores other tiles' addresses when telling whether it's arranged" || fail "ignores other tiles' addresses when telling whether it's arranged"

# A Dock from before Zen: Chrome, which is no longer listed, comes out, and
# Safari, installed but not in the Dock, takes its place. Other listed apps
# that are installed but were taken out of the Dock stay out.
mkdir -p "$T/apps/Safari.app" "$T/apps/Messages.app" "$T/apps/Obsidian.app"
python3 -I - "$T/chrome.plist" <<'PY'
import plistlib, sys
def app(bundle, name):
    return {'tile-data': {'bundle-identifier': bundle, 'file-data': {'_CFURLString': f'file:///Applications/{name}/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}
plistlib.dump({'persistent-apps': [app('com.google.Chrome', 'Google Chrome.app'), app('com.tinyspeck.slackmacgap', 'Slack.app')]}, open(sys.argv[1], 'wb'))
PY
python3 -I "$dock" "$T/apps" < "$T/chrome.plist" > "$T/safari.plist"
got=$(order < "$T/safari.plist" 2>&1)
want="com.apple.Safari
small-spacer-tile
com.tinyspeck.slackmacgap"
[ "$got" = "$want" ] && pass "puts Safari where Chrome was, and nothing else taken out" \
  || fail "puts Safari where Chrome was, and nothing else taken out" "$got"
python3 -I "$dock" "$T/none" < "$T/chrome.plist" > "$T/nosafari.plist"
out=$(order < "$T/nosafari.plist" 2>&1)
want_keep="com.google.Chrome
small-spacer-tile
com.tinyspeck.slackmacgap"
[ "$out" = "$want_keep" ] && pass "keeps Chrome until Safari is found, so a later run can swap it" \
  || fail "keeps Chrome until Safari is found, so a later run can swap it" "$out"

# A Chrome tile known only by its path, with no bundle ID.
python3 -I - "$T/chrome-url.plist" <<'PY'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'file-data': {'_CFURLString': 'file:///Applications/Google%20Chrome.app/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY
python3 -I "$dock" "$T/apps" < "$T/chrome-url.plist" > "$T/chrome-url-out.plist"
out=$(order < "$T/chrome-url-out.plist" 2>&1)
[ "$out" = "com.apple.Safari" ] && pass "swaps a Chrome tile known only by its path" || fail "swaps a Chrome tile known only by its path" "$out"

# A Dock that never had Chrome: Safari takes Dia's place too.
python3 -I - "$T/dia.plist" <<'PY2'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'bundle-identifier': 'company.thebrowser.dia', 'file-data': {'_CFURLString': 'file:///Applications/Dia.app/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY2
python3 -I "$dock" "$T/apps" < "$T/dia.plist" > "$T/dia-out.plist"
out=$(order < "$T/dia-out.plist" 2>&1)
[ "$out" = "com.apple.Safari" ] && pass "puts Safari where Dia was, on a Dock that never had Chrome" || fail "puts Safari where Dia was, on a Dock that never had Chrome" "$out"

# A Dock with no browser at all, as an older dock.py left it after taking
# out a Zen tile it didn't list: Safari goes back in once it's found.
python3 -I - "$T/nobrowser.plist" <<'PY2'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'bundle-identifier': 'com.tinyspeck.slackmacgap', 'file-data': {'_CFURLString': 'file:///Applications/Slack.app/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY2
python3 -I "$dock" "$T/apps" < "$T/nobrowser.plist" > "$T/nobrowser-out.plist"
out=$(order < "$T/nobrowser-out.plist" 2>&1)
want="com.apple.Safari
small-spacer-tile
com.tinyspeck.slackmacgap"
[ "$out" = "$want" ] && pass "puts Safari in a Dock with no browser, once it's found" || fail "puts Safari in a Dock with no browser, once it's found" "$out"
out=$(python3 -I "$dock" "$T/none" < "$T/nobrowser.plist") && [ -z "$out" ] \
  && pass "leaves a Dock with no browser alone until Safari is found" || fail "leaves a Dock with no browser alone until Safari is found" "$out"

# Zen's tile, and Orion's, give way to Safari once it's found.
python3 -I - "$T/zen.plist" <<'PY2'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'bundle-identifier': 'app.zen-browser.zen', 'file-data': {'_CFURLString': 'file:///Applications/Zen.app/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY2
python3 -I "$dock" "$T/apps" < "$T/zen.plist" > "$T/zen-out.plist"
out=$(order < "$T/zen-out.plist" 2>&1)
[ "$out" = "com.apple.Safari" ] && pass "puts Safari where Zen was" || fail "puts Safari where Zen was" "$out"
out=$(python3 -I "$dock" "$T/none" < "$T/zen.plist") && [ -z "$out" ] \
  && pass "keeps Zen until Safari is found" || fail "keeps Zen until Safari is found" "$out"
python3 -I - "$T/orion.plist" <<'PY2'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'bundle-identifier': 'com.kagi.kagimacOS', 'file-data': {'_CFURLString': 'file:///Applications/Orion.app/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY2
python3 -I "$dock" "$T/apps" < "$T/orion.plist" > "$T/orion-out.plist"
out=$(order < "$T/orion-out.plist" 2>&1)
[ "$out" = "com.apple.Safari" ] && pass "puts Safari where Orion was" || fail "puts Safari where Orion was" "$out"

# /Applications/Safari.app is a link into the system cryptex. A tile made from
# the link shows the Dock's alias arrow, so the tile names what it points to,
# as the Dock's own com.apple.dockfixup.plist does.
mkdir -p "$T/linked/real/Safari.app" "$T/linked/apps"
# The app's address as dock.py writes it: TMPDIR's trailing slash collapsed.
real=$(python3 -I -c 'import os, sys; print(os.path.normpath(sys.argv[1]))' "$T/linked/real/Safari.app")
ln -s ../real/Safari.app "$T/linked/apps/Safari.app"
url() { python3 -I -c 'import plistlib, sys
print(plistlib.load(sys.stdin.buffer)["persistent-apps"][0]["tile-data"]["file-data"]["_CFURLString"])'; }
python3 -I "$dock" "$T/linked/apps" < "$T/zen.plist" > "$T/linked-out.plist"
out=$(url < "$T/linked-out.plist" 2>&1)
[ "$out" = "file://$real/" ] && pass "points a new Safari tile at the app, not its link" \
  || fail "points a new Safari tile at the app, not its link" "$out"
python3 -I - "$T/aliased.plist" "$T/linked/apps/Safari.app" <<'PY2'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'bundle-identifier': 'com.apple.Safari', 'file-data': {'_CFURLString': f'file://{sys.argv[2]}/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY2
python3 -I "$dock" "$T/linked/apps" < "$T/aliased.plist" > "$T/aliased-out.plist"
out=$(url < "$T/aliased-out.plist" 2>&1)
[ "$out" = "file://$real/" ] && pass "repoints a Safari tile an earlier run made from the link" \
  || fail "repoints a Safari tile an earlier run made from the link" "$out"
out=$(python3 -I "$dock" "$T/linked/apps" < "$T/aliased-out.plist") && [ -z "$out" ] \
  && pass "and leaves it alone after that" || fail "and leaves it alone after that" "$out"
# Any other app's link stays as it is: a link to a versioned folder, repointed,
# would no longer match its tile and the next run would drop it.
mkdir -p "$T/slack/versions/Slack-4.app"
ln -s versions/Slack-4.app "$T/slack/Slack.app"
python3 -I - "$T/slack-link.plist" "$T/slack/Slack.app" <<'PY2'
import plistlib, sys
plistlib.dump({'persistent-apps': [{'tile-data': {'file-data': {'_CFURLString': f'file://{sys.argv[2]}/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'}]}, open(sys.argv[1], 'wb'))
PY2
out=$(python3 -I "$dock" "$T/slack" < "$T/slack-link.plist") && [ -z "$out" ] \
  && pass "leaves another app's link alone" || fail "leaves another app's link alone" "$(printf '%s' "$out" | head -c 300)"

rm -rf "$T"
summary
