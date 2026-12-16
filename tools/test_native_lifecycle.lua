-- lua5.1 tools/test_native_lifecycle.lua (from the repository root)
-- A shown child stays shown when its parent hides, but is no longer visible.
local events, timers, visible = {}, {}, false
local function noop() end
local NW = {
  On = function(name, fn) events[name] = fn end, Money = tostring,
  db = { settings = {} }, charDB = { known = {} }, STYLE = {},
  UI = { ProfessionBackground = noop, HasAtlas = noop }, ProfSkill = function() return 1 end,
  PROF_BY_KEY = { alchemy = { kind = "craft" }, cooking = { kind = "craft" } },
  RECIPES = { alchemy = {}, cooking = {} }, CATALOG = {}, currentTradeKey = "alchemy",
}
C_Timer = { After = function(_, fn) timers[#timers+1] = fn end }
GetTime = function() return 100 end
assert(loadfile("Professions/Native.lua"))("Nodewalker", NW)
local N = NW.Native
-- Attach mock widgets to the actual page controller without building Blizzard frames.
local function bind(fn, name, value)
  for i = 1, math.huge do
    local key, old = debug.getupvalue(fn, i)
    assert(key, "missing upvalue " .. name)
    if key == name then
      if value ~= nil then debug.setupvalue(fn, i, value) end
      return old
    end
  end
end
local page = { IsShown = function() return true end, IsVisible = function() return visible end }
bind(N.Refresh, "page", page)
bind(N.Refresh, "holder", {})
bind(N.Refresh, "W").barText = { SetShown = noop }
bind(N.Refresh, "W").picker = { SetShown = noop, Refresh = noop }
bind(N.Refresh, "W").scroll = { SetPoint = noop }
bind(N.Refresh, "W").cookMode = { SetShown = noop, Refresh = noop }
local control = { SetShown = noop, SetPoint = noop, Hide = noop, Show = noop }
bind(N.Refresh, "searchBox", control)
local controls = bind(N.Refresh, "controls")
controls.leveling = { control, control }
controls.profit = { control }
controls["f:finder"] = { control }
bind(N.Refresh, "view", "profit")
local draws = 0
N.Render = function() draws = draws + 1 end
local bag = events.BAG_UPDATE_DELAYED
bag()
assert(#timers == 0, "closed profession queued bag refresh")
N.Refresh()
assert(draws == 0, "closed profession rebuilt")
visible = true
bag()
bag()
assert(#timers == 1, "bag refreshes did not coalesce")
visible = false
table.remove(timers, 1)()
assert(draws == 0, "queued refresh rebuilt after close")
visible = true
bind(N.Refresh, "view", "recipes")
bag()
assert(#timers == 0, "Blizzard's Recipes tab queued bag refresh")
N.Refresh()
assert(draws == 0, "Blizzard's Recipes tab rebuilt the addon page")
bind(N.Refresh, "view", "profit")
bag()
table.remove(timers, 1)()
assert(draws == 1, "reopened profession failed to refresh")

-- Filter out the selected fish, then all fish. Check both list and details.
local fish = { { fish = 1, selKey = "fish1" }, { fish = 2, selKey = "fish2" } }
local F = { FISH = { {}, {} }, sel = "fish2", finderItems = function() return fish end,
  W = { empty = { SetText = noop, GetText = function() return "" end } } }
F.fishDetail = function(id) F.detail("Fish", nil, tostring(id)) end
NW.FISHING, NW.currentTradeKey = F, "cooking"
bind(N.Refresh, "view", "finder")
local function checkSelection(key, title)
  N.Refresh()
  local rows = bind(N.Refresh, "rows")
  assert(F.sel == key and rows.fdetail.title == title, "stale fishing details")
end
checkSelection("fish2", "2")
fish[2] = nil
checkSelection("fish1", "1")
fish[1] = nil
checkSelection(nil, "")
print("native tab lifecycle and fishing selection tests passed")
