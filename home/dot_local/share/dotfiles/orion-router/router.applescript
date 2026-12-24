-- Orion Router: when a link preview in Orion is expanded into a full tab, moves
-- that tab to the tab group rules.txt names for its site. Previews, tabs opened
-- by hand and links opened straight into a tab are left alone.
--
-- Orion's scripting knows nothing of tab groups, so a move is: close the tab,
-- press the group's own shortcut, open the link again. The groups, their
-- shortcuts and the one showing come from Orion's data files, which are
-- private to it: when they don't read as expected, the tab stays where it is.
--
-- run_after_58-orion-router builds this into ~/Applications/Orion Router.app.
-- It needs Accessibility, and Automation for Orion and System Events.
-- tests/orion-router.sh runs it with stand-ins for Orion and the keyboard.

use framework "Foundation"
use framework "AppKit"
use scripting additions

property orionID : "com.kagi.kagimacOS"
property rulesFile : missing value
property orionData : missing value
property logFile : missing value

-- Every window's tabs from when the preview was showing, or missing value
-- when no preview has just been showing.
property tabsBefore : missing value
property checksLeft : 0
property lastProblem : ""
property activity : missing value

on run
	set homeFolder to POSIX path of (path to home folder)
	set rulesFile to homeFolder & ".local/share/dotfiles/orion-router/rules.txt"
	set orionData to homeFolder & "Library/Application Support/Orion/Defaults/"
	set logFile to homeFolder & "Library/Logs/orion-router/router.log"
	set tabsBefore to missing value
	set lastProblem to ""
	-- NSActivityUserInitiatedAllowingIdleSystemSleep: without it App Nap
	-- stretches the checks to seconds apart.
	set activity to current application's NSProcessInfo's processInfo()'s beginActivityWithOptions:15728639 reason:"Watching for Orion's link previews"
end run

on quit
	-- An app saves its variables when it quits, and this one can't be saved.
	set activity to missing value
	continue quit
end quit

on idle
	try
		set untilNext to my checkOnce()
		set my lastProblem to ""
		return untilNext
	on error problem number code
		set my tabsBefore to missing value
		-- Once, not on every check, for as long as the same thing is wrong.
		if problem is not my lastProblem then
			set my lastProblem to problem
			my writeLog("error " & code & ": " & problem)
			if code is in {-25211, -1743} then
				try
					display notification "Allow it in System Settings > Privacy & Security, under Accessibility and Automation." with title "Orion Router can't see Orion"
				end try
			end if
		end if
		return 5
	end try
end idle

-- One check. Returns the seconds until the next.
on checkOnce()
	if not my orionRunning() then
		set my tabsBefore to missing value
		return 2
	end if
	if my previewShowing() then
		set tabsNow to my allTabs()
		-- A tab that shows up before the preview has gone must still count as new.
		if my tabsBefore is missing value or my newTab(my tabsBefore, tabsNow) is missing value then set my tabsBefore to tabsNow
		set my checksLeft to 15
		return 0.1
	end if
	if my tabsBefore is missing value then return 0.25
	set added to my newTab(my tabsBefore, my allTabs())
	if added is not missing value and my isWeb(item (position of added) of urls of added) then
		set my tabsBefore to missing value
		my sortTab(added, position of added)
		return 0.25
	end if
	set my checksLeft to (my checksLeft) - 1
	if my checksLeft < 1 then set my tabsBefore to missing value
	return 0.1
end checkOnce

on sortTab(tabsNow, n)
	set link to item n of urls of tabsNow
	set groupName to my groupFor(link)
	if groupName is missing value then return
	set target to my savedGroup(groupName)
	if target is missing value then
		my writeLog("no tab group named " & groupName & " with a shortcut, so the tab was left alone")
		return
	end if
	set showing to my browserState()
	if hasPrivate of showing or activeID of showing is groupID of target then return
	if activeID of showing is missing value then
		my writeLog("can't tell which tab group is showing, so the tab was left alone")
		return
	end if
	-- Closing a window's only tab closes the window.
	if (count of urls of tabsNow) < 2 then return
	try
		if not my closeTab(win of tabsNow, n, link) then return
	on error problem
		if not my tabGone(tabsNow) then error problem
	end try
	set switched to false
	set trouble to ""
	try
		set switched to my switchGroup(target, win of tabsNow)
	on error problem
		set trouble to problem
	end try
	-- Before anything else that can fail: the tab is closed by now.
	my openAgain(link)
	if trouble is not "" then my writeLog("couldn't switch groups: " & trouble)
	if switched then
		my writeLog(hostOf(link) & " to " & groupName)
	else
		my writeLog(hostOf(link) & " stayed: " & groupName & " didn't show")
	end if
end sortTab

-- Orion can close a tab and still report an error. When it won't say which, a
-- link opened twice beats one that is lost.
on tabGone(tabsThen)
	try
		return (count of my tabsOf(win of tabsThen)) < (count of urls of tabsThen)
	end try
	return true
end tabGone

-- Presses the group's shortcut once Orion takes keys. True when the window's
-- tabs changed.
on switchGroup(target, windowID)
	my bringForward()
	repeat 100 times
		if my readyForKeys() then exit repeat
		delay 0.03
	end repeat
	set tabsThen to my tabsOf(windowID)
	-- Without the window, the keys would go to another one.
	if tabsThen is missing value or not my readyForKeys() then return false
	my pressKeys(keyCode of target, carbonModifiers of target)
	repeat 50 times
		set tabsNow to my tabsOf(windowID)
		if tabsNow is not missing value and tabsNow is not tabsThen then return true
		delay 0.02
	end repeat
	return false
end switchGroup

-- The window that gained a tab since, with the tab's position, or missing value.
-- Not only the front one: Orion can list a hidden window ahead of it.
on newTab(windowsThen, windowsNow)
	repeat with w in windowsNow
		repeat with old in windowsThen
			set n to my addedTab(contents of old, contents of w)
			if n > 0 then return {win:win of w, urls:urls of w, position:n}
		end repeat
	end repeat
	return missing value
end newTab

-- Missing value when the window has gone.
on tabsOf(windowID)
	repeat with w in my allTabs()
		if win of w is windowID then return urls of w
	end repeat
	return missing value
end tabsOf

-- The position of the one tab tabsNow has and tabsThen lacks, or 0 when that
-- isn't the only difference between them.
on addedTab(tabsThen, tabsNow)
	if win of tabsThen is not win of tabsNow then return 0
	set oldURLs to urls of tabsThen
	set newURLs to urls of tabsNow
	if (count of newURLs) is not (count of oldURLs) + 1 then return 0
	considering case
		set n to 1
		repeat while n ≤ (count of oldURLs)
			if item n of newURLs is not item n of oldURLs then exit repeat
			set n to n + 1
		end repeat
		repeat with i from n to count of oldURLs
			if item (i + 1) of newURLs is not item i of oldURLs then return 0
		end repeat
	end considering
	return n
end addedTab

on isWeb(link)
	if link is missing value then return false
	return link starts with "https://" or link starts with "http://"
end isWeb

-- Rules ------------------------------------------------------------------------

on hostOf(link)
	set theURL to current application's NSURL's URLWithString:link
	if theURL is missing value or theURL's |host|() is missing value then return ""
	return theURL's |host|() as text
end hostOf

-- The group of the first rule that matches link, or missing value.
on groupFor(link)
	set theHost to hostOf(link)
	set thePath to ""
	if theHost is not "" then set thePath to ((current application's NSURL's URLWithString:link)'s |path|()) as text
	set rules to current application's NSString's stringWithContentsOfFile:(my rulesFile) encoding:(current application's NSUTF8StringEncoding) |error|:(missing value)
	if rules is missing value then error "can't read " & my rulesFile
	repeat with theLine in paragraphs of (rules as text)
		set theLine to trimmed(contents of theLine)
		set colon to offset of ":" in theLine
		if theLine does not start with "#" and colon > 1 then
			set site to trimmed(text (colon + 1) thru -1 of (theLine & " "))
			if siteMatches(site, theHost, thePath) then return trimmed(text 1 thru (colon - 1) of theLine)
		end if
	end repeat
	return missing value
end groupFor

-- A site matches its subdomains too, and with a path, that path and below it.
on siteMatches(site, theHost, thePath)
	if site is "" or theHost is "" then return false
	if site is "*" then return true
	set sitePath to ""
	if site is "/" then return false
	if site ends with "/" then set site to text 1 thru -2 of site
	set slash to offset of "/" in site
	if slash > 1 then
		set sitePath to text slash thru -1 of site
		set site to text 1 thru (slash - 1) of site
	end if
	if theHost is not site and theHost does not end with ("." & site) then return false
	return sitePath is "" or thePath is sitePath or thePath starts with (sitePath & "/")
end siteMatches

on trimmed(someText)
	set spaces to current application's NSCharacterSet's whitespaceCharacterSet()
	return ((current application's NSString's stringWithString:someText)'s stringByTrimmingCharactersInSet:spaces) as text
end trimmed

-- Orion's data files -----------------------------------------------------------

on readPlist(filePath)
	-- Orion doesn't write browser_state.plist atomically, so a read can land in
	-- the middle of a write.
	repeat 3 times
		set theData to current application's NSData's dataWithContentsOfFile:filePath
		if theData is not missing value then
			set contentsRead to current application's NSPropertyListSerialization's propertyListWithData:theData options:0 format:(missing value) |error|:(missing value)
			if contentsRead is not missing value then return contentsRead
		end if
		delay 0.05
	end repeat
	return missing value
end readPlist

on isA(x, className)
	return (x's isKindOfClass:(current application's NSClassFromString(className))) as boolean
end isA

on savedGroup(groupName)
	set saved to readPlist((my orionData) & ".local_named_windows.plist")
	if saved is missing value then return missing value
	return findGroup(saved, missing value, groupName)
end savedGroup

-- A group's name and shortcut sit in one dictionary, its ID there or in one
-- around it.
on findGroup(x, idSoFar, groupName)
	if isA(x, "NSDictionary") then
		if (x's objectForKey:"namedWindowID") is not missing value then set idSoFar to (x's objectForKey:"namedWindowID") as text
		set theName to x's objectForKey:"name"
		if theName is not missing value and (theName as text) is groupName and idSoFar is not missing value then
			set theKeys to shortcutOf(x's objectForKey:"shortcutInfo")
			if theKeys is not missing value then return {groupID:idSoFar} & theKeys
		end if
		set x to x's allValues()
	end if
	if isA(x, "NSArray") then
		repeat with i from 0 to ((x's |count|()) as integer) - 1
			set found to findGroup(x's objectAtIndex:i, idSoFar, groupName)
			if found is not missing value then return found
		end repeat
	end if
	return missing value
end findGroup

-- shortcutInfo is JSON text: {"carbonKeyCode":18,"carbonModifiers":2560}
on shortcutOf(info)
	if info is missing value or not isA(info, "NSString") then return missing value
	set theData to info's dataUsingEncoding:(current application's NSUTF8StringEncoding)
	set parsed to current application's NSJSONSerialization's JSONObjectWithData:theData options:0 |error|:(missing value)
	if parsed is missing value or not isA(parsed, "NSDictionary") then return missing value
	set theCode to parsed's objectForKey:"carbonKeyCode"
	set theModifiers to parsed's objectForKey:"carbonModifiers"
	if theCode is missing value or theModifiers is missing value then return missing value
	if not isA(theCode, "NSNumber") or not isA(theModifiers, "NSNumber") then return missing value
	try
		set theCode to theCode as integer
		set theModifiers to theModifiers as integer
	on error
		return missing value
	end try
	if theCode < 0 or theCode > 127 then return missing value
	-- Only the four pressKeys knows, and at least one: a bare key would type
	-- into the page.
	set unknown to theModifiers
	repeat with bit in {4096, 2048, 512, 256}
		if unknown ≥ bit then set unknown to unknown - bit
	end repeat
	if theModifiers is 0 or unknown is not 0 then return missing value
	return {keyCode:theCode, carbonModifiers:theModifiers}
end shortcutOf

-- The group showing, as far as Orion has saved it: missing value when there is
-- more than one window, since nothing says which of them is in front, or when
-- the file doesn't say whether the window is private.
on browserState()
	set state to {hasPrivate:false, activeID:missing value}
	set saved to readPlist((my orionData) & "browser_state.plist")
	if saved is missing value or not isA(saved, "NSArray") then return state
	set n to (saved's |count|()) as integer
	repeat with i from 0 to n - 1
		set w to saved's objectAtIndex:i
		if isA(w, "NSDictionary") then
			set isPrivate to w's objectForKey:"isPrivate"
			set known to isPrivate is not missing value and isA(isPrivate, "NSNumber")
			if known and (isPrivate as boolean) then set hasPrivate of state to true
			-- Orion 1.1.4 calls it namedWindowID, later ones activeNamedWindowID.
			repeat with keyName in {"namedWindowID", "activeNamedWindowID"}
				set theID to w's objectForKey:(contents of keyName)
				if n is 1 and known and theID is not missing value and isA(theID, "NSString") and (theID as text) is not "" then set activeID of state to theID as text
			end repeat
		end if
	end repeat
	return state
end browserState

-- Orion and the keyboard ---------------------------------------------------------
--
-- Safari's scripting uses the same codes for windows, tabs and addresses, and
-- is on every Mac, so the build doesn't need Orion installed.

on orionRunning()
	return ((current application's NSRunningApplication's runningApplicationsWithBundleIdentifier:orionID)'s |count|()) as integer > 0
end orionRunning

on previewShowing()
	with timeout of 2 seconds
		tell application "System Events" to tell (first process whose bundle identifier is orionID)
			repeat with i from 1 to count of windows
				-- A window can go while it is being looked at. One too busy to
				-- answer is another matter: that isn't having no identifier.
				try
					set theSubrole to subrole of window i
					set theID to missing value
					try
						set theID to value of attribute "AXIdentifier" of window i
					on error problem number code
						if code is -1712 then error problem number code
					end try
					if my isPreview(theID, theSubrole) then return true
				on error problem number code
					if code is -1712 then error problem number code
				end try
			end repeat
		end tell
	end timeout
	return false
end previewShowing

-- Orion 1.1.6 gives its browser windows an identifier and its previews none.
on isPreview(theID, theSubrole)
	return (theID is missing value or theID is "") and theSubrole is "AXStandardWindow"
end isPreview

-- Every window's ID and tabs, leaving out windows that have none to read.
on allTabs()
	using terms from application "Safari"
		with timeout of 2 seconds
			tell application id orionID
				repeat 3 times
					set theIDs to id of windows
					set found to {}
					set trouble to "the windows keep changing"
					repeat with i from 1 to count of theIDs
						try
							set theURLs to URL of tabs of window i
							set end of found to {win:item i of theIDs, urls:theURLs}
						on error problem number code
							if code is -1712 then error problem number code
							set trouble to problem
						end try
					end repeat
					-- The order can change midway, when another window comes forward.
					if (id of windows) is theIDs and (found is not {} or theIDs is {}) then return found
				end repeat
			end tell
		end timeout
	end using terms from
	error "can't read Orion's tabs: " & trouble
end allTabs

-- False, with nothing closed, when tab n is no longer the one to move.
on closeTab(windowID, n, link)
	using terms from application "Safari"
		tell application id orionID
			repeat 3 times
				set spot to 0
				set theIDs to id of windows
				repeat with i from 1 to count of theIDs
					if item i of theIDs is windowID then set spot to i
				end repeat
				if spot is 0 then return false
				considering case
					set same to (count of tabs of window spot) ≥ n and URL of tab n of window spot is link
				end considering
				-- The order changes as the window comes forward, so look again.
				if id of window spot is windowID then
					if not same then return false
					-- A page can hold a close up by asking whether to leave it.
					with timeout of 5 seconds
						close tab n of window spot
					end timeout
					return true
				end if
			end repeat
		end tell
	end using terms from
	return false
end closeTab

on bringForward()
	tell application id orionID to activate
end bringForward

-- Orion is in front with a window that takes keys, and neither Control nor
-- Command is held: with Control, a group's shortcut is Amethyst's key for
-- throwing the window to another Space.
on readyForKeys()
	set held to (current application's NSEvent's modifierFlags()) as integer
	if held div 262144 mod 2 is 1 or held div 1048576 mod 2 is 1 then return false
	try
		tell application "System Events" to tell (first process whose bundle identifier is orionID)
			return frontmost and (value of attribute "AXFocusedWindow" is not missing value)
		end tell
	on error number code
		if code is in {-25211, -1743} then error "no permission to press keys" number code
		return false
	end try
end readyForKeys

-- Carbon's modifier bits: command 256, shift 512, option 2048, control 4096.
on pressKeys(theCode, bits)
	tell application "System Events"
		set held to {}
		if bits div 256 mod 2 is 1 then set end of held to command down
		if bits div 512 mod 2 is 1 then set end of held to shift down
		if bits div 2048 mod 2 is 1 then set end of held to option down
		if bits div 4096 mod 2 is 1 then set end of held to control down
		key code theCode using held
	end tell
end pressKeys

on openAgain(link)
	try
		do shell script "/usr/bin/open -b " & quoted form of orionID & " " & quoted form of link
	on error problem
		-- The only place a whole address is logged: the tab is closed by now.
		my writeLog("couldn't reopen " & link & ": " & problem)
	end try
end openAgain

-- Readable by its owner only. Never fails: nothing it says is worth stopping for.
on writeLog(message)
	try
		do shell script "umask 077; f=" & quoted form of my logFile & "; mkdir -p \"$(dirname \"$f\")\"; printf '%s %s\\n' \"$(date '+%Y-%m-%d %H:%M:%S')\" " & quoted form of message & " >> \"$f\""
	end try
end writeLog
