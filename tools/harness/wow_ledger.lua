------------------------------------------------------------------------
-- wow_ledger.lua: what the disenchanting ledger watches, scriptable. Global LM.
--   the auction house (the modern C_AuctionHouse: buyouts, commodity posts, owned auctions,
--   expiries, cancels), the mailbox with invoices, the Disenchant cast and its loot window,
--   the system and loot messages.
-- Load it from a test file (dofile(HARNESS_DIR .. "/wow_ledger.lua")), then LM.setup{...}
-- BEFORE SC.load(): the addon hooks these calls when it loads.
--
-- Assumptions (the real client is not known here; each is listed in reports/ledger-design.md):
--   * a buyout fires AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID) at once and mails the item
--     ("Auction won: %s", a "buyer" invoice) right away;
--   * a commodity post takes the units out of the bags and fires AUCTION_HOUSE_AUCTION_CREATED;
--   * a sale mails a "seller" invoice: bid = units x price, consignment = 5% (rounded down),
--     deposit = the post's deposit for those units; the header's money = bid - cut + deposit;
--     GetInboxInvoiceInfo's 11th return is the count;
--   * an expired or cancelled auction mails its units back ("Auction expired: %s");
--   * Disenchant: the bag click (C_Container.UseContainerItem while SpellIsTargeting()), the
--     target locked, UNIT_SPELLCAST_SENT(unit, target, castGUID, 13262), SUCCEEDED 3 s later,
--     the item gone, then LOOT_READY and LOOT_OPENED with the materials.
------------------------------------------------------------------------
local WOW = WOW
local G = _G
local LM = {}
_G.LM = LM
local floor = math.floor
local function def(k, v) rawset(G, k, v) end

LM.DE_SPELL = 13262
LM.MATS = {
  [10940] = { "Strange Dust", 1 }, [11083] = { "Soul Dust", 1 }, [11137] = { "Vision Dust", 1 }, [11176] = { "Dream Dust", 1 },
  [16204] = { "Illusion Dust", 1 }, [10938] = { "Lesser Magic Essence", 2 }, [10939] = { "Greater Magic Essence", 2 },
  [10998] = { "Lesser Astral Essence", 2 }, [11082] = { "Greater Astral Essence", 2 }, [11134] = { "Lesser Mystic Essence", 2 },
  [11135] = { "Greater Mystic Essence", 2 }, [11174] = { "Lesser Nether Essence", 2 }, [11175] = { "Greater Nether Essence", 2 },
  [16202] = { "Lesser Eternal Essence", 2 }, [16203] = { "Greater Eternal Essence", 2 }, [10978] = { "Small Glimmering Shard", 3 },
  [11084] = { "Large Glimmering Shard", 3 }, [11138] = { "Small Glowing Shard", 3 }, [11139] = { "Large Glowing Shard", 3 },
  [11177] = { "Small Radiant Shard", 3 }, [11178] = { "Large Radiant Shard", 3 }, [14343] = { "Small Brilliant Shard", 3 },
  [14344] = { "Large Brilliant Shard", 3 }, [20725] = { "Nexus Crystal", 4 },
}
local QHEX = { [0] = "ff9d9d9d", "ffffffff", "ff1eff00", "ff0070dd", "ffa335ee" }

-- LM.setup{ no = { "GetInboxInvoiceInfo", ... }, noEvents = { "AUCTION_HOUSE_AUCTION_CREATED", ... }, confirm = true }
--   no:       calls the client lacks (left undefined: the addon's "not tracked" path)
--   noEvents: events the client lacks (RegisterEvent raises for them)
--   confirm:  PostCommodity asks for a confirmation (returns true; only ConfirmPostCommodity posts)
function LM.setup(opts)
  opts = opts or {}
  WOW.L = { auctions = {}, nextAID = 5000, owned = {}, inbox = {}, loot = {}, targeting = false, slotLink = {}, suffix = {},
    opts = opts, casts = 0, mailOpen = false }
  local no = {}
  for _, k in ipairs(opts.no or {}) do no[k] = true end
  LM.no = no
  if opts.noEvents then
    WOW.unknownEvents = WOW.unknownEvents or {}
    for _, e in ipairs(opts.noEvents) do WOW.unknownEvents[e] = true end
  end
  for id, m in pairs(LM.MATS) do
    WOW.items[id] = { name = m[1], quality = m[2], icon = 132857, ilvl = 1, type = "Trade Goods", subType = "Enchanting", equipLoc = "",
      stack = id == 20725 and 20 or (m[2] == 2 and 10 or 20), sell = 0, classID = 7, subclassID = 12, bind = 0 }
  end
  LM.install()
end

-- gear: LM.gear(id, name, ilvl[, quality, classID, subclassID])
function LM.gear(id, name, ilvl, quality, classID, subclassID)
  WOW.items[id] = { name = name, quality = quality or 2, icon = 135274, ilvl = ilvl, type = classID == 4 and "Armor" or "Weapon",
    subType = "Swords", equipLoc = "INVTYPE_WEAPON", stack = 1, sell = ilvl * 100, classID = classID or 2, subclassID = subclassID or 7, bind = 2 }
end
-- an item's link, with a suffix ID when it has one ("of the Bear")
function LM.link(id, suffix)
  local it = WOW.itemRec(id)
  suffix = suffix or 0
  return ("|c%s|Hitem:%d::::::%s::60:::::::::|h[%s]|h|r"):format(QHEX[it.quality] or "ffffffff", id, suffix ~= 0 and tostring(suffix) or "", it.name)
end
function LM.name(id) return WOW.itemRec(id).name end

------------------------------------------------------------------------
-- The game's calls
------------------------------------------------------------------------
local function mailUpdate() WOW.addTimer(0, function() WOW.fire("MAIL_INBOX_UPDATE") end) end
local function addMail(m)
  local L = WOW.L
  m.daysLeft = 30
  table.insert(L.inbox, 1, m) -- (newest first, as the inbox lists them)
  if L.mailOpen then mailUpdate() end
end
LM.addMail = addMail

-- the bag slot an item is in: bag, slot (the mock lays bags out by item ID)
local function findSlot(id)
  for bag = 0, 4 do
    for slot = 1, 16 do
      if G.C_Container.GetContainerItemID(bag, slot) == id then return bag, slot end
    end
  end
end
LM.findSlot = findSlot

local function itemLocation(bag, slot)
  return { bagID = bag, slotIndex = slot, GetBagAndSlot = function(self) return self.bagID, self.slotIndex end,
    IsValid = function() return true end, IsBagAndSlot = function() return true end }
end
function LM.location(id)
  local bag, slot = findSlot(id)
  if not bag then error("LM.location: none of item " .. tostring(id) .. " in the bags", 2) end
  return itemLocation(bag, slot)
end

function LM.install()
  local L = WOW.L
  local no = LM.no
  local function maybe(name, v) if not no[name] then def(name, v) else def(name, nil) end end
  for k, v in pairs({
    AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s", AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s",
    AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s", AUCTION_WON_MAIL_SUBJECT = "Auction won: %s",
    ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s.", ERR_AUCTION_EXPIRED_S = "Your auction of %s has expired.",
    ATTACHMENTS_MAX_RECEIVE = 16, DELETE = "Delete",
  }) do def(k, v) end

  -- C_Container: the slot's own link (with its suffix), the cast's target locked
  local C = G.C_Container
  local baseLink, baseInfo = C.GetContainerItemLink, C.GetContainerItemInfo
  C.GetContainerItemLink = function(bag, slot)
    local over = L.slotLink[bag .. ":" .. slot]
    if over and C.GetContainerItemID(bag, slot) == over.id then return over.link end
    return baseLink(bag, slot)
  end
  C.GetContainerItemInfo = function(bag, slot)
    local info = baseInfo(bag, slot)
    if info then
      info.hyperlink = C.GetContainerItemLink(bag, slot)
      info.isLocked = L.locked == bag .. ":" .. slot
    end
    return info
  end
  def("GetContainerItemLink", C.GetContainerItemLink)
  rawset(G.C_Item, "GetItemID", function(loc)
    if type(loc) ~= "table" or not loc.GetBagAndSlot then return nil end
    return C.GetContainerItemID(loc:GetBagAndSlot())
  end)
  maybe("SpellIsTargeting", function() return L.targeting end)
  maybe("SpellTargetItem", function() end)
  if no.UseContainerItem then C.UseContainerItem = nil end

  -- the loot window
  maybe("GetNumLootItems", function() return #L.loot end)
  maybe("GetLootSlotLink", function(i) local e = L.loot[i] return e and LM.link(e[1]) end)
  maybe("GetLootSlotInfo", function(i)
    local e = L.loot[i]
    if not e then return nil end
    local it = WOW.itemRec(e[1])
    return it.icon, it.name, e[2], nil, it.quality, false, false, nil, true
  end)

  -- the auction house
  if not no.C_AuctionHouse then
    local AH = {}
    AH.GetAuctionInfoByID = function(aid)
      local a = L.auctions[aid]
      if not a then return nil end
      return { itemKey = { itemID = a.id, itemLevel = 0, itemSuffix = a.suffix or 0, battlePetSpeciesID = 0 }, itemLink = a.link,
        buyoutAmount = a.buyout, bidAmount = nil, minBid = a.buyout }
    end
    AH.PlaceBid = function(aid, bid)
      local a = L.auctions[aid]
      if not a or (WOW.char.money or 0) < bid then
        WOW.addTimer(0, function() WOW.fire("AUCTION_HOUSE_SHOW_ERROR", 1) end)
        return
      end
      WOW.char.money = WOW.char.money - bid
      if bid >= a.buyout then
        -- (the server answers a moment later: the auction's info is still there right after the call)
        WOW.addTimer(0, function()
          L.auctions[aid] = nil
          WOW.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", aid)
          addMail({ sender = "Auction House", subject = G.AUCTION_WON_MAIL_SUBJECT:format(a.name), money = 0,
            invoice = { kind = "buyer", name = a.name, player = "Seller", bid = bid, buyout = a.buyout, dep = 0, cut = 0 },
            items = { { id = a.id, n = 1, link = a.link } } })
        end)
      else
        WOW.addTimer(0, function() WOW.fire("BID_ADDED", aid) end)
      end
    end
    AH.CalculateCommodityDeposit = function(id, dur, q) return floor(q * 20 * (dur or 1)) end
    AH.CalculateItemDeposit = function(loc, dur, q) return floor((q or 1) * 30 * (dur or 1)) end
    local function post(loc, dur, q, unit, kind)
      local id = G.C_Item.GetItemID(loc)
      if not id or (WOW.char.bags[id] or 0) < q then
        WOW.addTimer(0, function() WOW.fire("AUCTION_HOUSE_POST_ERROR") end)
        return
      end
      local dep = kind == "item" and AH.CalculateItemDeposit(loc, dur, q) or AH.CalculateCommodityDeposit(id, dur, q)
      local aid = L.nextAID
      L.nextAID = aid + 1
      L.owned[#L.owned + 1] = { auctionID = aid, id = id, q = q, left = q, unit = unit, dep = dep, status = 0 }
      -- (the server answers a moment later: the units leave the bags then)
      WOW.addTimer(0, function()
        WOW.char.money = (WOW.char.money or 0) - dep
        WOW.giveItem(id, -q)
        WOW.fire("AUCTION_HOUSE_AUCTION_CREATED", aid)
      end)
      L.lastPost = aid
      return aid
    end
    AH.PostCommodity = function(loc, dur, q, unit)
      if L.opts.confirm then L.toConfirm = { loc, dur, q, unit } return true end
      post(loc, dur, q, unit)
      return false
    end
    AH.ConfirmPostCommodity = function(loc, dur, q, unit) L.toConfirm = nil; post(loc, dur, q, unit) return true end
    AH.PostItem = function(loc, dur, q, bid, buyout) post(loc, dur, q, (buyout or bid) / q, "item") return false end
    AH.CancelAuction = function(aid)
      for i, a in ipairs(L.owned) do
        if a.auctionID == aid then
          table.remove(L.owned, i)
          WOW.addTimer(0, function()
            WOW.fire("AUCTION_CANCELED", aid)
            addMail({ sender = "Auction House", subject = G.AUCTION_REMOVED_MAIL_SUBJECT:format(LM.name(a.id)), money = 0,
              items = { { id = a.id, n = a.left, link = LM.link(a.id) } } })
          end)
          return
        end
      end
    end
    AH.QueryOwnedAuctions = function() WOW.addTimer(0, function() WOW.fire("OWNED_AUCTIONS_UPDATED") end) end
    AH.GetOwnedAuctions = function()
      local out = {}
      for _, a in ipairs(L.owned) do
        out[#out + 1] = { auctionID = a.auctionID, itemKey = { itemID = a.id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
          itemLink = LM.link(a.id), status = a.status, quantity = a.left, buyoutAmount = a.unit }
      end
      return out
    end
    for _, k in ipairs(L.opts.noAH or {}) do AH[k] = nil end
    def("C_AuctionHouse", AH)
  else
    def("C_AuctionHouse", nil)
  end

  -- the mailbox
  maybe("GetInboxNumItems", function() return #L.inbox, #L.inbox end)
  maybe("GetInboxHeaderInfo", function(i)
    local m = L.inbox[i]
    if not m then return nil end
    local n = 0
    for _ in pairs(m.items or {}) do n = n + 1 end
    return "Interface\\Icons\\INV_Letter_15", nil, m.sender, m.subject, m.money or 0, 0, m.daysLeft, n > 0 and n or nil, false, false, false, false, false
  end)
  maybe("GetInboxInvoiceInfo", function(i)
    local m = L.inbox[i]
    local v = m and m.invoice
    if not v then return nil end
    return v.kind, v.name, v.player or "Buyer", v.bid, v.buyout, v.dep, v.cut, 0, nil, nil, v.count
  end)
  maybe("GetInboxItem", function(i, a)
    local m = L.inbox[i]
    local e = m and m.items and m.items[a]
    if not e then return nil end
    local it = WOW.itemRec(e.id)
    return it.name, e.id, it.icon, e.n, it.quality, true
  end)
  maybe("GetInboxItemLink", function(i, a)
    local m = L.inbox[i]
    local e = m and m.items and m.items[a]
    return e and (e.link or LM.link(e.id)) or nil
  end)
  -- (the server answers a moment later: an emptied mail leaves the list then, with the update)
  local function emptyGone(i)
    local m = L.inbox[i]
    WOW.addTimer(0, function()
      for k, x in ipairs(L.inbox) do
        if x == m and (x.money or 0) == 0 and not next(x.items or {}) then table.remove(L.inbox, k) break end
      end
      WOW.fire("MAIL_INBOX_UPDATE")
    end)
  end
  maybe("TakeInboxMoney", function(i)
    local m = L.inbox[i]
    if not m or (m.money or 0) == 0 then return end
    WOW.char.money = (WOW.char.money or 0) + m.money
    m.money = 0
    emptyGone(i)
  end)
  maybe("TakeInboxItem", function(i, a)
    local m = L.inbox[i]
    local e = m and m.items and m.items[a]
    if not e then return end
    m.items[a] = nil
    WOW.giveItem(e.id, e.n)
    emptyGone(i)
  end)
  maybe("AutoLootMailItem", function(i)
    local m = L.inbox[i]
    if not m then return end
    if (m.money or 0) > 0 then WOW.char.money = (WOW.char.money or 0) + m.money; m.money = 0 end
    for a, e in pairs(m.items or {}) do WOW.giveItem(e.id, e.n); m.items[a] = nil end
    emptyGone(i)
  end)
end

------------------------------------------------------------------------
-- A player's actions and the server's answers
------------------------------------------------------------------------
-- an auction of gear: its ID
function LM.list(id, buyout, suffix)
  local L = WOW.L
  local aid = L.nextAID
  L.nextAID = aid + 1
  L.auctions[aid] = { id = id, buyout = buyout, suffix = suffix, link = LM.link(id, suffix), name = LM.name(id) }
  return aid
end
-- buy it out (what the Buyout button does)
function LM.buyout(aid)
  local a = WOW.L.auctions[aid]
  G.C_AuctionHouse.PlaceBid(aid, a.buyout)
  WOW.settle()
end
-- buy one of item id at a price (listed, then bought out)
function LM.buy(id, price, suffix) LM.buyout(LM.list(id, price, suffix)) end

-- the mailbox: open, take mails (from the top, as "Open All" does), close
function LM.openMail()
  WOW.L.mailOpen = true
  WOW.fire("MAIL_SHOW")
  WOW.fire("MAIL_INBOX_UPDATE")
  WOW.settle()
end
function LM.closeMail()
  WOW.L.mailOpen = false
  WOW.fire("MAIL_CLOSED")
  WOW.settle()
end
-- take n mails (all when n is nil): money and items, one mail at a time, as the client answers
function LM.takeMail(n, how)
  local k = 0
  while #WOW.L.inbox > 0 and (not n or k < n) do
    local m = WOW.L.inbox[1]
    if how == "split" then
      if (m.money or 0) > 0 then G.TakeInboxMoney(1); WOW.settle() end
      m = WOW.L.inbox[1]
      if m then for a in pairs(m.items or {}) do G.TakeInboxItem(1, a); WOW.settle() break end end
      m = WOW.L.inbox[1]
      while m and next(m.items or {}) do local a = next(m.items); G.TakeInboxItem(1, a); WOW.settle(); m = WOW.L.inbox[1] end
    else
      G.AutoLootMailItem(1)
      WOW.settle()
    end
    k = k + 1
  end
end
-- open the mailbox, take everything, close it
function LM.collect(how) LM.openMail(); LM.takeMail(nil, how); LM.closeMail() end

-- post q of a material at a unit price (the Post button: a commodity); its auction ID
function LM.post(id, q, unit, dur)
  local AH = G.C_AuctionHouse
  local loc = LM.location(id)
  local needs = AH.PostCommodity(loc, dur or 1, q, unit)
  if needs then AH.ConfirmPostCommodity(loc, dur or 1, q, unit) end
  WOW.settle()
  return WOW.L.lastPost
end
local function owned(aid)
  for i, a in ipairs(WOW.L.owned) do if a.auctionID == aid then return a, i end end
end
LM.owned = owned
-- n units of an auction sell (all when n is nil): the message now, the invoice in the mail
function LM.sell(aid, n, opts)
  opts = opts or {}
  local a, i = owned(aid)
  if not a then error("LM.sell: no auction " .. tostring(aid), 2) end
  n = n or a.left
  a.left = a.left - n
  if a.left == 0 then table.remove(WOW.L.owned, i) end
  local gross = n * a.unit
  local cut = floor(gross * 0.05)
  local depBack = floor(a.dep * n / a.q)
  local name = LM.name(a.id)
  WOW.fire("CHAT_MSG_SYSTEM", G.ERR_AUCTION_SOLD_S:format(name), "", "", "", "", "", 0, 0, "", 0, 0)
  if not opts.noMail then
    addMail({ sender = "Auction House", subject = G.AUCTION_SOLD_MAIL_SUBJECT:format(name), money = gross - cut + depBack,
      invoice = { kind = "seller", name = name, player = "Buyer", bid = gross, buyout = gross, dep = depBack, cut = cut, count = not opts.noCount and n or nil } })
  end
  WOW.settle()
  return gross - cut + depBack
end
-- an auction runs out: the message, the event, its units back in the mail
function LM.expire(aid)
  local a, i = owned(aid)
  if not a then error("LM.expire: no auction " .. tostring(aid), 2) end
  table.remove(WOW.L.owned, i)
  local name = LM.name(a.id)
  WOW.fire("AUCTION_HOUSE_AUCTIONS_EXPIRED", aid)
  WOW.fire("CHAT_MSG_SYSTEM", G.ERR_AUCTION_EXPIRED_S:format(name), "", "", "", "", "", 0, 0, "", 0, 0)
  addMail({ sender = "Auction House", subject = G.AUCTION_EXPIRED_MAIL_SUBJECT:format(name), money = 0,
    items = { { id = a.id, n = a.left, link = LM.link(a.id) } } })
  WOW.settle()
end

-- Disenchant an item in the bags: aim (the bag click while the spell targets), cast, loot.
-- loot = { { mat, n }, ... }. opts: suffix (the item's suffix ID), noClick (no click seen:
-- the locked item is the only clue), interrupt, stopBeforeLoot (cast done, loot not yet),
-- lootDelay (seconds between the cast and the loot window).
function LM.disenchant(id, loot, opts)
  opts = opts or {}
  local L = WOW.L
  local bag, slot = findSlot(id)
  if not bag then error("LM.disenchant: none of item " .. tostring(id) .. " in the bags", 2) end
  L.slotLink[bag .. ":" .. slot] = { id = id, link = LM.link(id, opts.suffix) }
  L.casts = L.casts + 1
  local guid = ("Cast-3-0-0-%d-%d"):format(LM.DE_SPELL, L.casts)
  if not opts.noClick then
    L.targeting = true
    local use = G.C_Container.UseContainerItem
    if use then use(bag, slot) end
    L.targeting = false
  end
  L.locked = bag .. ":" .. slot
  WOW.fire("UNIT_SPELLCAST_SENT", "player", LM.name(id), guid, LM.DE_SPELL)
  WOW.fire("UNIT_SPELLCAST_START", "player", guid, LM.DE_SPELL)
  WOW.advance(opts.interrupt and 1 or 3)
  if opts.interrupt then
    L.locked = nil
    WOW.fire("UNIT_SPELLCAST_INTERRUPTED", "player", guid, LM.DE_SPELL)
    WOW.settle()
    return
  end
  L.locked = nil
  L.slotLink[bag .. ":" .. slot] = nil
  WOW.fire("UNIT_SPELLCAST_SUCCEEDED", "player", guid, LM.DE_SPELL)
  WOW.giveItem(id, -1)
  WOW.settle()
  if opts.stopBeforeLoot then return end
  if opts.lootDelay then WOW.advance(opts.lootDelay) end
  LM.loot(loot)
end
-- the loot window: its slots, then the items in the bags, the loot messages, closed
function LM.loot(loot)
  local L = WOW.L
  L.loot = loot or {}
  WOW.fire("LOOT_READY", true)
  WOW.fire("LOOT_OPENED", true, false)
  for _, e in ipairs(L.loot) do
    WOW.giveItem(e[1], e[2])
    local link = LM.link(e[1])
    local text = e[2] > 1 and G.LOOT_ITEM_SELF_MULTIPLE:format(link, e[2]) or G.LOOT_ITEM_SELF:format(link)
    WOW.fire("CHAT_MSG_LOOT", text, "", "", "", "")
  end
  L.loot = {}
  WOW.fire("LOOT_CLOSED")
  WOW.settle()
end

-- A /reload: the saved variables as the client writes them (a deep copy, functions dropped),
-- the old addon silenced (its events off, its hooks inert), the addon loaded again from them.
-- The old addon's frames stay in the mock (one session): check numbers, not layout, after it.
local function copy(v, seen)
  if type(v) ~= "table" then return (type(v) == "function" or type(v) == "userdata") and nil or v end
  seen = seen or {}
  if seen[v] then return seen[v] end
  local t = {}
  seen[v] = t
  for k, x in pairs(v) do
    if type(k) ~= "function" and type(k) ~= "table" then t[k] = copy(x, seen) end
  end
  return t
end
LM.copy = copy
function LM.reload()
  local old = SC.NW
  local sv = copy(WOW.savedVariables())
  if old.Ledger then old.Ledger.off = true end
  if old.eventFrame then old.eventFrame:UnregisterAllEvents() end
  local NW = WOW.loadAddon(REPO_ROOT, { savedVariables = sv })
  SC.NW = NW
  WOW.settle()
  WOW.advance(4)
  return NW
end

return LM
