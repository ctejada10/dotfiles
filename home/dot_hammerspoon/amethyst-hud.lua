-- amethyst-hud: gives each Space its Amethyst layout and shows the layout HUD.
--
-- Amethyst has no way to say which layout is on. Every layout here is a
-- custom one that writes each arrangement to Amethyst's log as
-- `amethyst-hud {"layout":…,"x":…,"y":…,"w":…,"h":…}`, and Amethyst runs from
-- the LaunchAgent com.carlosetejada.amethyst with that log in
-- ~/Library/Logs/amethyst.log. This reads it as it grows.
--
-- Each Space has a default layout per screen: the laptop's own, or any other
-- (the Sony, always in clamshell). The first time Hammerspoon ever sees a
-- Space it sets that default, and once Amethyst reports it, records it in
-- hs.settings; after that it never sets a layout for that Space again.
-- Amethyst remembers each Space's layout itself, across switches and
-- restarts, so a layout changed by hand stays. A change within a Space shows
-- the HUD. For a moment after a Space switch the log is ignored: Amethyst's
-- lines for the old Space can land after macOS already reports the new one.
-- Then, on a Space not yet set, Hammerspoon asks Amethyst to re-tile, so it
-- reports the Space's layout.
--
-- Amethyst re-tiles when a window closes only if macOS says it was
-- destroyed. Electron apps such as Beeper hide a window on close instead, so
-- its slot stayed empty. Any window that's destroyed or stops being visible
-- has Hammerspoon ask Amethyst to re-tile.
--
-- ⌥⌃I asks Amethyst to re-tile the focused Space and shows the layout it
-- reports, so the HUD never depends on what Hammerspoon last caught in the
-- log (a Space's report often lands in the pause and is dropped). Pressed in
-- the pause, it waits for the pause to end; with no window to tile, or no
-- answer in half a second, it shows the last layout seen or the Space's
-- default. ⌥⌃/ restarts Amethyst with its log on. Every HUD shown is a line
-- in Hammerspoon's console.

local M = {}

-- Layouts by Space number, in Mission Control order (full-screen apps not
-- counted). Spaces past the list are left alone.
M.defaults = {
    laptop = { "center", "grid", "tall-left", "tall-left", "float" },
    external = { "center", "bsp-left", "tall-left", "tall-left", "float" },
}

-- Each layout's select key in ~/.amethyst.yml, with ⌥⌃, and its
-- reevaluate-windows key, which re-tiles without changing a layout.
local MODS = { "ctrl", "alt" }
local KEYS = { center = "d", grid = "v", ["bsp-left"] = "b", ["tall-left"] = "t", float = "f" }
local RETILE = ","

local LOG = os.getenv("HOME") .. "/Library/Logs/amethyst.log"
local LOG_LIMIT = 20 * 1024 * 1024
local AGENT = "com.carlosetejada.amethyst"
local HUD_NOTE = "com.carlosetejada.layout-hud.show"
-- v2: the first record also held Spaces marked set when their key press was
-- lost, such as the Sony's Space 3, so every Space gets its default once more.
local SEEDED = "amethystHud.seeded.v2"
-- Seconds the log is ignored after a Space switch.
local SETTLE = 0.6
-- Seconds to wait after a window goes before re-tiling, so a burst of them
-- re-tiles once.
local RETILE_DELAY = 0.3

local log = hs.logger.new("amethystHud", "info")
local seeded = hs.settings.get(SEEDED) or {} -- "laptop:2" -> true once set
local current = {} -- space id -> the layout Amethyst last reported there
local pending = {} -- space id -> the layout just asked of Amethyst
local settleUntil = 0
-- The ⌥⌃I press waiting for a report, as { id = space id }; a new press or
-- a Space or screen change replaces it.
local showNext

local function uid()
    return hs.execute("/usr/bin/id -u"):gsub("%s+", "")
end

local function showHud(layout)
    if not layout then return end
    log.i("HUD: " .. layout)
    hs.distributednotifications.post(HUD_NOTE, layout)
end

local function profile(screen)
    return (screen:name() or ""):match("Built%-in") and "laptop" or "external"
end

local function spaceNumber(screen, spaceID)
    local number = 0
    for _, id in ipairs(hs.spaces.spacesForScreen(screen) or {}) do
        if hs.spaces.spaceType(id) == "user" then
            number = number + 1
            if id == spaceID then return number end
        end
    end
end

-- The active Space on a screen, its key in the seeded table, and its default.
local function slot(screen)
    local id = hs.spaces.activeSpaceOnScreen(screen)
    local number = id and spaceNumber(screen, id)
    if not number then return id end
    local key = profile(screen) .. ":" .. number
    return id, key, (M.defaults[profile(screen)] or {})[number]
end

local function seed(key)
    seeded[key] = true
    hs.settings.set(SEEDED, seeded)
end

-- Earlier records, retired.
hs.settings.clear("amethystHud.spaceLayouts")
hs.settings.clear("amethystHud.seeded")

-- The screen a reported frame is on.
local function screenFor(frame)
    local cx, cy = frame.x + frame.w / 2, frame.y + frame.h / 2
    for _, screen in ipairs(hs.screen.allScreens()) do
        local f = screen:fullFrame()
        if cx >= f.x and cx < f.x + f.w and cy >= f.y and cy < f.y + f.h then return screen end
    end
    return hs.screen.mainScreen()
end

local function focusedOn(screen)
    local window = hs.window.focusedWindow()
    local on = window and window:screen()
    return on ~= nil and on:getUUID() == screen:getUUID()
end

local function retile()
    hs.eventtap.keyStroke(MODS, RETILE, 20000)
end

local function onReport(report)
    if not KEYS[report.layout] then return end
    if hs.timer.secondsSinceEpoch() < settleUntil then return end
    local screen = screenFor(report)
    local id, key, want = slot(screen)
    if not id then return end
    local before = current[id]
    current[id] = report.layout
    local asked = showNext ~= nil and showNext.id == id
    if asked then
        showNext = nil
        showHud(report.layout)
    end

    if pending[id] then
        if report.layout == pending[id] then
            pending[id] = nil
            if key then seed(key) end
        end
        return
    end

    if key and not seeded[key] then
        if not want or report.layout == want then
            seed(key)
        elseif focusedOn(screen) then
            -- A select key toggles back when its layout is already on, so it
            -- is pressed only when Amethyst reports another one. The Space
            -- counts as set once Amethyst reports the new layout; a press
            -- that's lost is tried again on the next report.
            pending[id] = want
            log.i(string.format("%s: %s -> %s", key, report.layout, want))
            hs.eventtap.keyStroke(MODS, KEYS[want], 20000)
            hs.timer.doAfter(2, function()
                if pending[id] == want then pending[id] = nil end
            end)
        end
        return
    end

    if not asked and before and report.layout ~= before then showHud(report.layout) end
end

-- Lines come in chunks that can end mid-line.
local buffer = ""
local function onOutput(_, out)
    buffer = buffer .. (out or "")
    while true do
        local line, rest = buffer:match("^(.-)\n(.*)$")
        if not line then break end
        buffer = rest
        -- Only the layouts' own lines: decoding anything else makes
        -- Hammerspoon log a JSON error for every other line of the log.
        local json = line:match("amethyst%-hud (%b{})")
        if json then
            local ok, report = pcall(hs.json.decode, json)
            if ok and type(report) == "table" then onReport(report) end
        end
    end
    return true
end

local function follow()
    if M.tail and M.tail:isRunning() then return end
    if not hs.fs.attributes(LOG) then io.open(LOG, "a"):close() end
    M.tail = hs.task.new("/usr/bin/tail", function() hs.timer.doAfter(2, follow) end, onOutput, { "-n", "0", "-F", LOG })
    M.tail:start()
end

-- Amethyst started any other way (Sparkle's relaunch, its own menu, a login
-- item) has no log, so it goes and the LaunchAgent starts it again.
local function restartAmethyst()
    hs.execute(string.format("/bin/launchctl kickstart -k gui/%s/%s", uid(), AGENT))
end

local function checkAmethyst(app)
    app = app or hs.application.get("com.amethyst.Amethyst")
    if not app then return end
    local args = hs.execute("/bin/ps -o args= -p " .. app:pid())
    if not args:find("%-%-log") then
        log.i("Amethyst is running without its log; restarting it from its LaunchAgent")
        app:kill()
        hs.timer.doAfter(1, restartAmethyst)
    end
end

M.appWatcher = hs.application.watcher.new(function(_, event, app)
    if event == hs.application.watcher.launched and app and app:bundleID() == "com.amethyst.Amethyst" then
        hs.timer.doAfter(1, function() checkAmethyst(app) end)
    end
end):start()

-- After the pause, a Space not yet set is asked for its layout: Amethyst's
-- lines for it came during the pause, and nothing may re-tile it after.
local function askUnseeded()
    local screen = hs.screen.mainScreen()
    local _, key, want = slot(screen)
    if key and want and not seeded[key] and focusedOn(screen) then retile() end
end

M.spaceWatcher = hs.spaces.watcher.new(function()
    showNext = nil
    settleUntil = hs.timer.secondsSinceEpoch() + SETTLE
    hs.timer.doAfter(SETTLE + 0.05, askUnseeded)
end):start()

-- A screen plugged in or out: its Spaces are other Spaces.
M.screenWatcher = hs.screen.watcher.new(function()
    pending, current, showNext = {}, {}, nil
    settleUntil = hs.timer.secondsSinceEpoch() + SETTLE
end):start()

M.retileTimer = hs.timer.delayed.new(RETILE_DELAY, retile)
M.windowFilter = hs.window.filter.new()
M.windowFilter:subscribe({ hs.window.filter.windowDestroyed, hs.window.filter.windowNotVisible }, function()
    M.retileTimer:start()
end)

M.trim = hs.timer.doEvery(600, function()
    local size = hs.fs.attributes(LOG, "size")
    if size and size > LOG_LIMIT then io.open(LOG, "w"):close() end
end)

local function requestHud()
    local wait = settleUntil - hs.timer.secondsSinceEpoch()
    if wait > 0 then
        hs.timer.doAfter(wait + 0.05, requestHud)
        return
    end
    local screen = hs.screen.mainScreen()
    local id, _, want = slot(screen)
    if not id or not focusedOn(screen) then
        return showHud(id and current[id] or want)
    end
    local request = { id = id }
    showNext = request
    retile()
    hs.timer.doAfter(0.5, function()
        if showNext == request then
            showNext = nil
            showHud(current[id] or want)
        end
    end)
end

M.showKey = hs.hotkey.bind(MODS, "i", requestHud)
M.restartKey = hs.hotkey.bind(MODS, "/", function()
    pending, current = {}, {}
    restartAmethyst()
end)

follow()
checkAmethyst()

return M
