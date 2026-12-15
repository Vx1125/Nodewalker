local ADDON, NW = ...

------------------------------------------------------------------------
-- Disenchanting ledger: what you pay for gear on the auction house, what disenchanting it
-- gives, what those materials sell for. Data, events and accounting only; the page is
-- Professions/NativeLedger.lua (Enchanting > Profit > Disenchanting).
--
-- It only watches: it never buys, posts, mails or disenchants for you.
--
-- Lots group a buying session. Attribution rules:
--   * gear bought (buyout on the auction house, or a won bid collected from the mailbox) goes
--     into the open lot (a new one when none is open), queued FIFO per item ID + suffix;
--   * a disenchant seen from cast to loot takes the oldest queued copy of that item: its price
--     is the cost of what it gave; one with no queued copy gives "untracked" materials (lot 0);
--   * materials are queued FIFO per material by when they were received. What was already in
--     your bags when a lot started is queued first as untracked;
--   * a post takes materials FIFO from that queue; a sale (counted from the invoice mail when
--     you take its money: exact figures) takes them FIFO from that post; an expired or cancelled
--     post's materials go back to the front of the queue when you take them from the mail;
--   * what the queue holds beyond what your bags and bank hold is "used or moved" (crafted,
--     mailed, sold to a vendor), oldest first. Nothing is guessed: what can't be attributed is
--     untracked and shown as such.
-- Saved per character in NW.charDB.ledger, bounded (see the caps below).
------------------------------------------------------------------------
local LG = {}
NW.Ledger = LG

LG.DISENCHANT = 13262       -- the Disenchant spell
LG.CUT = 0.05               -- the auction house's cut, for what hasn't sold yet (sales use the invoice's own)
LG.MAX_LOTS = 40            -- lots kept; the oldest closed ones go first
LG.MAX_RUNS = 3000          -- queued gear runs (a run: same lot and price, consecutive)
LG.MAX_POSTS = 1000         -- open posts kept
LG.MAX_BUYS = 600           -- purchases listed per lot (its totals count every one)
LG.LOOT_WINDOW = 60         -- seconds after a disenchant in which its loot is taken as its own
LG.SETTLE = 5               -- seconds without a change before bags are reconciled

-- What this client lets the ledger see; false: not tracked here (the page says so)
LG.can = {}

local function now() return time and time() or 0 end
-- only a character with Enchanting keeps a ledger
local function active() return not LG.off and NW.ProfSkill ~= nil and NW.ProfSkill("enchanting") ~= nil end
LG.Active = active
local function clock() return GetTime and GetTime() or 0 end
local floor = math.floor

------------------------------------------------------------------------
-- Saved data
------------------------------------------------------------------------
local function newBucket(id, name)
  return { id = id, name = name, t = now(), bought = 0, paid = 0, de = 0, deCost = 0, miss = 0,
    got = {}, exp = {}, posted = {}, postVal = 0, dep = 0, sold = {}, soldN = 0, gross = 0, cut = 0, depBack = 0,
    est = 0, ret = {}, used = {} }
end

local L -- NW.charDB.ledger
local function db()
  if L and NW.charDB and NW.charDB.ledger == L then return L end
  local c = NW.charDB
  if not c then return nil end
  c.ledger = c.ledger or {}
  L = c.ledger
  L.v = L.v or 1
  L.lots = L.lots or {}
  L.next = L.next or 1
  L.gear = L.gear or {}     -- ["id:suffix"] = { lot, price, n, lot, price, n, ... } oldest first
  L.stock = L.stock or {}   -- [mat] = { lot, n, lot, n, ... } oldest first
  L.posts = L.posts or {}   -- open posts: { m, q, u, dep, t, aid, left, out, sold, s = { lot, n, ... }, name }
  L.un = L.un or newBucket(0, "Untracked")
  L.waitMail = L.waitMail or {} -- [item name] = buyouts counted, their "Auction won" mail not taken yet
  L.soldMsg = L.soldMsg or 0    -- sale messages seen, their invoice not taken yet
  L.runs = L.runs or 0
  return L
end
LG.db = db

local function lotByID(id)
  local d = db()
  if not d then return nil end
  if id == 0 then return d.un end
  for _, l in ipairs(d.lots) do if l.id == id then return l end end
  return d.un -- a deleted lot: what was left of it is untracked
end
LG.Lot = lotByID

function LG.OpenLot()
  local d = db()
  if not d then return nil end
  for _, l in ipairs(d.lots) do if not l.closed then return l end end
end

local function changed()
  if db() then L.changedAt = now() end
  if LG.onChange then LG.onChange() end
end

------------------------------------------------------------------------
-- FIFO queues (flat arrays, O(1) at the ends)
------------------------------------------------------------------------
-- queue of { lot, n } pairs
local function qPush(q, lot, n)
  local k = #q
  if k >= 2 and q[k - 1] == lot then q[k] = q[k] + n else q[k + 1] = lot; q[k + 2] = n end
end
local function qPushFront(q, lot, n)
  if q[1] == lot then q[2] = q[2] + n return end
  table.insert(q, 1, n)
  table.insert(q, 1, lot)
end
-- take n from the front: { lot, n, ... } taken, and how many weren't there
local function qTake(q, n)
  local out = {}
  while n > 0 and #q > 0 do
    local c = math.min(n, q[2])
    qPush(out, q[1], c)
    n = n - c
    q[2] = q[2] - c
    if q[2] <= 0 then table.remove(q, 1); table.remove(q, 1) end
  end
  return out, n
end
local function qSum(q, lot)
  local s = 0
  for i = 1, #q, 2 do if lot == nil or q[i] == lot then s = s + q[i + 1] end end
  return s
end
LG.qSum = qSum

------------------------------------------------------------------------
-- Items
------------------------------------------------------------------------
-- item ID and suffix ID from a link or item string (suffix: the "of the Bear" part)
function LG.ParseLink(link)
  if type(link) == "number" then return link, nil end
  if type(link) ~= "string" then return nil end
  local id, rest = link:match("item:(%d+)([%-%d:]*)")
  if not id then return nil end
  local f = {}
  for x in (rest:sub(2) .. ":"):gmatch("([%-%d]*):") do f[#f + 1] = x end
  -- after the ID: enchant, four gems, then the suffix
  return tonumber(id), tonumber(f[6] or "") or 0
end
local function gearKey(id, suffix) return id .. ":" .. (suffix and tostring(suffix) or "?") end

local deMats
function LG.Mats()
  if not deMats then
    deMats = {}
    local seen = {}
    for _, t in pairs(NW.DE and NW.DE.T or {}) do
      for i = 1, #t, 4 do if not seen[t[i]] then seen[t[i]] = true; deMats[#deMats + 1] = t[i] end end
    end
    table.sort(deMats)
  end
  return deMats
end
local function isMat(id) return id and NW.IsDisenchantMat and NW.IsDisenchantMat(id) or false end

-- gear the disenchant tables price: true, false, or nil while the game hasn't sent the item
local function eligible(id)
  if not (id and NW.DisenchantTable) then return false end
  if NW.ItemInfo(id) == nil then return nil end
  return NW.DisenchantTable(id) ~= nil
end

local function nameOf(id) return id and NW.ItemName and NW.ItemName(id) or nil end
local function linkName(link) return type(link) == "string" and link:match("%[(.-)%]") or nil end

------------------------------------------------------------------------
-- Lots
------------------------------------------------------------------------
local function trimLots()
  local d = db()
  while #d.lots > LG.MAX_LOTS do
    local drop
    for i, l in ipairs(d.lots) do
      if l.closed and not (l.bagGear and #l.bagGear > 0) then drop = i break end
    end
    if not drop then break end
    table.remove(d.lots, drop) -- (its queued gear and materials read as untracked from now on)
  end
end

local function pauseOpenLots(d)
  for _, l in ipairs(d.lots) do if not l.closed then l.closed = now() end end
end

-- Only lots without queued bag gear can age out of history.
-- Refuse a new lot when every saved lot is holding a queue.
local function roomForLot(d)
  if #d.lots < LG.MAX_LOTS then return true end
  for _, l in ipairs(d.lots) do
    if not l.bagGear or #l.bagGear == 0 then return true end
  end
  return false
end

-- A new open lot pauses the current lot and keeps its queue.
function LG.NewLot(name)
  local d = db()
  if not d then return nil end
  if not roomForLot(d) then return nil, "Resume a saved lot or remove its queued gear before starting a new one." end
  pauseOpenLots(d)
  local id = d.next
  d.next = id + 1
  local lot = newBucket(id, name or ("Lot %d"):format(id))
  d.lots[#d.lots + 1] = lot
  -- what's already in your bags and bank comes before anything this lot gives: untracked
  for _, m in ipairs(LG.Mats()) do
    local q = d.stock[m]
    if not q or #q == 0 then
      local have = NW.ItemCount and NW.ItemCount(m) or 0
      if have > 0 then d.stock[m] = { 0, have } end
    end
  end
  trimLots()
  changed()
  return lot
end

function LG.CloseLot(id)
  local l = lotByID(id)
  if l and l.id ~= 0 and not l.closed then l.closed = now(); changed() return true end
end

function LG.ResumeLot(id)
  local d = db()
  local l = d and lotByID(id)
  if not l or l.id == 0 or not l.closed then return nil end
  pauseOpenLots(d)
  l.closed = nil
  changed()
  return l
end

function LG.RenameLot(id, name)
  local l = lotByID(id)
  name = name and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
  if l and l.id ~= 0 and name ~= "" then l.name = name:sub(1, 40); changed() return true end
end

-- deleted: its numbers go; whatever of it is still queued, posted or in bags is untracked
function LG.DeleteLot(id)
  local d = db()
  if not d then return end
  for i, l in ipairs(d.lots) do
    if l.id == id then table.remove(d.lots, i); changed() return true end
  end
end

------------------------------------------------------------------------
-- Buying
------------------------------------------------------------------------
local waitInfo = {} -- purchases whose item the game hasn't sent yet: { link, price, how, tries }

-- gear bought: how = "ah" (a buyout; its "Auction won" mail is still to come) or "won" (from the mail)
function LG.Bought(link, price, how)
  local d = db()
  if not d or not active() then return end
  local id, suffix = LG.ParseLink(link)
  price = floor(tonumber(price) or 0)
  if not id or price < 0 then return end
  local ok = eligible(id)
  if ok == nil then
    waitInfo[#waitInfo + 1] = { link, price, how, 0 }
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return
  end
  if not ok then return end
  -- At the history limit, record the purchase as unassigned rather than
  -- overwriting a saved bag queue.
  local lot = LG.OpenLot() or LG.NewLot() or d.un
  local k = gearKey(id, suffix)
  local q = d.gear[k]
  if not q then q = {}; d.gear[k] = q end
  local n = #q
  if n >= 3 and q[n - 2] == lot.id and q[n - 1] == price then q[n] = q[n] + 1
  else
    q[n + 1], q[n + 2], q[n + 3] = lot.id, price, 1
    d.runs = d.runs + 1
    if d.runs > LG.MAX_RUNS then LG.TrimGear() end
  end
  lot.bought = lot.bought + 1
  lot.paid = lot.paid + price
  -- the lot's own list of what was bought (id, price, 0 = not disenchanted yet), for its Items window
  lot.buys = lot.buys or {}
  if #lot.buys < LG.MAX_BUYS * 3 then
    local b = lot.buys
    b[#b + 1], b[#b + 2], b[#b + 3] = id, price, 0
  end
  if how == "ah" then
    local name = linkName(link) or nameOf(id)
    if name then d.waitMail[name] = (d.waitMail[name] or 0) + 1 end
  end
  changed()
  return lot
end

-- too many queued runs: the oldest go (as if gone untracked)
function LG.TrimGear()
  local d = db()
  local keys = {}
  for k in pairs(d.gear) do keys[#keys + 1] = k end
  table.sort(keys)
  local total = 0
  for _, k in ipairs(keys) do total = total + #d.gear[k] / 3 end
  local over = total - floor(LG.MAX_RUNS * 0.9)
  for _, k in ipairs(keys) do
    local q = d.gear[k]
    while over > 0 and #q > 0 do
      table.remove(q, 1); table.remove(q, 1); table.remove(q, 1)
      over = over - 1
    end
    if #q == 0 then d.gear[k] = nil end
  end
  total = 0
  for _, q in pairs(d.gear) do total = total + #q / 3 end
  d.runs = total
end

NW.On("GET_ITEM_INFO_RECEIVED", function()
  if #waitInfo == 0 then return end
  local list = waitInfo
  waitInfo = {}
  for _, w in ipairs(list) do
    local id = LG.ParseLink(w[1])
    if eligible(id) == nil and w[4] < 3 then w[4] = w[4] + 1; waitInfo[#waitInfo + 1] = w
    elseif eligible(id) then LG.Bought(w[1], w[2], w[3]) end
  end
end)

-- the oldest queued copy of an item: lot ID and price (nil: none queued)
local function takeGear(id, suffix)
  local d = db()
  for _, k in ipairs({ gearKey(id, suffix), gearKey(id, nil) }) do
    local q = d.gear[k]
    if q and #q > 0 then
      local lot, price = q[1], q[2]
      q[3] = q[3] - 1
      if q[3] <= 0 then
        table.remove(q, 1); table.remove(q, 1); table.remove(q, 1)
        d.runs = math.max(0, d.runs - 1)
        if #q == 0 then d.gear[k] = nil end
      end
      return lot, price
    end
  end
end

------------------------------------------------------------------------
-- Disenchanting
------------------------------------------------------------------------
local cand -- the bag item a spell was last aimed at: { link, at }
local function aimed(link)
  if LG.off or not link then return end
  local targeting = SpellIsTargeting and SpellIsTargeting()
  if targeting and not (cand and cand.bagGUID and cand.link == link and clock() - cand.at < 1) then
    cand = { link = link, at = clock() }
  end
end
local function slotLink(bag, slot)
  if C_Container and C_Container.GetContainerItemLink then return C_Container.GetContainerItemLink(bag, slot) end
  if GetContainerItemLink then return GetContainerItemLink(bag, slot) end
end
-- The manual queue follows item instances when they move between bag slots.
-- With no stable identity we can't safely aim at another copy of the same gear.
local function bagGUID(bag, slot, item)
  local guid = item and item.itemGUID
  if not guid and ItemLocation and ItemLocation.CreateFromBagAndSlot and C_Item and C_Item.GetItemGUID then
    local ok, value = pcall(function()
      return C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot))
    end)
    if ok then guid = value end
  end
  if NW.Readable and not NW.Readable(guid) then return nil end
  return type(guid) == "string" and guid ~= "" and guid or nil
end

local function bagItem(bag, slot)
  local info = C_Container and C_Container.GetContainerItemInfo
  if not info then return nil end
  local ok, item = pcall(info, bag, slot)
  if ok and type(item) == "table" then return item end
end

local function pendingPurchase(id)
  for key in pairs(db().gear) do
    if tonumber(key:match("^(%d+):")) == id then return true end
  end
  return false
end

local function findBagGear(lot, guid)
  for index, entry in ipairs(lot and lot.bagGear or {}) do
    if entry.guid == guid then return index, entry end
  end
end

local function bagOwners()
  local owners = {}
  local d = db()
  for _, lot in ipairs(d and d.lots or {}) do
    for _, entry in ipairs(lot.bagGear or {}) do owners[entry.guid] = lot end
  end
  return owners
end

function LG.BagCandidates()
  local out, found, unavailable = {}, {}, false
  local lot = LG.OpenLot()
  local nslots = C_Container and C_Container.GetContainerNumSlots
  if not (active() and nslots) then return out end
  local owners = bagOwners()
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, nslots(bag) or 0 do
      local it = bagItem(bag, slot)
      if it and it.hyperlink and (it.stackCount or 1) == 1 then
        local guid = bagGUID(bag, slot, it)
        local owner = guid and owners[guid]
        local queued = owner and owner == lot
        if queued or (not owner and not it.isLocked and NW.DisenchantTable and NW.DisenchantTable(it.itemID) and not pendingPurchase(it.itemID)) then
          if guid then
            found[guid] = true
            out[#out + 1] = { id = it.itemID, link = it.hyperlink, guid = guid, bag = bag, slot = slot, queued = queued and true or false }
          else
            unavailable = true
          end
        end
      end
    end
  end
  for _, entry in ipairs(lot and lot.bagGear or {}) do
    if not found[entry.guid] then
      out[#out + 1] = { id = entry.id, link = entry.link, guid = entry.guid, queued = true, missing = true }
    end
  end
  table.sort(out, function(a, b)
    if a.queued ~= b.queued then return a.queued end
    if a.id ~= b.id then return a.id < b.id end
    return a.guid < b.guid
  end)
  return out, unavailable
end

function LG.QueueBagItem(bag, slot, guid)
  if not active() or not guid then return nil end
  local it = bagItem(bag, slot)
  if not it or it.isLocked or not it.hyperlink or (it.stackCount or 1) ~= 1
    or guid ~= bagGUID(bag, slot, it) or not eligible(it.itemID) or pendingPurchase(it.itemID) then return nil end
  if bagOwners()[guid] then return nil, "This item is already queued in a saved lot." end
  local lot, why = LG.OpenLot()
  if not lot then lot, why = LG.NewLot() end
  if not lot then return nil, why end
  lot.bagGear = lot.bagGear or {}
  if findBagGear(lot, guid) or #lot.bagGear >= LG.MAX_BUYS then return nil end
  lot.bagGear[#lot.bagGear + 1] = { id = it.itemID, guid = guid, link = it.hyperlink }
  changed()
  return lot
end

function LG.RemoveBagItem(guid)
  local lot = LG.OpenLot()
  local index = findBagGear(lot, guid)
  if not index then return nil end
  table.remove(lot.bagGear, index)
  changed()
  return lot
end

function LG.MarkDisenchantTarget(link, guid, lotID)
  cand = link and { link = link, at = clock(), bagGUID = guid, bagLot = lotID } or nil
end

local function aimBagSlot(bag, slot)
  local link = slotLink(bag, slot)
  if link and SpellIsTargeting and SpellIsTargeting() then
    local item = bagItem(bag, slot)
    local guid = item and bagGUID(bag, slot, item)
    local lot = guid and bagOwners()[guid]
    local _, entry = findBagGear(lot, guid)
    if entry and entry.id == item.itemID then
      LG.MarkDisenchantTarget(link, guid, lot.id)
      return
    end
  end
  aimed(link)
end

-- the item the cast locked (a disenchant locks its target): the fallback when no click was seen
local function lockedItem()
  local info = C_Container and C_Container.GetContainerItemInfo
  local nslots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  if not (info and nslots) then return nil end
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, nslots(bag) or 0 do
      local ok, it = pcall(info, bag, slot)
      if ok and type(it) == "table" and it.isLocked and it.hyperlink then
        local guid = bagGUID(bag, slot, it)
        local lot = guid and bagOwners()[guid]
        local _, entry = findBagGear(lot, guid)
        if entry and entry.id == it.itemID then return it.hyperlink, guid, lot.id end
        return it.hyperlink
      end
    end
  end
end

-- One item disenchanted: its cost goes to the lot it came from (the untracked lot when none)
function LG.BookDisenchant(id, suffix, anySuffix, manualGUID, manualLot)
  local d = db()
  local lotID, price
  if manualGUID then
    local chosen = lotByID(manualLot)
    local index, entry = findBagGear(chosen, manualGUID)
    if index and entry.id == id then
      table.remove(chosen.bagGear, index)
      chosen.bagDone = (chosen.bagDone or 0) + 1
      lotID = chosen.id
    end
  elseif id then
    lotID, price = takeGear(id, suffix)
  end
  if id and not lotID and not manualGUID then
    -- The auction house names a bought item without its "of the ..." suffix, the bags with it:
    -- the same item under another suffix is that purchase.
    for k in pairs(d.gear) do
      if tonumber(k:match("^(%d+):")) == id then
        local s2 = k:match(":(.*)$")
        lotID, price = takeGear(id, s2 ~= "?" and (tonumber(s2) or s2) or nil)
        if lotID then break end
      end
    end
  end
  local lot = lotByID(lotID or 0)
  lot.de = lot.de + 1
  lot.deCost = lot.deCost + (price or 0)
  -- what our tables expect it to give (hundredths, to keep the saved numbers whole)
  local outs = id and NW.DisenchantOutcomes and NW.DisenchantOutcomes(id)
  for _, o in ipairs(outs or {}) do
    lot.exp[o[1]] = (lot.exp[o[1]] or 0) + floor(o[2] * (o[3] + o[4]) / 2 * 100 + 0.5)
  end
  for i = 1, #(lot.buys or {}), 3 do
    if not manualGUID and lot.buys[i] == id and lot.buys[i + 2] == 0 then lot.buys[i + 2] = 1 break end
  end
  return lot
end

local function isDisenchant(spellID, spellName)
  if spellID == LG.DISENCHANT then return true end
  if type(spellName) == "string" then
    local n = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(LG.DISENCHANT)) or (GetSpellInfo and GetSpellInfo(LG.DISENCHANT))
    return n ~= nil and n == spellName
  end
  return false
end

local function received(lotID, mat, n)
  local d = db()
  local lot = lotByID(lotID)
  local q = d.stock[mat]
  if not q then q = {}; d.stock[mat] = q end
  qPush(q, lot.id, n)
  lot.got[mat] = (lot.got[mat] or 0) + n
end

-- UNIT_SPELLCAST_SENT: unit, target, castGUID, spellID (older clients: unit, spell, rank, target)
NW.On("UNIT_SPELLCAST_SENT", function(unit, a2, a3, a4)
  if unit ~= "player" or not active() then return end
  local spellID = type(a4) == "number" and a4 or nil
  if not isDisenchant(spellID, not spellID and a2 or nil) then return end
  local d = db()
  if not d then return end
  if d.pend and d.pend.stage == "done" then d.pend = nil end -- (its loot never came: counted when it finished)
  local target = cand and clock() - cand.at < 5 and cand or nil
  local link = target and target.link
  local how = link and "click" or nil
  local bagID, lotID = target and target.bagGUID, target and target.bagLot
  if not link then
    link, bagID, lotID = lockedItem()
    how = link and "lock" or nil
  end
  cand = nil
  d.pend = { link = link, guid = type(a3) == "string" and a3 or nil, stage = "sent", t = now(),
    how = how, bagGUID = bagID, bagLot = lotID }
end)

local function castEnded(unit, guid)
  local d = db()
  if unit ~= "player" or not d or not d.pend or d.pend.stage ~= "sent" then return end
  if d.pend.guid and guid and d.pend.guid ~= guid then return end
  d.pend = nil
end
NW.On("UNIT_SPELLCAST_FAILED", castEnded)
NW.On("UNIT_SPELLCAST_INTERRUPTED", castEnded)

-- the cast finished: the item is gone; its cost goes to the lot it came from
NW.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, guid, spellID)
  if unit ~= "player" or LG.off then return end
  local d = db()
  if not d or not d.pend or d.pend.stage ~= "sent" then return end
  if d.pend.guid and type(guid) == "string" and d.pend.guid ~= guid then return end
  if type(spellID) == "number" and spellID ~= LG.DISENCHANT then return end
  local p = d.pend
  -- (which item it was isn't known: the bags will say, below)
  if not p.link then d.pend = nil return end
  local id, suffix = LG.ParseLink(p.link)
  local lot = LG.BookDisenchant(id, suffix, nil, p.bagGUID, p.bagLot)
  p.stage, p.t, p.lot = "done", now(), lot.id
  changed()
end)

-- a finished disenchant whose loot never came (or whose loot came as messages): done with it
local function expirePend()
  local d = db()
  local p = d and d.pend
  if p and p.stage == "done" and now() - p.t > LG.LOOT_WINDOW then
    if not p.gotMsg then lotByID(p.lot).miss = lotByID(p.lot).miss + 1 end
    d.pend = nil
  end
end
LG.ExpirePend = expirePend

-- the loot window after it: every disenchanting material in it
local function lootDone(items)
  local d = db()
  local p = d and d.pend
  if not p or p.stage ~= "done" then return false end
  if now() - p.t > LG.LOOT_WINDOW then
    lotByID(p.lot).miss = lotByID(p.lot).miss + 1
    d.pend = nil
    return false
  end
  local any = false
  for _, it in ipairs(items) do
    if isMat(it[1]) and it[2] > 0 then received(p.lot, it[1], it[2]); any = true end
  end
  if not any then lotByID(p.lot).miss = lotByID(p.lot).miss + 1 end
  d.pend = nil
  changed()
  return true
end
local function readLoot()
  if LG.off or not (GetNumLootItems and GetLootSlotLink) then return end
  local d = db()
  if not (d and d.pend and d.pend.stage == "done") then return end
  local items = {}
  for i = 1, GetNumLootItems() or 0 do
    local id = LG.ParseLink(GetLootSlotLink(i))
    local q = GetLootSlotInfo and select(3, GetLootSlotInfo(i))
    if id then items[#items + 1] = { id, tonumber(q) or 1 } end
  end
  if #items > 0 then lootDone(items) end
end
LG.can.loot = (GetNumLootItems ~= nil and GetLootSlotLink ~= nil)
NW.On("LOOT_READY", readLoot)
NW.On("LOOT_OPENED", readLoot)

-- no loot window to read (this client lacks the calls): the loot message instead
local function lootPattern(fmt)
  if type(fmt) ~= "string" then return nil end
  local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
  return "^" .. p .. "$"
end
NW.On("CHAT_MSG_LOOT", function(text)
  if LG.can.loot or LG.off then return end
  if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return end
  local d = db()
  if not (d and d.pend and d.pend.stage == "done") then return end
  local link, n
  local pm = lootPattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.")
  if pm then link, n = text:match(pm) end
  if not link then
    local p1 = lootPattern(LOOT_ITEM_SELF or "You receive loot: %s.")
    link = p1 and text:match(p1)
    n = 1
  end
  local id = link and LG.ParseLink(link)
  if id and isMat(id) then
    -- (one message per material: keep the window open for the next one)
    received(d.pend.lot, id, tonumber(n) or 1)
    d.pend.gotMsg = true
    changed()
  end
end)

------------------------------------------------------------------------
-- The same, read from the bags. The way above needs the client to say which spell was cast on
-- which item; where it doesn't (WoW Forever: nothing was counted), a Disenchant cast followed by
-- one fewer of a bought item and more materials in the bags is a disenchant all the same.
------------------------------------------------------------------------
local snap, deUntil, deLot, deHeld = nil, 0, nil, {}
local function bagCount(id)
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
  return GetItemCount and GetItemCount(id) or 0
end
local function takeSnap()
  local d = db()
  if not d then return nil end
  local s = {}
  for k in pairs(d.gear) do
    local id = tonumber(k:match("^(%d+):"))
    if id and s[id] == nil then s[id] = bagCount(id) end
  end
  for _, m in ipairs(LG.Mats()) do s[m] = bagCount(m) end
  return s
end
local function flushHeld(lotID)
  for m, n in pairs(deHeld) do received(lotID or 0, m, n) end
  deHeld = {}
end
local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  return GetSpellInfo and (GetSpellInfo(id)) or nil
end
function LG.DisenchantName() return spellName(LG.DISENCHANT) or "Disenchant" end
NW.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit ~= "player" or not active() or type(spellID) ~= "number" then return end
  if issecretvalue and issecretvalue(spellID) then return end
  local name = spellName(spellID)
  if spellID ~= LG.DISENCHANT and name ~= LG.DisenchantName() and name ~= "Disenchant" then return end
  local d = db()
  local p = d and d.pend
  if p and p.stage == "done" and now() - p.t <= 2 then return end -- (counted above, with its loot window)
  if next(deHeld) then flushHeld(deLot) end
  deUntil, deLot = clock() + 8, nil
  snap = snap or takeSnap()
end)
local lostHeld, lostT = {}, 0
NW.On("BAG_UPDATE_DELAYED", function()
  if not active() then return end
  local d = db()
  if not d then return end
  local cur = takeSnap()
  local p = d.pend
  -- (the cast on a known item is counted above, with its loot window)
  if p and p.link and now() - (p.t or 0) <= 10 then snap = cur return end
  if snap and cur then
    local t = clock()
    local inWin = t <= deUntil
    local lost, gains
    for id, was in pairs(snap) do
      local is = cur[id]
      if is and is < was and not isMat(id) then lost = lost or {}; lost[id] = was - is end
    end
    for _, m in ipairs(LG.Mats()) do
      local inc = (cur[m] or 0) - (snap[m] or cur[m] or 0)
      if inc > 0 then gains = gains or {}; gains[m] = inc end
    end
    if next(lostHeld) and t - lostT > 6 then lostHeld = {} end -- (sold, mailed, banked: not a disenchant)
    local any = false
    local function book(list)
      for id, n in pairs(list) do
        for _ = 1, n do deLot = LG.BookDisenchant(id, nil, true).id end
      end
      any = true
    end
    if lost then
      if inWin or gains then book(lost)
      else
        -- no cast seen: a bought item went; if materials follow, it was disenchanted
        for id, n in pairs(lost) do lostHeld[id] = (lostHeld[id] or 0) + n end
        lostT = t
      end
    end
    if gains and (inWin or any or next(lostHeld)) then
      if next(lostHeld) then
        book(lostHeld)
        lostHeld = {}
        deUntil = t + 3 -- (the rest of its loot)
      end
      for m, inc in pairs(gains) do deHeld[m] = (deHeld[m] or 0) + inc end
      any = true
    end
    if deLot and next(deHeld) then flushHeld(deLot) end
    if not any and next(deHeld) and not inWin then
      -- materials after a Disenchant, and no bought item went: not a lot's
      flushHeld(deLot)
      any = true
    end
    if any then changed() end
  end
  snap = cur
end)

-- The next disenchanting material in the bags (for the auction house's Sell button): after the
-- one last offered, so each click moves on. bag, slot, id, how many kinds
function LG.NextMat(after)
  local info = C_Container and C_Container.GetContainerItemInfo
  local nslots = C_Container and C_Container.GetContainerNumSlots
  if not (info and nslots) then return nil end
  local at, order = {}, {}
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, nslots(bag) or 0 do
      local ok, it = pcall(info, bag, slot)
      if ok and type(it) == "table" and it.itemID and not it.isLocked and not it.isBound and isMat(it.itemID) and not at[it.itemID] then
        at[it.itemID] = { bag, slot }
        order[#order + 1] = it.itemID
      end
    end
  end
  if #order == 0 then return nil, nil, nil, 0 end
  table.sort(order)
  local pick = order[1]
  for _, id in ipairs(order) do if after and id > after then pick = id break end end
  return at[pick][1], at[pick][2], pick, #order
end

-- The next bought item still in the bags (for the Disenchant button): bag, slot, link, how many
function LG.NextGear(lotID)
  local d = db()
  local info = C_Container and C_Container.GetContainerItemInfo
  local nslots = C_Container and C_Container.GetContainerNumSlots
  if not (d and info and nslots) then return nil end
  local want = {}
  for k, q in pairs(d.gear) do
    local id = tonumber(k:match("^(%d+):"))
    for i = 1, #q, 3 do if id and (not lotID or q[i] == lotID) then want[id] = (want[id] or 0) + q[i + 2] end end
  end
  local open = LG.OpenLot()
  local owners = bagOwners()
  local bag1, slot1, link1, n = nil, nil, nil, 0
  local bagManual, slotManual, linkManual, guidManual
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, nslots(bag) or 0 do
      local ok, it = pcall(info, bag, slot)
      local guid = ok and type(it) == "table" and next(owners) and bagGUID(bag, slot, it)
      local owner = guid and owners[guid]
      if owner then
        local _, entry = findBagGear(owner, guid)
        if owner == open and (not lotID or lotID == open.id) and entry.id == it.itemID
          and not it.isLocked and it.hyperlink then
          n = n + 1
          if not bagManual then bagManual, slotManual, linkManual, guidManual = bag, slot, it.hyperlink, guid end
        end
      elseif ok and type(it) == "table" and it.itemID and (want[it.itemID] or 0) > 0 and not it.isLocked then
        local c = math.min(want[it.itemID], it.stackCount or 1)
        want[it.itemID] = want[it.itemID] - c
        n = n + c
        if not bag1 then bag1, slot1, link1 = bag, slot, it.hyperlink end
      end
    end
  end
  if bagManual then return bagManual, slotManual, linkManual, n, guidManual end
  return bag1, slot1, link1, n
end

-- What a lot bought, newest last: { { id, price, done }, ... }
function LG.Buys(lotID)
  local out = {}
  local l = lotByID(lotID)
  for i = 1, #(l and l.buys or {}), 3 do out[#out + 1] = { l.buys[i], l.buys[i + 1], l.buys[i + 2] == 1 } end
  return out
end

------------------------------------------------------------------------
-- Posting (the auction house's own calls, watched after they're made)
------------------------------------------------------------------------
local pendingPosts = {} -- posted, waiting for the auction house to confirm: { m, q, u, dep, at, name }

local function locID(loc)
  if not loc then return nil end
  if C_Item and C_Item.GetItemID then
    local ok, id = pcall(C_Item.GetItemID, loc)
    if ok and id then return id end
  end
  if type(loc) == "table" and loc.GetBagAndSlot then
    local ok, bag, slot = pcall(loc.GetBagAndSlot, loc)
    if ok and bag then return LG.ParseLink(slotLink(bag, slot)) end
  end
end

-- a post the auction house took: materials leave the queue (FIFO) into it
local function addPost(m, q, u, dep, aid)
  local d = db()
  local s, short = qTake(d.stock[m] or {}, q)
  if short > 0 then qPush(s, 0, short) end
  local post = { m = m, q = q, u = u, dep = dep or 0, t = now(), aid = aid, left = q, out = 0, sold = 0, s = s, name = nameOf(m) }
  -- the deposit and the listed value, shared out by units
  local depLeft = post.dep
  for i = 1, #s, 2 do
    local lot = lotByID(s[i])
    local n = s[i + 1]
    local share = (i + 2 > #s) and depLeft or floor(post.dep * n / q)
    depLeft = depLeft - share
    lot.posted[m] = (lot.posted[m] or 0) + n
    lot.postVal = lot.postVal + n * u
    lot.dep = lot.dep + share
  end
  d.posts[#d.posts + 1] = post
  while #d.posts > LG.MAX_POSTS do table.remove(d.posts, 1) end
  changed()
  return post
end
LG.AddPost = addPost

local function queuePost(m, q, u, dep)
  if not active() or not (m and isMat(m) and q and q > 0 and u) then return end
  if not db() then return end
  -- (posting asks again before it confirms: the same post seen twice is one)
  for _, p in ipairs(pendingPosts) do
    if p.m == m and p.q == q and p.u == u and clock() - p.at < 10 then p.at = clock() return end
  end
  pendingPosts[#pendingPosts + 1] = { m = m, q = q, u = floor(u), dep = dep, at = clock() }
  if not LG.can.created then
    local p = table.remove(pendingPosts, 1)
    addPost(p.m, p.q, p.u, p.dep)
  end
end

local function deposit(fn, ...)
  local AH = C_AuctionHouse
  if not (AH and AH[fn]) then return nil end
  local ok, v = pcall(AH[fn], ...)
  if ok and type(v) == "number" then return v end
end

local function hookAH()
  local AH = C_AuctionHouse
  if not AH or LG.ahHooked then return end
  LG.ahHooked = true
  -- buying: the auction's link and price as the bid goes in; counted when the purchase completes
  if AH.PlaceBid then
    LG.can.buy = true
    hooksecurefunc(AH, "PlaceBid", function(auctionID, bid)
      if LG.off then return end
      local info = AH.GetAuctionInfoByID and AH.GetAuctionInfoByID(auctionID)
      local link = info and info.itemLink
      if not link and info and info.itemKey then link = ("item:%d::::::%d"):format(info.itemKey.itemID, info.itemKey.itemSuffix or 0) end
      if not link then return end
      bid = tonumber(bid) or 0
      -- (no purchase event on this client: a buyout counts as the bid goes in)
      if not LG.can.purchaseEvent then
        if info.buyoutAmount == nil or bid >= info.buyoutAmount then LG.Bought(link, bid, "ah") end
        return
      end
      LG.bids = LG.bids or {}
      LG.bids[auctionID] = { link = link, bid = bid, buyout = info.buyoutAmount, at = clock() }
    end)
  end
  if AH.PostCommodity then
    LG.can.post = true
    local function onPost(loc, duration, quantity, unitPrice)
      local id = locID(loc)
      queuePost(id, tonumber(quantity), tonumber(unitPrice), id and deposit("CalculateCommodityDeposit", id, duration, quantity))
    end
    hooksecurefunc(AH, "PostCommodity", onPost)
    if AH.ConfirmPostCommodity then hooksecurefunc(AH, "ConfirmPostCommodity", onPost) end
  end
  if AH.PostItem then
    local function onPost(loc, duration, quantity, bid, buyout)
      local id = locID(loc)
      quantity = tonumber(quantity) or 1
      local price = tonumber(buyout) or tonumber(bid)
      queuePost(id, quantity, price and price / quantity, deposit("CalculateItemDeposit", loc, duration, quantity))
    end
    hooksecurefunc(AH, "PostItem", onPost)
    if AH.ConfirmPostItem then hooksecurefunc(AH, "ConfirmPostItem", onPost) end
  end
  if AH.CancelAuction then
    hooksecurefunc(AH, "CancelAuction", function(aid) LG.Ended(aid, "cancel") end)
  end
end

-- the classic auction house's calls, where the client has those instead
local function hookLegacy()
  if LG.legacyHooked or (C_AuctionHouse and C_AuctionHouse.PlaceBid) then return end
  if PlaceAuctionBid and GetAuctionItemLink and GetAuctionItemInfo then
    LG.legacyHooked = true
    LG.can.buy = true
    hooksecurefunc("PlaceAuctionBid", function(kind, index, bid)
      if LG.off then return end
      local link = GetAuctionItemLink(kind, index)
      local buyout = select(10, GetAuctionItemInfo(kind, index))
      -- a buyout: bought now; a bid: counted if it wins (its mail)
      if link and buyout and buyout > 0 and (tonumber(bid) or 0) >= buyout then LG.Bought(link, buyout, "ah") end
    end)
  end
  if PostAuction and GetAuctionSellItemInfo then
    LG.legacyHooked = true
    LG.can.post = true
    hooksecurefunc("PostAuction", function(minBid, buyout, runTime, stackSize, numStacks)
      local _, _, count, _, _, _, _, _, _, itemID = GetAuctionSellItemInfo()
      stackSize = tonumber(stackSize) or tonumber(count) or 1
      local price = (tonumber(buyout) or 0) > 0 and buyout or minBid
      local dep
      if CalculateAuctionDeposit then
        local ok, v = pcall(CalculateAuctionDeposit, runTime, stackSize, numStacks)
        if ok and type(v) == "number" then dep = v end
      end
      for _ = 1, tonumber(numStacks) or 1 do
        queuePost(itemID, stackSize, price and price / stackSize, dep and floor(dep / (tonumber(numStacks) or 1)) or nil)
      end
    end)
  end
end

LG.can.purchaseEvent = NW.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
  local b = LG.bids and LG.bids[auctionID]
  if not b then return end
  LG.bids[auctionID] = nil
  -- a buyout (the bid met the price): bought now. A plain bid wins later: its mail counts it.
  if b.buyout == nil or b.bid >= b.buyout then LG.Bought(b.link, b.bid, "ah") end
end)
LG.can.created = NW.On("AUCTION_HOUSE_AUCTION_CREATED", function(auctionID)
  local p = table.remove(pendingPosts, 1)
  if p then addPost(p.m, p.q, p.u, p.dep, auctionID) end
end)
NW.On("AUCTION_HOUSE_POST_ERROR", function() table.remove(pendingPosts) end)
NW.On("AUCTION_HOUSE_CLOSED", function()
  -- (a confirmation that never came: not posted)
  pendingPosts = {}
end)

-- an auction ended without selling (expired, cancelled): its units wait in the mail
function LG.Ended(aid, why)
  local d = db()
  if not d or not aid or LG.off then return end
  for _, p in ipairs(d.posts) do
    if p.aid == aid and p.left > 0 then
      p.out = p.out + p.left
      p.left = 0
      changed()
      return true
    end
  end
end
LG.can.expiredEvent = NW.On("AUCTION_HOUSE_AUCTIONS_EXPIRED", function(aid) LG.Ended(aid, "expired") end)
NW.On("AUCTION_CANCELED", function(aid) LG.Ended(aid, "cancel") end)

-- what the auction house lists as yours (Auctions tab): what's up now, per material
NW.On("OWNED_AUCTIONS_UPDATED", function()
  local AH = C_AuctionHouse
  local d = db()
  if not (d and AH and AH.GetOwnedAuctions) then return end
  local ok, list = pcall(AH.GetOwnedAuctions)
  if not ok or type(list) ~= "table" then return end
  local up = {}
  for _, a in ipairs(list) do
    local id = a.itemKey and a.itemKey.itemID
    -- (status 0: still listed; 1: sold, its money in the mail)
    if id and isMat(id) and (a.status or 0) == 0 then up[id] = (up[id] or 0) + (a.quantity or 0) end
  end
  d.owned = { t = now(), up = up }
end)

------------------------------------------------------------------------
-- Sales, expiries and won auctions: the mailbox
------------------------------------------------------------------------
-- What was taken is what's gone between two reads of the open mailbox: a sale's money, an
-- expired auction's units, a won item. Reading the whole inbox each time (not trusting the
-- index a click used) keeps a double click, an "Open All" or mail shifting up counted once.
local inbox -- the last read while the mailbox is open: { money = { [sig] = { n, inv } }, items = { [key] = { n, kind, inv, link } } }

local function subjectPattern(fmt, fallback)
  fmt = type(fmt) == "string" and fmt or fallback
  return "^" .. fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
end

local function readMail()
  local new = { money = {}, items = {} }
  if not (GetInboxNumItems and GetInboxHeaderInfo) then return new end
  local expired = subjectPattern(AUCTION_EXPIRED_MAIL_SUBJECT, "Auction expired: %s")
  local removed = subjectPattern(AUCTION_REMOVED_MAIL_SUBJECT, "Auction cancelled: %s")
  for i = 1, GetInboxNumItems() or 0 do
    local _, _, _, subject, money, _, _, hasItem = GetInboxHeaderInfo(i)
    local inv, kind
    if GetInboxInvoiceInfo then
      local k, itemName, _, bid, buyout, dep, cut, _, _, _, count = GetInboxInvoiceInfo(i)
      if k then inv = { kind = k, name = itemName, bid = bid or 0, buyout = buyout or 0, dep = dep or 0, cut = cut or 0, count = tonumber(count) } end
    end
    if inv then kind = inv.kind
    elseif type(subject) == "string" and (subject:match(expired) or subject:match(removed)) then kind = "back" end
    local sig = tostring(subject) .. (inv and ("|%s|%s|%d|%d|%d|%s"):format(inv.kind, tostring(inv.name), inv.bid, inv.cut, inv.dep, tostring(inv.count)) or "")
    if kind == "seller" and (money or 0) > 0 then
      local e = new.money[sig] or { n = 0, inv = inv }
      e.n = e.n + 1
      new.money[sig] = e
    end
    if hasItem and (kind == "back" or kind == "buyer") and GetInboxItemLink then
      for a = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        local link = GetInboxItemLink(i, a)
        if link then
          -- (name, itemID, texture, count, quality, canUse)
          local n = GetInboxItem and tonumber((select(4, GetInboxItem(i, a)))) or 1
          local key = sig .. "|" .. link
          local e = new.items[key] or { n = 0, kind = kind, inv = inv, link = link }
          e.n = e.n + n
          new.items[key] = e
        end
      end
    end
  end
  return new
end

local function readInbox()
  if LG.off then return end
  local new = readMail()
  local old = inbox
  inbox = new
  if not (old and active() and db()) then return end
  for sig, e in pairs(old.money) do
    local gone = e.n - (new.money[sig] and new.money[sig].n or 0)
    for _ = 1, gone do
      L.soldMsg = math.max(0, L.soldMsg - 1)
      LG.Sold(e.inv.name, e.inv.count, e.inv.bid, e.inv.cut, e.inv.dep)
    end
  end
  for key, e in pairs(old.items) do
    local gone = e.n - (new.items[key] and new.items[key].n or 0)
    if gone > 0 then
      if e.kind == "back" then
        local id = LG.ParseLink(e.link)
        if isMat(id) then LG.Returned(id, gone) end
      elseif e.kind == "buyer" then
        for _ = 1, gone do
          local w = L.waitMail[e.inv.name]
          if w and w > 0 then L.waitMail[e.inv.name] = w > 1 and w - 1 or nil -- (a buyout already counted)
          else LG.Bought(e.link, e.inv.bid, "won") end
        end
      end
    end
  end
end
LG.can.mail = NW.On("MAIL_INBOX_UPDATE", readInbox)
NW.On("MAIL_SHOW", function() LG.mailOpen = true; inbox = nil; readInbox() end)
NW.On("MAIL_CLOSED", function() readInbox(); LG.mailOpen = false; inbox = nil end)

local function matByName(name)
  if not name then return nil end
  for _, m in ipairs(LG.Mats()) do if nameOf(m) == name then return m end end
end

-- a sale's invoice (its money taken): exact figures
function LG.Sold(name, count, gross, cut, depBack, estimated)
  local d = db()
  if not d then return end
  local m = matByName(name)
  if not m then return end
  -- which of our posts: one whose price makes the sale's total, else the oldest still up
  local post
  for _, p in ipairs(d.posts) do
    if p.m == m and p.left > 0 and count and p.u * count == gross then post = p break end
  end
  if not post then for _, p in ipairs(d.posts) do if p.m == m and p.left > 0 then post = p break end end end
  -- (its invoice taken after the auction ended: the units it ended with included the sold ones)
  local ended = false
  if not post then for _, p in ipairs(d.posts) do if p.m == m and p.out > 0 then post, ended = p, true break end end end
  if not post then
    -- posted while Nodewalker didn't see it
    local un = d.un
    un.sold[m] = (un.sold[m] or 0) + (count or 1)
    un.soldN = un.soldN + (count or 1)
    un.gross, un.cut, un.depBack = un.gross + gross, un.cut + cut, un.depBack + depBack
    if estimated then un.est = un.est + (count or 1) end
    changed()
    return
  end
  if not count or count <= 0 then count = math.max(1, floor(gross / math.max(1, post.u) + 0.5)) end
  local c = math.min(count, ended and post.out or post.left)
  local s, short = qTake(post.s, c)
  if short > 0 then qPush(s, 0, short) end
  if count > c then qPush(s, 0, count - c) end -- (more than we saw posted: untracked)
  if ended then post.out = post.out - c else post.left = post.left - c end
  post.sold = post.sold + c
  local g0, c0, d0 = gross, cut, depBack
  for i = 1, #s, 2 do
    local lot = lotByID(s[i])
    local n = s[i + 1]
    local last = i + 2 > #s
    local g = last and g0 or floor(gross * n / count)
    local k = last and c0 or floor(cut * n / count)
    local b = last and d0 or floor(depBack * n / count)
    g0, c0, d0 = g0 - g, c0 - k, d0 - b
    lot.sold[m] = (lot.sold[m] or 0) + n
    lot.soldN = lot.soldN + n
    lot.gross, lot.cut, lot.depBack = lot.gross + g, lot.cut + k, lot.depBack + b
    if estimated then lot.est = lot.est + n end
  end
  if post.left == 0 and post.out == 0 then
    for i, p in ipairs(d.posts) do if p == post then table.remove(d.posts, i) break end end
  end
  changed()
end

-- expired or cancelled materials taken from the mail: back to the front of the queue
function LG.Returned(m, n)
  local d = db()
  if not (d and m and n and n > 0) then return end
  local left = n
  -- posts already known to have ended first, then any still thought up (the expiry wasn't seen)
  for pass = 1, 2 do
    for _, p in ipairs(d.posts) do
      if left <= 0 then break end
      if p.m == m and ((pass == 1 and p.out > 0) or (pass == 2 and p.left > 0)) then
        local c = math.min(left, pass == 1 and p.out or p.left)
        if pass == 1 then p.out = p.out - c else p.left = p.left - c end
        local s, short = qTake(p.s, c)
        if short > 0 then qPush(s, 0, short) end
        local q = d.stock[m] or {}
        d.stock[m] = q
        -- (front: they were received before anything still queued)
        for i = #s - 1, 1, -2 do
          qPushFront(q, s[i], s[i + 1])
          local lot = lotByID(s[i])
          lot.ret[m] = (lot.ret[m] or 0) + s[i + 1]
        end
        left = left - c
      end
    end
  end
  for i = #d.posts, 1, -1 do
    local p = d.posts[i]
    if p.left == 0 and p.out == 0 then table.remove(d.posts, i) end
  end
  if left > 0 then d.un.ret[m] = (d.un.ret[m] or 0) + left end
  changed()
end

local function hookMail()
  LG.can.invoice = GetInboxInvoiceInfo ~= nil and GetInboxNumItems ~= nil
end

-- the system messages: a sale as it happens (the invoice follows in the mail)
local soldPat, expiredPat
NW.On("CHAT_MSG_SYSTEM", function(text)
  if not active() or type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return end
  local d = db()
  if not d then return end
  soldPat = soldPat or subjectPattern(ERR_AUCTION_SOLD_S, "A buyer has been found for your auction of %s.")
  local name = text:match(soldPat)
  if name then
    if LG.can.invoice then
      d.soldMsg = d.soldMsg + 1 -- (counted when its invoice's money is taken)
      changed()
    else
      -- no invoices on this client: the post's listed price, marked as estimated
      local m = matByName(name)
      for _, p in ipairs(d.posts) do
        if p.m == m and p.left > 0 then
          local g = p.u * p.left
          LG.Sold(name, p.left, g, floor(g * LG.CUT + 0.5), floor(p.dep * p.left / p.q), true)
          break
        end
      end
    end
    return
  end
  -- (an expiry: the event says which auction; the message only names the item)
  if LG.can.expiredEvent then return end
  expiredPat = expiredPat or subjectPattern(ERR_AUCTION_EXPIRED_S, "Your auction of %s has expired.")
  name = text:match(expiredPat)
  if name then
    local m = matByName(name)
    for _, p in ipairs(d.posts) do
      if p.m == m and p.left > 0 then p.out = p.out + p.left; p.left = 0; changed() break end
    end
  end
end)

------------------------------------------------------------------------
-- Reconciling with your bags: queued materials you no longer have were used or moved
------------------------------------------------------------------------
function LG.Reconcile(force)
  local d = db()
  if not d or LG.off then return end
  expirePend()
  if not force then
    if d.pend or #pendingPosts > 0 or LG.mailOpen then return end
    if now() - (d.changedAt or 0) < LG.SETTLE then return end
  end
  for m, q in pairs(d.stock) do
    local s = qSum(q)
    local have = NW.ItemCount and NW.ItemCount(m) or 0
    if s > have then
      local gone = qTake(q, s - have)
      for i = 1, #gone, 2 do
        local lot = lotByID(gone[i])
        lot.used[m] = (lot.used[m] or 0) + gone[i + 1]
      end
    end
    if #q == 0 then d.stock[m] = nil end
  end
end

------------------------------------------------------------------------
-- The figures a page shows: one lot (by ID), or every lot together (nil)
------------------------------------------------------------------------
local function auction(id)
  local p = NW.AuctionPrice and NW.AuctionPrice(id)
  return (type(p) == "number" and p > 0) and p or nil
end

function LG.Summary(lotID)
  local d = db()
  local s = { bought = 0, added = 0, paid = 0, de = 0, deCost = 0, miss = 0, posted = 0, postVal = 0, dep = 0, soldN = 0, gross = 0, cut = 0,
    depBack = 0, est = 0, ret = 0, used = 0, onAH = 0, onAHVal = 0, out = 0, inBags = 0, inBagsVal = 0, gearLeft = 0, gearVal = 0,
    mats = {}, unknown = false, lots = 0, open = 0 }
  if not d then return s end
  local live = {}
  for _, l in ipairs(d.lots) do live[l.id] = true end
  -- (a deleted lot's leftovers are untracked)
  local function want(id)
    if lotID == nil then return live[id] == true end
    if lotID == 0 then return not live[id] end
    return id == lotID
  end
  local byMat = {}
  local function mat(m)
    local e = byMat[m]
    if not e then
      e = { id = m, got = 0, exp = 0, sold = 0, onAH = 0, out = 0, inBags = 0, used = 0, ret = 0, posted = 0, price = auction(m) }
      byMat[m] = e
      s.mats[#s.mats + 1] = e
    end
    return e
  end
  local list = {}
  if lotID == 0 then list = { d.un } elseif lotID then list = { lotByID(lotID) } else list = d.lots end
  for _, l in ipairs(list) do
    if l.id ~= 0 or lotID == 0 then
      s.lots = s.lots + 1
      if not l.closed and l.id ~= 0 then s.open = s.open + 1 end
      for _, k in ipairs({ "bought", "paid", "de", "deCost", "miss", "postVal", "dep", "soldN", "gross", "cut", "depBack", "est" }) do
        s[k] = s[k] + (l[k] or 0)
      end
      for m, n in pairs(l.got) do mat(m).got = mat(m).got + n end
      for m, n in pairs(l.exp) do mat(m).exp = mat(m).exp + n / 100 end
      for m, n in pairs(l.sold) do mat(m).sold = mat(m).sold + n end
      for m, n in pairs(l.posted) do mat(m).posted = mat(m).posted + n; s.posted = s.posted + n end
      for m, n in pairs(l.ret) do mat(m).ret = mat(m).ret + n; s.ret = s.ret + n end
      for m, n in pairs(l.used) do mat(m).used = mat(m).used + n; s.used = s.used + n end
    end
  end
  -- up now (at the price you listed, less the cut, plus the deposit back) and waiting in the mail
  for _, p in ipairs(d.posts) do
    local unsold = p.left + p.out
    if unsold > 0 then
      -- (the post's remaining slices are its unsold units, oldest first: the listed ones first)
      local listed = p.left
      for i = 1, #p.s, 2 do
        if want(p.s[i]) then
          local n = p.s[i + 1]
          local e = mat(p.m)
          local up = math.min(n, listed)
          e.onAH = e.onAH + up
          e.out = e.out + (n - up)
          s.onAH = s.onAH + up
          s.out = s.out + (n - up)
          s.onAHVal = s.onAHVal + floor(up * p.u * (1 - LG.CUT) + p.dep * up / p.q)
          if (n - up) > 0 then
            -- (expired or cancelled: valued as materials again)
            if e.price then s.inBagsVal = s.inBagsVal + floor((n - up) * e.price * (1 - LG.CUT)) else s.unknown = true end
          end
        end
        listed = math.max(0, listed - p.s[i + 1])
      end
    end
  end
  for m, q in pairs(d.stock) do
    for i = 1, #q, 2 do
      if want(q[i]) then
        local e = mat(m)
        e.inBags = e.inBags + q[i + 1]
        s.inBags = s.inBags + q[i + 1]
        if e.price then s.inBagsVal = s.inBagsVal + floor(q[i + 1] * e.price * (1 - LG.CUT)) else s.unknown = true end
      end
    end
  end
  -- not disenchanted yet: what disenchanting it should give, at today's prices
  local deMemo = {}
  for _, lot in ipairs(list) do
    local queue = lot.bagGear or {}
    s.added = s.added + #queue + (lot.bagDone or 0)
    for _, item in ipairs(queue) do
      s.gearLeft = s.gearLeft + 1
      local value = deMemo[item.id]
      if value == nil then
        value = NW.DisenchantValue and NW.DisenchantValue(item.id) or false
        deMemo[item.id] = value
      end
      if value then s.gearVal = s.gearVal + floor(value * (1 - LG.CUT)) else s.unknown = true end
    end
  end
  for k, q in pairs(d.gear) do
    local id = tonumber(k:match("^(%d+)"))
    for i = 1, #q, 3 do
      if want(q[i]) then
        s.gearLeft = s.gearLeft + q[i + 2]
        local v = id and deMemo[id]
        if v == nil then
          v = id and NW.DisenchantValue and NW.DisenchantValue(id) or false
          deMemo[id] = v
        end
        if v then s.gearVal = s.gearVal + floor(q[i + 2] * v * (1 - LG.CUT)) else s.unknown = true end
      end
    end
  end
  for _, e in ipairs(s.mats) do
    e.exp = floor(e.exp + 0.5)
    e.value = e.price and floor(e.got * e.price) or nil
  end
  table.sort(s.mats, function(a, b)
    if (a.value or -1) ~= (b.value or -1) then return (a.value or -1) > (b.value or -1) end
    return a.id < b.id
  end)
  s.avg = s.bought > 0 and floor(s.paid / s.bought) or 0
  s.net = s.gross - s.cut + s.depBack
  s.spent = s.paid + s.dep
  s.profit = s.net - s.spent
  s.unsold = s.onAHVal + s.inBagsVal + s.gearVal
  s.expected = s.profit + s.unsold
  s.margin = s.spent > 0 and floor(s.expected * 100 / s.spent + (s.expected >= 0 and 0.5 or -0.5)) or nil
  return s
end

-- profit so far of one lot (by ID) or every lot (nil), from its running totals: cheap enough for list rows
function LG.Profit(lotID)
  local d = db()
  if not d then return 0 end
  local p = 0
  for _, l in ipairs(lotID and { lotByID(lotID) } or d.lots) do
    p = p + l.gross - l.cut + l.depBack - l.paid - l.dep
  end
  return p
end

-- Things the ledger couldn't match, for the page's notes
function LG.Notes()
  local d = db()
  local out = {}
  if not d then return out end
  if d.soldMsg > 0 then out[#out + 1] = { "mail", d.soldMsg } end
  -- listed on the auction house beyond what we saw posted
  if d.owned then
    local mine = {}
    for _, p in ipairs(d.posts) do mine[p.m] = (mine[p.m] or 0) + p.left end
    local extra = 0
    for m, n in pairs(d.owned.up) do if n > (mine[m] or 0) then extra = extra + n - (mine[m] or 0) end end
    if extra > 0 then out[#out + 1] = { "owned", extra } end
  end
  return out
end

-- what this client doesn't let the ledger see
function LG.Missing()
  local out = {}
  if not LG.can.buy then out[#out + 1] = "Purchases" end
  if not LG.can.post then out[#out + 1] = "Posting" end
  if not LG.can.invoice then out[#out + 1] = "Sales (estimated)" end
  if not LG.can.loot and not LG.can.lootMsg then out[#out + 1] = "Disenchant loot" end
  return out
end

function LG.Lots()
  local d = db()
  return d and d.lots or {}
end

------------------------------------------------------------------------
-- Start: hooks once the game's calls exist; only a character with Enchanting keeps a ledger
------------------------------------------------------------------------
local function install()
  if LG.installed then return end
  LG.installed = true
  hookAH()
  hookLegacy()
  hookMail()
  if C_Container and C_Container.UseContainerItem then
    hooksecurefunc(C_Container, "UseContainerItem", aimBagSlot)
  end
  if UseContainerItem then hooksecurefunc("UseContainerItem", aimBagSlot) end
  if SpellTargetItem then
    hooksecurefunc("SpellTargetItem", function(item)
      if type(item) == "string" and item:find("item:", 1, true) then aimed(item)
      elseif item then local _, link = NW.ItemInfo(item); aimed(link) end
    end)
  end
  LG.can.target = (C_Container and C_Container.UseContainerItem or UseContainerItem) ~= nil
  LG.can.lootMsg = not LG.can.loot and true or nil
  -- a disenchant that finished before a reload: its loot may still come
  local d = db()
  if d and d.pend and (d.pend.stage ~= "done" or now() - d.pend.t > LG.LOOT_WINDOW) then
    if d.pend.stage == "done" then lotByID(d.pend.lot).miss = lotByID(d.pend.lot).miss + 1 end
    d.pend = nil
  end
end
table.insert(NW.OnLoad, function() pcall(install) end)
-- (the auction house's calls, where they only exist once it has opened)
NW.On("AUCTION_HOUSE_SHOW", function() pcall(hookAH); pcall(hookLegacy) end)
