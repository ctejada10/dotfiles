#!/usr/bin/env bash
# Orion Router: its rules, how it reads Orion's data files, and whole moves,
# run from the real router.applescript with stand-ins for Orion and the
# keyboard. Then its build script, on a throwaway laptop. Never touches Orion,
# presses a key or changes this Mac's permissions.
#
#   bash tests/orion-router.sh

set -uo pipefail
. "$(dirname "$0")/lib.sh"

dir=$REPO/home/dot_local/share/dotfiles/orion-router
builder=$REPO/home/.chezmoiscripts/run_after_58-orion-router.sh.tmpl

section "rules.txt"
odd=$(grep -vE '^(#.*|[A-Z][a-z]+: [^ ]+)?$' "$dir/rules.txt")
[ -z "$odd" ] && pass "every line is a comment or Group: site" || fail "every line is a comment or Group: site" "$odd"
[ "$(grep -v '^$' "$dir/rules.txt" | tail -1)" = "Personal: *" ] \
  && pass "ends by sending everything else to Personal" || fail "ends by sending everything else to Personal"

if [ "$(uname)" != Darwin ]; then
  echo "orion-router: the rest needs macOS"
  summary
  exit
fi

T=$(mktemp -d "${TMPDIR:-/tmp}/orion-router-test.XXXXXX")
trap 'rm -rf "$T"; cleanup_sandbox' EXIT
osacompile -o "$T/router.scpt" "$dir/router.applescript" 2>"$T/err" \
  && pass "compiles without Orion installed" || { fail "compiles without Orion installed" "$(cat "$T/err")"; summary; exit 1; }

# Orion's two files, shaped as on the laptop: four groups on Option-Shift-1 to
# 4, a fifth with no shortcut, and Systems showing.
python3 -I - "$T" <<'PY'
import json, plistlib, sys
def group(name, i, code=None):
    info = {'name': name, 'emoji': '', 'icon': ''}
    if code: info['shortcutInfo'] = json.dumps({'carbonKeyCode': code, 'carbonModifiers': 2560})
    return {'namedWindowID': i, 'windowInfo': info,
            'tabsInfo': [{'title': 'Personal', 'url': 'https://a.example', 'namedWindowID': i}]}
def odd(name, code, mods):
    g = group(name, 'ID-O', 1)
    g['windowInfo']['shortcutInfo'] = json.dumps({'carbonKeyCode': code, 'carbonModifiers': mods})
    return g
def write(path, data): plistlib.dump(data, open(f'{sys.argv[1]}/{path}', 'wb'), fmt=plistlib.FMT_BINARY)
write('.local_named_windows.plist', [group('Personal', 'ID-P', 18), group('Downtime', 'ID-D', 19),
      group('Systems', 'ID-S', 20), group('Professional', 'ID-W', 21), group('Bare', 'ID-B'),
      odd('Null', None, 2560), odd('Text', 'x', 2560), odd('Plain', 0, 0), odd('CapsLock', 18, 1024),
      odd('Cocoa', 18, 655360), odd('Negative', 18, -256), odd('Flag', 18, True), odd('Huge', 10**20, 2560), odd('NoKey', 999, 2560)])
state = lambda key='activeNamedWindowID', i='ID-S', private=False: {'windowID': 1, 'isPrivate': private, key: i}
write('systems.plist', [state()])
write('older.plist', [state('namedWindowID')])
write('two.plist', [state(), state(i='ID-P')])
write('private.plist', [state(private=True)])
write('unnamed.plist', [{'windowID': 1, 'isPrivate': False}])
write('blank.plist', [{'windowID': 1, 'isPrivate': False, 'namedWindowID': 'ID-S', 'activeNamedWindowID': ''}])
write('nested.plist', [{'windowID': 1, 'isPrivate': False, 'activeNamedWindowID': {'x': 1}}])
write('unflagged.plist', [{'windowID': 1, 'activeNamedWindowID': 'ID-P'}])
write('changed.plist', {'windows': [state(private=True)]})
PY
printf 'half a plist' > "$T/broken.plist"

# The harness runs the real script with only the parts that touch Orion or
# the keyboard replaced: did records what it does to them, in order.
cat > "$T/harness.applescript" <<'AS'
on run argv
	set T to item 1 of argv
	set routerFile to POSIX file (T & "/router.scpt")
	script fake
		property parent : load script routerFile
		property did : {}
		property preview : false
		property tabs : {}
		property reach : true
		property keysWork : true
		property keysFail : false
		property broken : false
		property diskFull : false
		property closeFails : ""
		property cameForward : false
		property windowGoes : false
		property windowGone : false
		on orionRunning()
			return true
		end orionRunning
		on previewShowing()
			if broken then error "something broke" number 1
			return preview
		end previewShowing
		-- As recorded on the laptop under Orion 1.1.6: a hidden window with one
		-- tab comes ahead of the one in use until Orion comes forward.
		on allTabs()
			-- A new list each time, as from Orion: tabs itself would change later.
			copy tabs to tabsCopy
			set spare to {win:21337, urls:{"https://hidden.example/"}}
			set inUse to {win:12851, urls:tabsCopy}
			if windowGone then return {spare}
			if cameForward then return {inUse, spare}
			return {spare, inUse}
		end allTabs
		on closeTab(w, n, link)
			if w is not 12851 or item n of tabs is not link then return false
			if closeFails is "before" then error "Orion is busy"
			set end of did to "close " & n
			set kept to {}
			repeat with i from 1 to count of tabs
				if i is not n then set end of kept to item i of tabs
			end repeat
			set tabs to kept
			if closeFails is "after" then error "Orion is busy"
			return true
		end closeTab
		on bringForward()
			set end of did to "front"
			set cameForward to true
			set windowGone to windowGoes
		end bringForward
		on readyForKeys()
			return reach
		end readyForKeys
		on pressKeys(code, bits)
			if keysFail then error "no permission" number -25211
			set end of did to "keys " & code & "/" & bits
			if keysWork then set tabs to {"https://other.example/"}
		end pressKeys
		on openAgain(link)
			set end of did to "open " & link
			set end of tabs to link
		end openAgain
		on writeLog(message)
			if diskFull then error "no space"
			set end of did to "log: " & message
		end writeLog
	end script

	set text item delimiters to ", "
	set fake's rulesFile to item 2 of argv
	set fake's orionData to T & "/"
	set what to item 3 of argv
	if what is "group" then return (fake's groupFor(item 4 of argv)) as text
	if what is "saved" then
		set g to fake's savedGroup(item 4 of argv)
		if g is missing value then return "none"
		set {a, b, c} to {groupID of g, keyCode of g, carbonModifiers of g}
		return a & ", " & b & ", " & c
	end if
	if what is "state" then
		set s to fake's browserState()
		set {a, b} to {hasPrivate of s, activeID of s}
		return (a as text) & ", " & b
	end if
	if what is "added" then
		set text item delimiters to " "
		set a to text items of item 4 of argv
		set b to text items of item 5 of argv
		return fake's addedTab({win:1, urls:a}, {win:1, urls:b}) as text
	end if
	if what is "preview" then
		set {theID, theSubrole} to {item 4 of argv, item 5 of argv}
		if theID is "none" then set theID to missing value
		return fake's isPreview(theID, theSubrole)
	end if
	if what is "start" then
		run fake
		return ((fake's activity) is not missing value) & " " & (fake's rulesFile)
	end if
	if what is in {"unwritable", "logged"} then
		tell (load script routerFile)
			set its logFile to T & "/logs/router.log"
			if what is "unwritable" then set its logFile to "/dev/null/router.log"
			its writeLog("a line")
		end tell
		return "carried on"
	end if
	if what is "reopen" then
		tell (load script routerFile)
			set its orionID to "com.example.none"
			set its logFile to T & "/logs/router.log"
			its openAgain("https://example.org/lost")
		end tell
		return read (T & "/logs/router.log")
	end if
	if what is "running" then
		tell (load script routerFile)
			set its orionID to item 4 of argv
			return its orionRunning()
		end tell
	end if
	if what is "broken" then
		set fake's broken to true
		tell fake to idle
		tell fake to idle
		set fake's broken to false
		tell fake to idle
		set fake's broken to true
		tell fake to idle
		return (fake's did) as text
	end if
	-- move: the tabs, then one word per check: a word that starts with + adds
	-- a tab, preview and gone say whether a preview shows, and wait only checks.
	set text item delimiters to " "
	set fake's tabs to text items of item 4 of argv
	set steps to text items of item 5 of argv
	set mode to item 6 of argv
	if mode is "deaf" then set fake's keysWork to false
	if mode is "denied" then set fake's keysFail to true
	if mode is "full disk" then set {fake's keysFail, fake's diskFull} to {true, true}
	if mode starts with "close fails " then set fake's closeFails to text 13 thru -1 of mode
	if mode is "window goes" then set fake's windowGoes to true
	if mode is "unready" then set fake's reach to false
	repeat with s in steps
		set s to contents of s
		if s is "preview" then
			set fake's preview to true
		else if s is "gone" then
			set fake's preview to false
		else if s starts with "+" then
			set end of fake's tabs to text 2 thru -1 of s
		end if
		try
			fake's checkOnce()
		on error problem
			if mode is not "full disk" then set end of fake's did to "error: " & problem
		end try
	end repeat
	set text item delimiters to ", "
	return (fake's did) as text
end run
AS
osacompile -o "$T/harness.scpt" "$T/harness.applescript" 2>"$T/err" || { fail "the harness compiles" "$(cat "$T/err")"; summary; exit 1; }
ask() { osascript "$T/harness.scpt" "$T" "$dir/rules.txt" "$@" 2>&1; }
is() { [ "$2" = "$3" ] && pass "$1" || fail "$1" "wanted: $3
got:    $2"; }
showing() { cp "$T/$1.plist" "$T/browser_state.plist"; }

section "which group a link belongs to"
while read -r want link; do
  is "$link is $want" "$(ask group "$link")" "$want"
done <<'EOF'
Professional https://github.com/cad-accessibility/cad-a11y/pull/12
Professional https://github.com/cad-accessibility/cad-a11y?tab=readme
Systems https://github.com/cad-accessibility/cad-a11y-docs
Systems https://github.com/ctejada10/dotfiles
Systems https://gist.github.com/x
Systems https://app.todoist.com/app/today
Systems https://dor-lomin.middlearth.io:8443/system
Professional https://boards.greenhouse.io/acme/jobs/1
Downtime https://www.instagram.com/p/abc/
Downtime https://WWW.YouTube.com/watch?v=1
Personal https://notgithub.com/
Personal https://github.com.evil.example/
Personal https://example.com/?next=https://github.com/
Personal https://user:pw@example.org/github.com
EOF

section "Orion's data files"
is "finds a group's ID and shortcut" "$(ask saved Downtime)" "ID-D, 19, 2560"
is "a group with no shortcut can't be a target" "$(ask saved Bare)" none
for odd in Null Text Plain CapsLock Cocoa Negative Flag Huge NoKey; do is "nor one whose shortcut makes no sense ($odd)" "$(ask saved $odd)" none; done
is "neither can one that isn't there" "$(ask saved Nowhere)" none
showing systems; is "reads the group showing" "$(ask state)" "false, ID-S"
showing older; is "reads it under Orion 1.1.4's name" "$(ask state)" "false, ID-S"
showing two; is "doesn't guess between two windows" "$(ask state)" "false, missing value"
showing private; is "sees a private window" "$(ask state)" "true, ID-S"
showing broken; is "takes a half-written file as not knowing" "$(ask state)" "false, missing value"
rm "$T/browser_state.plist"; is "and a missing one" "$(ask state)" "false, missing value"

section "which tab is new"
is "one at the end" "$(ask added 'a b' 'a b x')" 3
is "one in the middle" "$(ask added 'a b' 'a x b')" 2
is "one at the start" "$(ask added 'a b' 'x a b')" 1
is "none when another tab changed address too" "$(ask added 'a b' 'z b x')" 0
is "none when two were added" "$(ask added 'a b' 'a b x y')" 0
is "none when one closed" "$(ask added 'a b' 'a')" 0
is "addresses differ by case" "$(ask added 'a/b' 'a/B a/b')" 1

section "which window is a preview, as recorded under Orion 1.1.6"
is "a standard window with no identifier" "$(ask preview none AXStandardWindow)" true
is "or an empty one" "$(ask preview "" AXStandardWindow)" true
is "not a browser window" "$(ask preview _NS:10 AXStandardWindow)" false
is "not a dialog" "$(ask preview none AXDialog)" false

section "whole moves, with Systems showing"
showing systems
insta=https://www.instagram.com/p/1
move() { ask move "https://a.example/ https://b.example/" "$1" "${2:-ok}"; }
moved="close 3, front, keys 19/2560, open $insta, log: www.instagram.com to Downtime"
stayed="log: www.instagram.com stayed: Downtime didn't show"
is "an expanded preview goes to its group, once" "$(move "preview wait gone +$insta wait wait")" "$moved"
is "also when the tab shows up before the preview has gone" "$(move "preview +$insta gone wait")" "$moved"
is "a preview does nothing by itself" "$(move "preview wait gone wait")" ""
is "a tab opened by hand is left alone" "$(move "wait +$insta wait")" ""
is "so is one opened well after a preview closed" "$(move "preview gone wait wait wait wait wait wait wait wait wait wait wait wait wait wait wait +$insta wait")" ""
is "a tab already in its group stays" "$(move "preview gone +https://github.com/x wait")" ""
is "a rule's path may end in a slash" "$(printf 'Systems: a.example/x/\n' > "$T/slash"; osascript "$T/harness.scpt" "$T" "$T/slash" group https://a.example/x/y 2>&1)" Systems
is "a rule that is only a slash matches nothing" "$(printf 'Systems: /\nPersonal: *\n' > "$T/slash"; osascript "$T/harness.scpt" "$T" "$T/slash" group https://a.example/ 2>&1)" Personal
is "Orion's own pages stay" "$(move "preview gone +orion://newtab/ wait")" ""
is "the link opens again when the shortcut does nothing" "$(move "preview gone +$insta" deaf)" "close 3, front, keys 19/2560, open $insta, $stayed"
is "and when pressing it fails" "$(move "preview gone +$insta" denied)" "close 3, front, open $insta, log: couldn't switch groups: no permission, $stayed"
is "and when even the log can't be written" "$(move "preview gone +$insta" "full disk")" "close 3, front, open $insta"
is "and when Orion never takes keys, which presses none" "$(move "preview gone +$insta" unready)" "close 3, front, open $insta, $stayed"
is "and when the window goes, which presses none either" "$(move "preview gone +$insta" "window goes")" "close 3, front, open $insta, $stayed"
is "and when Orion closes the tab but reports an error" "$(move "preview gone +$insta" "close fails after")" "$moved"
is "a tab Orion couldn't close isn't opened twice" "$(move "preview gone +$insta wait" "close fails before")" "error: Orion is busy"
is "a window's only tab isn't closed" "$(ask move "" "preview gone +$insta wait" ok)" ""
showing private; is "nothing moves out of a private window" "$(move "preview gone +$insta wait")" ""

unsure="log: can't tell which tab group is showing, so the tab was left alone"
for state in two broken unnamed changed nested unflagged; do
  showing $state; is "nothing moves when Orion's state is $state" "$(move "preview gone +$insta wait")" "$unsure"
done
rm "$T/browser_state.plist"; is "or missing" "$(move "preview gone +$insta wait")" "$unsure"
showing blank; is "nor does a blank group ID hide the one under the older name" "$(ask state)" "false, ID-S"
showing systems
is "an address with no host stays" "$(move "preview gone +https://[invalid wait")" ""

section "running"
is "starts, finds its files and holds off App Nap" "$(ask start | tr -d ',' | tr -s ' ')" "true $HOME/.local/share/dotfiles/orion-router/rules.txt"
is "sees an app that is running" "$(ask running com.apple.finder)" true
is "and one that isn't installed as not running" "$(ask running com.example.none)" false
is "logs an error that repeats once, and again if it comes back" "$(ask broken)" "log: error 1: something broke, log: error 1: something broke"
is "carries on when the log can't be written" "$(ask unwritable)" carried\ on
ask logged >/dev/null; is "keeps its log to its owner" "$(stat -f %Lp "$T/logs/router.log" 2>/dev/null)" 600

[[ $(ask reopen) == *"couldn't reopen https://example.org/lost: "* ]] && pass "logs the whole address of a link it can't open again" || fail "logs the whole address of a link it can't open again" "$(cat "$T/logs/router.log")"

section "the build"
sandbox laptop >/dev/null 2>&1
H=$SANDBOX/home
cz execute-template < "$builder" > "$T/build.sh"
src=$H/.local/share/dotfiles/orion-router
mkdir -p "$src" "$T/bin" "$H/Library/Logs/orion-router"
cp "$dir/router.applescript" "$src/"
# A stand-in that records: the real one would reset this Mac's permissions.
printf '#!/bin/sh\necho "$*" >> "%s/tccutil"\n' "$T" > "$T/bin/tccutil"
chmod +x "$T/bin/tccutil"
app="$H/Applications/Orion Router.app"
build() { HOME="$H" DOTFILES_ORION_ROUTER_APP="$app" PATH="$T/bin:$PATH" bash "$T/build.sh" 2>&1; }
hash_of() { codesign -dvvv "$app" 2>&1 | sed -n 's/^CDHash=//p'; }
touch "$H/Library/Logs/orion-router/.loaded"
out=$(DOTFILES_CHECK=1 build)
[ ! -e "$app" ] && [[ $out == *"would build"* ]] && pass "a check only says so" || fail "a check only says so" "$out"
out=$(build)
codesign --verify --strict "$app" 2>/dev/null && pass "builds a signed app" || fail "builds a signed app" "$out"
is "under its own name for permissions" "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" com.carlosetejada.orion-router
is "with no Dock icon" "$(plutil -extract LSUIElement raw "$app/Contents/Info.plist")" true
is "that stays open" "$(plutil -extract OSAAppletStayOpen raw "$app/Contents/Info.plist")" true
[ -x "$app/Contents/MacOS/applet" ] && pass "with the program the LaunchAgent runs" || fail "with the program the LaunchAgent runs"
[ ! -w "$app/Contents/Resources/Scripts/main.scpt" ] && pass "and a script it can't write to" || fail "and a script it can't write to"
# The app itself, away from Orion's data: it only ever looks for Orion here.
if pgrep -xq Orion; then
  echo "  skip  Orion is running, so the app isn't"
else
  "$app/Contents/MacOS/applet" >/dev/null 2>&1 & pid=$!
  sleep 3
  kill -0 $pid 2>/dev/null && pass "runs and stays up" || fail "runs and stays up"
  osascript - "$pid" <<'AS' >/dev/null 2>&1
use framework "AppKit"
on run argv
	(current application's NSRunningApplication's runningApplicationWithProcessIdentifier:((item 1 of argv) as integer))'s terminate()
end run
AS
  for _ in $(seq 50); do kill -0 $pid 2>/dev/null || break; sleep 0.1; done
  if kill -0 $pid 2>/dev/null; then kill $pid; fail "quits when asked"; else wait $pid; is "quits when asked, so launchd leaves it" $? 0; fi
  codesign --verify --strict "$app" 2>/dev/null && pass "with its signature intact" || fail "with its signature intact"
fi
[ ! -e "$H/Library/Logs/orion-router/.loaded" ] && pass "and has the job reloaded" || fail "and has the job reloaded"
first=$(hash_of)
rm -f "$T/tccutil"
out=$(build)
[ -z "$out" ] && [ "$(hash_of)" = "$first" ] && [ ! -e "$T/tccutil" ] \
  && pass "a second run keeps the app and its permissions" || fail "a second run keeps the app and its permissions" "$out"
echo 'this is not AppleScript (' > "$src/router.applescript"
out=$(build); code=$?
[ "$code" -eq 0 ] && [[ $out == *"FAILED to build"* ]] && [ "$(hash_of)" = "$first" ] && [ ! -e "$T/tccutil" ] \
  && pass "a failed build keeps the old app, says so and lets the apply go on" || fail "a failed build keeps the old app, says so and lets the apply go on" "$out"
{ cat "$dir/router.applescript"; echo '-- changed'; } > "$src/router.applescript"
out=$(build)
[ "$(hash_of)" != "$first" ] && [ "$(cat "$T/tccutil")" = "reset Accessibility com.carlosetejada.orion-router
reset AppleEvents com.carlosetejada.orion-router" ] \
  && pass "a changed source builds again and clears the stale permissions" || fail "a changed source builds again and clears the stale permissions" "$out"
[ -z "$(find "$H/Applications" -maxdepth 1 -name '.orion-router.*')" ] && pass "leaves no build folder behind" || fail "leaves no build folder behind"
cleanup_sandbox

section "only the laptop"
for role in laptop agent-mini; do
  sandbox "$role" >/dev/null 2>&1
  got=$(cz managed --include=files | grep -c 'orion-router')
  script=$(cz execute-template < "$builder" | tr -d '[:space:]')
  if [ "$role" = laptop ]; then
    plist=$T/job.plist
    cz execute-template < "$REPO/home/private_Library/LaunchAgents/com.carlosetejada.orion-router.plist.tmpl" > "$plist"
    plutil -lint "$plist" >/dev/null 2>&1 && pass "the job's plist is valid" || fail "the job's plist is valid" "$(plutil -lint "$plist")"
    is "it starts the app at login, and again only after a crash" \
      "$(for k in Label ProgramArguments.0 RunAtLoad KeepAlive.SuccessfulExit; do plutil -extract $k raw -o - "$plist"; done | sed "s#$HOME#~#" | tr '\n' ' ')" \
      "com.carlosetejada.orion-router ~/Applications/Orion Router.app/Contents/MacOS/applet true false "
    grep -q '^load orion-router ' < <(cz execute-template < "$REPO/home/.chezmoiscripts/run_after_59-launch-agents.sh.tmpl") \
      && pass "and the launch-agents script loads it" || fail "and the launch-agents script loads it"
  fi
  cleanup_sandbox
  if [ "$role" = laptop ]; then
    [ "$got" = 3 ] && [ -n "$script" ] && pass "the laptop gets the source, the rules and the job" || fail "the laptop gets the source, the rules and the job" "$got files"
  else
    [ "$got" = 0 ] && [ -z "$script" ] && pass "$role gets nothing of it" || fail "$role gets nothing of it" "$got files"
  fi
done

summary
