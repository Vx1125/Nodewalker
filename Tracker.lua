local ADDON, NW = ...

local S, UI = NW.STYLE, NW.UI

------------------------------------------------------------------------
-- Buff tracker: the consumables in your Consumes loadout, live.
--
-- What it tracks comes from Consumes (NW.ConsumeSelection): your spec, level, activity,
-- strategy, loadout and your own picks. Nothing is configured here item by item.
--
-- How a buff is recognised (no names, no invented IDs):
--   * the item's own use spell, from the client (GetItemSpell). An aura with that spell ID on
--     you is that buff.
--   * what Nodewalker has seen on your characters: when you use a tracked item, the aura it
--     gives you is remembered (db.buffSeen[item] = aura spell ID). Food works this way: eating
--     is one spell, Well Fed another.
--   * weapon oils, stones and poisons are temporary weapon enchants (GetWeaponEnchantInfo); the
--     enchant you get from an item is remembered the same way (db.enchSeen[enchant] = item).
-- A buff Nodewalker hasn't confirmed yet shows as unknown, never as missing.
--
-- The client hides your auras from addons in combat. The last reading before the pull is
-- kept and counted down; nothing becomes "missing" from what can't be seen.
--
-- Potions, runes, bandages and the like aren't buffs to keep up: they're a separate,
-- optional row with your count and the item's cooldown (the client's own, shared ones too).
--
-- Icons are secure item buttons (click to use, a click you make). Nothing secure is shown,
-- hidden, moved or changed in combat; the layout waits for the fight to end.
------------------------------------------------------------------------
local T = {}
NW.BuffTracker = T
local function st() return NW.db.settings end
local function combat() return InCombatLockdown and InCombatLockdown() end
local R = NW.Readable
local function now() return GetTime() end
-- what's in your bags (not the bank)
local function bagCount(id)
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
  if GetItemCount then return GetItemCount(id) or 0 end
  return 0
end

-- What each Consumes heading is: a buff you keep up, a weapon enchant, or something you use
local BUFF = { Flask = "buff", Elixirs = "buff", Food = "buff", ["Weapon oil"] = "weapon", Weapon = "weapon", Poisons = "weapon" }
local function kindOf(e)
  if e.group == "Camp" then return nil end
  if e.group == "My items" then return e.kind or "use" end
  -- the leveling list's Utility: scrolls are buffs, drinks are used
  if e.group == "Utility" then return tostring(e.key):match("^lad:s%u") and "buff" or "use" end
  return BUFF[e.group] or "use"
end
T.kindOf = kindOf

------------------------------------------------------------------------
-- Client data: an item's use spell, its cooldown, your auras and weapon enchants
------------------------------------------------------------------------
local useSpell = {} -- [item] = spell ID (only tracked items; cleared with the selection)
local function spellOf(id)
  local v = useSpell[id]
  if v ~= nil then return v or nil end
  local ok, _, sid = pcall(function() return (C_Item and C_Item.GetItemSpell or GetItemSpell)(id) end)
  if ok and R(sid) and type(sid) == "number" then useSpell[id] = sid return sid end
  -- (nil until the item is cached: asked again next time)
end
T.spellOf = spellOf

local function seen() NW.db.buffSeen = NW.db.buffSeen or {} return NW.db.buffSeen end
local function enchSeen() NW.db.enchSeen = NW.db.enchSeen or {} return NW.db.enchSeen end

-- Your helpful auras: [spell ID] = expiration (0 = none). Kept from the last reading where
-- every slot could be read; a reading with hidden slots only adds to it.
local auras, hiddenNow = {}, false
local fresh = {}
local durs = {} -- [spell ID] = full duration, when the client gives it
local byOther = {} -- [spell ID] = true when someone else cast it on you (never a consumable's)
local srcOf = {}   -- this reading: [spell ID] = caster unit, or false for none named
local named, freshNamed = {}, {} -- [aura name] = expiration, kept like auras
local function readAuras()
  wipe(fresh)
  local hidden = false
  wipe(srcOf)
  wipe(freshNamed)
  local modern = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
  for i = 1, 40 do
    local sid, exp, dur, done, hid, src, nm
    if modern then
      local ok, d = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
      if not ok then hid = true
      elseif not d then done = true
      else
        local ok2, a, b, c, e, f = pcall(function() return d.spellId, d.expirationTime, d.duration, d.sourceUnit, d.name end)
        if ok2 then sid, exp, dur, src, nm = a, b, c, e, f else hid = true end
      end
    elseif UnitBuff then
      local ok, n, _, _, _, du, e, so, _, _, id = pcall(UnitBuff, "player", i)
      if not ok then hid = true elseif not n then done = true else sid, exp, dur, src, nm = id, e, du, so, n end
    else
      done = true
    end
    if done then break end
    if hid or not R(sid) then hidden = true
    else
      fresh[sid] = (R(exp) and type(exp) == "number") and exp or 0
      if R(nm) and type(nm) == "string" then freshNamed[nm] = fresh[sid] end
      if R(dur) and type(dur) == "number" and dur > 0 then durs[sid] = dur end
      -- a buff another player (or creature) put on you; one with no caster isn't counted
      if R(src) then srcOf[sid] = src
      else
        local ok, none = pcall(function() return src == nil end) -- (a hidden value can't be compared)
        if ok and none then srcOf[sid] = false end
      end
    end
  end
  -- someone else's buff: another caster named, or none named while this client names casters
  -- (one from a player outside your group comes with none); never a consumable's
  local names = false
  for _, v in pairs(srcOf) do if v == "player" then names = true break end end
  for k in pairs(fresh) do
    local v = srcOf[k]
    if v == "player" or v == "pet" or v == "vehicle" then byOther[k] = nil
    elseif type(v) == "string" or (names and v == false) then byOther[k] = true end
  end
  -- in combat the client may hide auras by returning none at all: there, a reading only adds
  if combat() then hidden = true end
  hiddenNow = hidden
  if hidden then
    for k, v in pairs(fresh) do auras[k] = v end
    for k, v in pairs(freshNamed) do named[k] = v end
  else
    wipe(named)
    for k, v in pairs(freshNamed) do named[k] = v end
    wipe(auras)
    for k, v in pairs(fresh) do auras[k] = v end
    for k in pairs(durs) do if not fresh[k] then durs[k] = nil end end
    for k in pairs(byOther) do if not fresh[k] then byOther[k] = nil end end
  end
  return not hidden
end
T.auras = auras

-- Temporary weapon enchants: { has, seconds left, enchant ID } for main and off hand
local weapon = { mh = {}, oh = {} }
local function readWeapon()
  if not GetWeaponEnchantInfo then weapon.ok = false return end
  local ok, mh, mhMs, _, mhID, oh, ohMs, _, ohID = pcall(GetWeaponEnchantInfo)
  if not ok or not R(mh) then weapon.ok = false return end -- hidden: keep the last
  weapon.ok = true
  local t = now()
  weapon.mh.on, weapon.mh.exp, weapon.mh.id = mh and true or false, (mh and R(mhMs) and mhMs) and (t + mhMs / 1000) or nil, R(mhID) and mhID or nil
  weapon.oh.on, weapon.oh.exp, weapon.oh.id = oh and true or false, (oh and R(ohMs) and ohMs) and (t + ohMs / 1000) or nil, R(ohID) and ohID or nil
end
T.weapon = weapon

-- An item's cooldown: start, duration (the client's, shared cooldowns included)
local function cooldownOf(id)
  local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
  if not fn then return nil end
  local ok, start, dur = pcall(fn, id)
  if ok and R(start) and R(dur) and dur and dur > 1.5 and start > 0 then return start, dur end
end

------------------------------------------------------------------------
-- Learning what an item gives you (seen on your characters, kept account-wide)
------------------------------------------------------------------------
local pending -- { item, food, at, before = { aura set }, mh, oh }
local function snapshotSet()
  local b = {}
  for k, exp in pairs(auras) do b[k] = exp end
  return b
end
local function learn()
  if not pending then return end
  local p = pending
  local age = now() - p.at
  if not p.item then
    for _, it in ipairs(p.items or {}) do if bagCount(it) < (p.had[it] or 0) then p.item = it end end
    if not p.item then
      if age > 5 then pending = nil end -- (none of them went down: something else shared the spell)
      return
    end
  end
  if p.kind == "weapon" then
    local learned
    for _, h in ipairs({ "mh", "oh" }) do
      local w = weapon[h]
      if w.on and w.id and w.id ~= p[h] then enchSeen()[w.id] = p.item learned = true end
    end
    if learned or age > 10 then pending = nil end
    return
  end
  -- the aura with the item's own spell ID (not while eating: that one is the eating itself)
  if not p.food and auras[p.spell] then seen()[p.item] = p.spell pending = nil return end
  -- otherwise one aura that started, or started again, after the use: new, or its end moved
  -- a minute or more later (eating while already Well Fed refreshes the same buff).
  -- Eating and drinking auras last 30 s; a buff lasts longer, or has no end.
  -- (Forever's eating aura needn't carry the item's spell ID, so it isn't waited for.)
  local new, n = nil, 0
  local t = now()
  -- (a buff already known as another item's doesn't count: re-flasking while you eat)
  local taken = {}
  for it, a in pairs(seen()) do if it ~= p.item then taken[a] = true end end
  for k, exp in pairs(fresh) do
    local was = p.before[k]
    local started = was == nil or (exp > 0 and was > 0 and exp > was + 60)
    if started and not taken[k] and not byOther[k] and k ~= p.spell and (exp == 0 or exp - t > 60) then new, n = k, n + 1 end
  end
  if n == 1 then seen()[p.item] = new pending = nil return end
  if age > (p.food and 45 or 5) then pending = nil end
end

------------------------------------------------------------------------
-- What's tracked and where it stands
------------------------------------------------------------------------
local tracked = {}    -- from the Consumes selection: { id, kind, alts, group, need }
local bySpell = {}    -- [use spell] = tracked entry (for learning)
local carry = {}
local function rebuildTracked(rebuildConsumes)
  wipe(carry)
  for _, x in ipairs(tracked) do carry[x.id] = x end
  wipe(tracked)
  wipe(bySpell)
  wipe(useSpell)
  if not st().buffHud then return end
  local nPoison = 0
  for _, e in ipairs(NW.ConsumeSelection and NW.ConsumeSelection(rebuildConsumes) or {}) do
    local k = kindOf(e)
    if k and (k ~= "use" or st().buffCooldowns) then
      local x = { id = e.id, kind = k, alts = e.alts, group = e.group, need = e.need or 0, tier = e.tier }
      local old = carry[e.id]
      if old then x.state, x.prev, x.last, x.hadStock, x.exp, x.by = old.state, old.prev, old.last, old.hadStock, old.exp, old.by end
      tracked[#tracked + 1] = x
      carry[e.id] = nil
      -- a poison's hand comes from its place in the loadout (first main hand, second off hand),
      -- never from which ones happen to be on screen
      if k == "weapon" then
        if e.group == "Poisons" then
          nPoison = nPoison + 1
          x.hand = nPoison == 2 and 17 or 16
        else
          x.hand = 16
        end
      end
      if k ~= "use" then
        for _, a in ipairs(e.alts or { e.id }) do
          local sp = spellOf(a)
          -- (several foods can share one eating spell: all of them are candidates)
          if sp then
            local h = bySpell[sp] or { kind = k, food = e.group == "Food", items = {} }
            bySpell[sp] = h
            h.items[#h.items + 1] = a
          end
        end
      end
    end
  end
  wipe(carry)
end
T.tracked = tracked

-- Consumables a class buff replaces: with the class buff on you, the item isn't missing.
-- [item] = spell IDs of the class buff (any rank; matched by the client's own name for them).
--   Elixir of Greater Intellect: doesn't stack with Arcane Intellect or Arcane Brilliance in
--   WoW Forever (seen in game, 2026-11-28). Classic IDs: Arcane Intellect ranks 1-5, Brilliance.
local COVERED = {
  [9179] = { 1459, 1460, 1461, 10156, 10157, 23028 },
}
local coverNames = {} -- [item] = { names } once the client has given them
local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then local ok, n = pcall(C_Spell.GetSpellName, id) if ok and R(n) then return n end end
  if GetSpellInfo then local ok, n = pcall(GetSpellInfo, id) if ok and R(n) then return n end end
end
-- the class buff on you that covers this item, or nil
local function coveredBy(id)
  local ids = COVERED[id]
  if not ids then return nil end
  local names = coverNames[id]
  if not names then
    names = {}
    for _, sid in ipairs(ids) do
      if auras[sid] then return spellName(sid) or "class buff", auras[sid] end
      local n = spellName(sid)
      if n then names[n] = true end
    end
    if next(names) then coverNames[id] = names end
  end
  for _, sid in ipairs(ids) do if auras[sid] then return spellName(sid) or "class buff", auras[sid] end end
  for n in pairs(names) do if named[n] then return n, named[n] end end
end
T.coveredBy = coveredBy

-- states: on, expiring, missing, out (missing, none in your bags), unknown; use: ready, cd, none
local function buffState(x)
  x.cover = nil
  local sn = seen()
  local cands = x.alts or { x.id }
  local best, bestExp, knownAny, bestAura = nil, nil, false, nil
  for _, c in ipairs(cands) do
    local aura = sn[c]
    -- learned wrong (someone else's buff landed while you ate): forget it, learn again next use
    if aura and auras[aura] and byOther[aura] then sn[c] = nil aura = nil end
    local direct = spellOf(c)
    if aura then knownAny = true end
    local hit = (aura and auras[aura]) or (direct and x.group ~= "Food" and auras[direct])
    if hit then
      if direct and auras[direct] and not aura and x.group ~= "Food" then sn[c] = direct knownAny = true end
      local exp = hit
      if not best or (exp == 0) or (bestExp ~= 0 and exp > bestExp) then
        best, bestExp, bestAura = c, exp, (aura and auras[aura]) and aura or direct
      end
    end
  end
  if best then
    if bestExp > 0 and bestExp <= now() then best = nil -- ran out (counted down through combat)
    else x.dur = bestAura and durs[bestAura] return "on", best, bestExp end
  end
  -- a class buff that replaces it is on you: not missing
  local cover, cexp = coveredBy(x.id)
  if cover and not (cexp > 0 and cexp <= now()) then x.cover = cover return "on", nil, cexp end
  -- not seen on you: missing only when Nodewalker knows what it looks like
  if not knownAny then return "unknown" end
  local miss = bagCount(x.id) > 0 and "missing" or "out"
  if combat() or hiddenNow then
    -- can't look: one that was on and has run out is gone; anything else stays as it was
    if x.last == "on" then return miss end
    return x.last or "unknown"
  end
  return miss
end

local function weaponState(x)
  if not weapon.ok then return x.last or "unknown" end
  if NW.SmartFish and NW.SmartFish.poleOn and NW.SmartFish.poleOn() then return "unknown" end -- a lure on the pole
  local es = enchSeen()
  local cands = x.alts or { x.id }
  local isCand = {}
  for _, c in ipairs(cands) do isCand[c] = true end
  local hands = x.group == "Poisons" and { "mh", "oh" } or { "mh" }
  local anyOn, unmapped = false, false
  for _, h in ipairs(hands) do
    local w = weapon[h]
    if w.on then
      anyOn = true
      local item = w.id and es[w.id]
      if item and isCand[item] then return "on", item, w.exp or 0 end
      if not item then unmapped = true end
    end
  end
  -- oils and stones: something already on the weapon will do; poisons: can't tell which
  if anyOn and x.group ~= "Poisons" then return "on", nil, (weapon.mh.exp or 0) end
  if unmapped then return "unknown" end
  if anyOn then return (bagCount(x.id)) > 0 and "missing" or "out" end -- (another poison's)
  return (bagCount(x.id)) > 0 and "missing" or "out"
end

local function evaluate()
  local t = now()
  local warn = (st().buffWarnMin or 5) * 60
  for _, x in ipairs(tracked) do
    x.count = bagCount(x.id)
    if x.kind == "use" then
      local s0, d = cooldownOf(x.id)
      x.cdStart, x.cdDur = s0, d
      x.state = x.count == 0 and "none" or (s0 and "cd" or "ready")
    else
      local state, by, exp
      if x.kind == "weapon" then state, by, exp = weaponState(x) else state, by, exp = buffState(x) end
      x.by, x.exp = by, (exp and exp > 0) and exp or nil
      if state == "on" and x.exp and not x.cover and x.exp - t <= warn then state = "expiring" end
      x.prev, x.last, x.state = x.state, (state == "expiring" and "on" or state), state
    end
  end
end

------------------------------------------------------------------------
-- Notices: once each, never while you're dead
------------------------------------------------------------------------
local said = {} -- [item .. state] = true
local function notify(text)
  if st().buffSound and PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.MAP_PING or 3175, "SFX") end
  if UIErrorsFrame then UIErrorsFrame:AddMessage(text, S.gold[1], S.gold[2], S.gold[3]) end
end
local function itemName(id) return NW.ItemName(id) or ("item " .. id) end
local function notices()
  if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
  for _, x in ipairs(tracked) do
    local key = x.id
    if x.kind ~= "use" then
      if x.state == "expiring" and st().buffNotifyExpiring and not said[key .. "exp"] then
        said[key .. "exp"] = true
        notify(("%s: %d min left"):format(itemName(x.by or x.id), math.max(1, math.floor((x.exp - now()) / 60 + 0.5))))
      elseif (x.state == "missing" or x.state == "out") and (x.prev == "on" or x.prev == "expiring") and st().buffNotifyMissing then
        notify(itemName(x.id) .. ": expired")
      end
      if x.state == "on" then said[key .. "exp"] = nil end
    end
    if x.count == 0 and st().buffNotifyStock and not said[key .. "out"] and x.hadStock then
      said[key .. "out"] = true
      notify(itemName(x.id) .. ": out of stock")
    end
    if x.count > 0 then said[key .. "out"] = nil x.hadStock = true end
  end
end
function T.ReadyCheckSummary()
  local miss = {}
  for _, x in ipairs(tracked) do
    if x.kind ~= "use" and (x.state == "missing" or x.state == "out") then miss[#miss + 1] = itemName(x.id) end
  end
  return miss
end

------------------------------------------------------------------------
-- HUD: a row of buffs, then a row of things you use (optional); icons from a small pool
------------------------------------------------------------------------
local hud = CreateFrame("Frame", "NodewalkerBuffHUD", UIParent)
T.hud = hud
hud:SetSize(40, 40)
hud:SetFrameStrata("MEDIUM")
hud:SetClampedToScreen(true)
hud:SetMovable(true)
hud:EnableMouse(false)
hud:Hide()
-- Unlocked, a thin bar above it to drag by (icons use the item on the press, so they can't
-- be dragged without using it); locked, no bar and it doesn't move
local function dragStart() if not (st().buffHudLock or combat()) then hud:StartMoving() hud.moving = true end end
local function dragStop()
  if not hud.moving then return end
  hud:StopMovingOrSizing()
  hud.moving = false
  local l, top = hud:GetLeft(), hud:GetTop()
  if l and top then
    hud:ClearAllPoints()
    hud:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, top)
    st().buffHudPos = { l, top }
  end
end
local grip = CreateFrame("Frame", nil, hud, "BackdropTemplate")
grip:SetPoint("BOTTOMLEFT", hud, "TOPLEFT", 0, 3)
grip:SetPoint("BOTTOMRIGHT", hud, "TOPRIGHT", 0, 3)
grip:SetHeight(6)
UI.Flat(grip, S.edge, S.edge)
grip:SetAlpha(0.8)
grip:EnableMouse(true)
grip:RegisterForDrag("LeftButton")
grip:SetScript("OnDragStart", dragStart)
grip:SetScript("OnDragStop", dragStop)
UI.Tip(grip, "Consumables", "Drag to move. Lock it in Settings › Consumes to hide this bar.")

local icons = {}
local DIM = { 0, 0, 0, 0.85 }
local BORDER = {
  on = DIM, ready = DIM,
  expiring = { 0.839, 0.698, 0.400, 0.75 }, -- muted gold
  missing = { 0.820, 0.463, 0.396, 0.9 },   -- red: you have one, it isn't on
  out = DIM, none = DIM, cd = DIM,
  unknown = { 0.576, 0.549, 0.502, 0.6 },   -- neutral
}
local function fmtTime(sec)
  if sec >= 3600 then return ("%dh"):format(math.floor(sec / 3600 + 0.5)) end
  if sec >= 60 then return ("%dm"):format(math.ceil(sec / 60)) end
  return ("%ds"):format(math.max(0, math.floor(sec)))
end

local function iconTip(self)
  local x = self.x
  if not x then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if not pcall(GameTooltip.SetItemByID, GameTooltip, x.by or x.id) then GameTooltip:SetText(itemName(x.id), 1, 1, 1) end
  GameTooltip:AddLine(" ")
  local d = S.dim
  local line
  if x.kind == "use" then
    line = x.state == "cd" and ("Cooldown: " .. fmtTime(x.cdStart + x.cdDur - now())) or (x.state == "none" and "None in your bags" or "Ready")
  elseif x.state == "on" or x.state == "expiring" then
    line = x.exp and ("On you: " .. fmtTime(x.exp - now()) .. " left") or "On you"
    if x.cover then line = x.cover .. (x.exp and (": " .. fmtTime(x.exp - now()) .. " left") or "") .. "\nDoesn't stack with it" end
    if x.by and x.by ~= x.id then line = line .. "\nCovers " .. itemName(x.id) end
    if not x.by and x.kind == "weapon" then line = line .. "\nA weapon enchant Nodewalker hasn't seen applied" end
  elseif x.state == "missing" then line = "Not on you"
  elseif x.state == "out" then line = "Not on you, and none in your bags"
  else
    line = (combat() or hiddenNow) and "Can't be read in combat" or "Not confirmed yet: use it once and Nodewalker learns its buff"
  end
  GameTooltip:AddLine(line, 1, 1, 1, true)
  GameTooltip:AddDoubleLine("In your bags", tostring(x.count or 0), d[1], d[2], d[3], 1, 1, 1)
  if st().buffClickUse ~= false then
    GameTooltip:AddDoubleLine("Click", self.slot and (self.slot == 17 and "put it on your off hand" or "put it on your main hand") or "use it", d[1], d[2], d[3], 1, 1, 1)
  end
  GameTooltip:AddDoubleLine("Right-click", "in Consumes", d[1], d[2], d[3], 1, 1, 1)
  GameTooltip:Show()
end

local function iconFor(i)
  local b = icons[i]
  if b then return b end
  b = CreateFrame("Button", "NodewalkerBuffIcon" .. i, hud, "SecureActionButtonTemplate, BackdropTemplate")
  b:RegisterForClicks("AnyUp", "AnyDown")
  UI.Flat(b, S.sunk, DIM)
  b.tex = b:CreateTexture(nil, "ARTWORK")
  b.tex:SetPoint("TOPLEFT", 1, -1)
  b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
  b.cd:SetAllPoints(b.tex)
  if b.cd.SetHideCountdownNumbers then b.cd:SetHideCountdownNumbers(true) end
  if b.cd.SetDrawEdge then b.cd:SetDrawEdge(false) end
  b.count = UI.Text(b, 11, S.text, "RIGHT")
  b.count:SetPoint("BOTTOMRIGHT", -1, 2)
  if b.count.SetShadowOffset then b.count:SetShadowOffset(1, -1) end
  -- unknown: a small neutral square in the corner (not a red edge: it isn't missing)
  b.unk = UI.Text(b, 12, S.text, "CENTER")
  b.unk:SetPoint("TOPLEFT", 3, -2)
  b.unk:SetText("?")
  if b.unk.SetShadowOffset then b.unk:SetShadowOffset(1, -1) end
  -- time left above the icon; the count stays in the corner, so the two never meet
  b.time = UI.Text(b, 10, S.text, "CENTER")
  b.time:SetPoint("BOTTOM", b, "TOP", 0, 2)
  b:SetScript("OnEnter", iconTip)
  b:SetScript("OnLeave", GameTooltip_Hide)
  b:SetScript("PostClick", function(self, button, down)
    if down then return end
    if button == "RightButton" and self.x and not combat() and NW.ShowConsume then NW.ShowConsume(self.x.id) end
  end)
  icons[i] = b
  return b
end

-- which to show: by display mode
local function wanted(x)
  if st().buffHideEmpty and (x.state == "out" or x.state == "none") then return false end
  if x.kind == "use" then return true end
  -- a reminder: what's missing gets the room; a buff that's on steps back
  local m = st().buffMode or "soon"
  if m == "all" or T.combatAll then return true end -- (dimmed when on)
  if x.state == "missing" or x.state == "out" or x.state == "unknown" then return true end
  return m == "soon" and x.state == "expiring"
end

local function contextHides()
  if st().buffHideResting and IsResting and IsResting() then return true end
  if st().buffHideMounted and IsMounted and IsMounted() then return true end
  return false
end
local shownList, want = {}, {}
local function desired()
  wipe(want)
  local buffsOk = true
  for _, x in ipairs(tracked) do
    -- (one hidden as out of stock doesn't stop "fully buffed")
    if x.kind ~= "use" and x.state ~= "on" and x.state ~= "expiring" and not (st().buffHideEmpty and x.state == "out") then buffsOk = false end
  end
  for _, x in ipairs(tracked) do
    if wanted(x) and not (x.kind ~= "use" and buffsOk and st().buffHideOk and not T.combatAll) then want[#want + 1] = x end
  end
  return want
end
local function sameList()
  if #want ~= #shownList then return false end
  for i, x in ipairs(want) do if shownList[i] ~= x then return false end end
  return true
end
local function layout()
  if combat() then T.relayout = true return end
  T.relayout = false
  wipe(shownList)
  for i, x in ipairs(want) do shownList[i] = x end
  local size = st().buffIconSize or 32
  local gap, sep = 3, 4
  local tH = st().buffShowTime ~= false and 12 or 0
  local vertical = st().buffLayout == "vertical"
  -- along: where the next icon goes in its group; across: where the group starts
  local along, across, groupDepth, maxAlong, total = 0, 0, 0, 0, 0
  local lastKind
  for i, x in ipairs(shownList) do
    local b = iconFor(i)
    local k = x.kind == "use" and "use" or "buff"
    if lastKind and k ~= lastKind then across, along, groupDepth = across + groupDepth + sep, 0, 0 end -- things you use: their own group
    lastKind = k
    local s = size
    b:ClearAllPoints()
    b:SetSize(s, s)
    if vertical then
      b:SetPoint("TOPLEFT", hud, "TOPLEFT", across, -(along + tH))
      along = along + tH + s + gap
      groupDepth = math.max(groupDepth, s)
    else
      b:SetPoint("TOPLEFT", hud, "TOPLEFT", along, -(across + tH))
      along = along + s + gap
      groupDepth = math.max(groupDepth, tH + s)
    end
    maxAlong = math.max(maxAlong, along - gap)
    total = across + groupDepth
    b.x = x
    -- oils, stones and poisons: straight onto the weapon (the same macro Smart Fishing uses
    -- for lures), main hand; a second poison goes on the off hand
    local slot = x.kind == "weapon" and (x.hand or 16) or nil
    local click = st().buffClickUse ~= false
    b.slot = slot
    b:SetAttribute("type1", click and (slot and "macro" or "item") or nil)
    b:SetAttribute("item", "item:" .. x.id)
    b:SetAttribute("macrotext", slot and ("/use item:%d\n/use %d"):format(x.id, slot) or nil)
    b:Show()
  end
  for i = #shownList + 1, #icons do
    icons[i].x = nil
    icons[i]:SetAttribute("type1", nil)
    icons[i]:Hide()
  end
  local n = #shownList
  local w = vertical and total or maxAlong
  local h = vertical and maxAlong or total
  hud:SetSize(math.max(size, w), math.max(size, h))
  grip:SetShown(not st().buffHudLock)
  hud:SetScale(st().buffHudScale or 1)
  hud:SetAlpha(st().buffHudAlpha or 1)
  hud:SetShown(st().buffHud and n > 0 and not contextHides() and true or false)
end

-- what changes in combat too: textures, borders, counts, times, cooldown swipes
local function paint()
  local t = now()
  local showCount, showTime = st().buffShowCount ~= false, st().buffShowTime ~= false
  local timed = false
  for _, b in ipairs(icons) do
    local x = b.x
    if x and b:IsShown() then
      b.tex:SetTexture(NW.ItemIcon(x.by or x.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
      local st0 = x.state
      local muted = (x.count or 0) == 0 and st0 ~= "on" and st0 ~= "expiring"
      if b.tex.SetDesaturated then b.tex:SetDesaturated(muted) end
      -- a buff that's on (Show all, or kept in place through a fight): faint; a potion on cooldown: dimmed
      local alpha = muted and 0.45 or (st0 == "on" and 0.25) or (st0 == "cd" and 0.5) or 1
      b.tex:SetAlpha(alpha)
      b:SetBackdropBorderColor(unpack(BORDER[st0] or DIM))
      b.count:SetText(showCount and tostring(x.count or 0) or "")
      b.count:SetTextColor(unpack((x.count or 0) == 0 and S.bad or S.text))
      b.unk:SetShown(st0 == "unknown")
      local left, cs, cdur
      if x.kind == "use" then
        if x.cdStart then left, cs, cdur = x.cdStart + x.cdDur - t, x.cdStart, x.cdDur end
      elseif x.exp then
        left = x.exp - t
        if x.dur and x.dur > 0 then cs, cdur = x.exp - x.dur, x.dur end
      end
      -- the game's own cooldown animation: started once, cleared once
      if cs ~= b.cdS or cdur ~= b.cdD then
        b.cdS, b.cdD = cs, cdur
        if cs then b.cd:SetCooldown(cs, cdur) else b.cd:Clear() end
      end
      if left and left > 0 then timed = true end
      b.time:SetText((showTime and left and left > 0) and fmtTime(left) or "")
      b.time:SetTextColor(unpack(st0 == "expiring" and S.gold or S.text))
    end
  end
  return timed
end

------------------------------------------------------------------------
-- Updates: events mark what's stale; one short timer does the work; a 1-second
-- ticker runs only while the HUD is up and something counts down
------------------------------------------------------------------------
local dirty = { auras = true, weapon = true, list = true }
T.dirty = dirty
local queued, ticker = false
local function stopTicker() if ticker then ticker:Cancel() ticker = nil end end
local update
local function startTicker()
  if ticker then return end
  ticker = C_Timer.NewTicker(1, function()
    if not hud:IsShown() then stopTicker() return end
    -- a buff running out or a cooldown ending changes the state, not just the number
    dirty.tick = true
    update()
  end)
end
update = function()
  queued = false
  if not st().buffHud then
    stopTicker()
    if not combat() then hud:Hide() end
    return
  end
  if dirty.list then
    if combat() then T.relist = true else rebuildTracked(dirty.rebuild); dirty.rebuild = nil end
    dirty.list = false
  end
  if dirty.auras then readAuras() dirty.auras = false end
  if dirty.weapon then readWeapon() dirty.weapon = false end
  learn()
  evaluate()
  notices()
  -- the set of icons changes only out of combat, and only when it's different
  local ctx = contextHides()
  if ctx ~= T.lastCtx then T.lastCtx, T.relayout = ctx, true end
  desired()
  if T.relayout or not sameList() then layout() end
  dirty.tick = false
  if paint() and hud:IsShown() then startTicker() elseif not hud:IsShown() then stopTicker() end
end
do
  local raw = update
  update = function() local t0 = NW.PerfStart() raw() NW.PerfStop("Consume tracker", t0) end
end
T.Update = update
local function queue(delay)
  if queued then return end
  queued = true
  C_Timer.After(delay or 0.2, update)
end
function T.Refresh(rebuild)
  dirty.list, dirty.auras, dirty.weapon = true, true, true
  if rebuild then dirty.rebuild = true end
  queue(0.05)
end
-- settings changed: position, then everything
function T.Apply()
  if not combat() then
    local p = st().buffHudPos
    hud:ClearAllPoints()
    if p then hud:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p[1], p[2]) else hud:SetPoint("CENTER", UIParent, "CENTER", 0, -160) end
    T.relayout = true
  end
  T.Refresh()
end

local function on() return NW.db and st().buffHud end
NW.On("UNIT_AURA", function(unit) if unit == "player" and on() then dirty.auras = true queue() end end)
NW.On("UNIT_INVENTORY_CHANGED", function(unit) if unit == "player" and on() then dirty.weapon = true queue() end end)
NW.On("BAG_UPDATE_DELAYED", function()
  if not on() then return end
  -- Use what I own picks from your bags: its choices can change
  if st().consumeStrategy == "own" then dirty.list = true dirty.rebuild = true end
  queue(0.3)
end)
NW.On("BAG_UPDATE_COOLDOWN", function() if on() then queue() end end)
NW.On("SPELL_UPDATE_COOLDOWN", function() if on() then queue(0.3) end end)
NW.On("PLAYER_LEVEL_UP", function() if on() then dirty.list, dirty.rebuild = true, true queue(1) end end)
NW.On("PLAYER_REGEN_ENABLED", function()
  T.combatAll = nil
  if not on() then
    if hud:IsShown() then hud:Hide() end -- (turned off during the fight)
    return
  end
  dirty.auras, dirty.weapon = true, true
  if T.relist then T.relist = nil dirty.list = true end
  T.relayout = true
  queue(0.1)
end)
NW.On("PLAYER_ENTERING_WORLD", function() if on() then C_Timer.After(2, function() T.Apply() T.Refresh(true) end) end end)
NW.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if not on() or not (R(unit) and R(spellID)) or unit ~= "player" then return end
  local hit = bySpell[spellID]
  if not hit then return end
  -- which one you used: the one your bags hold one fewer of (checked when it's learned)
  local had = {}
  for _, it in ipairs(hit.items) do had[it] = bagCount(it) end
  local p = { items = hit.items, had = had, item = #hit.items == 1 and hit.items[1] or nil, kind = hit.kind, food = hit.food,
    spell = spellID, at = now(), before = snapshotSet() }
  if hit.kind == "weapon" then p.mh, p.oh = weapon.mh.on and weapon.mh.id, weapon.oh.on and weapon.oh.id end
  pending = p
  dirty.auras, dirty.weapon = true, true
  queue(0.5)
  -- eating takes a while, an oil a few seconds: look again
  for _, d in ipairs({ 3, 12, 25, 40 }) do C_Timer.After(d, function() if pending == p then dirty.auras, dirty.weapon = true, true queue() end end) end
end)
-- a fight is starting: the last moment the HUD can still appear (lockdown comes after this event).
-- Hidden for a city or a mount, it comes back for the fight: potions matter then.
-- A fight is starting: the last moment the layout can change (lockdown comes after this event).
-- Every tracked buff gets its place, those that are on dimmed, so one running out mid-fight
-- shows; and a HUD hidden for a city or a mount comes back. After the fight it goes back.
NW.On("PLAYER_REGEN_DISABLED", function()
  if not on() or (InCombatLockdown and InCombatLockdown()) then return end
  T.combatAll = (st().buffMode or "soon") ~= "all"
  desired()
  layout()
  if #shownList > 0 and not hud:IsShown() then hud:Show() end
  T.lastCtx = nil -- (looked at again after the fight)
end)
NW.On("PLAYER_UPDATE_RESTING", function() if on() then T.relayout = true queue() end end)
NW.On("PLAYER_MOUNT_DISPLAY_CHANGED", function() if on() then T.relayout = true queue() end end)
NW.On("READY_CHECK", function()
  if not (on() and st().buffNotifyReady) then return end
  local miss = T.ReadyCheckSummary()
  if #miss > 0 then notify("Missing: " .. table.concat(miss, ", ")) end
end)
-- the loadout changed in Consumes (picks, spec, activity, strategy, loadout, level)
if NW.OnConsumeSelection then
  NW.OnConsumeSelection(function() if on() then dirty.list = true queue(0.1) end end)
end

------------------------------------------------------------------------
-- Diagnostics (/nw buffs debug, /nw buffs auras, /nw buffs learned): what the client says,
-- so mappings can be checked against real output. Prints only when you ask.
------------------------------------------------------------------------
local function P(s) NW.Print(s) end
local function spellName(id)
  if not id then return "?" end
  local ok, n = pcall(function()
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    return (GetSpellInfo(id))
  end)
  return (ok and R(n) and n) or "?"
end
local function counts(id)
  -- (Forever has C_Item.GetItemCount; the old global may be missing)
  local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
  if not fn then return "?", "?" end
  local _, a = pcall(fn, id)
  local _, b2 = pcall(fn, id, true)
  return tostring(a), tostring(b2)
end
function T.Debug()
  if not st().buffHud then P("tracker is off (/nw buffs)") return end
  dirty.auras, dirty.weapon, dirty.list = true, true, true
  update()
  local api = (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) and "C_UnitAuras.GetAuraDataByIndex" or (UnitBuff and "UnitBuff" or "none")
  local n = 0
  for _ in pairs(auras) do n = n + 1 end
  P(("aura API %s · %d auras read · hidden slots %s · in combat %s"):format(api, n, tostring(hiddenNow), tostring(combat() and true or false)))
  for _, x in ipairs(tracked) do
    local sp = spellOf(x.id)
    local seenId = seen()[x.id]
    local bagN, allN = counts(x.id)
    local line = ("%s (item %d) · %s · bags %s, with bank %s · state %s"):format(itemName(x.id), x.id, x.kind, bagN, allN, tostring(x.state))
    P(line)
    if x.kind == "use" then
      P(("   cooldown %s"):format(x.cdStart and fmtTime(x.cdStart + x.cdDur - now()) or "none"))
    elseif x.kind == "weapon" then
      local w = weapon
      P(("   item spell %s %s · main hand %s id %s %s · off hand %s id %s %s · seen enchant -> item: %s"):format(
        tostring(sp), spellName(sp), tostring(w.mh.on), tostring(w.mh.id), w.mh.exp and fmtTime(w.mh.exp - now()) or "",
        tostring(w.oh.on), tostring(w.oh.id), w.oh.exp and fmtTime(w.oh.exp - now()) or "",
        tostring(w.mh.id and enchSeen()[w.mh.id] or "-")))
    else
      local hit = (seenId and auras[seenId]) or (sp and auras[sp])
      local why
      if x.state == "unknown" then
        if combat() or hiddenNow then why = "auras can't be read now"
        elseif not sp then why = "the client gave no use spell for the item (not cached yet?)"
        elseif x.group == "Food" then why = "food's buff is learned when you eat it with the tracker on"
        else why = ("not on you, and its buff hasn't been confirmed: use one with the tracker on (expects aura %d)"):format(sp) end
      end
      P(("   item spell %s %s · seen aura %s · on you %s%s%s"):format(tostring(sp), spellName(sp), tostring(seenId or "-"),
        hit and "yes" or "no", (hit and hit > 0) and (" · " .. fmtTime(hit - now()) .. " left") or "", why and (" · " .. why) or ""))
      if x.alts and #x.alts > 1 then P(("   slot: %d items (any of them counts)"):format(#x.alts)) end
    end
  end
end
function T.DebugAuras()
  local modern = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
  P(("your buffs via %s%s:"):format(modern and "C_UnitAuras.GetAuraDataByIndex" or "UnitBuff", combat() and " (in combat)" or ""))
  local t0 = now()
  for i = 1, 40 do
    local line, done
    if modern then
      local ok, d = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
      if not ok then line = "error (hidden?)"
      elseif not d then done = true
      else
        local ok2, s2 = pcall(function()
          local e = d.expirationTime
          return ("%s · spell %s · duration %s · %s left · from %s"):format(tostring(d.name), tostring(d.spellId), tostring(d.duration),
            (type(e) == "number" and e > 0) and fmtTime(e - t0) or "no end", tostring(d.sourceUnit))
        end)
        line = ok2 and s2 or "secret values"
      end
    elseif UnitBuff then
      local ok, nm, _, _, _, du, e, src, _, _, id = pcall(UnitBuff, "player", i)
      if not ok then line = "error (hidden?)" elseif not nm then done = true else
        line = ("%s · spell %s · duration %s · %s left · from %s"):format(tostring(nm), tostring(id), tostring(du),
          (type(e) == "number" and e > 0) and fmtTime(e - t0) or "no end", tostring(src))
      end
    else done = true end
    if done then if i == 1 then P("  (none)") end break end
    P(("  %d. %s"):format(i, line))
  end
  local ok, mh, mhMs, mhC, mhID, oh, ohMs, ohC, ohID = pcall(GetWeaponEnchantInfo or function() end)
  P(("weapon enchants: main hand %s %s id %s · off hand %s %s id %s"):format(tostring(mh), mhMs and fmtTime(mhMs / 1000) or "",
    tostring(mhID), tostring(oh), ohMs and fmtTime(ohMs / 1000) or "", tostring(ohID)))
end
-- what's been learned on your characters (personal: never shipped until reviewed)
function T.DebugLearned()
  local n = 0
  for item, aura in pairs(seen()) do n = n + 1 P(("buff: item %d %s -> aura %d %s"):format(item, itemName(item), aura, spellName(aura))) end
  for ench, item in pairs(enchSeen()) do n = n + 1 P(("enchant: %d -> item %d %s"):format(ench, item, itemName(item))) end
  if n == 0 then P("nothing learned yet") end
end

-- Back to the middle of the screen
function T.ResetPosition()
  st().buffHudPos = nil
  T.Apply()
end
-- /nw buffs reset: forget the buffs and enchants learned from your items
function T.ForgetLearned()
  NW.db.buffSeen, NW.db.enchSeen = nil, nil
  T.Refresh()
end
-- /nw buffs: the tracker on or off
function T.Toggle(v)
  if v == nil then v = not st().buffHud end
  st().buffHud = v and true or false
  if v then T.Apply() T.Refresh(true) else
    stopTicker()
    wipe(tracked)
    if not combat() then hud:Hide() end
  end
end

-- Before 2026-11-27 the tracker opened on "All my buffs"; it's a reminder now: missing + expiring.
-- (A one-time change; a choice made after it stays.)
table.insert(NW.OnLoad, function()
  local s0 = NW.db.settings
  if not s0.buffModeV2 then
    if s0.buffMode == "all" then s0.buffMode = "soon" end
    s0.buffModeV2 = true
  end
end)
