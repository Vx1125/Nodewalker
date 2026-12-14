-- Helpers for the planner property tests: generators, a shopper, a crafting simulator and an
-- obtainability oracle written from the data alone (it never asks the engine what is obtainable).
H = {}
H.CRAFT = { "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid" }

local seed = 1
local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
H.rnd = rnd
function H.seed(s) seed = s end

local reagentIds, recipeIds
local function ids()
  if reagentIds then return reagentIds, recipeIds end
  local a, b = {}, {}
  for _, key in ipairs(H.CRAFT) do for _, r in ipairs(NW.RECIPES[key]) do
    for _, re in ipairs(r.reagents) do a[re[1]] = true end
    if r.item then a[r.item] = true end
    if r.recipeItem then b[r.recipeItem] = true end
  end end
  reagentIds, recipeIds = {}, {}
  for id in pairs(a) do reagentIds[#reagentIds + 1] = id end table.sort(reagentIds)
  for id in pairs(b) do recipeIds[#recipeIds + 1] = id end table.sort(recipeIds)
  return reagentIds, recipeIds
end
H.ids = ids

-- Auction prices: log-uniform per reagent (missing with probability pm); recipe items priced with
-- probability pr, of those aged 2+ days with probability ps and exactly 1 day with probability 0.1.
-- mode: nil | "none" (no auction prices) | "makecheap" (every made part dear to buy) | "buycheap"
function H.prices(s, pm, pr, ps, mode)
  seed = s
  local rl, il = ids()
  M.ah, M.age, M.sell = {}, {}, {}
  for _, id in ipairs(rl) do
    local p = math.floor(math.exp(rnd() * 6.5 + 2.5)) -- ~12c .. 80s
    local miss = rnd() < pm
    if mode ~= "none" and not NW.VENDOR_PRICES[id] and not miss then M.ah[id] = p end
    M.sell[id] = math.max(1, math.floor(p / 6))
  end
  if mode == "makecheap" or mode == "buycheap" then
    for _, key in ipairs(H.CRAFT) do for _, r in ipairs(NW.RECIPES[key]) do
      if r.item and M.ah[r.item] then
        local c, ok = 0, true
        for _, re in ipairs(r.reagents) do local p = M.ah[re[1]] or NW.VENDOR_PRICES[re[1]]; if p then c = c + p * re[2] else ok = false end end
        if ok and c > 0 then M.ah[r.item] = math.max(1, math.floor(c / (r.yield or 1) * (mode == "makecheap" and 3 or 0.4))) end
      end
    end end
  end
  for _, id in ipairs(il) do
    if rnd() < pr and mode ~= "none" then
      M.ah[id] = math.floor(math.exp(rnd() * 5 + 6))
      local a = rnd()
      if a < ps then M.age[id] = 2 + math.floor(rnd() * 20) elseif a < ps + 0.1 then M.age[id] = 1 end
    end
  end
end
-- a new auction scan: every price moves by up to +/- pct, nothing appears or disappears
function H.perturb(s, pct)
  seed = s
  local keys = {} for id in pairs(M.ah) do keys[#keys + 1] = id end table.sort(keys)
  for _, id in ipairs(keys) do M.ah[id] = math.max(1, math.floor(M.ah[id] * (1 + (rnd() * 2 - 1) * pct))) end
  M.newScan()
end

local function hasCode(r, codes)
  for tok in (r.where or ""):gmatch("[^;]+") do if codes:find(tok:sub(1, 1), 1, true) then return true end end
  return false
end
H.hasCode = hasCode
-- the character knows every rank recipe and every trainer recipe (with a trainer in the data) up to skill
function H.know(key, skill, except)
  local k = {}
  for _, r in ipairs(NW.RECIPES[key]) do
    if (r.src == "rank" or (r.src == "trainer" and hasCode(r, "TB"))) and (r.orange or r.yellow or 0) <= skill and not (except and except[r.name]) then k[r.name] = true end
  end
  NW.charDB.known[key] = k
  NW.charDB.recipeScanAt[key] = time()
end

function H.setup(c)
  M.fresh()
  M.faction = c.faction or "Horde"
  local s = NW.db.settings
  s.planSellBack, s.planStrategy, s.planRecipeItems, s.planUseBags, s.planFavor = false, nil, true, true, nil
  -- these properties are the price planner's (NW_PLAN_MODE=guide runs them over guide plans, to see what differs)
  s.planMode = PLAN_MODE or "cheapest"
  H.prices(c.seed or 1, c.pm or 0.1, c.pr or 0.5, c.ps or 0.3, c.mode)
  if c.rep then for id, v in pairs(c.rep) do M.rep[id] = v end end
  if c.altVendors then local _, il = ids(); for _, id in ipairs(il) do NW.db.vendorPrices[id] = 500 end end
  if c.learned then
    M.skill[NW.PROF_BY_KEY[c.key].name] = { c.from, 300 }
    H.know(c.key, c.from, c.except)
  end
  M.fire("SKILL_LINES_CHANGED"); M.newScan()
end

function H.pointNames(plan, from)
  local t = {}
  for _, s in ipairs(plan.steps) do
    for sk = s.from, s.to - 1 do if not from or sk >= from then t[#t + 1] = sk .. "=" .. (s.recipe and s.recipe.name or "-") end end
  end
  return table.concat(t, "|")
end
function H.seq(plan)
  local t = {}
  for _, s in ipairs(plan.steps) do t[#t + 1] = ("%d-%d %s x%d%s"):format(s.from, s.to, s.recipe and s.recipe.name or "-", s.crafts or 0, s.blocked and " [blocked]" or "") end
  return table.concat(t, " | ")
end
function H.diffSeq(a, b)
  local ta, tb = {}, {}
  for w in a:gmatch("[^|]+") do ta[#ta + 1] = w end
  for w in b:gmatch("[^|]+") do tb[#tb + 1] = w end
  for i = 1, math.max(#ta, #tb) do if ta[i] ~= tb[i] then return ("%s -> %s"):format(tostring(ta[i]), tostring(tb[i])) end end
  return ""
end
function H.aba(plan)
  local seen, last, out = {}, nil, {}
  for _, s in ipairs(plan.steps) do
    local n = s.recipe and s.recipe.name
    if n and n ~= last then if seen[n] then out[#out + 1] = n .. "@" .. s.from end seen[n] = true end
    if n then last = n end
  end
  return table.concat(out, ", ")
end
-- the recipes the plan has the character get: { recipe, item }
function H.planRecipes(plan)
  local out, seen = {}, {}
  for _, s in ipairs(plan.steps) do
    local r = s.recipe
    if r and s.needsRecipe and not seen[r.name] then seen[r.name] = true; out[#out + 1] = r end
  end
  return out
end
-- buy exactly the list, and the plan's recipe items; returns pieces bought
function H.buyAll(key, plan)
  local list = NW.ShoppingList(key, plan)
  local n = 0
  for _, e in ipairs(list) do if e.buy > 0 then M.bags[e.id] = (M.bags[e.id] or 0) + e.buy; n = n + e.buy end end
  for _, r in ipairs(H.planRecipes(plan)) do
    if r.recipeItem and (M.bags[r.recipeItem] or 0) + (M.bank[r.recipeItem] or 0) == 0 then M.bags[r.recipeItem] = 1; n = n + 1 end
  end
  M.bagsChanged()
  return n
end
function H.toBuy(key, plan)
  local list, total = NW.ShoppingList(key, plan)
  local n, s = 0, {}
  for _, e in ipairs(list) do if e.buy > 0 then n = n + e.buy; s[#s + 1] = ("%s x%d"):format(e.id, e.buy) end end
  table.sort(s)
  return n, table.concat(s, ", "), total
end
function H.listSig(key, plan)
  local list = NW.ShoppingList(key, plan)
  local s = {}
  for _, e in ipairs(list) do s[#s + 1] = ("%d:%d:%d"):format(e.id, e.need, e.buy) end
  table.sort(s)
  return table.concat(s, ",")
end

------------------------------------------------------------------------
-- Obtainability oracle, from the recipe data and the mock world only
------------------------------------------------------------------------
local GATED = { ["Dala Fairmaw"] = true, ["Magnus Frostwake"] = true, ["Super-Seller 680"] = true, ["Vendor-Tron 1000"] = true }
local QUEST = { [4596] = 1, [247239] = 1, [247240] = 1, [247241] = 1, [247242] = 1, [241650] = 1, [279978] = 1, [279972] = 1 }
local CENT = { Molkar = { 92, enchanting = 1, leatherworking = 1, tailoring = 1 }, Gorhak = { 93, alchemy = 1, blacksmithing = 1, engineering = 1 } }
local function seasonal(name) return name:find("Copperpinch", 1, true) or name:find("Jinglepocket", 1, true) end
function H.obtainable(key, r)
  local known = NW.charDB.known[key]
  if known and known[r.name] then return true, "known" end
  local skip = NW.charDB.planSkip and NW.charDB.planSkip[key]
  if skip and skip[r.name] then return false, "skipped" end
  if NW.NotYet(r) then return false, "not open yet" end
  if r.item and QUEST[r.item] then return false, "quest" end
  if r.src == "known" then return false, "no source" end
  if r.src == "rank" then return true, "rank" end
  if r.src == "trainer" then
    local seen = NW.db.trainerSeen and NW.db.trainerSeen[key]
    if seen and seen.names[r.name] then return true, "trainer seen" end
    if not hasCode(r, "TB") then return false, "trainer recipe with no trainer in the data" end
    if NW.NotAtTrainer(key, r) then return false, "not at the trainers seen" end
    return true, "trainer"
  end
  local id = r.recipeItem
  if id and (M.bags[id] or 0) + (M.bank[id] or 0) > 0 then return true, "recipe in bags" end
  local fac = M.faction == "Alliance" and "A" or "H"
  local vendor, centaurOnly, any = false, true, false
  for tok in (r.where or ""):gmatch("[^;]+") do
    any = true
    local c = tok:sub(1, 1)
    local name = tok:sub(3):match("^([^,]+)") or ""
    if not (c == "V" and (name == "Molkar" or name == "Gorhak")) then centaurOnly = false end
    if c == "F" and NW.db.settings.planFavor then vendor = true end
    if c == "V" and (tok:sub(2, 2) == "*" or tok:sub(2, 2) == fac) and not GATED[name] and not seasonal(name) then vendor = true end
  end
  if vendor then
    if any and centaurOnly then
      local ok = false
      for _, c in pairs(CENT) do if (M.rep[c[1]] or 0) >= (c[key] and 6 or 8) then ok = true end end
      if not ok then vendor = false end
    end
    local rep = id and NW.RECIPE_REP and NW.RECIPE_REP[id]
    if rep and rep[2] >= 5 and (M.rep[rep[1]] or 0) < rep[2] then vendor = false end
  end
  if vendor then return true, "vendor" end
  if id and M.ah[id] and (not M.hasAge or (M.age[id] or 0) < 2) then
    local rep = NW.RECIPE_REP and NW.RECIPE_REP[id]
    return true, "auction"
  end
  return false, "no vendor for this faction and no current listing"
end
-- a part's recipe the character can use at a skill: known, or a trainer's (with a trainer) by then
function H.makeable(key, r, sk)
  local known = NW.charDB.known[key]
  if known and known[r.name] then return true end
  if r.src == "rank" then return (r.orange or r.yellow or 0) <= sk end
  if r.src == "trainer" and hasCode(r, "TB") and not NW.NotAtTrainer(key, r) then return (r.orange or r.yellow or 0) <= sk end
  return false
end

------------------------------------------------------------------------
-- Crafting along a plan
------------------------------------------------------------------------
-- the recipe a step makes one of its parts with, or nil when the part is bought
function H.partRecipe(key, st, id)
  if st.make ~= nil then return st.make[id] end -- Kit v2: the plan says
  local r, k = NW.RecipeFor(id)                 -- before: whatever today's price says
  local _, src = NW.Price(id)
  if r and k == key and src == "craft" then return r end
end
local sr = 7
local function srnd() sr = (sr * 1103515245 + 12345) % 2147483648; return sr / 2147483648 end
-- Craft from skill plan.from to plan.to out of what is in bags and bank. mode "min": every craft
-- gives its point (the fewest products an earlier step can leave). Returns nil, or
-- kind ("luck" | "defect"), text, item. "luck": some run so far needed more crafts than the plan
-- states for it (spares included); anything else is the plan's own fault.
function H.simulate(key, plan, s, mode)
  sr = s
  local pool = {}
  for id, n in pairs(M.bags) do pool[id] = n end
  for id, n in pairs(M.bank) do pool[id] = (pool[id] or 0) + n end
  local st
  local function take(id, n, depth)
    local have = pool[id] or 0
    if have >= n then pool[id] = have - n return true end
    local r = depth < 5 and H.partRecipe(key, st, id)
    if r then
      local crafts = math.ceil((n - have) / (r.yield or 1))
      for _, re in ipairs(r.reagents) do local ok, short = take(re[1], re[2] * crafts, depth + 1); if not ok then return false, short end end
      pool[id] = (pool[id] or 0) + crafts * (r.yield or 1) - n
      return true
    end
    return false, id
  end
  -- a run: one recipe over consecutive steps (a rank-up splits a run in two steps)
  local runTotal = {}
  do
    local i = 1
    while i <= #plan.steps do
      local j, sum = i, plan.steps[i].crafts or 0
      while plan.steps[j + 1] and plan.steps[j + 1].recipe == plan.steps[i].recipe do j = j + 1; sum = sum + (plan.steps[j].crafts or 0) end
      for k = i, j do runTotal[k] = sum end
      i = j + 1
    end
  end
  local unlucky = false
  local runUsed = 0
  for n, step in ipairs(plan.steps) do
    st = step
    local r = st.recipe
    local prev = plan.steps[n - 1]
    if not (prev and prev.recipe == r) then runUsed = 0 end
    if r then
      for sk = st.from, st.to - 1 do
        local p = mode == "min" and 1 or NW.SkillUpChance(r, sk)
        if p <= 0 then return "defect", ("%s gives no skill-ups at %d"):format(r.name, sk) end
        repeat
          runUsed = runUsed + 1
          if runUsed > runTotal[n] then unlucky = true end
          for _, re in ipairs(r.reagents) do
            local ok, short = take(re[1], re[2], 0)
            if not ok then
              return unlucky and "luck" or "defect", ("%s at %d (craft %d of %d planned) short of item %d"):format(r.name, sk, runUsed, runTotal[n], short), short
            end
          end
          if r.item then pool[r.item] = (pool[r.item] or 0) + (r.yield or 1) end
        until mode == "min" or srnd() < p
      end
    end
  end
end
function H.simMany(key, plan, runs)
  local luck, defect, ex = 0, 0, nil
  for i = 1, runs do
    local kind, text = H.simulate(key, plan, i * 7919 + 13)
    if kind == "luck" then luck = luck + 1 elseif kind == "defect" then defect = defect + 1; ex = ex or text end
  end
  return luck, defect, ex
end
function H.planCrafts(plan)
  local c, sp = 0, 0
  for _, s in ipairs(plan.steps) do c = c + (s.crafts or 0); sp = sp + (s.spare or 0) end
  return c, sp
end

-- can an item be had: it has a buy price, or a recipe available at sk makes it (three levels at
-- most) from things that can be had
function H.feasible(key, id, sk, depth)
  if NW.BuyPrice(id) then return true end
  depth = depth or 0
  if depth >= 3 then return false end
  for _, r in ipairs(NW.RECIPES[key]) do
    if r.item == id and not NW.RecipeOnCooldown(r) and H.makeable(key, r, sk) then
      local ok = true
      for _, re in ipairs(r.reagents) do if not H.feasible(key, re[1], sk, depth + 1) then ok = false break end end
      if ok then return true end
    end
  end
  return false
end

-- Craft n of a step's recipe out of the bags, making its parts the way the plan says; products go
-- into the bags. Returns nil, or the item the bags ran out of.
function H.craftStep(key, st, n)
  local pool = M.bags
  local function take(id, cnt, depth)
    local have = pool[id] or 0
    if have >= cnt then pool[id] = have - cnt return nil end
    local r = depth < 5 and H.partRecipe(key, st, id)
    if not r then return id end
    local crafts = math.ceil((cnt - have) / (r.yield or 1))
    for _, re in ipairs(r.reagents) do local short = take(re[1], re[2] * crafts, depth + 1); if short then return short end end
    pool[id] = (pool[id] or 0) + crafts * (r.yield or 1) - cnt
    return nil
  end
  local r = st.recipe
  for _ = 1, n do
    for _, re in ipairs(r.reagents) do local short = take(re[1], re[2], 0); if short then return short end end
    if r.item then pool[r.item] = (pool[r.item] or 0) + (r.yield or 1) end
  end
end
