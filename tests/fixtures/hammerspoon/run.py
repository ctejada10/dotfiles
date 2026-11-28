# Runs each scenario in scenarios.lua against amethyst-hud.lua, in a fresh Lua
# with the mocked Hammerspoon in mock.lua, and prints one tab-separated line
# per scenario: ok or FAIL, its name, and for a failure what the HUD was
# asked to show against what it should have been.
#
#   uv run --no-project --with lupa==2.8 python3 -I run.py DIR_OF_AMETHYST_HUD_LUA
import os
import sys

from lupa import LuaRuntime

here = os.path.dirname(os.path.abspath(__file__))
path = f'package.path = "{here}/?.lua;{sys.argv[1]}/?.lua;" .. package.path'
names = sorted(LuaRuntime().execute(path + '; return (require("scenarios"))').keys())
for name in names:
    lua = LuaRuntime()
    got, want = lua.execute(path + f'''
        dofile("{here}/mock.lua")
        require("amethyst-hud")
        return (require("scenarios"))[{name!r}]()''')
    print("ok" if got == want else "FAIL", name, f"got {got!r}, want {want!r}", sep="\t")
