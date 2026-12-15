-- Run from the addon root with Lua 5.1.
local now, epoch, x, target = 0, 10000000, 0.4, "Peacebloom"
local handlers = {}
local events = {}
local env = setmetatable({
  GetTime = function() return now end,
  time = function() return epoch + now end,
  GetSpellInfo = function() return "Herb Gathering" end,
  CreateFrame = function() return { SetScript = function() end } end,
  GameTooltip = { HookScript = function() end },
}, { __index = _G })
local NW = {
  NODES = { Peacebloom = { "herb" }, Silverleaf = { "herb" } },
  Readable = function(v) return v ~= nil end,
  PlayerPos = function() return 12, x, 0.4 end,
  Yards = function(_, x1, y1, x2, y2) return 1000 * math.sqrt((x1 - x2)^2 + (y1 - y2)^2) end,
  db = { nodes = {}, routes = {}, settings = {} },
  OnLoad = {},
  On = function(event, fn)
    if not handlers[event] then handlers[event] = {}; events[#events + 1] = event end
    table.insert(handlers[event], fn)
  end,
}
env.NW = NW
local function loadNodes()
  setfenv(assert(loadfile("Nodes.lua")), env)("Nodewalker", NW)
end
local function event(name, ...)
  for _, fn in ipairs(handlers[name]) do fn(...) end
end
local function gather(wait, sentName)
  now = now + wait
  event("UNIT_SPELLCAST_SENT", "player", sentName or target, "cast", 2366)
  event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
  return NW.db.nodes[12][1]
end

loadNodes()
local node = gather(0)
assert(not node.returnHistory and not NW.NodeReturnObservation(node))
-- Repeated taps and missing target names must not contribute an interval.
gather(10)
gather(200, "")
assert(not node.returnHistory)
gather(150)
gather(180)
gather(240)
assert(not NW.NodeReturnObservation(node))
gather(300)
local mid, low, high, n = NW.NodeReturnObservation(node)
assert(mid == 240 and low == 180 and high == 300 and n == 3)
gather(2000)
assert(#node.returnHistory.samples == 3)
for _ = 1, 12 do gather(180) end
assert(#node.returnHistory.samples == 7)
-- Older observations age out. The setting gates recording and display.
NW.db.settings.gatherTrack = false
assert(not NW.NodeReturnObservation(node))
gather(180)
NW.db.settings.gatherTrack = true
gather(180)
assert(#node.returnHistory.samples == 7)
epoch = epoch + 31 * 86400
assert(not NW.NodeReturnObservation(node))
gather(180)
assert(#node.returnHistory.samples == 1)
-- The existing label can change when a different resource spawns at the same spot.
target = "Silverleaf"
gather(180)
assert(node.name == "Silverleaf" and not node.returnHistory)
-- Coordinates outside the witness radius do not contribute a sample.
x = x + 0.012
gather(180)
assert(not node.returnHistory)
-- Reload preserves past samples and never turns the time spent logged out into a sample.
gather(180)
gather(180)
gather(180)
assert(#node.returnHistory.samples == 3)
for _, name in ipairs(events) do handlers[name] = nil end
local beforeReload = now
now = 0
loadNodes()
gather(180)
assert(#node.returnHistory.samples == 3)
-- Exercise the overlay tooltip with a saved node, a solo route stop and an
-- ambiguous stop with two matching observations nearby.
local overlay = assert(io.open("Overlay.lua"))
local source = overlay:read("*a")
overlay:close()
local start = assert(source:find("local function addReturnTooltip(info)", 1, true))
local finish = assert(source:find("local function getMarker()", start, true))
local tooltipLines = {}
env.GameTooltip.AddLine = function(_, line) tooltipLines[#tooltipLines + 1] = line end
local addReturnTooltip = setfenv(assert(loadstring(source:sub(start, finish - 1) .. "return addReturnTooltip")), env)()
-- Restore the sample clock used before the simulated reload.
now = beforeReload
addReturnTooltip({ n = node })
assert(#tooltipLines == 2 and tooltipLines[1]:find("3 observations", 1, true))
assert(tooltipLines[2]:find("exact respawn time is unknown", 1, true))
tooltipLines = {}
local info = { node = node.name, mapID = 12, singleStop = { x = node.x, y = node.y } }
addReturnTooltip(info)
assert(#tooltipLines == 2)
tooltipLines = {}
table.insert(NW.db.nodes[12], { name = node.name, x = node.x, y = node.y })
addReturnTooltip(info)
assert(#tooltipLines == 0)
print("Personal re-gather observations and tooltips passed")
