------------------------------------------------------------------------
-- wow_api.lua: the game APIs, a scriptable character, items, professions,
-- Auctionator. Loaded by wow.lua. Everything here reads WOW.char, which
-- scenario.lua (or a test) fills in.
------------------------------------------------------------------------
local WOW = WOW
local record = WOW.record
local rawtype, unpack, select, floor, max, min = type, unpack, select, math.floor, math.max, math.min
local api = {}
WOW.api = api
local G = _G
local function def(name, v) rawset(G, name, v) end

------------------------------------------------------------------------
-- The character
------------------------------------------------------------------------
WOW.PROF = {
  alchemy        = { name = "Alchemy",        line = 171, icon = 136240, primary = true,  enum = 3 },
  blacksmithing  = { name = "Blacksmithing",  line = 164, icon = 136241, primary = true,  enum = 1 },
  enchanting     = { name = "Enchanting",     line = 333, icon = 136244, primary = true,  enum = 8 },
  engineering    = { name = "Engineering",    line = 202, icon = 136243, primary = true,  enum = 5 },
  leatherworking = { name = "Leatherworking", line = 165, icon = 133611, primary = true,  enum = 2 },
  tailoring      = { name = "Tailoring",      line = 197, icon = 136249, primary = true,  enum = 10 },
  herbalism      = { name = "Herbalism",      line = 182, icon = 136246, primary = true,  enum = 4, gather = true },
  mining         = { name = "Mining",         line = 186, icon = 136248, primary = true,  enum = 9, gather = true },
  skinning       = { name = "Skinning",       line = 393, icon = 134366, primary = true,  enum = 11, gather = true },
  cooking        = { name = "Cooking",        line = 185, icon = 133971, primary = false, enum = 7 },
  firstaid       = { name = "First Aid",      line = 129, icon = 135966, primary = false, enum = 13 },
  fishing        = { name = "Fishing",        line = 356, icon = 136245, primary = false, enum = 12, gather = true },
}
WOW.PROF_BY_LINE = {}
for k, p in pairs(WOW.PROF) do p.key = k; WOW.PROF_BY_LINE[p.line] = p end

function WOW.newChar()
  return {
    name = "Harness", realm = "Forever", class = "WARRIOR", classLocal = "Warrior", race = "Orc", faction = "Horde", level = 60,
    money = 0, profs = {}, learned = {}, bags = {}, bank = {}, reps = {}, quests = {}, spells = {},
    map = 1411, x = 0.5, y = 0.5, guid = "Player-1-00000001",
  }
end
WOW.char = WOW.char or WOW.newChar()

-- recipes the mock's open profession lists: [key] = { {id, name, item, yield, reagents = {{id, n}}, orange, yellow, green, grey, icon, category, source} }
WOW.recipes = {}
WOW.recipeByID = {}
function WOW.defineRecipes(key, list)
  WOW.recipes[key] = list
  for _, r in ipairs(list) do WOW.recipeByID[r.id] = r; r.key = key end
end

------------------------------------------------------------------------
-- Items
------------------------------------------------------------------------
WOW.items = {}        -- [id] = { name, quality, icon, ilvl, type, subType, equipLoc, stack, sell, classID, subclassID, bind }
WOW.uncached = {}     -- [id] = true: GetItemInfo returns nil until loaded (GET_ITEM_INFO_RECEIVED)
WOW.itemLoadDelay = 0.2
WOW.itemNameHook = nil -- function(id) -> name: set by load.lua from the addon's data (names only)
local QHEX = { [0] = "ff9d9d9d", "ffffffff", "ff1eff00", "ff0070dd", "ffa335ee", "ffff8000", "ffe6cc80", "ff00ccff" }
-- Real names of common gathered materials the addon's data lists only by ID (ores, herbs,
-- leather), so lists and pictures show names of a real length instead of "Item 2770"
local REAL_NAMES = {
  [2770] = "Copper Ore", [2771] = "Tin Ore", [2775] = "Silver Ore", [2772] = "Iron Ore", [2776] = "Gold Ore",
  [3858] = "Mithril Ore", [7911] = "Truesilver Ore", [10620] = "Thorium Ore", [2835] = "Rough Stone", [2836] = "Coarse Stone",
  [2838] = "Heavy Stone", [7912] = "Solid Stone", [12365] = "Dense Stone",
  [765] = "Silverleaf", [2447] = "Peacebloom", [2449] = "Earthroot", [785] = "Mageroyal", [2450] = "Briarthorn",
  [2452] = "Swiftthistle", [2453] = "Bruiseweed", [3820] = "Stranglekelp", [3355] = "Wild Steelbloom", [3369] = "Grave Moss",
  [3356] = "Kingsblood", [3357] = "Liferoot", [3818] = "Fadeleaf", [3821] = "Goldthorn", [3358] = "Khadgar's Whisker",
  [3819] = "Wintersbite", [4625] = "Firebloom", [8831] = "Purple Lotus", [8836] = "Arthas' Tears", [8838] = "Sungrass",
  [8839] = "Blindweed", [8845] = "Ghost Mushroom", [8846] = "Gromsblood", [13464] = "Golden Sansam", [13463] = "Dreamfoil",
  [13465] = "Mountain Silversage", [13466] = "Plaguebloom", [13467] = "Icecap", [13468] = "Black Lotus",
  [2318] = "Light Leather", [2319] = "Medium Leather", [4234] = "Heavy Leather", [4304] = "Thick Leather", [8170] = "Rugged Leather",
  [6308] = "Raw Bristle Whisker Catfish", [8365] = "Raw Mithril Head Trout", [4603] = "Raw Spotted Yellowtail",
  [13759] = "Raw Nightfin Snapper", [159] = "Refreshing Spring Water", [2604] = "Red Dye", [4291] = "Silken Thread",
  [12820] = "Winterfall Firewater",
  [2934] = "Ruined Leather Scraps", [783] = "Light Hide", [4232] = "Medium Hide", [4235] = "Heavy Hide", [8169] = "Thick Hide", [8171] = "Rugged Hide",
}
local function itemRec(id)
  id = tonumber(id)
  if not id then return nil end
  local it = WOW.items[id]
  if not it then
    local name = WOW.itemNameHook and WOW.itemNameHook(id) or REAL_NAMES[id]
    it = { name = name or ("Item " .. id), quality = 1, icon = 134400, ilvl = 1, type = "Trade Goods", subType = "Trade Goods",
      equipLoc = "", stack = 20, sell = 0, classID = 7, subclassID = 0, bind = 0, guessed = not name }
    WOW.items[id] = it
  end
  return it, id
end
WOW.itemRec = itemRec
local pendingLoad = {}
local function requestLoad(id)
  if not WOW.uncached[id] or pendingLoad[id] then return end
  pendingLoad[id] = true
  WOW.addTimer(WOW.itemLoadDelay, function()
    pendingLoad[id] = nil
    WOW.uncached[id] = nil
    WOW.fire("GET_ITEM_INFO_RECEIVED", id, true)
  end)
end
local function itemID(x)
  if rawtype(x) == "number" then return x end
  if rawtype(x) == "string" then
    local id = tonumber(x:match("item:(%d+)")) or tonumber(x)
    if id then return id end
    for k, it in pairs(WOW.items) do if it.name == x then return k end end
  end
end
function api.link(id)
  local it = itemRec(id)
  return ("|c%s|Hitem:%d::::::::60:::::::::|h[%s]|h|r"):format(QHEX[it.quality] or "ffffffff", id, it.name)
end
function api.itemNameLink(id)
  if WOW.uncached[id] then requestLoad(id) return nil end
  local it = itemRec(id)
  return it.name, api.link(id)
end
local function GetItemInfo(x)
  local id = itemID(x)
  if not id then return nil end
  if WOW.uncached[id] then requestLoad(id) return nil end
  local it = itemRec(id)
  return it.name, api.link(id), it.quality, it.ilvl, 1, it.type, it.subType, it.stack, it.equipLoc, it.icon, it.sell, it.classID, it.subclassID, it.bind, 0, nil, it.classID == 7
end
def("GetItemInfo", GetItemInfo)
def("GetItemInfoInstant", function(x)
  local id = itemID(x)
  if not id then return nil end
  local it = itemRec(id)
  return id, it.type, it.subType, it.equipLoc, it.icon, it.classID, it.subclassID
end)
def("GetItemIcon", function(x) local id = itemID(x) return id and itemRec(id).icon end)
local function count(id, bank)
  id = itemID(id)
  if not id then return 0 end
  local c = WOW.char
  return (c.bags[id] or 0) + (bank and (c.bank[id] or 0) or 0)
end
def("GetItemCount", function(x, includeBank) return count(x, includeBank) end)
def("GetItemSpell", function() return nil end)
def("GetItemCooldown", function() return 0, 0, 1 end)
def("IsEquippedItem", function() return false end)
def("EquipItemByName", function(x) record("call", "EquipItemByName", 3) end)
def("C_Item", {
  GetItemInfo = GetItemInfo,
  GetItemInfoInstant = G.GetItemInfoInstant,
  GetItemNameByID = function(x) local id = itemID(x) if not id or WOW.uncached[id] then if id then requestLoad(id) end return nil end return itemRec(id).name end,
  GetItemIconByID = function(x) local id = itemID(x) return id and itemRec(id).icon end,
  GetItemQualityByID = function(x) local id = itemID(x) if not id or WOW.uncached[id] then return nil end return itemRec(id).quality end,
  GetItemCount = function(x, includeBank) return count(x, includeBank) end,
  RequestLoadItemDataByID = function(x) local id = itemID(x) if id then requestLoad(id) end end,
  IsItemDataCachedByID = function(x) local id = itemID(x) return id and not WOW.uncached[id] end,
  DoesItemExistByID = function(x) return itemID(x) ~= nil end,
  GetItemSpell = function() return nil end,
  GetItemLinkByGUID = function() return nil end,
  EquipItemByName = function() record("call", "C_Item.EquipItemByName", 3) end,
  IsEquippedItem = function() return false end,
  GetItemSubClassInfo = function() return "Trade Goods" end,
  GetItemClassInfo = function() return "Trade Goods" end,
  GetItemMaxStackSizeByID = function(x) local id = itemID(x) return id and itemRec(id).stack end,
  GetItemCooldown = function() return 0, 0, true end,
})
-- ItemMixin (Item:CreateFromItemID)
local ItemObj = {}
ItemObj.__index = ItemObj
function ItemObj:GetItemID() return self.id end
function ItemObj:IsItemEmpty() return self.id == nil end
function ItemObj:IsItemDataCached() return not WOW.uncached[self.id] end
function ItemObj:ContinueOnItemLoad(fn)
  if not WOW.uncached[self.id] then fn() return end
  requestLoad(self.id)
  local f = WOW.CreateFrame("Frame")
  f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  f:SetScript("OnEvent", function(_, _, id) if id == self.id then f:UnregisterAllEvents(); fn() end end)
end
ItemObj.ContinueWithCancelOnItemLoad = function(self, fn) self:ContinueOnItemLoad(fn) return function() end end
function ItemObj:GetItemName() return (api.itemNameLink(self.id)) end
function ItemObj:GetItemLink() return select(2, api.itemNameLink(self.id)) end
function ItemObj:GetItemIcon() return itemRec(self.id).icon end
function ItemObj:GetItemQuality() return itemRec(self.id).quality end
def("Item", { CreateFromItemID = function(_, id) return setmetatable({ id = tonumber(id) }, ItemObj) end,
  CreateFromItemLink = function(_, link) return setmetatable({ id = itemID(link) }, ItemObj) end })

-- bags: one stack per item (stack size from the item), bags 0-4 x 16 slots, bank -1 and 5-11
local function bagLayout(bank)
  local slots = {}
  local src = bank and WOW.char.bank or WOW.char.bags
  local ids = {}
  for id in pairs(src) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local n = src[id]
    local st = itemRec(id).stack or 20
    while n > 0 do
      local c = min(n, st)
      slots[#slots + 1] = { id = id, count = c }
      n = n - c
    end
  end
  return slots
end
local function slotOf(bag, slot)
  local bank = bag == -1 or (bag >= 5 and bag <= 11)
  local layout = bagLayout(bank)
  local base
  if bank then base = bag == -1 and 0 or (28 + (bag - 5) * 16) else base = bag * 16 end
  return layout[base + slot]
end
local function numSlots(bag) if bag == -1 then return 28 end if bag >= 0 and bag <= 11 then return 16 end return 0 end
def("C_Container", {
  GetContainerNumSlots = numSlots,
  GetContainerNumFreeSlots = function(bag) return 0, 0 end,
  GetContainerItemID = function(bag, slot) local e = slotOf(bag, slot) return e and e.id end,
  GetContainerItemLink = function(bag, slot) local e = slotOf(bag, slot) return e and api.link(e.id) end,
  GetContainerItemInfo = function(bag, slot)
    local e = slotOf(bag, slot)
    if not e then return nil end
    local it = itemRec(e.id)
    return { itemID = e.id, stackCount = e.count, hyperlink = api.link(e.id), iconFileID = it.icon, quality = it.quality, isLocked = false, isBound = false }
  end,
  GetItemCooldown = function() return 0, 0, 1 end,
  PickupContainerItem = function() record("call", "C_Container.PickupContainerItem", 3) end,
  SplitContainerItem = function() record("call", "C_Container.SplitContainerItem", 3) end,
  UseContainerItem = function() record("call", "C_Container.UseContainerItem", 3) end,
})
def("GetContainerNumSlots", numSlots)
def("GetContainerItemID", function(bag, slot) local e = slotOf(bag, slot) return e and e.id end)
def("GetContainerItemLink", function(bag, slot) local e = slotOf(bag, slot) return e and api.link(e.id) end)
def("NUM_BAG_SLOTS", 4)
def("NUM_BANKBAGSLOTS", 7)
def("BANK_CONTAINER", -1)

-- change bags and fire what the client fires
function WOW.giveItem(id, n, where)
  local t = where == "bank" and WOW.char.bank or WOW.char.bags
  t[id] = max(0, (t[id] or 0) + n)
  if t[id] == 0 then t[id] = nil end
  WOW.fire("BAG_UPDATE", where == "bank" and -1 or 0)
  WOW.addTimer(0, function() WOW.fire("BAG_UPDATE_DELAYED") end)
end

------------------------------------------------------------------------
-- Money
------------------------------------------------------------------------
def("GetMoney", function() return WOW.char.money or 0 end)
local function coins(c, sep)
  c = floor(tonumber(c) or 0)
  local g, s, cp = floor(c / 10000), floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t" end
  if s > 0 then out[#out + 1] = s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t" end
  if cp > 0 or #out == 0 then out[#out + 1] = cp .. "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t" end
  return table.concat(out, sep or " ")
end
def("GetCoinTextureString", function(c) return coins(c) end)
def("GetMoneyString", function(c) return coins(c) end)
def("GetCoinText", function(c) return coins(c) end)
def("C_CurrencyInfo", { GetCoinTextureString = function(c) return coins(c) end, GetCurrencyInfo = function() return nil end })
def("BreakUpLargeNumbers", function(n)
  local s = tostring(floor(tonumber(n) or 0))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end)

------------------------------------------------------------------------
-- Units, player state, combat
------------------------------------------------------------------------
WOW.inCombat = false
def("InCombatLockdown", function() return WOW.inCombat end)
def("UnitAffectingCombat", function() return WOW.inCombat end)
function WOW.setCombat(on)
  WOW.inCombat = on and true or false
  WOW.fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
end
def("UnitName", function(u) if u == "player" then return WOW.char.name end return nil end)
def("UnitFullName", function(u) if u == "player" then return WOW.char.name, WOW.char.realm end end)
def("GetRealmName", function() return WOW.char.realm end)
def("GetNormalizedRealmName", function() return WOW.char.realm end)
def("UnitClass", function(u) if u == "player" then return WOW.char.classLocal, WOW.char.class, 1 end end)
def("UnitRace", function(u) if u == "player" then return WOW.char.race, WOW.char.race, 2 end end)
def("UnitLevel", function(u) if u == "player" then return WOW.char.level end return 0 end)
def("UnitFactionGroup", function(u) if u == "player" then return WOW.char.faction, WOW.char.faction end end)
def("UnitGUID", function(u) if u == "player" then return WOW.char.guid end return nil end)
def("UnitExists", function(u) return u == "player" end)
def("UnitIsPlayer", function(u) return u == "player" end)
def("UnitIsDeadOrGhost", function() return false end)
def("UnitIsUnit", function(a, b) return a == b end)
def("UnitBuff", function() return nil end)
def("UnitAura", function() return nil end)
def("UnitChannelInfo", function() return nil end)
def("UnitCastingInfo", function() return nil end)
def("UnitHealth", function() return 100 end)
def("UnitHealthMax", function() return 100 end)
def("UnitPower", function() return 100 end)
def("UnitPowerMax", function() return 100 end)
def("UnitOnTaxi", function() return false end)
def("C_UnitAuras", { GetAuraDataByIndex = function() return nil end, GetPlayerAuraBySpellID = function() return nil end,
  GetAuraDataBySpellName = function() return nil end, GetBuffDataByIndex = function() return nil end })
def("IsMounted", function() return false end)
def("IsResting", function() return false end)
def("IsIndoors", function() return false end)
def("IsOutdoors", function() return true end)
def("IsFlying", function() return false end)
def("IsSwimming", function() return false end)
def("IsFalling", function() return false end)
def("IsStealthed", function() return false end)
def("IsInInstance", function() return false, "none" end)
def("IsInGroup", function() return false end)
def("IsInRaid", function() return false end)
def("GetUnitSpeed", function() return 0, 7, 7, 4.7 end)
def("GetPlayerFacing", function() return 0 end)
def("IsShiftKeyDown", function() return WOW.keys and WOW.keys.shift or false end)
def("IsControlKeyDown", function() return WOW.keys and WOW.keys.ctrl or false end)
def("IsAltKeyDown", function() return WOW.keys and WOW.keys.alt or false end)
def("IsModifierKeyDown", function() return WOW.keys and (WOW.keys.shift or WOW.keys.ctrl or WOW.keys.alt) or false end)
def("IsModifiedClick", function() return false end)
def("IsMouseButtonDown", function() return false end)
def("GetCursorPosition", function() return 960, 540 end)
def("GetCursorInfo", function() return nil end)
def("ClearCursor", function() end)
def("GetMouseFocus", function() return WOW.mouseFocus end)
def("GetMouseFoci", function() return { WOW.mouseFocus } end)
def("GetInventoryItemID", function() return nil end)
def("GetInventoryItemLink", function() return nil end)
def("GetInventorySlotInfo", function() return 0 end)
def("GetWeaponEnchantInfo", function() return false end)
def("GetBuildInfo", function() return "1.16.1", "99999", "Dec 1 2026", 11601 end)
def("GetLocale", function() return "enUS" end)
def("GetServerTime", function() return math.floor(WOW.epoch + WOW.now - 1000) end)
def("GetTime", function() return WOW.now end)
def("GetTimePreciseSec", function() return WOW.now end)
def("debugprofilestop", function() return WOW.now * 1000 end)
def("GetFramerate", function() return 60 end)
def("GetGameTime", function() return 12, 0 end)
def("time", function(t) if t then return os.time(t) end return math.floor(WOW.epoch + WOW.now - 1000) end)
def("date", function(fmt, t) return os.date(fmt, t or G.time()) end)
def("C_DateAndTime", { GetCurrentCalendarTime = function() local d = os.date("*t", G.time()) return { year = d.year, month = d.month, monthDay = d.day, weekday = d.wday, hour = d.hour, minute = d.min } end,
  GetServerTimeLocal = function() return G.time() end })
def("GetScreenWidth", function() return WOW.UIParent:GetWidth() end)
def("GetScreenHeight", function() return WOW.UIParent:GetHeight() end)
def("GetPhysicalScreenSize", function() return WOW.screen.w, WOW.screen.h end)
def("UpdateAddOnMemoryUsage", function() end)
def("GetAddOnMemoryUsage", function() return 1024 end)

------------------------------------------------------------------------
-- Skills and professions
------------------------------------------------------------------------
local function profList()
  local prim, sec = {}, {}
  for _, k in ipairs({ "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "herbalism", "mining", "skinning", "cooking", "firstaid", "fishing" }) do
    local s = WOW.char.profs[k]
    if s then
      local p = WOW.PROF[k]
      if p.primary then prim[#prim + 1] = k else sec[#sec + 1] = k end
    end
  end
  return prim, sec
end
-- skill index space for GetProfessionInfo: the position in this list
local function skillIndexList()
  local prim, sec = profList()
  local out = {}
  for _, k in ipairs(prim) do out[#out + 1] = k end
  for _, k in ipairs(sec) do out[#out + 1] = k end
  return out
end
WOW.modernProfessionAPI = true  -- GetProfessions / GetProfessionInfo
WOW.classicSkillAPI = true      -- GetNumSkillLines / GetSkillLineInfo
def("GetProfessions", function()
  if not WOW.modernProfessionAPI then G.error("GetProfessions is not available") end
  local list = skillIndexList()
  local idx = {}
  for i, k in ipairs(list) do idx[k] = i end
  local prim = profList()
  return idx[prim[1]], idx[prim[2]], nil, idx.fishing, idx.cooking, idx.firstaid
end)
def("GetProfessionInfo", function(i)
  local k = skillIndexList()[i]
  if not k then return nil end
  local p, s = WOW.PROF[k], WOW.char.profs[k]
  return p.name, p.icon, s.rank, s.max, 2, i * 10, p.line, s.mod or 0, 0, 0, p.name
end)
local function skillLines()
  local prim, sec = profList()
  local out = { { header = true, name = "Professions" } }
  for _, k in ipairs(prim) do out[#out + 1] = { key = k } end
  out[#out + 1] = { header = true, name = "Secondary Skills" }
  for _, k in ipairs(sec) do out[#out + 1] = { key = k } end
  return out
end
def("GetNumSkillLines", function() if not WOW.classicSkillAPI then return 0 end return #skillLines() end)
def("GetSkillLineInfo", function(i)
  local e = skillLines()[i]
  if not e then return nil end
  if e.header then return e.name, true, true, 0, 0, 0, 0, false, false, false, 0, 0, "" end
  local p, s = WOW.PROF[e.key], WOW.char.profs[e.key]
  return p.name, false, false, s.rank, 0, s.mod or 0, s.max, true, false, false, 1, 0, ""
end)
def("ExpandSkillHeader", function() end)

-- the open profession window's data
WOW.trade = { open = nil, linked = false, guild = false, npc = false, castTime = 1.5, greenAcc = {} }
local function tradeRecipe(id)
  local r = WOW.recipeByID[id]
  if r and WOW.trade.open == r.key then return r end
  return r
end
local function difficultyOf(r, rank)
  if not (r.yellow and r.green and r.grey) then return 0 end
  if rank < r.yellow then return 0 elseif rank < r.green then return 1 elseif rank < r.grey then return 2 end
  return 3
end
WOW.difficultyOf = difficultyOf
local function isLearned(r) local l = WOW.char.learned[r.key] return l and l[r.name] and true or false end
WOW.isLearned = isLearned
local function profInfo(key)
  if not key then return { professionID = 0, professionName = "", skillLevel = 0, maxSkillLevel = 0, skillModifier = 0, isPrimaryProfession = false, profession = 0 } end
  local p, s = WOW.PROF[key], WOW.char.profs[key] or { rank = 0, max = 0 }
  return { professionID = p.line, professionName = p.name, skillLevel = s.rank, maxSkillLevel = s.max, skillModifier = s.mod or 0,
    isPrimaryProfession = p.primary, profession = p.enum, expansionName = "Classic", sourceCounter = 0 }
end
WOW.profInfo = profInfo
local CATEGORIES = {}
local function categoryID(name)
  for id, c in pairs(CATEGORIES) do if c.name == name then return id end end
  local id = 1000 + #CATEGORIES + 1
  local n = 0 for _ in pairs(CATEGORIES) do n = n + 1 end
  id = 1000 + n + 1
  CATEGORIES[id] = { categoryID = id, name = name, uiOrder = n + 1, numIndents = 0, type = "category" }
  return id
end
def("C_TradeSkillUI", {
  GetBaseProfessionInfo = function() return profInfo(WOW.trade.open) end,
  GetChildProfessionInfo = function() return profInfo(WOW.trade.open) end,
  GetChildProfessionInfos = function() return WOW.trade.open and { profInfo(WOW.trade.open) } or {} end,
  GetProfessionInfoBySkillLineID = function(line) local p = WOW.PROF_BY_LINE[line] return profInfo(p and p.key) end,
  GetProfessionChildSkillLineID = function() local k = WOW.trade.open return k and WOW.PROF[k].line or 0 end,
  IsTradeSkillReady = function() return WOW.trade.open ~= nil end,
  IsTradeSkillLinked = function() return WOW.trade.linked end,
  IsTradeSkillGuild = function() return WOW.trade.guild end,
  IsNPCCrafting = function() return WOW.trade.npc end,
  IsRuneforging = function() return false end,
  GetAllRecipeIDs = function()
    local out = {}
    for _, r in ipairs(WOW.recipes[WOW.trade.open] or {}) do out[#out + 1] = r.id end
    return out
  end,
  GetFilteredRecipeIDs = function() return G.C_TradeSkillUI.GetAllRecipeIDs() end,
  GetRecipeInfo = function(id)
    local r = tradeRecipe(id)
    if not r then return nil end
    local s = WOW.char.profs[r.key] or { rank = 0 }
    local can = math.huge
    for _, re in ipairs(r.reagents or {}) do can = min(can, floor(count(re[1]) / re[2])) end
    if can == math.huge then can = 0 end
    -- (a test can make the game report its own count: WOW.trade.numAvailable[id] = n)
    local over = WOW.trade.numAvailable and WOW.trade.numAvailable[id]
    if over then can = over end
    return { recipeID = id, name = (WOW.trade.spell and WOW.trade.spell[r.name]) or r.name, icon = r.icon or (r.item and itemRec(r.item).icon) or 134400, learned = isLearned(r),
      categoryID = r.category and categoryID(r.category) or nil, relativeDifficulty = difficultyOf(r, s.rank),
      craftable = isLearned(r) and can > 0, numAvailable = can, disabled = false, favorite = false, isRecraft = false,
      isDummyRecipe = false, hyperlink = r.item and api.link(r.item) or nil, sourceType = r.source and 1 or 0, numSkillUps = 1,
      skillLineAbilityID = id, maxTrivialLevel = r.grey or 0, firstCraft = false, alternateVerb = nil }
  end,
  GetRecipeSchematic = function(id, isRecraft)
    local r = WOW.recipeByID[id]
    if not r then return nil end
    local slots = {}
    for i, re in ipairs(r.reagents or {}) do
      slots[i] = { reagents = { { itemID = re[1] } }, quantityRequired = re[2], reagentType = 1, dataSlotIndex = i, required = true, slotIndex = i }
    end
    return { recipeID = id, name = r.name, icon = r.icon, outputItemID = r.item, quantityMin = r.yield or 1, quantityMax = r.yield or 1,
      reagentSlotSchematics = slots, recipeType = 1, productQuality = nil, isRecraft = false, hasCraftingOperationInfo = false }
  end,
  GetCategoryInfo = function(id) return CATEGORIES[id] end,
  GetCategories = function() local out = {} for id in pairs(CATEGORIES) do out[#out + 1] = id end return unpack(out) end,
  GetRecipeSourceText = function(id) local r = WOW.recipeByID[id] return r and r.source end,
  GetTradeSkillLineForRecipe = function(id)
    local r = WOW.recipeByID[id]
    if not r then return nil end
    local p = WOW.PROF[r.key]
    return p.line, p.name, p.line
  end,
  GetTradeSkillTexture = function(line) local p = WOW.PROF_BY_LINE[line] return p and p.icon end,
  CanTradeSkillShowCraftingUI = function() return true end,
  -- (a test sets WOW.trade.cooldowns[recipeID] = seconds left; nil: none)
  GetRecipeCooldown = function(id) return WOW.trade.cooldowns and WOW.trade.cooldowns[id] or nil end,
  GetRecipeItemLink = function(id) local r = WOW.recipeByID[id] return r and r.item and api.link(r.item) end,
  GetRecipeLink = function(id) local r = WOW.recipeByID[id] return r and ("|cffffd000|Henchant:%d|h[%s]|h|r"):format(id, r.name) end,
  GetCraftableCount = function(id) local i = G.C_TradeSkillUI.GetRecipeInfo(id) return i and i.numAvailable or 0 end,
  OpenTradeSkill = function(line)
    local p = WOW.PROF_BY_LINE[line]
    if not p or not WOW.char.profs[p.key] then return false end
    WOW.openProfession(p.key)
    return true
  end,
  CloseTradeSkill = function() WOW.closeProfession() end,
  OpenRecipe = function(id) WOW.trade.selected = id; record("call", "C_TradeSkillUI.OpenRecipe", 3) end,
  SetRecipeTracked = function() end,
  IsRecipeTracked = function() return false end,
  CraftRecipe = function(id, n) return WOW.craft(id, n or 1) end,
  GetRemainingRecasts = function() return 0 end,
  HasNoReagentCost = function() return false end,
  IsRecipeProfessionLearned = function() return true end,
  GetItemReagentQualityByItemInfo = function() return nil end,
})

-- open a profession the character has: the Blizzard window shows its recipe page
function WOW.openProfession(key)
  if not WOW.char.profs[key] then error("[mock] openProfession: the character has no " .. tostring(key)) end
  WOW.ensureProfessionsLoaded()
  WOW.trade.open = key
  local f = G.ProfessionsFrame
  WOW.fire("TRADE_SKILL_DATA_SOURCE_CHANGING")
  if f.BookPage then f.BookPage:Hide() end
  f.CraftingPage:Show()
  if not f:IsShown() then G.ShowUIPanel(f) end
  WOW.fire("TRADE_SKILL_SHOW")
  WOW.fire("TRADE_SKILL_DATA_SOURCE_CHANGED")
  WOW.fire("TRADE_SKILL_LIST_UPDATE")
end
function WOW.closeProfession()
  if not WOW.trade.open then return end
  WOW.trade.open = nil
  WOW.fire("TRADE_SKILL_CLOSE")
  local f = G.ProfessionsFrame
  if f and f:IsShown() and not (f.BookPage and f.BookPage:IsShown()) then G.HideUIPanel(f) end
end
-- the overview (no profession open): the Camelot ProfessionsFrame's book page
function WOW.openOverview()
  WOW.ensureProfessionsLoaded()
  local f = G.ProfessionsFrame
  if WOW.trade.open then WOW.trade.open = nil; WOW.fire("TRADE_SKILL_CLOSE") end
  if not f:IsShown() then G.ShowUIPanel(f) end
  f:SelectBookPage()
end

-- craft: each craft takes castTime seconds (timers); reagents leave the bags, the product
-- arrives, skill goes up (orange/yellow always, green by a deterministic share, grey never)
function WOW.craft(id, n)
  local r = WOW.recipeByID[id]
  local key = WOW.trade.open
  if not r or r.key ~= key then WOW.fire("UI_ERROR_MESSAGE", 0, "Requires the profession window") return false end
  if not isLearned(r) then WOW.fire("UI_ERROR_MESSAGE", 0, "Unknown recipe") return false end
  local function one(i)
    for _, re in ipairs(r.reagents or {}) do
      if count(re[1]) < re[2] then
        WOW.fire("UI_ERROR_MESSAGE", 0, "Missing reagent")
        WOW.fire("UNIT_SPELLCAST_FAILED", "player", "Cast-" .. i, id)
        return false
      end
    end
    for _, re in ipairs(r.reagents or {}) do WOW.char.bags[re[1]] = WOW.char.bags[re[1]] - re[2]; if WOW.char.bags[re[1]] <= 0 then WOW.char.bags[re[1]] = nil end end
    if r.item then WOW.char.bags[r.item] = (WOW.char.bags[r.item] or 0) + (r.yield or 1) end
    local s = WOW.char.profs[key]
    local d = difficultyOf(r, s.rank)
    local up = 0
    -- orange: always; yellow and green: (grey - skill) / (grey - yellow), as a running share (deterministic)
    if d == 0 then up = 1
    elseif d <= 2 and WOW.trade.rng then
      -- seeded luck (WOW.trade.rng(): a number in [0, 1)): a point with chance (grey - skill) / (grey - yellow)
      if WOW.trade.rng() < (r.grey - s.rank) / max(1, r.grey - r.yellow) then up = 1 end
    elseif d <= 2 then
      local acc = (WOW.trade.greenAcc[id] or 0) + (r.grey - s.rank) / max(1, r.grey - r.yellow)
      if acc >= 1 then up = 1; acc = acc - 1 end
      WOW.trade.greenAcc[id] = acc
    end
    if s.rank + up > s.max then up = 0 end
    WOW.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-" .. i, id)
    if r.item then WOW.fire("CHAT_MSG_LOOT", ("You create: %s."):format(api.link(r.item)), "") end
    WOW.fire("BAG_UPDATE", 0)
    if up > 0 then
      s.rank = s.rank + up
      WOW.fire("CHAT_MSG_SKILL", ("Your skill in %s has increased to %d."):format(WOW.PROF[key].name, s.rank))
      WOW.fire("SKILL_LINES_CHANGED")
    end
    WOW.fire("TRADE_SKILL_LIST_UPDATE")
    WOW.addTimer(0, function() WOW.fire("BAG_UPDATE_DELAYED") end)
    return true
  end
  WOW.fire("UNIT_SPELLCAST_START", "player", "Cast-1", id)
  local ct = WOW.trade.castTime or 0
  local stopped = false
  local gen = (WOW.trade.castGen or 0) + 1
  WOW.trade.castGen = gen
  WOW.trade.casting = n
  for i = 1, n do
    WOW.addTimer(ct * i, function()
      if WOW.trade.castGen ~= gen then stopped = true end -- (interrupted: WOW.stopCraft)
      if not stopped and not one(i) then stopped = true end
      if i == n or stopped then if WOW.trade.castGen == gen then WOW.trade.casting = nil end end
    end)
  end
  return true
end
-- stop the crafts still queued (the player moves or presses Escape)
function WOW.stopCraft()
  if not WOW.trade.casting then return false end
  WOW.trade.castGen = (WOW.trade.castGen or 0) + 1
  WOW.trade.casting = nil
  WOW.fire("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-1", 0)
  return true
end

function WOW.learnRecipe(key, name)
  WOW.char.learned[key] = WOW.char.learned[key] or {}
  WOW.char.learned[key][name] = true
  local id
  for _, r in ipairs(WOW.recipes[key] or {}) do if r.name == name then id = r.id end end
  if id then WOW.fire("NEW_RECIPE_LEARNED", id) end
  WOW.fire("CHAT_MSG_SYSTEM", (G.ERR_LEARN_RECIPE_S or "You have learned how to create a new item: %s."):format(name))
  WOW.fire("TRADE_SKILL_LIST_UPDATE")
end

------------------------------------------------------------------------
-- Spells
------------------------------------------------------------------------
WOW.spells = {}  -- [id] = { name, icon }
function api.spellName(id) local s = WOW.spells[id] return s and s.name or ("Spell " .. tostring(id)) end
local function spellIcon(id) local s = WOW.spells[id] return s and s.icon or 136243 end
def("GetSpellInfo", function(id)
  if not id then return nil end
  if rawtype(id) == "string" then return id, nil, 136243, 0, 0, 0, 0 end
  return api.spellName(id), nil, spellIcon(id), 0, 0, 0, id
end)
def("GetSpellTexture", spellIcon)
def("GetSpellLink", function(id) return ("|cff71d5ff|Hspell:%d|h[%s]|h|r"):format(id, api.spellName(id)) end)
def("GetSpellDescription", function() return "" end)
def("GetSpellCooldown", function() return 0, 0, 1 end)
def("IsPlayerSpell", function(id) return WOW.char.spells[id] or false end)
def("IsSpellKnown", function(id) return WOW.char.spells[id] or false end)
def("C_Spell", {
  GetSpellInfo = function(id) return { name = api.spellName(id), iconID = spellIcon(id), spellID = id, castTime = 0, minRange = 0, maxRange = 0 } end,
  GetSpellName = function(id) return api.spellName(id) end,
  GetSpellTexture = function(id) return spellIcon(id) end,
  GetSpellLink = function(id) return G.GetSpellLink(id) end,
  GetSpellDescription = function() return "" end,
  GetSpellCooldown = function() return { startTime = 0, duration = 0, isEnabled = true, modRate = 1 } end,
  IsSpellUsable = function() return true end,
  DoesSpellExist = function() return true end,
})
def("C_SpellBook", { GetSpellBookItemInfo = function() return nil end, IsSpellKnown = function(id) return WOW.char.spells[id] or false end })

------------------------------------------------------------------------
-- Reputation and quests
------------------------------------------------------------------------
WOW.factionNames = { [270] = "Zandalar Tribe", [529] = "Argent Dawn", [576] = "Timbermaw Hold", [609] = "Cenarion Circle",
  [59] = "Thorium Brotherhood", [749] = "Hydraxian Waterlords", [910] = "Brood of Nozdormu", [68] = "Undercity", [76] = "Orgrimmar",
  [81] = "Thunder Bluff", [530] = "Darkspear Trolls", [72] = "Stormwind", [47] = "Ironforge", [69] = "Darnassus", [54] = "Gnomeregan Exiles",
  [87] = "Bloodsail Buccaneers", [21] = "Booty Bay", [369] = "Gadgetzan", [470] = "Ratchet", [577] = "Everlook", [93] = "Magram Clan Centaur",
  [92] = "Gelkis Clan Centaur", [890] = "Silverwing Sentinels", [889] = "Warsong Outriders", [730] = "Stormpike Guard", [729] = "Frostwolf Clan",
  [509] = "The League of Arathor", [510] = "The Defilers" }
local THRESH = { [1] = -42000, -6000, -3000, 0, 3000, 9000, 21000, 42000 }
local function standing(id)
  local v = WOW.char.reps[id]
  if v == nil then return nil end
  if rawtype(v) == "table" then return v.standing, v.value end
  return v, THRESH[v] or 0
end
def("GetFactionInfoByID", function(id)
  local st, val = standing(id)
  if not st then return nil end
  local name = WOW.factionNames[id] or ("Faction " .. id)
  return name, "", st, THRESH[st] or 0, THRESH[st + 1] or 42999, val, false, false, false, false, true, false, false, id
end)
def("C_Reputation", {
  GetFactionDataByID = function(id)
    local st, val = standing(id)
    if not st then return nil end
    return { factionID = id, name = WOW.factionNames[id] or ("Faction " .. id), description = "", reaction = st,
      currentReactionThreshold = THRESH[st] or 0, nextReactionThreshold = THRESH[st + 1] or 42999, currentStanding = val,
      atWarWith = false, canToggleAtWar = false, isHeader = false, isCollapsed = false, isHeaderWithRep = false, isWatched = false,
      hasBonusRepGain = false, canSetInactive = false, isAccountWide = false }
  end,
  GetNumFactions = function() return 0 end,
})
def("C_QuestLog", { IsQuestFlaggedCompleted = function(id) return WOW.char.quests[id] or false end, GetQuestObjectives = function() return {} end })
def("IsQuestFlaggedCompleted", function(id) return WOW.char.quests[id] or false end)
def("C_GossipInfo", { GetText = function() return "" end, GetOptions = function() return {} end })
def("GetGossipText", function() return "" end)

------------------------------------------------------------------------
-- Maps (Classic uiMapIDs; synthetic sizes: every zone 3000 x 2000 yards)
------------------------------------------------------------------------
WOW.maps = {
  [1411] = "Durotar", [1412] = "Mulgore", [1413] = "The Barrens", [1416] = "Alterac Mountains", [1417] = "Arathi Highlands",
  [1418] = "Badlands", [1419] = "Blasted Lands", [1420] = "Tirisfal Glades", [1421] = "Silverpine Forest", [1422] = "Western Plaguelands",
  [1423] = "Eastern Plaguelands", [1424] = "Hillsbrad Foothills", [1425] = "The Hinterlands", [1426] = "Dun Morogh", [1427] = "Searing Gorge",
  [1428] = "Burning Steppes", [1429] = "Elwynn Forest", [1430] = "Deadwind Pass", [1431] = "Duskwood", [1432] = "Loch Modan",
  [1433] = "Redridge Mountains", [1434] = "Stranglethorn Vale", [1435] = "Swamp of Sorrows", [1436] = "Westfall", [1437] = "Wetlands",
  [1438] = "Teldrassil", [1439] = "Darkshore", [1440] = "Ashenvale", [1441] = "Thousand Needles", [1442] = "Stonetalon Mountains",
  [1443] = "Desolace", [1444] = "Feralas", [1445] = "Dustwallow Marsh", [1446] = "Tanaris", [1447] = "Azshara", [1448] = "Felwood",
  [1449] = "Un'Goro Crater", [1450] = "Moonglade", [1451] = "Silithus", [1452] = "Winterspring", [1453] = "Stormwind City",
  [1454] = "Orgrimmar", [1455] = "Ironforge", [1456] = "Thunder Bluff", [1457] = "Darnassus", [1458] = "Undercity",
  [1459] = "Alterac Valley", [1414] = "Kalimdor", [1415] = "Eastern Kingdoms", [947] = "Azeroth",
}
local KALIMDOR = { [1411] = 1, [1412] = 1, [1413] = 1, [1438] = 1, [1439] = 1, [1440] = 1, [1441] = 1, [1442] = 1, [1443] = 1, [1444] = 1,
  [1445] = 1, [1446] = 1, [1447] = 1, [1448] = 1, [1449] = 1, [1450] = 1, [1451] = 1, [1452] = 1, [1454] = 1, [1456] = 1, [1457] = 1 }
local function vec(x, y) local v = { x = x, y = y } function v.GetXY(self) return self.x, self.y end return v end
def("CreateVector2D", vec)
def("C_Map", {
  GetBestMapForUnit = function(u) if u == "player" then return WOW.char.map end end,
  GetPlayerMapPosition = function(m, u) if u == "player" and m == WOW.char.map then return vec(WOW.char.x, WOW.char.y) end end,
  GetMapInfo = function(id)
    local n = WOW.maps[id]
    if not n then return nil end
    local cont = (id == 1414 or id == 1415) and 2 or (id == 947 and 1) or 3
    return { mapID = id, name = n, mapType = cont, parentMapID = cont == 3 and (KALIMDOR[id] and 1414 or 1415) or 947, flags = 0 }
  end,
  GetWorldPosFromMapPos = function(id, pos)
    if not WOW.maps[id] then return nil end
    local base = id * 10
    return KALIMDOR[id] and 1 or 0, vec(base + (pos.y or 0) * 2000, base + (pos.x or 0) * 3000)
  end,
  GetMapPosFromWorldPos = function() return nil end,
  GetMapChildrenInfo = function() return {} end,
  GetMapArtID = function() return nil end,
  GetMapArtLayers = function() return {} end,
  GetMapArtLayerTextures = function() return {} end,
  GetMapGroupID = function() return nil end,
  SetUserWaypoint = function(p) WOW.waypoint = p end,
  ClearUserWaypoint = function() WOW.waypoint = nil end,
  HasUserWaypoint = function() return WOW.waypoint ~= nil end,
  GetUserWaypoint = function() return WOW.waypoint end,
  CanSetUserWaypointOnMap = function() return true end,
  GetMapRectOnMap = function() return 0, 1, 0, 1 end,
})
def("UiMapPoint", { CreateFromCoordinates = function(m, x, y) return { uiMapID = m, position = vec(x, y) } end,
  CreateFromVector2D = function(m, v) return { uiMapID = m, position = v } end })
def("C_SuperTrack", { SetSuperTrackedUserWaypoint = function() end, IsSuperTrackingUserWaypoint = function() return false end })
def("C_Minimap", { GetNumTrackingTypes = function() return 0 end, GetTrackingInfo = function() return nil end, SetTracking = function() end })
def("GetZoneText", function() return WOW.maps[WOW.char.map] or "" end)
def("GetRealZoneText", function() return WOW.maps[WOW.char.map] or "" end)
def("GetSubZoneText", function() return "" end)
def("GetMinimapZoneText", function() return WOW.maps[WOW.char.map] or "" end)
def("OpenWorldMap", function() record("call", "OpenWorldMap", 3) end)

------------------------------------------------------------------------
-- Loot, merchants, trainers, mail (closed windows: counts of 0)
------------------------------------------------------------------------
def("GetNumLootItems", function() return 0 end)
def("GetLootSlotLink", function() return nil end)
def("GetLootSlotInfo", function() return nil end)
def("GetLootSourceInfo", function() return nil end)
def("IsFishingLoot", function() return false end)
def("GetMerchantNumItems", function() return 0 end)
def("GetMerchantItemLink", function() return nil end)
def("GetMerchantItemInfo", function() return nil end)
def("C_MerchantFrame", { GetItemInfo = function() return nil end, GetNumItems = function() return 0 end })
def("GetNumTrainerServices", function() return 0 end)
def("GetTrainerServiceInfo", function() return nil end)
def("GetTrainerServiceSkillReq", function() return nil end)
def("GetSendMailItem", function() return nil end)
def("ClickSendMailItemButton", function() end)
def("SendMail", function() record("call", "SendMail", 3) end)
def("ATTACHMENTS_MAX_SEND", 12)
def("GetCraftDisplaySkillLine", function() return nil end)
def("GetNumCrafts", function() return 0 end)
def("GetCraftInfo", function() return nil end)
-- the classic trade skill API: off by default (this client has C_TradeSkillUI)

------------------------------------------------------------------------
-- CVars, bindings, macros, addons, sound, chat
------------------------------------------------------------------------
WOW.cvars = { Sound_MusicVolume = "0.4", Sound_AmbienceVolume = "0.6", Sound_SFXVolume = "1.0", autoLootDefault = "1" }
def("GetCVar", function(k) return WOW.cvars[k] end)
def("SetCVar", function(k, v) WOW.cvars[k] = tostring(v) return true end)
def("GetCVarBool", function(k) return WOW.cvars[k] == "1" end)
def("GetCVarDefault", function(k) return WOW.cvars[k] end)
def("C_CVar", { GetCVar = G.GetCVar, SetCVar = G.SetCVar, GetCVarBool = G.GetCVarBool, GetCVarDefault = G.GetCVarDefault, RegisterCVar = function() end })
WOW.bindings = {}
def("GetBindingKey", function(cmd) for k, v in pairs(WOW.bindings) do if v == cmd then return k end end end)
def("GetBindingAction", function(k) return WOW.bindings[k] or "" end)
def("SetBinding", function(k, cmd) WOW.bindings[k] = cmd return true end)
def("SetBindingClick", function(k, b) WOW.bindings[k] = "CLICK " .. tostring(b) return true end)
def("SaveBindings", function() end)
def("GetCurrentBindingSet", function() return 1 end)
def("GetBindingText", function(k) return k end)
def("SetOverrideBinding", function() end)
def("SetOverrideBindingClick", function() end)
def("ClearOverrideBindings", function() end)
def("GetMacroIndexByName", function() return 0 end)
def("GetMacroInfo", function() return nil end)
def("CreateMacro", function() return 1 end)
def("EditMacro", function() return 1 end)
def("PickupMacro", function() end)
def("GetNumMacros", function() return 0, 0 end)
WOW.addonsLoaded = { Nodewalker = true }
def("C_AddOns", {
  IsAddOnLoaded = function(n) return WOW.addonsLoaded[n] or false, WOW.addonsLoaded[n] or false end,
  LoadAddOn = function(n) if n == "Blizzard_Professions" then WOW.ensureProfessionsLoaded() return true end WOW.record("call", "LoadAddOn " .. tostring(n), 3) return false, "MISSING" end,
  GetAddOnMetadata = function(a, f) if f == "Version" then return "dev" end if f == "Title" then return a end end,
  GetAddOnInfo = function(a) return a, a, "", WOW.addonsLoaded[a] and true or false, WOW.addonsLoaded[a] and "INSECURE" or "MISSING", nil, false end,
  GetNumAddOns = function() return 1 end,
  IsAddOnLoadOnDemand = function() return false end,
  EnableAddOn = function() end,
})
def("IsAddOnLoaded", G.C_AddOns.IsAddOnLoaded)
def("LoadAddOn", G.C_AddOns.LoadAddOn)
def("GetAddOnMetadata", G.C_AddOns.GetAddOnMetadata)
def("GetAddOnInfo", G.C_AddOns.GetAddOnInfo)
WOW.sounds = {}
def("PlaySound", function(id) WOW.sounds[#WOW.sounds + 1] = id return true end)
def("PlaySoundFile", function(f) WOW.sounds[#WOW.sounds + 1] = f return true end)
def("StopSound", function() end)
def("SOUNDKIT", setmetatable({}, { __index = function(_, k) return 800 end }))
WOW.slash = function(cmd)
  local verb, rest = cmd:match("^(/%S+)%s*(.-)$")
  for k, fn in pairs(G.SlashCmdList) do
    for i = 1, 9 do
      local s = rawget(G, "SLASH_" .. k .. i)
      if not s then break end
      if s:lower() == verb:lower() then return WOW.safecall("slash " .. cmd, fn, rest, nil) end
    end
  end
  error("[mock] no slash command " .. verb)
end
def("SlashCmdList", {})
def("hash_SlashCmdList", {})
def("SecureCmdOptionParse", function(s) return (s:gsub("%[.-%]", ""):match("^%s*([^;]*)")) end)
def("ChatEdit_InsertLink", function(l) WOW.insertedLinks = (WOW.insertedLinks or 0) + 1 return false end)
def("ChatEdit_GetActiveWindow", function() return nil end)
def("ChatFrame_OpenChat", function() end)
def("ChatFrameUtil", { InsertLink = function() return false end, OpenChat = function() end, GetActiveWindow = function() return nil end })
def("HandleModifiedItemClick", function() return false end)
def("SetItemRef", function() end)

------------------------------------------------------------------------
-- Tooltip data processor (post-calls run when the mock sets an item or spell)
------------------------------------------------------------------------
WOW.tipPostCalls = {}
def("TooltipDataProcessor", { AddTooltipPostCall = function(t, fn) local l = WOW.tipPostCalls[t] or {} WOW.tipPostCalls[t] = l l[#l + 1] = fn end,
  AddLinePreCall = function() end, AddLinePostCall = function() end })
function api.tooltipPostCall(tip, kind, data)
  local E = G.Enum.TooltipDataType
  for _, t in ipairs({ E[kind], "ALL", E.All }) do
    for _, fn in ipairs(WOW.tipPostCalls[t] or {}) do WOW.safecall("tooltip post-call", fn, tip, data) end
  end
end

------------------------------------------------------------------------
-- Static popups (WOW.popups; tests accept with WOW.acceptPopup)
------------------------------------------------------------------------
def("StaticPopupDialogs", {})
WOW.popups = {}
def("StaticPopup_Show", function(which, a1, a2, data, insertFrame)
  local info = G.StaticPopupDialogs[which]
  if not info then return nil end
  local d = WOW.popupFrame
  if not d then
    d = WOW.CreateFrame("Frame", "StaticPopup1", G.UIParent)
    d:SetSize(320, 100)
    d:SetPoint("TOP", 0, -135)
    d.text = d:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    d.text:SetPoint("TOP", 0, -16)
    d.text:SetWidth(290)
    d.button1 = WOW.CreateFrame("Button", "StaticPopup1Button1", d)
    d.button2 = WOW.CreateFrame("Button", "StaticPopup1Button2", d)
    d.editBox = WOW.CreateFrame("EditBox", "StaticPopup1EditBox", d)
    d.editBox:Hide()
    WOW.popupFrame = d
  end
  d.which, d.data, d.data2 = which, data, nil
  d.text:SetText((info.text or ""):format(a1 or "", a2 or ""))
  d.editBox:SetShown(info.hasEditBox and true or false)
  d:Show()
  WOW.popups[#WOW.popups + 1] = { which = which, frame = d, data = data }
  if info.OnShow then WOW.safecall("popup OnShow", info.OnShow, d, data) end
  return d
end)
def("StaticPopup_Hide", function(which) local d = WOW.popupFrame if d and d.which == which then d:Hide() end end)
def("StaticPopup_Visible", function(which) local d = WOW.popupFrame if d and d:IsShown() and d.which == which then return "StaticPopup1", d end end)
function WOW.acceptPopup(which)
  local d = WOW.popupFrame
  if not (d and d:IsShown() and (not which or d.which == which)) then error("[mock] no popup " .. tostring(which) .. " shown") end
  local info = G.StaticPopupDialogs[d.which]
  d:Hide()
  if info.OnAccept then return WOW.safecall("popup OnAccept", info.OnAccept, d, d.data, d.data2) end
end

------------------------------------------------------------------------
-- Auctionator (off until WOW.setAuctionator(true))
------------------------------------------------------------------------
WOW.ah = {}        -- [itemID] = { price = copper, age = days, history = { {rawDay, minSeen, maxSeen, available} } }
WOW.ahSearches = {}
local Auctionator = {
  API = { v1 = {
    GetAuctionPriceByItemID = function(caller, id) local e = WOW.ah[id] return e and e.price or nil end,
    GetAuctionAgeByItemID = function(caller, id) local e = WOW.ah[id] return e and e.age or nil end,
    GetDisenchantPriceByItemID = function(caller, id) local e = WOW.ah[id] return e and e.de or nil end,
    GetDisenchantPriceByItemLink = function(caller, l) return nil end,
    RegisterForDBUpdate = function(caller, fn) WOW.ahDBCallbacks = WOW.ahDBCallbacks or {}; table.insert(WOW.ahDBCallbacks, fn) end,
    MultiSearch = function(caller, terms) WOW.ahSearches[#WOW.ahSearches + 1] = { kind = "MultiSearch", terms = terms } end,
    MultiSearchExact = function(caller, terms) WOW.ahSearches[#WOW.ahSearches + 1] = { kind = "MultiSearchExact", terms = terms } end,
    MultiSearchAdvanced = function(caller, terms) WOW.ahSearches[#WOW.ahSearches + 1] = { kind = "MultiSearchAdvanced", terms = terms } end,
  } },
  Database = { GetPriceHistory = function(self, id) local e = WOW.ah[tonumber(id)] return e and e.history or {} end },
  EventBus = {
    Register = function(self, listener, events)
      WOW.ahBus = WOW.ahBus or {}
      for _, ev in ipairs(events or {}) do WOW.ahBus[#WOW.ahBus + 1] = { ev = ev, l = listener } end
    end,
    Unregister = function() end, RegisterSource = function() end, Fire = function() end },
  AH = { Events = { ScanResultsUpdate = "ScanResultsUpdate" } },
}
WOW.Auctionator = Auctionator
function WOW.setAuctionator(on)
  rawset(G, "Auctionator", on and Auctionator or nil)
  WOW.addonsLoaded.Auctionator = on or nil
end
function WOW.ahUpdated() for _, fn in ipairs(WOW.ahDBCallbacks or {}) do WOW.safecall("Auctionator DB update", fn) end end
-- Auctionator's ScanResultsUpdate after a search (Shopping tab): listings = { [itemID] = { { unit price, count }, ... } }.
-- Entries as Auctionator sends them (the engine reads info[3] count, info[10] buyout, info[14] owner, info[17] item ID).
function WOW.ahListings(listings, gotAll, query)
  local results = {}
  for id, rows in pairs(listings) do
    for _, r in ipairs(rows) do
      local info = {}
      info[3], info[10], info[14], info[17] = r[2], r[1] * r[2], "Seller", id
      results[#results + 1] = { info = info, query = query or "q", page = 0 }
    end
  end
  for _, b in ipairs(WOW.ahBus or {}) do
    if b.ev == "ScanResultsUpdate" and b.l.ReceiveEvent then WOW.safecall("Auctionator ScanResultsUpdate", b.l.ReceiveEvent, b.l, b.ev, results, gotAll ~= false) end
  end
end

------------------------------------------------------------------------
-- Settings, misc frames and globals the addon expects
------------------------------------------------------------------------
WOW.settingsCategories = {}
def("Settings", {
  RegisterCanvasLayoutCategory = function(frame, name)
    local c = { name = name, frame = frame, ID = #WOW.settingsCategories + 1 }
    function c.GetID(self) return self.ID end
    WOW.settingsCategories[#WOW.settingsCategories + 1] = c
    return c
  end,
  RegisterAddOnCategory = function() end,
  OpenToCategory = function(id) WOW.openedSettings = id end,
  RegisterVerticalLayoutCategory = function(name) return { GetID = function() return name end } end,
})
def("Enum", setmetatable({
  TooltipDataType = { Item = 0, Spell = 1, Unit = 2, Corpse = 3, Object = 4, Currency = 5, Achievement = 9, Macro = 25, MinimapMouseover = 26, All = 99 },
  TooltipDataLineType = { None = 0, Blank = 1, UnitName = 2, SellPrice = 11 },
  ItemQuality = { Poor = 0, Common = 1, Standard = 1, Uncommon = 2, Good = 2, Rare = 3, Superior = 3, Epic = 4, Legendary = 5, Artifact = 6, Heirloom = 7 },
  ItemClass = { Consumable = 0, Container = 1, Weapon = 2, Gem = 3, Armor = 4, Reagent = 5, Projectile = 6, Tradegoods = 7, Recipe = 9, Quiver = 11, Questitem = 12, Key = 13, Miscellaneous = 15 },
  UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4, Micro = 5, Orphan = 6 },
  Profession = { FirstAid = 0, Blacksmithing = 1, Leatherworking = 2, Alchemy = 3, Herbalism = 4, Cooking = 5, Mining = 6, Tailoring = 7,
    Engineering = 8, Enchanting = 9, Fishing = 10, Skinning = 11, Jewelcrafting = 12, Inscription = 13, Archaeology = 14 },
  TradeskillRelativeDifficulty = { Optimal = 0, Medium = 1, Easy = 2, Trivial = 3 },
  SpellBookSpellBank = { Player = 0, Pet = 1 },
  BagIndex = { Bankbag = -4, Keyring = -2, Bank = -1, Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5, AccountBankTab_1 = 13 },
  CraftingReagentType = { Modifying = 0, Basic = 1, Finishing = 2, Automatic = 3 },
  ProfessionRarity = {},
}, { __index = function(t, k)
  local where = WOW.site(3)
  if where:find("^Blizzard:") then
    -- (Blizzard code building its tables from enums this client has: any values will do)
    local n = 0
    local e = setmetatable({}, { __index = function(et, ek) n = n + 1; rawset(et, ek, 1000 + n) return 1000 + n end })
    rawset(t, k, e)
    return e
  end
  record("global", "Enum." .. tostring(k), 3)
  return nil
end }))
-- the mock's own PROF enum ids follow Enum.Profession
for k, p in pairs(WOW.PROF) do p.enum = G.Enum.Profession[(p.name:gsub(" ", ""))] end

def("issecretvalue", nil)
def("UISpecialFrames", {})
def("RAID_CLASS_COLORS", setmetatable({}, { __index = function(t, k)
  local c = G.CreateColor and G.CreateColor(0.78, 0.61, 0.43, 1) or { r = 0.78, g = 0.61, b = 0.43 }
  c.colorStr = "ffc79c6e"
  rawset(t, k, c)
  return c
end }))
def("STANDARD_TEXT_FONT", "Fonts\\FRIZQT__.TTF")
def("UNIT_NAME_FONT", "Fonts\\FRIZQT__.TTF")
def("DAMAGE_TEXT_FONT", "Fonts\\FRIZQT__.TTF")
-- global strings (English)
local STRINGS = {
  CREATE_PROFESSION = "Create", PROFESSIONS_RECIPES_TAB_NAME = "Recipes", FILTER = "Filter", ACCEPT = "Accept", CANCEL = "Cancel",
  REMOVE = "Remove", OKAY = "Okay", YES = "Yes", NO = "No", CLOSE = "Close", SEARCH = "Search", NONE = "None", DEFAULT = "Default",
  ERR_NOT_IN_COMBAT = "You can't do that while in combat", TRADE_SKILLS = "Professions", TRADE_SKILL_TITLE = "%s",
  TRADESKILL_NAME_RANK = "%s %d/%d", TRADESKILL_NAME_RANK_WITH_MODIFIER = "%s %d |cff20ff20(+%d)|r/%d", CAP_REACHED_TRIAL = "Trial cap reached",
  LOOT_ITEM_SELF = "You receive loot: %s.", LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d.",
  LOOT_ITEM_PUSHED_SELF = "You receive item: %s.", LOOT_ITEM_PUSHED_SELF_MULTIPLE = "You receive item: %sx%d.",
  ERR_LEARN_RECIPE_S = "You have learned how to create a new item: %s.", ERR_LEARN_SPELL_S = "You have learned a new spell: %s.",
  RETRIEVING_ITEM_INFO = "Retrieving item information", SELL_PRICE = "Sell Price", PROFESSIONS_COLUMN_HEADER_REAGENTS = "Reagents",
  LIST_DELIMITER = ", ", RED_FONT_COLOR_CODE = "|cffff2020", GREEN_FONT_COLOR_CODE = "|cff20ff20", NORMAL_FONT_COLOR_CODE = "|cffffd200",
  HIGHLIGHT_FONT_COLOR_CODE = "|cffffffff", GRAY_FONT_COLOR_CODE = "|cff808080", FONT_COLOR_CODE_CLOSE = "|r",
  GUILD_TRADE_SKILL_VIEW_CRAFTERS = "View Crafters", TRADE_SKILLS_UNLEARNED_TAB = "Unlearned", TRADE_SKILLS_LEARNED_TAB = "Learned",
  SETTINGS = "Settings", KEY_BINDINGS = "Key Bindings", ADDONS = "AddOns", GAMEOPTIONS_MENU = "Options", HIDE = "Hide", SHOW = "Show",
  RESET = "Reset", BACK = "Back", NEXT = "Next", PREV = "Prev", NEW = "New", DELETE = "Delete", SAVE = "Save", EDIT = "Edit",
  NARRATION_OBJECT_DROPDOWN = "dropdown", TOOLTIP_DEFAULT_COLOR = "", SEARCH_BOX_INSTRUCTIONS = "Search",
}
for k, v in pairs(STRINGS) do def(k, v) end

-- chat frames: lines go to WOW.chat
local function chatFrame(name)
  local f = WOW.CreateFrame("ScrollingMessageFrame", name, G.UIParent)
  f:Hide()
  f.AddMessage = function(self, text, r, g, b) WOW.chat[#WOW.chat + 1] = { frame = name, text = tostring(text), t = WOW.now, ctx = WOW.ctx } end
  return f
end
def("DEFAULT_CHAT_FRAME", chatFrame("ChatFrame1"))
def("SELECTED_CHAT_FRAME", G.DEFAULT_CHAT_FRAME)
def("UIErrorsFrame", chatFrame("UIErrorsFrame"))
def("print", function(...)
  local t = {}
  for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
  WOW.chat[#WOW.chat + 1] = { frame = "print", text = table.concat(t, " "), t = WOW.now, ctx = WOW.ctx }
end)

-- UI panels
def("ShowUIPanel", function(f) if f then f:Show() end end)
def("HideUIPanel", function(f) if f then f:Hide() end end)
def("CloseAllWindows", function() return false end)
def("ToggleFrame", function(f) f:SetShown(not f:IsShown()) end)
def("CloseDropDownMenus", function() end)
