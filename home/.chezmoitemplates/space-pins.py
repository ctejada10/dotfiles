# Pins apps to Spaces by number. Reads the com.apple.spaces plist on stdin
# and prints the app-bindings it should hold, one bundle=desktop pair a
# line, or nothing when it already does. macOS keeps a pin by the desktop's
# UUID, and a desktop removed and added again gets a new one, so the pins
# are worked out from the main display's desktops as they are now (Desktop
# 1's reads as ""). A pin to an app not listed here is kept as it is.
# With the argument count, it prints how many desktops the main display has
# instead, for the settings script, which adds the missing ones.
import plistlib, re, sys

PINS = {
    1: ['app.zen-browser.zen', 'com.apple.safari'],
    2: ['com.apple.mobilesms', 'com.automattic.beeper.desktop', 'com.mimestream.mimestream',
        'com.tinyspeck.slackmacgap'],
    3: ['com.mitchellh.ghostty', 'com.t3tools.t3code'],
    4: ['com.flexibits.fantastical2.mac', 'com.todoist.mac.todoist', 'md.obsidian'],
}
# Apps once pinned here and no longer used: their pins come out.
RETIRED = ['company.thebrowser.dia', 'com.google.chrome', 'com.kagi.kagimacos']
UUID = re.compile(r'[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}')


def bad(why):
    sys.exit(f'com.apple.spaces is malformed: {why}')


def get(d, key, kind):
    v = d.get(key, kind())
    if not isinstance(v, kind):
        bad(f'{key} is a {type(v).__name__}, not a {kind.__name__}')
    return v


def dicts(items, what):
    if not all(isinstance(i, dict) for i in items):
        bad(f'an entry in {what} is not a dictionary')
    return items


try:
    data = plistlib.loads(sys.stdin.buffer.read())
except Exception as e:  # plistlib raises several kinds for bad input
    bad(f'it is not a plist ({type(e).__name__})')
if not isinstance(data, dict):
    bad('it is not a dictionary')
monitors = dicts(get(get(get(data, 'SpacesDisplayConfiguration', dict), 'Management Data', dict),
                     'Monitors', list), 'Monitors')
# The Main entry, even with no Spaces; another display's only when none is Main.
main = next((m for m in monitors if m.get('Display Identifier') == 'Main'), None) \
    or next((m for m in monitors if get(m, 'Spaces', list)), {})
# Type 0 is a desktop; a fullscreen app's Space is another type.
desktops = [s for s in dicts(get(main, 'Spaces', list), 'Spaces') if s.get('type', 0) == 0]
if sys.argv[1:] == ['count']:
    print(max(1, len(desktops)))
    sys.exit()
if len(desktops) < max(PINS):
    sys.exit(f'the main display has {len(desktops)} desktops, and the pins need {max(PINS)}')

uuids = []
for i, s in enumerate(desktops[:max(PINS)]):
    u = s.get('uuid')
    if not (isinstance(u, str) and (UUID.fullmatch(u) or (i == 0 and u == ''))):
        bad(f'desktop {i + 1} has no UUID')
    uuids.append(u)
now = get(data, 'app-bindings', dict)
want = dict(now)
for app in RETIRED:
    want.pop(app, None)
for number, apps in PINS.items():
    for app in apps:
        want[app] = uuids[number - 1]
# The settings script reads each line back as app=desktop.
for app, desktop in want.items():
    if not (isinstance(app, str) and isinstance(desktop, str)) or any(c in app + desktop for c in '=\n'):
        bad('a pin in app-bindings is not a pair of plain strings')
if want != now:
    for app in sorted(want):
        print(f'{app}={want[app]}')
