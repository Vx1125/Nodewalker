local ADDON, NW = ...

------------------------------------------------------------------------
-- Smart Tooltips: short Nodewalker sections added to the game's own item
-- and creature tooltips (Settings › Tooltips, /nw tips).
--
-- One hook per tooltip type, through the game's TooltipDataProcessor where
-- the client has it (WoW Forever does, as Auctionator and One For All use it),
-- else OnTooltipSetItem / OnTooltipSetUnit. Each tooltip gets each section
-- once per fill: a fill is marked done and the mark goes when the game clears
-- the tooltip. Only the hovered item or creature is looked up; no scans, no
-- per-frame work, and the one index (creature -> skinning loot) is built once.
------------------------------------------------------------------------
local TT = {}
NW.Tooltips = TT

local GOLD = { 0.84, 0.70, 0.40 }
local DIM = { 0.58, 0.55, 0.50 }
local RED = { 0.82, 0.46, 0.40 }
local DIMHEX = "|cff938c80"

local function st() return NW.db.settings end
local function on(key) local s = st() return s.tipOn ~= false and s[key] ~= false end
local function readable(v) return NW.Readable == nil or NW.Readable(v) end

-- the display mode: always, or only while a modifier is held
local function modifierOK()
  local m = st().tipMode or "always"
  if m == "shift" then return IsShiftKeyDown() end
  if m == "ctrl" then return IsControlKeyDown() end
  if m == "alt" then return IsAltKeyDown() end
  return true
end

local function icon(id) local t = NW.ItemIcon(id) return t and ("|T" .. t .. ":0|t ") or "" end
local function itemName(id)
  local n = NW.ItemInfo(id)
  if n then return n end
  local S = NW.SRC
  local d = S and S.items and S.items[id]
  return d and d[1] or ("item " .. id)
end
local function range(a, b) return a == b and tostring(a) or (a .. "-" .. b) end
local function pct(c)
  if c >= 0.9995 then return "" end
  local p = c * 100
  if math.abs(p - math.floor(p + 0.5)) < 0.05 then return ("%d%%"):format(math.floor(p + 0.5)) end
  return ("%.1f%%"):format(p)
end
-- bag count (not the bank), as Characters counts it
local function bagCount(id)
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id, false) or 0 end
  return GetItemCount and GetItemCount(id, false) or 0
end
-- auction price, or nil (never zero)
local function auction(id)
  local s = NW.PriceStats and NW.PriceStats(id)
  if not s then return nil end
  local p = s.flag and s.typical or s.today
  return (p and p > 0) and p or nil
end
local function money(v) return NW.Money(v, "mid") end

------------------------------------------------------------------------
-- Disenchanting
------------------------------------------------------------------------
local MUTED = { 0.76, 0.66, 0.45 } -- probabilities
local GREENISH = { 0.55, 0.78, 0.50 } -- a favourable choice
local AH_CUT = 0.05                -- the auction house keeps 5% of a sale
local BOUND_TEXT = { "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND", "ITEM_BNETACCOUNTBOUND" }

-- Can this copy go on the auction house? Bind on pickup and quest items never
-- can; any other copy can't once its tooltip says Soulbound (or account bound).
-- Only the hovered tooltip's first few lines are read.
local function bound(tip, itemID)
  local bind = select(14, NW.ItemInfo(itemID))
  if bind == 1 or bind == 4 then return true end
  local name = tip.GetName and tip:GetName()
  if not name then return false end
  for i = 2, math.min(tip:NumLines(), 6) do
    local fs = _G[name .. "TextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if t and readable(t) then
      for _, k in ipairs(BOUND_TEXT) do if _G[k] and t == _G[k] then return true end end
    end
  end
  return false
end

-- The best of the given choices, from exact copper: a list of { label, copper },
-- with copper false when it isn't known. Vendor goes first, so a tie (or a gain
-- under half a copper) stays with the certain vendor price. Any unknown choice
-- means there's no answer.
function TT.BestValue(choices)
  local best, bestV
  for _, c in ipairs(choices) do
    if c[2] == false then return nil end
    if not bestV or c[2] - bestV >= 0.5 then best, bestV = c[1], c[2] end
  end
  return best, bestV
end

-- The sell price the game's own tooltip shows (exact, as the game counts it),
-- or true when it shows one we can't read, or nil when it shows none.
local function nativeSell(tip, data)
  local lines = data and readable(data.lines) and data.lines
  local SP = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice
  if type(lines) == "table" then
    for _, l in ipairs(lines) do
      if type(l) == "table" and SP and l.type == SP then return (type(l.price) == "number" and l.price) or true end
    end
  end
  local name = SELL_PRICE and tip.GetName and tip:GetName()
  if not name then return nil end
  for i = 2, tip:NumLines() do
    local fs = _G[name .. "TextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if t and readable(t) and t:find(SELL_PRICE, 1, true) then return true end
  end
end

function TT.Disenchant(tip, itemID, data)
  if not on("tipDisenchant") then return end
  local out, how, quality, ilvl, incomplete = NW.DisenchantOutcomes(itemID)
  if not out then return end
  tip:AddLine(" ")
  tip:AddDoubleLine("Disenchant", incomplete and "Incomplete data" or (how == "classic" and "Classic data" or "By item level"),
    GOLD[1], GOLD[2], GOLD[3], DIM[1], DIM[2], DIM[3])
  local skill = NW.DisenchantSkill(quality, ilvl)
  local have = NW.ProfSkill and NW.ProfSkill("enchanting")
  if skill then
    local c = (not have or have < skill) and RED or DIM
    tip:AddLine("  Requires Enchanting " .. skill, c[1], c[2], c[3])
  end
  local counts, chances = on("tipCounts"), on("tipChances")
  local value, priced, missing = 0, 0, false -- copper, unrounded
  for _, o in ipairs(out) do
    local left = "  " .. icon(o[1]) .. (counts and (DIMHEX .. range(o[3], o[4]) .. "|r  ") or "") .. itemName(o[1])
    tip:AddDoubleLine(left, chances and (pct(o[2]) == "" and "100%" or pct(o[2])) or "", 1, 1, 1, MUTED[1], MUTED[2], MUTED[3])
    local p = auction(o[1])
    if p then value = value + p * (1 - AH_CUT) * o[2] * (o[3] + o[4]) / 2; priced = priced + 1 else missing = true end
  end
  if not on("tipValues") then return end
  local function cash(v) return NW.Money(v) end -- keeps the copper under 1 gold
  -- disenchant: average yield x chance x material price, after the cut
  local deText
  if incomplete then deText = "Unknown"
  elseif priced == 0 then deText = "No price"
  else deText = "~" .. cash(value) .. (missing and " |cffd17665+?|r" or "") end
  tip:AddDoubleLine("  Est. net value", deText, DIM[1], DIM[2], DIM[3], 1, 1, 1)
  -- vendor: the game's own figure when its tooltip shows one (no second line then);
  -- else the item's base price, less the repair cost when the game reports one
  -- (damaged gear sells for its price minus the repair, at least 1 copper, as
  -- cMaNGOS classic models it)
  local native = nativeSell(tip, data)
  local sell
  if type(native) == "number" then sell = native
  else
    sell = select(11, NW.ItemInfo(itemID)) or 0
    local rc = data and readable(data.repairCost) and data.repairCost
    if sell > 0 and type(rc) == "number" and rc > 0 then sell = math.max(1, sell - rc) end
  end
  if not native and sell > 0 then tip:AddDoubleLine("  Vendor", cash(sell), DIM[1], DIM[2], DIM[3], 1, 1, 1) end
  local canAuction = not bound(tip, itemID)
  local ah = auction(itemID)
  local ahNet = ah and ah * (1 - AH_CUT)
  -- gear sells rarely: one scan's cheapest listing isn't a price to plan on. Auction
  -- counts toward the advice once Auctionator has seen it on 3 days and today's
  -- price isn't a stray far from the usual one
  local st = ah and NW.PriceStats(itemID)
  local settled = st and (st.days or 0) >= 3 and not st.flag
  if canAuction then
    if ahNet and not settled then
      tip:AddDoubleLine("  Auction (listed)", "~" .. cash(ahNet), DIM[1], DIM[2], DIM[3], DIM[1], DIM[2], DIM[3])
    else
      tip:AddDoubleLine("  Auction (net)", ahNet and ("~" .. cash(ahNet)) or "No price", DIM[1], DIM[2], DIM[3], 1, 1, 1)
    end
  end
  -- what pays most, and what this character can do
  local canDE = have and (not skill or have >= skill)
  local deV = (not incomplete and not missing) and value or false
  local all, mine = {}, {}
  if sell > 0 then all[#all + 1] = { "Vendor", sell } mine[#mine + 1] = all[#all] end
  all[#all + 1] = { "Disenchant", deV }
  if canDE then mine[#mine + 1] = all[#all] end
  -- an unsettled listing is shown but left out of the advice; no listing at all leaves it open
  if canAuction and (settled or not ahNet) then all[#all + 1] = { "Auction", ahNet or false } mine[#mine + 1] = all[#all] end
  local G = GREENISH
  local function gain(v) return sell > 0 and ("+" .. cash(v - sell) .. " over vendor") or ("~" .. cash(v)) end
  local GHEX = ("|cff%02x%02x%02x"):format(math.floor(G[1] * 255 + 0.5), math.floor(G[2] * 255 + 0.5), math.floor(G[3] * 255 + 0.5))
  -- one line, the same in every case: which action, and what it adds over the vendor
  local function say(best, v)
    if not best then return end
    local right = best == "Vendor" and "Vendor" or (best .. "  " .. GHEX .. gain(v) .. "|r")
    tip:AddDoubleLine("  Best available option", right, DIM[1], DIM[2], DIM[3], 1, 1, 1)
  end
  local best, bestV = TT.BestValue(all)
  if best and (best ~= "Disenchant" or canDE) then say(best, bestV) return end
  -- you can't disenchant it (the requirement above is red): your own best
  -- choice, with what disenchanting would add beside it when that pays more
  local mb, mv = TT.BestValue(mine)
  if mb == "Vendor" then
    if best == "Disenchant" then
      tip:AddDoubleLine("  Potential return over vendor", "+" .. cash(bestV - sell), DIM[1], DIM[2], DIM[3], G[1], G[2], G[3])
    end
    tip:AddDoubleLine("  Best available option", "Vendor", DIM[1], DIM[2], DIM[3], 1, 1, 1)
  elseif mb then say(mb, mv)
  elseif not best then tip:AddLine("  Insufficient price data", DIM[1], DIM[2], DIM[3]) end
end

------------------------------------------------------------------------
-- Skinning
------------------------------------------------------------------------
local skinOf -- [npc] = { { item, chance %, min, max }, ... }, built on first use
local function skinIndex()
  if skinOf then return skinOf end
  skinOf = {}
  local S = NW.SRC
  for id, d in pairs(S and S.items or {}) do
    local t = d.skin
    for i = 1, #(t or {}), 4 do
      local l = skinOf[t[i]] or {}
      l[#l + 1] = { id, t[i + 1], t[i + 2], t[i + 3] }
      skinOf[t[i]] = l
    end
  end
  -- dungeon, raid and city creatures (no farming source, so not in items): tooltips only
  for npc, t in pairs(S and S.tipskin or {}) do
    local l = skinOf[npc] or {}
    for i = 4, #t, 4 do l[#l + 1] = { t[i], t[i + 1], t[i + 2], t[i + 3] } end
    skinOf[npc] = l
  end
  for _, l in pairs(skinOf) do table.sort(l, function(a, b) return a[2] > b[2] end) end
  return skinOf
end
TT.SkinIndex = skinIndex

local function npcOf(unit)
  local guid = UnitGUID(unit)
  if not readable(guid) or type(guid) ~= "string" then return nil end
  local kind, npc = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
  if kind ~= "Creature" then return nil end
  return tonumber(npc)
end

function TT.Skinning(tip, unit)
  if not on("tipSkinning") then return end
  local isPlayer = UnitIsPlayer(unit)
  if not readable(isPlayer) or isPlayer then return end
  local npc = npcOf(unit)
  if not npc then return end
  local S = NW.SRC
  local u = S and S.units[npc]
  local list = skinIndex()[npc]
  -- no entry, or Classic doesn't say it's skinnable: say nothing (missing data isn't "not skinnable")
  if not list and not (u and u[8]) then return end
  local lvl = UnitLevel(unit)
  if not readable(lvl) or not lvl or lvl <= 0 then lvl = (u and u[3]) or (S and S.tipskin and S.tipskin[npc] and S.tipskin[npc][3]) end
  local req = NW.Hunt and NW.Hunt.SkinReq(lvl)
  local have = NW.ProfSkill and NW.ProfSkill("skinning")
  tip:AddLine(" ")
  tip:AddDoubleLine("Skinning", "Classic data", GOLD[1], GOLD[2], GOLD[3], DIM[1], DIM[2], DIM[3])
  if req then
    local c = (not have or have < req) and RED or DIM
    tip:AddLine("  Requires Skinning " .. req, c[1], c[2], c[3])
  end
  if not list then
    tip:AddLine("  Skinnable; materials unknown", DIM[1], DIM[2], DIM[3])
    return
  end
  local counts, chances = on("tipCounts"), on("tipChances")
  for i = 1, math.min(3, #list) do
    local o = list[i]
    local left = "  " .. icon(o[1]) .. (counts and (DIMHEX .. range(o[3], o[4]) .. "|r  ") or "") .. itemName(o[1])
    local p = pct(o[2] / 100)
    tip:AddDoubleLine(left, chances and (p == "" and "100%" or p) or "", 1, 1, 1, MUTED[1], MUTED[2], MUTED[3])
  end
  if not on("tipValues") then return end
  -- one skin: chance x average yield x price, after the auction cut (exact copper)
  local value, priced, missing = 0, 0, false
  for _, o in ipairs(list) do
    local p = auction(o[1])
    if p then value = value + p * (1 - AH_CUT) * o[2] / 100 * (o[3] + o[4]) / 2; priced = priced + 1 else missing = true end
  end
  tip:AddDoubleLine("  Est. net value", priced == 0 and "No price" or ("~" .. NW.Money(value) .. (missing and " |cffd17665+?|r" or "")),
    DIM[1], DIM[2], DIM[3], 1, 1, 1)
end

------------------------------------------------------------------------
-- Character needs: saved shopping lists (Professions › Characters) that
-- still need this item. Your own list counts your bags live; an alt's uses
-- its bags as last saved, less what you've mailed it. Your bags count once:
-- first toward your own list, then what's left toward the alts.
------------------------------------------------------------------------
local needIndex, needAt = nil, 0
local function needs()
  local now = GetTime()
  if needIndex and now - needAt < 10 then return needIndex end
  needIndex, needAt = {}, now
  local shop, sent = NW.db.altShop or {}, NW.db.altSent or {}
  for ck, plans in pairs(shop) do
    for key, p in pairs(plans) do
      for _, it in ipairs(NW.AltTracked and not NW.AltTracked(ck, key) and {} or p.items or {}) do
        if it.id and it.g ~= "r" and it.g ~= "t" then
          local l = needIndex[it.id] or {}
          l[#l + 1] = { ck = ck, key = key, need = it.need or 0, have = it.have or 0, t = p.t,
            sent = (sent[ck] and sent[ck][it.id] and sent[ck][it.id].n) or 0 }
          needIndex[it.id] = l
        end
      end
    end
  end
  return needIndex
end
function TT.ForgetNeeds() needIndex = nil end

function TT.Needs(tip, itemID)
  if not on("tipNeeds") then return end
  local l = needs()[itemID]
  if not l then return end
  local me = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
  local bags = bagCount(itemID)
  -- one row per character: its plans' needs added up, its bags and your mail to it counted once
  local per, order = {}, {}
  for _, r in ipairs(l) do
    local c = per[r.ck]
    if not c then
      c = { need = 0, have = 0, sent = r.sent, profs = {} }
      per[r.ck] = c
      order[#order + 1] = r.ck
    end
    c.need = c.need + r.need
    c.have = math.max(c.have, r.have) -- the same bags, seen by each plan
    local prof = NW.PROF_BY_KEY and NW.PROF_BY_KEY[r.key]
    c.profs[#c.profs + 1] = prof and prof.name or r.key
  end
  local rows, mine, alts = {}, 0, 0
  for _, ck in ipairs(order) do
    local c = per[ck]
    local left
    if ck == me then
      left = math.max(0, c.need - bags)
      mine = c.need
    else
      left = math.max(0, c.need - c.have - c.sent)
      alts = alts + left
    end
    if left > 0 or ck == me then
      rows[#rows + 1] = { (ck == me and "You" or (ck:gsub("%-%??$", ""))) .. " " .. DIMHEX .. "· " .. table.concat(c.profs, ", ") .. "|r",
        left, ck == me }
    end
  end
  local spare = math.max(0, bags - mine)
  local still = math.max(0, mine - bags) + math.max(0, alts - spare)
  if #rows == 0 then return end
  tip:AddDoubleLine("Needed by", "saved lists", GOLD[1], GOLD[2], GOLD[3], DIM[1], DIM[2], DIM[3])
  table.sort(rows, function(a, b) if a[3] ~= b[3] then return a[3] end return a[2] > b[2] end)
  for i = 1, math.min(4, #rows) do tip:AddDoubleLine("  " .. rows[i][1], tostring(rows[i][2]), 1, 1, 1, 1, 1, 1) end
  if #rows > 4 then tip:AddLine("  " .. DIMHEX .. "+" .. (#rows - 4) .. " more|r") end
  tip:AddDoubleLine("  In your bags " .. bags, still > 0 and (still .. " still to get") or "covered", DIM[1], DIM[2], DIM[3], 1, 1, 1)
end

------------------------------------------------------------------------
-- Recipe items: the recipe they teach, whether you know it, and its skill-up colours
------------------------------------------------------------------------
local recipeOf -- [recipe item] = { profession key, recipe } (built on first use)
function TT.RecipeFor(itemID)
  if not recipeOf then
    recipeOf = {}
    for _, book in ipairs({ NW.RECIPES or {}, NW.CATALOG or {} }) do
      for key, list in pairs(book) do
        for _, r in ipairs(list) do
          if r.recipeItem and not recipeOf[r.recipeItem] then recipeOf[r.recipeItem] = { key, r } end
        end
      end
    end
  end
  return recipeOf[itemID]
end

local function hex(c) return ("|cff%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5)) end
local RANK = { { 1, 0.5, 0.25 }, { 1, 1, 0 }, { 0.25, 0.75, 0.25 }, { 0.5, 0.5, 0.5 } }

function TT.Recipe(tip, itemID)
  if not on("tipRecipes") then return end
  local hit = TT.RecipeFor(itemID)
  if not hit then return end
  local key, r = hit[1], hit[2]
  local prof = NW.PROF_BY_KEY and NW.PROF_BY_KEY[key]
  local learn = r.orange or r.yellow
  local have = NW.ProfSkill and NW.ProfSkill(key)
  local scanned = NW.charDB and NW.charDB.recipeScan and NW.charDB.recipeScan[key]
  local known = NW.charDB and NW.charDB.known and NW.charDB.known[key] and NW.charDB.known[key][r.name]
  local status, c
  if known then status, c = "Known", DIM
  elseif not have then status, c = "Not learned", RED
  elseif learn and have < learn then status, c = "Requires " .. learn, RED
  elseif scanned then status, c = "Learnable", { 0.55, 0.78, 0.50 }
  else status, c = "", DIM end -- the profession hasn't been opened yet: known or not is unknown
  tip:AddLine(" ")
  tip:AddDoubleLine((prof and prof.name or key) .. (learn and (" " .. learn) or ""), status, GOLD[1], GOLD[2], GOLD[3], c[1], c[2], c[3])
  local ranks = {}
  for i, v in ipairs({ r.orange, r.yellow, r.green, r.grey }) do
    if v then ranks[#ranks + 1] = hex(RANK[i]) .. v .. "|r" end
  end
  if #ranks > 1 then tip:AddDoubleLine("  Skill-ups", table.concat(ranks, "  "), DIM[1], DIM[2], DIM[3], 1, 1, 1) end
end

------------------------------------------------------------------------
-- Cloth reputation: what's left to Exalted with each capital, in cloth
------------------------------------------------------------------------
-- cMaNGOS classic-db @ 13e9337 (GPL-3.0), quest_template: each quartermaster's one-time
-- donations of 60 Wool, Silk, Mageweave and Runecloth (150 reputation each), then
-- Additional Runecloth, 20 for 50, repeatable. WoW Classic values; Forever unconfirmed.
local WOOL, SILK, MAGE, RUNE = 2592, 4306, 4338, 14047
local DONATION, EXTRA, EXTRA_CLOTH = 150, 50, 20
local EXALTED = 42000 -- from the start of Neutral
local CLOTH_FACTIONS = {
  Horde = {
    { 76, "Orgrimmar", { [WOOL] = 7826, [SILK] = 7827, [MAGE] = 7831, [RUNE] = 7824 } },
    { 68, "Undercity", { [WOOL] = 7813, [SILK] = 7814, [MAGE] = 7817, [RUNE] = 7818 } },
    { 81, "Thunder Bluff", { [WOOL] = 7820, [SILK] = 7821, [MAGE] = 7822, [RUNE] = 7823 } },
    { 530, "Darkspear Trolls", { [WOOL] = 7833, [SILK] = 7834, [MAGE] = 7835, [RUNE] = 7836 } },
  },
  Alliance = {
    { 72, "Stormwind", { [WOOL] = 7791, [SILK] = 7793, [MAGE] = 7794, [RUNE] = 7795 } },
    { 47, "Ironforge", { [WOOL] = 7802, [SILK] = 7803, [MAGE] = 7804, [RUNE] = 7805 } },
    { 69, "Darnassus", { [WOOL] = 7792, [SILK] = 7798, [MAGE] = 7799, [RUNE] = 7800 } },
    { 54, "Gnomeregan Exiles", { [WOOL] = 7807, [SILK] = 7808, [MAGE] = 7809, [RUNE] = 7811 } },
  },
}
TT.CLOTH_FACTIONS = CLOTH_FACTIONS

local function questDone(q)
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
    local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, q) if ok and readable(v) then return v and true or false end
  end
  if IsQuestFlaggedCompleted then local ok, v = pcall(IsQuestFlaggedCompleted, q) if ok and readable(v) then return v and true or false end end
  return false
end

-- reputation from the start of Neutral, or nil when the game doesn't know the faction yet
local function standing(factionID)
  -- the current client's call first (a table; currentStanding counts from the start of Neutral)
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local ok, d = pcall(C_Reputation.GetFactionDataByID, factionID)
    if ok and type(d) == "table" and d.name and readable(d.currentStanding) and type(d.currentStanding) == "number" then
      return d.currentStanding, d.reaction
    end
  end
  if GetFactionInfoByID then
    local ok, name, _, sid, _, _, value = pcall(GetFactionInfoByID, factionID)
    if ok and name and readable(value) and type(value) == "number" then return value, sid end
  end
  return nil
end

-- what one faction still needs: reputation, Runecloth, and the open one-time donations
function TT.ClothPlan(f, value)
  local need = math.max(0, EXALTED - value)
  local mult = 1
  local race = UnitRace and select(2, UnitRace("player"))
  if race == "Human" then mult = 1.1 end -- Diplomacy: +10% reputation
  local plan = { need = need, rune = 0, open = {} }
  for _, item in ipairs({ WOOL, SILK, MAGE, RUNE }) do
    if need > 0 and not questDone(f[3][item]) then
      plan.open[item] = true
      need = need - DONATION * mult
      if item == RUNE then plan.rune = plan.rune + 60 end
    end
  end
  if need > 0 then plan.rune = plan.rune + math.ceil(need / (EXTRA * mult) - 1e-9) * EXTRA_CLOTH end
  return plan
end

local function num(n)
  if BreakUpLargeNumbers then local ok, v = pcall(BreakUpLargeNumbers, n) if ok and v then return v end end
  return tostring(n)
end

function TT.Cloth(tip, itemID)
  if not on("tipCloth") then return end
  if itemID ~= WOOL and itemID ~= SILK and itemID ~= MAGE and itemID ~= RUNE then return end
  local side = UnitFactionGroup and UnitFactionGroup("player")
  local list = side and CLOTH_FACTIONS[side]
  if not list then return end
  local rows = {}
  for _, f in ipairs(list) do
    local value = standing(f[1])
    if value then
      local plan = TT.ClothPlan(f, value)
      local right
      if plan.need <= 0 then right = DIMHEX .. "Exalted|r"
      elseif itemID == RUNE then right = num(plan.rune) .. " Runecloth"
      elseif plan.open[itemID] then right = "Donation +" .. DONATION
      end
      if right then rows[#rows + 1] = { f[2], right, plan } end
    end
  end
  if #rows == 0 then return end
  tip:AddLine(" ")
  tip:AddDoubleLine("Reputation to Exalted", "Classic data", GOLD[1], GOLD[2], GOLD[3], DIM[1], DIM[2], DIM[3])
  local price = itemID == RUNE and on("tipValues") and auction(RUNE)
  for _, r in ipairs(rows) do
    local right = r[2]
    if price and r[3].rune > 0 then right = right .. "  " .. DIMHEX .. "~" .. NW.Money(r[3].rune * price, "mid") .. "|r" end
    tip:AddDoubleLine("  " .. r[1], right, 1, 1, 1, 1, 1, 1)
  end
end

------------------------------------------------------------------------
-- Herb and ore nodes in the world: the skill they need and what they give
------------------------------------------------------------------------
function TT.Node(tip, name)
  if not on("tipNodes") then return end
  local node = NW.NODES and NW.NODES[name]
  local item = NW.NODE_ITEMS and NW.NODE_ITEMS[name]
  if not node then return end
  local prof = node[1] == "ore" and "mining" or "herbalism"
  local label = node[1] == "ore" and "Mining" or "Herbalism"
  tip:AddLine(" ")
  tip:AddLine(label, GOLD[1], GOLD[2], GOLD[3])
  local req = node[2]
  if req then
    local have = NW.ProfSkill and NW.ProfSkill(prof)
    local c = (not have or have < req) and RED or DIM
    tip:AddLine("  Requires " .. label .. " " .. req, c[1], c[2], c[3])
  end
  if item then
    local right = ""
    if on("tipValues") then
      local p = auction(item)
      right = p and ("~" .. NW.Money(p * (1 - AH_CUT)) .. " each") or "No price"
    end
    tip:AddDoubleLine("  " .. icon(item) .. itemName(item), right, 1, 1, 1, 1, 1, 1)
  end
end

------------------------------------------------------------------------
-- The hooks
------------------------------------------------------------------------
local done = setmetatable({}, { __mode = "k" }) -- [tooltip] = what this fill already has
local watched = setmetatable({}, { __mode = "k" })
local function watch(tip)
  if watched[tip] or not tip.HookScript then return end
  watched[tip] = true
  tip:HookScript("OnTooltipCleared", function(t) done[t] = nil end)
end

local function itemFrom(tip, data)
  if data and type(data.id) == "number" then return data.id end
  local _, link = tip:GetItem()
  return readable(link) and type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function onItem(tip, data)
  if not NW.db or st().tipOn == false then return end
  if tip.IsForbidden and tip:IsForbidden() then return end
  if not modifierOK() then return end
  local id = itemFrom(tip, data)
  if not id then return end
  local mark = "i" .. id
  local d = done[tip]
  if d and d[1] == mark and tip:NumLines() >= d[2] then return end -- this fill has them already
  watch(tip)
  local n = tip:NumLines()
  pcall(TT.Disenchant, tip, id, data)
  pcall(TT.Recipe, tip, id)
  pcall(TT.Cloth, tip, id)
  pcall(TT.Needs, tip, id)
  done[tip] = { mark, tip:NumLines() }
  if tip:NumLines() > n then tip:Show() end
end

local function onUnit(tip)
  if not NW.db or st().tipOn == false then return end
  if tip.IsForbidden and tip:IsForbidden() then return end
  if not modifierOK() then return end
  local _, unit = tip:GetUnit()
  if not readable(unit) or not unit then return end
  local npc = npcOf(unit)
  if not npc then return end
  local mark = "u" .. npc
  local d = done[tip]
  if d and d[1] == mark and tip:NumLines() >= d[2] then return end
  watch(tip)
  local n = tip:NumLines()
  pcall(TT.Skinning, tip, unit)
  done[tip] = { mark, tip:NumLines() }
  if tip:NumLines() > n then tip:Show() end
end
-- a world object's tooltip (a herb or a vein): its first line is the node's name
local function onObject(tip)
  if not NW.db or st().tipOn == false then return end
  if tip.IsForbidden and tip:IsForbidden() then return end
  if not modifierOK() then return end
  if tip.GetUnit then local _, unit = tip:GetUnit() if unit then return end end
  if tip.GetItem then local _, link = tip:GetItem() if link then return end end
  local name = tip.GetName and tip:GetName()
  local fs = name and _G[name .. "TextLeft1"]
  local text = fs and fs.GetText and fs:GetText()
  if not (text and readable(text) and type(text) == "string") then return end
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  if not (NW.NODES and NW.NODES[text]) then return end
  local mark = "n" .. text
  local d = done[tip]
  if d and d[1] == mark and tip:NumLines() >= d[2] then return end
  watch(tip)
  local n = tip:NumLines()
  pcall(TT.Node, tip, text)
  done[tip] = { mark, tip:NumLines() }
  if tip:NumLines() > n then tip:Show() end
end
TT.OnItem, TT.OnUnit, TT.OnObject = onItem, onUnit, onObject
if GameTooltip and GameTooltip.HookScript then GameTooltip:HookScript("OnShow", function(t) onObject(t) end) end
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Object then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, function(tip) if tip == GameTooltip then onObject(tip) end end)
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
    if tip == GameTooltip or tip == ItemRefTooltip then onItem(tip, data) end
  end)
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tip)
    if tip == GameTooltip then onUnit(tip) end
  end)
else
  for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
    if tip and tip.HookScript then tip:HookScript("OnTooltipSetItem", function(t) onItem(t) end) end
  end
  if GameTooltip and GameTooltip.HookScript then GameTooltip:HookScript("OnTooltipSetUnit", function(t) onUnit(t) end) end
end

-- Holding or letting go of the modifier refills a shown tooltip, where the game can
NW.On("MODIFIER_STATE_CHANGED", function()
  if not NW.db or (st().tipMode or "always") == "always" or st().tipOn == false then return end
  if GameTooltip:IsShown() and GameTooltip.RefreshData then
    done[GameTooltip] = nil
    pcall(GameTooltip.RefreshData, GameTooltip)
  end
end)
