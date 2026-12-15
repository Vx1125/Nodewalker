local ADDON, NW = ...
NW.charDB = { known = {}, recipeScan = {}, recipeScanAt = {} } -- replaced at login

------------------------------------------------------------------------
-- Profession leveling engine
--
-- Recipe data (orange/yellow/green/grey skill, reagents) + live prices
-- -> the cheapest way to each skill point -> a step-by-step plan with a
-- shopping list. Prices come from Auctionator when it has scanned, from
-- vendor prices seen at merchants, or from rough estimates.
------------------------------------------------------------------------
NW.RECIPES = {}

NW.PROFS = {
  { key = "alchemy",        name = "Alchemy",        kind = "craft",  icon = "Interface\\Icons\\Trade_Alchemy" },
  { key = "blacksmithing",  name = "Blacksmithing",  kind = "craft",  icon = "Interface\\Icons\\Trade_BlackSmithing" },
  { key = "enchanting",     name = "Enchanting",     kind = "craft",  icon = "Interface\\Icons\\Trade_Engraving" },
  { key = "engineering",    name = "Engineering",    kind = "craft",  icon = "Interface\\Icons\\Trade_Engineering" },
  { key = "leatherworking", name = "Leatherworking", kind = "craft",  icon = "Interface\\Icons\\INV_Misc_ArmorKit_17" },
  { key = "tailoring",      name = "Tailoring",      kind = "craft",  icon = "Interface\\Icons\\Trade_Tailoring" },
  { key = "cooking",        name = "Cooking",        kind = "craft",  icon = "Interface\\Icons\\INV_Misc_Food_15", secondary = true },
  { key = "firstaid",       name = "First Aid",      kind = "craft",  icon = "Interface\\Icons\\Spell_Holy_SealOfSacrifice", secondary = true },
  { key = "herbalism",      name = "Herbalism",      kind = "gather", icon = "Interface\\Icons\\Trade_Herbalism" },
  { key = "mining",         name = "Mining",         kind = "gather", icon = "Interface\\Icons\\Trade_Mining" },
  { key = "skinning",       name = "Skinning",       kind = "gather", icon = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01" },
  { key = "fishing",        name = "Fishing",        kind = "gather", icon = "Interface\\Icons\\Trade_Fishing", secondary = true },
}
NW.PROF_BY_KEY, NW.PROF_BY_NAME = {}, {}
for _, p in ipairs(NW.PROFS) do NW.PROF_BY_KEY[p.key] = p; NW.PROF_BY_NAME[p.name] = p end

-- R(name, orange, yellow, green, grey, source, createdID, "id:n,id:n", yield)
function NW.RecipeAdder(key)
  NW.RECIPES[key] = NW.RECIPES[key] or {}
  local list = NW.RECIPES[key]
  return function(name, o, y, g, gr, src, id, reagents, yield)
    local r = { name = name, orange = o, yellow = y, green = g, grey = gr, src = src, yield = yield or 1, reagents = {} }
    if type(id) == "string" and id:sub(1, 1) == "s" then r.spell = tonumber(id:sub(2)) else r.item = id end
    for rid, n in reagents:gmatch("(%d+):(%d+)") do r.reagents[#r.reagents + 1] = { tonumber(rid), tonumber(n) } end
    list[#list + 1] = r
  end
end

-- The item that teaches a recipe (Pattern: ..., Plans: ...), by recipe name
function NW.RecipeItems(key, map)
  for _, r in ipairs(NW.RECIPES[key] or {}) do
    if map[r.name] then r.recipeItem = map[r.name] end
  end
end

-- The full recipe list (Professions/Catalog.lua). Recipes already in the
-- leveling data get what they lack; the rest are kept for the Recipes view.
NW.CATALOG, NW.RANK_FEE = {}, {}
function NW.CatalogAdder(key)
  NW.CATALOG[key] = {}
  local list, byName, byItem = NW.CATALOG[key], {}, {}
  for _, r in ipairs(NW.RECIPES[key] or {}) do
    byName[r.name] = r
    if r.item then byItem[r.item] = r end
  end
  return function(name, learn, y, g, gr, id, recipeItem, fee, where, reagents, yield)
    if where == "" then where = nil end
    local r = byName[name] or (type(id) == "number" and byItem[id]) or nil
    if r then
      r.fee, r.where = fee, where
      r.recipeItem = r.recipeItem or recipeItem
      return
    end
    local trainer = where and (where:find("^[TB]") ~= nil) or false
    -- learn can sit above yellow (taught late): the list shows when you can learn it
    local e = { name = name, orange = (learn > 0 and learn ~= y) and learn or nil, yellow = y, green = g, grey = gr, yield = yield or 1,
      reagents = {}, fee = fee, where = where, recipeItem = recipeItem, catalog = true, src = trainer and "trainer" or "recipe" }
    if type(id) == "string" then e.spell = tonumber(id:sub(2)) else e.item = id end
    for rid, n in reagents:gmatch("(%d+):(%d+)") do e.reagents[#e.reagents + 1] = { tonumber(rid), tonumber(n) } end
    list[#list + 1] = e
  end
end

-- Does this recipe name belong to a profession, going by the recipe lists?
-- true: yes; false: only to other professions; nil: not in the lists at all
local ownerOf
-- The game's own spelling of a recipe can differ from the data's in letter case
-- ("Double-stitched Woolen Shoulders"): the data's name for it, so what you know is found.
local canonOf
function NW.CanonRecipeName(key, name)
  if type(name) ~= "string" then return name end
  if not canonOf then
    canonOf = {}
    for _, src in ipairs({ NW.RECIPES, NW.CATALOG }) do
      for k, list in pairs(src) do
        canonOf[k] = canonOf[k] or {}
        for _, r in ipairs(list) do canonOf[k][r.name:lower()] = canonOf[k][r.name:lower()] or r.name end
      end
    end
  end
  local t = canonOf[key]
  return t and t[name:lower()] or name
end

function NW.RecipeBelongs(name, key)
  if not ownerOf then
    ownerOf = {}
    for _, src in ipairs({ NW.RECIPES, NW.CATALOG }) do
      for k, list in pairs(src) do
        for _, r in ipairs(list) do
          ownerOf[r.name] = ownerOf[r.name] or {}
          ownerOf[r.name][k] = true
        end
      end
    end
  end
  local o = ownerOf[name]
  if not o then return nil end
  return o[key] or false
end

-- The same question asked of the game, by recipe ID: is this recipe filed
-- under this profession's skill line? nil when the game can't say.
local SKILL_LINE = { alchemy = 171, blacksmithing = 164, enchanting = 333, engineering = 202, leatherworking = 165,
  tailoring = 197, cooking = 185, firstaid = 129, mining = 186, herbalism = 182, skinning = 393, fishing = 356 }
NW.SKILL_LINE = SKILL_LINE
-- The profession the window shows right now, asked of the game (not the last scan,
-- which lags when you switch professions quickly). nil when the game doesn't say.
local KEY_BY_LINE
function NW.OpenTradeKey()
  local T = C_TradeSkillUI
  if not (T and T.GetBaseProfessionInfo) then return nil end
  local ok, info = pcall(T.GetBaseProfessionInfo)
  local id = ok and info and info.professionID
  if not id or id == 0 then return nil end
  if not KEY_BY_LINE then
    KEY_BY_LINE = {}
    for k, line in pairs(SKILL_LINE) do KEY_BY_LINE[line] = k end
  end
  return KEY_BY_LINE[id]
end
local lineMemo = {}
function NW.RecipeLineIs(id, key, baseID, baseName)
  local T = C_TradeSkillUI
  if not (id and T and T.GetTradeSkillLineForRecipe) then return nil end
  local m = lineMemo[id]
  if not m then
    local ok, line, lineName, parent = pcall(T.GetTradeSkillLineForRecipe, id)
    if not ok or not line then return nil end
    m = { line, parent, lineName }
    lineMemo[id] = m
  end
  local want = SKILL_LINE[key]
  if want and (m[1] == want or m[2] == want) then return true end
  if baseID and (m[1] == baseID or m[2] == baseID) then return true end
  if baseName and m[3] == baseName then return true end
  -- only a clear "another profession's" counts as no
  for _, other in pairs(SKILL_LINE) do
    if m[1] == other or m[2] == other then return false end
  end
  return nil
end

-- Recipes never used for leveling: cooldowns (transmutes), camp objects, raid-only
NW.NO_LEVEL = {}
for _, n in ipairs({ "Gold Bar", "Truesilver Bar", "Essence of Fire", "Arcanite Bar", "Living Essence", "Essence of Water",
  "Essence of Earth", "Legionite Bar", "Essence of Air", "Essence of Undeath", "Alchemy Laboratory", "Elemental Fire",
  "Gurubashi Mojo Madness", "Refined Scale of Onyxia" }) do NW.NO_LEVEL[n] = true end

-- Training ranks: skill cap, and what you need to learn the next one
NW.RANKS = {
  { cap = 75,  name = "Apprentice" },
  { cap = 150, name = "Journeyman", skill = 50,  level = 10 },
  { cap = 225, name = "Expert",     skill = 125, level = 20 },
  { cap = 300, name = "Artisan",    skill = 200, level = 35 },
}

-- Where the higher ranks are taught, from the original game: { who or what, where }.
-- Journeyman is taught by any trainer.
-- What a rank's quest asks for: { item, count }
local CLAMLETTE = { { 12207, 12 }, { 7974, 10 }, { 8932, 20 } } -- Giant Egg, Zesty Clam Meat, Alterac Swiss
NW.RANK_WHERE = {
  alchemy = {
    Expert = { Horde = { "Doctor Herbert Halsey", "Undercity", 1458, 47.8, 73.3 }, Alliance = { "Ainethil", "Darnassus", 1457, 54.9, 24.0 } },
    Artisan = { Horde = { "Rogvar", "Stonard, Swamp of Sorrows", 1435, 48.5, 55.9 }, Alliance = { "Kylanna Windwhisper", "Feathermoon, Feralas", 1444, 32.6, 43.8 } },
  },
  blacksmithing = {
    Expert = { Horde = { "Saru Steelfury", "Orgrimmar", 1454, 82.4, 23.0 }, Alliance = { "Bengus Deepforge", "Ironforge", 1455, 52.6, 41.5 } },
    Artisan = { Horde = { "Brikk Keencraft", "Booty Bay, Stranglethorn Vale", 1434, 29.0, 75.6 }, Alliance = { "Brikk Keencraft", "Booty Bay, Stranglethorn Vale", 1434, 29.0, 75.6 } },
  },
  enchanting = {
    Expert = { Horde = { "Hgarth", "Sun Rock Retreat, Stonetalon Mountains", 1442, 49.2, 57.2 }, Alliance = { "Kitta Firewind", "Tower of Azora, Elwynn Forest", 1429, 64.9, 70.7 } },
    Artisan = { Horde = { "Annora", "inside Uldaman, Badlands", 1418, 44.6, 12.1 }, Alliance = { "Annora", "inside Uldaman, Badlands", 1418, 44.6, 12.1 } },
  },
  engineering = {
    Expert = { Horde = { "Roxxik", "Orgrimmar", 1454, 76.2, 25.2 }, Alliance = { "Springspindle Fizzlegear", "Ironforge", 1455, 68.5, 43.5 } },
    Artisan = { Horde = { "Buzzek Bracketswing", "Gadgetzan, Tanaris", 1446, 52.3, 27.7 }, Alliance = { "Buzzek Bracketswing", "Gadgetzan, Tanaris", 1446, 52.3, 27.7 } },
  },
  leatherworking = {
    Expert = { Horde = { "Una", "Thunder Bluff", 1456, 41.5, 42.6 }, Alliance = { "Telonis", "Darnassus", 1457, 64.4, 21.5 } },
    Artisan = { Horde = { "Hahrana Ironhide", "Camp Mojache, Feralas", 1444, 74.4, 43.0 }, Alliance = { "Drakk Stonehand", "Aerie Peak, The Hinterlands", 1425, 13.4, 43.5 } },
  },
  tailoring = {
    Expert = { Horde = { "Josef Gregorian", "Undercity", 1458, 70.8, 30.7 }, Alliance = { "Georgio Bolero", "Stormwind", 1453, 53.1, 81.4 } },
    Artisan = { Horde = { "Daryl Stack", "Tarren Mill, Hillsbrad Foothills", 1424, 63.8, 20.8 }, Alliance = { "Timothy Worthington", "Theramore, Dustwallow Marsh", 1445, 66.2, 51.8 } },
  },
  cooking = {
    Expert = { Horde = { "Expert Cookbook: Wulan", "Shadowprey Village, Desolace", 1443, 26.2, 69.7 }, Alliance = { "Expert Cookbook: Shandrina", "Mystral Lake, Ashenvale", 1440, 49.6, 67.0 } },
    Artisan = { Horde = { "Quest from Dirge Quikcleave", "Gadgetzan, Tanaris", 1446, 52.6, 28.1, CLAMLETTE }, Alliance = { "Quest from Dirge Quikcleave", "Gadgetzan, Tanaris", 1446, 52.6, 28.1, CLAMLETTE } },
  },
  firstaid = {
    Expert = { Horde = { "First Aid book: Balai Lok'Wein", "Brackenwall Village, Dustwallow Marsh", 1445, 36.5, 30.4 }, Alliance = { "First Aid book: Deneb Walker", "Stromgarde, Arathi Highlands", 1417, 27.0, 58.8 } },
    Artisan = { Horde = { "Quest from Doctor Gregory Victor", "Hammerfall, Arathi Highlands", 1417, 73.4, 36.9, nil, "Triage: save 15 patients. Nothing to bring." }, Alliance = { "Quest from Doctor Gustaf VanHowzen", "Theramore, Dustwallow Marsh", 1445, 67.8, 49.0, nil, "Triage: save 15 patients. Nothing to bring." } },
  },
}
-- Returns who and where for your faction
function NW.RankWhere(key, rankName)
  local w = NW.RANK_WHERE[key] and NW.RANK_WHERE[key][rankName]
  if not w then return end
  local e = w[UnitFactionGroup and UnitFactionGroup("player") or "Horde"] or w.Horde
  return e[1], e[2], e[3], e[4], e[5], e[6], e[7]
end

-- Pin a spot on the world map and track it. x, y are 0-100.
-- Vendors that sell a recipe item (Materials/SourceData.lua, pfQuest: Classic data), your
-- faction's first and one in your zone ahead of the rest: { name, zone, x, y, mapID, ok }
function NW.RecipeVendors(item)
  local S = NW.SRC
  local list = {}
  if not (S and S.vendors and item) then return list end
  -- WoW Forever vendors the Classic data doesn't have (Pix Xizzix's flask recipes), with their cost
  for _, v in ipairs(S.fvendors and S.fvendors[item] or {}) do
    local zone = S.zones[v[2]]
    list[#list + 1] = { name = v[1], zone = zone, x = v[3], y = v[4], ok = true, here = zone == (GetRealZoneText and GetRealZoneText()),
      mapID = NW.ZoneID and NW.ZoneID(zone), cost = v[6] ~= "" and v[6] or nil, forever = true }
  end
  local fac = UnitFactionGroup and UnitFactionGroup("player")
  local myF = fac == "Alliance" and "A" or fac == "Horde" and "H" or ""
  local here = GetRealZoneText and GetRealZoneText()
  for _, npc in ipairs(S.vendors[item] or {}) do
    local u, at = S.units[npc], S.vendorAt and S.vendorAt[npc]
    if u and at then
      local zone = S.zones[at[1]]
      local ok = (u[6] or "") == "" or myF == "" or u[6]:find(myF, 1, true) ~= nil
      list[#list + 1] = { name = u[1], zone = zone, x = at[2], y = at[3], ok = ok, here = zone == here,
        mapID = NW.ZoneID and NW.ZoneID(zone) }
    end
  end
  table.sort(list, function(a, b)
    if a.ok ~= b.ok then return a.ok end
    if a.here ~= b.here then return a.here end
    if a.zone ~= b.zone then return a.zone < b.zone end
    return a.name < b.name
  end)
  return list
end

function NW.PinMap(mapID, x, y, label)
  local ok = pcall(function()
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID, x / 100, y / 100))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
  end)
  if ok and OpenWorldMap then pcall(OpenWorldMap, mapID) end
  if not ok then
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    NW.Print(("%s: %s %.1f, %.1f"):format(label or "Go to", info and info.name or "", x, y))
  end
  return ok
end

------------------------------------------------------------------------
-- Your skill in each profession
------------------------------------------------------------------------
local skillCache, skillAt = {}, -10
local function scanSkills()
  local out = {}
  if GetProfessions and GetProfessionInfo then
    local ok, a, b, c, d, e, f = pcall(GetProfessions)
    if ok then
      local list = { a, b, c, d, e, f }
      for i = 1, 6 do
        local idx = list[i]
        if idx then
          local name, _, rank, max, _, _, _, mod = GetProfessionInfo(idx)
          if name then out[name] = { rank = rank, max = max, mod = tonumber(mod) or 0 } end
        end
      end
    end
  end
  if GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, isHeader, _, rank, _, mod, max = GetSkillLineInfo(i)
      if name and not isHeader and NW.PROF_BY_NAME[name] then out[name] = { rank = rank, max = max, mod = tonumber(mod) or 0 } end
    end
  end
  return out
end

-- rank, max for a profession key, or nil if you don't have it
function NW.ProfSkill(key)
  local now = GetTime()
  if now - skillAt > 3 then skillCache, skillAt = scanSkills(), now end
  local p = NW.PROF_BY_KEY[key]
  local s = p and skillCache[p.name]
  if s then return s.rank, s.max end
end
-- What gear, lures and buffs add on top (the game's own figure), or 0
function NW.ProfBonus(key)
  NW.ProfSkill(key)
  local p = NW.PROF_BY_KEY[key]
  local s = p and skillCache[p.name]
  return s and s.mod or 0
end

------------------------------------------------------------------------
-- What you know, learned from the profession and trainer windows
------------------------------------------------------------------------
local function profKeyFromName(name)
  local p = name and NW.PROF_BY_NAME[name]
  return p and p.key
end

local function remember(profKey, recipeName)
  if not profKey or not recipeName then return end
  local known = NW.charDB.known
  known[profKey] = known[profKey] or {}
  known[profKey][recipeName] = true
end

local function learnItemLink(link)
  if type(link) ~= "string" then return end
  local id = tonumber(link:match("item:(%d+)"))
  local name = link:match("%[(.-)%]")
  if id and name then NW.db.itemIDs[name] = id end
end

-- Skill-up colours the game shows: the recipe data can be a few points off
-- (Silver Rod turns green at 82, not 83). Each time the profession window
-- shows a recipe's colour at your skill, that pins its thresholds:
--   orange: skill < yellow   yellow: yellow <= skill < green
--   green: green <= skill < grey   grey: grey <= skill
-- Kept account-wide (db.colorSeen[key][name] = { yellow, green, grey } bounds)
-- and applied to the leveling data and the catalog.
local DIFF = { optimal = 0, medium = 1, easy = 2, trivial = 3 }
local function applyColor(r, c)
  if c.yellowMax and r.yellow > c.yellowMax then r.yellow = c.yellowMax end
  if c.yellowMin and r.yellow < c.yellowMin then r.yellow = c.yellowMin end
  if c.greenMax and r.green > c.greenMax then r.green = c.greenMax end
  if c.greenMin and r.green < c.greenMin then r.green = c.greenMin end
  if c.greyMax and r.grey > c.greyMax then r.grey = c.greyMax end
  if c.greyMin and r.grey < c.greyMin then r.grey = c.greyMin end
  if r.green < r.yellow then r.green = r.yellow end
  if r.grey < r.green then r.grey = r.green end
end
function NW.ApplyColors(key)
  local seen = NW.db and NW.db.colorSeen
  if not seen then return end
  for k, list in pairs(seen) do
    if not key or k == key then
      for _, src in ipairs({ NW.RECIPES[k] or {}, NW.CATALOG and NW.CATALOG[k] or {} }) do
        for _, r in ipairs(src) do
          local c = list[r.name]
          if c and r.yellow and r.green and r.grey then applyColor(r, c) end
        end
      end
    end
  end
end
local function noteColor(key, name, diff, skill)
  if not (key and name and skill and diff) then return end
  if type(diff) == "string" then diff = DIFF[diff] end
  if not diff then return end
  NW.db.colorSeen = NW.db.colorSeen or {}
  local list = NW.db.colorSeen[key] or {}
  NW.db.colorSeen[key] = list
  local c = list[name] or {}
  local before = ("%s %s %s %s %s %s"):format(tostring(c.yellowMax), tostring(c.yellowMin), tostring(c.greenMax), tostring(c.greenMin), tostring(c.greyMax), tostring(c.greyMin))
  local function lower(f, v) if not c[f] or v < c[f] then c[f] = v end end
  local function raise(f, v) if not c[f] or v > c[f] then c[f] = v end end
  if diff == 0 then raise("yellowMin", skill + 1)
  elseif diff == 1 then lower("yellowMax", skill); raise("greenMin", skill + 1)
  elseif diff == 2 then lower("greenMax", skill); raise("greyMin", skill + 1)
  elseif diff == 3 then lower("greyMax", skill) end
  list[name] = c
  local after = ("%s %s %s %s %s %s"):format(tostring(c.yellowMax), tostring(c.yellowMin), tostring(c.greenMax), tostring(c.greenMin), tostring(c.greyMax), tostring(c.greyMin))
  return before ~= after
end

-- Read the whole recipe list from the profession window (newer clients list
-- unlearned recipes too, with where they come from).
local function modernScan()
  local T = C_TradeSkillUI
  if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo) then return false end
  -- someone else's profession (a link, the guild, an NPC): not yours
  for _, fn in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
    if T[fn] then
      local ok, v = pcall(T[fn])
      if ok and v then return true end
    end
  end
  local key, baseID, baseName
  if T.GetBaseProfessionInfo then
    local ok, info = pcall(T.GetBaseProfessionInfo)
    key = ok and info and profKeyFromName(info.professionName)
    if ok and info then baseID, baseName = info.professionID, info.professionName end
  end
  if not key and T.GetChildProfessionInfo then
    local ok, info = pcall(T.GetChildProfessionInfo)
    key = ok and info and (profKeyFromName(info.parentProfessionName) or profKeyFromName(info.professionName))
  end
  if not key and T.GetTradeSkillLine then
    local ok, _, name = pcall(T.GetTradeSkillLine)
    key = ok and profKeyFromName(name)
  end
  if not key then return false end
  NW.currentTradeKey = key
  local okIDs, ids = pcall(T.GetAllRecipeIDs)
  if not okIDs or not ids or #ids == 0 then return true end
  local scan, known, missing = {}, {}, {}
  local skillNow = NW.ProfSkill(key)
  local colorsChanged = false
  local knownBefore = NW.charDB.known[key] or {}
  local catNames, catOrder = {}, {}
  -- The game can hand back every profession's recipes: keep this one's
  local function mine(id, name)
    local belongs = NW.RecipeBelongs(name, key)
    if belongs ~= nil then return belongs end
    local byLine = NW.RecipeLineIs(id, key, baseID, baseName)
    if byLine ~= nil then return byLine end
    return true
  end
  for _, id in ipairs(ids) do
    local ok, info = pcall(T.GetRecipeInfo, id)
    local skip = ok and info and (info.isDummyRecipe or info.isRecraft)
    local rname = ok and info and info.name and info.name ~= "" and NW.CanonRecipeName(key, info.name)
    if not skip and not rname then
      missing[id] = true
    elseif not skip and mine(id, rname) then
      local e = { id = id, icon = info.icon, learned = info.learned and true or false, diff = info.relativeDifficulty }
      if info.categoryID and T.GetCategoryInfo then
        local cname = catNames[info.categoryID]
        if cname == nil then
          local okc, cat = pcall(T.GetCategoryInfo, info.categoryID)
          cname = okc and cat and cat.name or false
          catNames[info.categoryID] = cname
          if cname and okc and cat.uiOrder then catOrder[cname] = cat.uiOrder end
        end
        e.cat = cname or nil
        e.catOrder = cname and catOrder[cname] or nil
      end
      if T.GetRecipeSchematic then
        local oks, sch = pcall(T.GetRecipeSchematic, id, false)
        if oks and sch then
          e.item = sch.outputItemID
          e.yield = sch.quantityMin
          e.reagents = {}
          for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
            local r = slot.reagents and slot.reagents[1]
            if r and r.itemID and (slot.reagentType == nil or slot.reagentType == 1) then
              e.reagents[#e.reagents + 1] = { r.itemID, slot.quantityRequired or 1 }
            end
          end
        end
      end
      if not e.learned and T.GetRecipeSourceText then
        local okt, text = pcall(T.GetRecipeSourceText, id)
        if okt and type(text) == "string" and text ~= "" then e.source = text end
      end
      if e.learned then known[rname] = true end
      if e.learned and info.relativeDifficulty ~= nil and noteColor(key, rname, info.relativeDifficulty, skillNow) then colorsChanged = true end
      scan[rname] = e
    end
  end
  local first = NW.charDB.recipeScanAt[key] == nil
  -- IDs can appear before their details, especially while switching professions.
  -- Keep the last good records for unresolved IDs and apply the ones we did read.
  if not next(scan) then return true end
  if next(missing) then
    local old = NW.charDB.recipeScan[key] or {}
    local wasKnown = NW.charDB.known[key] or {}
    for name, entry in pairs(old) do
      if not scan[name] and (not entry.id or missing[entry.id]) then
        scan[name] = entry
        known[name] = wasKnown[name]
      end
    end
    -- Recipes learned with the window closed may have no scan record yet.
    for name in pairs(wasKnown) do
      if not old[name] and not scan[name] then known[name] = true end
    end
  else
    NW.charDB.recipeScanAt[key] = time()
  end
  NW.charDB.known[key] = known
  NW.charDB.recipeScan[key] = scan
  local knownNow, changed = NW.charDB.known[key], first
  for name in pairs(knownNow) do if not knownBefore[name] then changed = true break end end
  if not changed then for name in pairs(knownBefore) do if not knownNow[name] then changed = true break end end end
  if colorsChanged then NW.ApplyColors(key); changed = true end
  if changed then NW.InvalidatePlans(true) end
  return true
end

local lastScan = 0
local function scanTradeSkill()
  if not NW.db then return end
  if GetTime() - lastScan < 2 then
    -- too soon after the last one: once more when the wait is over (a recipe just learned
    -- isn't in a scan made the moment before)
    if not NW.scanAgain then
      NW.scanAgain = true
      C_Timer.After(2.1, function() NW.scanAgain = nil; NW.RescanTrade() end)
    end
    return
  end
  lastScan = GetTime()
  if modernScan() then return end
  -- Classic-style API: only the recipes you know
  if GetTradeSkillLine and GetNumTradeSkills then
    if IsTradeSkillLinked and IsTradeSkillLinked() then return end
    local ok, line = pcall(GetTradeSkillLine)
    local key = ok and profKeyFromName(line)
    if key then
      NW.currentTradeKey = key
      local skillNow, changed = NW.ProfSkill(key), false
      for i = 1, GetNumTradeSkills() do
        local name, kind = GetTradeSkillInfo(i)
        if name and kind ~= "header" and kind ~= "subheader" then
          remember(key, name)
          if noteColor(key, name, kind, skillNow) then changed = true end
          if GetTradeSkillReagentItemLink and GetTradeSkillNumReagents then
            for j = 1, (GetTradeSkillNumReagents(i) or 0) do learnItemLink(GetTradeSkillReagentItemLink(i, j)) end
          end
        end
      end
      if changed then NW.ApplyColors(key) end
      -- (this API lists only what you know: a new name is a new recipe)
      NW.InvalidatePlans(true)
    end
  end
end

-- Enchanting used its own "craft" window in the original game
local function scanCraft()
  if not (NW.db and GetCraftDisplaySkillLine and GetNumCrafts) then return end
  local ok, line = pcall(GetCraftDisplaySkillLine)
  local key = ok and profKeyFromName(line)
  if not key then return end
  NW.currentTradeKey = key
  for i = 1, GetNumCrafts() do
    local name, _, kind = GetCraftInfo(i)
    if name and kind ~= "header" then remember(key, name) end
  end
end

-- Trainer: the real skill each recipe needs, for recipes the data leaves open
-- The trainer window: what each recipe needs, and which recipes this
-- profession's trainers teach at all. A "trainer" recipe from the data that
-- no trainer you've opened offers, at a level that trainer's list reached,
-- isn't planned (Rough Bronze Bracers isn't taught in WoW Forever).
-- the NPC you're talking to, by id
local function npcID()
  local guid = UnitGUID and UnitGUID("npc")
  -- the client can hand out a secret GUID (instances): unreadable, so no id
  if type(guid) ~= "string" or (issecretvalue and issecretvalue(guid)) then return nil end
  return tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
end
local function scanTrainer()
  if not (NW.db and GetNumTrainerServices and GetTrainerServiceSkillReq) then return end
  local seenNow = {}
  local most, mostN, byKey = nil, 0, {}
  for i = 1, GetNumTrainerServices() do
    local name, _, category = GetTrainerServiceInfo(i)
    local skillName, rank = GetTrainerServiceSkillReq(i)
    local key = profKeyFromName(skillName)
    if key and name and rank and category ~= "header" then
      NW.db.trainerReq[key] = NW.db.trainerReq[key] or {}
      NW.db.trainerReq[key][name] = rank
      local t = seenNow[key] or { names = {}, max = 0 }
      seenNow[key] = t
      t.names[name] = true
      if rank > t.max then t.max = rank end
      byKey[key] = (byKey[key] or 0) + 1
      if byKey[key] > mostN then most, mostN = key, byKey[key] end
    end
  end
  -- this trainer taught you at your skill: it takes you from here on, and teaches these
  local id = most and npcID()
  local skill = most and NW.ProfSkill and NW.ProfSkill(most)
  if id and skill then
    NW.db.trainerNpc = NW.db.trainerNpc or {}
    local d = NW.db.trainerNpc[id] or {}
    NW.db.trainerNpc[id] = d
    d.k, d.n, d.ok = most, UnitName and UnitName("npc") or d.n, math.min(d.ok or skill, skill)
    if d.no and d.no >= skill then d.no = nil end
    local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local pos = m and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(m, "player")
    local px, py
    if pos then px, py = pos.x, pos.y if not px and pos.GetXY then px, py = pos:GetXY() end end
    local sec = issecretvalue and (issecretvalue(px) or issecretvalue(py) or issecretvalue(m))
    if px and py and not sec then d.m, d.x, d.y = m, math.floor(px * 1000 + 0.5) / 10, math.floor(py * 1000 + 0.5) / 10 end
    d.t = seenNow[most].names
  end
  NW.db.trainerSeen = NW.db.trainerSeen or {}
  for key, t in pairs(seenNow) do
    local all = NW.db.trainerSeen[key] or { names = {}, max = 0 }
    for n in pairs(t.names) do all.names[n] = true end
    if t.max > all.max then all.max = t.max end
    NW.db.trainerSeen[key] = all
  end
  NW.InvalidatePlans(true)
end
-- true when the trainers you've opened don't teach this recipe, though their
-- lists went past its level (so it would have shown)
function NW.NotAtTrainer(key, r)
  local t = NW.db and NW.db.trainerSeen and NW.db.trainerSeen[key]
  if not (t and r and (r.src == "trainer")) then return false end
  if t.names[r.name] then return false end
  local need = r.orange or r.yellow or 0
  return t.max >= need + 10
end

-- Trainers: who teaches a recipe (Professions/Trainers.lua and the trainers you've
-- opened), and who takes you at your skill. A trainer asks for the skill of the
-- highest rank it teaches (Classic rank rules: an estimate) until you've seen it:
-- opening its window at a skill, or "you don't yet have the skill" in its talk.
local TITLE_TOP = { Journeyman = 1, Expert = 2, Artisan = 3, Master = 4 }
function NW.TrainerTop(npc)
  local t = NW.TRAINER_NPCS and NW.TRAINER_NPCS[npc]
  if not t then return 0 end
  if t[8] > 0 then return t[8] end
  for w, n in pairs(TITLE_TOP) do if t[2]:find(w, 1, true) then return n end end
  return 0
end
-- the lowest skill it takes you at
function NW.TrainerNeed(npc)
  local ru = NW.RANKS[NW.TrainerTop(npc)]
  local need = ru and ru.skill or 0
  local d = NW.db and NW.db.trainerNpc and NW.db.trainerNpc[npc]
  if d and d.no then need = math.max(need, d.no + 1) end
  if d and d.ok then need = math.min(need, d.ok) end
  return need
end
-- the trainers that teach a recipe to your faction: { npc, name, zone, mapID, x, y, top, need, ok, here }
function NW.TrainersFor(key, r, skill)
  local fac = UnitFactionGroup and UnitFactionGroup("player")
  local f = fac == "Alliance" and "A" or "H"
  local req = r.orange or r.yellow or 0
  local id = r.item or (r.spell and ("s" .. r.spell))
  local only = id and NW.TRAINER_TEACH and NW.TRAINER_TEACH[key] and NW.TRAINER_TEACH[key][id]
  local list, seen = {}, {}
  local function add(npc, name, zone, mapID, x, y, top)
    if seen[npc] then return end
    seen[npc] = true
    list[#list + 1] = { npc = npc, name = name, zone = zone, mapID = mapID, x = x, y = y, top = top }
  end
  local function consider(npc, capped)
    local t = NW.TRAINER_NPCS and NW.TRAINER_NPCS[npc]
    if not (t and t[3]:find(f, 1, true)) then return end
    local top = NW.TrainerTop(npc)
    if capped and top > 0 and req >= NW.RANKS[top].cap then return end
    add(npc, t[1], t[7], t[4] > 0 and t[4] or nil, t[5], t[6], top)
  end
  if only then for _, npc in ipairs(only) do consider(npc) end
  else for _, npc in ipairs(NW.TRAINERS_OF and NW.TRAINERS_OF[key] or {}) do consider(npc, true) end end
  -- trainers you've opened that listed it
  for npc, d in pairs(NW.db and NW.db.trainerNpc or {}) do
    if d.k == key and d.t and d.t[r.name] then
      local t = NW.TRAINER_NPCS and NW.TRAINER_NPCS[npc]
      add(npc, d.n or (t and t[1]) or "?", t and t[7] or "", d.m or (t and t[4]), d.x or (t and t[5]), d.y or (t and t[6]), NW.TrainerTop(npc))
    end
  end
  local here = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  for _, t in ipairs(list) do
    t.need = NW.TrainerNeed(t.npc)
    t.ok = skill ~= nil and skill >= t.need
    t.here = here ~= nil and t.mapID == here
  end
  table.sort(list, function(a, b)
    if a.ok ~= b.ok then return a.ok end
    if a.here ~= b.here then return a.here end
    if a.need ~= b.need then return a.need < b.need end
    return a.name < b.name
  end)
  return list
end
-- A trainer recipe and you: "now" (enough skill and a trainer who takes you), "later"
-- (with the skill it waits for), "none" (no trainer of your faction in the data);
-- nil when no trainer data says a trainer teaches it
function NW.TrainerStatus(key, r, skill)
  local req = r.orange or r.yellow or 0
  if r.src == "rank" then return (skill and skill >= req) and "now" or "later", req, {} end
  local list = NW.TrainersFor(key, r, skill)
  if r.src ~= "trainer" and #list == 0 then return nil end
  if #list == 0 then return "none", req, list end
  if skill and skill >= req and list[1].ok then return "now", req, list end
  local need
  for _, t in ipairs(list) do if not need or t.need < need then need = t.need end end
  return "later", math.max(req, need or req), list
end
-- "You don't yet have the skill to study with me": that trainer won't take you yet
NW.On("GOSSIP_SHOW", function()
  local id = npcID()
  if not (id and NW.db) then return end
  local key
  for k, list in pairs(NW.TRAINERS_OF or {}) do for _, n in ipairs(list) do if n == id then key = k end end end
  local d = NW.db.trainerNpc and NW.db.trainerNpc[id]
  key = key or (d and d.k)
  if not key then return end
  local text = (C_GossipInfo and C_GossipInfo.GetText and C_GossipInfo.GetText()) or (GetGossipText and GetGossipText()) or ""
  if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return end
  if not text:lower():find("skill to study", 1, true) then return end
  local skill = NW.ProfSkill and NW.ProfSkill(key)
  if not skill then return end
  NW.db.trainerNpc = NW.db.trainerNpc or {}
  d = NW.db.trainerNpc[id] or { k = key }
  NW.db.trainerNpc[id] = d
  d.no = math.max(d.no or -1, skill)
  if d.ok and d.ok <= skill then d.ok = nil end
end)

-- Merchant: vendor prices for reagents
local function scanMerchant()
  if not (NW.db and GetMerchantNumItems and GetMerchantItemLink) then return end
  for i = 1, GetMerchantNumItems() do
    local link = GetMerchantItemLink(i)
    local id = link and tonumber(link:match("item:(%d+)"))
    local price, quantity, numAvailable, extendedCost = NW.MerchantItem(i)
    if id and price and price > 0 and not extendedCost and (numAvailable == -1) then
      NW.db.vendorPrices[id] = math.floor(price / math.max(1, quantity or 1))
      -- (prices are kept account-wide; that this character stood at the vendor is kept per character)
      NW.charDB.vendorSeen = NW.charDB.vendorSeen or {}
      NW.charDB.vendorSeen[id] = true
      learnItemLink(link)
    end
  end
  NW.InvalidatePlans()
end

NW.RescanTrade = function() scanTradeSkill(); NW.InvalidatePlans(true) end
NW.On("TRADE_SKILL_SHOW", function() C_Timer.After(0.5, scanTradeSkill) end)
-- (the scan itself says when what you know changed; these events mostly mean a craft finished:
-- only what is left to buy is worked out again, prices and picks are kept)
NW.On("TRADE_SKILL_UPDATE", function() scanTradeSkill(); NW.InvalidatePlans("bags") end)
NW.On("TRADE_SKILL_LIST_UPDATE", function() scanTradeSkill(); NW.InvalidatePlans("bags") end)
NW.On("TRADE_SKILL_DATA_SOURCE_CHANGED", function() C_Timer.After(0.5, scanTradeSkill) end)
NW.On("NEW_RECIPE_LEARNED", function() C_Timer.After(0.5, scanTradeSkill); NW.InvalidatePlans(true) end)
-- Learned at a trainer (or from a scroll) with the profession window closed: the window scan
-- can't run, so the system message marks the recipe known until the next full scan.
local function learnedName(name)
  if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) or name == "" then return end
  for key, list in pairs(NW.RECIPES or {}) do
    for _, r in ipairs(list) do
      if r.name == name or (r.item and NW.ItemName and NW.ItemName(r.item) == name) then
        NW.charDB.known[key] = NW.charDB.known[key] or {}
        -- the window's list, when it has this recipe with its spell: craftable from here too
        local scan = NW.charDB.recipeScan and NW.charDB.recipeScan[key]
        local e = scan and scan[r.name]
        if e and e.id and not e.learned then e.learned = true; NW.charDB.known[key][r.name] = nil end
        if not NW.charDB.known[key][r.name] then
          NW.charDB.known[key][r.name] = true
          NW.InvalidatePlans()
          C_Timer.After(0.2, function() if NW.RefreshProfessions then NW.RefreshProfessions() end end)
        end
        return
      end
    end
  end
end
local learnPats
NW.On("CHAT_MSG_SYSTEM", function(msg)
  if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return end
  if not learnPats then
    learnPats = {}
    for _, g in ipairs({ ERR_LEARN_RECIPE_S, ERR_LEARN_SPELL_S }) do
      if type(g) == "string" then
        local esc = g:gsub("%%s", "\1"):gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("\1", "(.+)")
        learnPats[#learnPats + 1] = "^" .. esc .. "$"
      end
    end
  end
  for _, pat in ipairs(learnPats) do
    local name = msg:match(pat)
    if name then
      name = name:gsub("|H.-|h%[?(.-)%]?|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      learnedName(name)
      return
    end
  end
end)
NW.On("CRAFT_SHOW", function() C_Timer.After(0.5, scanCraft) end)
NW.On("CRAFT_UPDATE", function() scanCraft(); NW.InvalidatePlans(true) end)
NW.On("TRAINER_SHOW", function() C_Timer.After(0.5, scanTrainer) end)
NW.On("MERCHANT_SHOW", function() C_Timer.After(0.5, scanMerchant) end)
NW.On("SKILL_LINES_CHANGED", function() skillAt = -10; NW.InvalidatePlans("bags") end)
local bagsQueued
local bagsReady = false -- the game has told us about the bags once (counts before that may read 0)
NW.On("BAG_UPDATE_DELAYED", function()
  if bagsQueued then return end
  bagsQueued = true
  C_Timer.After(2, function() bagsQueued = false; bagsReady = true; NW.InvalidatePlans("bags") end)
end)
NW.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(10, function() if not bagsReady then bagsReady = true; NW.InvalidatePlans("bags") end end) end)

table.insert(NW.OnLoad, function()
  local db = NW.db
  -- recipes you know are kept per character
  db.chars = db.chars or {}
  local ck = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
  local c = db.chars[ck]
  if not c then
    c = {}
    db.chars[ck] = c
  end
  -- saved before they were per character: the first character to log in keeps them
  if db.known and not c.known then c.known, c.recipeScan, c.recipeScanAt = db.known, db.recipeScan, db.recipeScanAt end
  db.known, db.recipeScan, db.recipeScanAt = nil, nil, nil
  c.known = c.known or {}
  c.recipeScan = c.recipeScan or {}
  c.recipeScanAt = c.recipeScanAt or {}
  NW.charDB = c
  db.trainerReq = db.trainerReq or {}
  db.vendorPrices = db.vendorPrices or {}
  db.itemIDs = db.itemIDs or {}
  local s = db.settings
  -- recipes from vendors (and the auction house) are part of the plan by default: the
  -- easiest way up for most professions (switched on once for everyone, 2026-12-02)
  if not s.planRecipesOn2 then s.planRecipeItems = true s.planRecipesOn2 = true end
  if s.planUseBags == nil then s.planUseBags = true end
  if s.planSellBack == nil then s.planSellBack = false end
  -- plans follow the guide's route by default (settings.planMode: nil or "guide" | "cheapest");
  -- a strategy you chose for the price planner keeps it
  if s.planMode == nil and s.planStrategy then s.planMode = "cheapest" end
  if s.planOwnMats == nil then s.planOwnMats = false end
  -- Auctionator tells us when it has new prices
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if api and api.RegisterForDBUpdate then
    pcall(api.RegisterForDBUpdate, ADDON, function() NW.InvalidatePlans() end)
  end
end)

------------------------------------------------------------------------
-- Prices
------------------------------------------------------------------------
-- Rough vendor prices (copper) until you visit a merchant that sells them
local VENDOR = {
  [3371] = 20, [3372] = 200, [8925] = 2500, [18256] = 20000,          -- vials
  [2320] = 10, [2321] = 100, [4291] = 500, [8343] = 2000, [14341] = 5000, -- thread
  [2880] = 100, [3466] = 2000, [3857] = 500, [18567] = 30000,         -- flux, coal
  [4289] = 50,                                                         -- salt (Refined Deeprock Salt is a 3-day cooldown, not sold)
  [2678] = 10, [2692] = 40, [3713] = 160, [159] = 25, [1179] = 125,   -- spices, drinks
  [4470] = 38, [11291] = 4500, [6217] = 124, [10940] = nil,           -- wood, copper rod
  [2324] = 25, [2604] = 50, [6260] = 50, [2605] = 100, [4340] = 350,  -- bleach, dyes
  [6261] = 1000, [2325] = 1000, [4342] = 2500, [10290] = 2500,
  [3182] = nil, [4399] = 200, [4400] = 2000, [10647] = 2000, [10648] = 500, -- wood stock, engineering
  [6530] = 100, [2894] = 50, [4536] = 25, [17194] = 10, [17196] = 50, -- misc cooking
}
NW.VENDOR_PRICES = VENDOR

-- Today's lowest listing, as Auctionator last saw it
local function latest(id)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (api and api.GetAuctionPriceByItemID) then return nil end
  local ok, price = pcall(api.GetAuctionPriceByItemID, ADDON, id)
  if ok and type(price) == "number" and price > 0 then return price end
end

local function median(t)
  table.sort(t)
  local n = #t
  if n == 0 then return nil end
  if n % 2 == 1 then return t[(n + 1) / 2] end
  return (t[n / 2] + t[n / 2 + 1]) / 2
end

-- What Auctionator has seen of an item over the last two weeks of scans:
-- { today, typical, low, high, days, listed, flag }
--   typical: the middle of each day's lowest price
--   listed:  how many are usually up
--   flag:    "low" or "high" when today's price is far from typical
-- nil without Auctionator or any price.
local statsMemo = {}
local HISTORY_DAYS, OUTLIER = 14, 0.6
function NW.PriceStats(id)
  local memo = statsMemo[id]
  if memo ~= nil then return memo or nil end
  local today = latest(id)
  local st = false
  if today then
    st = { today = today, typical = today, low = today, high = today, days = 0 }
    local db = Auctionator and Auctionator.Database
    local ok, hist
    if db and db.GetPriceHistory then ok, hist = pcall(db.GetPriceHistory, db, tostring(id)) end
    if ok and type(hist) == "table" and #hist > 0 then
      local newest = tonumber(hist[1].rawDay) or 0
      local lows, counts = {}, {}
      for _, d in ipairs(hist) do
        local day = tonumber(d.rawDay) or 0
        if newest - day < HISTORY_DAYS and d.minSeen then
          lows[#lows + 1] = d.minSeen
          if d.minSeen < st.low then st.low = d.minSeen end
          if (d.maxSeen or d.minSeen) > st.high then st.high = d.maxSeen or d.minSeen end
          if d.available then counts[#counts + 1] = d.available end
        end
      end
      st.days = #lows
      st.typical = median(lows) or today
      st.listed = median(counts)
      -- how many are up today, at any price
      if tonumber(hist[1].rawDay) == newest then st.listedToday = hist[1].available end
      -- Three days of scans is enough to call today's price odd. A low price
      -- can be one stray listing under a normal market. A high one is the
      -- cheapest of everything listed, so with plenty up it's the real price:
      -- the market has moved.
      if st.days >= 3 then
        local plenty = st.listedToday and st.listedToday >= math.max(5, (st.listed or 0) * 0.25)
        if today < st.typical * OUTLIER then st.flag = "low"
        elseif today * OUTLIER > st.typical and not plenty then st.flag = "high" end
      end
    end
  end
  statsMemo[id] = st
  return st or nil
end

-- The auction price to plan with: today's, unless today is a stray listing
-- far from what the item usually goes for
local function auctionator(id)
  local st = NW.PriceStats(id)
  if not st then return nil end
  return st.flag and st.typical or st.today
end

function NW.AuctionPrice(id) return auctionator(id) end

-- Not obtainable yet: these recipes come from Zandalar Tribe reputation, and
-- Zul'Gurub isn't open. Empty this table when it is.
NW.NOT_YET = {
  [20007] = true, -- Mageblood Elixir
  [20004] = true, -- Major Troll's Blood Elixir
  [20002] = true, -- Greater Dreamless Sleep Potion
  [20008] = true, -- Living Action Potion
  [20748] = true, -- Brilliant Mana Oil
  [20749] = true, -- Brilliant Wizard Oil
  [18253] = true, -- Major Rejuvenation Potion (recipe drops in Molten Core)
  [18262] = true, -- Elemental Sharpening Stone (recipe drops in Molten Core)
}
local NOT_YET_NAME = {
  ["Mageblood Elixir"] = true, ["Major Troll's Blood Elixir"] = true, ["Greater Dreamless Sleep Potion"] = true,
  ["Living Action Potion"] = true, ["Brilliant Mana Oil"] = true, ["Brilliant Wizard Oil"] = true,
}
-- Raids that aren't open on Forever yet: recipes that only drop there, and
-- recipes that need what only drops there. Take a line out when one opens.
local CLOSED_PLACES = { "Rin'wosho", "Zul'Gurub", "Ahn'Qiraj", "Molten Core", "Naxxramas" }
local CLOSED_MATS = {
  [17010] = true, -- Fiery Core (Molten Core)
  [17011] = true, -- Lava Core (Molten Core)
  [17012] = true, -- Core Leather (Molten Core)
  [17203] = true, -- Sulfuron Ingot (Molten Core)
  [22682] = true, -- Frozen Rune (Naxxramas)
}
-- A recipe nobody can learn, or make, yet
function NW.NotYet(r)
  if (r.item and NW.NOT_YET[r.item]) or NOT_YET_NAME[r.name] then return true end
  local w = r.where
  if w then
    for _, place in ipairs(CLOSED_PLACES) do
      if w:find(place, 1, true) then return true end
    end
  end
  for _, re in ipairs(r.reagents or {}) do
    if CLOSED_MATS[re[1]] then return true end
  end
  return false
end

-- Recipes on a long cooldown can't be made in bulk, so they never count as
-- "cheaper to make" (transmutes, Mooncloth)
local function onCooldown(r)
  return r.name:find("^Transmute") ~= nil or r.name == "Mooncloth"
end
NW.RecipeOnCooldown = onCooldown

-- The recipe that makes an item, in any profession: recipe, profession key
local makerOf
function NW.RecipeFor(itemID)
  if not makerOf then
    makerOf = {}
    for _, src in ipairs({ NW.RECIPES, NW.CATALOG }) do
      for key, list in pairs(src) do
        for _, r in ipairs(list) do
          if r.item and not makerOf[r.item] then makerOf[r.item] = { r, key } end
        end
      end
    end
  end
  local m = makerOf[itemID]
  if m then return m[1], m[2] end
end

-- Every price Nodewalker has for an item: vendor, auction, and what it costs
-- to make (each, from its recipe's materials). Any of them can be nil.
function NW.PriceParts(itemID)
  local vendor = NW.db.vendorPrices[itemID] or VENDOR[itemID]
  local ah = auctionator(itemID)
  local craft
  local r = NW.RecipeFor(itemID)
  if r and not onCooldown(r) then
    local cost, ok = 0, true
    for _, re in ipairs(r.reagents) do
      local p, src = NW.Price(re[1])
      if p and src ~= "est" then cost = cost + p * re[2] else ok = false break end
    end
    if ok and #r.reagents > 0 then craft = cost / (r.yield or 1) end
  end
  return vendor, ah, craft
end

-- What one craft earns: the auction price of what it makes, less the 5% cut,
-- minus its materials at today's prices. Returns profit, cost, sale and
-- whether a material had no real price. profit is nil with no sale price.
function NW.RecipeProfit(r)
  if not r.item then return nil end
  local cost, unknown = 0, false
  for _, re in ipairs(r.reagents) do
    local p, src = NW.Price(re[1])
    if p and src ~= "est" then cost = cost + p * re[2] else unknown = true end
  end
  local value = auctionator(r.item)
  local sale = value and value * (r.yield or 1) * 0.95
  -- gear nobody buys is still worth its dust: take whichever pays more
  local de = NW.DisenchantValue(r.item)
  de = de and de * (r.yield or 1) * 0.95
  if de and (not sale or de > sale) then return de - cost, cost, de, unknown, true end
  if not sale then return nil, cost, nil, unknown end
  return sale - cost, cost, sale, unknown
end

function NW.HasAuctionator()
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  return api and api.GetAuctionPriceByItemID and true or false
end

-- Days since Auctionator last saw an item, or nil
function NW.PriceAge(id)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (api and api.GetAuctionAgeByItemID) then return nil end
  local ok, age = pcall(api.GetAuctionAgeByItemID, ADDON, id)
  if ok then return age end
end

-- Sold by a vendor (from the data or a vendor you've visited)
-- Search AH skips vendor stock, so every shopping view quotes it at the vendor.
function NW.MaterialPrice(id)
  local vendor = NW.db.vendorPrices[id] or VENDOR[id]
  if vendor then return vendor, "vendor" end
  return NW.Price(id)
end

function NW.IsVendor(id) return (NW.db.vendorPrices[id] or VENDOR[id]) ~= nil end

-- What an item costs to buy outright (vendor or auction), or nil
function NW.BuyPrice(id)
  local v = NW.db.vendorPrices[id] or VENDOR[id]
  local ah = auctionator(id)
  if v and ah then return math.min(v, ah) end
  return v or ah
end

-- Price of one item: copper, source ("ah" | "vendor" | "craft" | "est" | nil)
-- What it costs to buy is the same whatever profession is being planned (priceMemo). "Cheaper
-- to make" belongs to the profession planned last: its make-it-yourself table (craftOf) and the
-- prices worked out with it (craftMemo), kept per profession so switching wipes nothing.
local priceMemo = {}
local craftOf, craftMemo, teachOf = nil, nil, {}
local craftTables = {} -- [profession] = { of, teach, memo, epoch, price }
-- what the caches were worked out from: prices (auction scans, merchants, item info), what you
-- know (recipe and trainer scans, skips, options), and your bags and skill
local epoch = { price = 0, known = 0, bags = 0 }
local planCache = {}
local awaited = {} -- [itemID] = times its arrival re-priced the plans (items whose info hadn't come when a price was wanted)
function NW.Price(id, depth)
  local memo = priceMemo[id]
  if not memo then
    local best, src
    local v = NW.db.vendorPrices[id] or VENDOR[id]
    if v then best, src = v, "vendor" end
    local ah = auctionator(id)
    if ah and (not best or ah < best) then best, src = ah, "ah" end
    memo = { best, src }
    priceMemo[id] = memo
  end
  local best, src = memo[1], memo[2]
  -- something you can make yourself (bolts, bars, tubes...)
  local r = craftOf and craftOf[id]
  if r then
    local c = craftMemo[id]
    if c == nil then
      c = false
      local cost, unknown = 0, false
      for _, re in ipairs(r.reagents) do
        -- Made from materials you can buy, one step down and no further,
        -- whether or not the item itself has a price. Otherwise a chain like
        -- Light > Medium > Heavy > Thick Leather turns one piece into 120.
        local p = NW.BuyPrice(re[1])
        if not p then unknown = true break end
        cost = cost + p * re[2]
      end
      if not unknown then c = cost / (r.yield or 1) end
      craftMemo[id] = c
    end
    -- your own profession's intermediates (bolts, bars): make them
    -- whenever it's clearly cheaper, not only when it's a lot cheaper
    if c and (not best or c < best * 0.95) then return c, "craft" end
  end
  if not best then
    -- no price anywhere: a guess from what vendors pay for it. An item the game has no sell
    -- price for stays unpriced (remembered, so it isn't asked again); only one whose info
    -- hasn't arrived yet is priced again when it does.
    local est = memo[3]
    if est == nil and memo[4] ~= epoch.known then -- (memo[4]: asked since the last change and not there yet)
      memo[4] = epoch.known
      local info = { NW.ItemInfo(id) }
      if info[1] ~= nil then
        est = info[11] and info[11] > 0 and info[11] * 4 or false
        memo[3] = est
      elseif (awaited[id] or 0) >= 3 then
        memo[3] = false -- asked three times and the game still has nothing: unpriced, and not asked again
      else
        awaited[id] = awaited[id] or 0
        NW.missingPrice = true
      end
    end
    if est then return est, "est" end
  end
  return best, src
end
-- the recipe items of a profession that are in your bags or bank (a recipe to use, not to buy)
local ownedMemo = {}
local function ownedSig(key)
  local m = ownedMemo[key]
  if m and m.epoch == epoch.bags then return m.sig end
  local t = {}
  for _, r in ipairs(NW.RECIPES[key] or {}) do
    if r.recipeItem and r.src ~= "trainer" and r.src ~= "rank" and (NW.ItemCount(r.recipeItem) or 0) > 0 then t[#t + 1] = r.recipeItem end
  end
  m = { epoch = epoch.bags, sig = table.concat(t, ",") }
  ownedMemo[key] = m
  return m.sig
end

------------------------------------------------------------------------
-- Planning
------------------------------------------------------------------------
-- item info arrives a moment after it's asked for: re-price once it has
local repricing
NW.On("GET_ITEM_INFO_RECEIVED", function(itemID, success)
  if success == false or not NW.missingPrice then return end
  -- only an item a price is waiting for re-prices (any addon's request fires this event), and
  -- one that keeps "arriving" without its info does so three times at most
  if type(itemID) == "number" then
    if awaited[itemID] == nil then return end
    awaited[itemID] = awaited[itemID] + 1
  end
  if repricing then return end
  repricing = true
  -- items arrive in bursts: re-plan once the burst is over, keeping the prices
  -- already worked out (only the items that hadn't arrived get priced again)
  C_Timer.After(3, function()
    repricing, NW.missingPrice = false, false
    NW.InvalidatePlans(true)
  end)
end)

-- Something the plans were worked out from changed. what:
--   nil     prices too (a new auction scan, a merchant, your options): everything is worked out again
--   true    what you know or item info, prices kept
--   "bags"  your bags or skill: only what is left to buy is worked out again
-- The pages that show plans and prices redraw once a burst of changes has settled, not on every one.
local redrawQueued
function NW.InvalidatePlans(what)
  planCache = {}
  epoch.bags = epoch.bags + 1
  if what ~= "bags" then
    epoch.known = epoch.known + 1
    if what ~= true then
      epoch.price = epoch.price + 1
      priceMemo = {}
      statsMemo = {}
    end
  end
  if redrawQueued then return end
  redrawQueued = true
  C_Timer.After(1, function()
    redrawQueued = false
    if NW.RefreshProfessions then NW.RefreshProfessions() end
    if NW.RefreshFinder then NW.RefreshFinder() end -- new prices reach the Item Finder too
    if NW.Native and NW.Native.Refresh then NW.Native.Refresh() end
  end)
end

-- Chance one craft gives a skill point at skill s
function NW.SkillUpChance(r, s)
  if s < r.yellow then return 1 end
  if s >= r.grey then return 0 end
  return (r.grey - s) / (r.grey - r.yellow)
end

-- Skill needed to learn/use a recipe
local function required(key, r)
  local t = NW.db.trainerReq[key]
  if t and t[r.name] then return t[r.name] end
  if r.orange then return r.orange end
  -- trainer recipes with no orange range are learned when they turn yellow
  return r.yellow
end

local function isKnown(key, r)
  local k = NW.charDB.known[key]
  return k and k[r.name] or false
end

-- Disenchanting: what an item breaks into. Professions/DisenchantData.lua (cMaNGOS
-- classic-db): per-item tables, read by quality, class and item level, with the items
-- that don't follow the rule listed one by one. WoW Classic data; WoW Forever may differ.
local deMat -- every dust, essence and shard the tables give (built on first use)
function NW.IsDisenchantMat(id)
  if not deMat then
    deMat = {}
    for _, t in pairs(NW.DE and NW.DE.T or {}) do
      for i = 1, #t, 4 do deMat[t[i]] = true end
    end
  end
  return deMat[id] or false
end

-- Is this item ID one WoW Classic has? (D.R: first, last, ... ranges)
local function inClassic(id)
  local R = NW.DE.R
  local lo, hi = 1, #R / 2
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if id < R[mid * 2 - 1] then hi = mid - 1
    elseif id > R[mid * 2] then lo = mid + 1
    else return true end
  end
  return false
end

-- The table an item disenchants by, and "classic" (an item in WoW Classic) or "level"
-- (an item new in WoW Forever, given its quality, class and item level's table); nil if it
-- can't be disenchanted, Classic lists no disenchant for it, or the game hasn't sent it yet.
-- The fifth return is true where the Classic table is incomplete.
local deAsked = {}
function NW.DisenchantTable(itemID)
  local D = NW.DE
  if type(itemID) ~= "number" or not D or D.N[itemID] then return nil end
  local _, _, quality, ilvl, _, _, _, _, _, _, _, classID, subclassID = NW.ItemInfo(itemID)
  if not quality then
    -- (asked for once: every plan build came through here for every unloaded product)
    if not deAsked[itemID] and C_Item and C_Item.RequestLoadItemDataByID then
      deAsked[itemID] = true
      pcall(C_Item.RequestLoadItemDataByID, itemID)
    end
    return nil
  end
  if (classID ~= 2 and classID ~= 4) or quality < 2 or quality > 4 or not ilvl or ilvl < 1 then return nil end
  local did = D.X[itemID]
  if not did then
    local b = (subclassID and D.S[quality * 1000 + classID * 100 + subclassID]) or D.B[quality * 10 + classID]
    if not b then return nil end
    for i = 1, #b, 2 do
      if ilvl <= b[i] then did = b[i + 1] break end
    end
    did = did or b[#b]
  end
  local t = D.T[did]
  if not t then return nil end
  return t, inClassic(itemID) and "classic" or "level", quality, ilvl, D.I[did] or false
end

-- What an item breaks into: { { item, chance (0-1), min, max }, ... }, or nil.
function NW.DisenchantOutcomes(itemID)
  local t, how, quality, ilvl, incomplete = NW.DisenchantTable(itemID)
  if not t then return nil end
  local out = {}
  for i = 1, #t, 4 do out[#out + 1] = { t[i], t[i + 1] / 100, t[i + 2], t[i + 3] } end
  return out, how, quality, ilvl, incomplete
end

-- Enchanting skill needed to disenchant (Professions/DisenchantSkill.lua, Warcraft Wiki);
-- nil where the reference has no row
function NW.DisenchantSkill(quality, ilvl)
  local t = NW.DE_SKILL and NW.DE_SKILL[quality]
  if not t or not ilvl then return nil end
  for i = 1, #t, 3 do
    if ilvl >= t[i] and ilvl <= t[i + 1] then return t[i + 2] end
  end
end

-- What an item is worth disenchanted, at today's prices; nil if it can't be
-- (or the game hasn't sent the item yet). Also returns the outcomes used.
function NW.DisenchantValue(itemID)
  if type(itemID) ~= "number" then return nil end
  -- Auctionator's own disenchant figure, when it has one for this client
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if api and api.GetDisenchantPriceByItemID then
    local ok, v = pcall(api.GetDisenchantPriceByItemID, ADDON, itemID)
    if ok and type(v) == "number" and v > 0 then return v end
  end
  local de, _, _, _, incomplete = NW.DisenchantOutcomes(itemID)
  if incomplete then return nil end -- part of what it gives isn't known: no value rather than too low a one
  local outcomes
  if de then
    outcomes = {}
    for _, o in ipairs(de) do outcomes[#outcomes + 1] = { o[1], o[2] * (o[3] + o[4]) / 2 } end
  end
  if not outcomes then return nil end
  local value = 0
  for _, o in ipairs(outcomes) do
    local p = auctionator(o[1])
    if not p then return nil, outcomes end
    value = value + p * o[2]
  end
  return value, outcomes
end

-- How much one craft costs, after anything you choose to count as free
local function craftCost(r, sell)
  local cost, unknown = 0, 0
  local guess = 0
  r.cooldownMat = nil
  for _, re in ipairs(r.reagents) do
    local p, src = NW.Price(re[1])
    local maker = src == "est" and NW.RecipeFor(re[1])
    if p and not (maker and onCooldown(maker)) then
      cost = cost + p * re[2]
      if src == "est" then guess = guess + p * re[2] * 0.5 end
    else
      -- made only on a cooldown (Mooncloth, transmutes) and not on the
      -- auction house: you can't get dozens, so don't plan on it
      if p then cost = cost + p * re[2] end
      if maker then r.cooldownMat = true end
      unknown = unknown + 1
    end
  end
  r.guessExtra = guess -- planning leans away from guessed prices a little
  r.matCost = cost -- what the materials really cost, before any sale value
  if sell == "de" and r.item then
    -- what it breaks into is worth nearly what it lists for; dust always sells
    local value = NW.DisenchantValue(r.item)
    if value then cost = math.max(cost * 0.1, cost - value * 0.95 * (r.yield or 1)) end
  elseif sell and r.item then
    local value = auctionator(r.item)
    -- half: not everything sells. A craft never counts as cheaper than a fifth
    -- of its materials, or the plan would mass-produce whatever lists highest.
    if value then cost = math.max(cost * 0.2, cost - value * 0.95 * (r.yield or 1) * 0.5) end
  end
  return math.max(cost, 0), unknown
end

-- Recipes too slow to get for a leveling plan (unless you know them): Merchant's Favor ones
-- (the Favor comes from Waylaid Crates), unless Options says otherwise, and ones whose recipe
-- needs Friendly or better with a faction you aren't at yet (or the game can't say)
-- The centaur quartermasters in Desolace (Molkar: Gelkis, Gorhak: Magram) sell their recipes for
-- Carved Centaur Totems at a standing, not for gold: Honored with the clan that favours the
-- profession, Exalted with the other (Icy Veins, wow-professions.com and ConquestCapped's
-- WoW Forever centaur guides, 2026-12-13). Faction ids as in the original game.
local CENTAUR = { Molkar = { 92, "Gelkis", enchanting = true, leatherworking = true, tailoring = true },
  Gorhak = { 93, "Magram", alchemy = true, blacksmithing = true, engineering = true } }
local centaurKey
-- nil: not a centaur recipe. Else: whether your standing buys it, and what it asks.
function NW.CentaurRecipe(r)
  local w = r and r.where
  if not w or not (w:find("Molkar, Desolace", 1, true) or w:find("Gorhak, Desolace", 1, true)) then return nil end
  for tok in w:gmatch("[^;]+") do
    if not (tok:find("Molkar, Desolace", 1, true) or tok:find("Gorhak, Desolace", 1, true)) then return nil end -- (sold elsewhere too)
  end
  if not centaurKey then
    centaurKey = {}
    for key, list in pairs(NW.RECIPES) do for _, x in ipairs(list) do centaurKey[x.name] = key end end
    for key, list in pairs(NW.CATALOG or {}) do for _, x in ipairs(list) do centaurKey[x.name] = centaurKey[x.name] or key end end
  end
  local key = centaurKey[r.name]
  local ok, parts = false, {}
  for _, who in ipairs({ "Molkar", "Gorhak" }) do
    local c = CENTAUR[who]
    local need = (key and c[key]) and 6 or 8
    local have = NW.FactionStanding and select(2, NW.FactionStanding(c[1]))
    if have and have >= need then ok = true end
    table.insert(parts, need == 6 and 1 or #parts + 1, ("%s %s"):format(need == 6 and "Honored," or "Exalted,", c[2]))
  end
  return ok, table.concat(parts, " or ") .. "  ·  Carved Centaur Totems"
end
function NW.SkippedRecipes(key)
  local out = {}
  for name in pairs(NW.charDB.planSkip and NW.charDB.planSkip[key] or {}) do out[#out + 1] = name end
  table.sort(out)
  return out
end
-- Sellers that aren't a shop you can walk up to (wow-professions.com WoW Forever NPC pages and
-- Materials/SourceData, 2026-12-14): Dala Fairmaw sells for Deadwood Tribal Beads at a Barkskin
-- Burrow standing; Magnus Frostwake only appears with the Spectral Essence trinket (a Scholomance
-- quest chain); Super-Seller 680 and Vendor-Tron 1000 are devices an engineer sets down.
NW.GATED_VENDOR = { ["Dala Fairmaw"] = true, ["Magnus Frostwake"] = true, ["Super-Seller 680"] = true, ["Vendor-Tron 1000"] = true }
local function gatedToken(tok)
  if tok:sub(1, 1) ~= "V" then return false end
  local name = tok:sub(3):match("^([^,]+)")
  return name ~= nil and NW.GATED_VENDOR[name] == true
end
-- Every place the recipe comes from is one of those: not a recipe to plan on until you know it
function NW.GatedVendorOnly(r)
  local w = r and r.where
  if not w or w == "" then return false end
  local any = false
  for tok in w:gmatch("[^;]+") do
    if not gatedToken(tok) then return false end
    any = true
  end
  return any
end
-- Winter Veil sellers (the Copperpinch and Jinglepocket families, as in the original game; not
-- confirmed for WoW Forever): there a few weeks a year, so not shops to plan on
NW.SEASONAL_VENDOR = { "Copperpinch", "Jinglepocket" }
local function seasonalName(name)
  for _, n in ipairs(NW.SEASONAL_VENDOR) do if name:find(n, 1, true) then return true end end
  return false
end
-- why a recipe is too slow to get for a leveling plan, or nil
local function slowWhy(r)
  local cent, what = NW.CentaurRecipe(r)
  if cent == false then return what end
  if NW.GatedVendorOnly(r) then return "Seller can't be reached" end
  if not NW.db.settings.planFavor and r.where then
    for tok in r.where:gmatch("[^;]+") do if tok == "F" then return "Merchant's Favor recipes are off" end end
  end
  local n = r.recipeItem and NW.RECIPE_REP and NW.RECIPE_REP[r.recipeItem]
  if n and n[2] and n[2] >= 5 then
    local name, have = nil, nil
    if NW.FactionStanding then name, have = NW.FactionStanding(n[1]) end
    if not have or have < n[2] then return "Reputation too low" .. (name and (": " .. name) or "") end
  end
  return nil
end
function NW.SlowRecipe(r) return slowWhy(r) ~= nil end

-- a vendor of your faction, or a neutral one, sells the recipe item (Catalog "V" codes)
function NW.OwnVendor(r)
  local w = r.where
  if not w or w == "" then return false end
  local fac = (UnitFactionGroup and UnitFactionGroup("player")) == "Alliance" and "A" or "H"
  for tok in w:gmatch("[^;]+") do
    if tok == "F" then return true end -- Merchant's Favor: your faction's vendor
    if tok:sub(1, 1) == "V" and (tok:sub(2, 2) == "*" or tok:sub(2, 2) == fac) then
      local name = tok:sub(3):match("^([^,]+)") or ""
      if not (NW.GATED_VENDOR and NW.GATED_VENDOR[name]) and not seasonalName(name) then return true end
    end
  end
  return false
end

local function hasCode(r, codes)
  for tok in (r.where or ""):gmatch("[^;]+") do if codes:find(tok:sub(1, 1), 1, true) then return true end end
  return false
end
-- The quest a recipe waits behind (NW.QUEST_GATED, below), or nil
function NW.QuestGate(r)
  return r and r.item and NW.QUEST_GATED and NW.QUEST_GATED[r.item] or nil
end

-- Can this character get the recipe? The one answer the planner, the locked plan and the pages
-- go by. Returns ok, why not (text), what it costs once (copper; nil: no price known), how
-- ("known" | "rank" | "trainer" | "owned" | "vendor" | "ah").
--   a recipe item in your bags or bank is yours: no cost, whatever the auction house says
--   a vendor counts only for your faction (or neutral), not gated, not seasonal; a vendor price
--     an alt saw at the other faction's vendor is not a price for this character
--   an auction price counts while Auctionator saw the item within the last two days
--   a trainer recipe needs a trainer in the data, or a trainer you opened that listed it
function NW.Obtainable(key, r)
  if not r then return false, "No recipe" end
  if NW.charDB.known[key] and NW.charDB.known[key][r.name] then return true, nil, 0, "known" end
  local skip = NW.charDB.planSkip and NW.charDB.planSkip[key]
  if skip and skip[r.name] then return false, "Skipped" end
  if NW.NotYet(r) then return false, "Not available yet" end
  local q = NW.QuestGate(r)
  if q then return false, q == "a quest" and "Quest reward" or ("Quest: " .. q) end
  if r.src == "known" then return false, "No known source" end
  if r.src == "rank" then return true, nil, 0, "rank" end
  if r.src == "trainer" then
    local seen = NW.db.trainerSeen and NW.db.trainerSeen[key]
    if not (seen and seen.names[r.name]) then
      if NW.NotAtTrainer(key, r) then return false, "Not taught by trainers" end
      if not hasCode(r, "TB") then return false, "No trainer known" end
    end
    return true, nil, r.fee or 0, "trainer"
  end
  local id = r.recipeItem
  if id and (NW.ItemCount(id) or 0) > 0 then return true, nil, 0, "owned" end
  if NW.FavorBlocked and NW.FavorBlocked(r) then return false, "Reputation too low" end
  local slow = slowWhy(r)
  if slow then return false, slow end
  local ah = id and NW.AuctionPrice(id) or nil
  local age = ah and NW.PriceAge(id)
  local fresh = ah and not (age and age >= 2)
  local seenHere = id and NW.charDB.vendorSeen and NW.charDB.vendorSeen[id]
  if NW.OwnVendor(r) or seenHere then
    local v = id and NW.db.vendorPrices[id]
    if v and fresh and ah < v then return true, nil, ah, "ah" end
    if v then return true, nil, v, "vendor" end
    if fresh then return true, nil, ah, "ah" end
    return true, nil, nil, "vendor"
  end
  if fresh then return true, nil, ah, "ah" end
  if ah then return false, ("Not listed for %d days"):format(age) end
  return false, "Not on the auction house"
end

-- The skill caps where you must train the next rank before going on
local RANK_AT = {}
for _, r in ipairs(NW.RANKS) do if r.skill then RANK_AT[r.cap - 75] = r end end

-- Recipes a trainer only teaches after a quest: never leveling steps, unless already known.
-- The Discolored Healing Potion line: Apothecary Renferrel teaches nothing until the Horde quest
-- Wild Eyes (91920, chain from Lost Deathstalkers; outof.games and a Wowhead comment, 2026-12-08).
NW.QUEST_GATED = {
  [4596] = "Wild Eyes", [247239] = "Wild Eyes", [247240] = "Wild Eyes", [247241] = "Wild Eyes",
  [247242] = "Wild Eyes", [241650] = "Wild Eyes",
  -- quest rewards, not trainer recipes (warcraft.wiki.gg Forever leatherworking/tailoring pattern lists, 2026-12-14)
  [279978] = "a quest", [279972] = "a quest", -- Camp Tent, Faction Banner
}
-- (Alliance reaches the Discolored line through the Odd Child's quests in Westfall: Wowhead's
-- WoW Forever Alchemy guide, read 2026-12-14; the quest name itself wasn't confirmed)
table.insert(NW.OnLoad, function()
  if (UnitFactionGroup and UnitFactionGroup("player")) ~= "Alliance" then return end
  for id, q in pairs(NW.QUEST_GATED) do if q == "Wild Eyes" then NW.QUEST_GATED[id] = "the Odd Child's quests" end end
end)

------------------------------------------------------------------------
-- Picking recipes: the cheapest way to each skill point, at today's prices.
-- What's in your bags never bends the choice (it only lowers what you still buy), so the same
-- prices and the same known recipes always give the same picks.
------------------------------------------------------------------------
local nameIndex = {}
local function byNameOf(key)
  local t = nameIndex[key]
  if not t then
    t = {}
    for _, r in ipairs(NW.RECIPES[key] or {}) do if not t[r.name] then t[r.name] = r end end
    nameIndex[key] = t
  end
  return t
end

-- This profession's "make it yourself" table: parts from a recipe you know, or a trainer's you
-- pick up on a rank-up visit (up to 225). A trainer's part recipe from above that (Stonescale Oil
-- at 250, taught in one place) is bought instead; it is made only where nobody sells the part.
local function useCraftTable(key)
  local t = craftTables[key]
  if not t or t.epoch ~= epoch.known then
    t = { of = {}, teach = {}, memo = {}, epoch = epoch.known, price = epoch.price }
    for _, r in ipairs(NW.RECIPES[key] or {}) do
      if r.item and not onCooldown(r) then
        local how = isKnown(key, r) and "known" or nil
        if not how and (r.src == "trainer" or r.src == "rank") and NW.Obtainable(key, r) then
          how = required(key, r) <= 225 and "visit" or "late"
        end
        if how == "late" then
          if not t.teach[r.item] then t.teach[r.item] = r end
        elseif how and not t.of[r.item] then
          t.of[r.item] = r
        end
      end
    end
    craftTables[key] = t
  end
  if t.price ~= epoch.price then t.memo, t.price = {}, epoch.price end
  craftOf, craftMemo, teachOf = t.of, t.memo, t.teach
  NW.craftKey = key
end

-- Which parts the plan makes rather than buys, decided for all its steps at once so that an item
-- is never bought for one step and made for another: runs = { { from, to, recipe } } gives
-- [n] = { [itemID] = recipe that makes it } for run n.
-- A part is made when its recipe is yours (known, or a trainer's) and making is cheaper than
-- buying, or nobody sells it but what it is made from can be had, and it sits within two levels
-- of a step (bolts for a bomb, powder for the bolts' dynamite). At a step that comes before its
-- recipe can be learned it is bought.
-- fixed: decisions already taken elsewhere in the plan ({ [itemID] = recipe, or false for bought }).
local function decideParts(key, runs, fixed)
  local want = {}
  -- can it be had at all: bought, or made (three levels at most) from things that can be? With
  -- no price for anything there is nothing to go on, and the part stays a thing to buy.
  local function feasible(id, depth)
    if NW.BuyPrice(id) then return true end
    local pr = craftOf[id] or teachOf[id]
    if not pr or depth >= 3 then return false end
    for _, re in ipairs(pr.reagents) do if not feasible(re[1], depth + 1) then return false end end
    return true
  end
  local function wanted(id)
    local w = want[id]
    if w == nil then
      w = fixed and fixed[id]
      if w == nil then
        w = false
        local buy = NW.BuyPrice(id)
        local pr = craftOf[id]
        if not pr and not buy then pr = teachOf[id] end
        if pr then
          local _, src = NW.Price(id)
          if src == "craft" or (not buy and feasible(id, 0)) then w = pr end
        end
      end
      want[id] = w
    end
    return w
  end
  local M = {}
  for _, run in ipairs(runs) do
    local r = run[3]
    for _, re in ipairs(r and r.reagents or {}) do
      local pr = wanted(re[1])
      if pr and pr ~= r then
        M[re[1]] = pr
        for _, re2 in ipairs(pr.reagents) do
          local p2 = wanted(re2[1])
          if p2 and p2 ~= pr then M[re2[1]] = p2 end
        end
      end
    end
  end
  local out = {}
  for n, run in ipairs(runs) do
    local mk = {}
    local r = run[3]
    local function reach(id, depth)
      local pr = M[id]
      if not pr or mk[id] or pr == r or depth > 4 then return end
      if not (isKnown(key, pr) or required(key, pr) <= run[1]) then return end
      mk[id] = pr
      for _, re in ipairs(pr.reagents) do reach(re[1], depth + 1) end
    end
    for _, re in ipairs(r and r.reagents or {}) do reach(re[1], 1) end
    out[n] = mk
  end
  return out
end

-- pick[sk] = { i = recipe index, needs = a recipe to buy } or false, for sk in from .. to - 1.
-- opt.exclude: recipe names that may not be picked (a replacement for part of a locked plan).
local function pickPoints(key, from, to, opt)
  local s = NW.db.settings
  -- Strategy affects recipe selection. The shopping list still uses actual prices.
  local strategy = s.planStrategy
  -- Cooking can be held to some ingredients (fish only, no fish, or what the Fishing + Cooking plan allows)
  local allow = key == "cooking" and NW.CookAllow or nil
  -- Cooking has no resale choice on its page, so it never counts one
  local sell = key ~= "cooking" and s.planSellBack or false
  local recipes = NW.RECIPES[key] or {}
  local exclude = opt and opt.exclude
  local madeHere = {} -- what this profession's recipes make, known or not (the full recipe list too)
  for _, r in ipairs(recipes) do if r.item then madeHere[r.item] = true end end
  for _, r in ipairs(NW.CATALOG and NW.CATALOG[key] or {}) do if r.item then madeHere[r.item] = true end end
  local costOf, unknownOf = {}, {}
  for i, r in ipairs(recipes) do costOf[i], unknownOf[i] = craftCost(r, sell) end
  local gatherWeight
  if strategy == "gather" and NW.Mat and NW.Mat.Get then
    gatherWeight = {}
    local weights = {}
    for i, r in ipairs(recipes) do
      local units = 0
      for _, re in ipairs(r.reagents) do
        local id = re[1]
        if not weights[id] then
          local entry = NW.Mat.Get(id)
          local src = entry and entry.src
          local farmable = src and (src.nodes or src.obj or src.fishing or src.skin or src.loot)
          -- Count the effort of farming and prefer it to units without a direct farming source.
          weights[id] = farmable and 1 or 20
        end
        units = units + re[2] * weights[id]
      end
      gatherWeight[i] = 1 + units
    end
  end

  -- What it costs once to get a recipe you don't know: the recipe item, or
  -- the trainer's fee. Spread over the points it would be used for, so the
  -- plan doesn't buy a recipe for a handful of skill-ups.
  -- A trainer recipe you can't pick up on a rank-up visit the plan makes (or at the start, when
  -- you're learning the profession) means its own trip to a trainer: weighed as if it cost 1g more,
  -- so a recipe you know wins unless the new one saves real money. (Planning only; never shown.)
  -- Made at skill sk, a visit counts when it comes before sk in this plan and the recipe can be
  -- learned there.
  local startVisit = not NW.ProfSkill(key)
  local TRIP = 10000
  local function tripAt(i, sk)
    local r = recipes[i]
    if not (r.src == "trainer" or r.src == "rank") or isKnown(key, r) then return false end
    local req = r.orange or r.yellow or 0
    if startVisit and req <= from then return false end
    for _, rk in ipairs(NW.RANKS) do
      local v = rk.cap
      if v >= from and v <= sk and v < to and req <= v then return false end
    end
    return true
  end
  local onceOf, ownedItem = {}, {}
  for i, r in ipairs(recipes) do
    local ok, _, cost, how = NW.Obtainable(key, r)
    if not ok or (exclude and exclude[r.name]) then
      onceOf[i] = 1e9 -- skipped, not open yet, behind a quest or a reputation, no source, or a drop nobody lists
    else
      if how == "owned" then
        -- the recipe item is in your bags: yours to use, but weighed at what it goes for, so
        -- buying the plan's recipes never changes the plan
        ownedItem[i] = true
        local v, ah = NW.db.vendorPrices[r.recipeItem], NW.AuctionPrice(r.recipeItem)
        cost = (v and ah and math.min(v, ah)) or v or ah
      end
      onceOf[i] = cost or 10000 -- a vendor's recipe you haven't seen the price of: assume about 1g
    end
  end
  -- what doesn't change from one skill point to the next, worked out once (the
  -- loop below runs for every point, pass and recipe: in game, asking the
  -- reputation and trainer checks there ran past the client's script limit)
  local knownI, trainerI, reqI, offI = {}, {}, {}, {}
  for i, r in ipairs(recipes) do
    knownI[i] = isKnown(key, r)
    trainerI[i] = r.src == "rank" or r.src == "trainer"
    reqI[i] = required(key, r)
    offI[i] = NW.NO_LEVEL[r.name] or false
    -- a part of this profession nobody sells: the step waits until you can make the part, and
    -- a part you can never make (its pattern isn't yours) rules the recipe out
    for _, re in ipairs(r.reagents) do
      local id = re[1]
      if madeHere[id] and not NW.BuyPrice(id) then
        local pr = craftOf[id] or teachOf[id]
        if not pr then offI[i] = true
        elseif not isKnown(key, pr) then reqI[i] = math.max(reqI[i], required(key, pr)) end
      end
    end
  end
  -- only recipes you could use at this point and that still give skill-ups can be
  -- picked: the list (in recipe order) changes only where one comes in or goes grey
  local bound, active = {}, {}
  for i, r in ipairs(recipes) do bound[reqI[i]] = true bound[r.grey] = true end
  -- pick the cheapest recipe for each skill point
  local pick = {}
  -- a recipe the plan has moved on from doesn't come back later (Fine Leather Boots at 65,
  -- then again at 95), unless nothing else at all gives skill-ups there
  local gone, lastBest = {}, nil
  local used = {}
  local gaps = 0
  local costAt = {} -- [sk][i] = cost per point of every recipe that could do it
  for sk = from, to - 1 do
    if sk == from or bound[sk] then
      active = {}
      for i, r in ipairs(recipes) do if reqI[i] <= sk and sk < r.grey then active[#active + 1] = i end end
    end
    local best, bestCost, bestNeeds
    local here = {}
    costAt[sk] = here
    -- Known recipes: the trainer's are fair game once nothing you know is still
    -- likely to give a point (under half a chance), not only once it's grey
    local knownP = 0
    if strategy == "known" then
      for _, i in ipairs(active) do
        local r = recipes[i]
        if (knownI[i] or r.src == "rank") and not NW.NO_LEVEL[r.name] then
          knownP = math.max(knownP, NW.SkillUpChance(r, sk))
        end
      end
    end
    -- every craft is a little effort on top of its materials (time, the
    -- cast): without it, a near-grey recipe with dirt-cheap materials (Rough
    -- Stone) looks cheapest even at 20 crafts per point
    local effort = 20 + sk
    -- passes: recipes that still give a point at least a quarter of the time (1; 2 lets "Known
    -- recipes" reach for the trainer's), then any chance at all (3), and only when nothing else
    -- gives a point there, a recipe the plan has left (4).
    -- Otherwise the plan rides the last trainer recipe nearly to grey.
    for pass = 1, 4 do
      local floor = pass < 3 and 0.25 or 0
      for _, i in ipairs(active) do
        local r = recipes[i]
        local trainer = trainerI[i]
        local avail = trainer or knownI[i]
        -- Known recipes: what you know first, the trainer's only where nothing you know works; never a bought one
        if strategy == "known" then
          if knownI[i] or r.src == "rank" then avail = true
          elseif trainer and (pass >= 2 or knownP < 0.5) then avail = true
          else avail = nil end
        end
        if offI[i] then avail = nil end
        if allow and avail ~= nil and not allow(r, sk) then avail = nil end
        -- "Include purchasable recipes" off: none is planned (one already in your bags isn't a purchase)
        if avail == false and not s.planRecipeItems and not ownedItem[i] then avail = nil end
        if gone[i] and pass < 4 then avail = nil end
        local needsRecipe = not avail
        if avail ~= nil and reqI[i] <= sk then
          local p = NW.SkillUpChance(r, sk)
          if p > 0 and p >= floor and onceOf[i] < 1e9 and not (r.cooldownMat and pass < 3) then -- (1e9: can't be learned yet)
            -- unknown prices count as expensive (10g each) so priced options win
            local c = (costOf[i] + (r.guessExtra or 0) + unknownOf[i] * 100000 + effort) / p
            -- Fewest crafts: the best skill-up chance wins; cost only breaks ties
            if strategy == "crafts" then c = 1 / p + c * 1e-7 end
            if needsRecipe then c = c * 1.15 end -- slight nudge toward what you can learn now
            if not used[i] and strategy ~= "crafts" then
              local once = onceOf[i] + (tripAt(i, sk) and TRIP or 0)
              if once > 0 then c = c + once / math.max(1, math.min(r.green + (r.grey - r.green) / 2, to) - sk) end
            end
            if gatherWeight then
              -- A bought recipe is an additional purchase. Ordinary costs break score ties.
              local buyRecipe = needsRecipe and not ownedItem[i] and 20 or 0
              c = (gatherWeight[i] + buyRecipe) / p + math.max(0, c) / (1 + math.max(0, c)) * 0.5
            end
            if not here[i] then here[i] = { c, needsRecipe, p } end
            if not best or c < bestCost then best, bestCost, bestNeeds = i, c, needsRecipe end
          end
        end
      end
      if best then break end
    end
    -- Ride a recipe until it turns green, then move on (the way leveling guides
    -- do it): the one you're making stays while it's orange or yellow unless
    -- another is cheaper by more than a tenth, and once it's green a recipe
    -- that's still orange or yellow takes over if it costs about the same.
    -- (At half again the cost, riding added 2-10% to whole plans.)
    local prev = sk > from and pick[sk - 1]
    local cur = prev and here[prev.i]
    if cur and best ~= prev.i and sk < recipes[prev.i].green and cur[3] >= 0.25 and cur[1] <= bestCost * 1.1 then
      best, bestCost, bestNeeds = prev.i, cur[1], cur[2]
    end
    if best and sk >= recipes[best].green then
      local alt, altC, altN
      for _, i in ipairs(active) do
        local c = here[i]
        if c and not gone[i] and sk < recipes[i].green and c[1] <= bestCost * 1.1 and (not altC or c[1] < altC) then alt, altC, altN = i, c[1], c[2] end
      end
      if alt then best, bestCost, bestNeeds = alt, altC, altN end
    end
    if best then used[best] = true end
    pick[sk] = best and { i = best, needs = bestNeeds } or false
    if best then
      if lastBest and lastBest ~= best then gone[lastBest] = true end
      lastBest = best
    end
    if not best then gaps = gaps + 1 end
  end

  -- may recipe i take over points a..b without coming back after it was left, or leaving a
  -- second run of itself behind? (it must not be used anywhere outside its own neighbouring run)
  local function free(i, a, b)
    local lo, hi = a, b
    while lo - 1 >= from and pick[lo - 1] and pick[lo - 1].i == i do lo = lo - 1 end
    while hi + 1 < to and pick[hi + 1] and pick[hi + 1].i == i do hi = hi + 1 end
    for k = from, to - 1 do
      if (k < lo or k > hi) and pick[k] and pick[k].i == i then return false end
    end
    return true
  end
  -- a recipe for only a point or two, between others, folds into a neighbour
  -- that can do those points too, unless that costs a lot more
  for _ = 1, 3 do
    local changed = false
    local sk = from
    while sk < to do
      local pk = pick[sk]
      local e = sk
      while e + 1 < to and pick[e + 1] and pk and pick[e + 1].i == pk.i do e = e + 1 end
      local before, after = sk > from and pick[sk - 1], e + 1 < to and pick[e + 1]
      if pk and e - sk < 3 then
        local own = 0
        for k = sk, e do own = own + (costAt[k][pk.i] and costAt[k][pk.i][1] or 0) end
        local bestN, bestSum
        for _, nb in ipairs({ before, after }) do
          if nb and nb.i ~= pk.i and free(nb.i, sk, e) then
            local sum = 0
            for k = sk, e do
              local c = costAt[k][nb.i]
              if not c or c[3] < 0.25 then sum = nil break end
              sum = sum + c[1]
            end
            if sum and sum <= own * 1.25 and (not bestSum or sum < bestSum) then bestN, bestSum = nb, sum end
          end
        end
        if bestN then
          for k = sk, e do pick[k] = { i = bestN.i, needs = costAt[k][bestN.i][2] } end
          changed = true
        end
      end
      sk = e + 1
    end
    if not changed then break end
  end
  return pick, gaps, recipes
end

-- runs of one recipe: { { from, to, recipe } } (recipe nil: nothing gives a point there)
local function runsOf(pick, recipes, from, to)
  local runs, cur = {}, nil
  for sk = from, to - 1 do
    local pk = pick[sk]
    local r = pk and recipes[pk.i] or nil
    if not cur or cur[3] ~= r then
      cur = { sk, sk + 1, r }
      runs[#runs + 1] = cur
    else
      cur[2] = sk + 1
    end
  end
  return runs
end

------------------------------------------------------------------------
-- Guide plans: the route in Professions/Routes.lua, step by step, with the guide's own craft
-- counts. A step whose recipe this character can't use (skipped, not obtainable, a purchasable
-- recipe with those switched off, not a leveling recipe) gives way to the route's alternative,
-- and where there is none that can be used, to the price planner for just those points.
------------------------------------------------------------------------
local G = { index = {} }

-- "guide" (follow the route) or "cheapest" (the price planner), for a profession
function NW.PlanMode(key)
  if NW.db.settings.planMode == "cheapest" then return "cheapest" end
  return (key == nil or (NW.ROUTES and NW.ROUTES[key])) and "guide" or "cheapest"
end

-- the leveling recipe a route entry names: the item it makes, or "s" .. spell id
function G.recipe(key, id)
  local ix = G.index[key]
  if not ix then
    ix = {}
    for _, r in ipairs(NW.RECIPES[key] or {}) do
      local k = r.item or (r.spell and ("s" .. r.spell))
      if k and not ix[k] then ix[k] = r end
    end
    G.index[key] = ix
  end
  return ix[id]
end

-- may the plan count on this recipe at skill sk? (bad: names ruled out by the caller)
function G.usable(key, r, sk, bad)
  if not r or (bad and bad[r.name]) or NW.NO_LEVEL[r.name] or onCooldown(r) then return false end
  local ok, _, _, how = NW.Obtainable(key, r)
  if not ok then return false end
  -- "Include purchasable recipes" off: only what you know, the trainer's, or a recipe item you hold
  if not NW.db.settings.planRecipeItems and not (how == "known" or how == "rank" or how == "trainer" or how == "owned") then return false end
  if key == "cooking" and NW.CookAllow and not NW.CookAllow(r, sk) then return false end
  return true
end

-- A route step's own craft count, spread over its skill points: cum[sk] = crafts made before
-- skill sk. A point the recipe is sure to give takes one craft; the rest of the count goes to
-- the other points in proportion to the tries each takes. So a part of a step (you start
-- mid-range, or level to below its end) gets its share, and the parts add up to the count.
function G.spread(r, a, b, n)
  local cum, w, sure, W = { [a] = 0 }, {}, 0, 0
  for sk = a, b - 1 do
    local p = NW.SkillUpChance(r, sk)
    if p >= 1 then sure = sure + 1 elseif p > 0 then w[sk] = 1 / p; W = W + w[sk] end
  end
  local extra = n - sure
  local even = extra < 0 or (extra > 0 and W == 0)
  local acc = 0
  for sk = a, b - 1 do
    if even then acc = acc + n / (b - a)
    elseif w[sk] then acc = acc + extra * w[sk] / W
    elseif NW.SkillUpChance(r, sk) >= 1 then acc = acc + 1 end
    cum[sk + 1] = acc
  end
  return cum
end
-- crafts of kit step ks (a route step with a count) that fall on skill point sk
function G.at(memo, ks, r, sk)
  local cum = memo[ks]
  if not cum then
    cum = G.spread(r, ks.r0 or ks[1], ks.r1 or ks[2], ks.n)
    memo[ks] = cum
  end
  return math.floor((cum[sk + 1] or 0) + 0.5 + 1e-6) - math.floor((cum[sk] or 0) + 0.5 + 1e-6)
end

-- The route from skill lo to hi as steps: { from, to, name, recipe = , g = true, n = the guide's
-- count for its whole range, r0, r1 = that range where the step covers only part of it }, and
-- for points the route can't do, the price planner's steps ({ from, to, name, recipe = }).
-- opt.bad: recipe names not to use; opt.exclude: names the price planner may not use either.
function G.resolve(key, lo, hi, opt)
  local route = NW.ROUTES[key]
  local bad = opt and opt.bad
  local cover, names = {}, {}
  local i = 1
  while i <= #route do
    local e = route[i]
    local opts = { {} }
    for j = i, i + (e.with or 0) do opts[1][#opts[1] + 1] = route[j] end
    for _, a in ipairs(e.alt or {}) do opts[#opts + 1] = a end
    i = i + (e.with or 0) + 1
    local first = opts[1]
    if first[#first][2] > lo and first[1][1] < hi then
      -- the guide's own choice, else the first alternative every step of which can be used
      local take
      for _, o in ipairs(opts) do
        local all = true
        for _, st in ipairs(o) do
          if not G.usable(key, G.recipe(key, st[3]), st[1], bad) then all = false break end
        end
        if all then take = o break end
      end
      for _, st in ipairs(take or first) do
        local r = G.recipe(key, st[3])
        if G.usable(key, r, st[1], bad) then
          -- (not before it can be learned, not once it is grey)
          local c = { st = st, r = r }
          for sk = math.max(st[1], lo, required(key, r)), math.min(st[2], hi, r.grey) - 1 do cover[sk] = cover[sk] or c end
          names[r.name] = true
        end
      end
    end
  end
  local out = {}
  local sk = lo
  while sk < hi do
    local c = cover[sk]
    local e = sk + 1
    while e < hi and cover[e] == c do e = e + 1 end
    if c then
      local st = c.st
      out[#out + 1] = { sk, e, c.r.name, recipe = c.r, g = true, n = st[4], r0 = st[1] ~= sk and st[1] or nil, r1 = st[2] ~= e and st[2] or nil }
    else
      -- nothing of the route here: the price planner, kept off the route's other recipes (the
      -- steps on either side may run on)
      local ex = {}
      for name in pairs(opt and opt.exclude or {}) do ex[name] = true end
      for name in pairs(names) do ex[name] = true end
      for _, nb in ipairs({ cover[sk - 1] or false, cover[e] or false }) do if nb then ex[nb.r.name] = nil end end
      for name in pairs(bad or {}) do ex[name] = true end
      local pick, _, recipes = pickPoints(key, sk, e, { exclude = ex })
      for _, run in ipairs(runsOf(pick, recipes, sk, e)) do
        if run[3] then out[#out + 1] = { run[1], run[2], run[3].name, recipe = run[3] } end
      end
    end
    sk = e
  end
  return out
end

-- Which parts each of those steps makes first (step.mk = { [itemID] = recipe }): a route step
-- makes the route's own parts (NW.ROUTES[key].make) and buys the rest, as the guide's material
-- lists do; the price planner's steps decide by price, in line with the route's.
-- fixed: decisions already taken elsewhere in the plan ({ [itemID] = recipe, or false for bought }).
function G.parts(key, steps, fixed)
  local make = NW.ROUTES[key].make or {}
  fixed = fixed or {}
  local used = {}
  for _, st in ipairs(steps) do
    if st.g then
      local mk = {}
      local function reach(r, depth)
        for _, re in ipairs(r.reagents) do
          local id = re[1]
          used[id] = true
          local pr = make[id] and fixed[id] ~= false and (fixed[id] or craftOf[id] or teachOf[id]) or nil
          if pr and pr ~= st.recipe and pr ~= r and not mk[id] and depth <= 3 and (isKnown(key, pr) or required(key, pr) <= st[1]) then
            mk[id] = pr
            fixed[id] = pr
            reach(pr, depth + 1)
          end
        end
      end
      reach(st.recipe, 1)
      st.mk = mk
    end
  end
  for id in pairs(used) do if fixed[id] == nil then fixed[id] = false end end
  local runs, at = {}, {}
  for _, st in ipairs(steps) do
    if not st.g then runs[#runs + 1] = { st[1], st[2], st.recipe }; at[#runs] = st end
  end
  if #runs > 0 then
    local parts = decideParts(key, runs, fixed)
    for n, st in ipairs(at) do st.mk = parts[n] end
  end
end

------------------------------------------------------------------------
-- The plan you bought for ("kit"), per character and profession, learned or not:
--   charDB.planKit[key] = { v = 2, state = "draft" | "locked", to = 300, made, sig,
--     mode = "guide" for a plan that follows the route (nil: the price planner's),
--     steps = { { from, to, recipe name, mk = { [part itemID] = recipe name that makes it },
--       g = true for a step of the route, n = the guide's craft count for it, r0, r1 = the range
--       that count is for where the step covers only part of it } },
--     seen = { [itemID] = how many you had when the draft was made }   (draft only)
--     list = { [itemID] = pieces the whole list asked for when it locked },
--     why = "bought" | "shopped" | "crafted" | "asked" | "migrated", lockedAt, skill, legacy }
-- A draft is the plan at today's prices and follows them. It locks when you act on it: something
-- on its shopping list (or one of its recipe items) arrives in your bags, Auctionator searches
-- the auction house for something on the list, your skill goes up, you craft from Nodewalker, or
-- NW.LockPlan is called. It doesn't lock by itself, and not at all while
-- the profession's recipes haven't been read yet. Once locked, which recipes, which parts you make
-- and which you buy stay as they are: prices, scans, item info, skill-ups, reloads and addon
-- updates only change what is left to buy. Your options (how plans are made), Skip, Re-plan and
-- accepting a replacement are the only things that change it.
-- A locked step that can no longer be done isn't swapped out behind your back: it shows as
-- blocked with the reason and a proposed replacement (NW.ReplaceBlocked takes it).
------------------------------------------------------------------------
function NW.Kit(key)
  local kits = NW.charDB.planKit
  local kit = kits and kits[key]
  if not kit then return nil end
  local sk = NW.ProfSkill(key)
  if sk and sk >= kit.to then kits[key] = nil; return nil end
  return kit
end
local kitSeq = 0
local function kitStamp()
  kitSeq = kitSeq + 1
  return time() .. "." .. kitSeq
end
-- what the kit was chosen under; changing any of these chooses a new one
-- (an addon update never re-plans a list you may have bought for: only your own
-- options do, so the version at the front of the signature isn't compared)
local function kitSig(key)
  local s = NW.db.settings
  local sell = key ~= "cooking" and s.planSellBack or false
  return "k7|" .. (s.planStrategy or "") .. "|" .. tostring(sell) .. "|" .. (s.planRecipeItems and "r" or "") .. (s.planFavor and "f" or "")
    .. "|" .. (key == "cooking" and NW.CookAllow and NW.CookAllowKey() or "")
end
local function sigOpts(sig) return (tostring(sig):gsub("^k%d+|", "")) end

-- What a draft is still waiting for, or nil: "recipes" (you have the profession but its window
-- hasn't been read: nothing counts as known yet) or "prices" (Auctionator is there with no price
-- for anything this profession uses)
local hasPrices = {}
local function waitingFor(key)
  if NW.ProfSkill(key) and not NW.charDB.recipeScanAt[key] and not next(NW.charDB.known[key] or {}) then return "recipes" end
  if NW.HasAuctionator() then
    local h = hasPrices[key]
    if not h or h.epoch ~= epoch.price then
      h = { epoch = epoch.price, any = false }
      for _, r in ipairs(NW.RECIPES[key] or {}) do
        for _, re in ipairs(r.reagents) do if NW.AuctionPrice(re[1]) then h.any = true break end end
        if h.any then break end
      end
      hasPrices[key] = h
    end
    if not h.any then return "prices" end
  end
  return nil
end

local materialize -- (below)
local function partNames(mk)
  local out = {}
  for id, r in pairs(mk) do out[id] = r.name end
  return out
end
-- what a draft's shopping list asks you to get, and how many of each you have now
local function noteSeen(key, kit)
  kit.seen = nil
  if not bagsReady then return end
  local plan = materialize(key, kit, math.min(NW.ProfSkill(key) or 1, kit.to - 1), kit.to)
  local seen = {}
  for _, e in ipairs(plan.costs.list) do if e.buy > 0 then seen[e.id] = NW.ItemCount(e.id) or 0 end end
  for _, e in ipairs(plan.costs.recipeList) do if e.item and not e.owned and not e.fee then seen[e.item] = NW.ItemCount(e.item) or 0 end end
  kit.seen = seen
end
local draftAt = {} -- [key] = what a draft was made from (this session)
local function draftInputs(key)
  local skip = {}
  for name in pairs(NW.charDB.planSkip and NW.charDB.planSkip[key] or {}) do skip[#skip + 1] = name end
  table.sort(skip)
  return epoch.price .. ":" .. epoch.known .. ":" .. ownedSig(key) .. ":" .. (NW.FavorKey and NW.FavorKey() or "") .. ":"
    .. tostring(NW.ProfSkill(key) ~= nil) .. ":" .. tostring(UnitFactionGroup and UnitFactionGroup("player")) .. ":" .. table.concat(skip, ",")
end
-- a step of G.resolve as the kit keeps it
local function kitStep(st)
  return { st[1], st[2], st[3], mk = partNames(st.mk or {}), g = st.g, n = st.n, r0 = st.r0, r1 = st.r1 }
end
local function draftKit(key)
  useCraftTable(key)
  local kit = { v = 2, state = "draft", to = 300, made = kitStamp(), sig = kitSig(key), steps = {}, skill = NW.ProfSkill(key),
    waited = waitingFor(key) == "recipes" or nil } -- (made before the profession's recipes were read: never locked as it is)
  if NW.PlanMode(key) == "guide" then
    kit.mode = "guide"
    local steps = G.resolve(key, 1, 300)
    G.parts(key, steps)
    for _, st in ipairs(steps) do kit.steps[#kit.steps + 1] = kitStep(st) end
  else
    local pick, _, recipes = pickPoints(key, 1, 300)
    local runs = runsOf(pick, recipes, 1, 300)
    local parts = decideParts(key, runs)
    for n, run in ipairs(runs) do
      if run[3] then kit.steps[#kit.steps + 1] = { run[1], run[2], run[3].name, mk = partNames(parts[n]) } end
    end
  end
  NW.charDB.planKit = NW.charDB.planKit or {}
  NW.charDB.planKit[key] = kit
  draftAt[key] = draftInputs(key)
  noteSeen(key, kit)
  return kit
end
local function lockNow(key, kit, why)
  kit.state, kit.why, kit.lockedAt, kit.seen = "locked", why, time(), nil
  local plan = materialize(key, kit, math.min(NW.ProfSkill(key) or 1, kit.to - 1), kit.to)
  local list = {}
  for _, e in ipairs(plan.costs.list) do list[e.id] = e.need end
  kit.list = list
  planCache = {}
end
-- has the player acted on this draft?
local function lockDue(key, kit)
  if kit.waited or waitingFor(key) == "recipes" then return nil end
  local sk = NW.ProfSkill(key)
  if kit.skill and sk and sk > kit.skill then return "crafted" end
  for id, n in pairs(kit.seen or {}) do
    if (NW.ItemCount(id) or 0) > n then return "bought" end
  end
  return nil
end

-- recipe names a replacement may not use: everything else the kit holds (no way back to a
-- recipe the plan has left or has yet to reach)
local function kitNames(kit)
  local t = {}
  for _, ks in ipairs(kit.steps) do t[ks[3]] = true end
  return t
end
-- a replacement for points a .. b - 1 of a kit: { { from, to, name, recipe } } (recipe nil: nothing found)
-- name: the recipe being replaced. A guide plan asks the route first (its alternative, cut to
-- these points), and its entries carry what a kit step of the route does (g, n, r0, r1).
local function proposeFor(key, kit, a, b, name)
  if kit.mode == "guide" and NW.ROUTES and NW.ROUTES[key] then
    local out = {}
    for _, st in ipairs(G.resolve(key, a, b, { bad = name and { [name] = true } or nil, exclude = kitNames(kit) })) do
      out[#out + 1] = { from = st[1], to = st[2], name = st[3], recipe = st.recipe, g = st.g, n = st.n, r0 = st.r0, r1 = st.r1 }
    end
    return out
  end
  local pick, _, recipes = pickPoints(key, a, b, { exclude = kitNames(kit) })
  local out = {}
  for _, run in ipairs(runsOf(pick, recipes, a, b)) do
    out[#out + 1] = { from = run[1], to = run[2], name = run[3] and run[3].name or nil, recipe = run[3] }
  end
  return out
end

-- A kit saved by an earlier version ("k5"/"k6": recipe names and ranges only) is a lock the
-- player may have bought for: its recipes stay exactly as they are. Which parts are made and
-- which bought is decided now, once, and kept. Ranges it left open are filled with recipes it
-- doesn't use elsewhere.
local function migrateKit(key, old)
  useCraftTable(key)
  local byName = byNameOf(key)
  local kit = { v = 2, state = "locked", why = "migrated", legacy = true, to = old.to or 300, made = tostring(old.made or kitStamp()),
    sig = old.sig or kitSig(key), steps = {}, lockedAt = time() }
  local olds = {}
  for _, ks in ipairs(old.steps or {}) do
    if type(ks) == "table" and type(ks[1]) == "number" and type(ks[2]) == "number" and type(ks[3]) == "string" and ks[2] > ks[1] then
      olds[#olds + 1] = { ks[1], ks[2], ks[3] }
    end
  end
  table.sort(olds, function(a, b) return a[1] < b[1] end)
  kit.steps = olds
  local at = math.max(1, NW.ProfSkill(key) or 1)
  local filled = {}
  local function fill(a, b)
    if b <= a then return end
    for _, pr in ipairs(proposeFor(key, kit, a, b)) do
      if pr.name then filled[#filled + 1] = { pr.from, pr.to, pr.name } end
    end
  end
  for _, ks in ipairs(olds) do
    if ks[1] > at then fill(at, math.min(ks[1], kit.to)) end
    at = math.max(at, ks[2])
  end
  fill(at, kit.to)
  for _, ks in ipairs(filled) do kit.steps[#kit.steps + 1] = ks end
  table.sort(kit.steps, function(a, b) return a[1] < b[1] end)
  local runs = {}
  for n, ks in ipairs(kit.steps) do runs[n] = { ks[1], ks[2], byName[ks[3]] } end
  local parts = decideParts(key, runs)
  for n, ks in ipairs(kit.steps) do ks.mk = partNames(parts[n]) end
  NW.charDB.planKit[key] = kit
  return kit
end

local checkedKit
local kitChecked = {}
local function currentKit(key)
  local kit = NW.Kit(key)
  local stamp = epoch.price .. ":" .. epoch.known .. ":" .. epoch.bags .. ":" .. kitSig(key) .. ":" .. NW.PlanMode(key)
    .. (NW.db.settings.planModeAt or "")
  local done = kitChecked[key]
  if kit and done and done.kit == kit and done.stamp == stamp then return kit end
  kit = checkedKit(key, kit)
  kitChecked[key] = { kit = kit, stamp = stamp }
  return kit
end
-- the kit to plan by: migrated, re-made when your options changed, locked when you acted on
-- the draft, re-drafted when prices or what you know changed
checkedKit = function(key, kit)
  if kit and not kit.v then kit = migrateKit(key, kit) end
  if kit and sigOpts(kit.sig) ~= sigOpts(kitSig(key)) then kit = nil end
  -- Guide or Cheapest: a draft follows the option. A locked plan stays as it was made (plans
  -- locked before there were guide plans are the price planner's) until you choose the other
  -- way yourself, on any character, after it locked.
  if kit and (kit.mode or "cheapest") ~= NW.PlanMode(key)
    and (kit.state ~= "locked" or (NW.db.settings.planModeAt or 0) > (kit.lockedAt or 0)) then
    kit = nil
  end
  if kit and kit.state == "draft" then
    if kit.waited then
      -- drawn before the recipes were read: a new draft, and what's in the bags counted afresh
      if waitingFor(key) ~= "recipes" or draftAt[key] ~= draftInputs(key) then kit = nil else noteSeen(key, kit) end
    else
      local why = lockDue(key, kit)
      if why then
        lockNow(key, kit, why)
      elseif draftAt[key] ~= draftInputs(key) then
        kit = nil
      end
    end
  end
  return kit or draftKit(key)
end

-- "none" | "draft" | "locked", and { waiting = "recipes" | "prices" | nil (what a draft lacks),
-- why = what locked it, lockedAt, made (time of the prices it was chosen at), legacy = true for a
-- plan kept from before version 2 }
function NW.KitState(key)
  local kit = NW.charDB.planKit and NW.charDB.planKit[key]
  if not kit then return "none", { waiting = waitingFor(key) } end
  if not kit.v then return "locked", { why = "migrated", legacy = true, made = tonumber(tostring(kit.made):match("^%d+")) } end
  return kit.state, { waiting = kit.state == "draft" and waitingFor(key) or nil, why = kit.why, lockedAt = kit.lockedAt,
    made = tonumber(tostring(kit.made):match("^%d+")), legacy = kit.legacy }
end
-- Auction listings just came in for these items ({ [itemID] = ... }): a draft whose shopping
-- list has one of them locks as it stands
function NW.PlanShopped(ids)
  for key, kit in pairs(NW.charDB.planKit or {}) do
    if type(kit) == "table" and kit.v and kit.state == "draft" and not kit.waited and kit.seen then
      for id in pairs(ids) do
        if kit.seen[id] ~= nil then
          useCraftTable(key)
          lockNow(key, kit, "shopped")
          NW.InvalidatePlans("bags")
          break
        end
      end
    end
  end
end
-- Lock the plan as it stands (a "Lock plan" button, Search AH, Save for alts). True when it locked now.
function NW.LockPlan(key)
  if not (key and NW.RECIPES[key] and #NW.RECIPES[key] > 0) then return false end
  useCraftTable(key)
  local kit = currentKit(key)
  if kit.state == "locked" then return false end
  lockNow(key, kit, "asked")
  NW.InvalidatePlans("bags")
  return true
end
NW.LockKit = NW.LockPlan
-- The player acted on the plan on screen (crafted from Nodewalker): a draft locks as it stands
function NW.PlanActed(key, why)
  local kit = NW.charDB.planKit and NW.charDB.planKit[key]
  if kit and kit.v and kit.state == "draft" and not kit.waited and waitingFor(key) ~= "recipes" then
    useCraftTable(key)
    lockNow(key, kit, why or "crafted")
  end
end
-- "Re-plan at today's prices": a new draft, whatever the old plan was
function NW.RebuildKit(key)
  if NW.charDB.planKit then NW.charDB.planKit[key] = nil end
  draftAt[key] = nil
  NW.InvalidatePlans()
  if key and NW.RECIPES[key] and #NW.RECIPES[key] > 0 then draftKit(key) end
end
function NW.ClearKit(key) NW.RebuildKit(key) end
-- Choose how plans are made: "guide" or "cheapest". Your choice: this character's plans made the
-- other way are drawn again now, locked or not (another character's when it next plans).
function NW.SetPlanMode(mode)
  local s = NW.db.settings
  mode = mode == "cheapest" and "cheapest" or "guide"
  local changed = (s.planMode or "guide") ~= mode
  s.planMode = mode
  if changed then s.planModeAt = time() end
  for key, kit in pairs(NW.charDB.planKit or {}) do
    if type(kit) == "table" and (kit.mode or "cheapest") ~= NW.PlanMode(key) then
      NW.charDB.planKit[key] = nil
      draftAt[key] = nil
      changed = true
    end
  end
  if changed then NW.InvalidatePlans() end
  return changed
end
-- Take the proposed replacement for a recipe of the locked plan (every step of it from your
-- skill on). True when the plan changed.
function NW.ReplaceBlocked(key, name)
  local kit = NW.Kit(key)
  if not (kit and name) then return false end
  if not kit.v then kit = migrateKit(key, kit) end
  useCraftTable(key)
  local sk = NW.ProfSkill(key) or 1
  local byName = byNameOf(key)
  -- what the rest of the plan already makes or buys stays that way for the new steps
  local fixed = {}
  local function note(r, mk, depth)
    for _, re in ipairs(r and r.reagents or {}) do
      local pr = mk and mk[re[1]] and byName[mk[re[1]]]
      if pr then
        fixed[re[1]] = pr
        if depth < 4 then note(pr, mk, depth + 1) end
      elseif fixed[re[1]] == nil then
        fixed[re[1]] = false
      end
    end
  end
  for _, ks in ipairs(kit.steps) do if ks[3] ~= name then note(byName[ks[3]], ks.mk, 1) end end
  local out, changed = {}, false
  for _, ks in ipairs(kit.steps) do
    if ks[3] == name and ks[2] > sk then
      local a = math.max(ks[1], sk)
      if a > ks[1] then out[#out + 1] = { ks[1], a, ks[3], mk = ks.mk, g = ks.g, n = ks.n, r0 = ks.r0 or (ks.n and ks[1]) or nil, r1 = ks.r1 or (ks.n and ks[2]) or nil } end
      if kit.mode == "guide" and NW.ROUTES and NW.ROUTES[key] then
        local steps = {}
        for _, pr in ipairs(proposeFor(key, kit, a, ks[2], name)) do
          if pr.recipe then steps[#steps + 1] = { pr.from, pr.to, pr.name, recipe = pr.recipe, g = pr.g, n = pr.n, r0 = pr.r0, r1 = pr.r1 } end
        end
        G.parts(key, steps, fixed)
        for _, st in ipairs(steps) do out[#out + 1] = kitStep(st) end
      else
        local runs = {}
        for _, pr in ipairs(proposeFor(key, kit, a, ks[2])) do
          if pr.recipe then runs[#runs + 1] = { pr.from, pr.to, pr.recipe } end
        end
        local parts = decideParts(key, runs, fixed)
        for n, run in ipairs(runs) do out[#out + 1] = { run[1], run[2], run[3].name, mk = partNames(parts[n]) } end
      end
      changed = true
    else
      out[#out + 1] = ks
    end
  end
  if changed then
    kit.steps, kit.made = out, kitStamp()
    NW.InvalidatePlans("bags")
  end
  return changed
end
-- Take a recipe out of this character's plans, or put it back. Skipping a recipe of the locked
-- plan replaces its steps (your action); putting one back doesn't change a locked plan.
function NW.SkipRecipe(key, name, on)
  NW.charDB.planSkip = NW.charDB.planSkip or {}
  local t = NW.charDB.planSkip[key] or {}
  NW.charDB.planSkip[key] = t
  t[name] = on and true or nil
  local kit = NW.charDB.planKit and NW.charDB.planKit[key]
  if on and kit and (not kit.v or kit.state == "locked") then NW.ReplaceBlocked(key, name) end
  NW.InvalidatePlans(true)
end

------------------------------------------------------------------------
-- From recipes per skill point to steps with crafts, spares and costs
------------------------------------------------------------------------
-- How many spare crafts a run of one recipe gets, from how much the crafts it needs can vary
-- (variance and third moment of the sum of its points' tries) and how many it needs on average.
--   "Buy once" (the default): enough that a whole 1-300 plan runs short somewhere in fewer than
--   1 leveling in 50 (measured by simulation: tools/enginetests, P-sim). Each run is covered to
--   about 3 standard deviations, with the lopsided tail of near-green recipes counted in.
--   settings.planSpares == "few": the old rule, about 19 runs in 20 each, never more than a
--   third of the run; about 1 plan in 5 then runs short somewhere.
NW.SPARE_Z = 3.0
function NW.SpareCrafts(var, crafts, skew)
  if var <= 0 then return 0 end
  local sd = math.sqrt(var)
  if NW.db.settings.planSpares == "few" then
    return math.max(1, math.min(math.ceil(1.65 * sd), math.floor(crafts / 3)))
  end
  local z = NW.SPARE_Z
  -- (Cornish-Fisher: the quantile of a skewed sum, one term past the normal one)
  local q = z * sd + (z * z - 1) * (skew or 0) / (6 * var)
  -- the count is rounded up before spares are added, so that fraction is cover already
  return math.max(1, math.ceil(q - (math.ceil(crafts - 0.05) - crafts)))
end

-- at[sk] = { r = recipe, ks = the kit step it comes from (nil for a fresh pick), needs = bool } or false
local function stepsFrom(key, from, to, at, kit)
  local s = NW.db.settings
  local sell = key ~= "cooking" and s.planSellBack or false
  local _, maxSkill = NW.ProfSkill(key)
  local steps, gaps = {}, 0
  local cur
  local spreads = {} -- (G.at's memo: the counts of the route's steps, spread over their points)
  for sk = from, to - 1 do
    local e = at[sk]
    local r = e and e.r or nil
    local rankUp = RANK_AT[sk]
    if rankUp and maxSkill and maxSkill >= rankUp.cap then rankUp = nil end -- already trained
    if not cur or cur.recipe ~= r or rankUp then
      cur = { from = sk, to = sk + 1, crafts = 0, var = 0, skew = 0, fixed = 0, sure = 0, recipe = r, rankUp = rankUp, ks = e and e.ks or nil }
      steps[#steps + 1] = cur
    else
      cur.to = sk + 1
    end
    if r then
      local p = NW.SkillUpChance(r, sk)
      if e.ks and e.ks.n then
        -- a step of the route with the guide's own count: its share for this point, no luck added
        local c = G.at(spreads, e.ks, r, sk)
        cur.fixed, cur.sure = cur.fixed + c, cur.sure + c
        if p <= 0 then cur.blocked = cur.blocked or ("No skill-ups from %d"):format(sk) end
      elseif p > 0 then
        cur.sure = cur.sure + 1
        cur.crafts = cur.crafts + 1 / p
        cur.var = cur.var + (1 - p) / (p * p) -- luck: how much the crafts needed can vary
        cur.skew = cur.skew + (1 - p) * (2 - p) / (p * p * p) -- and how lopsided (a long unlucky tail)
      else
        cur.blocked = cur.blocked or ("No skill-ups from %d"):format(sk)
      end
      if required(key, r) > sk then cur.blocked = cur.blocked or ("Needs skill %d"):format(required(key, r)) end
    else
      gaps = gaps + 1
    end
  end
  local total, unknownTotal, fees, paid, blocked = 0, 0, 0, {}, 0
  local rankFee = NW.RANK_FEE[key] or {}
  -- Spare crafts, so bad luck doesn't mean another trip to the auction house; none while a
  -- recipe is orange. Worked out over a whole run of one recipe (a rank split doesn't double them).
  local runVar, runCrafts, runSkew = 0, 0, 0
  for n, st in ipairs(steps) do
    st.spare = 0
    if st.recipe then
      runVar, runCrafts, runSkew = runVar + st.var, runCrafts + st.crafts, runSkew + st.skew
      local nx = steps[n + 1]
      if not (nx and nx.recipe == st.recipe) then
        if runVar > 0 then st.spare = NW.SpareCrafts(runVar, runCrafts, runSkew) end
        runVar, runCrafts, runSkew = 0, 0, 0
      end
    else
      runVar, runCrafts, runSkew = 0, 0, 0
    end
  end
  local byName = byNameOf(key)
  for _, st in ipairs(steps) do
    local r = st.recipe
    if r then
      st.needsRecipe = not (isKnown(key, r) or r.src == "trainer" or r.src == "rank")
      st.crafts = math.ceil(st.crafts - 0.05) + st.fixed
      st.crafts = st.crafts + st.spare
      st.costEach, st.unknown = craftCost(r, sell)
      st.cost = st.costEach * st.crafts
      -- can it still be done? (a draft only picks what can; a locked step says why not)
      local ok, why, once, how = NW.Obtainable(key, r)
      if NW.NO_LEVEL[r.name] then ok, why = false, "Not a leveling recipe" end
      if not ok then st.blocked = why or st.blocked or "Can't be learned" end
      -- what the trainer charges: the recipe (once) and the next rank
      if r.fee and r.src == "trainer" and not paid[r.name] and not isKnown(key, r) then
        paid[r.name] = true
        st.fee = r.fee
      end
      if st.rankUp then st.rankFee = rankFee[st.rankUp.name] end
      st.train = (st.fee or 0) + (st.rankFee or 0)
      st.cost = st.cost + st.train
      -- a recipe you have to buy is paid for once, the first time it's used (nothing for one in your bags)
      if st.needsRecipe and not paid[r.name] then
        paid[r.name] = true
        st.recipeFirst = true
        if ok and once and (how == "vendor" or how == "ah") then st.cost = st.cost + once end
      end
      fees = fees + st.train
      total = total + st.cost
      if st.unknown > 0 then unknownTotal = unknownTotal + 1 end
      st.mats = {}
      for _, re in ipairs(r.reagents) do st.mats[#st.mats + 1] = { re[1], re[2] * st.crafts } end
      -- its parts you make yourself: as the kit decided when it was made, or by today's prices
      local mk = {}
      if st.ks and st.ks.mk then
        for id, name in pairs(st.ks.mk) do
          local pr = byName[name]
          if pr and (isKnown(key, pr) or NW.Obtainable(key, pr)) then
            mk[id] = pr
          elseif not NW.BuyPrice(id) then
            -- the part was to be made, its recipe can't be had any more and nobody sells it
            st.blocked = st.blocked or ("Can't make %s"):format(pr and pr.name or name)
          end
        end
      end
      st.make = mk
      if st.blocked then blocked = blocked + 1 end
    end
    st.ks = nil
  end
  -- a what-if follows no kit: its parts are decided now, for all its steps together
  if not kit then
    local runs = {}
    for n, st in ipairs(steps) do runs[n] = { st.from, st.to, st.recipe } end
    local parts = decideParts(key, runs)
    for n, st in ipairs(steps) do if st.recipe then st.make = parts[n] end end
  end
  -- a blocked step of a locked plan comes with what would take its place
  if kit then
    for _, st in ipairs(steps) do
      if st.blocked and st.recipe then st.proposal = proposeFor(key, kit, st.from, st.to, st.recipe.name) end
    end
  end
  local plan = { steps = steps, total = total, fees = fees, unknown = unknownTotal, gaps = gaps, from = from, to = to, kit = kit,
    state = kit and kit.state or nil, blocked = blocked, guide = kit and kit.mode == "guide" or nil }
  NW.PlanCosts(key, plan) -- plan.spend, plan.costs and each step's spend: the one total every page shows
  return plan
end

-- the kit, from skill `from` to `to`
materialize = function(key, kit, from, to)
  local byName = byNameOf(key)
  local at = {}
  for sk = from, to - 1 do at[sk] = false end
  for _, ks in ipairs(kit.steps) do
    local r = byName[ks[3]]
    if r then
      local e = { r = r, ks = ks }
      for sk = math.max(from, ks[1]), math.min(to, ks[2]) - 1 do at[sk] = e end
    end
  end
  local plan = stepsFrom(key, from, to, at, kit)
  -- the step you're on shows where the plan starts it, not your skill
  local st = plan.steps[1]
  if st and st.recipe then
    local s0 = st.from
    local again = true
    while again do
      again = false
      for _, ks in ipairs(kit.steps) do
        if ks[3] == st.recipe.name and ks[1] < s0 and ks[2] >= s0 then s0 = ks[1]; again = true end
      end
    end
    if s0 < st.from then st.shownFrom = s0 end
  end
  return plan
end

-- Build the plan from skill `from` to `to`: { steps, total, spend, costs, unknown, gaps, from, to,
-- kit, state ("draft" | "locked"; nil for a what-if), blocked (how many steps are) }.
-- Each step: from, to, recipe, crafts (spare included), spare, mats, needsRecipe, fee, rankUp,
-- rankFee, make = { [part] = recipe } (parts to make first), keep = { n, for } (set with the
-- costs), spend, and for a locked step that can't be done: blocked = why, proposal = { { from,
-- to, name, recipe } }.
function NW.BuildPlan(key, from, to)
  local s = NW.db.settings
  local recipes = NW.RECIPES[key] or {}
  useCraftTable(key)
  if NW.kitHold or #recipes == 0 then
    -- a what-if (or the Fishing + Cooking plan): picked fresh, follows no kit and leaves none
    local sell = key ~= "cooking" and s.planSellBack or false
    local cacheKey = ("%s:%d:%d:%s%s:%s:%s"):format(key, from, to, s.planRecipeItems and "r" or "", sell == "de" and "d" or sell and "s" or "",
      s.planStrategy or "", key == "cooking" and NW.CookAllow and NW.CookAllowKey() or "") .. ":" .. (NW.FavorKey and NW.FavorKey() or "") .. (s.planFavor and "f" or "")
    if planCache[cacheKey] then return planCache[cacheKey] end
    local pick = pickPoints(key, from, to)
    local at = {}
    for sk = from, to - 1 do at[sk] = pick[sk] and { r = recipes[pick[sk].i] } or false end
    local plan = stepsFrom(key, from, to, at, nil)
    planCache[cacheKey] = plan
    return plan
  end
  local kit = currentKit(key)
  local cacheKey = key .. ":" .. from .. ":" .. to .. ":kit" .. kit.made .. kit.state
  local plan = planCache[cacheKey]
  if not plan then
    plan = materialize(key, kit, from, to)
    planCache[cacheKey] = plan
  end
  return plan
end

-- Does what a step makes stay with you for later steps? (Resell and Disenchant sell it; Cooking
-- has no resale choice on its page, so it always keeps)
local function keepsProducts(key) return key == "cooking" or not NW.db.settings.planSellBack end

-- One walk over a plan in the order you craft it: the shopping list, the make-first rows, Keep
-- and each step's share of the cost all come from here, so they can't disagree.
--   A step's reagent comes, in this order, from: what earlier steps are sure to leave (one craft
--   per skill point: spare and unlucky crafts aren't counted on; in a guide plan every craft of
--   the guide's own count, and the route's parts are kept whatever "Crafted items" says), your bags and bank ("Use what's
--   in my bags"), a part the plan has you make first (st.make: that part's own parts the same
--   way, one level further and no deeper), and the rest is bought.
-- Returns { need = { [id] = pieces to have in all }, steps = { [n] = { mats, tools, quest: { [id] = pieces
-- bought for step n } } }, prep = { [step] = { { recipe, crafts } } }, quest = { [id] = rank name } }
local function walkOnce(key, plan, useBags, surplus)
  local keep = keepsProducts(key) or plan.guide or false
  local stock, made, need, forQuest = {}, {}, {}, {}
  local W = { need = need, steps = {}, prep = {}, quest = forQuest, useBags = useBags }
  local toolsAt = {}
  for _, t in ipairs(NW.PlanTools(key, plan)) do
    toolsAt[t.step] = toolsAt[t.step] or {}
    table.insert(toolsAt[t.step], t)
  end
  local function owned(id)
    if not useBags then return 0 end
    if stock[id] == nil then stock[id] = NW.ItemCount(id) or 0 end
    return stock[id]
  end
  for n, st in ipairs(plan.steps) do
    local a = { mats = {}, tools = {}, quest = {} }
    W.steps[n] = a
    st.keep = nil
    local prep = {}
    local make = st.make or {}
    local function want(id, cnt, depth, into)
      -- what earlier steps left, oldest first; each remembers how much of its output is spoken for
      local q = keep and made[id]
      while q and q[1] and cnt > 0 do
        local e = q[1]
        local use = math.min(e.n, cnt)
        e.n, cnt = e.n - use, cnt - use
        if e.step then
          e.step.keep = e.step.keep or { 0, st.recipe and st.recipe.name or "" }
          e.step.keep[1] = e.step.keep[1] + use
        end
        if e.n <= 0 then table.remove(q, 1) end
      end
      if cnt <= 0 then return end
      local have = owned(id)
      local r = depth < 5 and make[id] or nil
      if r then
        -- one already in your bags, when it isn't needed where the plan buys that item outright
        local use = surplus and math.min(surplus[id] or 0, have, cnt) or 0
        if use > 0 then
          surplus[id], stock[id], need[id], cnt = surplus[id] - use, have - use, (need[id] or 0) + use, cnt - use
          if cnt <= 0 then return end
        end
        local crafts = math.ceil(cnt / (r.yield or 1))
        for _, re in ipairs(r.reagents) do want(re[1], re[2] * crafts, depth + 1, into) end -- (powder before dynamite)
        prep[#prep + 1] = { recipe = r, crafts = crafts }
        local left = crafts * (r.yield or 1) - cnt
        if left > 0 then made[id] = made[id] or {}; table.insert(made[id], { n = left }) end
      else
        need[id] = (need[id] or 0) + cnt
        local use = math.min(have, cnt)
        if use > 0 then stock[id] = have - use end
        if cnt > use then into[id] = (into[id] or 0) + (cnt - use) end
      end
    end
    local r = st.recipe
    if r and st.crafts then
      for _, m in ipairs(st.mats or {}) do want(m[1], m[2], 0, a.mats) end
      if #prep > 0 then W.prep[st] = prep end
      if r.item and not st.blocked then
        made[r.item] = made[r.item] or {}
        table.insert(made[r.item], { n = (plan.guide and st.sure or (st.to - st.from)) * (r.yield or 1), step = st })
      end
    end
    -- a tool: made from its materials when the plan has you make it (Runed Copper Rod), else bought
    for _, t in ipairs(toolsAt[st] or {}) do
      if not t.have then
        if t.recipe then for _, re in ipairs(t.recipe.reagents) do want(re[1], re[2], 0, a.tools) end
        else want(t.item, 1, 2, a.tools) end
      end
    end
    -- what the next rank's quest asks for
    if st.rankUp then
      local _, _, _, _, _, needs = NW.RankWhere(key, st.rankUp.name)
      for _, it in ipairs(needs or {}) do
        want(it[1], it[2], 2, a.quest)
        forQuest[it[1]] = st.rankUp.name
      end
    end
  end
  return W
end
local function walkPlan(key, plan)
  local useBags = NW.db.settings.planUseBags and true or false
  if not useBags then return walkOnce(key, plan, false, nil) end
  -- An item can be bought for one step and made for another (Medium Leather: bought to make
  -- Heavy, made from Light elsewhere). What you own goes to the bought uses first; only what is
  -- left over stands in for parts you'd make. So buying the list never makes it ask for more.
  local first = walkOnce(key, plan, true, nil)
  local surplus, any = {}, false
  for _, st in ipairs(plan.steps) do
    for id in pairs(st.make or {}) do
      if surplus[id] == nil then
        surplus[id] = math.max(0, (NW.ItemCount(id) or 0) - (first.need[id] or 0))
        if surplus[id] > 0 then any = true end
      end
    end
  end
  if not any then return first end
  return walkOnce(key, plan, true, surplus)
end

-- What to make before each step: its own-profession parts (Handful of Copper
-- Bolts for Rough Copper Bombs) that the plan makes rather than buys, less
-- what's in your bags and what earlier steps made. [step] = { { recipe, crafts } }
function NW.PlanPrep(key, plan)
  return walkPlan(key, plan).prep
end

-- Tools a profession's recipes need, from the skill they're first needed:
-- { item, skill, recipe that makes it here (nil: bought) }
NW.TOOLS = {
  blacksmithing = { { 5956, 1 } },
  engineering = { { 5956, 1 }, { 6219, 30, "Arclight Spanner" }, { 10498, 175, "Gyromatic Micro-Adjustor" } },
  enchanting = { { 6218, 1, "Runed Copper Rod" }, { 6339, 130, "Runed Silver Rod" }, { 11130, 175, "Runed Golden Rod" }, { 11145, 220, "Runed Truesilver Rod" } },
}
-- What's there for each step's reagents, in the order you craft: seq is a
-- list of { r = recipe, n = crafts, to = skill it ends at, keep = its product
-- counts for later steps, into = table to write into }. Each into gets
-- stockOwned (yours, from bags and bank, less what earlier steps use) and
-- stockMade (made by earlier steps and not used yet) per reagent id. Steps
-- already done (rank >= to) use nothing. What a step needs comes out of
-- yours first, then what was made.
function NW.StepStock(seq, rank)
  local owned, made = {}, {}
  for _, e in ipairs(seq) do
    local r, n = e.r, e.n or 0
    if rank and e.to and rank >= e.to then
      e.into.stockOwned, e.into.stockMade = nil, nil
    else
      local o, m = {}, {}
      for _, re in ipairs(r.reagents) do
        local id = re[1]
        if owned[id] == nil then owned[id] = NW.ItemCount(id) or 0 end
        o[id], m[id] = owned[id], made[id] or 0
        local use = re[2] * n
        local fromOwned = math.min(owned[id], use)
        owned[id] = owned[id] - fromOwned
        made[id] = math.max(0, (made[id] or 0) - (use - fromOwned))
      end
      if r.item and e.keep then made[r.item] = (made[r.item] or 0) + n * (r.yield or 1) end
      e.into.stockOwned, e.into.stockMade = o, m
    end
  end
end

-- The tools the plan reaches: { item, recipe, step, have } where step is the first step
-- that needs it and have says one is already in your bags or bank
-- Enchanting's rods go in a line: a later rod in your bags does a lower rod's job, so a Runed
-- Silver Rod covers recipes that ask for the copper one (Wowhead's WoW Forever Enchanting guide
-- uses each rod only until the next replaces it, 2026-11-03; not a confirmed client rule).
NW.TOOL_CHAIN = { enchanting = true }
function NW.PlanTools(key, plan)
  local out = {}
  local list = NW.TOOLS[key] or {}
  local function owned(i)
    if (NW.ItemCount(list[i][1]) or 0) > 0 then return true end
    if NW.TOOL_CHAIN[key] then
      for j = i + 1, #list do if (NW.ItemCount(list[j][1]) or 0) > 0 then return true end end
    end
    return false
  end
  -- a guide plan makes some tools as steps of its own (Arclight Spanner, the rods): not bought or made twice
  local stepMakes = {}
  if plan.guide then
    for _, st in ipairs(plan.steps) do
      if st.recipe and st.recipe.item and not st.blocked then stepMakes[st.recipe.item] = true end
    end
  end
  for ti, t in ipairs(list) do
    if plan.to > t[2] and not stepMakes[t[1]] then
      local at
      for _, st in ipairs(plan.steps) do
        if st.recipe and st.to > t[2] then at = st break end
      end
      if at then
        local r
        if t[3] then for _, rr in ipairs(NW.RECIPES[key] or {}) do if rr.name == t[3] then r = rr break end end end
        out[#out + 1] = { item = t[1], recipe = r, step = at, have = owned(ti) }
      end
    end
  end
  return out
end

-- Everything to buy for a plan. Parts the plan has you make are broken down into what they're
-- made from. Counts what's in your bags. Also fills in plan.costs, plan.spend and each step's
-- spend (NW.PlanCosts), so the list and every total come from the same walk.
function NW.ShoppingList(key, plan)
  local W = walkPlan(key, plan)
  local useBags = W.useBags
  local list, total, unit, estimates = {}, 0, {}, {}
  for id, n in pairs(W.need) do
    local have = useBags and NW.ItemCount(id) or 0
    local buy = math.max(0, n - have)
    local price, src = NW.MaterialPrice(id)
    if src == "est" then estimates[id] = true end
    local cost = price and price * buy or nil
    if cost then total = total + cost end
    local e = { id = id, need = n, have = have, buy = buy, price = price, src = src, cost = cost, quest = W.quest[id] }
    -- priced from the listings you just searched, when there are any
    if src == "ah" and buy > 0 then
      local fill, got, complete, seen = NW.FillCost(id, buy)
      if fill and got > 0 then
        e.live = { cost = fill, got = got, complete = complete, seen = seen }
        local rest = (buy - got) * (price or 0)
        if cost then total = total - cost end
        e.cost = fill + rest
        total = total + e.cost
      end
    end
    if src == "ah" then
      local ps = NW.PriceStats(id)
      if ps then
        e.stats = ps
        -- more than the auction house usually holds: the price won't last
        if ps.listed and buy > ps.listed then e.scarce = true end
        -- the listings themselves say whether there's enough
        if e.live then e.scarce = e.live.complete and e.live.got < buy or false end
      end
    end
    if buy > 0 and e.cost then unit[id] = e.cost / buy end
    list[#list + 1] = e
  end
  table.sort(list, function(a, b)
    if (a.cost or -1) ~= (b.cost or -1) then return (a.cost or -1) > (b.cost or -1) end
    return a.id < b.id
  end)
  -- the costs: each step pays for what is bought for it, its recipe and its training, once
  local c = { materials = 0, tools = 0, questItems = 0, recipes = 0, trainerFees = 0, rankFees = 0, unpricedRecipes = 0, recipeList = {} }
  local function sum(t, st)
    local v = 0
    for id, n in pairs(t) do
      if n > 0 then
        if not unit[id] then st.unpricedPurchase = true
        elseif estimates[id] then st.estimatedPurchase = true end
        v = v + n * (unit[id] or 0)
      end
    end
    return v
  end
  -- recipes of parts made first and of tools are learned or bought once too: on the list with the
  -- step they're first made for (a recipe a step itself uses is counted on that step instead)
  local named, toolsAt = {}, {}
  for _, st in ipairs(plan.steps) do
    local r = st.recipe
    if r and ((st.needsRecipe and st.recipeFirst) or st.fee) then named[r.name] = true end
  end
  for _, t in ipairs(NW.PlanTools(key, plan)) do
    if t.recipe and not t.have then toolsAt[t.step] = toolsAt[t.step] or {}; table.insert(toolsAt[t.step], t.recipe) end
  end
  local function partRecipe(r, st)
    if not r or named[r.name] then return end
    local ok, why, cost, how = NW.Obtainable(key, r)
    if ok and (how == "known" or how == "rank") then return end
    named[r.name] = true
    local e = { recipe = r, step = st, item = r.recipeItem, how = how, owned = how == "owned", part = true, blocked = not ok and why or nil }
    if ok and how == "trainer" then
      e.item, e.fee = nil, cost or r.fee or 0
      st.partFee = (st.partFee or 0) + e.fee
      c.trainerFees = c.trainerFees + e.fee
    elseif ok and how ~= "owned" then
      if cost then
        e.cost = cost
        st.partRecipeCost = (st.partRecipeCost or 0) + cost
        c.recipes = c.recipes + cost
      else
        st.unpricedPurchase = true; c.unpricedRecipes = c.unpricedRecipes + 1
      end
    end
    c.recipeList[#c.recipeList + 1] = e
  end
  for n, st in ipairs(plan.steps) do
    local a = W.steps[n]
    st.partFee, st.partRecipeCost = nil, nil
    st.unpricedPurchase, st.estimatedPurchase = nil, nil
    for _, r in ipairs(toolsAt[st] or {}) do partRecipe(r, st) end
    for _, e in ipairs(W.prep[st] or {}) do partRecipe(e.recipe, st) end
    st.matSpend, st.toolSpend, st.questSpend = sum(a.mats, st), sum(a.tools, st), sum(a.quest, st)
    st.bought = a -- { mats, tools, quest: { [itemID] = pieces bought for this step } }
    st.recipeCost, st.recipeHow, st.recipeOwned = nil, nil, nil
    local r = st.recipe
    if r and st.needsRecipe and st.recipeFirst then
      local ok, why, cost, how = NW.Obtainable(key, r)
      st.recipeHow, st.recipeOwned = how, how == "owned" or nil
      if ok and how ~= "known" and how ~= "owned" then
        if cost then st.recipeCost = cost else st.unpricedPurchase = true; c.unpricedRecipes = c.unpricedRecipes + 1 end
      end
      c.recipeList[#c.recipeList + 1] = { recipe = r, step = st, item = r.recipeItem, cost = st.recipeCost, how = how, owned = how == "owned",
        blocked = not ok and why or nil }
    elseif r and st.fee then
      c.recipeList[#c.recipeList + 1] = { recipe = r, step = st, fee = st.fee, how = "trainer" }
    end
    c.materials, c.tools, c.questItems = c.materials + st.matSpend, c.tools + st.toolSpend, c.questItems + st.questSpend
    c.recipes, c.trainerFees, c.rankFees = c.recipes + (st.recipeCost or 0), c.trainerFees + (st.fee or 0), c.rankFees + (st.rankFee or 0)
    st.spend = st.matSpend + st.toolSpend + st.questSpend + (st.recipeCost or 0) + (st.fee or 0) + (st.rankFee or 0)
      + (st.partFee or 0) + (st.partRecipeCost or 0)
  end
  c.total = c.materials + c.tools + c.questItems + c.recipes + c.trainerFees + c.rankFees
  -- the list's two trips: what vendors sell, and the rest (the auction house)
  c.vendor, c.unpricedMaterials, c.estimatedMaterials = 0, 0, 0
  for _, e in ipairs(list) do
    if e.src == "vendor" and e.cost then
      c.vendor = c.vendor + e.cost
    elseif e.buy > 0 then
      if not e.cost then c.unpricedMaterials = c.unpricedMaterials + 1
      elseif e.src == "est" then c.estimatedMaterials = c.estimatedMaterials + 1 end
    end
  end
  c.auction = math.max(0, c.materials + c.tools + c.questItems - c.vendor)
  c.list, c.listTotal = list, total
  plan.costs, plan.spend = c, c.total
  return list, total
end

-- What the plan still costs you, every part of it once: { materials, tools, questItems, recipes,
-- trainerFees, rankFees, total, vendor + auction (= materials + tools + questItems: what vendors
-- sell, at the vendor's price, and the rest), recipeList = { { recipe, step, item, cost, how, owned, fee, blocked, part } },
-- (part: the recipe of a part made first or a tool, paid on the step it's first made for)
-- list, listTotal (the shopping list and its own total: materials + tools + questItems) }.
-- Bags count when "Use what's in my bags" is on. The same numbers are on the plan (plan.costs,
-- plan.spend) and on its steps (step.spend = matSpend + toolSpend + questSpend + recipeCost + fee + rankFee
-- + partFee + partRecipeCost).
function NW.PlanCosts(key, plan)
  NW.ShoppingList(key, plan)
  return plan.costs
end

-- Money text: 12g 34s 56c, shortened for big numbers
function NW.Money(c, short)
  if not c then return "?" end
  c = math.floor(c + 0.5)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  -- the game's own coins, sized to the text
  local G, S, Cc = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:1:0|t", "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:1:0|t",
    "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:1:0|t"
  if g > 0 then
    -- "mid": short, but keeps the silver while it still matters
    if short == "mid" and g < 10 and s > 0 then return ("%d%s %d%s"):format(g, G, s, S) end
    -- "gs": gold and silver, for totals that should stay precise in little room
    if short == "gs" and g < 1000 and s > 0 then return ("%d%s %d%s"):format(g, G, s, S) end
    if short or g >= 100 then return ("%d%s"):format(g, G) end
    return ("%d%s %d%s"):format(g, G, s, S)
  end
  if s > 0 then return short and ("%d%s"):format(s, S) or ("%d%s %d%s"):format(s, S, cp, Cc) end
  return ("%d%s"):format(cp, Cc)
end

-- Things the plan can't know: tools, rank books, left-out recipes
-- (disenchanting skill-ups and the Philosopher's Stone: Wowhead's WoW Forever leveling guides, 2026-11-03)
NW.PROF_TIPS = {
  alchemy = "Vials: trade supply vendors. Healing Potions are First Aid in Forever; Alchemy keeps the Discolored ones. Keep a Philosopher's Stone (225) for transmutes.",
  blacksmithing = "Blacksmith Hammer: trade supply vendors. Weaponsmith and Armorsmith recipes are left out. From about 260 only bought plans give skill-ups: turn on \"Include purchasable recipes\" under Options.",
  enchanting = "Disenchanting gives skill-ups too, less often past 20 and none past 60. Make rods as you go: Runed Copper, Silver (130), Golden (175), Truesilver (220). Artisan: Annora, Uldaman.",
  engineering = "Make an Arclight Spanner and buy a Blacksmith Hammer first. Gnomish, Goblin and firework recipes are left out.",
  leatherworking = "Salt: trade supply vendors. Refined Deeprock Salt is a Salt Shaker cooldown. Dragonscale, Elemental and Tribal recipes are left out. From about 250 most skill-ups come from bought patterns.",
  tailoring = "Thread and dyes: trade supply vendors. Mooncloth is on a cooldown, so the plan skips it. From about 250, bought patterns are much cheaper.",
  cooking = "Expert: the Expert Cookbook, at 125. Most good recipes are sold by vendors: turn on \"Include purchasable recipes\" under Options.",
  firstaid = "Expert: a book, at 125. Heavy Silk and Mageweave Bandages need manuals. Artisan: the Triage quest.",
}

------------------------------------------------------------------------
-- Crafting from Nodewalker. The profession has to be open (the game shows
-- its own window for that), and every batch takes a click of yours.
------------------------------------------------------------------------
local function bagCount(id)
  -- what the game itself counts for a craft: it takes reagents from the bank too, not only
  -- your bags (Blizzard_ProfessionsRecipeSchematicForm uses this same call)
  if ItemUtil and ItemUtil.GetCraftingReagentCount then
    local ok, n = pcall(ItemUtil.GetCraftingReagentCount, id)
    if ok and type(n) == "number" then return n end
  end
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
  if GetItemCount then return GetItemCount(id) or 0 end
  return 0
end

-- The game's ID for a recipe you know, from the last look at the profession
local liveMiss = {} -- [name] = when the open profession was last asked and didn't have it
local function knownRecipe(key, r)
  local scan = NW.charDB and NW.charDB.recipeScan[key]
  local e = scan and scan[r.name]
  if e and e.learned and e.id then return e end
  -- The last scan doesn't have it as learned (a recipe learned a moment ago, a scan cut short):
  -- ask the open profession itself, so Create never sits at 0 for a recipe you know.
  local T = C_TradeSkillUI
  if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo and NW.OpenTradeKey and NW.OpenTradeKey() == key) then return nil end
  local now = GetTime()
  if liveMiss[r.name] and now - liveMiss[r.name] < 3 then return nil end
  local ok, ids = pcall(T.GetAllRecipeIDs)
  for _, id in ipairs(ok and ids or {}) do
    local ok2, info = pcall(T.GetRecipeInfo, id)
    if ok2 and info and info.learned and info.name and NW.CanonRecipeName(key, info.name) == r.name then
      local found = { id = id, icon = info.icon, learned = true, diff = info.relativeDifficulty }
      if scan then scan[r.name] = found end
      return found
    end
  end
  liveMiss[r.name] = now
end

-- How many you could make right now from your bags; nil if you can't craft
-- it from here (not known, or the profession was never opened)
function NW.CanCraft(key, r)
  if not (r and r.reagents and NW.ProfSkill(key)) then return nil end
  local e = knownRecipe(key, r)
  if not e then return nil end
  -- the open profession's own answer first: it is what the game's Create goes by
  local T = C_TradeSkillUI
  if T and T.GetRecipeInfo and NW.OpenTradeKey and NW.OpenTradeKey() == key then
    local ok, info = pcall(T.GetRecipeInfo, e.id)
    if ok and info and info.learned == false then return nil end
    if ok and info and type(info.numAvailable) == "number" then return info.numAvailable end
  end
  local n
  for _, re in ipairs(r.reagents) do
    local can = math.floor(bagCount(re[1]) / re[2])
    n = n and math.min(n, can) or can
  end
  return n or 0
end

-- Why one craft can't start: the first reagent your bags are short of, how many your bags hold,
-- how many one craft takes, and how many more sit in the bank (the game crafts from bags only)
function NW.CraftShort(r)
  for _, re in ipairs(r.reagents or {}) do
    local have = bagCount(re[1])
    if have < re[2] then
      local all = NW.ItemCount and NW.ItemCount(re[1]) or have
      return re[1], have, re[2], math.max(0, all - have)
    end
  end
end

-- What your bags are short of for one craft: itemID, how many more
function NW.CraftMissing(r)
  for _, re in ipairs(r.reagents or {}) do
    local have = bagCount(re[1])
    if have < re[2] then return re[1], re[2] - have end
  end
end

-- Is this profession the one the game has open?
local function isOpen(key)
  local T = C_TradeSkillUI
  if not T then return false end
  if T.IsTradeSkillReady then
    local ok, ready = pcall(T.IsTradeSkillReady)
    if not (ok and ready) then return false end
  end
  if T.GetBaseProfessionInfo then
    local ok, info = pcall(T.GetBaseProfessionInfo)
    if ok and info and info.professionID then return info.professionID == SKILL_LINE[key] end
  end
  return NW.currentTradeKey == key
end

local pending
local function castNow(key, e, count)
  local T = C_TradeSkillUI
  if not (T and T.CraftRecipe) then return false, "This client has no craft call for addons" end
  local ok, err = pcall(T.CraftRecipe, e.id, count)
  if not ok then return false, tostring(err) end
  return true
end

-- Craft `count` of a recipe. Returns ok, message. If the profession isn't
-- open yet this click opens it, and the next click crafts.
function NW.Craft(key, r, count)
  if InCombatLockdown and InCombatLockdown() then return false, "Not in combat" end
  local e = knownRecipe(key, r)
  if not e then return false, "Open the profession once first" end
  count = math.max(1, math.floor(count or 1))
  if isOpen(key) then
    local ok, err = castNow(key, e, count)
    if ok and NW.PlanActed then NW.PlanActed(key, "crafted") end
    return ok, ok and ("Crafting %d %s"):format(count, r.name) or err
  end
  local T = C_TradeSkillUI
  if not (T and T.OpenTradeSkill and SKILL_LINE[key]) then return false, "Open the profession window, then click Craft" end
  pending = { key = key, e = e, count = count, name = r.name, at = GetTime() }
  local ok, err = pcall(T.OpenTradeSkill, SKILL_LINE[key])
  if not ok then pending = nil return false, tostring(err) end
  return true, "Opening the profession…"
end

-- The profession is open now. The game only lets a craft start from your
-- own click, so the one that was waiting is asked for again.
local function finishPending()
  local p = pending
  if not p or GetTime() - p.at > 5 then pending = nil return end
  if not isOpen(p.key) then return end
  pending = nil
  local prof = NW.PROF_BY_KEY and NW.PROF_BY_KEY[p.key]
  if NW.CraftStatus then NW.CraftStatus(("%s is ready. Click Craft again."):format(prof and prof.name or "The profession")) end
end
NW.On("TRADE_SKILL_SHOW", function() C_Timer.After(0.2, finishPending) end)
NW.On("TRADE_SKILL_LIST_UPDATE", function() C_Timer.After(0.1, finishPending) end)

------------------------------------------------------------------------
-- Live listings. When Auctionator searches the auction house, the listings
-- it gets back (cheapest first) are kept here for a few minutes, so a big
-- purchase can be priced by what it really takes to fill, not by the single
-- lowest listing.
------------------------------------------------------------------------
local depth = {} -- [itemID] = { query, at, complete, pages = { [page] = { {unit, count}, ... } } }
local DEPTH_AGE = 600

local function onScanPage(results, gotAll)
  if type(results) ~= "table" then return end
  local me = UnitName and UnitName("player")
  local now = GetTime()
  local touched = {}
  for _, entry in ipairs(results) do
    local info = entry.info
    local id, count, buyout, owner = info and info[17], info and info[3], info and info[10], info and info[14]
    if type(id) == "number" and count and count > 0 and buyout and buyout > 0 and owner ~= me then
      local d = depth[id]
      if not d or d.query ~= entry.query then
        d = { query = entry.query, pages = {} }
        depth[id] = d
      end
      d.at = now
      local page = entry.page or 0
      if not touched[id] or touched[id] ~= page then
        d.pages[page] = {} -- this page again: replace, never add twice
        touched[id] = page
      end
      local rows = d.pages[page]
      rows[#rows + 1] = { buyout / count, count }
    end
  end
  if gotAll then
    local q = results[1] and results[1].query
    for _, d in pairs(depth) do if d.query == q then d.complete = true end end
  end
  -- searching the auction house for something on a draft's shopping list is shopping for it
  -- (what you buy there reaches your bags only through the mailbox, maybe after the next scan)
  if NW.PlanShopped and next(touched) then NW.PlanShopped(touched) end
  if NW.OnLiveListings then NW.OnLiveListings() end
end

NW.LiveListings = onScanPage

table.insert(NW.OnLoad, function()
  local bus = Auctionator and Auctionator.EventBus
  local ev = Auctionator and Auctionator.AH and Auctionator.AH.Events and Auctionator.AH.Events.ScanResultsUpdate
  if not (bus and bus.Register and ev) then return end
  pcall(bus.Register, bus, {
    ReceiveEvent = function(_, _, results, gotAll) pcall(onScanPage, results, gotAll) end,
  }, { ev })
end)

-- What it costs to buy `qty` of an item from the listings last seen:
-- cost (copper, for the part that can be filled), how many that covers, and
-- whether every listing was seen. nil with no recent listings.
function NW.FillCost(id, qty)
  local d = depth[id]
  if not d or GetTime() - d.at > DEPTH_AGE then return nil end
  local rows = {}
  for _, page in pairs(d.pages) do
    for _, r in ipairs(page) do rows[#rows + 1] = r end
  end
  if #rows == 0 then return nil end
  table.sort(rows, function(a, b) return a[1] < b[1] end)
  local cost, got, seen = 0, 0, 0
  for _, r in ipairs(rows) do
    seen = seen + r[2]
    if got < qty then
      -- stacks sell whole, but what you pay per piece is what matters here
      local take = math.min(r[2], qty - got)
      cost = cost + r[1] * take
      got = got + take
    end
  end
  return cost, got, d.complete or false, seen
end

-- colours the profession window showed before (see noteColor above)
table.insert(NW.OnLoad, function() if NW.ApplyColors then NW.ApplyColors() end end)

-- /nw perf times every plan (a cached one is near 0 ms)
do
  local raw = NW.BuildPlan
  NW.BuildPlan = function(...)
    local t0 = NW.PerfStart()
    local plan = raw(...)
    NW.PerfStop("Plan", t0)
    return plan
  end
end
