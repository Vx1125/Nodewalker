-- Guide plans (settings.planMode, the default): the plan follows Professions/Routes.lua with the
-- guide's own craft counts, so a new character's shopping list is the guide's material list,
-- bracket by bracket (tools/harness/routes_site.lua: the lists of wow-professions.com/forever as
-- read 2026-12-14). Where the plan cannot give the guide's number, EXCEPT says what it gives and
-- why. Also: the fallbacks (the route's alternative, then the price planner), part of a step,
-- Guide / Cheapest in Options, plans locked before there were guide plans, and the Shopping
-- list's Auction house and Vendor groups. All against the mock.

local SITE = dofile(HARNESS_DIR .. "/routes_site.lua")
local CRAFT = { "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid" }
local function NW() return SC.NW end
local function D() return SC.NW.Native.Debug() end
local function selectShop() return SC.selectWhere(function(r) return r.shop end) end
local function noErrors(where)
  local errs = T.errorsSince()
  T.eq(#errs, 0, where .. ": Lua errors")
  for _, e in ipairs(errs) do T.fail("  " .. e.msg) end
end

-- [profession][bracket from][itemID] = what the plan gives where that is not the guide's number
local VIALS = "the guide rounds vials up to the vendor's stack of 5"
local EXCEPT = {
  alchemy = { [1] = { [3371] = { 153, VIALS } }, [150] = { [3372] = { 87, VIALS } }, [225] = { [3372] = { 78, VIALS }, [8925] = { 68, VIALS } } },
  enchanting = { [150] = { [3372] = { 41, VIALS } }, [225] = { [8925] = { 52, VIALS } } },
  -- the guide's "240-300 minimum" names Thorium Bar and Star Ruby only, and no combination of its
  -- own steps adds up to 870 bars: 17 Imperial Plate Bracers (340) + 22 Radiant Boots (308) + 10
  -- Radiant Leggings (200) = 848. The other items of that bracket (the 240-255 Rapiers') aren't compared.
  blacksmithing = { [240] = { [12359] = { 848, "the guide's own steps add up to 848" }, only = true } },
}

-- what the plan buys for the steps starting in from .. to - 1 (materials, tool parts, quest items)
local function bought(plan, from, to)
  local t = {}
  for _, st in ipairs(plan.steps) do
    if st.from >= from and st.from < to and st.bought then
      for _, part in ipairs({ st.bought.mats, st.bought.tools, st.bought.quest }) do
        for id, n in pairs(part) do t[id] = (t[id] or 0) + n end
      end
    end
  end
  -- (tools bought as they are, a Blacksmith Hammer, are on no guide list)
  for _, list in pairs(NW().TOOLS) do for _, tool in ipairs(list) do if not tool[3] then t[tool[1]] = nil end end end
  return t
end
local function name(id) return (NW().ItemName(id) or "item") .. " (" .. id .. ")" end

for _, key in ipairs(CRAFT) do
  T.case("guide plan: " .. key .. " 1-300 buys the guide's materials, bracket by bracket", function()
    -- a new character (skill 1, Apprentice) that can get every recipe of the route
    SC.character{ profs = { [key] = { rank = 1, max = 75 } }, known = { [key] = "all" }, money = 50000000 }
    SC.load()
    T.eq(NW().PlanMode(key), "guide", "Guide is the default")
    local plan = NW().BuildPlan(key, 1, 300)
    NW().PlanCosts(key, plan)
    T.ok(plan.guide, "a guide plan")
    T.eq(plan.blocked, 0, "no blocked step")
    T.eq(plan.gaps, 0, "no gap")
    T.eq(plan.steps[1].from, 1, "from 1"); T.eq(plan.steps[#plan.steps].to, 300, "to 300")
    local spare = 0
    for i, st in ipairs(plan.steps) do
      if i > 1 then T.eq(st.from, plan.steps[i - 1].to, "steps join up at " .. st.from) end
      spare = spare + (st.spare or 0)
    end
    -- every step of the default route has the guide's count, but Blacksmithing 240-245
    if key ~= "blacksmithing" then T.eq(spare, 0, "no spare crafts") end
    for _, br in ipairs(SITE[key]) do
      local ours = bought(plan, br[1], br[2])
      local ex = EXCEPT[key] and EXCEPT[key][br[1]] or {}
      local where = ("%s %d-%d"):format(key, br[1], br[2])
      for id, n in pairs(br[3]) do
        local e = ex[id]
        if e then
          T.eq(ours[id] or 0, e[1], ("%s %s: %d where the guide lists %d (%s)"):format(where, name(id), e[1], n, e[2]))
          T.note(("%s %s: plan %d, guide %d: %s"):format(where, name(id), e[1], n, e[2]))
        else
          T.eq(ours[id] or 0, n, where .. " " .. name(id))
        end
      end
      if not ex.only then
        for id, n in pairs(ours) do if not br[3][id] then T.fail(("%s: %d %s bought, not on the guide's list"):format(where, n, name(id))) end end
      end
    end
    noErrors(key)
  end)
end

-- the owner's case, through the page: a new blacksmith, Level to 150
T.case("guide plan: Blacksmithing 1-150 on the Shopping list page is the guide's list plus the hammer", function()
  SC.character{ profs = { blacksmithing = { rank = 1, max = 75 } }, known = { blacksmithing = "trainer" }, money = 50000000 }
  SC.load()
  SC.open("blacksmithing")
  SC.tab("Leveling")
  NW().charDB.profTarget = NW().charDB.profTarget or {}
  local plan = NW().BuildPlan("blacksmithing", 1, 150)
  local list = NW().ShoppingList("blacksmithing", plan)
  local got = {}
  for _, e in ipairs(list) do got[e.id] = e.need end
  local want = { [2835] = 198, [2842] = 14, [2836] = 120, [2841] = 238, [2838] = 90, [3575] = 60, [2605] = 10, [5956] = 1 }
  for id, n in pairs(want) do T.eq(got[id] or 0, n, name(id)) end
  for id, n in pairs(got) do if not want[id] then T.fail(("%d %s on the list, not on the guide's"):format(n, name(id))) end end
  -- the steps and their counts are the guide's
  local steps = {}
  for _, st in ipairs(plan.steps) do steps[#steps + 1] = ("%d-%d %s x%d"):format(st.from, st.to, st.recipe.name, st.crafts) end
  T.eq(table.concat(steps, "; "), "1-25 Rough Sharpening Stone x30; 25-75 Rough Grinding Stone x84; 75-84 Coarse Grinding Stone x60; "
    .. "84-95 Rough Bronze Leggings x11; 95-100 Patterned Bronze Bracers x5; 100-115 Heavy Grinding Stone x30; "
    .. "115-126 Patterned Bronze Bracers x11; 126-136 Silvered Bronze Boots x10; 136-140 Silvered Bronze Gauntlets x4; "
    .. "140-150 Green Iron Bracers x10", "the guide's steps")
  -- Keep: all 60 Coarse Grinding Stones are spoken for by later steps, and none is made first
  local prep = NW().PlanPrep("blacksmithing", plan)
  T.ok(not next(prep), "nothing to make first")
  T.eq(plan.steps[3].keep and plan.steps[3].keep[1], 60, "Keep 60 Coarse Grinding Stone")
  -- the page: Level to 150, then the Shopping list's rows are that list
  SC.pick(SC.menu("Level to"), "150")
  SC.settle(2)
  selectShop()
  local shown = {}
  for _, it in ipairs(SC.detail().items) do if it.need and it.id then shown[it.id] = it.need end end
  for id, n in pairs(want) do T.eq(shown[id] or 0, n, "on the page: " .. name(id)) end
  T.layout("blacksmithing 1-150 shopping list", SC.frame())
  noErrors("blacksmithing 1-150")
end)

T.case("guide plan: part of a step gets its share of the guide's count", function()
  SC.character{ profs = { blacksmithing = { rank = 1, max = 75 } }, known = { blacksmithing = "all" } }
  SC.load()
  local function crafts(from, to, recipe)
    local n = 0
    for _, st in ipairs(NW().BuildPlan("blacksmithing", from, to).steps) do if st.recipe and st.recipe.name == recipe then n = n + st.crafts end end
    return n
  end
  -- Green Iron Bracers: 140-150 x10 and 150-175 x30 in the guide
  T.eq(crafts(140, 145, "Green Iron Bracers"), 5, "level to 145: 5 of the 10")
  T.eq(crafts(145, 150, "Green Iron Bracers"), 5, "from 145: the other 5")
  T.eq(crafts(1, 300, "Green Iron Bracers"), 40, "all of it: 40")
  -- Coarse Grinding Stone 75-84 x60, green all the way: the two parts always add up to 60
  for sk = 76, 83 do
    local a, b = crafts(75, sk, "Coarse Grinding Stone"), crafts(sk, 84, "Coarse Grinding Stone")
    T.ok(a > 0 and b > 0, ("split at %d: both parts have crafts (%d, %d)"):format(sk, a, b))
    T.eq(a + b, 60, "split at " .. sk .. ": 60 in all")
  end
  -- Rough Sharpening Stone 1-25 x30: one craft a point while it is orange (to 15), the rest after
  T.eq(crafts(1, 15, "Rough Sharpening Stone"), 14, "the orange points take one craft each")
  T.eq(crafts(15, 25, "Rough Sharpening Stone"), 16, "the other 16 crafts go to the yellow points")
end)

T.case("guide plan: a skipped step takes the route's alternative, else the price planner", function()
  SC.character{ profs = { alchemy = { rank = 1, max = 75 }, blacksmithing = { rank = 1, max = 75 } },
    known = { alchemy = "trainer", blacksmithing = "trainer" }, faction = "Horde" }
  SC.load()
  local function at(key, sk)
    for _, st in ipairs(NW().BuildPlan(key, 1, 300).steps) do if st.from <= sk and sk < st.to then return st end end
  end
  local function others(key, skip)
    local t = {}
    for _, st in ipairs(NW().BuildPlan(key, 1, 300).steps) do
      if not (st.to > skip[1] and st.from < skip[2]) then t[#t + 1] = ("%d-%d %s x%d"):format(st.from, st.to, st.recipe and st.recipe.name or "-", st.crafts) end
    end
    return table.concat(t, "; ")
  end
  -- Alchemy 70-90: Elixir of Minor Fortitude x23, or Rage Potion x20 (a vendor's recipe)
  T.eq(at("alchemy", 80).recipe.name, "Elixir of Minor Fortitude", "the route's own step first")
  local before = others("alchemy", { 70, 90 })
  NW().SkipRecipe("alchemy", "Elixir of Minor Fortitude", true)
  SC.settle(2)
  local a, b = at("alchemy", 70), at("alchemy", 80)
  T.eq(b.recipe.name, "Rage Potion", "skipped: the route's alternative")
  T.eq(a.crafts + (a ~= b and b.crafts or 0), 20, "with the guide's count for it (20)")
  T.eq(others("alchemy", { 70, 90 }), before, "the other steps as they were")
  NW().SkipRecipe("alchemy", "Rage Potion", true)
  SC.settle(2)
  local c = at("alchemy", 80)
  T.ok(c.recipe and c.recipe.name ~= "Rage Potion" and c.recipe.name ~= "Elixir of Minor Fortitude",
    "both skipped: the price planner's recipe there (" .. (c.recipe and c.recipe.name or "none") .. ")")
  T.eq(others("alchemy", { 70, 90 }), before, "the other steps still as they were")
  T.eq(NW().BuildPlan("alchemy", 1, 300).gaps, 0, "no gap")
  NW().SkipRecipe("alchemy", "Rage Potion", false); NW().SkipRecipe("alchemy", "Elixir of Minor Fortitude", false)
  SC.settle(2)
  T.eq(at("alchemy", 80).recipe.name, "Elixir of Minor Fortitude", "put back: the route's step again (a draft)")

  -- Blacksmithing 84-95 Rough Bronze Leggings has no alternative on the route: the price planner for those points
  local bBefore = others("blacksmithing", { 84, 95 })
  NW().SkipRecipe("blacksmithing", "Rough Bronze Leggings", true)
  SC.settle(2)
  local plan = NW().BuildPlan("blacksmithing", 1, 300)
  for _, st in ipairs(plan.steps) do
    if st.to > 84 and st.from < 95 then
      T.ok(st.recipe and st.recipe.name ~= "Rough Bronze Leggings", ("%d-%d: %s"):format(st.from, st.to, st.recipe and st.recipe.name or "none"))
      T.ok(st.from >= 84 and st.to <= 95, "only those points")
    end
  end
  T.eq(plan.gaps, 0, "no gap"); T.eq(plan.blocked, 0, "nothing blocked")
  T.eq(others("blacksmithing", { 84, 95 }), bBefore, "the other steps as they were")
  noErrors("skips")
end)

T.case("guide plan: a recipe the character can't get gives way, and a locked plan takes the alternative on Skip", function()
  -- Blue Suede Shoes (235-265) is a dropped pattern: without one listed, the vendor's Wicked Leather Gauntlets
  SC.character{ profs = { leatherworking = { rank = 1, max = 75 } }, known = { leatherworking = "trainer" }, faction = "Horde" }
  SC.load()
  local nw = NW()
  local function at(sk)
    for _, st in ipairs(nw.BuildPlan("leatherworking", 1, 300).steps) do if st.from <= sk and sk < st.to then return st end end
  end
  local shoes
  for _, r in ipairs(nw.RECIPES.leatherworking) do if r.name == "Blue Suede Shoes" then shoes = r end end
  WOW.ah[shoes.recipeItem] = nil
  WOW.ahUpdated(); SC.settle(3)
  T.ok(not nw.Obtainable("leatherworking", shoes), "the pattern can't be had")
  T.eq(at(240).recipe.name, "Wicked Leather Gauntlets", "no pattern on the auction house: the route's alternative")
  T.eq(at(240).crafts, 36, "with the guide's count")
  WOW.ah[shoes.recipeItem] = { price = 50000, age = 0 }
  WOW.ahUpdated(); SC.settle(3)
  T.eq(at(240).recipe.name, "Blue Suede Shoes", "listed: the route's own step (the draft follows)")
  -- locked: the listing going away blocks the step and proposes the alternative; nothing changes by itself
  T.ok(nw.LockPlan("leatherworking"), "locked")
  WOW.ah[shoes.recipeItem] = nil
  WOW.ahUpdated(); SC.settle(3)
  local st = at(240)
  T.eq(st.recipe.name, "Blue Suede Shoes", "locked: the step stays")
  T.ok(st.blocked, "and shows as blocked (" .. tostring(st.blocked) .. ")")
  T.eq(st.proposal and st.proposal[1] and st.proposal[1].name, "Wicked Leather Gauntlets", "the proposal is the route's alternative")
  local before = {}
  for _, s in ipairs(nw.BuildPlan("leatherworking", 1, 300).steps) do if s.to <= 235 or s.from >= 265 then before[#before + 1] = s.from .. s.recipe.name .. s.crafts end end
  T.ok(nw.ReplaceBlocked("leatherworking", "Blue Suede Shoes"), "Replace")
  SC.settle(2)
  T.eq(at(240).recipe.name, "Wicked Leather Gauntlets", "replaced by the alternative")
  T.eq(at(240).crafts, 36, "with the guide's count")
  T.eq(select(1, nw.KitState("leatherworking")), "locked", "still locked")
  local after = {}
  for _, s in ipairs(nw.BuildPlan("leatherworking", 1, 300).steps) do if s.to <= 235 or s.from >= 265 then after[#after + 1] = s.from .. s.recipe.name .. s.crafts end end
  T.eq(table.concat(after, "|"), table.concat(before, "|"), "the rest of the locked plan as it was")
  -- Skip on a locked plan: Embossed Leather Pants (70-80 x10) -> Embossed Leather Gloves (x14), only there
  nw.SkipRecipe("leatherworking", "Embossed Leather Pants", true)
  SC.settle(2)
  local g = at(75)
  T.eq(g.recipe.name, "Embossed Leather Gloves", "locked + Skip: the route's alternative")
  local n = 0
  for _, s in ipairs(nw.BuildPlan("leatherworking", 70, 80).steps) do n = n + s.crafts end
  T.eq(n, 14, "70-80 with the guide's count for the alternative (14)")
  noErrors("unobtainable")
end)

T.case("guide plan: Options has Guide and Cheapest; a draft follows the choice", function()
  SC.character{ profs = { blacksmithing = { rank = 1, max = 75 } }, known = { blacksmithing = "trainer" }, money = 50000000 }
  SC.load()
  SC.open("blacksmithing")
  SC.tab("Leveling")
  SC.settle(2)
  local function checked()
    local t = {}
    for _, e in ipairs(SC.entries(SC.menu("Options"))) do if e.text then t[e.text] = e end end
    return t
  end
  local e = checked()
  T.ok(e["Guide"] and e["Cheapest"], "Guide and Cheapest are in Options")
  T.ok(D().rows.plan.guide, "the page shows a guide plan")
  T.eq(D().rows.plan.steps[3].recipe.name, "Coarse Grinding Stone", "its third step is the guide's")
  SC.pick(SC.menu("Options"), "Cheapest")
  SC.settle(2)
  T.eq(NW().db.settings.planMode, "cheapest", "Cheapest: settings.planMode")
  T.ok(not D().rows.plan.guide, "the page shows the price planner's plan")
  T.eq(select(1, NW().KitState("blacksmithing")), "draft", "a draft")
  T.layout("cheapest", SC.frame())
  SC.pick(SC.menu("Options"), "Guide")
  SC.settle(2)
  T.eq(NW().db.settings.planMode, "guide", "Guide: settings.planMode")
  T.ok(D().rows.plan.guide, "the guide plan again")
  -- a locked guide plan stays through price changes
  T.ok(NW().LockPlan("blacksmithing"), "locked")
  local function sig() local t = {} for _, st in ipairs(NW().BuildPlan("blacksmithing", 1, 300).steps) do t[#t + 1] = st.from .. st.recipe.name .. st.crafts end return table.concat(t, "|") end
  local s1 = sig()
  for id, a in pairs(WOW.ah) do if type(a) == "table" and a.price then a.price = a.price * 3 + 7 end end
  WOW.ahUpdated(); SC.settle(3)
  T.eq(sig(), s1, "locked: the same steps and counts after every price changed")
  -- your choice re-plans this character's locked plan too
  SC.pick(SC.menu("Options"), "Cheapest")
  SC.settle(2)
  T.eq(select(1, NW().KitState("blacksmithing")), "draft", "choosing Cheapest: a new draft")
  T.ok(not D().rows.plan.guide, "the price planner's")
  T.layout("guide options", SC.frame())
  noErrors("options")
end)

T.case("guide plan: a plan locked before guide plans existed stays as it is", function()
  SC.character{ profs = { tailoring = 40 }, known = { tailoring = "trainer" }, money = 50000000 }
  SC.load()
  local nw = NW()
  -- as the earlier version left it: a locked price-planner plan, no planMode in the settings, no mode on the kit
  nw.SetPlanMode("cheapest")
  local plan = nw.BuildPlan("tailoring", 40, 300)
  T.ok(nw.LockPlan("tailoring"), "locked (the price planner's plan)")
  local function sig() local t = {} for _, st in ipairs(nw.BuildPlan("tailoring", 40, 300).steps) do t[#t + 1] = st.from .. "-" .. st.to .. (st.recipe and st.recipe.name or "-") .. st.crafts end return table.concat(t, "|") end
  local s1 = sig()
  local list1 = {}
  for _, e in ipairs(nw.ShoppingList("tailoring", nw.BuildPlan("tailoring", 40, 300))) do list1[#list1 + 1] = e.id .. ":" .. e.need end
  table.sort(list1)
  nw.db.settings.planMode, nw.db.settings.planModeAt = nil, nil
  T.eq(nw.charDB.planKit.tailoring.mode, nil, "the old plan carries no mode")
  nw.InvalidatePlans(true)
  SC.settle(3)
  T.eq(nw.PlanMode("tailoring"), "guide", "the default is Guide now")
  local p2 = nw.BuildPlan("tailoring", 40, 300)
  T.ok(not p2.guide, "the locked plan is still the price planner's")
  T.eq(select(1, nw.KitState("tailoring")), "locked", "still locked")
  T.eq(sig(), s1, "the same steps and counts")
  local list2 = {}
  for _, e in ipairs(nw.ShoppingList("tailoring", p2)) do list2[#list2 + 1] = e.id .. ":" .. e.need end
  table.sort(list2)
  T.eq(table.concat(list2, ","), table.concat(list1, ","), "the same shopping list")
  -- an auction scan and a reload later, the same
  WOW.ahUpdated(); SC.settle(3)
  T.eq(sig(), s1, "after a scan: the same")
  -- Re-plan is the way to a guide plan
  nw.RebuildKit("tailoring")
  SC.settle(2)
  T.ok(nw.BuildPlan("tailoring", 40, 300).guide, "Re-plan: a guide plan")
  -- a strategy chosen for the price planner keeps the price planner (login rule)
  noErrors("old locked plan")
end)

T.case("guide plan: tools the route makes as steps aren't bought or made twice", function()
  SC.character{ profs = { enchanting = { rank = 1, max = 75 }, engineering = { rank = 1, max = 75 } },
    known = { enchanting = "all", engineering = "all" } }
  SC.load()
  local p = SC.plan("enchanting", 1, 300)
  T.eq(#p.tools, 0, "enchanting: every rod is a step of the route, none a separate tool (" .. #p.tools .. ")")
  local rods = 0
  for _, s in ipairs(p.shopping) do if s.id == 6217 then rods = s.need end end
  T.eq(rods, 1, "one Copper Rod on the list")
  local e = SC.plan("engineering", 1, 300)
  local ids = {}
  for _, t in ipairs(e.tools) do ids[#ids + 1] = t.item end
  table.sort(ids)
  T.eq(table.concat(ids, ", "), "5956, 10498", "engineering: the Blacksmith Hammer and the Gyromatic Micro-Adjustor; the Arclight Spanner is a step")
end)

------------------------------------------------------------------------
-- The Shopping list: what vendors sell, at the vendor's price, under its own header and total
------------------------------------------------------------------------
T.case("shopping list: vendor items under Vendor at the vendor's price; Auction + Vendor + Recipes + Training = To buy; Search AH leaves them out", function()
  -- thread is cheaper on the auction house here: it is still a vendor's item at the vendor's price
  SC.character{ profs = { tailoring = { rank = 1, max = 75 } }, known = { tailoring = "trainer" }, money = 50000000 }
  SC.load()
  local nw = NW()
  local COARSE, FINE = 2320, 2321
  WOW.ah[COARSE] = { price = 1, age = 0 }; WOW.ah[FINE] = { price = 2, age = 0 }
  WOW.ahUpdated(); SC.settle(3)
  rawset(_G, "AuctionHouseFrame", CreateFrame("Frame", "AuctionHouseFrame", UIParent))
  SC.open("tailoring")
  SC.tab("Leveling")
  SC.settle(2)
  selectShop()
  local c = nw.PlanCosts("tailoring", D().rows.plan)
  local d = SC.detail()
  T.eq(table.concat(d.groups, ", "), "Auction house, Vendor", "two groups, the auction house's first")
  local byId, lastAH, firstVendor = {}, 0, nil
  for i, it in ipairs(d.items) do
    if it.need then
      byId[it.id] = it
      if it.group == "Vendor" then firstVendor = firstVendor or i else lastAH = i end
      T.eq(it.group == "Vendor", nw.IsVendor(it.id) and true or false, (it.text or "?") .. ": under Vendor only when a vendor sells it")
    end
  end
  T.ok(firstVendor and firstVendor > lastAH, "the Vendor group comes after the auction items")
  for _, id in ipairs({ COARSE, FINE }) do
    local it = byId[id]
    if T.ok(it, name(id) .. " is on the list") then
      T.eq(it.group, "Vendor", name(id) .. ": under Vendor")
      local v = nw.VENDOR_PRICES[id]
      T.eq(it.cost, SC.coins(nw.Money(v * math.max(0, it.need - it.have))), name(id) .. ": at the vendor's price, not the auction's")
    end
  end
  for _, e in ipairs(c.list) do if nw.IsVendor(e.id) then T.eq(e.src, "vendor", name(e.id) .. ": NW.PlanCosts prices it at the vendor") end end
  local m = d.money
  T.ok(m.Auction and m.Vendor and m["To buy"], "Auction, Vendor and To buy lines")
  T.ok(not m.Materials, "no Materials line")
  T.eq(m.Auction, SC.coins(nw.Money(c.auction)), "Auction")
  T.eq(m.Vendor, SC.coins(nw.Money(c.vendor)), "Vendor")
  local vendorSum = 0
  for _, e in ipairs(c.list) do if nw.IsVendor(e.id) then vendorSum = vendorSum + (e.cost or 0) end end
  T.ok(math.abs(vendorSum - c.vendor) < 1, "Vendor is the vendor rows' sum")
  local train = c.trainerFees + c.rankFees
  T.ok(math.abs(c.auction + c.vendor + c.recipes + train - c.total) < 1, "Auction + Vendor + Recipes + Training = To buy (NW.PlanCosts)")
  -- (shown amounts are rounded to the copper, one by one)
  local shownSum = (m.Auction or 0) + (m.Vendor or 0) + (m.Recipes or 0) + (m.Training or 0)
  -- (large amounts are shown without their copper and silver)
  T.ok(math.abs(shownSum - m["To buy"]) <= math.max(4, m["To buy"] / 1000), ("and as shown on the page (%d + %d + %d + %d = %d, To buy %d)"):format(m.Auction or 0, m.Vendor or 0, m.Recipes or 0, m.Training or 0, shownSum, m["To buy"]))
  T.layout("shopping list groups", SC.frame())
  -- Search AH: the auction items, none a vendor sells
  WOW.ahSearches = {}
  T.ok(d.buttons["Search AH"] and d.buttons["Search AH"]:IsEnabled(), "Search AH is offered")
  d.buttons["Search AH"]:Click()
  SC.settle(0.5)
  local s = WOW.ahSearches[#WOW.ahSearches]
  if T.ok(s, "a search went to Auctionator") then
    local got, n = {}, 0
    for _, t in ipairs(s.terms or {}) do got[type(t) == "table" and t.searchString or t] = true; n = n + 1 end
    T.ok(n > 0, "searched " .. n .. " items")
    for _, e in ipairs(c.list) do
      local nm = nw.ItemName(e.id)
      if e.buy > 0 and nm then
        if nw.IsVendor(e.id) then T.ok(not got[nm], nm .. ": not searched for (a vendor sells it)")
        else T.ok(got[nm], nm .. ": searched for") end
      end
    end
  end
  noErrors("shopping list groups")
end)
