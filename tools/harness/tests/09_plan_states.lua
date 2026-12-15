-- The plan's states as the player sees them (Kit v2 of the rewritten planner): a draft that follows
-- prices, the triggers that lock it, what it waits for, blocked steps with Replace, the Shopping
-- list's totals against NW.PlanCosts, Search AH, the Spares option, and the old Professions page and
-- every other consumer of plan steps fed blocked, "No recipe" and draft plans. All against the mock.

local CRAFT = { "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid" }
local function NW() return SC.NW end
local function D() return SC.NW.Native.Debug() end
local function txt(o) return o and o:IsVisible() and SC.textOf(o) or "" end
local function noErrors(where)
  local errs = T.errorsSince()
  T.eq(#errs, 0, where .. ": Lua errors")
  for _, e in ipairs(errs) do T.fail("  " .. e.msg) end
end

-- the Shopping list row as drawn: { button, tag (Draft / Locked / n blocked), right (its total, raw) }
local function shopLine()
  for _, r in ipairs(SC.rows()) do
    if r.id == "shop" then
      local b = r.button
      return { button = b, tag = txt(b.keep), tagColor = { b.keep:GetTextColor() }, right = b.count:GetText() or "" }
    end
  end
end
local function selectShop() return SC.selectWhere(function(r) return r.shop end) end
-- recipe names per skill point of the plan the page shows (from the page's own plan)
local function points(plan, from)
  local t = {}
  for _, st in ipairs(plan.steps) do
    for sk = math.max(st.from, from or 0), st.to - 1 do t[#t + 1] = sk .. "=" .. (st.recipe and st.recipe.name or "-") end
  end
  return table.concat(t, "|")
end
local function suffixOf(all, part) return part == "" or all:sub(-#part) == part end

local function start(key, rank, extra)
  local spec = { profs = { [key] = rank }, known = { [key] = "trainer" }, money = 50000000 }
  for k, v in pairs(extra or {}) do spec[k] = v end
  SC.character(spec)
  SC.load()
  for k, v in pairs(extra and extra.settings or {}) do NW().db.settings[k] = v end
  SC.open(key)
  SC.tab("Leveling")
  SC.settle(2)
  T.errorsSince()
end

-- the draft as shown: tag, note, Lock plan in the detail and in Options
local function expectDraft(where, key)
  local s, info = NW().KitState(key)
  T.eq(s, "draft", where .. ": the plan is a draft")
  T.ok(not info.waiting, where .. ": not waiting (" .. tostring(info.waiting) .. ")")
  local sl = shopLine()
  T.ok(sl, where .. ": a Shopping list entry")
  if not sl then return end
  T.eq(sl.tag, "Draft", where .. ": the Shopping list says Draft")
  selectShop()
  local d = SC.detail()
  T.eq(d.note, "Draft: changes with prices until you buy from it", where .. ": the detail says it's a draft")
  T.ok(d.buttons["Lock plan"] and d.buttons["Lock plan"]:IsEnabled(), where .. ": Lock plan is offered")
  local m = SC.menu("Options")
  local has = false
  for _, e in ipairs(SC.entries(m)) do if e.text == "Lock plan" then has = true end end
  T.ok(has, where .. ": Options has Lock plan")
  T.layout(where .. " / draft", SC.frame())
end
local WHY_TEXT = { bought = "Locked %d+ %a+: you bought from it", shopped = "Locked %d+ %a+: searched on the auction house",
  crafted = "Locked %d+ %a+: you crafted from it", asked = "Locked %d+ %a+$", migrated = "Locked: kept from an earlier version" }
local function expectLocked(where, key, why, before)
  SC.settle(2)
  local s, info = NW().KitState(key)
  T.eq(s, "locked", where .. ": locked")
  T.eq(info.why, why, where .. ": locked because " .. why)
  local sl = shopLine()
  T.ok(sl, where .. ": a Shopping list entry")
  if not sl then return end
  T.eq(sl.tag, "Locked", where .. ": the Shopping list says Locked")
  selectShop()
  local d = SC.detail()
  T.ok(d.note:find("^" .. WHY_TEXT[why]), where .. ": the detail says why (" .. d.note .. ")")
  T.ok(not d.buttons["Lock plan"], where .. ": no Lock plan once locked")
  local m = SC.menu("Options")
  local has, replan = false, false
  for _, e in ipairs(SC.entries(m)) do
    if e.text == "Lock plan" then has = true end
    if e.text == "Re-plan at today's prices" then replan = true end
  end
  T.ok(not has, where .. ": Options has no Lock plan once locked")
  T.ok(replan, where .. ": Re-plan at today's prices stays")
  if before then
    local now = points(D().rows.plan, NW().ProfSkill(key))
    T.ok(suffixOf(before, now), where .. ": locking kept the recipes")
  end
  T.layout(where .. " / locked", SC.frame())
  noErrors(where)
end

------------------------------------------------------------------------
-- draft -> locked, one case per trigger the engine defines
------------------------------------------------------------------------
local function firstBuy(key)
  local c = NW().PlanCosts(key, D().rows.plan)
  for _, e in ipairs(c.list) do if e.buy > 0 then return e end end
end

T.case("plan state: a bought item locks the draft (bought)", function()
  start("tailoring", 60)
  expectDraft("bought", "tailoring")
  local before = points(D().rows.plan, 60)
  local e = firstBuy("tailoring")
  T.ok(e, "something to buy")
  SC.buy(e.id, 1)
  SC.settle(2)
  expectLocked("bought", "tailoring", "bought", before)
end)

T.case("plan state: auction listings for the list lock the draft (shopped)", function()
  start("leatherworking", 60)
  expectDraft("shopped", "leatherworking")
  local before = points(D().rows.plan, 60)
  local e = firstBuy("leatherworking")
  WOW.ahListings({ [e.id] = { { 50, 20 }, { 60, 40 } } })
  SC.settle(2)
  expectLocked("shopped", "leatherworking", "shopped", before)
end)

-- reagents for the first step already in the bags before the draft was made (not "bought")
local function stocked(key, rank)
  SC.character{ profs = { [key] = rank }, known = { [key] = "trainer" }, money = 50000000 }
  SC.load()
  NW().InvalidatePlans()
  local p = NW().BuildPlan(key, rank, 300)
  local st = p.steps[1]
  for _, re in ipairs(st.recipe.reagents) do WOW.char.bags[re[1]] = re[2] * 3 end
  NW().RebuildKit(key) -- (a draft that has seen these bags)
  SC.open(key)
  SC.tab("Leveling")
  SC.settle(2)
  T.errorsSince()
  return st.recipe.name
end

T.case("plan state: a skill-up locks the draft (crafted, outside Nodewalker)", function()
  local name = stocked("alchemy", 1)
  expectDraft("skill-up", "alchemy")
  local before = points(D().rows.plan, 1)
  local up = SC.craft("alchemy", name, 1) -- (the game's own Create)
  T.ok(up > 0, "the craft gave a point")
  expectLocked("skill-up", "alchemy", "crafted", before)
end)

T.case("plan state: Create on a step locks the draft (crafted, from Nodewalker)", function()
  local name = stocked("tailoring", 1)
  WOW.trade.castTime = 0.1
  expectDraft("Create", "tailoring")
  local before = points(D().rows.plan, 1)
  local row = SC.selectWhere(function(r) return r.step and r.step.recipe and r.step.recipe.name == name and not r.prep end)
  T.ok(row, "the first step")
  local W = D().W
  T.ok(W.create:IsVisible() and W.create:IsEnabled(), "Create is enabled")
  W.create:Click()
  SC.settle(0.3)
  WOW.stopCraft()
  expectLocked("Create", "tailoring", "crafted", before)
end)

T.case("plan state: Lock plan in the detail and in Options (asked)", function()
  start("blacksmithing", 30)
  expectDraft("Lock plan button", "blacksmithing")
  local before = points(D().rows.plan, 30)
  selectShop()
  SC.detail().buttons["Lock plan"]:Click()
  SC.settle(0.5)
  expectLocked("Lock plan button", "blacksmithing", "asked", before)
  -- Re-plan at today's prices: a draft again; then Options > Lock plan
  SC.pick(SC.menu("Options"), "Re-plan at today's prices")
  SC.settle(2)
  expectDraft("after Re-plan", "blacksmithing")
  SC.pick(SC.menu("Options"), "Lock plan")
  expectLocked("Options > Lock plan", "blacksmithing", "asked")
end)

T.case("plan state: Search AH on the Shopping list locks first and searches the list (asked)", function()
  start("engineering", 40)
  rawset(_G, "AuctionHouseFrame", CreateFrame("Frame", "AuctionHouseFrame", UIParent))
  expectDraft("Search AH", "engineering")
  local before = points(D().rows.plan, 40)
  selectShop()
  local c = NW().PlanCosts("engineering", D().rows.plan)
  local want = {}
  -- (what a vendor sells is not searched for)
  local vendorOnes = 0
  for _, e in ipairs(c.list) do
    if e.buy > 0 and NW().ItemName(e.id) then
      if NW().IsVendor(e.id) then vendorOnes = vendorOnes + 1 else want[NW().ItemName(e.id)] = e.buy end
    end
  end
  T.ok(vendorOnes > 0, "the list has vendor items too (" .. vendorOnes .. ")")
  for _, r in ipairs(c.recipeList) do
    if r.how == "ah" and not r.owned and not r.blocked and r.item and NW().ItemName(r.item) then want[NW().ItemName(r.item)] = 1 end
  end
  local d = SC.detail()
  T.ok(d.buttons["Search AH"] and d.buttons["Search AH"]:IsEnabled(), "Search AH is offered")
  WOW.ahSearches = {}
  d.buttons["Search AH"]:Click()
  SC.settle(0.5)
  local s = WOW.ahSearches[#WOW.ahSearches]
  T.ok(s, "a search went to Auctionator")
  local got, n = {}, 0
  for _, t in ipairs(s and s.terms or {}) do got[t.searchString] = t.quantity; n = n + 1 end
  local bad = {}
  for name, q in pairs(want) do if got[name] ~= q then bad[#bad + 1] = ("%s: want %d, searched %s"):format(name, q, tostring(got[name])) end end
  for name in pairs(got) do if not want[name] then bad[#bad + 1] = name .. ": not on the list" end end
  T.eq(#bad, 0, "Search AH holds exactly what's left to buy (" .. table.concat(bad, "; ") .. ")")
  T.ok(n > 0, "searched " .. n .. " items")
  expectLocked("Search AH", "engineering", "asked", before)
end)

T.case("plan state: Save for alts locks first (asked)", function()
  start("enchanting", 20)
  expectDraft("Save for alts", "enchanting")
  local before = points(D().rows.plan, 20)
  selectShop()
  local W = D().W
  T.ok(W.altCheck:IsVisible(), "Save for alts is shown")
  W.altCheck:Click()
  SC.settle(0.5)
  T.ok(NW().AltTracked(NW().ProfMS.charKey(), "enchanting"), "the list is saved for alts")
  expectLocked("Save for alts", "enchanting", "asked", before)
end)

T.case("plan state: a kit from before version 2 shows as kept", function()
  start("cooking", 40)
  local kit = NW().charDB.planKit.cooking
  local old = { steps = {}, made = 1, to = kit.to }
  for _, ks in ipairs(kit.steps) do old.steps[#old.steps + 1] = { ks[1], ks[2], ks[3] } end
  NW().charDB.planKit.cooking = old
  NW().InvalidatePlans()
  SC.settle(2)
  local s, info = NW().KitState("cooking")
  T.ok(info.legacy, "the engine calls it legacy")
  expectLocked("legacy kit", "cooking", "migrated")
end)

------------------------------------------------------------------------
-- waiting: what the draft lacks, said instead of a plan
------------------------------------------------------------------------
T.case("plan state: waiting for recipes, then for prices", function()
  SC.character{ profs = { tailoring = 80 }, known = { tailoring = "trainer" }, money = 500000 }
  SC.load()
  SC.overview()
  SC.NW.Native.Browse("tailoring", "leveling")
  SC.settle(1)
  local W = D().W
  T.eq(#SC.rows(), 0, "recipes unread: no plan")
  T.eq(txt(W.empty), "Waiting for your recipes.\n\nOpen the profession once.", "recipes unread: says so")
  T.layout("waiting for recipes", SC.frame())
  SC.open("tailoring")
  SC.tab("Leveling")
  SC.settle(2)
  T.ok(#SC.rows() > 3, "recipes read: the plan shows")
  T.eq(shopLine() and shopLine().tag, "Draft", "a draft")
  noErrors("waiting for recipes")
end)

T.case("plan state: waiting for auction prices", function()
  SC.character{ profs = { leatherworking = 80 }, known = { leatherworking = "trainer" }, money = 500000, ah = {} }
  SC.load()
  SC.open("leatherworking")
  SC.tab("Leveling")
  SC.settle(2)
  local W = D().W
  T.eq(#SC.rows(), 0, "no auction prices: no plan")
  T.eq(txt(W.empty), "Waiting for auction prices.\n\nScan the auction house.", "no auction prices: says so")
  local s, info = NW().KitState("leatherworking")
  T.eq(info.waiting, "prices", "the engine waits for prices")
  T.layout("waiting for prices", SC.frame())
  -- a scan: every reagent priced
  for _, r in ipairs(NW().RECIPES.leatherworking) do
    for _, re in ipairs(r.reagents) do WOW.ah[re[1]] = { price = 50 + re[1] % 400, age = 0 } end
  end
  WOW.ahUpdated()
  SC.settle(3)
  T.ok(#SC.rows() > 3, "after the scan: the plan shows (" .. #SC.rows() .. ")")
  T.eq(shopLine() and shopLine().tag, "Draft", "a draft")
  T.layout("after the price scan", SC.frame())
  noErrors("waiting for prices")
end)

------------------------------------------------------------------------
-- a blocked step, end to end
------------------------------------------------------------------------
-- a locked tailoring plan that buys a recipe on the auction house; that listing then goes stale
local function blockedSetup(key, rank)
  start(key, rank, { settings = { planRecipeItems = true } })
  selectShop()
  SC.detail().buttons["Lock plan"]:Click()
  SC.settle(1)
  local plan = D().rows.plan
  NW().PlanCosts(key, plan)
  -- the first of them that nobody else sells: its listing goes stale (no listing for 9 days)
  for _, st in ipairs(plan.steps) do
    local r = st.recipe
    if r and st.recipeFirst and st.recipeHow == "ah" then
      local was = WOW.ah[r.recipeItem].age
      WOW.ah[r.recipeItem].age = 9
      NW().InvalidatePlans()
      if not NW().Obtainable(key, r) then return r end
      WOW.ah[r.recipeItem].age = was
      NW().InvalidatePlans()
    end
  end
end

T.case("blocked step: shown, Replace takes the proposal, the plan and list follow", function()
  local key, rank = "tailoring", 160
  local target = blockedSetup(key, rank)
  T.ok(target, "the locked plan buys a recipe on the auction house")
  if not target then return end
  local before = points(D().rows.plan, rank)
  WOW.ahUpdated() -- (the scan that saw no listing for 9 days)
  SC.settle(3)
  local plan = D().rows.plan
  T.ok((plan.blocked or 0) >= 1, "the plan counts a blocked step (" .. tostring(plan.blocked) .. ")")
  T.eq(points(plan, rank), before, "the recipes stay as they were until you act")
  -- the top of the list says so
  local sl = shopLine()
  T.eq(sl.tag, ("%d blocked"):format(plan.blocked), "the Shopping list entry says how many are blocked")
  T.ok(sl.tagColor[1] > 0.8 and sl.tagColor[2] < 0.5, "in red")
  selectShop()
  T.ok(SC.detail().note:find(("%d steps? blocked"):format(plan.blocked)), "the Shopping list's detail says so (" .. SC.detail().note .. ")")
  T.layout("blocked / Shopping list", SC.frame())
  -- the row: its reason in place of the count, the reason in its tooltip
  local reason
  for _, st in ipairs(plan.steps) do if st.recipe == target then reason = st.blocked end end
  T.ok(type(reason) == "string" and reason:find("Not listed"), "the engine's reason: " .. tostring(reason))
  local row, i = SC.selectWhere(function(r) return r.step and r.step.recipe == target and not r.prep end)
  T.ok(row, "the blocked step is listed")
  if not row then return end
  local ui = SC.rows()[i]
  local shown = txt(ui.button.count)
  T.ok(shown == reason or shown == "Blocked", "the row shows the reason or Blocked (" .. shown .. ")")
  ui.button:GetScript("OnEnter")(ui.button)
  local tip = {}
  for _, l in ipairs(GameTooltip.__s.lines or {}) do tip[#tip + 1] = WOW.stripMarkup(l.left or "") end
  T.ok(table.concat(tip, "|"):find(reason, 1, true), "the tooltip has the reason (" .. table.concat(tip, "|") .. ")")
  ui.button:GetScript("OnLeave")(ui.button)
  -- the detail: the reason, what would take its place, Replace
  local d = SC.detail()
  T.eq(d.note, reason, "the detail's note is the reason")
  T.eq(d.label, "Replace with", "the list under it is the proposal")
  local prop = row.step.proposal or {}
  T.ok(#prop > 0, "a proposal")
  T.eq(#d.items, #prop, "one line per proposed step")
  for n, pr in ipairs(prop) do
    local it = d.items[n]
    T.ok(it and it.text == (pr.recipe and pr.name or "Nothing found") and it.right == ("%d-%d"):format(pr.from, pr.to),
      ("proposal %d: %s %d-%d (%s %s)"):format(n, tostring(pr.name), pr.from, pr.to, it and it.text or "-", it and it.right or "-"))
  end
  T.ok(d.buttons.Replace and d.buttons.Replace:IsEnabled(), "Replace is the main button")
  T.ok(not d.buttons.Create, "no Create on a blocked step")
  T.layout("blocked / the step", SC.frame())
  -- right-click: Skip stays, Replace is there too
  WOW.lastMenu = nil
  ui.button:GetScript("OnClick")(ui.button, "RightButton")
  local labels = {}
  for _, e in ipairs(WOW.lastMenu and SC.entries(WOW.lastMenu) or {}) do labels[#labels + 1] = e.text end
  local l = table.concat(labels, "|")
  T.ok(l:find("Skip", 1, true) and l:find("Replace", 1, true), "right-click: Skip and Replace (" .. l .. ")")
  -- Replace
  local skill = NW().ProfSkill(key)
  d.buttons.Replace:Click()
  SC.settle(3)
  local after = D().rows.plan
  local still = false
  for _, st in ipairs(after.steps) do if st.recipe == target then still = true end end
  T.ok(not still, "Replace: the blocked recipe is gone from the plan")
  T.eq(after.blocked or 0, 0, "Replace: nothing blocked")
  -- every point outside the replaced ones as before; the replaced ones are the proposal's
  local want = {}
  for w in before:gmatch("[^|]+") do want[#want + 1] = w end
  local got = {}
  for w in points(after, skill):gmatch("[^|]+") do got[#got + 1] = w end
  local propAt = {}
  for _, pr in ipairs(prop) do for sk = pr.from, pr.to - 1 do propAt[sk] = pr.name end end
  local bad = 0
  for n, w in ipairs(want) do
    local sk, name = w:match("^(%d+)=(.*)$")
    sk = tonumber(sk)
    local now = got[n] and got[n]:match("=(.*)$")
    if name == target.name then if propAt[sk] and now ~= propAt[sk] then bad = bad + 1 end
    elseif now ~= name then bad = bad + 1 end
  end
  T.eq(bad, 0, "the other steps are untouched and the replaced ones follow the proposal")
  sl = shopLine()
  T.eq(sl.tag, "Locked", "the Shopping list entry: Locked again")
  selectShop()
  local c = NW().PlanCosts(key, after)
  T.eq(sl.right, NW().Money(c.total, "mid"), "the list's total follows the new plan")
  local dd = SC.detail()
  local mats = 0
  for _, it in ipairs(dd.items) do if it.need then mats = mats + 1 end end
  T.eq(mats, #c.list, "the Shopping list's materials follow the new plan")
  T.layout("blocked / replaced", SC.frame())
  noErrors("blocked step")
end)

-- long reasons: every reason the engine writes, on the row and in the detail, with no layout finding
T.case("blocked step: long reasons fit the row and the detail", function()
  local key, rank = "tailoring", 160
  local target = blockedSetup(key, rank)
  if not T.ok(target, "a recipe bought on the auction house") then return end
  WOW.ahUpdated()
  SC.settle(3)
  -- (the engine's own reasons, longest first; written onto the blocked step as the engine would)
  local REASONS = { "Merchant's Favor recipes are off", "Reputation too low: Cenarion Circle", "Quest: the Odd Child's quests",
    "Not listed for 12 days", "Not taught by trainers", "Can't make Bolt of Runecloth", "No skill-ups from 285" }
  for _, why in ipairs(REASONS) do
    for _, st in ipairs(D().rows.plan.steps) do if st.recipe == target then st.blocked = why end end
    SC.NW.Native.Refresh() -- (rows again from the same, cached plan)
    local row, i = SC.selectWhere(function(r) return r.step and r.step.recipe == target and not r.prep end)
    local ui = SC.rows()[i]
    local shown = txt(ui.button.count)
    T.ok(shown == why or shown == "Blocked", why .. ": the row shows it or Blocked (" .. shown .. ")")
    T.ok(not ui.button.count:IsTruncated(), why .. ": not cut")
    T.eq(SC.detail().note, why, why .. ": the detail's note")
    T.layout("long reason: " .. why, SC.frame())
  end
  noErrors("long reasons")
end)

------------------------------------------------------------------------
-- the Shopping list: row = detail = NW.PlanCosts, every profession, three skills, both spares modes
------------------------------------------------------------------------
local function checkShop(where, key)
  selectShop()
  local plan = D().rows.plan
  local c = NW().PlanCosts(key, plan)
  local sl = shopLine()
  local missing = c.unpricedMaterials + c.unpricedRecipes > 0
  local estimated = c.estimatedMaterials > 0
  local shown = sl.right:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local expected = missing and c.total == 0 and "?" or
    (estimated and "~" or "") .. NW().Money(c.total, "mid") .. (missing and " +?" or "")
  T.eq(shown, expected, where .. ": the row shows the total and its price confidence")
  local d = SC.detail()
  local m = d.money
  T.eq(m["To buy"], SC.coins(NW().Money(c.total)), where .. ": To buy = NW.PlanCosts' total")
  local train = c.trainerFees + c.rankFees
  local mats = c.materials + c.tools + c.questItems
  if m.Recipes then T.eq(m.Recipes, SC.coins(NW().Money(c.recipes)), where .. ": Recipes") else T.ok(c.recipes == 0, where .. ": no recipe cost, no line") end
  if m.Training then T.eq(m.Training, SC.coins(NW().Money(train)), where .. ": Training") else T.ok(train == 0, where .. ": no training cost, no line") end
  T.ok(not m.Materials, where .. ": no Materials line (Auction and Vendor instead)")
  if m.Auction then T.eq(m.Auction, SC.coins(NW().Money(c.auction)), where .. ": Auction") else T.ok(c.auction == 0, where .. ": nothing from the auction house, no line") end
  if m.Vendor then T.eq(m.Vendor, SC.coins(NW().Money(c.vendor)), where .. ": Vendor") else T.ok(c.vendor == 0, where .. ": nothing from vendors, no line") end
  T.ok(math.abs(c.auction + c.vendor - mats) < 1, where .. ": Auction + Vendor = materials, tools and quest items")
  T.ok(math.abs(c.recipes + train + c.auction + c.vendor - c.total) < 1, where .. ": Recipes + Training + Auction + Vendor = To buy")
  -- the lines: every recipe, then every material with have/need as the planner counts it
  local rl, ml = {}, {}
  for _, it in ipairs(d.items) do if it.need then ml[#ml + 1] = it else rl[#rl + 1] = it end end
  T.eq(#rl, #c.recipeList, where .. ": one line per recipe")
  T.eq(#ml, #c.list, where .. ": one line per material")
  local bad = 0
  for n, e in ipairs(c.list) do
    local it = ml[n]
    if not (it and it.id == e.id and it.need == e.need and it.have == math.min(e.have, e.need) or (it and it.have == e.have)) then bad = bad + 1 end
  end
  T.eq(bad, 0, where .. ": materials, counts as planned")
  -- a step's Cost is its spend
  local row = SC.selectWhere(function(r) return r.step and r.step.recipe and not r.prep and not r.train and not r.step.blocked end)
  if row then
    local dm = SC.detail().money
    T.eq(dm.Cost, SC.coins(NW().Money(row.step.spend)), where .. ": a step's Cost is its spend")
  end
  T.layout(where .. " / Shopping list", SC.frame())
end

for _, key in ipairs(CRAFT) do
  T.case("shopping list totals: " .. key .. ", skills 1/150/250, both spares modes", function()
    SC.character{ profs = { [key] = 1 }, known = { [key] = "trainer" }, money = 50000000 }
    SC.load()
    SC.open(key)
    SC.tab("Leveling")
    for _, sk in ipairs({ 1, 150, 250 }) do
      local p = WOW.char.profs[key]
      p.rank, p.max = sk, sk < 75 and 75 or sk < 150 and 150 or sk < 225 and 225 or 300
      WOW.fire("SKILL_LINES_CHANGED")
      SC.settle(4)
      for _, mode in ipairs({ "Buy once: extra spares", "Fewer spares" }) do
        SC.pick(SC.menu("Options"), mode)
        SC.settle(2)
        T.eq(NW().db.settings.planSpares, mode == "Fewer spares" and "few" or nil, key .. " " .. sk .. ": the option is set")
        checkShop(("%s %d %s"):format(key, sk, mode == "Fewer spares" and "few" or "extra"), key)
      end
    end
    noErrors(key)
  end)
end

------------------------------------------------------------------------
-- Spares: the option changes quantities and the total; back again restores them
------------------------------------------------------------------------
T.case("spares: Fewer spares lowers counts and the total, Buy once brings them back", function()
  -- (the price planner's plan: a Guide plan's counts are the guide's own, with no spares to lower)
  start("leatherworking", 1, { settings = { planMode = "cheapest" } })
  local m = SC.menu("Options")
  local tip
  for _, e in ipairs(SC.entries(m)) do if e.text == "Fewer spares" then tip = e.desc.tooltip end end
  T.ok(tip, "Fewer spares has a tooltip")
  if tip then
    local lines = {}
    local tt = { SetText = function(_, t) lines[#lines + 1] = t end, AddLine = function(_, t) lines[#lines + 1] = t end }
    tip(tt)
    T.ok(table.concat(lines, " "):find("1 plan in 5", 1, true), "its fact: how often it runs short (" .. table.concat(lines, " ") .. ")")
  end
  local function snap()
    local plan = D().rows.plan
    local c = NW().PlanCosts("leatherworking", plan)
    local crafts = {}
    for _, st in ipairs(plan.steps) do crafts[#crafts + 1] = st.crafts or 0 end
    return c.total, crafts, shopLine().right
  end
  local t1, c1, r1 = snap()
  SC.pick(SC.menu("Options"), "Fewer spares")
  SC.settle(2)
  local t2, c2, r2 = snap()
  T.ok(t2 < t1, ("fewer spares: cheaper (%d < %d)"):format(t2, t1))
  local fewer, more = 0, 0
  for i = 1, math.min(#c1, #c2) do if c2[i] < c1[i] then fewer = fewer + 1 elseif c2[i] > c1[i] then more = more + 1 end end
  T.ok(fewer > 0 and more == 0, ("fewer crafts on %d steps, more on %d"):format(fewer, more))
  T.ok(r2 ~= r1 or t1 - t2 < 100, "the row's total changed")
  SC.pick(SC.menu("Options"), "Buy once: extra spares")
  SC.settle(2)
  local t3, c3 = snap()
  T.eq(t3, t1, "back: the same total")
  T.eq(table.concat(c3, ","), table.concat(c1, ","), "back: the same counts")
  noErrors("spares")
end)

------------------------------------------------------------------------
-- every consumer of plan steps fed blocked, "No recipe" and draft plans
------------------------------------------------------------------------
T.case("consumers: blocked, No recipe and draft plans through every page", function()
  -- blacksmithing 250 without bought plans: "No recipe" rows from 260; tailoring: a blocked step
  SC.character{ profs = { blacksmithing = 250, tailoring = 160, cooking = 120, fishing = 120, alchemy = 100 },
    known = { blacksmithing = "trainer", tailoring = "trainer", cooking = "trainer", alchemy = "trainer" }, money = 50000000 }
  SC.load()
  local nw = NW()
  nw.db.settings.planRecipeItems = true
  SC.open("tailoring")
  SC.tab("Leveling")
  SC.settle(2)
  selectShop()
  SC.detail().buttons["Lock plan"]:Click()
  SC.settle(1)
  local plan = D().rows.plan
  nw.PlanCosts("tailoring", plan)
  local target
  for _, st in ipairs(plan.steps) do
    local r = st.recipe
    if not target and r and st.recipeFirst and st.recipeHow == "ah" then
      WOW.ah[r.recipeItem].age = 9
      nw.InvalidatePlans()
      if nw.Obtainable("tailoring", r) then WOW.ah[r.recipeItem].age = 0 else target = r end
    end
  end
  if T.ok(target, "a recipe bought on the auction house") then
    WOW.ahUpdated()
    SC.settle(3)
  end
  -- Save for alts on the blocked plan (Characters and item tooltips read the saved list)
  selectShop()
  D().W.altCheck:Click()
  SC.settle(1)
  T.ok((D().rows.plan.blocked or 0) >= 1, "tailoring: a blocked step")
  nw.db.settings.planRecipeItems = false
  nw.InvalidatePlans()
  SC.close()
  SC.open("blacksmithing")
  SC.tab("Leveling")
  SC.settle(2)
  local gaps = 0
  for _, st in ipairs(D().rows.plan.steps) do if not st.recipe then gaps = gaps + 1 end end
  T.ok(gaps > 0, "blacksmithing 250: No recipe steps (" .. gaps .. ")")
  T.ok(nw.KitState("blacksmithing") == "draft", "blacksmithing: a draft")
  -- Native: every row and its detail, both professions, every tab
  for _, key in ipairs({ "blacksmithing", "tailoring" }) do
    SC.close(); SC.open(key)
    for _, tab in ipairs(SC.tabs()) do
      if tab.text ~= "Recipes" then
        SC.tab(tab.text)
        for i = 1, #SC.rows() do SC.rows()[i].button:Click(); SC.settle(0.05) end
        T.layout(key .. " / " .. tab.text, SC.frame())
      end
    end
    noErrors("Native " .. key)
  end
  -- the old Professions page in the Nodewalker window, on each plan
  local w = rawget(_G, "NodewalkerWindow")
  if w and not w:IsShown() then w:Show() end
  for _, t in ipairs(WOW.windowTabs or {}) do
    nw.ShowTab(t.key)
    SC.settle(0.5)
  end
  for _, key in ipairs({ "blacksmithing", "tailoring" }) do
    SC.close(); SC.open(key); SC.settle(1)
    for _, t in ipairs(WOW.windowTabs or {}) do
      if tostring(t.label):find("Profession") then nw.ShowTab(t.key); SC.settle(1) end
    end
    noErrors("old Professions page " .. key)
  end
  T.ok(nw.ProfMS and nw.ProfMS.kitPlan ~= nil, "the old page drew a plan")
  -- the Fishing + Cooking plan (its own what-if cooking plan), the fishing pages
  SC.close(); SC.open("fishing")
  for _, tab in ipairs(SC.tabs()) do
    if tab.text ~= "Recipes" then
      SC.tab(tab.text)
      for i = 1, math.min(#SC.rows(), 30) do SC.rows()[i].button:Click(); SC.settle(0.05) end
    end
  end
  noErrors("Fishing + Cooking")
  -- Characters (the saved blocked list), Cooldowns
  SC.close(); SC.open("tailoring")
  for _, tab in ipairs({ "Characters", "Cooldowns" }) do
    local ok = pcall(SC.tab, tab)
    if ok then for i = 1, #SC.rows() do SC.rows()[i].button:Click(); SC.settle(0.05) end end
  end
  noErrors("Characters, Cooldowns")
  -- item tooltips that read the saved list (TT.Needs) for each item on it
  local TT = nw.Tooltips
  local c = nw.PlanCosts("tailoring", D().rows.plan or nw.BuildPlan("tailoring", 160, 300))
  for _, e in ipairs(c.list) do
    GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    if TT and TT.Needs then TT.Needs(GameTooltip, e.id) end
    if TT and TT.Recipe then TT.Recipe(GameTooltip, e.id) end
    GameTooltip:Hide()
  end
  noErrors("tooltips")
  -- the next-step box of the old page
  if nw.ProfMS and nw.RefreshProfessions then nw.RefreshProfessions() end
  SC.settle(1)
  noErrors("refresh")
end)
