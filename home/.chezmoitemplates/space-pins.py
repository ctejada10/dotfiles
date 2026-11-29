# Pins apps to Spaces by number. Reads the com.apple.spaces plist on stdin
# and prints the app-bindings it should hold, one bundle=desktop pair a
# line, or nothing when it already does. macOS keeps a pin by the desktop's
# UUID, and a desktop removed and added again gets a new one, so the pins
# are worked out from the main display's desktops as they are now (Desktop
# 1's reads as ""). A pin to an app not listed here is kept as it is.
import plistlib, sys

PINS = {
    1: ['company.thebrowser.dia'],
    2: ['com.apple.mobilesms', 'com.automattic.beeper.desktop', 'com.mimestream.mimestream',
        'com.tinyspeck.slackmacgap'],
    3: ['com.mitchellh.ghostty', 'com.t3tools.t3code'],
    4: ['com.flexibits.fantastical2.mac', 'com.todoist.mac.todoist', 'md.obsidian'],
}

data = plistlib.loads(sys.stdin.buffer.read())
monitors = data.get('SpacesDisplayConfiguration', {}).get('Management Data', {}).get('Monitors', [])
main = next((m for m in monitors if m.get('Display Identifier') == 'Main' and m.get('Spaces')), None) \
    or next((m for m in monitors if m.get('Spaces')), {})
# Type 0 is a desktop; a fullscreen app's Space is another type.
desktops = [s.get('uuid', '') for s in main.get('Spaces', []) if s.get('type', 0) == 0]
if len(desktops) < max(PINS):
    sys.exit(f'the main display has {len(desktops)} desktops, and the pins need {max(PINS)}')

now = data.get('app-bindings', {})
want = dict(now)
for number, apps in PINS.items():
    for app in apps:
        want[app] = desktops[number - 1]
if want != now:
    for app in sorted(want):
        print(f'{app}={want[app]}')
