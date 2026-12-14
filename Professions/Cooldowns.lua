-- Nodewalker: profession cooldowns (transmutes, Mooncloth, Salt Shaker) on every character
local ADDON, NW = ...

------------------------------------------------------------------------
-- What's tracked: any recipe the game reports a cooldown for, plus the
-- ones known to have one (so a ready one shows before it's ever been used).
-- Times come from the client: the profession window's recipe cooldown, the
-- spell's cooldown, the Salt Shaker's item cooldown. Nothing is assumed.
--
-- NodewalkerDB.profCD["Name-Realm"] = { class = "MAGE", cds = {
--   [id] = { n = name, k = profession key, r = ready at (server time; 0 = never used), d = full duration
--            (from the spell), i = icon, told = true } } }
-- GetSpellCooldown's start time is uptime-based and can wrap by 2^32 ms when the cooldown began
-- before the PC last booted: a reading longer than the cooldown is unwrapped or ignored.
-- id: the recipe's spell ID, or "i<item>" for an item (Salt Shaker)
------------------------------------------------------------------------
local CD = {}
NW.ProfCD = CD

local SALT_SHAKER = 15846
local WRAP = 4294967.296      -- 2^32 ms, in seconds
local MAX_CD = 7 * 86400      -- cap when the full duration isn't known yet
local function now() return (GetServerTime and GetServerTime()) or time() end
CD.Now = now
local tradeOpen = false
local function isCDName(name) return name:find("^Transmute") ~= nil or name == "Mooncloth" end
-- one row per cooldown: each transmute has its own (WoW Forever)
local function groupOf(name) return name end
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
  c.class = (UnitClass and select(2, UnitClass("player"))) or c.class
  return c
end

local listeners = {}
function CD.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed() for _, fn in ipairs(listeners) do pcall(fn) end end

-- remaining seconds -> ready at, in server time (saved across sessions).
-- remaining nil: no reading, nothing changes. A reading longer than the cooldown is ignored.
local function setReady(c, id, name, key, icon, remaining, dur)
  local e = c.cds[id]
  if not e then e = {} c.cds[id] = e end
  e.n, e.k = name, key
  e.i = icon or e.i
  if dur and dur > 2 and dur <= MAX_CD then e.d = dur end
  if remaining == nil then return e end
  if remaining > (e.d or MAX_CD) + 60 then return e end
  local t = now()
  local r = remaining > 1 and math.floor(t + remaining + 0.5) or 0
  -- a fresh cooldown: tell again when it's done
  if r > 0 and math.abs(r - (e.r or 0)) > 60 then e.told = nil end
  -- ready: a used one keeps its time (it stays listed, as Ready); one never used stays 0
  if r > 0 then e.r = r elseif (e.r or 0) > t then e.r = t end
  return e
end

-- start + duration - GetTime(), unwrapped: remaining (0 or more), or nil when it can't be right
local function fromStart(start, dur)
  local rem = start + dur - GetTime()
  if rem > dur then rem = rem - WRAP end
  if rem > dur or rem < -60 then return nil end
  return math.max(0, rem)
end

-- a number addons may read (the client hides some, as secret values, at times)
local function plain(v)
  return type(v) == "number" and not (issecretvalue and issecretvalue(v))
end
-- A spell's cooldown from the client: remaining seconds, or nil when it says nothing
local function spellRemaining(id)
  local start, dur
  if C_Spell and C_Spell.GetSpellCooldown then
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    if ok and type(info) == "table" then start, dur = info.startTime, info.duration end
  end
  if type(start) ~= "number" and GetSpellCooldown then
    local ok, s, d = pcall(GetSpellCooldown, id)
    if ok then start, dur = s, d end
  end
  if not (plain(start) and plain(dur)) or dur <= 2 or start <= 0 then return nil end
  local rem = fromStart(start, dur)
  if rem then return rem, dur end
end

local function itemRemaining(id)
  local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
  if not fn then return nil end
  local ok, start, dur = pcall(fn, id)
  if not ok or not (plain(start) and plain(dur)) or dur <= 2 or start <= 0 then return nil end
  local rem = fromStart(start, dur)
  if rem then return rem, dur end
end

-- The profession window is open: every recipe you know that has a cooldown
local function fromScan()
  if not (NW.db and NW.charDB) then return end
  local key = NW.currentTradeKey
  local T = C_TradeSkillUI
  -- only while the window really shows that profession, loaded: asked about another
  -- profession's recipe (you switched since the scan) the game answers nothing, which
  -- would read as "ready"
  local open = NW.OpenTradeKey and NW.OpenTradeKey()
  if open and open ~= key then return end
  if T and T.IsTradeSkillReady then
    local ok, ready = pcall(T.IsTradeSkillReady)
    if ok and not ready then return end
  end
  local scan = key and NW.charDB.recipeScan and NW.charDB.recipeScan[key]
  if not scan then return end
  local c = mine()
  if not c then return end
  local any = false
  for name, e in pairs(scan) do
    if e.learned and e.id then
      -- the profession window's own reading comes first (nil or 0 there means ready)
      local remaining, dur
      local _, sdur = spellRemaining(e.id)
      if T and T.GetRecipeCooldown then
        local ok, cd = pcall(T.GetRecipeCooldown, e.id)
        if ok then
          if plain(cd) then remaining = cd elseif cd == nil then remaining = 0 end
        end
      end
      if remaining == nil then remaining = spellRemaining(e.id) end
      dur = sdur
      if (remaining and remaining > 1) or isCDName(name) or c.cds[e.id] then
        setReady(c, e.id, name, key, e.icon, remaining, dur)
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
    -- while its profession window is open, that window's reading wins
    if type(id) == "number" and not (tradeOpen and e.k == NW.currentTradeKey) then
      local remaining, dur = spellRemaining(id)
      if remaining then setReady(c, id, e.n, e.k, e.i, remaining, dur) any = true end
    end
  end
  -- Salt Shaker: while you carry it
  local have = NW.ItemCount and NW.ItemCount(SALT_SHAKER) or 0
  local id = "i" .. SALT_SHAKER
  if have > 0 then
    local remaining, dur = itemRemaining(SALT_SHAKER)
    local icon = NW.ItemIcon and NW.ItemIcon(SALT_SHAKER)
    setReady(c, id, NW.ItemName and NW.ItemName(SALT_SHAKER) or "Salt Shaker", "leatherworking", icon, remaining, dur)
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
function CD.Left(e) return math.max(0, (e.r or 0) - now()) end
function CD.Text(sec)
  if sec <= 0 then return "Ready" end
  local d, h, m = math.floor(sec / 86400), math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60)
  if d > 0 then return ("%dd %dh"):format(d, h) end
  if h > 0 then return ("%dh %dm"):format(h, m) end
  return ("%dm"):format(math.max(1, m))
end
-- Rows: one per character and cooldown, ready first, then soonest
function CD.Rows()
  local by, rows = {}, {}
  for _, x in ipairs(CD.All()) do
    -- shown once it's been used (on cooldown, or come off it): a recipe never used isn't news
    if (x.e.r or 0) > 0 then
      local g = groupOf(x.e.n or "?")
      local k = x.ck .. "\0" .. g
      local row = by[k]
      if not row then
        row = { ck = x.ck, who = x.who, class = x.class, name = g, key = x.e.k, icon = x.e.i, list = {}, left = math.huge }
        by[k] = row
        rows[#rows + 1] = row
      end
      row.list[#row.list + 1] = x
      local left = CD.Left(x.e)
      if left < row.left then row.left, row.icon = left, x.e.i or row.icon end
    end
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
    if (e.r or 0) > 0 and e.r <= now() and not e.told then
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

-- saved times from before the wrap fix (about 49.7 days too long): unwrapped, or forgotten
local function repairSaved()
  local t = now()
  for _, c in pairs(NW.db and NW.db.profCD or {}) do
    for _, e in pairs(c.cds or {}) do
      local cap = (e.d or MAX_CD) + 60
      if (e.r or 0) - t > cap then
        local fixed = e.r - WRAP
        if fixed - t <= cap then e.r = math.max(fixed, t) else e.r = 0 end -- 0: hidden until read again
      end
    end
  end
end

NW.On("PLAYER_LOGIN", function()
  repairSaved()
  C_Timer.After(5, function() fromSpells() announce() changed() end)
  -- ready ones come due while you play: a look every half minute
  if C_Timer.NewTicker then C_Timer.NewTicker(30, function() announce() changed() end) end
end)
NW.On("TRADE_SKILL_SHOW", function() tradeOpen = true C_Timer.After(1.5, fromScan) end)
NW.On("TRADE_SKILL_CLOSE", function() tradeOpen = false end)
NW.On("TRADE_SKILL_LIST_UPDATE", function() C_Timer.After(0.5, fromScan) end)
NW.On("UNIT_SPELLCAST_SUCCEEDED", afterCast)
NW.On("BAG_UPDATE_COOLDOWN", function() C_Timer.After(0.2, fromSpells) end)

-- /nw cd: the list in chat
function CD.Print()
  local rows = CD.Rows()
  if #rows == 0 then NW.Print("No profession cooldowns yet. Open the profession window once on each character.") return end
  for _, r in ipairs(rows) do NW.Print(("%s  %s: %s"):format(r.who, r.name, CD.Text(r.left))) end
end

------------------------------------------------------------------------
-- A small box under the game's profession window (and the Professions book;
-- the spellbook's profession tab on older clients): the same rows, every character
------------------------------------------------------------------------
local BOX_W, ROW_H, MAX_ROWS = 260, 18, 6
local box
-- the profession window you craft in, or the Professions book: the same windows the
-- Nodewalker button on their side follows
local WINDOWS = { "ProfessionsFrame", "TradeSkillFrame", "CraftFrame", "ProfessionsBookFrame" }
local function bookFrame()
  for _, n in ipairs(WINDOWS) do
    local f = _G[n]
    if f and f.IsShown and f:IsShown() then return f end
  end
  local f = _G.SpellBookFrame
  if f and f:IsShown() and (f.bookType == "professions" or f.bookType == (_G.BOOKTYPE_PROFESSION or "professions")) then return f end
end
local function drawBox()
  if not box then return end
  local parent = bookFrame()
  -- the game's Professions window has them on its own Cooldowns tab
  if parent and NW.Native and NW.Native.IsHost(parent) then box:Hide() return end
  local rows = (parent and NW.db and NW.db.settings.profCDBook ~= false) and CD.Rows() or {}
  if not parent or #rows == 0 then box:Hide() return end
  local S, UI = NW.STYLE, NW.UI
  if box:GetParent() ~= parent then box:SetParent(parent) end
  -- beside the Next: line when both fit under the window, else under it (never on top of it)
  box:ClearAllPoints()
  local nb = NW.TradeNextBox
  local both = nb and nb:IsShown() and nb:GetParent() == parent
  -- clear of the window's bottom edge (and of Nodewalker's tabs under the Professions window)
  local top = (NW.Native and parent == _G.ProfessionsFrame) and -30 or -4
  if both and ((parent:GetWidth() or 0) - 24) < ((nb:GetWidth() or 0) + BOX_W + 8) then
    box:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", -12, top - (nb:GetHeight() or 30) - 4)
  else
    box:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", -12, top)
  end
  local me = charKey()
  local n = math.min(#rows, MAX_ROWS)
  for i = 1, MAX_ROWS do
    local r = box.rows[i]
    if not r then
      r = CreateFrame("Frame", nil, box)
      r:SetSize(BOX_W - 16, ROW_H)
      r:SetPoint("TOPLEFT", 8, -24 - (i - 1) * ROW_H)
      r.icon = r:CreateTexture(nil, "ARTWORK")
      r.icon:SetSize(14, 14)
      r.icon:SetPoint("LEFT")
      r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      r.time = UI.Text(r, 11, S.text, "RIGHT")
      r.time:SetPoint("RIGHT")
      r.name = UI.Text(r, 11, S.text)
      r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
      r.name:SetPoint("RIGHT", r.time, "LEFT", -6, 0)
      r.name:SetWordWrap(false)
      box.rows[i] = r
    end
    local row = rows[i]
    r:SetShown(i <= n)
    if i <= n then
      r.icon:SetTexture(row.icon or (NW.PROF_BY_KEY[row.key] and NW.PROF_BY_KEY[row.key].icon) or "Interface\\Icons\\INV_Misc_QuestionMark")
      local cc = row.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[row.class]
      local who = cc and ("|cff%02x%02x%02x%s|r"):format(math.floor(cc.r * 255), math.floor(cc.g * 255), math.floor(cc.b * 255), row.who) or row.who
      r.name:SetText(row.ck == me and row.name or (row.name .. "  " .. who))
      r.time:SetText(row.left == 0 and "|cff94ba78Ready|r" or CD.Text(row.left))
    end
  end
  box.more:SetText(#rows > n and ("+%d more  ·  /nw cd"):format(#rows - n) or "")
  box:SetHeight(24 + n * ROW_H + (#rows > n and 16 or 0) + 6)
  box:Show()
end
local function buildBox()
  if box then return end
  local S, UI = NW.STYLE, NW.UI
  box = UI.Panel(nil, UIParent, BOX_W, 60)
  box:SetFrameStrata("HIGH")
  box:Hide()
  box.title = UI.Text(box, 12, S.gold)
  box.title:SetPoint("TOPLEFT", 8, -6)
  box.title:SetText("Cooldowns")
  box.brand = UI.Text(box, 10, S.dim, "RIGHT")
  box.brand:SetPoint("TOPRIGHT", -8, -8)
  box.brand:SetText("Nodewalker")
  box.more = UI.Text(box, 10, S.dim)
  box.more:SetPoint("BOTTOMLEFT", 8, 6)
  box.rows = {}
  box.t = 0
  box:SetScript("OnUpdate", function(self, el)
    self.t = self.t + el
    if self.t >= 15 then self.t = 0 drawBox() end
  end)
end
-- the book's frames load with their own add-on, or come with the client: hook what's there
local hooked = {}
local function hook()
  for _, name in ipairs({ "ProfessionsBookFrame", "SpellBookFrame" }) do
    local f = _G[name]
    if f and not hooked[name] then
      hooked[name] = true
      f:HookScript("OnShow", function() buildBox() C_Timer.After(0, drawBox) end)
      f:HookScript("OnHide", function() if box and box:GetParent() == f then box:Hide() end end)
    end
  end
  -- the spellbook switches tabs without hiding
  if not hooked.tabs and _G.SpellBookFrame_Update then
    hooked.tabs = true
    hooksecurefunc("SpellBookFrame_Update", function() buildBox() drawBox() end)
  end
end
NW.On("PLAYER_LOGIN", hook)
NW.On("ADDON_LOADED", function(name) if name == "Blizzard_ProfessionsBook" or name == "Blizzard_SpellBook" then hook() end end)
-- K opens the book (and loads it the first time): the same catch as the Nodewalker button on its side
if type(_G.ToggleProfessionsBook) == "function" and hooksecurefunc then
  hooksecurefunc("ToggleProfessionsBook", function()
    C_Timer.After(0, function() hook() buildBox() drawBox() end)
  end)
end
CD.OnChange(function() if box and box:IsShown() then drawBox() end end)
-- and a light watch, as the button on the book's side has: the book open, the box with it
local watch = CreateFrame("Frame")
watch.t = 0
watch:SetScript("OnUpdate", function(self, dt)
  self.t = self.t + dt
  if self.t < 0.5 then return end
  self.t = 0
  local f = bookFrame()
  if f then
    if not (box and box:IsShown() and box:GetParent() == f) then buildBox() drawBox() end
  elseif box and box:IsShown() then
    box:Hide()
  end
end)
CD.DrawBookBox = drawBox
