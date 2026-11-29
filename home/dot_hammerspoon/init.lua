-- Hammerspoon on the laptop, from the dotfiles repo (home/dot_hammerspoon).
hs.autoLaunch(true)
hs.automaticallyCheckForUpdates(true)

amethystHud = require("amethyst-hud")

-- Hammerspoon runs the code it loaded at start, so an apply that rewrote a
-- file here changed nothing until a manual reload. Reload on any .lua change.
configWatcher = hs.pathwatcher.new(hs.configdir, function(paths)
    for _, path in ipairs(paths) do
        if path:match("%.lua$") then return hs.reload() end
    end
end):start()
