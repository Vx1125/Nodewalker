-- Play-through, one case per crafting profession: a level-60 character at skill 1, prices scanned,
-- the plan opened, exactly the Shopping list bought (items into the bags, bought recipes learned,
-- fees paid at the trainer and at each rank), then every step crafted through the page's own
-- Create button with seeded skill-up luck until 300. At every step:
--   Create is enabled with the count the bags allow (up to the step's crafts),
--   nothing is asked for beyond what was bought (else it is a shortfall: counted, bought, go on),
--   the recipes are the locked plan's, the rank bar and the tabs are right through each rank-up,
--   and the layout checks find nothing new.
-- The shortfall counts go to the notes (and the report). All against the mock: luck is the mock's
-- seeded draw at the engine's own chance, (grey - skill) / (grey - yellow).

local CRAFT = { "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid" }
local SEED = { alchemy = 11, blacksmithing = 23, enchanting = 37, engineering = 41, leatherworking = 53, tailoring = 67, cooking = 79, firstaid = 83 }
local function NW() return SC.NW end
local function D() return SC.NW.Native.Debug() end
local function txt(o) return o and o:IsVisible() and SC.textOf(o) or "" end
local CAP = { 75, 150, 225, 300 }

local function points(plan, from)
  local t = {}
  for _, st in ipairs(plan.steps) do
    for sk = math.max(st.from, from), st.to - 1 do t[sk] = st.recipe and st.recipe.name or "-" end
  end
  return t
end
-- how many crafts the bags allow (the mock's own count, not the addon's)
local function canMake(r)
  local n = math.huge
  for _, re in ipairs(r.reagents or {}) do n = math.min(n, math.floor((WOW.char.bags[re[1]] or 0) / re[2])) end
  return n == math.huge and 0 or n
end
local function known(key, name) return WOW.char.learned[key] and WOW.char.learned[key][name] end

local function playthrough(key)
  SC.character{ profs = { [key] = { rank = 1, max = 75 } }, known = { [key] = "trainer" }, money = 2000000000, level = 60 }
  SC.load()
  -- (bought recipes on: without them Blacksmithing, Leatherworking, Tailoring, Cooking and First Aid
  -- have stretches no recipe covers, and the plan can't reach 300)
  NW().db.settings.planRecipeItems = true
  NW().InvalidatePlans()
  local seedEnv = os and os.getenv and tonumber(os.getenv("NW_SEED") or "")
  SC.luck(seedEnv or SEED[key])
  WOW.trade.castTime = 1
  WOW.ahUpdated() -- (prices scanned)
  SC.open(key)
  SC.tab("Leveling")
  SC.settle(2)
  T.errorsSince()
  local R = { key = key, steps = 0, crafts = 0, shortEvents = 0, shortPieces = 0, shortItems = {}, offList = 0, recipeChanges = 0,
    rankUps = 0, findings = 0, badCreate = 0 }
  -- the plan, opened: its Shopping list
  T.eq(NW().KitState(key), "draft", key .. ": a draft before buying")
  SC.selectWhere(function(r) return r.shop end)
  local plan0 = D().rows.plan
  local c0 = NW().PlanCosts(key, plan0)
  local listTotal, listFees = c0.total, c0.trainerFees + c0.rankFees
  local listed = {} -- recipes the Shopping list has you learn or buy
  for _, e in ipairs(c0.recipeList) do listed[e.recipe.name] = true end
  R.unlisted = {}
  local d = SC.detail()
  -- buy exactly what it lists: each material line's need less have; each recipe item to buy
  local bought = {}
  for _, it in ipairs(d.items) do
    if it.need then
      local n = it.need - it.have
      if n > 0 then SC.buy(it.id, n); bought[it.id] = (bought[it.id] or 0) + n end
    elseif it.id and it.right ~= "In bags" then
      SC.buy(it.id, 1); bought[it.id] = (bought[it.id] or 0) + 1
    end
  end
  SC.settle(4) -- (the planner hears of the bags 2 s after the game's last bag event, the page 1 s later)
  T.eq(NW().KitState(key), "locked", key .. ": buying the list locked the plan")
  SC.selectWhere(function(r) return r.shop end)
  local after = SC.detail()
  local left = 0
  for _, it in ipairs(after.items) do if it.need and it.have < it.need then left = left + 1 end end
  T.eq(left, 0, key .. ": bought: nothing left to buy on the Shopping list")
  T.eq(after.money["To buy"] or -1, SC.coins(NW().Money(NW().PlanCosts(key, D().rows.plan).total)), key .. ": To buy after buying = what's left (fees)")
  local plan1 = D().rows.plan
  local locked = points(plan1, 1)
  -- every item the plan may use: what was bought, and what the profession makes
  local okItem = {}
  for id in pairs(bought) do okItem[id] = true end
  for _, r in ipairs(NW().RECIPES[key]) do if r.item then okItem[r.item] = true end end
  local feesPaid = 0
  local lastSkill, stuck = 0, 0
  local guard = 0
  while SC.skill(key) < 300 and guard < 4000 do
    guard = guard + 1
    local sk = SC.skill(key)
    local p = WOW.char.profs[key]
    -- a new rank at the trainer
    if sk >= p.max then
      local name, fee = SC.trainRank(key)
      if not name then T.fail(key .. ": no rank to train at " .. sk) break end
      feesPaid = feesPaid + fee
      R.rankUps = R.rankUps + 1
      SC.tab("Leveling")
      local bar = D().W.bar
      local want = ("%d/%d"):format(sk, p.max)
      T.ok(bar and txt(bar.Rank.Text):find(want, 1, true), ("%s: the rank bar after %s reads %s (%s)"):format(key, name, want, bar and txt(bar.Rank.Text) or "-"))
      local tabs = {}
      for _, t in ipairs(SC.tabs()) do tabs[#tabs + 1] = t.text end
      local tl = table.concat(tabs, ",")
      T.ok(tl:find("Leveling", 1, true) and tl:find("Recipes", 1, true), key .. ": the tabs after " .. name .. " (" .. tl .. ")")
    end
    -- the plan as the page has it now; its step at this skill
    local plan = D().rows.plan
    if not plan then T.fail(key .. ": no plan shown at " .. sk) break end
    local cur
    for _, st in ipairs(plan.steps) do if st.recipe and st.from <= sk and sk < st.to then cur = st break end end
    if not cur then T.fail(key .. ": no step at skill " .. sk) break end
    -- the recipes are the locked plan's
    local now = points(plan, sk)
    for s2, name in pairs(now) do
      if locked[s2] ~= name then R.recipeChanges = R.recipeChanges + 1; T.fail(("%s: skill %d is %s, locked %s"):format(key, s2, name, tostring(locked[s2]))) break end
    end
    -- nothing asked beyond the bought list (spares aside: then it is a shortfall)
    local c = NW().PlanCosts(key, plan)
    for _, e in ipairs(c.list) do
      if not okItem[e.id] and e.need > 0 then R.offList = R.offList + 1; T.fail(("%s at %d: asks for %s, never on the list"):format(key, sk, tostring(e.id))) okItem[e.id] = true end
    end
    -- the next thing to do on the page, top down: a tool to make, a part to make first, the step
    local todo
    for _, row in ipairs(D().rows) do
      if not todo and not row.header and not row.shop then
        if row.tool and row.tool.step == cur and row.tool.recipe then todo = row
        elseif row.prep and row.step == cur then todo = row
        elseif row.step == cur and not row.prep and not row.train and not row.tool then todo = row end
      end
    end
    if not todo then T.fail(key .. ": nothing to do at " .. sk) break end
    local r = (todo.tool and todo.tool.recipe) or (todo.prep and todo.prep.recipe) or cur.recipe
    local want = todo.tool and 1 or todo.prep and todo.prep.crafts or cur.crafts
    -- learn it first: a recipe bought (in the bags) or taught by the trainer
    if not known(key, r.name) then
      if r.recipeItem and (WOW.char.bags[r.recipeItem] or 0) > 0 then
        SC.useRecipe(key, r.recipeItem, r.name)
      elseif r.src == "trainer" or r.src == "rank" then
        local fee = r.fee or 0
        SC.trainRecipe(key, r.name, fee)
        feesPaid = feesPaid + fee
        if fee > 0 and not listed[r.name] then R.unlisted[#R.unlisted + 1] = ("%s (%s, %d)"):format(r.name, todo.tool and "tool" or todo.prep and "make first" or "step", fee) end
      else
        R.shortEvents = R.shortEvents + 1
        T.fail(("%s at %d: %s isn't known and its recipe wasn't bought"):format(key, sk, r.name))
        if r.recipeItem then SC.buy(r.recipeItem, 1); SC.useRecipe(key, r.recipeItem, r.name) else WOW.learnRecipe(key, r.name); SC.settle(2.5) end
      end
    end
    -- select it; Create must offer what the bags allow, up to the crafts it needs
    SC.selectWhere(function(x) return x.id == todo.id end)
    local W = D().W
    local can = canMake(r)
    if can == 0 then
      -- short: the bags can't make one. Bad luck used the spares up: buy what this one is short of
      R.shortEvents = R.shortEvents + 1
      R.shortAt = R.shortAt or {}
      R.shortAt[#R.shortAt + 1] = ("%s at %d"):format(r.name, sk)
      for _, re in ipairs(r.reagents) do
        local per = re[2] * math.max(1, want)
        local miss = per - (WOW.char.bags[re[1]] or 0)
        if miss > 0 then
          SC.buy(re[1], miss)
          R.shortPieces = R.shortPieces + miss
          R.shortItems[re[1]] = (R.shortItems[re[1]] or 0) + miss
        end
      end
      SC.settle(2)
      SC.selectWhere(function(x) return x.id == todo.id end)
      can = canMake(r)
    end
    local n = math.min(can, want)
    local ct = txt(W.create)
    if not T.ok(W.create:IsVisible() and W.create:IsEnabled() and ct:find("%[" .. n .. "%]"), key .. ": Create offers what the bags allow") then
      R.badCreate = R.badCreate + 1
      T.fail(("%s at %d, %s: Create should offer [%d] (can %d, needs %d): %s%s"):format(key, sk, r.name, n, can, want, ct,
        W.create:IsEnabled() and "" or " (off)"))
    end
    T.layout(("%s at %d: %s"):format(key, sk, r.name), SC.frame())
    -- Create, then one cast at a time; a step stops once its skill is reached
    W.create:Click()
    local made = 0
    for _ = 1, n do
      WOW.advance(1)
      SC.settle()
      made = made + 1
      if not todo.prep and not todo.tool and SC.skill(key) >= cur.to then break end
    end
    WOW.stopCraft()
    SC.settle(1.2)
    R.crafts = R.crafts + made
    if todo.step == cur and not todo.prep then R.steps = R.steps + 1 end
    if SC.skill(key) == lastSkill and made == 0 then stuck = stuck + 1 else stuck = 0 end
    lastSkill = SC.skill(key)
    if stuck >= 3 then T.fail(key .. ": stuck at " .. lastSkill) break end
    local errs = T.errorsSince()
    for _, e in ipairs(errs) do T.fail(key .. ": " .. e.msg) end
    if #errs > 0 then break end
  end
  T.eq(SC.skill(key), 300, key .. ": reached 300")
  T.eq(feesPaid, listFees, key .. ": fees paid at the trainer = the Shopping list's Training (not on it: " .. table.concat(R.unlisted, ", ") .. ")")
  local items = {}
  for id, n in pairs(R.shortItems) do items[#items + 1] = ("%s x%d"):format(NW().ItemName(id) or tostring(id), n) end
  T.note(("PLAYTHROUGH %s: steps %d, crafts %d, rank-ups %d, shortfalls %d (%d pieces: %s; %s), off-list asks %d, recipe changes %d, Create wrong %d, list total %d, fees %d")
    :format(key, R.steps, R.crafts, R.rankUps, R.shortEvents, R.shortPieces, table.concat(items, ", "), table.concat(R.shortAt or {}, ", "), R.offList, R.recipeChanges, R.badCreate, listTotal, feesPaid))
  T.eq(R.offList, 0, key .. ": nothing asked that wasn't on the bought list")
  T.eq(R.recipeChanges, 0, key .. ": the recipes never changed")
  T.eq(R.badCreate, 0, key .. ": Create always offered the right count")
end

local only = os and os.getenv and os.getenv("NW_PLAY")
for _, key in ipairs(CRAFT) do if not only or only == key then
  T.case("play-through: " .. key .. " 1-300 from the bought list", function() playthrough(key) end)
end end
