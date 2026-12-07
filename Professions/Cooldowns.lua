-- Nodewalker: profession cooldowns (transmutes, Mooncloth, Salt Shaker) on every character
local ADDON, NW = ...

------------------------------------------------------------------------
-- What's tracked: any recipe the game reports a cooldown for, plus the
-- ones known to have one (so a ready one shows before it's ever been used).
-- Times come from the client: the profession window's recipe cooldown, the
-- spell's cooldown, the Salt Shaker's item cooldown. Nothing is assumed.
--
-- NodewalkerDB.profCD["Name-Realm"] = { class = "MAGE", cds = {
--   [id] = { n = name, k = profession key, r = ready at (time(); 0 = ready), i = icon, told = true } } }
-- id: the recipe's spell ID, or "i<item>" for an item (Salt Shaker)
------------------------------------------------------------------------
local CD = {}
NW.ProfCD = CD

local SALT_SHAKER = 15846
local function isCDName(name) return name:find("^Transmute") ~= nil or name == "Mooncloth" end
-- rows group what shares a name: every transmute is one "Transmute" row
local function groupOf(name) return name:find("^Transmute") and "Transmute" or name end
CD.GroupOf = groupOf

local function charKey() return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?") end
CD.CharKey = charKey
local function mine()
  local db = NW.db
  if not db then return nil end
  db.profCD = db.profCD or {}
  local ck = charKey()
  local c = db.profCD[ck]
  if not c then c = { cds = {} } db.profCD[ck] = c end
  c.class = select(2, UnitClass("player")) or c.class
  return c
end

local listeners = {}
function CD.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed() for _, fn in ipairs(listeners) do pcall(fn) end end

-- remaining seconds -> ready at, on the wall clock (saved across sessions)
local function setReady(c, id, name, key, icon, remaining)
  local e = c.cds[id]
  if not e then e = {} c.cds[id] = e end
  e.n, e.k = name, key
  e.i = icon or e.i
  local r = (remaining and remaining > 1) and math.floor(time() + remaining + 0.5) or 0
  -- a fresh cooldown: tell again when it's done
  if r > 0 and math.abs(r - (e.r or 0)) > 60 then e.told = nil end
  if r > 0 or (e.r or 0) <= time() then e.r = r end
  return e
end

-- A spell's cooldown from the client: remaining seconds, or nil when it says nothing
local function spellRemaining(id)
  local start, dur
  if C_Spell and C_Spell.GetSpellCooldown then
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    if ok and type(info) == "table" then start, dur = info.startTime, info.duration end
  end
  if start == nil and GetSpellCooldown then
    local ok, s, d = pcall(GetSpellCooldown, id)
    if ok then start, dur = s, d end
  end
  if type(start) ~= "number" or type(dur) ~= "number" or dur <= 2 or start <= 0 then return nil end
  return start + dur - GetTime()
end

local function itemRemaining(id)
  local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
  if not fn then return nil end
  local ok, start, dur = pcall(fn, id)
  if not ok or type(start) ~= "number" or type(dur) ~= "number" or dur <= 2 or start <= 0 then return nil end
  return start + dur - GetTime()
end

-- The profession window is open: every recipe you know that has a cooldown
local function fromScan()
  if not (NW.db and NW.charDB) then return end
  local key = NW.currentTradeKey
  local T = C_TradeSkillUI
  local scan = key and NW.charDB.recipeScan and NW.charDB.recipeScan[key]
  if not scan then return end
  local c = mine()
  if not c then return end
  local any = false
  for name, e in pairs(scan) do
    if e.learned and e.id then
      local remaining
      if T and T.GetRecipeCooldown then
        local ok, cd = pcall(T.GetRecipeCooldown, e.id)
        if ok and type(cd) == "number" then remaining = cd end
      end
      remaining = remaining or spellRemaining(e.id)
      if (remaining and remaining > 1) or isCDName(name) or c.cds[e.id] then
        setReady(c, e.id, name, key, e.icon, remaining)
        any = true
      end
    end
  end
  -- a recipe you no longer know (unlearned the profession): dropped
  for id, e in pairs(c.cds) do
    if e.k == key and type(id) == "number" then
      local s = scan[e.n]
      if not (s and s.learned) then c.cds[id] = nil any = true end
    end
  end
  if any then changed() end
end

-- Outside the profession window: the spell and item cooldowns the client keeps
local function fromSpells()
  local c = NW.db and mine()
  if not c then return end
  local any = false
  for id, e in pairs(c.cds) do
    if type(id) == "number" then
      local remaining = spellRemaining(id)
      if remaining then setReady(c, id, e.n, e.k, e.i, remaining) any = true end
    end
  end
  -- Salt Shaker: while you carry it
  local have = NW.ItemCount and NW.ItemCount(SALT_SHAKER) or 0
  local id = "i" .. SALT_SHAKER
  if have > 0 then
    local remaining = itemRemaining(SALT_SHAKER)
    local icon = NW.ItemIcon and NW.ItemIcon(SALT_SHAKER)
    setReady(c, id, NW.ItemName and NW.ItemName(SALT_SHAKER) or "Salt Shaker", "leatherworking", icon, remaining)
    any = true
  end
  if any then changed() end
end

-- Every tracked cooldown on every character: { { ck, name (short), class, id, e }, ... }
function CD.All()
  local out = {}
  for ck, c in pairs(NW.db and NW.db.profCD or {}) do
    for id, e in pairs(c.cds or {}) do
      out[#out + 1] = { ck = ck, who = ck:match("^(.-)%-") or ck, class = c.class, id = id, e = e }
    end
  end
  return out
end
-- seconds left (0 when ready)
function CD.Left(e) return math.max(0, (e.r or 0) - time()) end
function CD.Text(sec)
  if sec <= 0 then return "Ready" end
  local d, h, m = math.floor(sec / 86400), math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60)
  if d > 0 then return ("%dd %dh"):format(d, h) end
  if h > 0 then return ("%dh %dm"):format(h, m) end
  return ("%dm"):format(math.max(1, m))
end
-- Rows: one per character and group (transmutes together), ready first, then soonest
function CD.Rows()
  local by, rows = {}, {}
  for _, x in ipairs(CD.All()) do
    local g = groupOf(x.e.n or "?")
    local k = x.ck .. "\0" .. g
    local row = by[k]
    if not row then
      row = { ck = x.ck, who = x.who, class = x.class, name = g, key = x.e.k, icon = x.e.i, list = {}, left = math.huge }
      by[k] = row
      rows[#rows + 1] = row
    end
    row.list[#row.list + 1] = x
    -- a group is ready when its first one is (transmutes: the soonest)
    local left = CD.Left(x.e)
    if left < row.left then row.left, row.icon = left, x.e.i or row.icon end
  end
  local me = charKey()
  table.sort(rows, function(a, b)
    if (a.left == 0) ~= (b.left == 0) then return a.left == 0 end
    if a.left ~= b.left then return a.left < b.left end
    if (a.ck == me) ~= (b.ck == me) then return a.ck == me end
    if a.who ~= b.who then return a.who < b.who end
    return a.name < b.name
  end)
  return rows
end

-- Ready alerts: once per cooldown, for every character (Settings › General)
local function announce()
  if not (NW.db and NW.db.settings and NW.db.settings.profCDAlert ~= false) then return end
  local by = {}
  for _, x in ipairs(CD.All()) do
    local e = x.e
    if (e.r or 0) > 0 and e.r <= time() and not e.told then
      e.told = true
      local g = groupOf(e.n or "?")
      local k = x.who .. "\0" .. g
      if not by[k] then by[k] = true NW.Print(("%s ready on %s."):format(g, x.who)) end
    end
  end
end

CD.Announce = announce

-- a craft that just used a cooldown: read it once the client has it
local function afterCast(unit, _, spellID)
  if unit ~= "player" or not spellID then return end
  local c = NW.db and mine()
  if not (c and c.cds[spellID]) then
    -- a recipe with a cooldown we haven't seen yet: the profession window knows it
    if C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillReady then C_Timer.After(1, fromScan) end
    return
  end
  C_Timer.After(1, function() fromSpells() fromScan() end)
end

NW.On("PLAYER_LOGIN", function()
  C_Timer.After(5, function() fromSpells() announce() changed() end)
  -- ready ones come due while you play: a look every half minute
  if C_Timer.NewTicker then C_Timer.NewTicker(30, function() announce() changed() end) end
end)
NW.On("TRADE_SKILL_SHOW", function() C_Timer.After(1.5, fromScan) end)
NW.On("TRADE_SKILL_LIST_UPDATE", function() C_Timer.After(0.5, fromScan) end)
NW.On("UNIT_SPELLCAST_SUCCEEDED", afterCast)
NW.On("BAG_UPDATE_COOLDOWN", function() C_Timer.After(0.2, fromSpells) end)

-- /nw cd: the list in chat
function CD.Print()
  local rows = CD.Rows()
  if #rows == 0 then NW.Print("No profession cooldowns yet. Open the profession window once on each character.") return end
  for _, r in ipairs(rows) do NW.Print(("%s  %s: %s"):format(r.who, r.name, CD.Text(r.left))) end
end
