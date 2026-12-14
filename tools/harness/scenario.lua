------------------------------------------------------------------------
-- scenario.lua: define a character and drive Nodewalker's UI, or call its
-- planner directly. Global SC. Typical use:
--
--   SC.character{ profs = { tailoring = 120 }, known = { tailoring = "trainer" },
--                 bags = { [2589] = 40 }, ah = "default" }
--   SC.load()                       -- the addon, logged in
--   SC.open("tailoring")            -- the Professions window on Tailoring
--   SC.tab("Leveling")              -- a bottom tab
--   for i, r in ipairs(SC.rows()) do SC.select(i) end
--   local m = SC.menu("Level to")   -- a dropdown's menu; SC.pick(m, "225")
--   local p = SC.plan("tailoring", 120, 225) -- the planner, as plain tables
--
-- Everything here drives the mock the way a player's input would and then
-- lets the client "render a frame" (WOW.settle: zero-delay timers, sizes).
------------------------------------------------------------------------
local WOW = WOW
local SC = {}
_G.SC = SC
local NW

local function settle(sec)
  WOW.settle()
  if sec and sec > 0 then WOW.advance(sec) end
  WOW.settle()
end
SC.settle = settle

------------------------------------------------------------------------
-- Character
------------------------------------------------------------------------
local function capFor(rank)
  if rank < 75 then return 75 elseif rank < 150 then return 150 elseif rank < 225 then return 225 end
  return 300
end

-- Recipes the mock's trade skill window lists, from the addon's own data
-- (leveling data and the catalog). Recipe IDs: the recipe's spell ID when the
-- data has one, else 900000 + n. NOTE: this is the addon's data used as the
-- game's truth; a recipe the real game lists differently is not caught here.
local recipeSeq = 900000
-- GetRecipeSourceText, in the game's style ("|cFFFFD200Drop: |rName|n|cFFFFD200Zone: |rZone"),
-- made from the addon's own source data (Catalog "where": D = drop, V<faction> = vendor, T/B = trainer).
-- The real client's wording for Forever is not known here.
function SC.sourceText(r)
  local w = r.where
  if not w or w == "" then return r.src == "trainer" and "|cFFFFD200Trainer|r" or nil end
  local lines = {}
  for part in w:gmatch("[^;]+") do
    local k = part:sub(1, 1)
    local rest = part:sub(2)
    local label = "Drop"
    if k == "V" then label = "Vendor"; rest = rest:sub(2) elseif k == "T" or k == "B" then label = "Trainer" elseif k ~= "D" then rest = part end
    local who, zone = rest:match("^(.-), (.+)$")
    lines[#lines + 1] = ("|cFFFFD200%s: |r%s"):format(label, who or rest)
    if zone then lines[#lines + 1] = ("|cFFFFD200Zone: |r%s"):format(zone) end
  end
  return table.concat(lines, "|n")
end
local function buildRecipes(key)
  if WOW.recipes[key] then return WOW.recipes[key] end
  local list, seen = {}, {}
  for _, src in ipairs({ NW.RECIPES[key] or {}, NW.CATALOG and NW.CATALOG[key] or {} }) do
    for _, r in ipairs(src) do
      if r.name and not seen[r.name] then
        seen[r.name] = true
        local id = r.spell
        if not id or WOW.recipeByID[id] then recipeSeq = recipeSeq + 1; id = recipeSeq end
        local reagents = {}
        for _, re in ipairs(r.reagents or {}) do reagents[#reagents + 1] = { re[1], re[2] } end
        list[#list + 1] = { id = id, name = r.name, item = r.item, yield = r.yield or 1, reagents = reagents,
          orange = r.orange, yellow = r.yellow, green = r.green, grey = r.grey,
          learn = r.orange or r.yellow or 1, src = r.src, category = r.cat or "Recipes",
          source = SC.sourceText(r), recipeItem = r.recipeItem }
      end
    end
  end
  table.sort(list, function(a, b) if a.learn ~= b.learn then return a.learn < b.learn end return a.name < b.name end)
  WOW.defineRecipes(key, list)
  return list
end
SC.buildRecipes = buildRecipes

-- which recipes the character knows: "all", "none", "trainer" (every trainer recipe up to the
-- skill), a number (that many, lowest first) or a list of names
local function applyKnown(key, spec, rank)
  local list = buildRecipes(key)
  local set = {}
  if spec == "all" then for _, r in ipairs(list) do set[r.name] = true end
  elseif spec == "trainer" or spec == nil then
    for _, r in ipairs(list) do if (r.src == "trainer" or r.src == "rank") and r.learn <= math.max(1, rank) then set[r.name] = true end end
  elseif type(spec) == "number" then for i = 1, math.min(spec, #list) do set[list[i].name] = true end
  elseif type(spec) == "table" then for _, n in ipairs(spec) do set[n] = true end end
  WOW.char.learned[key] = set
end

-- deterministic auction prices for every reagent and recipe item in the data
local function defaultPrices()
  local ids = {}
  for _, set in ipairs({ NW.RECIPES, NW.CATALOG or {} }) do
    for _, list in pairs(set) do
      for _, r in ipairs(list) do
        for _, re in ipairs(r.reagents or {}) do ids[re[1]] = true end
        if r.item then ids[r.item] = true end
        if type(r.recipeItem) == "number" then ids[r.recipeItem] = true end
      end
    end
  end
  for id in pairs(ids) do
    if not WOW.ah[id] then WOW.ah[id] = { price = 40 + (id * 7919) % 4960, age = 0 } end
  end
end

-- SC.character{ name, faction, class, level, money, map,
--   profs = { key = rank | { rank, max, mod } }, known = { key = spec },
--   bags = { [id] = n }, bank = { [id] = n }, reps = { [factionID] = standing 1-8 },
--   ah = "default" | { [id] = { price = copper, age = days } } | false, uncached = { id, ... } }
function SC.character(t)
  local c = WOW.newChar()
  for _, k in ipairs({ "name", "faction", "class", "classLocal", "race", "level", "money", "map", "realm" }) do if t[k] ~= nil then c[k] = t[k] end end
  for key, v in pairs(t.profs or {}) do
    if type(v) == "number" then c.profs[key] = { rank = v, max = capFor(v), mod = 0 }
    else c.profs[key] = { rank = v.rank or v[1], max = v.max or v[2] or capFor(v.rank or v[1]), mod = v.mod or 0 } end
  end
  for id, n in pairs(t.bags or {}) do c.bags[id] = n end
  for id, n in pairs(t.bank or {}) do c.bank[id] = n end
  for id, s in pairs(t.reps or {}) do c.reps[id] = s end
  for id, v in pairs(t.quests or {}) do c.quests[id] = v end
  WOW.char = c
  SC.spec = t
  WOW.ah = {}
  if t.ah == false then WOW.setAuctionator(false) else WOW.setAuctionator(true) end
  if type(t.ah) == "table" then for id, e in pairs(t.ah) do WOW.ah[id] = type(e) == "number" and { price = e, age = 0 } or e end end
  WOW.uncached = {}
  for _, id in ipairs(t.uncached or {}) do WOW.uncached[id] = true end
  if NW then SC.applyCharacter() end
end

function SC.applyCharacter()
  local t = SC.spec or {}
  WOW.recipes, WOW.recipeByID = {}, {}
  for key, s in pairs(WOW.char.profs) do
    if NW.RECIPES[key] or (NW.CATALOG and NW.CATALOG[key]) then applyKnown(key, t.known and t.known[key], s.rank) end
  end
  if t.ah == "default" or t.ah == nil then defaultPrices() end
  WOW.fire("SKILL_LINES_CHANGED")
  WOW.fire("BAG_UPDATE_DELAYED")
  settle(4) -- (the addon caches skill for 3 s)
end

-- load the addon (once per runtime) with the character defined so far
function SC.load(opts)
  if NW then return NW end
  WOW.setAuctionator(not (SC.spec and SC.spec.ah == false))
  NW = WOW.loadAddon(REPO_ROOT, opts)
  SC.NW = NW
  if SC.spec then SC.applyCharacter() end
  return NW
end

------------------------------------------------------------------------
-- Frame tree helpers
------------------------------------------------------------------------
function SC.walk(root, fn, all)
  local seen = {}
  local function w(f, depth)
    if seen[f] then return end
    seen[f] = true
    if not all and not f:IsVisible() then return end
    fn(f, depth)
    for _, r in ipairs(f.__s.regions) do if all or r:IsVisible() then fn(r, depth + 1) end end
    for _, c in ipairs(f.__s.children) do w(c, depth + 1) end
  end
  w(root, 0)
end
local function textOf(o)
  if o.GetText then local ok, t = pcall(o.GetText, o) if ok and type(t) == "string" then return WOW.stripMarkup(t) end end
end
SC.textOf = textOf

function SC.findAll(pred, root)
  local out = {}
  SC.walk(root or WOW.UIParent, function(o) if pred(o) then out[#out + 1] = o end end)
  return out
end
-- a visible button by its text (exact, else contains)
function SC.button(text, root)
  local exact, part
  SC.walk(root or WOW.UIParent, function(o)
    if o:IsObjectType("Button") then
      local t = textOf(o)
      if t == text then exact = exact or o elseif t and t:find(text, 1, true) then part = part or o end
    end
  end)
  return exact or part
end

------------------------------------------------------------------------
-- The Professions window and Nodewalker's pages in it
------------------------------------------------------------------------
function SC.open(key)
  WOW.openProfession(key)
  settle(1)
  return SC.frame()
end
function SC.overview()
  WOW.openOverview()
  settle(1)
  return SC.frame()
end
function SC.close()
  if _G.ProfessionsFrame then _G.HideUIPanel(_G.ProfessionsFrame) end
  settle(0.1)
end
function SC.frame() return rawget(_G, "ProfessionsFrame") end
-- the bottom tabs: { { text, button } } shown, left to right
function SC.tabs()
  local f = SC.frame()
  if not f then return {} end
  local out = {}
  for _, c in ipairs(f.__s.children) do
    if not c.__s.blizz and c:IsVisible() then
      local btns = {}
      for _, b in ipairs(c.__s.children) do if b:IsObjectType("Button") and b:IsShown() and b:GetID() > 0 then btns[#btns + 1] = b end end
      if #btns >= 3 then
        table.sort(btns, function(a, b) return (a:GetLeft() or 0) < (b:GetLeft() or 0) end)
        for _, b in ipairs(btns) do out[#out + 1] = { text = textOf(b), button = b } end
      end
    end
  end
  return out
end
function SC.tab(label)
  for _, t in ipairs(SC.tabs()) do
    if t.text == label then
      t.button:Click()
      settle(0.5)
      return true
    end
  end
  local names = {}
  for _, t in ipairs(SC.tabs()) do names[#names + 1] = tostring(t.text) end
  error(("no tab %q (shown: %s)"):format(label, table.concat(names, ", ")), 2)
end
-- the Nodewalker page (shown while a Nodewalker tab is on)
function SC.page()
  local f = SC.frame()
  if not f then return nil end
  for _, c in ipairs(f.__s.children) do
    if not c.__s.blizz and c:IsVisible() and c.__s.points.TOPLEFT and c.__s.points.BOTTOMRIGHT then return c end
  end
end
-- list rows on the page: { button, text, id, selected }
function SC.rows()
  local page = SC.page()
  if not page then return {} end
  local out = {}
  SC.walk(page, function(o)
    if o:IsObjectType("Button") and rawget(o, "label") and rawget(o, "range") then
      out[#out + 1] = { button = o, text = textOf(o.label), id = rawget(o, "id") }
    end
  end)
  table.sort(out, function(a, b) return (a.button:GetTop() or 0) > (b.button:GetTop() or 0) end)
  return out
end
-- list headers (collapsible)
function SC.headers()
  local page = SC.page()
  if not page then return {} end
  local out = {}
  SC.walk(page, function(o)
    if o:IsObjectType("Button") and rawget(o, "foldKey") then out[#out + 1] = { button = o, text = rawget(o, "foldKey") } end
  end)
  return out
end
function SC.select(which)
  local rows = SC.rows()
  local r
  if type(which) == "number" then r = rows[which]
  else for _, x in ipairs(rows) do if x.text == which or (x.text and x.text:find(which, 1, true)) then r = x break end end end
  if not r then error("no row " .. tostring(which), 2) end
  r.button:Click()
  settle(0.1)
  return r
end
-- dropdown buttons shown (on the page, or under root)
function SC.dropdowns(root)
  local out = {}
  SC.walk(root or SC.page() or WOW.UIParent, function(o)
    if o:IsObjectType("Button") and (rawget(o, "menuGenerator") or rawget(o, "menuDescription") or rawget(o, "nwMenu")) then
      out[#out + 1] = { button = o, text = o.Text and textOf(o.Text) or textOf(o) }
    end
  end)
  return out
end
-- open a dropdown (by its text, a part of it, or the button) -> menu; SC.entries(m), SC.pick(m, text)
function SC.menu(which, root)
  local b = which
  if type(which) == "string" then
    for _, d in ipairs(SC.dropdowns(root)) do
      if d.text and (d.text == which or d.text:find(which, 1, true)) then b = d.button break end
    end
  end
  if type(b) ~= "table" then error("no dropdown " .. tostring(which), 2) end
  return SC.openMenu(b)
end
-- open a dropdown's menu as a click does: a game dropdown's own menu, or (the flat look's plain
-- button) the context menu its click opens
function SC.openMenu(b)
  if rawget(b, "menuGenerator") or rawget(b, "menuDescription") then return WOW.openMenu(b) end
  WOW.lastMenu = nil
  b:Click()
  local m = WOW.lastMenu
  if not (m and m.owner == b) then error("[harness] clicking " .. tostring(SC.textOf(b)) .. " opened no menu", 2) end
  return m
end
function SC.entries(m) return WOW.menuEntries(m) end
function SC.pick(m, which)
  local r = WOW.pickMenu(m, which)
  settle(0.5)
  return r
end
-- The profession picker shown on the page: the rank bar's arrow, or the dropdown at the top right
-- (the addon marks whichever it built as nwPicker). nil when none is shown.
function SC.picker()
  local found
  local page = SC.page()
  if not page then return nil end
  SC.walk(page, function(o)
    if not found and rawget(o, "nwPicker") and o:IsVisible() then found = o end
  end)
  return found
end
-- the profession the Nodewalker page shows (its key), from the addon
function SC.shown() return SC.NW.Native.Debug and (SC.NW.Native.Debug().key) or nil end
-- Browse to a profession through the picker, as a player would: open it (click 1), pick the
-- entry (click 2). Returns the number of clicks it took (0 when it is already shown); raises when
-- there is no picker or no entry for it.
function SC.browse(name)
  local p = SC.picker()
  if not p then error("no profession picker shown", 2) end
  local m = SC.openMenu(p)
  local first = WOW.menuEntries(m)[1]
  if first and first.kind == "title" and WOW.stripMarkup(first.text or "") == name then return 0 end -- (the shown one is the title)
  SC.pick(m, name)
  return 2
end
-- type into the page's search box (as keys typed: OnTextChanged with userInput)
function SC.searchBox()
  local page = SC.page()
  local box
  if page then SC.walk(page, function(o) if o:IsObjectType("EditBox") and not box then box = o end end) end
  return box
end
function SC.type(text, box)
  box = box or SC.searchBox()
  if not box then error("no search box shown", 2) end
  box:SetFocus()
  box.__s.typing = true
  box:SetText(text)
  box.__s.typing = false
  settle(0.5)
  return box
end

------------------------------------------------------------------------
-- Game actions
------------------------------------------------------------------------
local function recipeID(key, name)
  for _, r in ipairs(buildRecipes(key)) do if r.name == name then return r.id, r end end
  error("no recipe " .. tostring(name) .. " in " .. tostring(key), 3)
end
SC.recipeID = recipeID
-- craft n of a recipe (the profession window must be open on its profession; the mock opens it)
function SC.craft(key, name, n)
  if WOW.trade.open ~= key then SC.open(key) end
  local id = recipeID(key, name)
  local before = WOW.char.profs[key].rank
  C_TradeSkillUI.CraftRecipe(id, n or 1)
  WOW.advance((WOW.trade.castTime or 0) * (n or 1) + 0.5)
  settle(1)
  return WOW.char.profs[key].rank - before
end
function SC.learn(key, name)
  WOW.learnRecipe(key, name)
  settle(2.5)
end
function SC.give(id, n, where) WOW.giveItem(id, n, where); settle(0.5) end
function SC.advance(sec) WOW.advance(sec); settle() end
function SC.skill(key) local s = WOW.char.profs[key] return s and s.rank end

------------------------------------------------------------------------
-- The planner, as plain tables
------------------------------------------------------------------------
local function itemName(id) return NW.ItemName and NW.ItemName(id) or WOW.itemRec(id).name end
function SC.plan(key, from, to)
  NW.InvalidatePlans()
  local plan = NW.BuildPlan(key, from, to)
  local out = { key = key, from = from, to = to, total = plan.total, spend = plan.spend, fees = plan.fees, steps = {}, shopping = {}, prep = {}, tools = {}, raw = plan }
  local index = {}
  for i, st in ipairs(plan.steps) do
    index[st] = i
    local mats = {}
    for _, m in ipairs(st.mats or {}) do mats[#mats + 1] = { id = m[1], name = itemName(m[1]), n = m[2] } end
    out.steps[i] = { recipe = st.recipe and st.recipe.name or nil, from = st.from, to = st.to, crafts = st.crafts, spare = st.spare,
      cost = st.cost, mats = mats, rankUp = st.rankUp and st.rankUp.name or nil, needsRecipe = st.needsRecipe, src = st.recipe and st.recipe.src }
  end
  local list, total = NW.ShoppingList(key, plan)
  out.shoppingTotal = total
  for _, e in ipairs(list) do
    out.shopping[#out.shopping + 1] = { id = e.id, name = itemName(e.id), need = e.need, have = e.have, buy = e.buy, price = e.price, src = e.src, cost = e.cost, quest = e.quest }
  end
  for st, l in pairs(NW.PlanPrep(key, plan) or {}) do
    for _, p in ipairs(l) do out.prep[#out.prep + 1] = { step = index[st], recipe = p.recipe.name, crafts = p.crafts } end
  end
  table.sort(out.prep, function(a, b) return a.step < b.step end)
  for _, t in ipairs(NW.PlanTools(key, plan) or {}) do
    out.tools[#out.tools + 1] = { item = t.item, name = itemName(t.item), recipe = t.recipe and t.recipe.name, step = index[t.step], have = t.have }
  end
  return out
end

------------------------------------------------------------------------
-- The plan as the page shows it, and a player's errands (buy, learn, train)
------------------------------------------------------------------------
-- the page's selected row (Native's row table) and its index in SC.rows()
function SC.selected()
  local D = NW.Native.Debug()
  for _, r in ipairs(D.rows) do if not r.header and r.id == D.sel[D.view] then return r, D end end
  return nil, D
end
-- select a Leveling row by a test on Native's row table; returns the row (nil: none shown)
function SC.selectWhere(pred)
  for i = 1, #SC.rows() do
    local D = NW.Native.Debug()
    local ui = SC.rows()[i]
    local row
    for _, r in ipairs(D.rows) do if not r.header and r.id == ui.id then row = r end end
    if row and pred(row) then
      ui.button:Click()
      settle(0.1)
      return row, i
    end
  end
end
-- the detail panel as text: { name, sub, note, stats = { lines top down }, items = { { id, text, have, need, right } },
--   label, buttons = { [text] = button shown } }
function SC.detail()
  local W = NW.Native.Debug().W
  local function t(o) return o and o:IsVisible() and textOf(o) or "" end
  local out = { name = t(W.name), sub = t(W.sub), note = t(W.note), label = t(W.reagentsLabel), stats = {}, items = {}, buttons = {} }
  out.money = {} -- [label] = copper, from the totals' raw text (coins are textures)
  for i = #W.stats.lines, 1, -1 do
    local l = W.stats.lines[i]
    local x = t(l)
    if x ~= "" then
      out.stats[#out.stats + 1] = x
      local label = x:match("^([^:]+):")
      if label then out.money[label] = SC.coins(l:GetText()) end
    end
  end
  -- (a group's header row isn't an item: out.groups lists them, and each item says which it is under)
  out.groups = {}
  local group
  for _, r in ipairs(W.reagents) do
    if r:IsVisible() and rawget(r, "header") then
      group = rawget(r, "header")
      out.groups[#out.groups + 1] = group
    elseif r:IsVisible() then
      local text = t(r.text)
      local have, need = text:match("^(%d+)/(%d+) ")
      out.items[#out.items + 1] = { id = rawget(r, "id"), text = text, have = tonumber(have), need = tonumber(need), right = t(r.price), group = group,
        cost = r.price:GetText() and r.price:GetText():find("MoneyFrame", 1, true) and SC.coins(r.price:GetText()) or nil }
    end
  end
  for _, k in ipairs({ "create", "map", "search", "alt", "alt2" }) do
    local b = W[k]
    if b and b:IsVisible() then out.buttons[t(b):gsub(" %[%d+%]$", "")] = b end
  end
  return out
end
-- money text as NW.Money writes it (coin textures after the numbers) -> copper
function SC.coins(text)
  text = tostring(text or ""):gsub("|T[^|]*GoldIcon[^|]*|t", "g"):gsub("|T[^|]*SilverIcon[^|]*|t", "s"):gsub("|T[^|]*CopperIcon[^|]*|t", "c")
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local g = tonumber(text:match("(%d+)g")) or 0
  local s = tonumber(text:match("(%d+)s")) or 0
  local c = tonumber(text:match("(%d+)c")) or 0
  return g * 10000 + s * 100 + c
end
-- a player's purchase: the item lands in the bags (as the mailbox gives it)
function SC.buy(id, n)
  if n and n > 0 then WOW.giveItem(id, n) end
end
-- use a recipe item from the bags: it's gone and the recipe is learned
function SC.useRecipe(key, itemID, name)
  if itemID then WOW.giveItem(itemID, -1) end
  WOW.learnRecipe(key, name)
  settle(2.5)
end
-- learn a recipe at the trainer: pay its fee
function SC.trainRecipe(key, name, fee)
  WOW.char.money = (WOW.char.money or 0) - (fee or 0)
  WOW.learnRecipe(key, name)
  settle(2.5)
end
-- train the next rank: its fee paid, the items its quest asks for handed in, the cap raised.
-- Returns the rank's name and the fee paid (nil when there is no next rank).
function SC.trainRank(key)
  local s = WOW.char.profs[key]
  for _, rk in ipairs(NW.RANKS) do
    if rk.cap > s.max then
      local fee = NW.RANK_FEE[key] and NW.RANK_FEE[key][rk.name] or 0
      WOW.char.money = (WOW.char.money or 0) - fee
      local _, _, _, _, _, needs = NW.RankWhere(key, rk.name)
      for _, it in ipairs(needs or {}) do WOW.giveItem(it[1], -it[2]) end
      s.max = rk.cap
      WOW.fire("SKILL_LINES_CHANGED")
      settle(4)
      return rk.name, fee, needs
    end
  end
end
-- seeded skill-up luck for the mock's crafts (nil: the old deterministic share)
function SC.luck(seed)
  if not seed then WOW.trade.rng = nil return end
  local x = seed % 2147483647
  if x <= 0 then x = x + 2147483646 end
  WOW.trade.rng = function()
    x = (x * 16807) % 2147483647
    return (x - 1) / 2147483646
  end
end

return SC
