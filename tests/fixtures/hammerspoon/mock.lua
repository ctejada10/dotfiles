-- A mocked Hammerspoon with a fake clock and a fake Amethyst, enough to run
-- amethyst-hud.lua. Amethyst answers a select key by switching the focused
-- Space's layout and a re-tile key by reporting it again, each 50 ms later.
local T = { now = 1000, timers = {}, posts = {}, keys = {}, logs = {} }
_G.T = T

local screen = { name = function() return "Built-in Retina Display" end,
    getUUID = function() return "S1" end,
    fullFrame = function() return { x = 0, y = 0, w = 1512, h = 982 } end }
T.space = 2 -- the active Space's id; ids 1..5 are user Spaces 1..5
T.layout = { [1] = "center", [2] = "grid", [3] = "tall-left", [4] = "tall-left", [5] = "float" }
T.hasWindow = true

local function at(delay, fn) table.insert(T.timers, { t = T.now + delay, fn = fn, live = true }); return T.timers[#T.timers] end

function T.advance(seconds)
    local stop = T.now + seconds
    while true do
        table.sort(T.timers, function(a, b) return a.t < b.t end)
        local next = T.timers[1]
        if not next or next.t > stop then break end
        table.remove(T.timers, 1)
        T.now = next.t
        if next.live then next.fn() end
    end
    T.now = stop
end

function T.report(layout)
    T.onOutput(nil, 'Amethyst ... amethyst-hud {"layout":"' .. layout .. '","x":100,"y":100,"w":800,"h":600}\n')
end

local byKey = { d = "center", v = "grid", b = "bsp-left", t = "tall-left", f = "float" }
function T.press(key) -- the user pressing an Amethyst key
    local lost = T.loseNext -- a key Amethyst never answers
    T.loseNext = false
    at(T.delay or 0.05, function()
        if lost then return end
        if byKey[key] then T.layout[T.space] = byKey[key] end
        if T.hasWindow then T.report(T.layout[T.space]) end
    end)
end

function T.switchSpace(id, lateOld)
    local old = T.space
    T.space = id
    T.spaceCallback()
    -- Amethyst re-tiles both Spaces around a switch; its lines land inside the pause.
    if lateOld then at(0.1, function() T.report(T.layout[old]) end) end
    at(0.2, function() if T.hasWindow then T.report(T.layout[id]) end end)
end

local function timerObj(delay, fn)
    return { start = function(self) if self.t then self.t.live = false end; self.t = at(delay, fn); return self end,
             stop = function(self) if self.t then self.t.live = false end end }
end

hs = {
    logger = { new = function() local l = {}; function l.i(m) table.insert(T.logs, m) end; l.w = l.i; l.e = l.i; l.d = function() end; return l end },
    settings = { store = {}, get = function(k) return hs.settings.store[k] end,
        set = function(k, v) hs.settings.store[k] = v end, clear = function(k) hs.settings.store[k] = nil end },
    execute = function(cmd) if cmd:find("id %-u") then return "501\n" end; return "Amethyst test --log x\n" end,
    distributednotifications = { post = function(name, obj) table.insert(T.posts, obj) end },
    screen = { mainScreen = function() return screen end, allScreens = function() return { screen } end,
        watcher = { new = function(fn) T.screenCallback = fn; return { start = function(s) return s end } end } },
    spaces = { spacesForScreen = function() return { 1, 2, 3, 4, 5 } end, spaceType = function() return "user" end,
        activeSpaceOnScreen = function() return T.space end,
        watcher = { new = function(fn) T.spaceCallback = fn; return { start = function(s) return s end } end } },
    timer = { secondsSinceEpoch = function() return T.now end,
        doAfter = function(d, fn) return at(d, fn) end,
        doEvery = function() return {} end,
        delayed = { new = function(d, fn) return timerObj(d, fn) end } },
    eventtap = { keyStroke = function(mods, key) table.insert(T.keys, key); T.press(key) end },
    application = { get = function() return nil end,
        watcher = { launched = 1, new = function() return { start = function(s) return s end } end } },
    window = { focusedWindow = function() return T.hasWindow and { screen = function() return screen end } or nil end,
        filter = { windowDestroyed = "d", windowNotVisible = "nv",
            new = function() return { subscribe = function(self, ev, fn) T.windowGone = fn end } end } },
    task = { new = function(_, _, out) T.onOutput = out; return { start = function() end, isRunning = function() return true end } end },
    fs = { attributes = function() return { size = 1 } end },
    json = { decode = function(s) return { layout = s:match('"layout":"([^"]+)"'), x = 100, y = 100, w = 800, h = 600 } end },
    hotkey = { bind = function(mods, key, fn) T.hotkeys = T.hotkeys or {}; T.hotkeys[key] = fn; return {} end },
}
-- Every Space was set long ago.
hs.settings.store["amethystHud.seeded.v2"] = { ["laptop:1"] = true, ["laptop:2"] = true, ["laptop:3"] = true, ["laptop:4"] = true, ["laptop:5"] = true }
return T
