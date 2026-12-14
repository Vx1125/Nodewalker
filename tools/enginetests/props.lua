-- The planner's properties. Each P.<name>(c, check) sets up case c and reports sub-checks through
-- check(sub, ok, detail, metric). Written against the public engine API only, so the same file
-- measures the engine before and after a change. A sub-check whose name starts with "(info)" is
-- reported but does not fail the run.
P = {}
local function plan(c, from) return NW.BuildPlan(c.key, from or c.from, c.to) end
local function hasKitV2() return NW.KitState ~= nil end
local function costsOf(c, p) return p.costs or (NW.PlanCosts and NW.PlanCosts(c.key, p)) end

-- Native.lua's shopping-detail arithmetic as shipped at 4776ca3 (detail.leveling, shop row)
local function legacyDetail(key, p)
  local _, total = NW.ShoppingList(key, p)
  local seen, rcost = {}, 0
  for _, stp in ipairs(p.steps) do
    local r = (stp.needsRecipe or stp.fee) and stp.recipe
    if r and not seen[r.name] then
      seen[r.name] = true
      local id = r.recipeItem
      local owned = id and (NW.ItemCount(id) or 0) > 0
      local price = stp.fee
      if not price and id then price = NW.Price(id) end
      if price and not owned then rcost = rcost + price end
    end
  end
  return rcost + (total or 0)
end
-- Native.lua's "Keep N" as shipped at 4776ca3 (build.leveling keepOf)
local function legacyKeep(p, i)
  local a = p.steps[i]
  local made = a.recipe and a.recipe.item
  if not made then return nil end
  local n = 0
  for j = i + 1, #p.steps do
    local b = p.steps[j]
    for _, re in ipairs(b.recipe and b.recipe.reagents or {}) do if re[1] == made then n = n + re[2] * (b.crafts or 0) end end
  end
  if n > 0 then return math.min(n, (a.crafts or n) * (a.recipe.yield or 1)) end
end
local function keepOf(p, i)
  -- an engine with NW.PlanCosts says what to keep itself (step.keep); before that the page worked it out
  if NW.PlanCosts then local k = p.steps[i].keep; return k and k[1] or nil end
  return legacyKeep(p, i)
end

-- P-buy: buy exactly the list and the plan's recipes; the next plan has the same recipes and asks for nothing
function P.buy(c, check)
  H.setup(c)
  local p1 = plan(c)
  local names1, rec1 = H.pointNames(p1), {}
  for _, r in ipairs(H.planRecipes(p1)) do rec1[r.name] = true end
  H.buyAll(c.key, p1)
  local p2 = plan(c)
  local names2 = H.pointNames(p2)
  check("recipes unchanged after buying", names1 == names2, H.diffSeq(names1, names2))
  local n, what = H.toBuy(c.key, p2)
  check("nothing more to buy", n == 0, what:sub(1, 160))
  local extra
  for _, r in ipairs(H.planRecipes(p2)) do
    if not rec1[r.name] and not (r.recipeItem and (M.bags[r.recipeItem] or 0) > 0) then extra = r.name end
  end
  check("no new recipe to get", extra == nil, extra)
end

-- P-stable: once bought, nothing but the player changes the recipes
function P.stable(c, check)
  H.setup(c)
  local key = c.key
  H.buyAll(key, plan(c))
  local ref = H.pointNames(plan(c))
  local function same(sub, also)
    local p = plan(c)
    local now = H.pointNames(p)
    check(sub .. ": recipes unchanged", ref == now, H.diffSeq(ref, now))
    if also then local n, what = H.toBuy(key, p); check(sub .. ": nothing more to buy", n == 0, what:sub(1, 160)) end
    ref = now
  end
  H.perturb((c.seed or 1) + 100, 0.2); same("price scan 20%", true)
  H.perturb((c.seed or 1) + 200, 0.8); same("price scan 80%", true)
  -- a login where item info has not arrived, then its arrival
  local rl = H.ids()
  local waiting = {}
  for _, id in ipairs(rl) do if not M.ah[id] then M.unloaded[id] = true; waiting[#waiting + 1] = id end end
  M.reload(); same("reopen before item info")
  M.deliverItemInfo(waiting); same("item info arrives")
  M.reload(); same("reopen (reload)", true)
  local kit = NW.charDB.planKit and NW.charDB.planKit[key]
  if kit and kit.sig then kit.sig = tostring(kit.sig):gsub("^k%d+", "k1") end
  M.reload(); same("addon version change")
  -- the pattern you bought stops being listed
  for _, r in ipairs(H.planRecipes(plan(c))) do if r.recipeItem and M.ah[r.recipeItem] then M.age[r.recipeItem] = 5 end end
  M.newScan(); same("bought recipe's price goes stale", true)
  -- skill-ups (or learning the profession): the plan's tail is the same plan
  if c.learned then
    for _, k in ipairs({ 1, 7, 20 }) do
      local s = c.from + k
      if s < c.to then
        local tail = H.pointNames(plan(c), s)
        M.setSkill(key, s)
        local now = H.pointNames(plan(c, s))
        check("skill-up: rest of the plan unchanged", tail == now, H.diffSeq(tail, now))
      end
    end
  else
    local before = H.pointNames(plan(c))
    M.skill[NW.PROF_BY_KEY[key].name] = { 1, 75 }
    H.know(key, 1)
    M.fire("SKILL_LINES_CHANGED"); M.advance(4)
    local now = H.pointNames(plan(c))
    check("learning the profession: plan unchanged", before == now, H.diffSeq(before, now))
  end
end

-- P-sim: craft along the bought list with real skill-up chances
function P.sim(c, check)
  H.setup(c)
  local key = c.key
  H.buyAll(key, plan(c))
  local p = plan(c)
  local runs = c.runs or 200
  local luck, defect, ex = H.simMany(key, p, runs)
  check("never short except through bad luck", defect == 0, ex and (("%d of %d runs: %s"):format(defect, runs, ex)))
  local crafts, spare = H.planCrafts(p)
  local cs = costsOf(c, p)
  check("short through bad luck in under 2% of runs", (luck + defect) / runs < 0.02, ("%d of %d"):format(luck + defect, runs),
    { short = luck + defect, runs = runs, crafts = crafts, spare = spare })
end

-- P-gate: no step on a recipe the character cannot get
function P.gate(c, check)
  H.setup(c)
  local key = c.key
  local function scan(sub, p)
    local bad
    for _, st in ipairs(p.steps) do
      if st.recipe and not st.blocked then
        local ok, why = H.obtainable(key, st.recipe)
        if not ok then bad = ("%d-%d %s: %s [%s]"):format(st.from, st.to, st.recipe.name, why, st.recipe.where or "") break end
      end
    end
    check(sub, bad == nil, bad)
  end
  local p = plan(c)
  scan("fresh plan: every recipe obtainable", p)
  -- buy the materials but not the recipes; then every auction listing of a recipe disappears
  local list = NW.ShoppingList(key, p)
  for _, e in ipairs(list) do if e.buy > 0 then M.bags[e.id] = (M.bags[e.id] or 0) + e.buy end end
  M.bagsChanged()
  local _, il = H.ids()
  for _, id in ipairs(il) do if M.ah[id] then M.age[id] = 9 end end
  M.newScan()
  scan("listings gone after buying: unobtainable steps are replaced or shown blocked", plan(c))
end

-- P-aba: the plan never returns to a recipe it left
function P.aba(c, check)
  H.setup(c)
  local p = plan(c)
  local a = H.aba(p)
  check("fresh plan", a == "", a)
  H.buyAll(c.key, p)
  a = H.aba(plan(c)); check("after buying", a == "", a)
  H.perturb((c.seed or 1) + 300, 0.3)
  a = H.aba(plan(c)); check("after a price scan", a == "", a)
end

-- P-parts: every part of this profession a step consumes is bought at a real price or made by a
-- recipe the character has by then; what earlier steps leave covers what later steps count on
function P.parts(c, check)
  H.setup(c)
  local key = c.key
  local p = plan(c)
  local prep = NW.PlanPrep(key, p)
  local bad, badPrep, badKeep
  for i, st in ipairs(p.steps) do
    for _, re in ipairs(st.recipe and st.recipe.reagents or {}) do
      local id = re[1]
      local mr, mk = NW.RecipeFor(id)
      if mr and mk == key then
        local maker = H.partRecipe(key, st, id)
        if maker then
          if not H.makeable(key, maker, st.from) then bad = bad or ("%d-%d %s: part %s is made by a recipe not available at %d"):format(st.from, st.to, st.recipe.name, maker.name, st.from) end
        else
          local earlier = false
          for j = 1, i - 1 do if p.steps[j].recipe and p.steps[j].recipe.item == id then earlier = true end end
          if not earlier and not NW.BuyPrice(id) and (M.bags[id] or 0) == 0 then
            bad = bad or ("%d-%d %s: part %d is neither made nor has a buy price"):format(st.from, st.to, st.recipe.name, id)
          end
        end
      end
    end
    for _, e in ipairs(prep[st] or {}) do
      if not H.makeable(key, e.recipe, st.from) then badPrep = badPrep or ("%d-%d %s: make first %s, not available at %d"):format(st.from, st.to, st.recipe.name, e.recipe.name, st.from) end
    end
    local k = keepOf(p, i)
    if k and k > (st.to - st.from) * (st.recipe.yield or 1) + (M.bags[st.recipe.item] or 0) then
      badKeep = badKeep or ("%d-%d %s: Keep %d, but the step is only sure to make %d"):format(st.from, st.to, st.recipe.name, k, (st.to - st.from) * (st.recipe.yield or 1))
    end
  end
  check("consumed parts are bought at a real price or made by a recipe you have", bad == nil, bad)
  check("make-first rows use recipes available at that step", badPrep == nil, badPrep)
  check("Keep N is no more than the step is sure to make", badKeep == nil, badKeep)
  H.buyAll(key, p)
  local kind, text = H.simulate(key, plan(c), 1, "min")
  check("with every craft a skill-up, later steps still have their parts", kind == nil, text)
end

-- P-totals: one total. Shopping-list row = its detail = sum of the steps (recipes and fees once)
function P.totals(c, check)
  H.setup(c)
  local key = c.key
  local function sums(p)
    local row, steps = p.spend, 0
    for _, st in ipairs(p.steps) do steps = steps + (st.spend or 0) end
    local cs = costsOf(c, p)
    local detail
    if cs then
      detail = (cs.materials or 0) + (cs.recipes or 0) + (cs.trainerFees or 0) + (cs.rankFees or 0) + (cs.tools or 0) + (cs.questItems or 0)
      row = cs.total
    else
      detail = legacyDetail(key, p)
    end
    return row, detail, steps, cs
  end
  local function near(a, b) return math.abs(a - b) <= 1 + 1e-6 * math.max(math.abs(a), math.abs(b)) end
  local function three(sub, p)
    local row, detail, steps, cs = sums(p)
    check(sub .. ": row = detail", near(row, detail), ("row %d, detail %d (%.1f%%)"):format(row, detail, 100 * (row - detail) / math.max(1, row)))
    check(sub .. ": row = sum of steps", near(row, steps), ("row %d, steps %d (%.1f%%)"):format(row, steps, 100 * (row - steps) / math.max(1, row)))
    if cs then
      check(sub .. ": plan.spend is the same total", near(p.spend, cs.total), ("spend %d, total %d"):format(p.spend, cs.total))
      local leg = legacyDetail(key, p)
      check("(info) " .. sub .. ": Native.lua's own detail arithmetic (4776ca3) matches the row", near(row, leg), ("row %d, old detail %d"):format(row, leg))
    end
    return row
  end
  local p = plan(c)
  local row0 = three("empty bags", p)
  -- one of the plan's recipe items is already in the bags: it costs nothing anywhere
  local rec
  -- (one with a current listing, so the plan had a price to charge for it)
  for _, r in ipairs(H.planRecipes(p)) do if r.recipeItem and M.ah[r.recipeItem] and (M.age[r.recipeItem] or 0) < 2 then rec = r break end end
  if rec then
    M.bags[rec.recipeItem] = 1
    M.bagsChanged()
    local p2 = plan(c)
    if H.pointNames(p2) == H.pointNames(p) then
      local row1 = three("recipe in bags", p2)
      check("recipe in bags: costs nothing", row1 < row0, ("row %d before, %d with %s in bags"):format(row0, row1, rec.name))
    end
  end
  -- some of the list already owned
  H.seed((c.seed or 1) + 77)
  for _, e in ipairs((NW.ShoppingList(key, plan(c)))) do if e.buy > 0 and H.rnd() < 0.6 then M.bags[e.id] = (M.bags[e.id] or 0) + math.floor(e.buy * H.rnd()) end end
  M.bagsChanged()
  three("part of the list owned", plan(c))
end

-- P-options: each option does what its label says
function P.options(c, check)
  local key = c.key
  local function needs(p) for _, st in ipairs(p.steps) do if st.recipe and st.needsRecipe and not st.blocked then return st.recipe.name end end end
  H.setup(c); M.setOptions({ planRecipeItems = false })
  local n = needs(plan(c)); check("Include purchasable recipes off: none planned", n == nil, n)
  H.setup(c); M.setOptions({ planStrategy = "known" })
  n = needs(plan(c)); check("Known recipes: no bought recipe planned", n == nil, n)
  H.setup(c)
  local p = plan(c)
  local c0 = H.planCrafts(p)
  -- Use what's in my bags
  local list = NW.ShoppingList(key, p)
  for _, e in ipairs(list) do if e.buy > 1 then M.bags[e.id] = (M.bags[e.id] or 0) + math.floor(e.buy / 2) end end
  M.bagsChanged()
  local bad
  for _, e in ipairs((NW.ShoppingList(key, plan(c)))) do if e.buy ~= math.max(0, e.need - (M.bags[e.id] or 0)) then bad = ("%d: need %d, have %d, buy %d"):format(e.id, e.need, M.bags[e.id] or 0, e.buy) end end
  check("Use what's in my bags on: buy = need - owned", bad == nil, bad)
  M.setOptions({ planUseBags = false })
  bad = nil
  for _, e in ipairs((NW.ShoppingList(key, plan(c)))) do if e.buy ~= e.need then bad = ("%d: need %d, buy %d"):format(e.id, e.need, e.buy) end end
  check("Use what's in my bags off: buy = need", bad == nil, bad)
  -- Resell: nothing is kept for later steps
  H.setup(c); M.setOptions({ planSellBack = true })
  p = plan(c)
  bad = nil
  for i, st in ipairs(p.steps) do local k = keepOf(p, i); if k then bad = ("%s: Keep %d with Resell on"):format(st.recipe.name, k) end end
  check("Resell on: no Keep", bad == nil, bad)
  -- Fewest crafts
  H.setup(c); M.setOptions({ planStrategy = "crafts" })
  local c1 = H.planCrafts(plan(c))
  check("Fewest crafts: no more crafts than the cheapest plan", c1 <= c0, ("%d against %d"):format(c1, c0))
  -- Skip
  H.setup(c)
  p = plan(c)
  local mid = p.steps[math.ceil(#p.steps / 2)]
  if mid and mid.recipe then
    NW.SkipRecipe(key, mid.recipe.name, true); M.advance(4)
    local still
    for _, st in ipairs(plan(c).steps) do if st.recipe == mid.recipe then still = mid.recipe.name end end
    check("Skip: the recipe leaves the plan", still == nil, still)
  end
  -- Merchant's Favor recipes off (the default)
  H.setup(c)
  bad = nil
  for _, st in ipairs(plan(c).steps) do
    local r = st.recipe
    if r and st.needsRecipe and not st.blocked then
      local onlyF, any = true, false
      for tok in (r.where or ""):gmatch("[^;]+") do any = true; if tok ~= "F" then onlyF = false end end
      if any and onlyF and not (r.recipeItem and M.ah[r.recipeItem]) then bad = r.name end
    end
  end
  check("Merchant's Favor recipes off: none planned", bad == nil, bad)
end

-- P-idem: the same inputs give the same plan
function P.idem(c, check)
  H.setup(c)
  local key = c.key
  local function sig() local p = plan(c); return H.seq(p) .. " # " .. H.listSig(key, p) end
  local a = sig()
  NW.InvalidatePlans(); M.advance(4)
  local b = sig()
  check("second plan identical", a == b, H.diffSeq(a, b))
  M.reload()
  local d = sig()
  check("after a reload identical", b == d, H.diffSeq(b, d))
  -- step ranges partition [from, to)
  local p = plan(c)
  local at, bad = c.from, nil
  for _, st in ipairs(p.steps) do if st.from ~= at or st.to <= st.from then bad = ("step %d-%d after %d"):format(st.from, st.to, at) end; at = st.to end
  if at ~= c.to then bad = bad or ("ends at %d, not %d"):format(at, c.to) end
  check("steps cover the range once", bad == nil, bad)
end
