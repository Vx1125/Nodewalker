-- Run from the addon root with lua5.1 tools/test_map_import.lua.
local now, ready, calls = 0, false, 0
function GetTime() return now end
function time() return 12345 end
local function noop() end
function CreateFrame() return { SetScript = noop, Hide = noop, RegisterEvent = noop } end
GameTooltip, SlashCmdList = { HookScript = noop }, {}
function CreateVector2D(x, y) return { x = x, y = y } end
C_Map = {
  GetWorldPosFromMapPos = function(map, pos)
    calls = calls + 1
    if not ready or map == 9 then return nil end
    return 1, { x = pos.x * 500, y = pos.y * 1000 }
  end,
}

local NW = {}
assert(loadfile("Core.lua"))("Nodewalker", NW)
NW.db = { nodes = {} }
NW.Print = noop
assert(loadfile("Nodes.lua"))("Nodewalker", NW)

-- An unavailable map must not stay unavailable after a transition.
assert(NW.MapSize(1) == nil)
local failedCalls = calls
now, ready = 0.5, true
assert(NW.MapSize(1) == nil and calls == failedCalls)
now = 1
local w, h = NW.MapSize(1)
assert(w == 1000 and h == 500)
local successCalls = calls
now = 100
assert(NW.MapSize(1) == 1000 and calls == successCalls)

NW.ImportGatherMate2() -- absent
assert(next(NW.db.nodes) == nil)
local gm = { GetNameForNode = function(_, kind) return kind end }
local function at(x, y) return x * 1000000 + y * 100 end
GatherMate2HerbDB = {
  [1] = { [at(3000, 3000)] = 1, [at(3290, 3000)] = 1 }, -- 29 yd, adjacent cells
  [2] = { [at(3010, 3010)] = 1, [at(3140, 3270)] = 1 }, -- diagonal > 15 yd in one cell
  [3] = { [at(3140, 3000)] = 1, [at(3160, 3000)] = 1 }, -- 2 yd across cell boundary
  [4] = { [at(3000, 3000)] = 1, [at(3000, 3260)] = 1 }, -- 13 yd along shorter axis
  [5] = { [at(3000, 3000)] = 1, [at(3150, 3000)] = 1 }, -- 15 yd, same boundary as NW.AddNode
  [6] = { [at(3140, 3270)] = 1, [at(3010, 3010)] = 1 },
  [9] = { [at(3000, 3000)] = 1, [at(3005, 3000)] = 1 }, -- fallback without world coordinates
}
GatherMate2MineDB = { [3] = { [at(3140, 3000)] = 2 } }
local original = { x = 0.301, y = 0.301, kind = "herb", src = "me" }
NW.db.nodes[6] = { original }
GatherMateData2HerbDB = { [6] = { [at(3139, 3270)] = 1, [at(3011, 3010)] = 1 } }
for pass = 1, 2 do
  NW.ImportGatherMate2Now(gm)
  for map, count in pairs({ [1]=2, [2]=2, [3]=2, [4]=1, [5]=2, [6]=2, [9]=1 }) do
    assert(#NW.db.nodes[map] == count, ("pass %d map %d expected %d spots"):format(pass, map, count))
  end
  assert(NW.db.nodes[3][1].kind ~= NW.db.nodes[3][2].kind)
  assert(NW.db.nodes[6][1] == original and original.src == "me")
end
print("Map sizing and GatherMate2 import checks passed")
