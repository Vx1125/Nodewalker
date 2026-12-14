-- The disenchanting ledger's edge cases: a reload mid-pipeline, items no lot bought, one item
-- at two prices, bags and bank, the mailbox in several sittings, materials from before any
-- lot, closing and deleting lots, no Auctionator, each missing client call, the bounds.
dofile(HARNESS_DIR .. "/wow_ledger.lua")

local ESS, DUST, SHARD = 16202, 11176, 14343
local PRICE = { [ESS] = 30000, [DUST] = 4000, [SHARD] = 9000 }
local A, B, C = 30001, 30002, 30003
local floor = math.floor

local function setup(t)
  t = t or {}
  SC.character{ profs = t.profs or { enchanting = 300 }, known = { enchanting = "trainer" }, money = 100000000, bags = t.bags, ah = t.ah }
  LM.setup(t.lm)
  LM.gear(A, "Bonecrusher Mace", 52)
  LM.gear(B, "Gleaming Claymore", 53)
  LM.gear(C, "Sentry's Shortsword", 54)
  local NW = SC.load()
  if t.ah ~= false then for id, p in pairs(PRICE) do WOW.ah[id] = { price = p, age = 0 } end end
  NW.InvalidatePlans()
  SC.settle(2)
  return NW, NW.Ledger
end
local function profit(row)
  if not (SC.frame() and SC.frame():IsShown()) then SC.open("enchanting") end
  SC.tab("Profit")
  if row then SC.select(row) end
  SC.settle(0.5)
end
local function strip(t) return WOW.stripMarkup(t or "") end
local function shown()
  local W = SC.NW.Native.Debug().W
  local out = { title = strip(W.name:GetText()), sub = strip(W.sub:GetText()), rows = {}, items = {}, stats = {} }
  for _, g in ipairs(W.grows or {}) do
    if g:IsVisible() then
      local label = strip(g.text:GetText())
      if g.id then out.items[g.id] = { text = label, val = strip(g.val:GetText()) }
      elseif label ~= "" then out.rows[label] = out.rows[label] or { text = strip(g.val:GetText()), raw = g.val:GetText() or "", row = g } end
    end
  end
  for i = #W.stats.lines, 1, -1 do
    local l = W.stats.lines[i]
    if l:IsVisible() and (l:GetText() or "") ~= "" then out.stats[#out.stats + 1] = strip(l:GetText()) end
  end
  out.buttons = SC.detail().buttons
  return out
end
local function rowTexts()
  local t = {}
  for _, r in ipairs(SC.rows()) do t[#t + 1] = r.text end
  return t
end
local function has(list, text)
  for _, x in ipairs(list) do if x and x:find(text, 1, true) then return true end end
  return false
end

T.case("ledger: a reload between the cast and the loot keeps the disenchant", function()
  local NW, LG = setup()
  LM.buy(A, 21000); LM.buy(A, 25000); LM.buy(B, 30000)
  LM.collect()
  LM.disenchant(A, nil, { stopBeforeLoot = true })
  T.eq(LG.db().pend.stage, "done", "the cast finished, its loot not taken yet")
  local NW2 = LM.reload()
  local LG2 = NW2.Ledger
  T.ok(LG2 ~= LG, "the addon loaded again")
  T.eq(LG2.db().pend and LG2.db().pend.stage, "done", "the pending disenchant survived the reload")
  LM.loot({ { ESS, 2 } })
  local s = LG2.Summary(LG2.Lots()[1].id)
  T.eq(s.de, 1, "one disenchanted")
  T.eq(s.deCost, 21000, "its cost: the oldest copy")
  T.eq(s.mats[1] and s.mats[1].got, 2, "its loot counted after the reload")
  T.eq(s.miss, 0, "nothing missed")
  T.eq(LG2.db().pend, nil, "done with it")
  -- a reload in the middle of a cast: the cast is gone, nothing counts
  LM.gear(B, "Gleaming Claymore", 53)
  LM.disenchant(B, nil, { stopBeforeLoot = true })
  WOW.advance(LG2.LOOT_WINDOW + 5)
  local NW3 = LM.reload()
  local s3 = NW3.Ledger.Summary(NW3.Ledger.Lots()[1].id)
  T.eq(s3.de, 2, "the second disenchant counted")
  T.eq(s3.miss, 1, "its loot never came within the minute: not seen")
  T.eq(NW3.Ledger.db().pend, nil, "no pending disenchant left")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: a disenchant of an item no lot bought is untracked", function()
  local NW, LG = setup()
  LM.buy(A, 20000)
  LM.collect()
  WOW.giveItem(B, 1) -- (from a quest, a drop, a guild bank)
  LM.disenchant(B, { { ESS, 2 } })
  local s, u = LG.Summary(LG.Lots()[1].id), LG.Summary(0)
  T.eq(s.de, 0, "not the lot's")
  T.eq(s.gearLeft, 1, "the lot's own item still waits")
  T.eq(u.de, 1, "untracked: 1 disenchanted")
  T.eq(u.inBags, 2, "its materials untracked")
  T.eq(u.deCost, 0, "no cost")
  profit("Disenchanting")
  local d = shown()
  T.ok(d.rows["Disenchanted"] ~= nil, "the summary has an Untracked section")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: one item at two prices: cost FIFO per item and suffix", function()
  local NW, LG = setup()
  LM.buy(A, 10000); LM.buy(A, 30000); LM.buy(A, 20000)
  LM.buy(A, 50000, 7) -- "of the Bear": its own queue
  LM.collect()
  LM.disenchant(A, { { ESS, 1 } }, { suffix = 7 })
  local s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.deCost, 50000, "the suffixed one is its own item")
  LM.disenchant(A, { { ESS, 1 } })
  LM.disenchant(A, { { ESS, 1 } })
  s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.de, 3, "three disenchanted")
  T.eq(s.deCost, 50000 + 10000 + 30000, "the plain ones oldest first")
  T.eq(s.gearLeft, 1, "the 20000 one is left")
  T.eq(s.bought, 4, "four bought")
  T.eq(s.paid, 110000, "paid")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: bags and bank, stacks split or merged, materials used elsewhere", function()
  local NW, LG = setup()
  for i = 1, 5 do LM.buy(A, 20000 + i) end
  LM.collect()
  for i = 1, 5 do LM.disenchant(A, { { ESS, 2 } }) end
  local id = LG.Lots()[1].id
  -- 6 to the bank, the rest re-stacked: the counts are the same
  WOW.char.bags[ESS] = 4; WOW.char.bank[ESS] = 6
  WOW.fire("BAG_UPDATE", -1); WOW.fire("BAG_UPDATE_DELAYED")
  SC.advance(10)
  profit("Lot 1")
  local s = LG.Summary(id)
  T.eq(s.used, 0, "moved to the bank: still there")
  T.eq(s.inBags, 10, "10 in bags and bank")
  -- 3 used in crafting (or sold to a vendor): gone, oldest first
  WOW.giveItem(ESS, -3)
  SC.advance(10)
  profit("Lot 1")
  s = LG.Summary(id)
  T.eq(s.used, 3, "3 used or moved")
  T.eq(s.inBags, 7, "7 left")
  local d = shown()
  T.eq(d.rows["Used or moved"] and d.rows["Used or moved"].text, "3", "page: Used or moved")
  -- a post from bags and bank together
  WOW.char.bags[ESS] = 7; WOW.char.bank[ESS] = nil
  LM.post(ESS, 7, 31000)
  SC.advance(10)
  s = LG.Summary(id)
  T.eq(s.onAH, 7, "posted from the merged stack")
  T.eq(s.inBags, 0, "none left")
  T.eq(s.used, 3, "nothing more counted as used")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: the mailbox in several sittings counts each sale once", function()
  local NW, LG = setup()
  for i = 1, 10 do LM.buy(A, 20000) end
  LM.collect()
  for i = 1, 10 do LM.disenchant(A, { { ESS, 1 } }) end
  local aids = {}
  for i = 1, 10 do aids[i] = LM.post(ESS, 1, 31000) end
  for i = 1, 10 do LM.sell(aids[i]) end
  local id = LG.Lots()[1].id
  LM.openMail(); LM.takeMail(4); LM.closeMail()
  T.eq(LG.Summary(id).soldN, 4, "4 taken, 4 counted")
  T.eq(LG.db().soldMsg, 6, "6 sale messages still waiting")
  -- the money and the items by hand; the same mail clicked twice
  LM.openMail()
  TakeInboxMoney(1); TakeInboxMoney(1); SC.settle()
  LM.takeMail(2, "split")
  LM.closeMail()
  T.eq(LG.Summary(id).soldN, 7, "7 counted, the double click once")
  LM.openMail(); LM.takeMail(); LM.closeMail()
  LM.openMail(); LM.closeMail()
  local s = LG.Summary(id)
  T.eq(s.soldN, 10, "all 10")
  T.eq(s.gross, 310000, "gross")
  T.eq(s.cut, 10 * 1550, "cut")
  T.eq(s.depBack, 200, "deposits back")
  T.eq(s.net, 310000 - 15500 + 200, "received")
  T.eq(LG.db().soldMsg, 0, "no message left waiting")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: materials from before any lot are untracked, also when sold", function()
  local NW, LG = setup{ bags = { [ESS] = 10 } }
  local a1 = LM.post(ESS, 5, 30000)
  LM.sell(a1)
  LM.collect()
  local u = LG.Summary(0)
  T.eq(#LG.Lots(), 0, "no lot")
  T.eq(u.soldN, 5, "an untracked sale")
  T.eq(u.net, 150000 - 7500 + 100, "at the invoice's figures")
  -- a lot starts: the 5 still in the bags come first, as untracked
  LM.buy(A, 20000)
  LM.collect()
  LM.disenchant(A, { { ESS, 2 } })
  local a2 = LM.post(ESS, 6, 30000)
  SC.advance(10)
  local s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.posted, 1, "the lot posted 1 of the 6 (the other 5 were older)")
  T.eq(s.inBags, 1, "1 of the lot's still in the bags")
  T.eq(LG.Summary(0).onAH, 5, "5 untracked up")
  LM.sell(a2)
  LM.collect()
  s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.soldN, 1, "the lot sold 1")
  T.eq(s.gross, 30000, "its share of the gross")
  T.eq(LG.Summary(0).soldN, 10, "untracked sold 10")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: a lot closed mid-pipeline keeps what it bought; deleting a lot leaves its rest untracked", function()
  local NW, LG = setup()
  for i = 1, 4 do LM.buy(A, 20000 + i) end
  profit("Lot 1")
  T.ok(shown().buttons["Close lot"] ~= nil, "Close lot")
  shown().buttons["Close lot"]:Click()
  SC.settle(0.5)
  T.ok(LG.Lots()[1].closed ~= nil, "closed")
  for i = 1, 2 do LM.buy(B, 30000) end
  T.eq(#LG.Lots(), 2, "the next purchase opened Lot 2")
  LM.collect()
  for i = 1, 4 do LM.disenchant(A, { { ESS, 1 } }) end
  local s1, s2 = LG.Summary(LG.Lots()[1].id), LG.Summary(LG.Lots()[2].id)
  T.eq(s1.de, 4, "the closed lot's items disenchanted into it")
  T.eq(s2.de, 0, "not into the open one")
  profit(nil)
  local rows = rowTexts()
  T.ok(has(rows, "History"), "History holds the closed lot")
  T.ok(not has(rows, "Lot 1"), "collapsed")
  SC.select("History")
  T.ok(has(rowTexts(), "Lot 1"), "History opens")
  SC.select("Lot 1")
  local d = shown()
  T.ok(d.sub:find("^Closed") ~= nil, "Closed ... : " .. d.sub)
  T.ok(d.buttons["Close lot"] == nil, "no Close lot on a closed lot")
  -- rename
  T.ok(d.buttons["Delete"] ~= nil, "a closed lot: Delete")
  d.buttons["Items"]:Click()
  local win = SC.NW.Native.Ledger and SC.NW.Native.Ledger.win or rawget(_G, "NodewalkerLotItems")
  T.ok(win and win:IsShown(), "Items opens the lot's list")
  local shownRows = 0
  for _, r in ipairs(win.rows) do if r:IsShown() then shownRows = shownRows + 1 end end
  T.eq(shownRows, #LG.Buys(LG.Lots()[1].id), "one row per purchase")
  win.rename:Click()
  WOW.popupFrame.editBox:SetText("Morning greens")
  WOW.acceptPopup("NODEWALKER_LOT_RENAME")
  SC.settle(0.5)
  T.eq(LG.Lots()[1].name, "Morning greens", "renamed")
  -- post its materials, then delete it: what's left of it is untracked, and so is its sale
  local aid = LM.post(ESS, 3, 31000)
  SC.advance(10)
  profit("Morning greens")
  shown().buttons["Delete"]:Click()
  T.ok(WOW.popupFrame:IsShown() and strip(WOW.popupFrame.text:GetText()) == "Delete Morning greens?", "asks first")
  WOW.acceptPopup("NODEWALKER_LOT_DELETE")
  SC.settle(0.5)
  T.eq(#LG.Lots(), 1, "deleted")
  local u = LG.Summary(0)
  T.eq(u.onAH, 3, "its posted ones: untracked")
  T.eq(u.inBags, 1, "its one in the bags: untracked")
  LM.sell(aid)
  LM.collect()
  T.eq(LG.Summary(0).soldN, 3, "their sale: untracked")
  T.eq(LG.Summary().soldN, 0, "the lots together sold nothing")
  T.eq(LG.Summary().bought, 2, "only Lot 2's purchases left")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: New lot, and no Auctionator: prices show ?, gold still counted", function()
  local NW, LG = setup{ ah = false }
  profit("Disenchanting")
  shown().buttons["New lot"]:Click()
  SC.settle(0.5)
  T.eq(#LG.Lots(), 1, "New lot made one")
  T.eq(shown().title, "Lot 1", "and shows it")
  for i = 1, 3 do LM.buy(A, 20000) end
  LM.collect()
  LM.disenchant(A, { { ESS, 2 } })
  local aid = LM.post(ESS, 1, 30000)
  LM.sell(aid)
  LM.collect()
  local s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.paid, 60000, "paid")
  T.eq(s.net, 30000 - 1500 + 20, "received")
  T.ok(s.unknown, "unsold value has unknown prices")
  profit("Lot 1")
  local d = shown()
  T.eq(d.items[ESS] and d.items[ESS].val, "?", "material value: ?")
  local unsold
  for _, l in ipairs(d.stats) do if l:find("^Unsold value") then unsold = l end end
  T.ok(unsold and unsold:find("+?", 1, true) ~= nil, "Unsold value says +?: " .. tostring(unsold))
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

-- a little pipeline, for the missing-call cases
local function mini(LG)
  for i = 1, 3 do LM.buy(A, 20000) end
  LM.collect()
  for i = 1, 2 do LM.disenchant(A, { { ESS, 2 } }) end
  local aid = LM.post(ESS, 2, 30000)
  SC.advance(10)
  return aid
end

T.case("ledger: no invoices on this client: sales estimated from the message", function()
  local NW, LG = setup{ lm = { no = { "GetInboxInvoiceInfo" } } }
  local aid = mini(LG)
  LM.sell(aid)
  LM.collect()
  local s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.soldN, 2, "sold, from the message")
  T.eq(s.est, 2, "marked estimated")
  T.eq(s.gross, 60000, "at the listed price")
  T.eq(s.cut, 3000, "5% cut")
  profit("Lot 1")
  T.ok(shown().rows["Sold"].text:find("^~2") ~= nil, "page: Sold ~2")
  profit("Disenchanting")
  T.ok(shown().rows["Not tracked here: Sales (estimated)"] ~= nil, "page says sales are estimated")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: no AUCTION_HOUSE_AUCTION_CREATED or PURCHASE_COMPLETED events: counted at the call", function()
  local NW, LG = setup{ lm = { noEvents = { "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_AUCTIONS_EXPIRED" } } }
  T.ok(not LG.can.created and not LG.can.purchaseEvent, "the ledger saw the events are missing")
  local aid = mini(LG)
  local s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.bought, 3, "buyouts counted at the bid")
  T.eq(s.onAH, 2, "post counted at the call")
  LM.expire(aid)
  LM.collect()
  s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.ret, 2, "the expiry from its message and mail")
  T.eq(s.onAH, 0, "none up")
  T.eq(s.inBags, 4, "back in the bags")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: no auction house calls at all: nothing bought is tracked, the page says so", function()
  local NW, LG = setup{ lm = { no = { "C_AuctionHouse" } } }
  WOW.giveItem(A, 2)
  LM.disenchant(A, { { ESS, 2 } })
  T.eq(#LG.Lots(), 0, "no lot")
  T.eq(LG.Summary(0).de, 1, "the disenchant: untracked")
  profit("Disenchanting")
  local d = shown()
  T.ok(d.rows["Not tracked here: Purchases, Posting"] ~= nil, "page: not tracked here")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: no loot window calls: the loot messages; no bag click: the locked item", function()
  local NW, LG = setup{ lm = { no = { "GetNumLootItems", "GetLootSlotLink", "GetLootSlotInfo" } } }
  LM.buy(A, 20000); LM.buy(B, 40000)
  LM.collect()
  LM.disenchant(A, { { ESS, 2 }, { SHARD, 1 } })
  LM.disenchant(B, { { DUST, 3 } }, { noClick = true })
  SC.advance(LG.LOOT_WINDOW + 5)
  profit("Lot 1")
  local s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.de, 2, "both disenchants")
  T.eq(s.deCost, 60000, "the second found by its lock")
  local got = {}
  for _, e in ipairs(s.mats) do got[e.id] = e.got end
  T.eq(got[ESS], 2, "essences from the message")
  T.eq(got[SHARD], 1, "the shard too")
  T.eq(got[DUST], 3, "dust")
  T.eq(s.miss, 0, "none missed")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: secret chat text, an interrupted cast, a post that fails, a post that asks to confirm, a cancel", function()
  local NW, LG = setup{ lm = { confirm = true } }
  rawset(_G, "issecretvalue", function() return true end)
  LM.buy(A, 20000); LM.buy(A, 20000)
  LM.collect()
  LM.disenchant(A, nil, { interrupt = true })
  T.eq(LG.Summary(LG.Lots()[1].id).de, 0, "interrupted: nothing")
  LM.disenchant(A, { { ESS, 3 } })
  local aid = LM.post(ESS, 2, 30000)
  local s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.onAH, 2, "one post, confirmed once")
  T.eq(#LG.db().posts, 1, "not two")
  C_AuctionHouse.PostCommodity(LM.location(ESS), 1, 50, 30000) -- (more than there is)
  C_AuctionHouse.ConfirmPostCommodity(LM.location(ESS), 1, 50, 30000)
  SC.settle()
  T.eq(#LG.db().posts, 1, "the failed post isn't counted")
  LM.sell(aid, 1) -- (the message is secret: ignored)
  T.eq(LG.db().soldMsg, 0, "secret message ignored")
  C_AuctionHouse.CancelAuction(aid)
  SC.settle()
  LM.collect()
  s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.soldN, 1, "the sold one, from its invoice")
  T.eq(s.ret, 1, "the cancelled one back")
  T.eq(s.inBags, 2, "in the bags: the one never posted and the one back")
  rawset(_G, "issecretvalue", nil)
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: a character without Enchanting sees the entry, tracks nothing", function()
  local NW, LG = setup{ profs = { tailoring = 150 } }
  LM.buy(A, 20000)
  T.eq(#LG.Lots(), 0, "no lot")
  SC.open("tailoring")
  SC.tab("Profit")
  T.ok(not has(rowTexts(), "Disenchanting"), "no entry on Tailoring")
  NW.Native.Browse("enchanting", "profit")
  SC.settle(1)
  T.eq(SC.shown(), "enchanting", "browsing Enchanting")
  -- (the owner looked for the ledger on a character without Enchanting and found nothing:
  -- the entry stays and says where it lives; it tracks nothing and offers no lot)
  T.ok(has(rowTexts(), "Disenchanting"), "the entry is there on a browsed Enchanting")
  T.eq(#LG.Lots(), 0, "still no lot")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: searching the Profit list hides the entry; an empty list still says why", function()
  local NW, LG = setup()
  LM.buy(A, 20000)
  profit(nil)
  T.ok(has(rowTexts(), "Disenchanting"), "shown")
  SC.type("zzzz")
  T.ok(not has(rowTexts(), "Disenchanting"), "hidden while searching")
  SC.type("")
  NW.db.settings.profitMin = 50000000
  NW.Native.Refresh()
  SC.settle(0.5)
  local W = NW.Native.Debug().W
  T.ok(W.empty:IsShown(), "the recipe list's empty text shows under the entry")
  T.ok(W.empty:GetTop() < SC.rows()[#SC.rows()].button:GetBottom(), "below the pinned rows")
  T.layout("empty list under the ledger", SC.frame())
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: 2,000 purchases: bounded saved variables, O(1) per event", function()
  local NW, LG = setup()
  local function count(t, seen)
    seen = seen or {}
    if type(t) ~= "table" or seen[t] then return 0 end
    seen[t] = true
    local n = 0
    for k, v in pairs(t) do n = n + 1 + count(v, seen) end
    return n
  end
  local t0 = os.clock()
  for i = 1, 2000 do LG.Bought(LM.link(30000 + i % 3 + 1), 20000 + i, "ah") end
  local per = (os.clock() - t0) / 2000
  T.note(("2000 purchases: %.3f ms each, %d saved values"):format(per * 1000, count(LG.db())))
  T.ok(per < 0.0005, "under half a millisecond each (mock CPU): " .. per)
  T.eq(LG.Summary(LG.Lots()[1].id).bought, 2000, "2000 counted")
  T.ok(count(LG.db()) < 12000, "about 3 values a purchase: " .. count(LG.db()))
  -- past the cap: the oldest queued go, the total stays bounded
  for i = 1, 2000 do LG.Bought(LM.link(30000 + i % 3 + 1), 40000 + i, "ah") end
  T.ok(LG.db().runs <= LG.MAX_RUNS, "queued runs capped: " .. LG.db().runs)
  T.ok(count(LG.db()) < 14000, "bounded: " .. count(LG.db()))
  -- lots capped
  for i = 1, 50 do LG.NewLot() end
  T.eq(#LG.Lots(), LG.MAX_LOTS, "lots capped at " .. LG.MAX_LOTS)
  -- the page with all that
  local t1 = os.clock()
  profit("Disenchanting")
  T.note(("page with 40 lots and 2700 queued runs: %.0f ms"):format((os.clock() - t1) * 1000))
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: an auction posted elsewhere shows as up, not tracked; an invoice without a count", function()
  local NW, LG = setup()
  for i = 1, 3 do LM.buy(A, 20000) end
  LM.collect()
  for i = 1, 3 do LM.disenchant(A, { { ESS, 2 } }) end
  local aid = LM.post(ESS, 4, 30000)
  -- (posted from another addon's window, or before this one loaded)
  table.insert(WOW.L.owned, { auctionID = 99999, id = ESS, q = 5, left = 5, unit = 29000, dep = 100, status = 0 })
  C_AuctionHouse.QueryOwnedAuctions()
  SC.settle()
  profit("Disenchanting")
  local d = shown()
  T.eq(d.rows["Up, not tracked"] and d.rows["Up, not tracked"].text, "5", "page: 5 up, not tracked")
  LM.sell(aid, 3, { noCount = true })
  LM.collect()
  local s = LG.Summary(LG.Lots()[1].id)
  T.eq(s.soldN, 3, "the count from the invoice's total and the listed price")
  T.eq(s.onAH, 1, "1 still up")
  T.eq(LG.Profit(LG.Lots()[1].id), s.profit, "the list's profit is the page's")
  T.eq(LG.Profit(), LG.Summary().profit, "and for every lot")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

-- The real client (1.60.1): the cast names no item and no bag click is seen. What the bags did says it.
T.case("ledger: a disenchant seen only in the bags (cast, then item gone, then loot) is the lot's", function()
  local NW, LG = setup()
  LM.buy(A, 20000); LM.buy(B, 30000); LM.buy(C, 10000)
  LM.collect()
  local lot = LG.Lots()[1].id
  -- 1: a Disenchant cast with nothing else known
  WOW.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-13262-900", LM.DE_SPELL)
  WOW.giveItem(A, -1); WOW.settle()
  WOW.advance(1)
  WOW.giveItem(DUST, 1); WOW.giveItem(ESS, 2); WOW.settle()
  local s = LG.Summary(lot)
  T.eq(s.de, 1, "1 disenchanted")
  T.eq(s.deCost, 20000, "at what it cost")
  T.eq(s.inBags, 3, "1 dust and 2 essence are the lot's")
  -- 2: no cast event at all: the item goes, the materials follow
  WOW.advance(20)
  WOW.giveItem(B, -1); WOW.settle()
  WOW.advance(2)
  WOW.giveItem(ESS, 1); WOW.settle()
  s = LG.Summary(lot)
  T.eq(s.de, 2, "2 disenchanted")
  T.eq(s.inBags, 4, "its essence too")
  -- 3: a bought item sold to a vendor is not a disenchant, and later materials are not the lot's
  WOW.advance(20)
  WOW.giveItem(C, -1); WOW.settle()
  WOW.advance(30)
  WOW.giveItem(DUST, 5); WOW.settle()
  s = LG.Summary(lot)
  T.eq(s.de, 2, "still 2")
  T.eq(s.inBags, 4, "bought dust is not the lot's")
  local buys = LG.Buys(lot)
  T.eq(#buys, 3, "Items: 3 purchases")
  local done = 0
  for _, b in ipairs(buys) do if b[3] then done = done + 1 end end
  T.eq(done, 2, "2 marked disenchanted")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

-- Seen in game (14 Dec): the auction house named the purchase "item 727, suffix 0"; in the bags it was
-- "of the ...". The disenchant went to Untracked and the lot stayed at 0 of 3.
T.case("ledger: bought without its suffix, disenchanted with it: still the lot's", function()
  local NW, LG = setup()
  LM.buy(A, 275); LM.buy(A, 345); LM.buy(A, 400)
  LM.collect()
  local lot = LG.Lots()[1].id
  LM.disenchant(A, { { DUST, 1 }, { ESS, 2 } }, { suffix = 1200 })
  LM.disenchant(A, { { ESS, 1 } }, { suffix = 845 })
  local s, u = LG.Summary(lot), LG.Summary(0)
  T.eq(s.de, 2, "2 of 3 disenchanted, in the lot")
  T.eq(s.deCost, 275 + 345, "oldest first")
  T.eq(s.inBags, 4, "its materials are the lot's")
  T.eq(u.de, 0, "nothing untracked")
  T.eq(s.gearLeft, 1, "1 left")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("ledger: the auction house's Sell materials button fills the game's Sell tab, one material per click", function()
  local NW, LG = setup{ bags = { [ESS] = 6, [DUST] = 3 } }
  local set, maxed = {}, 0
  local AH = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
  AH:SetSize(800, 500); AH:SetPoint("CENTER")
  AH.CommoditiesSellFrame = CreateFrame("Frame", nil, AH)
  AH.CommoditiesSellFrame.SetToMaxQuantity = function() maxed = maxed + 1 end
  AH.SetPostItem = function(self, loc)
    local bag, slot = loc:GetBagAndSlot()
    set[#set + 1] = C_Container.GetContainerItemID(bag, slot)
  end
  rawset(_G, "ItemLocation", rawget(_G, "ItemLocation") or { CreateFromBagAndSlot = function(_, bag, slot)
    return { GetBagAndSlot = function() return bag, slot end, IsValid = function() return true end }
  end })
  WOW.fire("AUCTION_HOUSE_SHOW")
  SC.settle(0.5)
  local b = NW.Native.Ledger and NW.Native.Ledger.sellBtn
  T.ok(b and b:IsShown(), "the button is on the auction house")
  if b then
    T.ok((b:GetText() or ""):find("[2]", 1, true) ~= nil, "Sell materials [2]: " .. tostring(b:GetText()))
    b:Click(); SC.settle(0.5)
    b:Click(); SC.settle(0.5)
    b:Click(); SC.settle(0.5)
    T.eq(#set, 3, "three clicks, three fills")
    T.ok(set[1] ~= set[2], "the second click moves to the other material")
    T.eq(set[3], set[1], "and round again")
    T.eq(maxed, 3, "all of it each time")
  end
  AH:Hide()
  rawset(_G, "AuctionHouseFrame", nil)
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)
