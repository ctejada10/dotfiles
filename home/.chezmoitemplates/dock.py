# Arranges the Dock's apps into groups split by small spacers. Reads the
# com.apple.dock plist on stdin and writes the arranged one to stdout, or
# nothing when it's already arranged. Only apps already in the Dock are
# placed, and any other app comes out of it, except an app in REPLACED: once
# it's installed it goes in, in place of any app it replaced, and until then
# the old app's tile stays, so a later run can make the swap.
# The arguments, if any, are the folders to look for apps in, for the tests.
import os, plistlib, sys
from urllib.parse import quote

data = plistlib.loads(sys.stdin.buffer.read())
apps = data.get('persistent-apps', [])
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
pool = [a for a in apps if a.get('tile-type') not in ('spacer-tile','small-spacer-tile')]
new, used = [], []
for g in groups:
    items = []
    for b, f in g:
        for a in pool:
            if a not in used and ({b.lower(), f.lower()} & keys(a)):
                items.append(a); used.append(a); break
        else:
            old = {k.lower() for k in REPLACED.get(b, ())}
            if not old: continue
            path = next((os.path.join(d, f) for d in roots if os.path.isdir(os.path.join(d, f))), None)
            if path:
                items.append({'tile-data': {'bundle-identifier': b, 'file-data': {
                    '_CFURLString': 'file://' + quote(path) + '/', '_CFURLStringType': 15}}, 'tile-type': 'file-tile'})
            else:
                kept = next((a for a in pool if a not in used and old & keys(a)), None)
                if kept: items.append(kept); used.append(kept)
    if not items: continue
    if new: new.append({'tile-data': {}, 'tile-type': 'small-spacer-tile'})
    new += items
# Compared by kind and app, not whole tiles: the Dock adds a GUID to each.
sig = lambda tiles: [(a.get('tile-type'), sorted(keys(a))) for a in tiles]
if sig(new) != sig(apps):
    data['persistent-apps'] = new
    sys.stdout.buffer.write(plistlib.dumps(data))
