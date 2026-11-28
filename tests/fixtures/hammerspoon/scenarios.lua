-- Each scenario returns what the HUD was asked to show and what it should
-- have been. T is the mock in mock.lua.
local S = {}
local function posts() local p = T.posts; T.posts = {}; return table.concat(p, ",") end
local function keys() local k = table.concat(T.keys, ""); T.keys = {}; return k end

-- ⌥⌃I

S["the key shows the layout Amethyst reports"] = function()
    T.press("t"); T.advance(1); posts()
    T.hotkeys.i(); T.advance(1)
    return posts(), "tall-left"
end
S["the key shows the layout that's on when none was seen"] = function()
    T.layout[2] = "float" -- changed by hand in an earlier session
    T.hotkeys.i(); T.advance(1)
    return posts(), "float"
end
S["the key shows the layout that's on when the one seen is out of date"] = function()
    T.advance(1); T.switchSpace(3); T.advance(2); T.switchSpace(2); T.advance(2); posts()
    T.switchSpace(3); T.advance(0.3); T.press("f"); T.advance(2) -- changed in the pause
    posts(); T.hotkeys.i(); T.advance(1)
    return posts(), "float"
end
S["the key in the pause after a switch waits for it to end"] = function()
    T.advance(1); T.layout[3] = "float"; posts()
    T.switchSpace(3, true); T.advance(0.1)
    T.hotkeys.i(); T.advance(2)
    return posts(), "float"
end
S["the key and a change in the pause show the HUD once"] = function()
    T.advance(1); T.switchSpace(3); T.advance(2); T.switchSpace(2); T.advance(2); posts()
    T.switchSpace(3); T.advance(0.1); T.press("f"); T.hotkeys.i(); T.advance(2)
    return posts(), "float"
end
S["the key on a Space with no window shows its default"] = function()
    T.hasWindow = false
    T.hotkeys.i(); T.advance(1)
    return posts(), "grid"
end
S["the key re-tiles once per press, and only then"] = function()
    T.advance(1); T.switchSpace(3); T.advance(2); T.switchSpace(2); T.advance(2); keys()
    T.hotkeys.i(); T.advance(1)
    return keys(), ","
end

S["a second press isn't cut short by the first one's wait"] = function()
    T.press("v"); T.advance(1); posts()
    T.loseNext = true; T.hotkeys.i(); T.advance(0.4)
    T.delay = 0.2; T.layout[2] = "float"; T.hotkeys.i(); T.advance(2)
    return posts(), "float"
end
S["the key, then a switch before Amethyst answers, shows nothing stale"] = function()
    T.press("v"); T.advance(1); posts()
    T.hotkeys.i(); T.advance(0.01); T.switchSpace(3); T.advance(2)
    return posts(), ""
end

-- Unchanged

S["Space switches and a start press nothing"] = function()
    T.advance(1); T.switchSpace(3, true); T.advance(2); T.switchSpace(2, true); T.advance(2)
    T.screenCallback(); T.advance(2)
    return keys(), ""
end
S["changes by hand show once each"] = function()
    T.press("t"); T.advance(1); posts()
    T.press("v"); T.advance(1); T.press("d"); T.advance(1)
    return posts(), "grid,center"
end
S["a re-tile alone shows nothing"] = function()
    T.press("t"); T.advance(1); posts()
    T.windowGone(); T.advance(1)
    return posts(), ""
end
S["a new Space gets its default once, with no HUD"] = function()
    T.advance(1); posts(); keys()
    hs.settings.store["amethystHud.seeded.v2"]["laptop:4"] = nil
    T.layout[4] = "center" -- Amethyst's first layout
    T.switchSpace(4, true); T.advance(2)
    local first = keys() .. "/" .. T.layout[4] .. "/" .. posts()
    T.switchSpace(2); T.advance(2); T.switchSpace(4); T.advance(2)
    return first .. "|" .. keys(), ",t/tall-left/|"
end
return S
