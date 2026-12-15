-- From the addon root, run lua tools/test_compass_session.lua.
local function frame()
  local f = {shown = true}
  return setmetatable(f, {__index = function(_, k)
    if k == "Show" then return function(self) self.shown = true end end
    if k == "Hide" then return function(self) self.shown = false end end
    if k == "IsShown" then return function(self) return self.shown end end
    if k == "SetText" then return function(self, text) self.text = text end end
    if k == "SetWidth" then return function(self, w) self.width = w end end
    if k == "CreateTexture" or k == "CreateMaskTexture" or k == "CreateFontString" then
      return function(self)
        local child = frame()
        self.children = rawget(self, "children") or {}
        table.insert(self.children, child)
        return child
      end
    end
    return function() end
  end})
end

local now, map, facing = 0, 1, 0
local events = {}
GetTime = function() return now end
CreateFrame = frame
UIParent = {GetWidth = function() return 340 end}
C_Map = {GetMapInfo = function() return {name = "Test zone"} end}
local gold = {1, 0.8, 0.3}
local NW = {
  OnLoad = {},
  On = function(k, fn) events[k] = fn end,
  COLORS = {herbEdge = gold, oreEdge = gold, gold = gold, next = gold},
  STYLE = {dim = gold, text = gold, gold = gold, bg = gold, edge = gold},
  UI = {Flat = function() end, Text = frame},
  Facing = function() return facing end,
  PlayerPos = function() return map, 0.5, 0.5 end,
  MapSize = function() return 1000, 1000 end,
  db = {routes = {}, settings = {}},
  session = {started = 0, nodes = 2, loops = 0, value = 100, unpriced = 1},
  Money = tostring,
}
assert(loadfile("Compass.lua"))("Nodewalker", NW)
events.DISPLAY_SIZE_CHANGED()
local bar = NW.compass
assert(bar.width == 304)
bar:Show()
local gather = {x = .5, y = .6}
NW.overlayDestination = gather
NW.UpdateCompass()
local distance = bar.children[4]
assert(distance.shown and distance.text:match("^[<>] 100 yd$"))
local hunt = {map = 1, cur = 1, stops = {{x = .5, y = .45}}}
NW.Hunt = {Route = function() return hunt end}
NW.UpdateCompass()
assert(distance.text == "50 yd")
NW.db.settings.huntOverlay = false
NW.UpdateCompass()
assert(distance.text:match("100 yd$"))
facing = nil
NW.UpdateCompass()
assert(not distance.shown)
facing, map = 0, nil
NW.UpdateCompass()
assert(not distance.shown)
local panel = NW.sessionPanel
panel:Show()
NW.UpdateSession()
assert(panel.rows[4][2].text:find("–"))
assert(panel.rows[5][2].text == "~100+")
assert(panel.rows[6][2].text:find("–"))
now = 60
NW.UpdateSession()
assert(panel.rows[4][2].text == "120")
assert(panel.rows[6][2].text == "~6000+")
NW.session.value = 0
NW.UpdateSession()
assert(panel.rows[5][2].text == "Unpriced")
print("Compass and session checks passed")
