-- The disenchanting ledger (Professions/Ledger.lua, Professions/NativeLedger.lua) on
-- Enchanting > Profit: the owner's story end to end, then the edge cases. Every figure is
-- checked against an oracle the test keeps itself (what it bought, looted, posted, sold),
-- in copper, both in the ledger's numbers and in the text on the page.
dofile(HARNESS_DIR .. "/wow_ledger.lua")

local ESS, DUST, SHARD = 16202, 11176, 14343 -- what item level 51-55 green weapons give (table 29)
local PRICE = { [ESS] = 30000, [DUST] = 4000, [SHARD] = 9000 }
local GEAR = { 30001, 30002, 30003, 30004, 30005 }
local GEAR_NAMES = { "Bonecrusher Mace", "Gleaming Claymore", "Sentry's Shortsword", "Ironwood Staff", "Raider's Crossbow" }
-- per item disenchanted: the expected yield, in hundredths (75% x 1-2, 22% x 2-5, 3% x 1)
local EXP100 = { [ESS] = 113, [DUST] = 77, [SHARD] = 3 }

local function floor(x) return math.floor(x) end

-- a character with Enchanting, these items defined, the auction house and mailbox mocked
local function setup(t)
  t = t or {}
  SC.character{ profs = { enchanting = t.rank or 300 }, known = { enchanting = "trainer" }, money = 100000000,
    bags = t.bags, ah = t.ah }
  LM.setup(t.lm)
  for i, id in ipairs(GEAR) do LM.gear(id, GEAR_NAMES[i], 50 + i) end
  local NW = SC.load()
  if t.ah ~= false then for id, p in pairs(PRICE) do WOW.ah[id] = { price = p, age = 0 } end end
  NW.InvalidatePlans()
  SC.settle(2)
  return NW
end

-- the ledger's page: open Enchanting > Profit, select a row by its text
local function page(rowText)
  if not (SC.frame() and SC.frame():IsShown()) then SC.open("enchanting") end
  SC.tab("Profit")
  if rowText then SC.select(rowText) end
  SC.settle(0.5)
end

-- the detail as the page shows it: rows (label -> value text and copper), stats lines
local function strip(t) return WOW.stripMarkup(t or "") end
local function shown()
  local D = SC.NW.Native.Debug()
  local W = D.W
  local out = { title = strip(W.name:GetText()), sub = strip(W.sub:GetText()), rows = {}, order = {}, items = {}, stats = {}, raw = {} }
  for _, g in ipairs(W.grows or {}) do
    if g:IsVisible() then
      local label, val = strip(g.text:GetText()), g.val:GetText() or ""
      out.order[#out.order + 1] = label
      if g.id then out.items[g.id] = { text = label, val = strip(val), copper = SC.coins(val), row = g }
      elseif label ~= "" then out.rows[label] = out.rows[label] or { text = strip(val), copper = SC.coins(val), raw = val, row = g } end
    end
  end
  for i = #W.stats.lines, 1, -1 do
    local l = W.stats.lines[i]
    if l:IsVisible() and (l:GetText() or "") ~= "" then
      out.stats[#out.stats + 1] = strip(l:GetText())
      out.raw[#out.raw + 1] = l:GetText()
    end
  end
  out.buttons = SC.detail().buttons
  return out
end
-- copper of the money after "Label:" in a stats line's raw text (up to the next label)
local function statMoney(d, label)
  for _, raw in ipairs(d.raw) do
    local part = raw:match("|cffffd100" .. label .. ":|r(.-)|cffffd100") or raw:match("|cffffd100" .. label .. ":|r(.*)$")
    if part then
      local neg = strip(part):match("^%s*~?%-") ~= nil
      local c = SC.coins((part:gsub("%(.-%)", "")))
      return neg and -c or c, strip(part)
    end
  end
end
-- a page value "n  ·  money": the count and the copper
local function countAndMoney(row)
  if not row then return nil end
  local n = tonumber(row.text:match("^~?(%d+)"))
  return n, SC.coins((row.raw:gsub("^[^·]*·", "")))
end

------------------------------------------------------------------------
-- The owner's story
------------------------------------------------------------------------
local function lootFor(i)
  local r = (i * 37) % 100
  if r < 75 then return { { ESS, 1 + i % 2 } } end
  if r < 97 then return { { DUST, 2 + i % 4 } } end
  return { { SHARD, 1 } }
end

local function story(mode)
  local NW = setup()
  local LG = NW.Ledger
  local O = { paid = 0, prices = {}, bought = {}, got = { [ESS] = 0, [DUST] = 0, [SHARD] = 0 }, deCost = 0, exp = { [ESS] = 0, [DUST] = 0, [SHARD] = 0 } }

  page()
  local rows = SC.rows()
  T.eq(rows[1].text, "Disenchanting", "the ledger's entry is pinned on top of Enchanting > Profit")
  SC.select("Disenchanting")
  local d = shown()
  T.eq(d.title, "Disenchanting", "its page")
  T.eq(d.sub, "No lots yet", "nothing yet")
  T.ok(d.buttons["New lot"] ~= nil, "New lot")
  T.layout(mode .. ": ledger, empty", SC.frame())

  -- 1. buy 100 green weapons (item level 51-55) at prices between 2g and 3g 50s, one session
  for i = 1, 100 do
    local id = GEAR[i % 5 + 1]
    local price = 20000 + (i * 7919) % 15000
    LM.buy(id, price)
    O.paid = O.paid + price
    O.prices[id] = O.prices[id] or {}
    table.insert(O.prices[id], price)
  end
  SC.settle(1)
  T.eq(#LG.Lots(), 1, "the purchases opened one lot")
  local lot = LG.Lots()[1]
  T.eq(lot.name, "Lot 1", "named Lot 1")
  local s = LG.Summary(lot.id)
  T.eq(s.bought, 100, "100 bought")
  T.eq(s.paid, O.paid, "paid, in copper")
  T.eq(s.avg, floor(O.paid / 100), "average")
  T.eq(s.gearLeft, 100, "none disenchanted yet")
  -- the won mails bring the items; taking them doesn't count them twice
  LM.collect()
  T.eq(WOW.char.bags[GEAR[1]], 20, "the mail brought them")
  T.eq(LG.Summary(lot.id).bought, 100, "the buyer invoices don't count them again")
  page("Lot 1")
  d = shown()
  T.eq(d.title, "Lot 1", "the lot's page")
  local n, c = countAndMoney(d.rows["Items"])
  T.eq(n, 100, "page: Items")
  T.eq(c, O.paid, "page: their total")
  T.eq(d.rows["Average"].copper, floor(O.paid / 100), "page: Average")
  T.eq(d.rows["Done"].text, "0 of 100", "page: Done")
  T.layout(mode .. ": lot, bought", SC.frame())

  -- 2. disenchant 60 (the oldest copy of each is the one that goes: FIFO cost)
  for i = 1, 60 do
    local id = GEAR[i % 5 + 1]
    local loot = lootFor(i)
    LM.disenchant(id, loot)
    O.deCost = O.deCost + table.remove(O.prices[id], 1)
    for _, e in ipairs(loot) do O.got[e[1]] = O.got[e[1]] + e[2] end
    for m, v in pairs(EXP100) do O.exp[m] = O.exp[m] + v end
  end
  SC.advance(10)
  s = LG.Summary(lot.id)
  T.eq(s.de, 60, "60 disenchanted")
  T.eq(s.gearLeft, 40, "40 left")
  T.eq(s.deCost, O.deCost, "cost basis of the 60, FIFO per item")
  T.eq(s.miss, 0, "every disenchant's loot seen")
  local byMat = {}
  for _, e in ipairs(s.mats) do byMat[e.id] = e end
  for m, n in pairs(O.got) do
    if n > 0 then
      T.eq(byMat[m] and byMat[m].got, n, "received " .. LM.name(m))
      T.eq(byMat[m].exp, floor(O.exp[m] / 100 + 0.5), "expected " .. LM.name(m))
      T.eq(byMat[m].value, n * PRICE[m], "value of " .. LM.name(m))
    end
  end
  page("Lot 1")
  d = shown()
  T.ok(d.rows["Done"].text:find("^60 of 100") ~= nil, "page: Done: " .. d.rows["Done"].text)
  T.eq(select(2, countAndMoney(d.rows["Done"])), O.deCost, "page: cost of what was disenchanted")
  local it = d.items[ESS]
  T.ok(it and it.text:find(("^%d Lesser Eternal Essence"):format(O.got[ESS])) ~= nil, "page: essences received: " .. tostring(it and it.text))
  T.ok(it and it.text:find(("(~%d)"):format(floor(O.exp[ESS] / 100 + 0.5)), 1, true) ~= nil, "page: expected essences")
  T.eq(it and it.copper, O.got[ESS] * PRICE[ESS], "page: their value")
  T.layout(mode .. ": lot, disenchanted", SC.frame())

  -- 3. post 50 auctions: 35 of one essence at 3g 10s, 15 of two Dream Dust at 42s
  T.ok(O.got[ESS] >= 35 and O.got[DUST] >= 30, ("enough to post (%d essences, %d dust)"):format(O.got[ESS], O.got[DUST]))
  local essA, dustA = {}, {}
  for i = 1, 35 do essA[i] = LM.post(ESS, 1, 31000) end
  for i = 1, 15 do dustA[i] = LM.post(DUST, 2, 4200) end
  SC.advance(10)
  s = LG.Summary(lot.id)
  T.eq(s.posted, 65, "65 units posted in 50 auctions")
  T.eq(s.postVal, 35 * 31000 + 30 * 4200, "posted value")
  T.eq(s.dep, 35 * 20 + 15 * 40, "deposits (the auction house's own figure)")
  T.eq(s.onAH, 65, "all up")
  page("Lot 1")
  d = shown()
  n, c = countAndMoney(d.rows["Posted"])
  T.eq(n, 65, "page: Posted count")
  T.eq(c, 35 * 31000 + 30 * 4200, "page: Posted value")
  T.eq(d.rows["Deposits"].copper, 1300, "page: Deposits")
  T.eq(d.rows["On auction"].text, "65", "page: On auction")
  T.layout(mode .. ": lot, posted", SC.frame())

  -- 4. 30 sell (20 essence auctions, 10 dust), 5 expire, 15 stay up; the mail is collected
  for i = 1, 20 do LM.sell(essA[i]) end
  for i = 1, 10 do LM.sell(dustA[i]) end
  for i = 21, 25 do LM.expire(essA[i]) end
  T.eq(LG.db().soldMsg, 30, "30 sale messages, invoices not taken yet")
  page("Disenchanting")
  d = shown()
  T.eq(d.rows["Sold, mail not taken"] and d.rows["Sold, mail not taken"].text, "30", "page: sold, mail not taken")
  LM.collect()
  SC.advance(10)
  T.eq(LG.db().soldMsg, 0, "every sale's invoice taken")
  local gross = 20 * 31000 + 10 * 8400
  local cut = 20 * floor(31000 * 0.05) + 10 * floor(8400 * 0.05)
  local depBack = 20 * 20 + 10 * 40
  local net = gross - cut + depBack
  s = LG.Summary(lot.id)
  T.eq(s.soldN, 40, "40 units sold (20 essences, 20 dust)")
  T.eq(s.gross, gross, "gross")
  T.eq(s.cut, cut, "auction cut (from the invoices)")
  T.eq(s.depBack, depBack, "deposits back")
  T.eq(s.net, net, "received")
  T.eq(s.ret, 5, "5 expired, back in the bags")
  T.eq(s.onAH, 20, "15 auctions up: 10 essences, 10 dust")
  T.eq(s.out, 0, "nothing waiting in the mail")
  T.eq(s.est, 0, "nothing estimated")
  local inBags = { [ESS] = O.got[ESS] - 35 + 5, [DUST] = O.got[DUST] - 30, [SHARD] = O.got[SHARD] }
  T.eq(s.inBags, inBags[ESS] + inBags[DUST] + inBags[SHARD], "in bags")
  for m, n2 in pairs(inBags) do T.eq(WOW.char.bags[m] or 0, n2, "the bags agree: " .. LM.name(m)) end
  local inBagsVal = 0
  for m, n2 in pairs(inBags) do if n2 > 0 then inBagsVal = inBagsVal + floor(n2 * PRICE[m] * 0.95) end end
  local onAHVal = 10 * floor(31000 * 0.95 + 20) + 5 * floor(8400 * 0.95 + 40)
  local deValue = 30000 * 0.75 * 1.5 + 4000 * 0.22 * 3.5 + 9000 * 0.03 * 1 -- one weapon disenchanted, at today's prices
  local gearVal = 40 * floor(deValue * 0.95)
  T.eq(s.inBagsVal, inBagsVal, "in bags, at today's prices less the cut")
  T.eq(s.onAHVal, onAHVal, "up, at the listed price less the cut, deposit back")
  T.eq(s.gearVal, gearVal, "40 not disenchanted, at what they should give")
  local spent = O.paid + 1300
  local profit = net - spent
  local expected = profit + inBagsVal + onAHVal + gearVal
  local margin = floor(expected * 100 / spent + (expected >= 0 and 0.5 or -0.5))
  T.eq(s.spent, spent, "paid (gear and deposits)")
  T.eq(s.profit, profit, "profit so far")
  T.eq(s.expected, expected, "expected profit")
  T.eq(s.margin, margin, "margin %")
  T.note(("story: paid %d, received %d, profit so far %d, unsold %d, expected %d (%d%%)"):format(spent, net, profit, inBagsVal + onAHVal + gearVal, expected, margin))

  -- every number on the lot's page
  page("Lot 1")
  d = shown()
  T.eq(select(2, countAndMoney(d.rows["Items"])), O.paid, "page: Items' total")
  T.eq(select(2, countAndMoney(d.rows["Done"])), O.deCost, "page: Done's cost")
  n, c = countAndMoney(d.rows["Sold"])
  T.eq(n, 40, "page: Sold count")
  T.eq(c, gross, "page: Sold gross")
  T.eq(d.rows["Auction cut"].copper, cut, "page: Auction cut")
  T.eq(d.rows["Deposits back"].copper, depBack, "page: Deposits back")
  T.eq(d.rows["Received"].copper, net, "page: Received")
  T.eq(d.rows["Expired"].text, "5", "page: Expired")
  T.eq(d.rows["On auction"].text, "20", "page: On auction")
  n, c = countAndMoney(d.rows["In bags"])
  T.eq(n, inBags[ESS] + inBags[DUST] + inBags[SHARD], "page: In bags count")
  T.eq(c, inBagsVal, "page: In bags value")
  n, c = countAndMoney(d.rows["Not disenchanted"])
  T.eq(n, 40, "page: Not disenchanted")
  T.eq(c, gearVal, "page: its value")
  T.eq(statMoney(d, "Paid"), spent, "page: Paid")
  T.eq(statMoney(d, "Returned"), net, "page: Returned")
  T.eq(statMoney(d, "Profit so far"), profit, "page: Profit so far")
  T.eq(statMoney(d, "Unsold value"), inBagsVal + onAHVal + gearVal, "page: Unsold value")
  T.eq(statMoney(d, "Expected profit"), expected, "page: Expected profit")
  T.ok(d.stats[4]:find(("(%s%d%%)"):format(margin > 0 and "+" or "", margin), 1, true) ~= nil, "page: margin: " .. tostring(d.stats[4]))
  T.ok(d.buttons["Close lot"] and d.buttons["Items"], "Close lot, Items")
  local deB = d.buttons[LG.DisenchantName()]
  T.ok(deB ~= nil, "Disenchant")
  T.ok(deB and (deB:GetText() or ""):find("[40]", 1, true) ~= nil, "Disenchant [40]")
  local _, _, _, left = LG.NextGear(LG.Lots()[1].id)
  T.eq(left, 40, "40 bought items still in the bags")
  -- the list: the lot's row shows its profit so far
  local lotRow
  for _, r in ipairs(SC.rows()) do if r.text and r.text:find("Lot 1", 1, true) then lotRow = r end end
  T.ok(lotRow ~= nil, "the lot's row")
  T.layout(mode .. ": lot, sold", SC.frame())
  page("Disenchanting")
  d = shown()
  T.eq(d.sub, "1 lot  ·  1 open", "summary sub line")
  T.eq(statMoney(d, "Profit so far"), profit, "summary: Profit so far")
  T.eq(statMoney(d, "Expected profit"), expected, "summary: Expected profit")
  T.layout(mode .. ": summary, sold", SC.frame())
  -- conservation: everything received is up, sold, in the bags or used
  local total = 0
  for _, v in pairs(O.got) do total = total + v end
  T.eq(s.onAH + s.soldN + s.inBags + s.out + s.used, total, "every material accounted for")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
  return NW, O
end

T.case("ledger: the owner's story (100 bought, 60 disenchanted, 50 posted, 30 sold, 5 expired, 15 up)", function() story("game") end)
T.case("ledger: the owner's story, flat look", { templates = false }, function() story("flat") end)
