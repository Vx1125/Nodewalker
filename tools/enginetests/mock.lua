-- Engine-facing WoW mock for the planner tests (tools/enginetests). Not shipped.
-- Loads the real Professions/Engine.lua and recipe data from SRC (set by run.py) against a
-- scriptable world: bags, bank, known recipes, skills, reputation, Auctionator prices and ages.
-- Events reach handlers the way Core.lua sends them: fn(...) without the event name.
M = M or {}
DB = DB or nil -- NodewalkerDB, kept across M.boot() (a /reload)
M.count = { price = 0, age = 0, history = 0, itemcount = 0, iteminfo = 0 }

local function resetWorld()
  M.now = 100
  M.bags, M.bank, M.ah, M.age, M.sell, M.unloaded = {}, {}, {}, {}, {}, {}
  M.skill, M.rep, M.faction = {}, {}, "Horde"
  M.hasAge, M.hasAuctionator, M.history = true, true, nil
  M.timers = {}
end
resetWorld()
M.resetWorld = resetWorld

function M.boot()
  local handlers = {}
  M.handlers = handlers
  M.timers = {}
  DB = DB or { settings = {}, vendorPrices = {}, itemIDs = {}, trainerReq = {} }
  NW = { OnLoad = {}, db = DB }
  function NW.On(ev, fn) handlers[ev] = handlers[ev] or {}; table.insert(handlers[ev], fn); return true end
  function NW.ItemInfo(id)
    M.count.iteminfo = M.count.iteminfo + 1
    if M.unloaded[id] then return nil end
    return "item" .. id, nil, 1, 1, nil, nil, nil, nil, nil, nil, M.sell[id]
  end
  function NW.ItemName(id) return "item" .. id end
  function NW.ItemCount(id) M.count.itemcount = M.count.itemcount + 1; return (M.bags[id] or 0) + (M.bank[id] or 0) end
  function NW.PerfStart() return nil end
  function NW.PerfStop() end
  function NW.Print() end
  function NW.FactionStanding(id) return "f" .. id, M.rep[id] end
  -- as Professions/UI.lua NW.FavorBlocked, the recipe-item reputation half (the Merchant's Favor
  -- standing tables live in UI.lua, which this mock does not load)
  function NW.FavorBlocked(r)
    local n = r and r.recipeItem and NW.RECIPE_REP and NW.RECIPE_REP[r.recipeItem]
    if n then local have = M.rep[n[1]]; if have ~= nil and have < n[2] then return true end end
    return false
  end
  function NW.FavorKey() local t = {} for id, s in pairs(M.rep) do t[#t + 1] = id .. "=" .. s end table.sort(t) return table.concat(t, ",") end
  local function load(f) local fn = assert(loadfile(SRC .. f)); fn("Nodewalker", NW) end
  load("Professions/Engine.lua")
  for _, f in ipairs({ "DisenchantData", "DisenchantSkill", "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking",
    "Tailoring", "Cooking", "FirstAid", "Catalog", "Trainers", "Routes" }) do load("Professions/" .. f .. ".lua") end
  for _, fn in ipairs(NW.OnLoad) do fn() end
  -- the game then tells the addon it is in the world and what the bags hold
  M.fire("PLAYER_ENTERING_WORLD"); M.fire("BAG_UPDATE_DELAYED"); M.advance(12)
end

GetTime = function() return M.now end
time = function() return 1700000000 + math.floor(M.now) end
date = os.date
C_Timer = { After = function(sec, fn) table.insert(M.timers, { at = M.now + sec, fn = fn, n = #M.timers }) end }
UnitFactionGroup = function() return M.faction end
UnitName = function() return "Tester" end
GetRealmName = function() return "Realm" end
GetNumSkillLines = function() local n = 0 for _ in pairs(M.skill) do n = n + 1 end return n end
GetSkillLineInfo = function(i)
  local names = {} for k in pairs(M.skill) do names[#names + 1] = k end table.sort(names)
  local n = names[i]; local s = M.skill[n]
  return n, false, nil, s[1], nil, 0, s[2]
end
C_Item = { GetItemCount = function(id, bank) return (M.bags[id] or 0) + (bank and (M.bank[id] or 0) or 0) end }
local api = {
  GetAuctionPriceByItemID = function(_, id) M.count.price = M.count.price + 1; return M.ah[id] end,
  GetAuctionAgeByItemID = function(_, id) M.count.age = M.count.age + 1; if M.ah[id] then return M.age[id] or 0 end end,
  RegisterForDBUpdate = function(_, fn) M.dbUpdate = fn end,
}
local AUC = { API = { v1 = api }, Database = { GetPriceHistory = function(_, id) M.count.history = M.count.history + 1; return M.history and M.history[tonumber(id)] or {} end } }
local function syncAuctionator()
  Auctionator = M.hasAuctionator and AUC or nil
  api.GetAuctionAgeByItemID = M.hasAge and function(_, id) M.count.age = M.count.age + 1; if M.ah[id] then return M.age[id] or 0 end end or nil
end
M.syncAuctionator = syncAuctionator
syncAuctionator()

-- time and events
function M.advance(sec)
  local target = M.now + sec
  while true do
    local best
    for i, t in ipairs(M.timers) do if t.at <= target and (not best or t.at < M.timers[best].at) then best = i end end
    if not best then break end
    local t = table.remove(M.timers, best)
    M.now = math.max(M.now, t.at)
    t.fn()
  end
  M.now = target
end
function M.fire(ev, ...) for _, fn in ipairs(M.handlers[ev] or {}) do fn(...) end end
-- the usual consequences of things happening in the game
function M.bagsChanged() M.fire("BAG_UPDATE_DELAYED"); M.advance(4) end
function M.newScan() if M.dbUpdate then M.dbUpdate() end; M.advance(4) end
function M.setSkill(key, rank, max)
  M.skill[NW.PROF_BY_KEY[key].name] = rank and { rank, max or 300 } or nil
  M.advance(4); M.fire("SKILL_LINES_CHANGED"); M.advance(4)
end
function M.setOptions(t) for k, v in pairs(t) do if v == "nil" then NW.db.settings[k] = nil else NW.db.settings[k] = v end end; NW.InvalidatePlans(); M.advance(4) end
function M.deliverItemInfo(ids) for _, id in ipairs(ids) do M.unloaded[id] = nil; M.fire("GET_ITEM_INFO_RECEIVED", id, true) end; M.advance(5) end
-- /reload or an addon update: the addon's files run again over the same saved variables
function M.reload() M.boot(); M.advance(4) end
-- a whole new character and account
function M.fresh() DB = nil; resetWorld(); syncAuctionator(); M.boot() end
