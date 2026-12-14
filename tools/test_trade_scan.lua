-- Run from the repository root with lua5.1 tools/test_trade_scan.lua.
-- Exercise the live scan path using synthetic client responses only.
local NW = { db = {}, On = function() end, OnLoad = {} }
local now = 100
function GetTime() return now end
time = GetTime
C_Timer = { After = function() end }
assert(loadfile("Professions/Engine.lua"))("Nodewalker", NW)

local ids, info = {}, {}
C_TradeSkillUI = {
  GetBaseProfessionInfo = function() return { professionName = "Alchemy" } end,
  GetAllRecipeIDs = function() return ids end,
  GetRecipeInfo = function(id)
    if info[id] == false then error("client data unavailable") end
    return info[id]
  end,
}
local db = NW.charDB
local function scan()
  now = now + 5 -- allow the normal scan throttle to expire
  NW.RescanTrade()
end

ids = { 1, 2 }
scan()
assert(not db.recipeScan.alchemy and not db.recipeScanAt.alchemy, "cold scan saved empty data")
info[1] = { name = "One", learned = true }
info[2] = { name = "Two", learned = false }
scan()
local last = now
local saved = db.recipeScan.alchemy
assert(saved.One.learned and db.known.alchemy.One and not db.known.alchemy.Two)
assert(db.recipeScanAt.alchemy == last)

info = { [2] = false } -- nil and raised error in one scan
scan()
assert(db.recipeScan.alchemy == saved and db.known.alchemy.One, "failed scan discarded recipes")
assert(db.recipeScanAt.alchemy == last)

db.known.alchemy.Three = true -- learned outside the window
ids = { 1, 2, 3 }
info = { [1] = {}, [2] = { name = "Two", learned = true } }
scan()
assert(db.recipeScan.alchemy.One == saved.One and db.known.alchemy.One)
assert(db.recipeScan.alchemy.Two.learned and db.known.alchemy.Two)
assert(db.known.alchemy.Three and db.recipeScanAt.alchemy == last)

-- A failed row must not prevent an explicit unlearn from taking effect.
info[1] = { name = "One", learned = false }
scan()
assert(not db.known.alchemy.One and not db.recipeScan.alchemy.One.learned)
assert(db.recipeScanAt.alchemy == last)

ids = { 1, 3, 4 }
info[3] = { name = "Three", learned = true }
info[4] = { isDummyRecipe = true }
scan()
assert(db.known.alchemy.Three and db.recipeScan.alchemy.Three.learned)
assert(not db.known.alchemy.Two and not db.recipeScan.alchemy.Two, "complete scan retained a removed recipe")
assert(db.recipeScanAt.alchemy == now)
print("trade scan tests passed")

local recipe = { name = "Three", spell = 3, reagents = { { 7, 3 } } }
NW.ProfSkill = function() return 80 end
NW.OpenTradeKey = function() return "alchemy" end
ItemUtil = { GetCraftingReagentCount = function() return 14 end }
info[3].numAvailable = 2
assert(NW.CanCraft("alchemy", recipe) == 2, "honor the open profession count")
info[3].numAvailable = 0
assert(NW.CanCraft("alchemy", recipe) == 0, "zero is authoritative")
info[3].numAvailable = nil
assert(NW.CanCraft("alchemy", recipe) == 4, "use the client reagent count")
db.recipeScan.alchemy.Three = nil
assert(NW.CanCraft("alchemy", recipe) == 4, "learn before scan")
info[3].learned = false
assert(NW.CanCraft("alchemy", recipe) == nil, "unlearned")
print("craft availability tests passed")
