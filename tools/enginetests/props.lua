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
  if c.spareZ and NW.SPARE_Z then NW.SPARE_Z = c.spareZ end
  if c.spares then NW.db.settings.planSpares = c.spares end
  local p0 = plan(c)
  local cs0 = costsOf(c, p0)
  local cost0 = cs0 and cs0.total or p0.spend -- what the whole plan costs with empty bags
  -- the same plan with the old, smaller spares, for the price of the cover
  local costFew
  if NW.SpareCrafts and not c.spares then
    NW.db.settings.planSpares = "few"; NW.InvalidatePlans("bags"); M.advance(2)
    costFew = costsOf(c, plan(c)).total
    NW.db.settings.planSpares = nil; NW.InvalidatePlans("bags"); M.advance(2)
    p0 = plan(c)
  end
  H.buyAll(key, p0)
  local p = plan(c)
  local runs = c.runs or 200
  local luck, defect, ex = H.simMany(key, p, runs)
  check("never short except through bad luck", defect == 0, ex and (("%d of %d runs: %s"):format(defect, runs, ex)))
  local crafts, spare = H.planCrafts(p)
  local cs = costsOf(c, p)
  check("short through bad luck in under 2% of runs", (luck + defect) / runs < 0.02, ("%d of %d"):format(luck + defect, runs),
    { short = luck + defect, runs = runs, crafts = crafts, spare = spare, cost = cost0, costFew = costFew or cost0 })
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
          -- (with no price for the part nor for anything it could be made from there is nothing
          -- to decide by: it is then a thing to buy, price unknown. A part that could have been
          -- made from buyable things, and wasn't, is the failure.)
          if not earlier and not NW.BuyPrice(id) and (M.bags[id] or 0) == 0 and H.feasible(key, id, st.from) then
            bad = bad or ("%d-%d %s: part %d has no buy price and could be made, but is not"):format(st.from, st.to, st.recipe.name, id)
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

-- P-fees: every recipe the plan has you learn or buy, for a step, a part made first or a tool, is
-- on the Shopping list's recipes once and in its totals (a trainer's fee in Training, a bought one in
-- Recipes): buying the list and paying what it says covers the whole plan
function P.fees(c, check)
  if not NW.PlanCosts then check("the engine has NW.PlanCosts", false, "not in this engine") return end
  H.setup(c)
  local key = c.key
  local p = plan(c)
  local cs = NW.PlanCosts(key, p)
  local want, fees = {}, 0
  local function need(r)
    if not r or want[r.name] then return end
    local ok, _, cost, how = NW.Obtainable(key, r)
    if not ok or how == "known" or how == "owned" or how == "rank" then return end
    want[r.name] = how
    if how == "trainer" then fees = fees + (cost or 0) end
  end
  for _, st in ipairs(p.steps) do need(st.recipe) end
  for _, l in pairs(NW.PlanPrep(key, p)) do for _, e in ipairs(l) do need(e.recipe) end end
  for _, t in ipairs(NW.PlanTools(key, p)) do if not t.have and t.recipe then need(t.recipe) end end
  local listed, dup = {}, nil
  for _, e in ipairs(cs.recipeList or {}) do
    if listed[e.recipe.name] then dup = e.recipe.name end
    listed[e.recipe.name] = true
  end
  local missing = {}
  for name, how in pairs(want) do if not listed[name] then missing[#missing + 1] = name .. " (" .. how .. ")" end end
  table.sort(missing)
  check("every recipe to learn or buy is on the list", #missing == 0, table.concat(missing, ", "))
  check("each once", dup == nil, tostring(dup))
  check("Training holds every trainer fee", math.abs((cs.trainerFees or 0) - fees) < 1, ("trainerFees %d, fees to pay %d"):format(cs.trainerFees or 0, fees))
end

-- P-tools: a tool is made when its row comes, before the step that first needs it: with exactly
-- the bought list, its materials are there then (not only after that step has made them)
function P.tools(c, check)
  H.setup(c)
  local key = c.key
  local p = plan(c)
  local any = false
  for _, t in ipairs(NW.PlanTools(key, p)) do if t.recipe and not t.have then any = true end end
  if not any then return end
  H.buyAll(key, p)
  p = plan(c)
  local toolsAt = {}
  for _, t in ipairs(NW.PlanTools(key, p)) do
    if t.recipe and not t.have then toolsAt[t.step] = toolsAt[t.step] or {}; table.insert(toolsAt[t.step], t.recipe) end
  end
  local pool = {}
  for id, n in pairs(M.bags) do pool[id] = n end
  for id, n in pairs(M.bank) do pool[id] = (pool[id] or 0) + n end
  local function take(id, n, st, depth)
    local have = pool[id] or 0
    if have >= n then pool[id] = have - n return true end
    local r = depth < 5 and H.partRecipe(key, st, id)
    if r then
      local crafts = math.ceil((n - have) / (r.yield or 1))
      for _, re in ipairs(r.reagents) do local ok, short = take(re[1], re[2] * crafts, st, depth + 1); if not ok then return false, short end end
      pool[id] = (pool[id] or 0) + crafts * (r.yield or 1) - n
      return true
    end
    return false, id
  end
  local bad
  for _, st in ipairs(p.steps) do
    for _, r in ipairs(toolsAt[st] or {}) do
      for _, re in ipairs(r.reagents) do
        local ok, short = take(re[1], re[2], st, 0)
        if not ok and not bad then bad = ("%s, before %s at %d: no item %d"):format(r.name, st.recipe and st.recipe.name or "-", st.from, short) end
      end
      if r.item then pool[r.item] = (pool[r.item] or 0) + 1 end
    end
    local r = st.recipe
    if r then
      -- the step, one craft per point (the fewest products it can leave for later)
      for _ = st.from, st.to - 1 do
        for _, re in ipairs(r.reagents) do take(re[1], re[2], st, 0) end
        if r.item then pool[r.item] = (pool[r.item] or 0) + (r.yield or 1) end
      end
    end
  end
  check("each tool can be made when its row comes", bad == nil, bad)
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

-- P-lock: a plan is a draft until the player acts on it
function P.lock(c, check)
  if not NW.KitState then check("the engine has a draft state (NW.KitState)", false, "not in this engine") return end
  local key = c.key
  local function state() local s, info = NW.KitState(key); return s, info or {} end
  H.setup(c)
  local p = plan(c)
  check("first draw is a draft", state() == "draft" and p.state == "draft", tostring(state()))
  M.bagsChanged(); plan(c); M.reload(); plan(c)
  check("redraws, bag events and a reload don't lock", state() == "draft", tostring(state()))
  H.perturb((c.seed or 1) + 50, 0.8); plan(c)
  check("a price scan doesn't lock", state() == "draft", tostring(state()))
  M.bags[999999] = 5; M.bagsChanged(); plan(c)
  check("an item that isn't on the list doesn't lock", state() == "draft", tostring(state()))
  local before = H.pointNames(plan(c))
  local got
  for _, e in ipairs((NW.ShoppingList(key, plan(c)))) do if e.buy > 0 then M.bags[e.id] = (M.bags[e.id] or 0) + 1; got = e.id break end end
  M.bagsChanged()
  local p2 = plan(c)
  local s, info = state()
  check("buying one thing on the list locks", s == "locked" and info.why == "bought" and p2.state == "locked", ("%s %s (item %s)"):format(s, tostring(info.why), tostring(got)))
  check("the locked plan is the one that was on screen", before == H.pointNames(p2), H.diffSeq(before, H.pointNames(p2)))
  NW.RebuildKit(key); M.advance(4); plan(c)
  check("Re-plan gives a draft again", state() == "draft", tostring(state()))
  check("NW.LockPlan locks", NW.LockPlan(key) == true and state() == "locked" and select(2, state()).why == "asked", tostring(state()))
  -- an Auctionator search returns listings for something on the list
  H.setup(c); before = H.pointNames(plan(c))
  NW.LiveListings({ { query = "q", page = 0, info = { [3] = 5, [10] = 500, [14] = "Seller", [17] = 999998 } } }, true)
  check("auction listings for an item that isn't on the list don't lock", state() == "draft", tostring(state()))
  for _, e in ipairs((NW.ShoppingList(key, plan(c)))) do
    if e.buy > 0 then NW.LiveListings({ { query = "q2", page = 0, info = { [3] = 5, [10] = 500, [14] = "Seller", [17] = e.id } } }, true) break end
  end
  M.advance(4)
  s, info = state()
  check("searching the auction house for a list item locks", s == "locked" and info.why == "shopped" and before == H.pointNames(plan(c)), ("%s %s"):format(s, tostring(info.why)))
  -- crafting
  H.setup(c); plan(c)
  NW.PlanActed(key, "crafted")
  check("a craft from Nodewalker locks", state() == "locked", tostring(state()))
  if c.learned then
    H.setup(c); before = H.pointNames(plan(c), c.from + 1)
    M.setSkill(key, c.from + 1)
    local p3 = plan(c, c.from + 1)
    s, info = state()
    check("a skill-up locks", s == "locked" and info.why == "crafted", ("%s %s"):format(s, tostring(info.why)))
    check("a skill-up locks the plan that was on screen", before == H.pointNames(p3), H.diffSeq(before, H.pointNames(p3)))
    -- the profession is learned but its window hasn't been read yet
    H.setup(c)
    NW.charDB.known[key] = {}; NW.charDB.recipeScanAt[key] = nil
    NW.InvalidatePlans(true); M.advance(4)
    plan(c)
    s, info = state()
    check("before the recipe scan: a draft that waits for recipes", s == "draft" and info.waiting == "recipes", ("%s %s"):format(s, tostring(info.waiting)))
    for _, e in ipairs((NW.ShoppingList(key, plan(c)))) do if e.buy > 0 then M.bags[e.id] = (M.bags[e.id] or 0) + 1 break end end
    M.bagsChanged(); plan(c)
    check("before the recipe scan: nothing locks", state() == "draft", tostring(state()))
    H.know(key, c.from); NW.InvalidatePlans(true); M.advance(4)
    plan(c)
    s, info = state()
    check("after the recipe scan: still a draft, waiting for nothing", s == "draft" and info.waiting == nil, ("%s %s"):format(s, tostring(info.waiting)))
    for _, e in ipairs((NW.ShoppingList(key, plan(c)))) do if e.buy > 0 then M.bags[e.id] = (M.bags[e.id] or 0) + 1 break end end
    M.bagsChanged(); plan(c)
    check("after the recipe scan: buying locks", state() == "locked", tostring(state()))
  end
  -- Auctionator is there and has no price for anything
  H.setup(c); M.ah = {}; M.newScan(); plan(c)
  s, info = state()
  check("no auction prices: the draft says it waits for prices", s == "draft" and info.waiting == "prices", ("%s %s"):format(s, tostring(info.waiting)))
end

-- P-blocked: a locked step that can't be done any more is shown blocked with a proposal, and
-- only the player's action replaces it
function P.blocked(c, check)
  if not NW.KitState then check("the engine shows blocked steps", false, "not in this engine") return end
  local key = c.key
  H.setup(c)
  local p = plan(c)
  for _, e in ipairs((NW.ShoppingList(key, p))) do if e.buy > 0 then M.bags[e.id] = (M.bags[e.id] or 0) + e.buy end end
  M.bagsChanged()
  p = plan(c)
  if NW.KitState(key) ~= "locked" then check("buying the materials locked the plan", false, tostring(NW.KitState(key))) return end
  -- a recipe the plan gets from the auction house, not bought yet: its listing disappears
  local target
  for _, st in ipairs(p.steps) do
    local r = st.recipe
    if r and st.needsRecipe and select(2, H.obtainable(key, r)) == "auction" then target = r break end
  end
  local names = H.pointNames(p)
  if target then
    M.age[target.recipeItem] = 9
    M.newScan()
    local q = plan(c)
    check("the plan keeps its recipes", names == H.pointNames(q), H.diffSeq(names, H.pointNames(q)))
    local bad, n, used = nil, 0, {}
    for _, st in ipairs(q.steps) do if st.recipe and st.recipe ~= target then used[st.recipe.name] = true end end
    for _, st in ipairs(q.steps) do
      if st.recipe == target then
        n = n + 1
        if type(st.blocked) ~= "string" then bad = "not marked blocked"
        elseif type(st.proposal) ~= "table" or #st.proposal == 0 then bad = "no proposal"
        else
          local at = st.from
          for _, pr in ipairs(st.proposal) do
            if pr.from ~= at then bad = "proposal leaves a hole at " .. at end
            at = pr.to
            if pr.name and (used[pr.name] or pr.name == target.name) then bad = "proposal reuses " .. pr.name end
            if pr.recipe and not H.obtainable(key, pr.recipe) then bad = "proposal is not obtainable: " .. pr.name end
          end
          if at ~= st.to then bad = bad or "proposal ends at " .. at end
        end
      elseif st.blocked then
        bad = bad or ("another step is blocked: %s (%s)"):format(st.recipe and st.recipe.name or "-", st.blocked)
      end
    end
    check("the step is shown blocked with a proposal", bad == nil and n > 0 and (q.blocked or 0) >= 1, (bad or "") .. " " .. target.name)
    H.perturb((c.seed or 1) + 9, 0.5)
    check("nothing replaces it by itself", names == H.pointNames(plan(c)))
    local did = NW.ReplaceBlocked(key, target.name); M.advance(4)
    local r2 = plan(c)
    local still, blocked
    for _, st in ipairs(r2.steps) do if st.recipe == target then still = true end; if st.blocked then blocked = st.blocked end end
    check("NW.ReplaceBlocked takes the proposal", did == true and not still and not blocked, tostring(blocked))
    -- every other point as before
    local other = true
    local was, now = {}, {}
    for w in names:gmatch("[^|]+") do was[#was + 1] = w end
    for w in H.pointNames(r2):gmatch("[^|]+") do now[#now + 1] = w end
    for i = 1, #was do if not was[i]:find("=" .. target.name, 1, true) and was[i] ~= now[i] then other = false end end
    check("the other steps are untouched", other and #was == #now)
    check("no return to a recipe the plan left", H.aba(r2) == "", H.aba(r2))
    names = H.pointNames(r2)
  end
  -- Skip on a locked plan: the player's action, replaces that recipe only
  local mid = plan(c).steps[math.ceil(#plan(c).steps / 2)]
  if mid and mid.recipe then
    NW.SkipRecipe(key, mid.recipe.name, true); M.advance(4)
    local r3 = plan(c)
    local still
    for _, st in ipairs(r3.steps) do if st.recipe == mid.recipe then still = true end end
    local was, now, other = {}, {}, true
    for w in names:gmatch("[^|]+") do was[#was + 1] = w end
    for w in H.pointNames(r3):gmatch("[^|]+") do now[#now + 1] = w end
    for i = 1, #was do if not was[i]:find("=" .. mid.recipe.name, 1, true) and was[i] ~= now[i] then other = false end end
    check("Skip on a locked plan replaces that recipe only", not still and other and NW.KitState(key) == "locked", mid.recipe.name)
    check("after Skip: no return to a recipe the plan left", H.aba(r3) == "", H.aba(r3))
  end
end

-- P-migrate: a kit saved by an earlier version ("k6": names and ranges) keeps its recipes
function P.migrate(c, check)
  if not NW.KitState then check("the engine migrates old kits", false, "not in this engine") return end
  if not c.learned then return end -- (earlier versions kept no kit for a profession you don't have)
  local key = c.key
  H.setup(c)
  NW.BuildPlan(key, 1, 300)
  local draft = NW.charDB.planKit[key]
  local function oldKit()
    local old = { to = 300, made = "1700000000.1", sig = (tostring(draft.sig):gsub("^k%d+", "k6")), steps = {} }
    for _, ks in ipairs(draft.steps) do old.steps[#old.steps + 1] = { ks[1], ks[2], ks[3] } end
    return old
  end
  local function expect(old)
    local t = {}
    for sk = c.from, c.to - 1 do
      local name = "-"
      for _, ks in ipairs(old.steps) do if ks[1] <= sk and sk < ks[2] and NW.RECIPES[key] then
        for _, r in ipairs(NW.RECIPES[key]) do if r.name == ks[3] then name = ks[3] break end end
      end end
      t[#t + 1] = sk .. "=" .. name
    end
    return table.concat(t, "|")
  end
  -- as saved; prices have moved since
  local old = oldKit()
  NW.charDB.planKit[key] = old
  H.perturb((c.seed or 1) + 500, 0.8)
  M.reload()
  local q = plan(c)
  local s, info = NW.KitState(key)
  check("an old kit comes back locked", s == "locked" and info.legacy == true and q.state == "locked", s)
  check("an old kit's recipes are unchanged", expect(old) == H.pointNames(q), H.diffSeq(expect(old), H.pointNames(q)))
  local n = H.toBuy(key, q)
  H.buyAll(key, q)
  check("an old kit: bought once", H.toBuy(key, plan(c)) == 0 and expect(old) == H.pointNames(plan(c)))
  -- an old kit holding what today's rules wouldn't pick: a return to a recipe it left, a recipe
  -- that can't be got, a recipe the data no longer has
  H.setup(c)
  old = oldKit()
  local steps = {}
  for _, ks in ipairs(old.steps) do if ks[2] > c.from and ks[1] < c.to then steps[#steps + 1] = ks end end
  local gated
  for _, r in ipairs(NW.RECIPES[key]) do if r.src == "recipe" and not H.obtainable(key, r) then gated = r break end end
  if #steps >= 3 then steps[3][3] = steps[1][3] end
  if #steps >= 4 and gated then steps[4][3] = gated.name end
  if #steps >= 5 then steps[5][3] = "A Recipe That Was Removed" end
  NW.charDB.planKit = NW.charDB.planKit or {}
  NW.charDB.planKit[key] = old
  M.reload()
  q = plan(c)
  check("an odd old kit is kept as it is", expect(old) == H.pointNames(q), H.diffSeq(expect(old), H.pointNames(q)))
  if #steps >= 4 and gated then
    local shown
    for _, st in ipairs(q.steps) do if st.recipe and st.recipe.name == gated.name then shown = st.blocked end end -- (by name: the reload made new tables)
    check("an old kit's unobtainable recipe is shown blocked", type(shown) == "string", gated.name)
  end
end

-- P-walk: buy the list once, then level with average luck, step by step. At every step the plan
-- from the new skill has the same recipes and asks for nothing.
function P.walk(c, check)
  H.setup(c)
  local key = c.key
  local p = plan(c)
  H.buyAll(key, p)
  p = plan(c)
  local bad, badNames, short
  for n, st in ipairs(p.steps) do
    if st.recipe then
      -- (learning what the step needs: its recipe, and any trainer part recipe)
      NW.charDB.known[key] = NW.charDB.known[key] or {}
      NW.charDB.known[key][st.recipe.name] = true
      if st.recipe.recipeItem then M.bags[st.recipe.recipeItem] = nil end
      for _, pr in pairs(st.make or {}) do NW.charDB.known[key][pr.name] = true end
      local item = H.craftStep(key, st, (st.crafts or 0) - (st.spare or 0))
      if item then short = short or ("%d-%d %s: bags ran out of %d at average luck"):format(st.from, st.to, st.recipe.name, item) end
    end
    if st.to < c.to then
      local tail = H.pointNames(p, st.to)
      M.skill[NW.PROF_BY_KEY[key].name] = { st.to, 300 }
      NW.charDB.recipeScanAt[key] = time()
      M.fire("SKILL_LINES_CHANGED"); M.fire("BAG_UPDATE_DELAYED"); NW.InvalidatePlans(true); M.advance(4)
      local q = plan(c, st.to)
      if tail ~= H.pointNames(q) then badNames = badNames or ("at %d: %s"):format(st.to, H.diffSeq(tail, H.pointNames(q))) end
      local nb, what = H.toBuy(key, q)
      if nb > 0 then bad = bad or ("at %d: %s"):format(st.to, what:sub(1, 120)) end
    end
  end
  check("average luck: the bags never run out", short == nil, short)
  check("average luck: the recipes stay as bought for", badNames == nil, badNames)
  check("average luck: nothing more to buy at any step", bad == nil, bad)
end

-- P-perf: what a redraw costs after each kind of event, and that nothing re-plans on its own.
-- Times are wall-clock milliseconds in this Lua (not the game's): compare them with each other only.
function P.perf(c, check)
  H.setup(c)
  local key = c.key
  local function draw() local p = plan(c); NW.ShoppingList(key, p); NW.PlanPrep(key, p); return p end
  local function timed(n, f)
    local p0, h0, t0 = M.count.price, M.count.iteminfo, os.clock()
    for i = 1, n do f(i) end
    return (os.clock() - t0) * 1000 / n, (M.count.price - p0) / n, (M.count.iteminfo - h0) / n
  end
  -- (the first plan of the session is left out of the timings: it also builds one-time tables)
  draw(); NW.InvalidatePlans(); M.advance(4)
  local m = {}
  m.cold_ms = timed(3, function() NW.InvalidatePlans(); M.advance(4); draw() end)
  m.redraw_ms = timed(20, function() draw() end)
  H.buyAll(key, plan(c))
  draw()
  local bagPrices
  m.bag_ms, bagPrices = timed(20, function(i) M.bags[990000 + i] = 1; M.fire("BAG_UPDATE_DELAYED"); M.advance(4); draw() end)
  m.bag_price_lookups = bagPrices
  local skillPrices
  m.craft_ms, skillPrices = timed(10, function(i) M.fire("TRADE_SKILL_UPDATE"); M.advance(4); draw() end)
  m.scan_ms = timed(5, function(i) M.newScan(); draw() end)
  check("a bag event looks up no auction price", bagPrices == 0, ("%.0f lookups per event"):format(bagPrices))
  check("a finished craft (TRADE_SKILL_UPDATE) looks up no auction price", skillPrices == 0, ("%.0f lookups per event"):format(skillPrices))
  -- one reagent's item info never arrives; other addons' item info keeps arriving
  local stuck
  for _, r in ipairs(NW.RECIPES[key]) do
    for _, re in ipairs(r.reagents) do
      local id = re[1]
      if not stuck and not M.ah[id] and not NW.VENDOR_PRICES[id] and not NW.db.vendorPrices[id] then stuck = id end
    end
  end
  if not stuck then stuck = NW.RECIPES[key][1].reagents[1][1]; M.ah[stuck] = nil end
  M.unloaded[stuck or 0] = true
  M.reload(); draw(); M.advance(10); draw()
  local _, loopPrices, loopInfo = timed(20, function(i) M.fire("GET_ITEM_INFO_RECEIVED", 880000 + i, true); M.advance(5); draw() end)
  m.loop_price_lookups, m.loop_iteminfo = loopPrices, loopInfo
  check("item info for other items doesn't re-plan", loopPrices == 0 and loopInfo == 0, ("%.0f price lookups and %.0f item lookups per unrelated event"):format(loopPrices, loopInfo))
  -- and the stuck item itself "arriving" again and again stops mattering
  timed(10, function(i) M.fire("GET_ITEM_INFO_RECEIVED", stuck, true); M.advance(5); draw() end)
  local _, _, stuckLate = timed(10, function(i) M.fire("GET_ITEM_INFO_RECEIVED", stuck, true); M.advance(5); draw() end)
  check("an item that never loads stops re-planning", stuckLate == 0, ("%.0f item lookups per event after ten tries"):format(stuckLate))
  check("(info) timings", true, "", m)
end
