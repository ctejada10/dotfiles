-- amethyst-hud: gives each Space its Amethyst layout and shows the layout HUD.
--
-- Amethyst has no way to say which layout is on. Every layout here is a
-- custom one that writes each arrangement to Amethyst's log as
-- `amethyst-hud {"layout":…,"x":…,"y":…,"w":…,"h":…}`, and Amethyst runs from
-- the LaunchAgent com.carlosetejada.amethyst with that log in
-- ~/Library/Logs/amethyst.log. This reads it as it grows.
--
-- Each Space has a default layout per screen: the laptop's own, or any other
-- (the Sony, always in clamshell). Amethyst keeps a layout per screen and
-- Space, and only in memory: it saves them only when it quits cleanly, and
-- ~/.amethyst.yml has it start empty instead of restoring that copy. So the
-- first time Hammerspoon sees a Space on a screen while this Amethyst runs,
-- it sets that Space's default, and once Amethyst reports it, records the
-- pair; after that it leaves the pair alone, so a layout changed by hand
-- stays until Amethyst restarts. A Space moved to another screen, as when
-- the Sony is unplugged, is a new pair and gets that screen's default. A
-- change within a Space shows the HUD. For a moment after a Space switch the
-- log is ignored: Amethyst's lines for the old Space can land after macOS
-- already reports the new one.
-- Then, on a Space not yet set, Hammerspoon asks Amethyst to re-tile, so it
-- reports the Space's layout.
--
-- Amethyst re-tiles when a window closes only if macOS says it was
-- destroyed. Electron apps such as Beeper hide a window on close instead, so
-- its slot stayed empty. Any window that's destroyed or stops being visible
-- has Hammerspoon ask Amethyst to re-tile.
--
-- ⌥⌃I shows the HUD on request and ⌥⌃/ restarts Amethyst with its log on.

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
-- The screen and Space pairs set while one Amethyst process runs:
-- { pid = …, spaces = { ["<screen uuid>:<space id>"] = true } }.
local SEEDED = "amethystHud.seeded.v3"
-- Seconds the log is ignored after a Space switch, and after a screen is
-- plugged in or out, which macOS takes a few seconds to settle.
local SETTLE = 0.6
local SCREEN_SETTLE = 3
-- Seconds to wait after a window goes before re-tiling, so a burst of them
-- re-tiles once.
local RETILE_DELAY = 0.3

local log = hs.logger.new("amethystHud", "info")
local seeded = {} -- "<screen uuid>:<space id>" -> true once set
local current = {} -- space id -> the layout Amethyst last reported there
local pending = {} -- space id -> the layout just asked of Amethyst
local settleUntil = 0

local function uid()
    return hs.execute("/usr/bin/id -u"):gsub("%s+", "")
end

local function showHud(layout)
    if layout then hs.distributednotifications.post(HUD_NOTE, layout) end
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
    local key = screen:getUUID() .. ":" .. id
    return id, key, (M.defaults[profile(screen)] or {})[number]
end

local function amethystPid()
    local app = hs.application.get("com.amethyst.Amethyst")
    return app and app:pid()
end

local function seed(key)
    seeded[key] = true
    hs.settings.set(SEEDED, { pid = amethystPid(), spaces = seeded })
end

-- A record from the Amethyst still running survives a Hammerspoon reload;
-- one from an earlier Amethyst describes layouts it no longer has.
local function loadSeeded()
    local record = hs.settings.get(SEEDED)
    local pid = amethystPid()
    seeded = (record and pid and record.pid == pid and record.spaces) or {}
end

-- Earlier records, retired: they were keyed by Space number alone and
-- outlived the Amethyst that had the layouts.
hs.settings.clear("amethystHud.spaceLayouts")
hs.settings.clear("amethystHud.seeded")
hs.settings.clear("amethystHud.seeded.v2")
loadSeeded()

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

    if before and report.layout ~= before then showHud(report.layout) end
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

-- After the pause, a Space not yet set is asked for its layout: Amethyst's
-- lines for it came during the pause, and nothing may re-tile it after.
local function askUnseeded()
    if hs.timer.secondsSinceEpoch() < settleUntil then return end
    local screen = hs.screen.mainScreen()
    if not screen then return end -- no display, as in a clamshell switch
    local _, key, want = slot(screen)
    if key and want and not seeded[key] and focusedOn(screen) then retile() end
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
    else
        -- Its first lines can come before the launch is seen, and were
        -- credited to the Amethyst before it.
        askUnseeded()
    end
end

M.appWatcher = hs.application.watcher.new(function(_, event, app)
    if event == hs.application.watcher.launched and app and app:bundleID() == "com.amethyst.Amethyst" then
        -- A new Amethyst starts with no layouts.
        seeded, pending, current = {}, {}, {}
        hs.settings.clear(SEEDED)
        hs.timer.doAfter(1, function() checkAmethyst(app) end)
    end
end):start()

M.spaceWatcher = hs.spaces.watcher.new(function()
    -- A Space switch while a screen change settles keeps the longer pause.
    settleUntil = math.max(settleUntil, hs.timer.secondsSinceEpoch() + SETTLE)
    hs.timer.doAfter(SETTLE + 0.05, askUnseeded)
end):start()

-- A screen plugged in or out: its Spaces are other Spaces, on a screen that
-- may not have had them. Once macOS settles, the focused one is asked for its
-- layout.
M.screenWatcher = hs.screen.watcher.new(function()
    pending, current = {}, {}
    settleUntil = hs.timer.secondsSinceEpoch() + SCREEN_SETTLE
    if M.screenTimer then M.screenTimer:stop() end
    M.screenTimer = hs.timer.doAfter(SCREEN_SETTLE + 0.05, askUnseeded)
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

M.showKey = hs.hotkey.bind(MODS, "i", function()
    local id, _, want = slot(hs.screen.mainScreen())
    showHud(id and current[id] or want)
end)
M.restartKey = hs.hotkey.bind(MODS, "/", function()
    pending, current = {}, {}
    restartAmethyst()
end)

follow()
checkAmethyst()

return M
