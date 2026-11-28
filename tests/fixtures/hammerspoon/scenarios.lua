-- Each scenario returns what the HUD was asked to show and what it should have been.
local S = {}
local function posts() local p = T.posts; T.posts = {}; return table.concat(p, ",") end

S["first change after a Space switch shows the HUD"] = function()
    T.advance(1); posts()
    T.switchSpace(3, true); T.advance(1.5)
    local quiet = posts()
    T.press("f"); T.advance(0.5)
    return quiet .. "|" .. posts(), "|float"
end
S["first change after a screen change shows the HUD"] = function()
    T.press("v"); T.advance(1); T.press("b"); T.advance(1); posts()
    T.screenCallback(); T.advance(0.2); T.report("bsp-left"); T.advance(1.5)
    local quiet = posts()
    T.press("t"); T.advance(0.5)
    return quiet .. "|" .. posts(), "|tall-left"
end
S["the key shows the layout that's on, not the default"] = function()
    -- A screen change with no window focused: the layout isn't known after it.
    T.hasWindow = false; T.screenCallback(); T.advance(1.5)
    T.layout[2] = "float"; T.hasWindow = true -- changed by hand earlier
    T.hotkeys.i(); T.advance(1)
    return posts(), "float"
end
S["the key shows a known layout at once"] = function()
    T.press("t"); T.advance(1); posts()
    T.hotkeys.i()
    return posts(), "tall-left"
end
S["the key on a Space with no window shows its default"] = function()
    T.hasWindow = false
    T.hotkeys.i(); T.advance(1)
    return posts(), "grid"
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
S["first change after Hammerspoon starts shows the HUD"] = function()
    T.advance(1.5)
    local quiet = posts()
    T.press("t"); T.advance(0.5)
    return quiet .. "|" .. posts(), "|tall-left"
end
S["a new Space gets its default once, with no HUD"] = function()
    T.advance(1); posts(); T.keys = {}
    hs.settings.store["amethystHud.seeded.v2"]["laptop:4"] = nil
    T.layout[4] = "center" -- Amethyst's first layout
    T.switchSpace(4, true); T.advance(2)
    -- Layout keys only: a re-tile (",") after each switch is expected.
    local function layoutKeys() return (table.concat(T.keys, ""):gsub(",", "")) end
    local first = layoutKeys() .. "/" .. T.layout[4] .. "/" .. posts()
    T.keys = {}; T.switchSpace(2); T.advance(2); T.switchSpace(4); T.advance(2)
    return first .. "|" .. layoutKeys(), "t/tall-left/|"
end
S["the key right after a Space switch shows the layout that's on"] = function()
    T.advance(1); T.layout[3] = "float"; posts()
    T.switchSpace(3, true); T.advance(0.1)
    T.hotkeys.i(); T.advance(2)
    return posts(), "float"
end
S["a change during the pause after a switch is caught"] = function()
    T.advance(1); T.switchSpace(3); T.advance(2); T.switchSpace(2); T.advance(2); posts()
    T.switchSpace(3); T.advance(0.3); T.press("f"); T.advance(2)
    posts(); T.hotkeys.i()
    return posts(), "float"
end
S["the key and a change in the pause show the HUD once"] = function()
    T.advance(1); T.switchSpace(3); T.advance(2); T.switchSpace(2); T.advance(2); posts()
    T.switchSpace(3); T.advance(0.1); T.press("f"); T.hotkeys.i(); T.advance(2)
    return posts(), "float"
end
S["the key just after the pause waits for Amethyst's report"] = function()
    T.advance(1); T.switchSpace(3); T.advance(2); T.switchSpace(2); T.advance(2); posts()
    T.switchSpace(3); T.advance(0.3); T.press("f"); T.advance(0.32); T.hotkeys.i(); T.advance(2)
    return posts(), "float"
end
return S
