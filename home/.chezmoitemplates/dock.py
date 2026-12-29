# Arranges the Dock's apps into groups split by small spacers. Reads the
# com.apple.dock plist on stdin and writes the arranged one to stdout, or
# nothing when it's already arranged. Only apps already in the Dock are
# placed, and any other app comes out of it, except an app in REPLACED: once
# it's installed it goes in, in place of any app it replaced, and until then
# the old app's tile stays, so a later run can make the swap.
# The arguments, if any, are the folders to look for apps in, for the tests.
import os, plistlib, sys
from urllib.parse import quote, unquote

data = plistlib.loads(sys.stdin.buffer.read())
apps = data.get('persistent-apps', [])
# A tile made from a link shows the Dock's alias arrow, and /Applications/Safari.app
# is a link into the system cryptex: name what that link points to, one level, as
# the Dock's own com.apple.dockfixup.plist does. Only Safari's: another app's link
# may point to a versioned folder, which the next run would no longer match.
def safari_link(path):
    return os.path.basename(path) == 'Safari.app' and os.path.islink(path)
def url_for(path):
    if safari_link(path):
        path = os.path.normpath(os.path.join(os.path.dirname(path), os.readlink(path)))
    return 'file://' + quote(path) + '/'
def unlinked(a):
    fd = a.get('tile-data', {}).get('file-data', {})
    u = fd.get('_CFURLString', '')
    if u.startswith('file://') and safari_link(unquote(u[7:]).rstrip('/')):
        fd['_CFURLString'] = url_for(unquote(u[7:]).rstrip('/'))
    return a
def keys(a):
    td = a.get('tile-data', {}); k = set()
    if td.get('bundle-identifier'): k.add(td['bundle-identifier'].lower())
    url = td.get('file-data', {}).get('_CFURLString', '')
    if url: k.add(os.path.basename(url.rstrip('/')).replace('%20',' ').lower())
    return k
groups = [
    [('com.apple.Safari','Safari.app')],
    [('com.mimestream.Mimestream','Mimestream.app'), ('com.tinyspeck.slackmacgap','Slack.app'),
     ('com.apple.MobileSMS','Messages.app'), ('com.automattic.beeper.desktop','Beeper Desktop.app')],
    [('com.t3tools.t3code','T3 Code (Beta).app'), ('com.mitchellh.ghostty','Ghostty.app')],
    [('md.obsidian','Obsidian.app'), ('com.flexibits.fantastical2.mac','Fantastical.app'), ('com.todoist.mac.Todoist','Todoist.app')],
]
# New app: the bundle IDs and files of the ones it replaced.
REPLACED = {'com.apple.Safari': ('com.kagi.kagimacOS', 'Orion.app', 'app.zen-browser.zen', 'Zen.app', 'com.google.Chrome', 'Google Chrome.app', 'company.thebrowser.dia', 'Dia.app')}
roots = sys.argv[1:] or ['/Applications', '/System/Applications']
# Compared by kind and app, not whole tiles: the Dock adds a GUID to each. Safari's
# address counts too, so a tile made from its link is repointed.
sig = lambda tiles: [(a.get('tile-type'), sorted(keys(a)),
                      a['tile-data'].get('file-data', {}).get('_CFURLString') if 'safari.app' in keys(a) else None)
                     for a in tiles]
before = sig(apps)
pool = [a for a in apps if a.get('tile-type') not in ('spacer-tile','small-spacer-tile')]
new, used = [], []
for g in groups:
    items = []
    for b, f in g:
        for a in pool:
            if a not in used and ({b.lower(), f.lower()} & keys(a)):
                items.append(unlinked(a)); used.append(a); break
        else:
            old = {k.lower() for k in REPLACED.get(b, ())}
            if not old: continue
            path = next((os.path.join(d, f) for d in roots if os.path.isdir(os.path.join(d, f))), None)
            if path:
                items.append({'tile-data': {'bundle-identifier': b, 'file-data': {
                    '_CFURLString': url_for(path), '_CFURLStringType': 15}}, 'tile-type': 'file-tile'})
            else:
                kept = next((a for a in pool if a not in used and old & keys(a)), None)
                if kept: items.append(unlinked(kept)); used.append(kept)
    if not items: continue
    if new: new.append({'tile-data': {}, 'tile-type': 'small-spacer-tile'})
    new += items
if sig(new) != before:
    data['persistent-apps'] = new
    sys.stdout.buffer.write(plistlib.dumps(data))
