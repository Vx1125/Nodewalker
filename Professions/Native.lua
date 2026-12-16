local ADDON, NW = ...

------------------------------------------------------------------------
-- Nodewalker inside the game's own Professions window.
-- Bottom tabs (Recipes | Leveling | Missing | Profit | Cooldowns). Each Nodewalker page is
-- laid out like the game's recipe page: a list on the left with its controls on
-- top, the selected entry on the right, the buttons where Create sits.
------------------------------------------------------------------------
local UI, S = NW.UI, NW.STYLE
local HEX = S.HEX -- (the colour scheme: red short/unmet/loss, green ready/done/gain, dim notes)
local N = {}
NW.Native = N

local VIEWS = { "recipes", "leveling", "missing", "profit", "cooldowns", "characters" }
local LABELS = { leveling = "Leveling", missing = "Missing", profit = "Profit", cooldowns = "Cooldowns", characters = "Characters" }
local COOK_MODES = { combined = "Fishing + Cooking", finder = "Find fish", journal = "Catch journal" }
local CRAFT_ONLY = { missing = true, profit = true }
-- Mining, Herbalism, Skinning: a gathering plan on Leveling, no recipes to miss or sell
local function isGather(key)
  local p = key and NW.PROF_BY_KEY[key]
  return p ~= nil and key ~= "fishing" and p.kind ~= "craft"
end
local function viewOK(key, v)
  if COOK_MODES[v] then return key == "cooking" end
  return not (CRAFT_ONLY[v] and (key == "fishing" or isGather(key)))
end
local resync -- (set below: lay the tabs and page out again)
local layoutButtons -- (set below: the bottom buttons right to left)
local rowMenu -- (set below: a row's right-click menu)

local frame      -- ProfessionsFrame
local holder     -- the bottom tabs
local page       -- the Nodewalker page (one, shared by the views)
local W = {}     -- its pieces
local view = "recipes"
local wantView   -- a view asked for before the window was open
local collapsed = {} -- [view .. ":" .. heading]
local rows = {}
local function folded(name) return collapsed[view .. ":" .. name] end
local sel = {}   -- [view] = id of the selected row
local search = ""

local function st() return NW.db.settings end

-- The skill-up chance at a skill, as the recipe list shows it: an icon left of the name
-- ("High" orange, "Medium" yellow, "Low" green; nothing for grey). The name's own colour says
-- only whether you have the recipe (white) or not (grey).
local function difficulty(r, skill)
  if not (r.yellow and r.grey) then return nil end
  if skill < r.yellow then return "High" end
  if skill >= r.grey then return nil end
  if skill < (r.yellow + r.grey) / 2 then return "Medium" end
  return "Low"
end
local SKILL_COLOR = { High = S.optimal, Medium = S.medium, Low = S.easy }
local SKILL_TIP = { High = PROFESSIONS_SKILL_UP_OPTIMAL, Medium = PROFESSIONS_SKILL_UP_MEDIUM, Low = PROFESSIONS_SKILL_UP_EASY }
local SKILL_W = 16 -- (the icon's slot)
local SKILL_ICONS = UI.HasAtlas("Professions-Icon-Skill-High") and true or false

local function font(name, fallback) return _G[name] and name or fallback end
local function fs(parent, obj, justify)
  local t = parent:CreateFontString(nil, "OVERLAY", obj)
  t:SetJustifyH(justify or "LEFT")
  t:SetWordWrap(false)
  return t
end

local function recipeIcon(r)
  local tex = r.icon or (r.item and NW.ItemIcon(r.item)) or (r.spell and NW.SpellIcon(r.spell))
  return tex or "Interface\\Icons\\Trade_Engraving"
end

-- The overview page (no profession open): the tabs work there too, on a profession you pick
local onBook, bookHidden = false, false
local function tradeKey()
  if onBook then return nil end
  local T = C_TradeSkillUI
  -- someone else's profession (a link, the guild, an NPC): the game's page only
  if T then
    for _, fn in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
      if T[fn] then
        local ok, v = pcall(T[fn])
        if ok and v then return nil end
      end
    end
  end
  -- what the window shows now; the last scan only when the game doesn't say
  local key = (NW.OpenTradeKey and NW.OpenTradeKey()) or NW.currentTradeKey
  local p = key and NW.PROF_BY_KEY[key]
  if p and ((p.kind == "craft" and NW.RECIPES[key]) or key == "fishing") then return key, p end
end

-- The profession the Nodewalker pages show: the open one, or one picked to browse
-- (a profession you haven't learned: its plan from 1, its recipes, what they earn)
local browse
local function pageKey()
  local open, p = tradeKey()
  if browse and browse ~= open and NW.PROF_BY_KEY[browse] then return browse, NW.PROF_BY_KEY[browse], true end
  if not open and onBook then
    -- the overview: the last one looked at, else your first profession
    local k = NW.db and NW.db.settings.profSelected
    if not (k and NW.PROF_BY_KEY[k]) then
      k = nil
      for _, q in ipairs(NW.PROFS) do if q.kind == "craft" and NW.ProfSkill(q.key) then k = q.key break end end
      if not k then for _, q in ipairs(NW.PROFS) do if NW.ProfSkill(q.key) then k = q.key break end end end
      k = k or "alchemy"
    end
    return k, NW.PROF_BY_KEY[k], true
  end
  return open, p, false
end
local function MSx() return NW.ProfMS end -- the old page's helpers (Professions/UI.lua)

local function money(c) return NW.Money(c, "mid") end
-- An unknown price is not a free purchase. Keep numeric totals for sorting.
local function shoppingQuote(value, missing, estimated, compact)
  if missing and value == 0 then return HEX.red .. "?|r" end
  return (estimated and "~" or "") .. NW.Money(value, compact and "mid" or nil)
    .. (missing and (" " .. HEX.red .. "+?|r") or "")
end
local function signed(c)
  if c >= 0 then return HEX.green .. "+|r" .. money(c) end
  return HEX.red .. "-|r" .. money(-c)
end

-- the target you set, unless you're already past it
local function target(key, rank)
  local t = NW.db and st().planTarget
  t = t and t[key] or 300
  if rank and rank >= t then t = 300 end
  return t
end

local function rankOf(skill)
  for _, rk in ipairs(NW.RANKS) do if skill < rk.cap then return rk end end
  return NW.RANKS[#NW.RANKS]
end

local function matches(r)
  if search == "" then return true end
  local q = search
  if r.name and r.name:lower():find(q, 1, true) then return true end
  for _, re in ipairs(r.reagents or {}) do
    local n = NW.ItemName(re[1])
    if n and n:lower():find(q, 1, true) then return true end
  end
  return false
end

------------------------------------------------------------------------
-- Rows for each view. A row: { header = text, id, right } or
-- { id, range, label, color, right, ... } with whatever the details need.
------------------------------------------------------------------------
local build = {}

------------------------------------------------------------------------
-- Fishing: the fishing guide's own lists and details (Professions/Fishing.lua),
-- drawn in this window. Its builders run with their two drawing calls caught.
------------------------------------------------------------------------
local fishRefresh
local function fishDrive(t)
  local F = NW.FISHING
  local out = {}
  if not (F and F.W) then return out, "Not loaded" end
  -- its own buttons (delete a session, pick a lure) redraw it: redraw here too
  if not F.nativeHooked then
    F.nativeHooked = true
    local old = F.Redraw
    F.Redraw = function(...)
      old(...)
      if fishRefresh then fishRefresh() end
    end
  end
  local cap
  local oDraw, oDetail = F.drawRows, F.detail
  F.drawRows = function() end
  F.detail = function(head, icon, title, sub, rows, b1, b2)
    cap = { head = head, icon = icon, title = title, sub = sub, rows = rows or {}, b1 = b1, b2 = b2 }
  end
  F.W.empty:SetText("")
  local ok, err = pcall(function()
    if t == "leveling" then
      F.items = F.leveling()
      local found
      for _, it in ipairs(F.items) do if F.sel and it.selKey == F.sel then found = it end end
      if not found then
        local bi = F.bracketFor(F.skill() or 0)
        F.sel = "zone" .. bi .. ":" .. (F.BRACKETS[bi].best or F.sortZones(F.BRACKETS[bi].zones)[1])
        for _, it in ipairs(F.items) do if it.selKey == F.sel then found = it end end
      end
      if found and found.zone then F.zoneDetail(found.zone, found.bi, found.later)
      elseif F.sel and F.sel:match("^rank(%d)") then F.rankDetail(F.RANKS[tonumber(F.sel:match("^rank(%d)"))])
      else F.detail("Location", nil, "", "", {}) end
    elseif t == "finder" then
      F.items = F.finderItems()
      local selected = F.items[1]
      for _, it in ipairs(F.items) do
        if it.selKey == F.sel then selected = it; break end
      end
      F.sel = selected and selected.selKey
      local id = selected and selected.fish
      if #F.items == 0 then F.W.empty:SetText("No fish match.") end
      if id and F.FISH[id] then F.fishDetail(id) else F.detail("Fish", nil, "", "", {}) end
    elseif t == "journal" then
      -- (a selection from another tab isn't one of the journal's)
      if F.sel and not F.sel:match("^j") then F.sel = nil end
      F.journal()
    else
      local rank, cook = NW.ProfSkill("fishing"), NW.ProfSkill("cooking")
      local fishTo, cookTo = F.targets()
      local plan = F.Build()
      F.plan = plan
      F.items = F.combinedItems(plan)
      if #plan.phases == 0 then
        F.W.empty:SetText(((rank or 0) >= fishTo and (cook or 0) >= cookTo) and "Both targets reached." or "Nothing to plan.")
      end
      local found
      for _, it in ipairs(F.items) do if F.sel and it.selKey == F.sel then found = it end end
      if not found then
        for _, it in ipairs(F.items) do
          if it.action and it.action == plan.next then F.sel = it.selKey; found = it break end
        end
      end
      if found and found.action then
        F.actionDetail(found.action, plan)
      else
        local rows = {}
        F.planSummary(plan, rows)
        F.detail("Plan", nil, "", "", rows)
      end
      out.sum = ("|cffffd100To pay:|r  %s%s\n|cffffd100Catch worth:|r  %s"):format(NW.Money(plan.pay), plan.unknownPrice and "  " .. HEX.red .. "+?|r" or "",
        plan.value > 0 and ("~" .. NW.Money(plan.value)) or "-")
    end
  end)
  F.drawRows, F.detail = oDraw, oDetail
  if not ok then return out, "Couldn't build this page.\n" .. HEX.dim .. tostring(err) .. "|r" end
  if t == "journal" then out.sum = F.W.jsum:GetText() end

  for i, it in ipairs(F.items or {}) do
    if it.colhead then
      -- (column captions: the list here has none)
    elseif it.head then
      out[#out + 1] = { header = it.text, id = "fh:" .. tostring(it.foldKey or i), isFolded = it.folded and true or false,
        onFold = function() F.cfg().folds[it.foldKey] = not it.folded; N.Refresh() end }
    else
      local icon = it.icon and ("|T%s:16:16:0:0:64:64:5:59:5:59|t"):format(tostring(it.icon)) or (it.mark or "")
      out[#out + 1] = { id = it.selKey or ("fx:" .. i), range = icon,
        label = ((it.child or it.sub) and "    " or "") .. (it.text or ""), color = it.dim and S.dim or S.text,
        right = it.right or "", tip = it.tip, narrow = true,
        onPick = function() F.sel = it.selKey; F.confirmDelete = nil; N.Refresh() end }
    end
  end
  out.fdetail = cap
  sel[view] = F.sel
  local empty = F.W.empty:GetText()
  return out, (#out == 0 and empty ~= "") and empty or nil
end

-- What a draft plan still waits for, said instead of a plan that would change
local WAITING = {
  recipes = "Waiting for your recipes.\n\nOpen the profession once.",
  prices = "Waiting for auction prices.\n\nScan the auction house.",
}
-- The plan's state at the top of the list (the Shopping list entry): blocked steps, else Locked or Draft
local function planTag(plan, state)
  if (plan.blocked or 0) > 0 then return { ("%d blocked"):format(plan.blocked), S.red } end
  if state == "locked" then return { "Locked", S.text } end
  if state == "draft" then return { "Draft", S.dim } end
end

function build.leveling(key, rank)
  local out = {}
  rank = rank or 1 -- not learned: the plan from the start
  local to = target(key, rank)
  if rank >= to then return out, ("Skill %d. Nothing left to level."):format(rank) end
  local plan = NW.BuildPlan(key, rank, to)
  out.plan, out.to = plan, to
  local state, info = "none", {}
  if NW.KitState then state, info = NW.KitState(key) end
  out.state, out.info = state, info or {}
  if state ~= "locked" and out.info.waiting then
    -- (open now: its recipes are being read)
    if out.info.waiting == "recipes" and tradeKey() == key then return out, "Reading your recipes..." end
    return out, WAITING[out.info.waiting]
  end
  -- a tool the plan reaches that isn't in your bags or bank: its own row before that step
  local toolAt = {}
  if NW.PlanTools then
    for _, t in ipairs(NW.PlanTools(key, plan)) do
      if not t.have then toolAt[t.step] = toolAt[t.step] or {}; table.insert(toolAt[t.step], t) end
    end
  end
  -- make-first rows, Keep and every total come from the planner's one walk over the plan
  local prep = NW.PlanPrep and NW.PlanPrep(key, plan) or {}
  local costs = NW.PlanCosts and NW.PlanCosts(key, plan)
  local lockedName = {}
  -- "make first" rows you've skipped (Options: Skip), per character
  NW.charDB.prepSkip = NW.charDB.prepSkip or {}
  local hidden = NW.charDB.prepSkip
  N.saveForAlts(key, rank, to, plan)
  out[#out + 1] = { id = "shop", shop = true, range = "|TInterface\\Icons\\INV_Misc_Bag_08:16:16:0:0:64:64:5:59:5:59|t",
    label = "Shopping list", color = S.recipe, right = costs and shoppingQuote(costs.total,
      costs.unpricedMaterials + costs.unpricedRecipes > 0, costs.estimatedMaterials > 0, true) or money(plan.spend or plan.total), gap = 6,
    tag = planTag(plan, state) }
  local cur
  for n, stp in ipairs(plan.steps) do
    local rk = rankOf(stp.from)
    if rk ~= cur then
      cur = rk
      out[#out + 1] = { header = rk.name, id = "h:" .. rk.name }
    end
    if not folded(rk.name) then
      if stp.rankUp then
        out[#out + 1] = { id = "t:" .. stp.rankUp.name, train = true, step = stp, range = tostring(stp.from),
          label = ("Train %s"):format(stp.rankUp.name), color = S.recipe }
      end
      -- parts of your own profession the step uses and the plan makes rather than buys (first: a
      -- tool may be made from them, as the planner counts it: Runed Copper Rod from Mote of Magic)
      for pn, e in ipairs(prep[stp] or {}) do
       local pid = (stp.recipe and stp.recipe.name or "") .. ">" .. e.recipe.name
       if not (hidden[key] and hidden[key][pid]) then
        local pc = NW.CanCraft(key, e.recipe) or 0
        out[#out + 1] = { id = "prep:" .. n .. ":" .. e.recipe.name, prep = e, prepId = pid, step = stp, range = "",
          label = e.recipe.name, can = pc > 0 and pc or nil, skill = difficulty(e.recipe, math.max(rank, stp.from)),
          color = NW.CanCraft(key, e.recipe) and S.recipe or S.disabled,
          right = ("x%d"):format(e.crafts) }
       end
      end
      for _, t in ipairs(toolAt[stp] or {}) do
        local tn = NW.ItemName(t.item) or (t.recipe and t.recipe.name) or "tool"
        -- (marked by the tool's own icon, not a colour)
        local ti = NW.ItemIcon(t.item)
        out[#out + 1] = { id = "tool:" .. t.item, tool = t, toolName = tn,
          range = ti and ("|T%s:16:16:0:0:64:64:5:59:5:59|t"):format(tostring(ti)) or tostring(stp.from),
          label = (t.recipe and "Make " or "Get ") .. tn, color = S.recipe }
      end
      local r = stp.recipe
      -- as the game's recipe list: [how many your bags can make] after the name;
      -- a recipe you don't have yet is grey
      local can = r and NW.CanCraft(key, r) or 0
      local locked = r and (stp.needsRecipe or stp.fee)
      -- (the plan marks only the first step of a recipe you don't have: its later steps are grey too)
      if locked then lockedName[r.name] = true elseif r and lockedName[r.name] then locked = true end
      local e = { id = "s:" .. n .. ":" .. (r and r.name or "-"), step = stp,
        range = ("%d-%d"):format(stp.shownFrom or stp.from, stp.to),
        label = r and r.name or "No recipe", can = can > 0 and can or nil, keep = stp.keep,
        skill = r and difficulty(r, math.max(rank, stp.from)) or nil,
        color = (not r or locked) and S.disabled or S.recipe,
        right = r and ("x%d"):format(stp.crafts or 0) or "" }
      if r and stp.blocked then
        -- a locked step that can't be done: why, in red, in place of its count (cut to "Blocked"
        -- where the reason would leave the name no room; the whole reason is in the tooltip)
        local why = tostring(stp.blocked)
        e.right, e.rightShort, e.keep, e.can = HEX.red .. why .. "|r", HEX.red .. "Blocked|r", nil, nil
        e.tip = function(tt) tt:SetText(r.name, 1, 1, 1) tt:AddLine(why, S.red[1], S.red[2], S.red[3], true) end
      end
      out[#out + 1] = e
    end
  end
  return out
end

-- Save for alts: this character's shopping list, kept for the Characters tab
function N.saveForAlts(key, rank, to, plan)
  local M = MSx()
  if not (M and M.snapshotShop and NW.AltTracked and NW.ProfSkill(key) and NW.AltTracked(M.charKey(), key)) then return end
  local list = NW.ShoppingList(key, plan)
  local seen, n = {}, 0
  for _, stp in ipairs(plan.steps) do
    local r = stp.needsRecipe and stp.recipe
    if r and not seen[r.name] then
      seen[r.name] = true
      n = n + 1
      local id = r.recipeItem
      table.insert(list, n, { recipe = r, id = id, term = (id and NW.ItemName(id)) or r.name,
        have = id and math.min(1, NW.ItemCount(id) or 0) or 0 })
    end
  end
  pcall(M.snapshotShop, key, rank, to, plan.spend or plan.total, list, plan)
end

-- What a recipe makes, in its quality's colour (white, green, blue, purple); an enchant is white
local function itemQuality(id)
  return id and ((C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)) or (GetItemInfo and select(3, GetItemInfo(id)))) or nil
end
local function qualityColor(r, none)
  local q = itemQuality(r and r.item)
  local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c then return { c.r, c.g, c.b } end
  return none or S.text
end

-- Missing: grouped by where the recipe comes from
local GROUPS = {
  { "now", "Learn now" }, { "later", "Trainer" }, { "vendor", "Vendor" }, { "merchant", "Merchant's Favor" },
  { "drop", "World drop" }, { "quest", "Quest" }, { "other", "Other" }, { "unknown", "Unknown source" },
  { "known", "Known" },
}
local GROUP_OF = { dim = "later" } -- the two trainer kinds share one heading
-- Missing's Filter > Sources: one check box each (the recipe list's Sources submenu); by default
-- every source but an unknown one. Saved as st().missingShow = { [source] = bool } once changed.
local MISSING_FILTER = {
  { "trainer", "Trainer" }, { "vendor", "Vendor" }, { "merchant", "Merchant's Favor" },
  { "drop", "World drop" }, { "quest", "Quest" }, { "other", "Other" }, { "unknown", UNKNOWN or "Unknown source" },
}
local SOURCE_OF = { now = "trainer", later = "trainer", dim = "trainer" } -- (the rest are their own)
local function sourceShown(kind)
  local s = st()
  -- (an older single choice, "vendor" or the like: that one source)
  if type(s.missingSource) == "string" then
    if s.missingSource ~= "all" then
      s.missingShow = {}
      for _, o in ipairs(MISSING_FILTER) do s.missingShow[o[1]] = o[1] == s.missingSource end
    end
    s.missingSource = nil
  end
  local src = SOURCE_OF[kind] or kind
  if s.missingShow then return s.missingShow[src] and true or false end
  return src ~= "unknown"
end
local function sourcesDefault()
  local t = st().missingShow
  if not t then return true end
  for _, o in ipairs(MISSING_FILTER) do if (t[o[1]] and true or false) ~= (o[1] ~= "unknown") then return false end end
  return true
end

local function altRecipeTip(tt, key, name)
  local names = {}
  for who, char in pairs(NW.db.chars or {}) do
    local known = char.known and char.known[key]
    local scanAt = char.recipeScanAt and char.recipeScanAt[key]
    if char ~= NW.charDB and known and known[name] and type(who) == "string" then
      names[#names + 1] = { who = who, at = scanAt }
    end
  end
  tt:SetText(name)
  if #names == 0 then return end
  table.sort(names, function(a, b) return a.who < b.who end)
  tt:AddLine("Known by alts when last recorded", 1, 0.82, 0)
  for _, entry in ipairs(names) do
    local when = type(entry.at) == "number" and date("%d %b %Y", entry.at) or "scan date unknown"
    tt:AddDoubleLine(entry.who, when, 1, 1, 1, 0.75, 0.75, 0.75)
  end
end

function build.missing(key, rank)
  local out = {}
  if not (NW.MissingList and NW.RecipeSource) then return out, "Not loaded" end
  local by, total, known, available = {}, 0, 0, 0
  for _, r in ipairs(NW.MissingList(key, true)) do
    available = available + 1
    if r.knownNow then known = known + 1 end
    if r.knownNow then
      -- a search finds the ones you know too
      if search ~= "" and matches(r) then
        by.known = by.known or {}
        table.insert(by.known, { r = r, source = "Known" })
        total = total + 1
      end
    elseif matches(r) then
      local text, kind = NW.RecipeSource(key, r, rank)
      kind = kind or "other"
      if sourceShown(kind) then
        local g = GROUP_OF[kind] or kind
        by[g] = by[g] or {}
        table.insert(by[g], { r = r, source = text })
        total = total + 1
      end
    end
  end
  for _, g in ipairs(GROUPS) do
    local list = by[g[1]]
    if list and #list > 0 then
      out[#out + 1] = { header = g[2], id = "h:" .. g[2], right = tostring(#list) }
      if not folded(g[2]) then
        for _, e in ipairs(list) do
          local r = e.r
          local req = r.orange or r.yellow
          -- the name in the item's quality; a skill you don't have yet is red
          local low = rank and req and rank < req
          local need = req and req > 0 and tostring(req) or "?"
          out[#out + 1] = { id = "m:" .. r.name, recipe = r, source = e.source, range = low and (HEX.red .. "%s|r"):format(need) or need,
            label = r.name, color = qualityColor(r), right = "", skill = rank and not low and difficulty(r, rank) or nil,
            tip = function(tt) altRecipeTip(tt, key, r.name) end }
        end
      end
    end
  end
  if available > 0 and rank then
    local scanned = NW.charDB.recipeScanAt and NW.charDB.recipeScanAt[key]
    out.completion = scanned and ("%d / %d recipes known"):format(known, available) or "Open Recipes to check completion."
  end
  local empty
  if total == 0 then
    if search ~= "" then empty = "No recipe matches your search."
    elseif known == available and available > 0 then empty = "All listed recipes known."
    else empty = "No missing recipes match your filters." end
  end
  return out, empty
end

-- Profit: what each craft earns at today's prices
local SORTS = { { "profit", "Profit each" }, { "roi", "Return" }, { "total", "Total from bags" }, { "cheap", "Cheapest" } }
local MINS = { { 0, "Any" }, { 1000, NW.Money(1000, true) }, { 5000, NW.Money(5000, true) }, { 10000, NW.Money(10000, true) }, { 50000, NW.Money(50000, true) } }

function build.profit(key)
  local out = {}
  local s = st()
  local known = NW.charDB.known[key] or {}
  local scan = NW.charDB.recipeScan and NW.charDB.recipeScan[key]
  local all = not NW.ProfSkill(key) -- not learned: what every recipe would earn
  local seen, list = {}, {}
  for _, src in ipairs({ NW.RECIPES[key] or {}, NW.CATALOG[key] or {} }) do
    for _, r in ipairs(src) do
      if r.item and not seen[r.name] then
        seen[r.name] = true
        local e = scan and scan[r.name]
        if (all or known[r.name] or (e and e.learned)) and matches(r) then
          local count = NW.CanCraft(key, r) or 0
          local cd = NW.RecipeOnCooldown and NW.RecipeOnCooldown(r)
          if cd then count = math.min(count, 1) end
          if not s.profitHaveMats or count > 0 then
            local profit, cost, sale, unknown, de = NW.RecipeProfit(r)
            cost = cost or 0
            local x = { r = r, profit = profit, cost = cost, sale = sale, unknown = unknown, de = de, cd = cd, count = count,
              roi = profit and not unknown and cost > 0 and math.floor(profit / cost * 100 + 0.5) or nil, age = sale and not de and NW.PriceAge and NW.PriceAge(r.item) or nil }
            x.total = profit and profit * count or 0
            local keep = true
            if s.profitComplete and (not profit or unknown) then keep = false end
            if s.profitMinRoi and not (x.roi and x.roi >= 10) then keep = false end
            if s.profitFresh and (not x.age or x.age >= 3) then keep = false end
            local floor = s.profitMin or 1000
            if search == "" and floor > 0 and not (profit and not unknown and profit >= floor) then keep = false end
            if keep then list[#list + 1] = x end
          end
        end
      end
    end
  end
  local by = s.profitSort or "profit"
  local field = ({ roi = "roi", total = "total" })[by]
  table.sort(list, function(a, b)
    if (a.profit ~= nil) ~= (b.profit ~= nil) then return a.profit ~= nil end
    if (a.unknown and true or false) ~= (b.unknown and true or false) then return not a.unknown end
    if by == "cheap" and a.cost ~= b.cost then return a.cost < b.cost end
    if field then
      local x, y = a[field] or -math.huge, b[field] or -math.huge
      if x ~= y then return x > y end
    end
    if a.profit and a.profit ~= b.profit then return a.profit > b.profit end
    return a.r.name < b.r.name
  end)
  for _, x in ipairs(list) do
    out[#out + 1] = { id = "p:" .. x.r.name, profit = x, range = "", narrow = true,
      label = x.r.name, can = x.count > 0 and x.count or nil, color = S.recipe,
      right = x.profit and ((x.unknown and "~" or "") .. signed(x.profit)) or HEX.dim .. "?|r" }
  end
  local empty
  if #out == 0 then
    empty = search ~= "" and "No recipe matches your search." or s.profitHaveMats and "Nothing your bags can make"
      or "Nothing earns that much"
  end
  return out, empty
end

-- Cooldowns: every character's, grouped by character (you first), ready first
local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  return c and { c.r, c.g, c.b } or S.gold
end

function build.cooldowns()
  local out = {}
  local CD = NW.ProfCD
  if not CD then return out, "Not loaded" end
  local me = CD.CharKey()
  local by, order = {}, {}
  for _, row in ipairs(CD.Rows()) do
    if not by[row.ck] then by[row.ck] = {}; order[#order + 1] = row end
    table.insert(by[row.ck], row)
  end
  table.sort(order, function(a, b)
    if (a.ck == me) ~= (b.ck == me) then return a.ck == me end
    return a.who < b.who
  end)
  for _, first in ipairs(order) do
    local list = by[first.ck]
    local ready = 0
    for _, r in ipairs(list) do if r.left == 0 then ready = ready + 1 end end
    out[#out + 1] = { header = first.who, id = "h:" .. first.ck, right = ready > 0 and (HEX.green .. "%d|r"):format(ready) or "" }
    if not folded(first.who) then
      for _, r in ipairs(list) do
        local icon = r.icon or (NW.PROF_BY_KEY[r.key] and NW.PROF_BY_KEY[r.key].icon)
        out[#out + 1] = { id = "c:" .. r.ck .. ":" .. r.name, cd = r, mine = r.ck == me,
          range = icon and ("|T%s:16:16:0:0:64:64:5:59:5:59|t"):format(icon) or "",
          label = r.name, color = S.text,
          right = r.left == 0 and HEX.green .. "Ready|r" or CD.Text(r.left) }
      end
    end
  end
  return out, #out == 0 and "No cooldowns yet. Open each profession once on every character." or nil
end

------------------------------------------------------------------------
-- Right side
------------------------------------------------------------------------
local function setDetailShown(on)
  for _, k in ipairs({ "icon", "name", "sub", "cd", "reagentsLabel", "rscroll", "stats", "note", "create", "map", "search", "alt" }) do
    if W[k] then W[k]:SetShown(on) end
  end
end

-- Manually reviewed leads only. See tools/forever_reagent_notes.md for provenance.
-- Never use these notes for route pins, yield calculations or prices.
local reagentTips = {
  [249427] = "Skinning: try Deviate Guardians in Wailing Caverns.",
  [249428] = "Skinning: try Crystal Spine Basilisks in Stranglethorn Vale.",
  [248825] = "Skinning: try Hyjal Bears in Mount Hyjal.",
  [274030] = "Disenchant gear from Hyjal Summit or the Barrow Deeps.",
  [14344] = "Disenchant rare gear. Check the gear's disenchant preview first.",
}

local function getItemRow(i)
  local r = W.reagents[i]
  if r then return r end
  r = CreateFrame("Button", nil, W.rchild)
  r:SetHeight(34)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * 38)
  r:SetPoint("RIGHT")
  r.tex = r:CreateTexture(nil, "ARTWORK")
  r.tex:SetSize(32, 32)
  r.tex:SetPoint("LEFT", 2, 0)
  -- the reagent slot's art behind and around the icon (ProfessionsButtonTemplate)
  local slotBg = r:CreateTexture(nil, "BACKGROUND")
  r.slotBg = slotBg
  slotBg:SetPoint("TOPLEFT", r.tex, -2, 2)
  slotBg:SetPoint("BOTTOMRIGHT", r.tex, 2, -2)
  if not UI.SetAtlas(slotBg, "Professions-Slot-bg") then slotBg:Hide() end
  local slotFrame = r:CreateTexture(nil, "OVERLAY")
  r.slotFrame = slotFrame
  slotFrame:SetPoint("TOPLEFT", r.tex, -2, 2)
  slotFrame:SetPoint("BOTTOMRIGHT", r.tex, 2, -2)
  if not UI.SetAtlas(slotFrame, "Professions-Slot-Frame") then slotFrame:Hide() end
  r.price = fs(r, "GameFontHighlight", "RIGHT")
  r.price:SetPoint("RIGHT", -4, 0)
  r.text = fs(r, font("GameFontHighlight_NoShadow", "GameFontHighlight"))
  r.text:SetPoint("LEFT", r.tex, "RIGHT", 10, 0)
  r.text:SetPoint("RIGHT", r.price, "LEFT", -8, 0)
  r:SetScript("OnEnter", function(self)
    if not (self.id and GameTooltip.SetItemByID) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(self.id)
    local tip = reagentTips[self.id]
    if tip then
      GameTooltip:AddLine("Forever tip", 1, 0.82, 0)
      GameTooltip:AddLine(tip, 1, 1, 1, true)
    end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", GameTooltip_Hide)
  r:SetScript("OnClick", function(self)
    local link = self.id and select(2, NW.ItemInfo(self.id))
    if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
  end)
  W.reagents[i] = r
  return r
end

-- items = { { id, have, need, cost }, ... }; what's short goes to W.short for Search AH
-- an item name not loaded yet: ask once, redraw once it arrives (never ask twice,
-- so an item the game can't load doesn't keep the page redrawing)
local asked, reagentNames = {}, {}
local retrieving = RETRIEVING_ITEM_INFO or "Retrieving item information"
local function wantItem(id)
  -- asked once; again after a while if it still hasn't come (a busy server drops requests)
  local now = GetTime and GetTime() or 0
  if asked[id] and now - asked[id] < 15 then return end
  asked[id] = now
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  if Item and Item.CreateFromItemID then
    local it = Item:CreateFromItemID(id)
    if it and it.ContinueOnItemLoad and not (it.IsItemEmpty and it:IsItemEmpty()) then
      it:ContinueOnItemLoad(function() if N.Later then N.Later() end end)
    end
  end
end

local function fillItems(items)
  W.short = {}
  W.needsReagents = false
  for i, it in ipairs(items) do
    local r = getItemRow(i)
    local id, have, need = it[1], it[2], it[3]
    r.id = id
    -- a group's header ("Auction house", "Vendor"): its name alone, low in the row, no slot
    local head = it.header ~= nil
    r.tex:SetShown(not head)
    if r.slotBg.SetAlpha then r.slotBg:SetAlpha(head and 0 or 1); r.slotFrame:SetAlpha(head and 0 or 1) end
    if head and not r.head then
      r.head = fs(r, "GameFontNormal")
      r.head:SetPoint("BOTTOMLEFT", 2, 4)
    end
    if r.head then r.head:SetText(head and it.header or ""); r.head:SetShown(head) end
    r.header = head and it.header or nil
    if head then
      r.text:SetText("")
      r.price:SetText("")
    elseif it.text then
      -- a plain line (a fish, a trainer): its own text, icon and right side
      r.tex:SetTexture(it.icon or (id and NW.ItemIcon(id)) or "Interface\\Icons\\INV_Misc_QuestionMark")
      r.text:SetText(it.text)
      r.price:SetText(it.right or "")
      -- (one to buy on the auction house: a recipe on the shopping list)
      if it.buy then W.short[#W.short + 1] = { it.buy, 1 } end
    else
      r.tex:SetTexture(NW.ItemIcon(id) or "Interface\\Icons\\INV_Misc_QuestionMark")
      local name = reagentNames[id]
      if not name then
        local loaded = NW.ItemName(id)
        if loaded and loaded ~= "" and loaded ~= retrieving then
          reagentNames[id], name = loaded, loaded
        else
          wantItem(id)
        end
      end
      local material = not name and NW.Mat and NW.Mat.Get(id)
      local known = material and material.name
      if known == "" or known == retrieving then known = nil end
      local label = name or known or (material and material.static) or ("Item #%d"):format(id)
      -- "have/need Name", as the reagent slot writes it (ReagentSlot.lua: TRADESKILL_REAGENT_COUNT)
      local ok, count = pcall(string.format, TRADESKILL_REAGENT_COUNT or "%d/%d", have, need)
      if not ok then count = ("%d/%d"):format(have, need) end
      if have < need then count = HEX.red .. count .. "|r" end
      r.text:SetText(count .. " " .. label)
      local buy = it.remaining or math.max(0, need - have)
      if buy > 0 then W.needsReagents = true end
      -- what you'd pay for the part you're short; in grey, what the ones you have are worth
      local amount = ""
      if buy > 0 and it.shopping then
        amount = shoppingQuote(it[4] or 0, not it[4], it.estimated)
      elseif buy > 0 and it[4] then
        amount = NW.Money(it[4])
      elseif buy == 0 and it[5] then
        amount = HEX.dim .. NW.Money(it[5]) .. "|r"
      end
      r.price:SetText(amount)
      -- (what a vendor sells isn't searched for on the auction house)
      if buy > 0 and name and not NW.IsVendor(id) then W.short[#W.short + 1] = { name, buy } end
    end
    r:Show()
  end
  for i = #items + 1, #W.reagents do W.reagents[i]:Hide() end
  W.rchild:SetHeight(math.max(1, #items * 38))
  -- another entry: its materials from the top (a redraw of the same one keeps your place)
  local shown = view .. ":" .. tostring(sel[view])
  if W.shownDetail ~= shown then W.shownDetail = shown; W.rscroll:SetVerticalScroll(0) end
  W.reagentsLabel:SetShown(#items > 0)
  W.search:SetShown(#items > 0)
  W.search:SetEnabled(#W.short > 0)
end

local function reagentItems(r, times)
  local items = {}
  for _, re in ipairs(r.reagents or {}) do
    local id, need = re[1], re[2] * (times or 1)
    local have = NW.ItemCount(id)
    local price, src = NW.MaterialPrice(id)
    items[#items + 1] = { id, have, need, price and price * math.max(0, need - have),
      price and price * need, shopping = true, estimated = src == "est" }
  end
  return items
end

local function profTexture()
  local T = C_TradeSkillUI
  local info = T and T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
  return info and info.professionID and T.GetTradeSkillTexture and T.GetTradeSkillTexture(info.professionID)
end

-- a cooldown that isn't over: its own red line under the sub line (the recipe page's Cooldown)
local function setCooldown(text)
  W.cd:SetText(text or "")
  W.cd:SetShown(text ~= nil)
  W.note:ClearAllPoints()
  W.note:SetPoint("TOPLEFT", text and W.cd or W.sub, "BOTTOMLEFT", 0, -4)
  W.note:SetPoint("RIGHT", W.det, "RIGHT", -24, 0)
end

-- The reagents' block starts 24 under the icon, or under the title, sub line, cooldown and note
-- when they reach lower (a two-line title, a trainer's name and place, a long note)
local function placeBlock()
  local ih = W.icon:GetHeight() or 53
  local function h(t) return (t:IsShown() and (t:GetText() or "") ~= "") and (t:GetStringHeight() or 0) or 0 end
  -- (down from the icon's top: the title's middle is 17 over the icon's)
  local nh = h(W.name)
  local y = ih / 2 - 17 + nh / 2
  local sh = h(W.sub)
  y = y + 3 + sh
  if W.cd:IsShown() then y = y + 4 + h(W.cd) end
  local note = h(W.note)
  if note > 0 then y = y + 4 + note end
  local below = math.max(24, math.ceil(y - ih + 10))
  W.reagentsLabel:ClearAllPoints()
  W.reagentsLabel:SetPoint("TOPLEFT", W.icon, "BOTTOMLEFT", 0, -below)
end

-- The title as the recipe page's: the item it makes in that item's quality colour,
-- gold where there's no item (SchematicForm.lua UpdateOutputItem); fitted to 225, wrapping.
-- yield: the output count on the icon, as the game's output button shows it.
local function setHead(icon, name, _, sub, item, spell, yield)
  W.icon.tex:SetTexture(icon)
  W.icon.item, W.icon.spell = item, spell
  local q = itemQuality(item)
  if item and not q then wantItem(item) end
  local qc = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  local c = qc and { qc.r, qc.g, qc.b } or S.gold
  W.name:SetTextColor(c[1], c[2], c[3])
  W.name:SetHeight(200)
  W.name:SetText(name)
  W.name:SetHeight(math.max(1, W.name:GetStringHeight() or 0))
  if W.icon.game then
    if SetItemButtonQuality then pcall(SetItemButtonQuality, W.icon, q, item) end
    if W.icon.Count then
      W.icon.Count:SetText((yield or 1) > 1 and tostring(yield) or "")
      if W.icon.CountShadow then W.icon.CountShadow:SetShown((yield or 1) > 1) end
    end
  end
  W.sub:SetText(sub or "")
  setCooldown(nil)
end

-- Create [n]: as many as your bags allow (up to what the step needs); disabled, its tooltip
-- says why in red, as the recipe page's FailValidationTooltips (Crafting.lua:627-645)
local function setCreate(key, r, n, reason)
  if key ~= tradeKey() then W.create:Hide() return end
  W.create:Show()
  local ok, text = pcall(string.format, PROFESSIONS_CREATE_ALL_FORMAT or "%s [%d]", CREATE_PROFESSION or "Create", n)
  W.create:SetText(ok and text or ("%s [%d]"):format(CREATE_PROFESSION or "Create", n))
  W.create:SetEnabled(n > 0)
  W.create.reason = n <= 0 and (reason or PROFESSIONS_INSUFFICIENT_REAGENTS or "Missing reagents") or nil
  W.create.go = function()
    local ok, msg = NW.Craft(key, r, n)
    if not ok and msg and UIErrorsFrame then UIErrorsFrame:AddMessage(msg, 1, 0.1, 0.1) end
  end
end

local REAGENTS = PROFESSIONS_REAGENT_CONTAINER_LABEL or "Reagents"
local TITLE_W = 225 -- (Camelot's GetOutputItemMaxWidth)
local detail = {}

-- The guide's detail rows, in the materials area: lines, label/value pairs, items,
-- icon rows, bars, the catch map, and its buttons at the bottom.
local function hideGuide()
  for _, g in ipairs(W.grows or {}) do g:Hide() end
  local F = NW.FISHING
  if F and F.W and F.W.map:GetParent() == W.rchild then F.W.map:Hide() end
end

local function getGuideRow(i)
  W.grows = W.grows or {}
  local g = W.grows[i]
  if g then return g end
  g = CreateFrame("Button", nil, W.rchild)
  g.tex = g:CreateTexture(nil, "ARTWORK")
  g.tex:SetSize(24, 24)
  g.tex:SetPoint("LEFT")
  g.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  g.val = fs(g, "GameFontHighlight", "RIGHT")
  g.text = fs(g, "GameFontHighlight")
  g.bar = g:CreateTexture(nil, "ARTWORK")
  g.bar:SetColorTexture(0.478, 0.627, 0.757, 1)
  g.bar:SetHeight(4)
  g.bar:SetPoint("LEFT")
  g:SetScript("OnEnter", function(self)
    if self.tip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      self.tip(GameTooltip)
      GameTooltip:Show()
    elseif self.id and GameTooltip.SetItemByID then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetItemByID(self.id)
      GameTooltip:Show()
    end
  end)
  g:SetScript("OnLeave", GameTooltip_Hide)
  g:SetScript("OnClick", function(self)
    if self.id and IsModifiedClick and IsModifiedClick() then
      local link = select(2, NW.ItemInfo(self.id))
      if link and HandleModifiedItemClick and HandleModifiedItemClick(link) then return end
    end
    if self.click then self.click() end
  end)
  W.grows[i] = g
  return g
end

local function iconText(e)
  local id, n = e[1], e[2]
  local tex = id and NW.ItemIcon(id)
  if not tex then return "" end
  return ("|T%s:18:18:0:0:64:64:5:59:5:59|t%s"):format(tostring(tex), (type(n) == "number" and n > 1) and ("|cffffffffx%d|r"):format(n) or "")
end

local function guideDetail(d, sum)
  local F = NW.FISHING
  local title = (d.title or "") ~= "" and d.title or (d.head or "")
  setHead(d.icon or "Interface\\Icons\\Trade_Fishing", title, S.text, d.sub)
  fillItems({})
  W.search:Hide()
  W.reagentsLabel:SetText((d.head or "") ~= "" and (d.title or "") ~= "" and d.head or "")
  W.reagentsLabel:Show()
  local width = math.max(200, W.rchild:GetWidth() or 0)
  local y, n = 0, 0
  local buttons = {}
  if d.b1 then buttons[#buttons + 1] = d.b1 end
  if d.b2 then buttons[#buttons + 1] = d.b2 end
  local mapShown = false
  for _, row in ipairs(d.rows) do
    if row == "gap" then
      y = y + 6
    elseif row.button then
      buttons[#buttons + 1] = row.button
      if row.button2 then buttons[#buttons + 1] = row.button2 end
    elseif row.map then
      local m = F.W.map
      m:SetParent(W.rchild)
      m:ClearAllPoints()
      m:SetPoint("TOPLEFT", W.rchild, "TOPLEFT", 0, -y - 2)
      m:Show()
      pcall(F.drawMap, row.map, row.spots or {}, row.w, row.h)
      F.W.mapCap:SetText(row.cap or "")
      F.W.mapHit.fn = row.tip
      F.W.mapHit:SetShown(row.tip ~= nil)
      mapShown = true
      y = y + (row.h or 160) + 10
    else
      n = n + 1
      local g = getGuideRow(n)
      g.tip, g.click, g.id = row.tip, row.click, nil
      g.tex:Hide()
      g.bar:Hide()
      g.val:SetText("")
      g.text:ClearAllPoints()
      g.val:ClearAllPoints()
      g.val:SetPoint("RIGHT", -4, 0)
      g.text:SetPoint("LEFT", 0, 0)
      g.text:SetPoint("RIGHT", g.val, "LEFT", -6, 0)
      g.text:SetWordWrap(false)
      g.text:SetFontObject("GameFontHighlight")
      g.text:SetTextColor(S.text[1], S.text[2], S.text[3])
      if g.btn then g.btn:Hide() end
      local h = 18
      if row.bar then
        g.text:SetText("")
        g.bar:SetWidth(math.max(1, (width - 8) * math.max(0, math.min(1, row.bar))))
        g.bar:Show()
        h = 8
      elseif row.head then
        g.text:SetFontObject("GameFontNormal")
        g.text:SetText(row.head)
        h = 20
      elseif row.stats then
        local parts = {}
        for _, c in ipairs(row.stats) do parts[#parts + 1] = ("|cffffd100%s|r  %s"):format(c[1], c[2]) end
        g.text:SetText(table.concat(parts, "     "))
        h = 22
      elseif row.icons then
        local parts = {}
        for _, e in ipairs(row.icons) do parts[#parts + 1] = iconText(e) end
        g.text:SetWordWrap(true)
        g.text:SetText(((row.label or "") ~= "" and ("|cffffd100" .. row.label .. "|r  ") or "") .. table.concat(parts, " "))
        h = math.max(24, (g.text:GetStringHeight() or 0) + 6)
      elseif row.item then
        local id = row.item[1]
        g.id = id
        g.tex:SetTexture(id and NW.ItemIcon(id) or "Interface\\Icons\\INV_Misc_QuestionMark")
        g.tex:Show()
        g.text:ClearAllPoints()
        g.text:SetPoint("LEFT", g.tex, "RIGHT", 8, 0)
        g.text:SetPoint("RIGHT", g.val, "LEFT", -6, 0)
        local c = row.color or S.text
        g.text:SetTextColor(c[1], c[2], c[3])
        g.text:SetText(row.text or "")
        local info = row.info or ""
        if row.item2 then
          local tex2 = row.item2[1] and NW.ItemIcon(row.item2[1])
          info = (tex2 and ("|T%s:18:18:0:0:64:64:5:59:5:59|t "):format(tostring(tex2)) or "") .. info
        end
        g.val:SetText(info)
        if row.btn then
          if not g.btn then
            g.btn = UI.TryTemplate("Button", nil, g, "UIPanelButtonTemplate") or UI.Button(g, "", 76, nil, 20)
            g.btn:SetSize(76, 20)
            g.btn:SetPoint("RIGHT", -2, 0)
          end
          g.btn:SetText(row.btn[1])
          g.btn:SetScript("OnClick", row.btn[2])
          g.btn:SetEnabled(row.btn[2] ~= nil)
          g.btn:Show()
          g.val:ClearAllPoints()
          g.val:SetPoint("RIGHT", g.btn, "LEFT", -6, 0)
        end
        h = 28
      elseif row[2] ~= nil then
        g.text:SetFontObject("GameFontNormal")
        g.text:SetText(tostring(row[1]))
        g.val:SetText(tostring(row[2]))
      else
        local c = row.color or S.text
        g.text:SetTextColor(c[1], c[2], c[3])
        g.text:SetWordWrap(true)
        g.text:SetText(tostring(row[1] or ""))
        h = math.max(18, (g.text:GetStringHeight() or 0) + 4)
      end
      g:ClearAllPoints()
      g:SetPoint("TOPLEFT", 0, -y)
      g:SetPoint("RIGHT")
      g:SetHeight(h)
      g:EnableMouse(g.tip ~= nil or g.click ~= nil or g.id ~= nil)
      g:Show()
      y = y + h
    end
  end
  for i = n + 1, #(W.grows or {}) do W.grows[i]:Hide() end
  if not mapShown and F.W.map:GetParent() == W.rchild then F.W.map:Hide() end
  W.rchild:SetHeight(math.max(1, y))
  W.stats:SetText(sum or "")
  -- its buttons, where Create sits
  local slots = { W.map, W.alt, W.alt2 }
  for i, b in ipairs(slots) do
    local spec = buttons[i]
    b:SetShown(spec ~= nil)
    if spec then
      b:SetText(spec[1])
      b:SetEnabled(spec[2] ~= nil)
      b.go = spec[2]
    end
  end
end

-- Extension point: another file pins rows on top of a view's list and draws their detail with
-- this page's own pieces. N.extensions[view] = { { rows = fn(key, rank, ctx) -> rows | nil,
-- detail = fn(key, rank, row) -> guide detail (as guideDetail takes it, .sum the totals) } }.
-- ctx = { search, browsing }. Used by Professions/NativeLedger.lua (Enchanting > Profit).
N.extensions = {}
N.ext = { guideDetail = guideDetail, signed = signed, W = W, select = function(id, rebuild) sel[view] = id; if rebuild then N.Refresh() else N.Render() end end }

------------------------------------------------------------------------
-- Gathering (Mining, Herbalism, Skinning): the skill brackets, what to gather
-- in each and where, a route through the zone you pick
------------------------------------------------------------------------
local gzone = {} -- [key .. from] = the zone picked for that bracket
function build.gather(key, rank)
  local out = {}
  local g = NW.GATHER_GUIDE and NW.GATHER_GUIDE[key]
  local M = MSx()
  if not (g and M and M.bracketItems) then return out, "Not loaded" end
  local ri = 2
  for _, b in ipairs(g.brackets) do
    -- a rank to train before the first bracket that goes past the one before it
    while NW.RANKS[ri] and b[2] > NW.RANKS[ri - 1].cap do
      local cap = NW.RANKS[ri - 1].cap
      out[#out + 1] = { id = "t:" .. NW.RANKS[ri].name, train = true, rankUp = NW.RANKS[ri], range = tostring(cap),
        label = ("Train %s"):format(NW.RANKS[ri].name), color = (rank and rank > cap) and S.disabled or S.recipe }
      ri = ri + 1
    end
    local br = { from = b[1], to = b[2], nodes = b[3], zones = b[4], note = b[5], gather = true }
    local names = {}
    for _, it in ipairs(M.bracketItems(key, br)) do names[#names + 1] = NW.ItemName(it.id) end
    local now = rank and rank >= br.from and rank < br.to
    local id = "b:" .. br.from
    if now then out.first = id end
    out[#out + 1] = { id = id, bracket = br, range = ("%d-%d"):format(br.from, br.to),
      label = #names > 0 and table.concat(names, ", ") or (br.note or ""),
      color = (rank and rank >= br.to) and S.disabled or S.recipe, right = now and (HEX.green .. "Now|r") or "" }
  end
  return out
end

local function gatherDetail(key, rank, row)
  local M = MSx()
  local p = NW.PROF_BY_KEY[key]
  if row.train then
    local who, where, mapID, x, y = NW.RankWhere(key, row.rankUp.name)
    return { icon = p.icon, title = ("Train %s"):format(row.rankUp.name), head = "",
      sub = who and (where and (who .. "\n" .. where) or who) or "Any trainer", rows = {},
      b1 = mapID and x and y and { "Show trainer", function() NW.PinMap(mapID, x, y, who) end } or nil }
  end
  local b = row.bracket
  local skill = rank or b.from -- (not learned: as if at the bracket's start)
  local d = { icon = p.icon, title = ("Skill %d-%d"):format(b.from, b.to), head = "",
    sub = rank and ("%s %d"):format(p.name, rank) or (p.name .. "  " .. HEX.dim .. "Not learned|r"), rows = {} }
  local R = d.rows
  local items = M.bracketItems(key, b)
  local best = M.bestResource(key, b, skill)
  local ranked = {}
  if key ~= "skinning" and b.nodes then ranked = M.rankZones(key, b, skill)
  else for _, z in ipairs(b.zones or {}) do ranked[#ranked + 1] = { name = z } end end
  local zk = key .. b.from
  local zsel = ranked[1]
  for _, e in ipairs(ranked) do if e.name == gzone[zk] then zsel = e end end
  local zname = zsel and zsel.name
  local function find(id)
    if key == "skinning" then
      if zname and NW.FindMaterialAt and NW.FindMaterialAt(id, "skin", zname) then return end
      if NW.FindMaterials then NW.FindMaterials("leather", id, "skin") end
    else
      if zname and NW.FindMaterialAt and NW.FindMaterialAt(id, "nodes", zname) then return end
      if NW.FindMaterial then NW.FindMaterial(id, key) end
    end
  end
  R[#R + 1] = { head = key == "skinning" and "Skin" or key == "mining" and "Mine" or "Gather" }
  for _, it in ipairs(items) do
    local stt = M.resourceState(key, it, skill, b)
    local words = stt and M.RES_WORDS[stt]
    if stt == "red" then words = it.req and words:format(it.req) or "too low" end
    local info = {}
    if it.req then info[#info + 1] = tostring(it.req) end
    if words then info[#info + 1] = ("|cff%s%s|r"):format(M.STATE_HEX[stt] or "808080", words) end
    local id = it.id
    R[#R + 1] = { item = { id }, text = NW.ItemName(id) or "", info = table.concat(info, "  "),
      color = (best and best.id == id and stt ~= "red") and S.gold or S.text, click = function() find(id) end }
  end
  if #ranked > 0 then
    R[#R + 1] = "gap"
    R[#R + 1] = { head = "Zones" }
    for i, e in ipairs(ranked) do
      if i > 8 then break end
      local mark = e == zsel and "|TInterface\\Buttons\\UI-CheckBox-Check:14:14|t " or "      "
      R[#R + 1] = { mark .. e.name, e.count and (e.count == 0 and HEX.dim .. "none known|r"
        or ("%d of %d"):format(e.useful or 0, e.count)) or "",
        click = function() gzone[zk] = e.name; N.Render() end,
        tip = e.count and function(tt)
          tt:SetText(e.name, 1, 1, 1)
          tt:AddDoubleLine("Known spots", e.count, 1, 0.82, 0, 1, 1, 1)
          tt:AddDoubleLine(("Skill-ups at %d"):format(skill), e.useful or 0, 1, 0.82, 0, 1, 1, 1)
        end or nil }
    end
  end
  if key == "mining" then
    local bars = {}
    for _, r in ipairs(NW.RECIPES.mining or {}) do
      local learn = r.orange or r.yellow
      if skill >= learn and r.grey > learn and NW.SkillUpChance(r, skill) > 0 then bars[#bars + 1] = r end
    end
    if #bars > 0 then
      R[#R + 1] = "gap"
      R[#R + 1] = { head = "Smelting" }
      for i, r in ipairs(bars) do
        if i > 4 then break end
        local make = math.huge
        for _, re in ipairs(r.reagents) do make = math.min(make, math.floor((NW.ItemCount(re[1]) or 0) / re[2])) end
        -- (the skill-up icon before the count; its colour where the client lacks the icon)
        local d = difficulty(r, skill)
        local mark = d and UI.HasAtlas("Professions-Icon-Skill-" .. d) and ("|A:Professions-Icon-Skill-%s:0:0|a "):format(d) or ""
        R[#R + 1] = { item = { r.item }, text = r.name, color = (mark == "" and SKILL_COLOR[d or ""]) or S.text,
          info = mark .. (make > 0 and make < math.huge and ("[%d]"):format(make * (r.yield or 1)) or "") }
      end
    end
  elseif key == "skinning" then
    R[#R + 1] = "gap"
    if rank and M.skinLevel then R[#R + 1] = { ("Creatures up to level %d"):format(M.skinLevel(rank)) } end
    if b.note then R[#R + 1] = { b.note } end
  end
  -- the route through the picked zone; the best resource in Item Finder
  if key == "skinning" then
    d.b1 = best and { "Hunting grounds", function() find(best.id) end } or nil
  else
    local _, useful = M.rankZones(key, b, skill)
    local focus, names = {}, {}
    for _, n in ipairs(b.nodes or {}) do if useful[n] then focus[n] = true; names[#names + 1] = n end end
    if #names == 0 then for _, n in ipairs(b.nodes or {}) do focus[n] = true; names[#names + 1] = n end end
    local ok = zsel and zsel.mapID and (zsel.count or 0) > 0
    d.b1 = { "Build route", ok and NW.ProposeRoute and function()
      NW.ProposeRoute({ kind = "nodes", src = "nodes", zone = zname, map = zsel.mapID, label = table.concat(names, ", "),
        opts = { focus = focus }, back = { name = p.name, prof = key } })
    end or nil }
    d.b2 = best and { "Item Finder", function() find(best.id) end } or nil
  end
  return d
end

------------------------------------------------------------------------
-- Characters: the shopping lists your characters saved (Leveling > Shopping
-- list > Save for alts), what each still needs and what you can mail it
------------------------------------------------------------------------
function build.characters()
  local out = {}
  local M = MSx()
  if not (M and M.altPlans) then return out, "Not loaded" end
  for _, p in ipairs(M.altPlans()) do
    local prof = NW.PROF_BY_KEY[p.key]
    local ok, _, all, total, unpriced, left = pcall(M.altEntries, p)
    if ok then
      out[#out + 1] = { id = p.ck .. "|" .. p.key, alt = p, all = all, total = total, unpriced = unpriced, left = left,
        narrow = true, range = prof and prof.icon and ("|T%s:16:16:0:0:64:64:5:59:5:59|t"):format(prof.icon) or "",
        label = ("%s  " .. HEX.dim .. "%s|r"):format(p.label, prof and prof.name or p.key), color = S.recipe,
        right = left == 0 and HEX.green .. "Done|r" or shoppingQuote(total, (unpriced or 0) > 0, false, true) }
    end
  end
  return out, #out == 0 and "No saved lists.\n\nTick Save for alts on Leveling." or nil
end

function detail.characters(_, _, row)
  local M = MSx()
  local p, s = row.alt, row.alt.s
  local prof = NW.PROF_BY_KEY[p.key]
  setHead(prof and prof.icon or "Interface\\Icons\\INV_Misc_QuestionMark", p.label, p.me and S.gold or S.text,
    ("%s %d - %d\n%s"):format(prof and prof.name or p.key, s.from or 1, s.to or 300, M.updated(s.t)))
  W.reagentsLabel:SetText("Materials")
  -- what it still needs first, then what's covered
  local items = {}
  for pass = 1, 2 do
    for _, e in ipairs(row.all) do
      if (e.need > 0) == (pass == 1) then
        if e.id and not e.recipe then
          items[#items + 1] = { e.id, e.full - e.need, e.full, e.cost, remaining = e.remain, shopping = true }
        else
          items[#items + 1] = { e.id, text = e.term or (e.recipe and e.recipe.name) or "?",
            icon = e.id and NW.ItemIcon(e.id) or "Interface\\Icons\\INV_Scroll_03",
            right = e.need == 0 and "" or (e.cost and NW.Money(e.cost) or "Recipe") }
        end
      end
    end
  end
  fillItems(items)
  local l = { "|cffffd100Remaining:|r  " .. shoppingQuote(row.total or 0, (row.unpriced or 0) > 0) }
  local send, types, units = M.altSendable(p, row.all)
  if types > 0 then l[#l + 1] = ("|cffffd100In your bags:|r  %d"):format(units) end
  W.stats:SetText(table.concat(l, "\n"))
  if not p.me then
    W.map:SetText("Prepare mail")
    W.map:Show()
    W.map:SetEnabled(types > 0)
    W.map.go = function()
      local msg = M.prepareMail(p)
      if msg and UIErrorsFrame then UIErrorsFrame:AddMessage(msg, 1, 0.82, 0) end
    end
  end
  W.alt2:SetText(REMOVE or "Remove")
  W.alt2:Show()
  W.alt2:SetEnabled(true)
  W.alt2.go = function()
    local function go() M.setTracked(p.ck, p.key, false); sel.characters = nil; N.Refresh() end
    if not (StaticPopup_Show and StaticPopupDialogs) then return go() end
    StaticPopupDialogs.NODEWALKER_REMOVE_PLAN = StaticPopupDialogs.NODEWALKER_REMOVE_PLAN or {
      text = "Remove the saved %s plan for %s?", button1 = REMOVE or "Remove", button2 = CANCEL or "Cancel",
      OnAccept = function(_, data) if data then data() end end, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3 }
    StaticPopup_Show("NODEWALKER_REMOVE_PLAN", prof and prof.name or p.key, p.label, go)
  end
end

local function ahError()
  if UIErrorsFrame then
    UIErrorsFrame:AddMessage(NW.HasAuctionator and not NW.HasAuctionator() and "Needs Auctionator" or "Open the auction house", 1, 0.1, 0.1)
  end
end

-- Where a recipe you don't know comes from: Show vendor / Show trainer in Create's place,
-- and Search recipe for one that can be bought
local function offerSource(key, r, rank)
  local who, mapID, x, y, text
  local v = r.recipeItem and NW.RecipeVendors and NW.RecipeVendors(r.recipeItem)[1]
  if v and v.ok and v.mapID then
    who, mapID, x, y, text = v.name, v.mapID, v.x, v.y, "Show vendor"
  elseif (r.src == "trainer" or r.src == "rank") and NW.TrainerStatus then
    local _, _, tl = NW.TrainerStatus(key, r, rank)
    local t1 = tl and tl[1]
    if t1 and t1.mapID then who, mapID, x, y, text = t1.name, t1.mapID, t1.x, t1.y, "Show trainer" end
  end
  if mapID then
    W.create:Hide()
    W.map:SetText(text)
    W.map:Show()
    W.map.go = function() NW.PinMap(mapID, x, y, who) end
  end
  local n = r.recipeItem and NW.ItemName(r.recipeItem)
  if n then
    W.alt2:SetText("Search recipe")
    W.alt2:Show()
    W.alt2:SetEnabled(true)
    W.alt2.go = function() if not NW.SearchAH({ { n, 1 } }) then ahError() end end
  end
end

-- A recipe you know: open it on the game's Recipes tab
local function offerRecipe(key, r)
  if key ~= tradeKey() then return end
  local scan = NW.charDB and NW.charDB.recipeScan and NW.charDB.recipeScan[key]
  local e = scan and scan[r.name]
  if not (e and e.learned and e.id and C_TradeSkillUI and C_TradeSkillUI.OpenRecipe) then return end
  W.alt2:SetText("Show recipe")
  W.alt2:Show()
  W.alt2:SetEnabled(true)
  W.alt2.go = function()
    N.SetView("recipes")
    pcall(C_TradeSkillUI.OpenRecipe, e.id)
  end
end

-- your own profession: keep its shopping list where your other characters see it (Characters)
local function showAltCheck(key, rank)
  local M = MSx()
  if not (M and M.setTracked and NW.AltTracked and NW.ProfSkill(key)) then return end
  local ck = M.charKey()
  local ac = W.altCheck
  ac.get = function() return NW.AltTracked(ck, key) end
  ac.set = function(on)
    -- a list kept for your other characters is a list you'll buy: the plan locks first
    if on and NW.LockPlan then NW.LockPlan(key) end
    M.setTracked(ck, key, on)
    N.Refresh()
  end
  ac:Show()
  ac:Refresh()
end

-- what locked a plan (NW.KitState's why), after "Locked 14 Dec"
local LOCK_WHY = { bought = ": you bought from it", shopped = ": searched on the auction house", crafted = ": you crafted from it" }
function detail.leveling(key, rank, row)
  W.reagentsLabel:SetText(REAGENTS)
  N.curRecipe = (row.step and not row.prep and not row.train and row.step.recipe) or nil
  N.curPrep = row.prep and row or nil
  if row.shop then
    -- (Save for alts is the shopping list's: only on its entry)
    showAltCheck(key, rank)
    setHead("Interface\\Icons\\INV_Misc_Bag_08", "Shopping list", S.gold, ("Whole plan to %d"):format(rows.to or 300))
    -- every number here is the planner's one walk (NW.PlanCosts): the same as the list's total
    local c = NW.PlanCosts(key, rows.plan)
    local items, nRecipes = {}, 0
    -- the recipes the plan has you get, first: bought ones with their price, a trainer's with its fee
    for _, e in ipairs(c.recipeList or {}) do
      local r, id = e.recipe, e.item
      nRecipes = nRecipes + 1
      local right
      if e.blocked then right = HEX.red .. "Blocked|r"
      elseif e.owned then right = HEX.green .. "In bags|r"
      elseif e.fee then right = NW.Money(e.fee)
      elseif e.cost then right = NW.Money(e.cost)
      else right = HEX.red .. "No price|r" end
      local name = id and NW.ItemName(id)
      items[#items + 1] = { id, text = name or (e.fee and ("Train: " .. r.name) or ("Recipe: " .. r.name)),
        icon = (id and NW.ItemIcon(id)) or "Interface\\Icons\\INV_Scroll_03", right = right,
        -- an auction-house recipe goes into Search AH with the materials: one trip buys the lot
        buy = (e.how == "ah" and not e.owned and not e.blocked and name) or nil }
    end
    -- the auction house's, then what vendors sell (at the vendor's price), each under its header
    local nAH, nVendor = 0, 0
    for _, e in ipairs(c.list or {}) do if e.src == "vendor" then nVendor = nVendor + 1 else nAH = nAH + 1 end end
    if nAH > 0 and nVendor > 0 then items[#items + 1] = { header = "Auction house" } end
    for _, e in ipairs(c.list or {}) do if e.src ~= "vendor" then items[#items + 1] = { e.id, e.have or 0, e.need, e.cost, shopping = true, estimated = e.src == "est" } end end
    if nVendor > 0 then items[#items + 1] = { header = "Vendor" } end
    for _, e in ipairs(c.list or {}) do if e.src == "vendor" then items[#items + 1] = { e.id, e.have or 0, e.need, e.cost } end end
    W.reagentsLabel:SetText(nRecipes > 0 and "Recipes and materials" or "Materials")
    fillItems(items)
    W.search.lockKey = key
    local l = {}
    local unpriced = (c.unpricedRecipes or 0) > 0 and (" " .. HEX.red .. "+?|r") or ""
    if nRecipes > 0 and (c.recipes > 0 or unpriced ~= "") then l[#l + 1] = ("|cffffd100Recipes:|r  %s%s"):format(NW.Money(c.recipes), unpriced) end
    local train = (c.trainerFees or 0) + (c.rankFees or 0)
    if train > 0 then l[#l + 1] = ("|cffffd100Training:|r  %s"):format(NW.Money(train)) end
    local missing, estimated = c.unpricedMaterials > 0, c.estimatedMaterials > 0
    if c.auction > 0 or missing then
      l[#l + 1] = "|cffffd100Auction:|r  " .. shoppingQuote(c.auction, missing, estimated)
    end
    if (c.vendor or 0) > 0 then l[#l + 1] = ("|cffffd100Vendor:|r  %s"):format(NW.Money(c.vendor)) end
    l[#l + 1] = "|cffffd100To buy:|r  " .. shoppingQuote(c.total, missing or c.unpricedRecipes > 0, estimated)
    W.stats:SetText(table.concat(l, "\n"))
    -- the plan's state: a draft follows prices until you act on it; locked, it stays as it is
    local state, info = rows.state, rows.info or {}
    local note
    if state == "locked" then
      if info.legacy or info.why == "migrated" then note = "Locked: kept from an earlier version"
      else
        local when = info.lockedAt and date and date("%d %b", info.lockedAt)
        note = ("Locked%s%s"):format(when and (" " .. when) or "", LOCK_WHY[info.why or ""] or "")
      end
    elseif state == "draft" then
      note = HEX.dim .. "Draft: changes with prices until you buy from it|r"
      W.alt:SetText("Lock plan")
      W.alt:Show()
      W.alt:SetEnabled(true)
      W.alt.go = function() if NW.LockPlan(key) then N.Refresh() end end
    end
    if (rows.plan.blocked or 0) > 0 then
      local b = rows.plan.blocked
      note = (note and (note .. "\n") or "") .. HEX.red .. ("%d step%s blocked"):format(b, b == 1 and "" or "s") .. "|r"
    end
    W.note:SetText(note or "")
    return
  end
  if row.prep then
    local e, pr = row.prep, row.prep.recipe
    local forName = row.step.recipe and row.step.recipe.name or ""
    setHead(recipeIcon(pr), pr.name, nil, "For " .. forName, pr.item, pr.spell, pr.yield)
    W.reagentsLabel:SetText(("Reagents for %d crafts"):format(e.crafts))
    fillItems(reagentItems(pr, e.crafts))
    W.stats:SetText(("|cffffd100Crafts:|r  %d"):format(e.crafts))
    local can = NW.CanCraft(key, pr)
    if can then setCreate(key, pr, math.min(can, e.crafts)); offerRecipe(key, pr) else offerSource(key, pr, rank) end
    return
  end
  if row.tool then
    local t = row.tool
    local tr = t.recipe
    local from = ("Needed in your bags from skill %d"):format(t.step.from)
    if tr then
      setHead(NW.ItemIcon(t.item) or recipeIcon(tr), "Make " .. row.toolName, S.text, from, t.item)
      fillItems(reagentItems(tr, 1))
      local can = NW.CanCraft(key, tr)
      if can then setCreate(key, tr, math.min(can, 1)); offerRecipe(key, tr) else offerSource(key, tr, rank) end
    else
      local v = NW.RecipeVendors and NW.RecipeVendors(t.item)[1]
      local shown = v and v.ok and v.mapID
      setHead(NW.ItemIcon(t.item) or "Interface\\Icons\\INV_Misc_QuestionMark", "Get " .. row.toolName, S.text,
        from .. "\n" .. (shown and ("%s, %s"):format(v.name, v.zone) or "Trade Supplies vendors"), t.item)
      fillItems({})
      local price = NW.Price(t.item)
      W.stats:SetText(price and ("|cffffd100Cost:|r  %s"):format(NW.Money(price)) or "")
      if shown then
        W.map:SetText("Show vendor")
        W.map:Show()
        W.map.go = function() NW.PinMap(v.mapID, v.x, v.y, v.name) end
      end
    end
    return
  end
  local stp = row.step
  if row.train then
    local who, where, mapID, x, y = NW.RankWhere(key, stp.rankUp.name)
    setHead(profTexture() or "Interface\\Icons\\Trade_Engraving", ("Train %s"):format(stp.rankUp.name), S.gold,
      who and (where and (who .. "\n" .. where) or who) or "Any trainer")
    fillItems({})
    W.stats:SetText(stp.rankFee and ("|cffffd100Cost:|r  %s"):format(NW.Money(stp.rankFee)) or "")
    if mapID and x and y then
      W.map:SetText("Show trainer")
      W.map:Show()
      W.map.go = function() NW.PinMap(mapID, x, y, who) end
    end
    return
  end
  local r = stp.recipe
  if not r then
    setHead("Interface\\Icons\\INV_Misc_QuestionMark", "No recipe", S.dim, ("Skill %d - %d"):format(stp.from, stp.to))
    fillItems({})
    return
  end
  setHead(recipeIcon(r), r.name, nil, ("Skill %d - %d"):format(stp.shownFrom or stp.from, stp.to), r.item, r.spell, r.yield)
  local l = {}
  local spare = stp.spare and stp.spare > 0 and ("  " .. HEX.dim .. "(%d spare)|r"):format(stp.spare) or ""
  l[#l + 1] = ("|cffffd100Crafts:|r  %d%s"):format(stp.crafts or 0, spare)
  -- (the planner's: materials bought for this step, its recipe, the trainer and the next rank)
  if stp.spend or stp.cost then l[#l + 1] = ("|cffffd100Cost:|r  %s"):format(shoppingQuote(stp.spend or stp.cost, stp.unpricedPurchase, stp.estimatedPurchase)) end
  if stp.fee then l[#l + 1] = ("|cffffd100Trainer:|r  %s"):format(NW.Money(stp.fee)) end
  if stp.needsRecipe and stp.recipeFirst and not stp.blocked then
    -- what the recipe itself costs (paid on its first step), and how long since one was listed
    local age = stp.recipeHow == "ah" and stp.recipeCost and r.recipeItem and NW.PriceAge and NW.PriceAge(r.recipeItem)
    l[#l + 1] = ("|cffffd100Recipe:|r  %s%s"):format(stp.recipeOwned and (HEX.green .. "In bags|r")
      or (stp.recipeCost and NW.Money(stp.recipeCost)) or (HEX.red .. "No price|r"),
      age and age >= 1 and ("  " .. HEX.dim .. "(last seen %dd ago)|r"):format(age) or "")
  end
  if stp.blocked then
    -- a locked step that can't be done: why, what would take its place, and Replace
    W.stats:SetText(table.concat(l, "\n"))
    W.note:SetText(HEX.red .. tostring(stp.blocked) .. "|r")
    local items, any = {}, false
    for _, pr in ipairs(stp.proposal or {}) do
      any = any or pr.recipe ~= nil
      items[#items + 1] = { nil, text = pr.recipe and pr.name or (HEX.red .. "Nothing found|r"),
        icon = pr.recipe and recipeIcon(pr.recipe) or "Interface\\Icons\\INV_Misc_QuestionMark",
        right = ("%d-%d"):format(pr.from, pr.to) }
    end
    W.reagentsLabel:SetText("Replace with")
    fillItems(items)
    W.search:Hide()
    W.map:SetText("Replace")
    W.map:Show()
    W.map:SetEnabled(any)
    W.map.go = function()
      if NW.ReplaceBlocked(key, r.name) then sel.leveling = nil end
      N.Refresh()
    end
    return
  end
  W.reagentsLabel:SetText((stp.crafts or 0) > 1 and ("Reagents for %d crafts"):format(stp.crafts) or REAGENTS)
  fillItems(reagentItems(r, stp.crafts))
  W.stats:SetText(table.concat(l, "\n"))
  -- a step you can't craft yet: where its recipe comes from (no Create until you know it);
  -- one you can: Create and its recipe page
  if stp.needsRecipe or stp.fee then
    local src = NW.RecipeSource and NW.RecipeSource(key, r, rank)
    W.note:SetText((HEX.red .. "%s|r%s"):format(stp.needsRecipe and (TRADESKILL_UNLEARNED_RECIPE_HEADER or "Needs recipe") or "Learn at trainer",
      src and src ~= "" and ("  |cffffffff%s|r"):format(src) or ""))
    W.create:Hide()
    offerSource(key, r, rank)
  else
    W.note:SetText("")
    -- Create makes as many as your bags allow, up to the step's count: short of some
    -- (36 of 60 Flask of Mojo) still crafts the ones you can
    local can = NW.CanCraft(key, r)
    setCreate(key, r, can and math.min(can, stp.crafts or can) or 0)
    offerRecipe(key, r)
    if can == 0 and NW.CraftShort then
      -- none at all: say which reagent, and whether it's only in the bank
      local id, have, per, bank = NW.CraftShort(r)
      if id then
        W.note:SetText((HEX.red .. "One craft needs %d %s (%d in bags%s)|r"):format(per, NW.ItemName(id) or "", have,
          bank > 0 and (", %d in bank"):format(bank) or ""))
      end
    end
  end
  if row.keep then
    local was = W.note:GetText()
    W.note:SetText((was and was ~= "" and (was .. "   ") or "") .. ("|cffffd100Keep %d for %s|r"):format(row.keep[1], tostring(row.keep[2])))
  end
end

function detail.missing(key, rank, row)
  local r = row.recipe
  local req = r.orange or r.yellow
  local low = rank and req and rank < req
  setHead(recipeIcon(r), r.name, nil, req and req > 0 and ((low and HEX.red .. "%s|r" or "%s"):format(("Requires skill %d"):format(req))) or nil, r.item, r.spell, r.yield)
  W.reagentsLabel:SetText(REAGENTS)
  fillItems(reagentItems(r, 1))
  local l = { ("|cffffd100Source:|r  %s"):format(row.source or "Unknown") }
  local _, rep = NW.CentaurRecipe and NW.CentaurRecipe(r)
  if rep then l[#l + 1] = ("|cffffd100Requires:|r  %s"):format(rep) end
  if r.recipeItem then
    local p = NW.Price(r.recipeItem)
    if p then l[#l + 1] = ("|cffffd100Recipe:|r  %s"):format(NW.Money(p)) end
  end
  -- what one craft costs in materials, and what of that you'd still buy
  local total, buy = 0, 0
  local unknown, estimated, missing, buyEstimate, owned
  for _, re in ipairs(r.reagents or {}) do
    local p, src = NW.MaterialPrice(re[1])
    local need = math.max(0, re[2] - NW.ItemCount(re[1]))
    if need < re[2] then owned = true end
    if p then
      total = total + p * re[2]
      buy = buy + p * need
      if src == "est" then
        estimated = true
        if need > 0 then buyEstimate = true end
      end
    else
      unknown = true
      if need > 0 then missing = true end
    end
  end
  l[#l + 1] = "|cffffd100Materials:|r  " .. shoppingQuote(total, unknown, estimated) ..
    (owned and "   |cffffd100To buy:|r  " .. shoppingQuote(buy, missing, buyEstimate) or "")
  W.stats:SetText(table.concat(l, "\n"))
  if r.knownNow then
    setCreate(key, r, NW.CanCraft(key, r) or 0)
    offerRecipe(key, r)
    return
  end
  -- the vendor or trainer on the map; Search recipe beside Search AH (which finds the materials)
  offerSource(key, r, rank)
end

function detail.profit(key, rank, row)
  local x = row.profit
  local r = x.r
  local parts = {}
  -- (the yield is on the icon, where the game's output button has it; the plain icon can't show it)
  if (r.yield or 1) > 1 and not W.icon.game then parts[#parts + 1] = ("Makes %d"):format(r.yield) end
  if x.de then parts[#parts + 1] = "Disenchant value" end
  if x.cd then parts[#parts + 1] = "Cooldown" end
  setHead(recipeIcon(r), r.name, nil, table.concat(parts, "  ·  "), r.item, r.spell, r.yield)
  W.reagentsLabel:SetText(REAGENTS)
  fillItems(reagentItems(r, 1))
  local l = { ("|cffffd100Materials:|r  %s%s"):format(money(x.cost), x.unknown and "  " .. HEX.red .. "+?|r" or "") }
  l[#l + 1] = ("|cffffd100After AH cut:|r  %s"):format(x.sale and money(x.sale) or HEX.dim .. "?|r")
  if x.profit then
    local roi = x.roi and not x.unknown and ("  " .. HEX.dim .. "(%s%d%%)|r"):format(x.roi > 0 and "+" or "", x.roi) or ""
    l[#l + 1] = ("|cffffd100Profit:|r  %s%s%s"):format(x.unknown and "at most " or "", signed(x.profit), roi)
  end
  W.stats:SetText(table.concat(l, "\n"))
  if x.age and x.age >= 3 then W.note:SetText((HEX.yellow .. "Price %d days old|r"):format(x.age)) end
  setCreate(key, r, x.count)
  offerRecipe(key, r)
end

function detail.cooldowns(key, rank, row)
  local r = row.cd
  local CD = NW.ProfCD
  local p = NW.PROF_BY_KEY[r.key]
  setHead(r.icon or (p and p.icon) or "Interface\\Icons\\INV_Misc_QuestionMark", r.name, S.text,
    ("|cff%02x%02x%02x%s|r%s"):format(math.floor(classColor(r.class)[1] * 255), math.floor(classColor(r.class)[2] * 255),
      math.floor(classColor(r.class)[3] * 255), r.who, p and ("  ·  " .. p.name) or ""))
  -- the recipe, when it's this profession's: its reagents, and Create when it's yours and ready
  local recipe
  -- (a transmute may be only in the catalog, not in the leveling data)
  for _, x in ipairs(r.list or {}) do
    for _, src in ipairs({ NW.RECIPES[r.key] or {}, NW.CATALOG and NW.CATALOG[r.key] or {} }) do
      for _, rc in ipairs(src) do
        if rc.name == (x.e and x.e.n) then recipe = rc break end
      end
      if recipe then break end
    end
    if recipe then break end
  end
  W.reagentsLabel:SetText(REAGENTS)
  fillItems(recipe and reagentItems(recipe, 1) or {})
  local l = {}
  if #(r.list or {}) > 1 then
    for _, x in ipairs(r.list) do
      local left = CD.Left(x.e)
      l[#l + 1] = ("|cffffd100%s:|r  %s"):format(x.e.n or "?", left == 0 and HEX.green .. "Ready|r" or CD.Text(left))
      if #l == 3 then break end
    end
  elseif r.left == 0 then
    l[1] = HEX.green .. "Ready|r"
  else
    setCooldown(("%s %s"):format(COOLDOWN_REMAINING or "Cooldown remaining:", CD.Text(r.left)))
  end
  W.stats:SetText(table.concat(l, "\n"))
  if recipe and row.mine and r.key == key then
    local can = NW.CanCraft(key, recipe) or 0
    setCreate(key, recipe, r.left == 0 and math.min(can, 1) or 0, r.left > 0 and (PROFESSIONS_RECIPE_COOLDOWN or "On cooldown") or nil)
  end
end

------------------------------------------------------------------------
-- The list
------------------------------------------------------------------------
local headers, lines = {}, {}

local function getHeader(i)
  local h = headers[i]
  if not h then
    h = UI.ListHeader(W.child, "", function(self)
      if self.onFold then self.onFold() return end
      local k = view .. ":" .. self.foldKey
      collapsed[k] = not collapsed[k] or nil
      N.Refresh()
    end)
    h.right = fs(h, "GameFontHighlightSmall", "RIGHT")
    h.right:SetPoint("RIGHT", -30, 0)
    headers[i] = h
  end
  return h
end

local function getLine(i)
  local b = lines[i]
  if not b then
    b = CreateFrame("Button", nil, W.child)
    b:SetHeight(20)
    b.range = fs(b, "GameFontDisableSmall")
    b.range:SetPoint("LEFT", 6, 0)
    b.range:SetWidth(50)
    -- the skill-up chance, the recipe list's SkillUps icon, between the range and the name
    b.skill = CreateFrame("Button", nil, b)
    b.skill:SetSize(SKILL_W, 15)
    b.skill:SetPoint("LEFT", b.range, "RIGHT", 0, 0)
    b.skill:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.skill.icon = b.skill:CreateTexture(nil, "OVERLAY")
    b.skill.icon:SetPoint("RIGHT", 0, -1)
    b.skill:SetScript("OnClick", function(self, button)
      local row = self:GetParent()
      local fn = row:GetScript("OnClick")
      if fn then fn(row, button) end
    end)
    b.skill:SetScript("OnEnter", function(self)
      local row = self:GetParent()
      if row.setHover then row:setHover(true) end
      local tip = SKILL_TIP[self.level or ""]
      if not tip then return end
      local ok, text = pcall(string.format, tip, 1)
      if not ok then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(text, S.gold[1], S.gold[2], S.gold[3], 1, true)
      GameTooltip:Show()
    end)
    b.skill:SetScript("OnLeave", function(self)
      local row = self:GetParent()
      if row.setHover then row:setHover(false) end
      GameTooltip_Hide()
    end)
    b.count = fs(b, "GameFontHighlightSmall", "RIGHT")
    b.count:SetPoint("RIGHT", -6, 0)
    -- Keep N (gold): what a later step uses, at the right beside the count
    b.keep = fs(b, "GameFontNormalSmall", "RIGHT")
    b.keep:SetPoint("RIGHT", b.count, "LEFT", -6, 0)
    b.label = fs(b, font("GameFontHighlight_NoShadow", "GameFontHighlight"))
    b.label:SetPoint("LEFT", b.skill, "RIGHT", 4, 0)
    -- [how many your bags make] right after the name, in the name's colour (the recipe list's Count)
    b.can = fs(b, font("GameFontHighlight_NoShadow", "GameFontHighlight"))
    b.can:SetPoint("LEFT", b.label, "RIGHT", 0, 0)
    -- the name and count white under the mouse, their own colour again after
    function b:setHover(on)
      local c = on and S.text or (self.color or S.text)
      self.label:SetTextColor(c[1], c[2], c[3])
      self.can:SetTextColor(c[1], c[2], c[3])
    end
    UI.RowHighlight(b)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button)
      if button == "RightButton" then return rowMenu(self) end
      -- shift-click links the item, as in the recipe list
      if self.item and IsModifiedClick and IsModifiedClick() then
        local link = select(2, NW.ItemInfo(self.item))
        if link and HandleModifiedItemClick and HandleModifiedItemClick(link) then return end
      end
      -- the recipe list's click (Blizzard_ProfessionsRecipeList.lua: every recipe row)
      local kit = SOUNDKIT and (SOUNDKIT.UI_90_BLACKSMITHING_TREEITEMCLICK or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
      if PlaySound and kit then PlaySound(kit) end
      if self.onPick then self.onPick() return end
      sel[view] = self.id
      N.Render()
    end)
    -- a name cut short shows whole in the tooltip, as the recipe list's (RecipeList.lua:390-395);
    -- a row with its own tooltip gets the name on top and its own lines under it
    b:SetScript("OnEnter", function(self)
      self:setHover(true)
      local cut = self.label.IsTruncated and self.label:IsTruncated()
      if not (self.tip or cut) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if cut then GameTooltip:SetText(((self.label:GetText() or ""):gsub("^%s+", "")), 1, 1, 1) end
      if self.tip then
        if cut then
          -- (its title becomes a line under the name)
          self.tip(setmetatable({ SetText = function(_, t, r, g, bb, _, wrap) GameTooltip:AddLine(t, r, g, bb, wrap) end },
            { __index = function(_, k) return function(_, ...) return GameTooltip[k](GameTooltip, ...) end end }))
        else
          self.tip(GameTooltip)
        end
      end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
      self:setHover(false)
      GameTooltip_Hide()
    end)
    lines[i] = b
  end
  return b
end

function N.FarmAction(key, row)
  local recipe = (row.prep and row.prep.recipe) or row.recipe or (row.profit and row.profit.r) or (row.step and row.step.recipe)
  local ms = NW.ProfMS
  if recipe and recipe.reagents and not (row.train or row.tool or row.shop)
      and ms and ms.openRecipeFarm and NW.FindMaterial then
    local crafts = (row.prep and row.prep.crafts) or (row.step and row.step.crafts) or 1
    local originView, originRow = view, row.id
    return function()
      ms.openRecipeFarm(key, recipe, crafts, function()
        sel[originView] = originRow
        if not N.Open(key, originView) and NW.OpenProfession then NW.OpenProfession(key) end
      end)
    end
  end
end

-- Right-click on a row: the row's own actions, as the recipe list's context menu
-- (MenuUtil.CreateContextMenu): Skip for a step or a make-first row, then what the
-- bottom buttons offer for it (Show vendor, Search AH, Show recipe, Remove ...).
local function context() return MenuUtil and MenuUtil.CreateContextMenu and true or false end
function rowMenu(b)
  if not context() or b.onPick then return end
  local key = pageKey()
  if not key then return end
  sel[view] = b.id
  N.Render()
  local row
  for _, r in ipairs(rows) do if r.id == b.id and not r.header then row = r end end
  if not row then return end
  local acts = {}
  if view == "leveling" and not rows.gather then
    if row.prep and row.prepId then
      acts[#acts + 1] = { "Skip", function()
        NW.charDB.prepSkip = NW.charDB.prepSkip or {}
        NW.charDB.prepSkip[key] = NW.charDB.prepSkip[key] or {}
        NW.charDB.prepSkip[key][row.prepId] = true
        N.curPrep, sel.leveling = nil, nil
        N.Refresh()
      end }
    elseif row.step and row.step.recipe and not (row.train or row.tool or row.shop) and NW.SkipRecipe then
      local name = row.step.recipe.name
      acts[#acts + 1] = { "Skip", function() NW.SkipRecipe(key, name, true); sel.leveling = nil; N.Refresh() end }
    end
  end
  local farm = N.FarmAction(key, row)
  if farm then acts[#acts + 1] = { "Farm missing materials", farm } end
  for _, w in ipairs({ W.map, W.search, W.alt, W.alt2 }) do
    if w:IsShown() and w:IsEnabled() and w.go and (w:GetText() or "") ~= "" then acts[#acts + 1] = { w:GetText(), w.go } end
  end
  if #acts == 0 then return end
  MenuUtil.CreateContextMenu(b, function(_, root)
    for _, a in ipairs(acts) do root:CreateButton(a[1], function() a[2]() end) end
  end)
end

local controls = {} -- [view] = { frames shown in the list's top row }
local searchBox

local emptyText
local shownFor -- "key:rank" the rank bar and background were last set for
local lastView

-- The bottom buttons, as the recipe page's: the main one (Create, or Show vendor/trainer in its
-- place) at the bottom right, the others to its left; each as wide as its text + 30, never under 80
-- (SharedButtonSmallTemplate's fit-to-text padding; Create is 80 wide). Squeezed to the text + 12
-- if they'd run past the details' left edge.
local function buttonTextW(b)
  local t = b.GetFontString and b:GetFontString()
  return math.ceil((b.GetTextWidth and b:GetTextWidth()) or (t and t:GetStringWidth()) or 0)
end
function layoutButtons()
  local shown, total = {}, 0
  for _, b in ipairs(W.buttons) do
    if b:IsShown() then
      local w = math.max(80, buttonTextW(b) + 30)
      shown[#shown + 1] = { b, w }
      total = total + w + (#shown > 1 and 6 or 0)
    end
  end
  local room = (W.det:GetWidth() or 0) - 3
  if room > 0 and total > room then
    for i = #shown, 2, -1 do
      local e = shown[i]
      local tight = buttonTextW(e[1]) + 12
      if total > room and e[2] > tight then
        local cut = math.min(e[2] - tight, total - room)
        e[2], total = e[2] - cut, total - cut
      end
    end
  end
  local prev
  for _, e in ipairs(shown) do
    local b = e[1]
    b:SetWidth(e[2])
    b:ClearAllPoints()
    if prev then b:SetPoint("RIGHT", prev, "LEFT", -6, 0) else b:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -9, 7) end
    prev = b
  end
  W.buttonsOver = room > 0 and total > room
end

-- Draw the rows already built: what a click on a row needs (no re-planning, no re-pricing)
function N.Render()
  if view == "recipes" or not (page and page:IsVisible()) then return end
  if N.ext and N.ext.onRender then N.ext.onRender() end -- (an extension's own pieces go away with its page)
  local key = pageKey()
  if not key then return end
  local rank = NW.ProfSkill(key)

  -- keep the selection where it was, else the first entry that isn't a header
  -- (on Leveling, the first step rather than the shopping list)
  local selIndex
  for i, row in ipairs(rows) do if row.id == sel[view] and not row.header then selIndex = i end end
  if not selIndex and rows.first then
    for i, row in ipairs(rows) do if row.id == rows.first then selIndex = i end end
  end
  if not selIndex then
    for i, row in ipairs(rows) do
      if not row.header and not row.shop and not row.ext then selIndex = i break end
    end
    -- (an extension's pinned rows only when there's nothing else)
    if not selIndex then for i, row in ipairs(rows) do if row.ext and not row.onPick then selIndex = i break end end end
    sel[view] = selIndex and rows[selIndex].id
  end

  -- the recipe list's tree: 5 on top, 1 between entries, a heading 25 and a row 20 high,
  -- the rows under a heading 10 in (Blizzard_ProfessionsRecipeList.lua)
  local PAD, SPACE, INDENT = 5, 1, 10
  local y, nh, nl = PAD, 0, 0
  local width = W.child:GetWidth()
  -- the range column as wide as this list's widest range (a skill "265" needs less than "125-150"),
  -- up to 50: the rest goes to the names
  if not W.measure then W.measure = fs(page, "GameFontDisableSmall"); W.measure:Hide() end
  local RANGE_W = 0
  for _, row in ipairs(rows) do
    if not row.header and not row.narrow and (row.range or "") ~= "" then
      W.measure:SetText(row.range)
      RANGE_W = math.max(RANGE_W, (W.measure.GetUnboundedStringWidth and W.measure:GetUnboundedStringWidth()) or W.measure:GetStringWidth() or 0)
    end
  end
  RANGE_W = math.min(50, math.ceil(RANGE_W) + 6)
  local underHead = false
  for i, row in ipairs(rows) do
    if row.header then
      nh = nh + 1
      local h = getHeader(nh)
      h.foldKey, h.onFold = row.header, row.onFold
      h:SetText(row.header)
      h.right:SetText(row.right or "")
      if row.isFolded ~= nil then h:SetCollapsed(row.isFolded) else h:SetCollapsed(folded(row.header) and true or false) end
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", 0, -y)
      h:SetWidth(width)
      h:Show()
      underHead = true
      y = y + 25 + SPACE
    else
      nl = nl + 1
      local b = getLine(nl)
      b.id, b.onPick, b.tip = row.id, row.onPick, row.tip
      local rangeW = row.narrow and 20 or RANGE_W
      b.range:SetWidth(rangeW)
      b.item = (row.prep and row.prep.recipe.item) or (row.step and row.step.recipe and not row.train and row.step.recipe.item)
        or (row.recipe and row.recipe.item) or (row.profit and row.profit.r.item) or nil
      b.range:SetText(row.range or "")
      -- the skill-up icon; where the client lacks it, the range in the chance's colour
      local slot = (not row.narrow and SKILL_ICONS) and SKILL_W or 1
      b.skill:SetWidth(slot)
      b.skill.level = row.skill
      local shown = SKILL_ICONS and row.skill and UI.SetAtlas(b.skill.icon, "Professions-Icon-Skill-" .. row.skill, true)
      b.skill.icon:SetShown(shown and true or false)
      b.skill:EnableMouse(shown and true or false)
      local rc = (not SKILL_ICONS and SKILL_COLOR[row.skill or ""]) or S.disabled
      b.range:SetTextColor(rc[1], rc[2], rc[3])
      local c = row.color or S.text
      b.color = c
      b.label:SetTextColor(c[1], c[2], c[3])
      b.can:SetTextColor(c[1], c[2], c[3])
      b.count:SetText(row.right or "")
      -- Keep N (gold) for a step; the plan's state (Draft, Locked, n blocked) on the Shopping list
      local kc = row.tag and row.tag[2] or S.gold
      b.keep:SetTextColor(kc[1], kc[2], kc[3])
      b.keep:SetText((row.tag and row.tag[1]) or (row.keep and ("Keep %d"):format(row.keep[1])) or "")
      b.can:SetText(row.can and (" [%d] "):format(row.can) or "")
      local rowW = width - (underHead and INDENT or 0)
      -- the name as wide as it is, up to the room the count and Keep leave (RecipeList.lua:347-353)
      local function sw(t) return (t:GetText() or "") ~= "" and (t:GetStringWidth() or 0) or 0 end
      if row.rightShort and sw(b.count) > rowW * 0.45 then b.count:SetText(row.rightShort) end
      local rightW = sw(b.count) + sw(b.keep) + (sw(b.keep) > 0 and 6 or 0)
      local room = rowW - 6 - rangeW - slot - 4 - sw(b.can) - (rightW > 0 and (rightW + 6) or 0) - 6
      b.label:SetWidth(math.max(1, rowW))
      b.label:SetText(row.label or "")
      local natural = (b.label.GetUnboundedStringWidth and b.label:GetUnboundedStringWidth()) or b.label:GetStringWidth() or 0
      b.label:SetWidth(math.max(1, math.min(room, natural)))
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", underHead and INDENT or 0, -y)
      b:SetWidth(rowW)
      b:SetSelected(i == selIndex)
      b:Show()
      y = y + 20 + SPACE + (row.gap or 0)
    end
  end
  for i = nh + 1, #headers do headers[i]:Hide() end
  for i = nl + 1, #lines do lines[i]:Hide() end
  y = y + PAD
  W.child:SetHeight(math.max(1, y))
  -- a shorter list: don't stay scrolled past its end; another tab: from the top
  local max = math.max(0, y - (W.scroll:GetHeight() or 0))
  if lastView ~= view then lastView = view; W.scroll:SetVerticalScroll(0)
  elseif W.scroll:GetVerticalScroll() > max then W.scroll:SetVerticalScroll(max) end

  local progress = view == "missing" and rows.completion
  W.recipeCompletion:SetText(progress or "")
  W.recipeCompletion:SetShown(progress and true or false)
  if progress then W.scroll:SetPoint("TOPLEFT", 8, -54) end
  W.empty:SetText(emptyText or "")
  W.empty:SetShown(#rows == (rows.pinned or 0))
  W.empty:SetPoint("TOP", 0, -60 - 21 * (rows.pinned or 0)) -- (below an extension's pinned rows)
  W.alt2:Hide()
  W.altCheck:Hide()
  W.farmMaterials:Hide()
  W.farmMaterials.go = nil
  W.needsReagents = false
  if rows.fdetail then
    -- the fishing guide: its own detail, selection or not
    setDetailShown(true)
    W.note:SetText("")
    W.create:Hide()
    guideDetail(rows.fdetail, rows.sum)
  elseif rows.gather and selIndex then
    setDetailShown(true)
    W.note:SetText("")
    W.create:Hide()
    guideDetail(gatherDetail(key, rank, rows[selIndex]))
  else
    hideGuide()
    if selIndex then
      setDetailShown(true)
      W.note:SetText("")
      W.map:Hide()
      W.map:SetEnabled(true)
      W.create:Hide()
      W.alt:Hide()
      W.stats:SetText("")
      W.search.lockKey = nil
      local row = rows[selIndex]
      if row.ext then
        -- (an extension's row: its detail in the guide's rows, else nothing)
        local ok, d = pcall(row.ext.detail, key, rank, row)
        if ok and d then guideDetail(d, d.sum) else setDetailShown(false) end
      else
        detail[view](key, rank, row)
        if W.needsReagents and W.reagentsLabel:IsShown() then
          local farm = N.FarmAction(key, row)
          W.farmMaterials.go = farm
          W.farmMaterials:SetShown(farm ~= nil)
        end
      end
    else
      setDetailShown(false)
    end
  end
  placeBlock()
  layoutButtons()
end

-- Build the rows again (plans, prices, bags or filters changed), then draw
function N.Refresh()
  if view == "recipes" or not (page and page:IsVisible()) then return end
  local key, prof, browsing = pageKey()
  if not key then return end
  local rank = NW.ProfSkill(key)

  -- the rank bar and background follow the profession and your skill, not every redraw
  -- (Cooldowns and Characters are every character's: their own heading, no profession's bar)
  local wide = (view == "cooldowns" or view == "characters") and LABELS[view] or nil
  local now = key .. ":" .. tostring(rank) .. (browsing and ":b" or "") .. (wide or "")
  if shownFor ~= now then
    shownFor = now
    local info = not browsing and Professions and Professions.GetProfessionInfo and Professions.GetProfessionInfo()
    -- (Cooldowns and Characters: the selected tab names the page; the bar's slot stays empty)
    if W.bar then W.bar:SetShown(not wide) end
    -- the heading: the tab's name on Cooldowns and Characters; a browsed profession's name without a bar
    W.barText:SetShown((wide or (not W.bar and browsing)) and true or false)
    -- the dropdown where the bar's arrow can't be used
    W.picker:SetShown((wide or not W.arrow) and true or false)
    local rt = W.bar and W.bar.Rank and W.bar.Rank.Text
    if wide then
      W.barText:SetText(wide)
    elseif W.bar and browsing then
      -- a profession you're browsing: its own bar, empty and its name greyed when not learned
      local _, max = NW.ProfSkill(key)
      pcall(W.bar.Update, W.bar, { professionName = prof.name, skillLevel = rank or 0, maxSkillLevel = rank and (max or rank) or 0,
        skillModifier = 0, profession = "nw:" .. key })
      if rt then
        local c = rank and S.text or S.disabled
        if not rank then rt:SetText(prof.name) end
        rt:SetTextColor(c[1], c[2], c[3])
      end
    elseif browsing then
      W.barText:SetText(("%s  " .. HEX.dim .. "%s|r"):format(prof.name, rank and ("%d"):format(rank) or "Not learned"))
    elseif W.bar and W.bar.Update and info then
      pcall(W.bar.Update, W.bar, info)
      if rt then rt:SetTextColor(S.text[1], S.text[2], S.text[3]) end
    end
    if W.bar and W.bar.ExpansionDropdownButton and not wide then W.bar.ExpansionDropdownButton:Show() end
    local bgAtlas = info and Professions.GetProfessionBackgroundAtlas and Professions.GetProfessionBackgroundAtlas(info)
    if not (bgAtlas and UI.SetAtlas(W.detBg, bgAtlas)) then UI.ProfessionBackground(W.detBg) end
  elseif not browsing and not wide and W.bar and W.bar.Update and Professions and Professions.GetProfessionInfo then
    -- the bar's numbers on every redraw: a new rank (Artisan: 225 becomes 300) changes its
    -- maximum while your skill stays the same
    local info = Professions.GetProfessionInfo()
    if info then pcall(W.bar.Update, W.bar, info) end
  end
  if W.picker then W.picker:Refresh() end

  if not viewOK(key, view) then view = "leveling" end
  if holder.layout then holder.layout(key) end
  local cookLeveling = key == "cooking" and (view == "leveling" or COOK_MODES[view] ~= nil)
  local guide = (key == "fishing" and view == "leveling") or COOK_MODES[view] ~= nil
  local gather = view == "leveling" and isGather(key)
  local ck = guide and ("f:" .. view) or gather and "g:leveling" or view
  W.cookMode:SetShown(cookLeveling)
  if cookLeveling then W.cookMode:Refresh() end
  controls.leveling[1]:SetPoint("TOPLEFT", 13, cookLeveling and -36 or -6)
  controls.leveling[2]:SetPoint("TOPRIGHT", -8, cookLeveling and -39 or -9)
  searchBox:SetPoint("TOPLEFT", 13, cookLeveling and -38 or -8)
  for v, list in pairs(controls) do
    if v ~= ck then for _, c in ipairs(list) do c:Hide() end end
  end
  for _, c in ipairs(controls[ck] or {}) do
    c:Show()
    if c.Refresh then c:Refresh() end
  end
  local searching = view == "missing" or view == "profit" or (guide and (view == "finder" or view == "journal"))
  searchBox:SetShown(searching)
  if searching then searchBox:SetPoint("RIGHT", controls[ck][1], "LEFT", -4, 0) end
  -- no controls on this tab: the list starts at the top
  local listTop = (searching or #(controls[ck] or {}) > 0) and -35 or -8
  W.scroll:SetPoint("TOPLEFT", 8, listTop - (cookLeveling and 30 or 0))

  -- prices of what this profession makes are its own plan's (made, not bought): set them before
  -- every page, whichever profession another tab or window planned last (Engine keeps one at a time)
  if not guide and not gather and NW.RECIPES[key] and NW.BuildPlan then
    local r1 = rank or 1
    local to = target(key, r1)
    if r1 < to then pcall(NW.BuildPlan, key, r1, to) end
  end
  if guide then
    rows, emptyText = fishDrive(view)
  elseif gather then
    rows, emptyText = build.gather(key, rank)
    rows.gather = true
  else
    rows, emptyText = build[view](key, rank)
    -- Enchanting's Profit tab is the disenchanting ledger alone: its crafts aren't sold for profit
    if view == "profit" and key == "enchanting" then rows, emptyText = {}, nil end
    -- extensions' rows (N.extensions) on top of the list
    for _, ext in ipairs(N.extensions[view] or {}) do
      local ok, extra = pcall(ext.rows, key, rank, { search = search, browsing = browsing })
      if ok and type(extra) == "table" then
        for i = #extra, 1, -1 do extra[i].ext = ext; table.insert(rows, 1, extra[i]) end
        rows.pinned = (rows.pinned or 0) + #extra
      end
    end
  end
  N.Render()
end

-- the fishing guide's own buttons redraw it: redraw here too (never from inside a redraw)
local fishQueued
fishRefresh = function()
  if fishQueued or not (page and page:IsVisible()) then return end
  if not (COOK_MODES[view] or (view == "leveling" and pageKey() == "fishing")) then return end
  fishQueued = true
  C_Timer.After(0, function() fishQueued = false; N.Refresh() end)
end

function N.FishJournalChanged()
  if view == "journal" then fishRefresh() end
end

------------------------------------------------------------------------
-- Controls on top of the list
------------------------------------------------------------------------
-- A game dropdown button whose menu is built by gen(root); text() is its label.
-- isDefault() / reset(): a filter's red reset X shows while it isn't at its defaults (the
-- filter template's ResetButton, MenuTemplates.lua:905-967)
local function menuButton(parent, w, filterStyle, text, gen, isDefault, reset)
  local b = UI.TryTemplate("DropdownButton", nil, parent, filterStyle and "WowStyle1FilterDropdownTemplate" or "WowStyle1DropdownTemplate")
  if not (b and b.SetupMenu) then
    if b then b:Hide() end
    -- no dropdown template: a plain button that opens the same menu at the mouse (the context
    -- menu needs no template); without the Menu API at all it can only show its text
    b = UI.Button(parent, text(), w, function(self)
      if MenuUtil and MenuUtil.CreateContextMenu then MenuUtil.CreateContextMenu(self, function(_, root) pcall(gen, root) end) end
    end, 22)
    b.nwMenu = true
    function b:Refresh() self:SetText(text()) end
    return b
  end
  -- (the filter style keeps its own size: 18 high, as wide as its text plus 60, as the recipe list's Filter)
  if not filterStyle then b:SetSize(w, 25) end
  if filterStyle and isDefault and b.SetIsDefaultCallback and b.SetDefaultCallback then
    b:SetIsDefaultCallback(function() local ok, v = pcall(isDefault); return not ok or v and true or false end)
    b:SetDefaultCallback(function() reset(); N.Refresh() end)
  end
  local built
  function b:Refresh()
    if not built then
      built = true
      self:SetupMenu(function(_, root) pcall(gen, root) end)
    end
    if self.OverrideText then pcall(self.OverrideText, self, text())
    elseif filterStyle and self.SetText then pcall(self.SetText, self, text())
    elseif self.Text then self.Text:SetText(text()) end
    if self.ValidateResetState then pcall(self.ValidateResetState, self) end
  end
  return b
end

local function changed() NW.InvalidatePlans(); N.Refresh() end

local function buildControls(list)
  -- Leveling: Level to, and the plan's options
  local levelTo = menuButton(list, 150, false, function()
    local key = pageKey()
    return ("Level to %d"):format(key and target(key, NW.ProfSkill(key)) or 300)
  end, function(root)
    local key = pageKey()
    if not key then return end
    local rank = NW.ProfSkill(key) or 0
    local function set(v)
      st().planTarget = st().planTarget or {}
      st().planTarget[key] = v < 300 and v or nil
      N.Refresh()
    end
    local cur, listed = target(key, rank), false
    for _, rk in ipairs(NW.RANKS) do
      if rk.cap > rank then
        if rk.cap == cur then listed = true end
        root:CreateRadio(tostring(rk.cap), function() return target(key, rank) == rk.cap end, function() set(rk.cap) end)
      end
    end
    -- your own number, shown while it's the target
    if not listed then root:CreateRadio(tostring(cur), function() return target(key, rank) == cur end, function() set(cur) end) end
    root:CreateDivider()
    root:CreateButton("Custom", function()
      if not (StaticPopupDialogs and StaticPopup_Show) then return end
      local function box(self) return self.EditBox or self.editBox or (self.GetEditBox and self:GetEditBox()) end
      local function accept(self)
        local n = tonumber(box(self):GetText())
        if n then set(math.max(rank + 1, math.min(300, math.floor(n)))) end
      end
      StaticPopupDialogs.NODEWALKER_LEVEL_TO = {
        text = ("Level to (%d - 300)"):format(rank + 1), button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel",
        hasEditBox = true, maxLetters = 3, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        OnShow = function(self)
          local e = box(self)
          if e then
            if e.SetNumeric then e:SetNumeric(true) end
            e:SetText(tostring(target(key, rank)))
            e:HighlightText()
            e:SetFocus()
          end
        end,
        OnAccept = accept,
        EditBoxOnEnterPressed = function(e) local d = e:GetParent(); accept(d); d:Hide() end,
        EditBoxOnEscapePressed = function(e) e:GetParent():Hide() end,
      }
      StaticPopup_Show("NODEWALKER_LEVEL_TO")
    end)
  end)
  levelTo:SetPoint("TOPLEFT", 13, -6) -- (its text on the search box's line)
  local planOpts = menuButton(list, 100, true, function() return "Options" end, function(root)
    local key = pageKey()
    root:CreateTitle("Strategy")
    -- Guide: the leveling guide's route (settings.planMode); the others are the price planner's
    local function guided() return NW.PlanMode(key) == "guide" end
    if key and NW.ROUTES and NW.ROUTES[key] then
      root:CreateRadio("Guide", guided, function() st().planStrategy = nil; NW.SetPlanMode("guide"); changed() end)
    end
    for _, o in ipairs({ { false, "Cheapest" }, { "crafts", "Fewest crafts" }, { "known", "Known recipes" }, { "gather", "Gathering first" } }) do
      root:CreateRadio(o[2], function() return not guided() and (st().planStrategy or false) == o[1] end,
        function() st().planStrategy = o[1] or nil; NW.SetPlanMode("cheapest"); changed() end)
    end
    if key == "cooking" then
      root:CreateTitle("Ingredients")
      for _, o in ipairs({ { false, "All ingredients" }, { "fish", "Fish recipes" }, { "nofish", "No fish" } }) do
        root:CreateRadio(o[2], function() return (st().cookSource or false) == o[1] end, function() st().cookSource = o[1] or nil; changed() end)
      end
    else
      root:CreateTitle("Crafted items")
      for _, o in ipairs({ { false, "Keep crafted items" }, { true, "Resell crafted items" }, { "de", "Disenchant them" } }) do
        root:CreateRadio(o[2], function() return (st().planSellBack or false) == o[1] end, function() st().planSellBack = o[1]; changed() end)
      end
    end
    -- spare crafts against bad luck: enough to buy once, or fewer (cheaper, more often short)
    root:CreateTitle("Spares")
    for _, o in ipairs({ { false, "Buy once: extra spares", "About 1 plan in 250 runs short." },
      { "few", "Fewer spares", "Cheaper. About 1 plan in 5 runs short." } }) do
      local d = root:CreateRadio(o[2], function() return (st().planSpares or false) == o[1] end,
        function() st().planSpares = o[1] or nil; NW.InvalidatePlans("bags"); N.Refresh() end)
      if d and d.SetTooltip then
        d:SetTooltip(function(tt) tt:SetText(o[2], 1, 1, 1) tt:AddLine(o[3], S.gold[1], S.gold[2], S.gold[3], true) end)
      end
    end
    root:CreateDivider()
    root:CreateCheckbox("Include purchasable recipes", function() return st().planRecipeItems end, function() st().planRecipeItems = not st().planRecipeItems; changed() end)
    root:CreateCheckbox("Merchant's Favor recipes", function() return st().planFavor end, function() st().planFavor = not st().planFavor; changed() end)
    root:CreateCheckbox("Use what's in my bags", function() return st().planUseBags ~= false end, function() st().planUseBags = st().planUseBags == false; changed() end)
    -- a recipe you can't get (none on the auction house): out of the plan, until you put it back
    local cur = N.curRecipe
    local skippedNow = key and NW.SkippedRecipes and NW.SkippedRecipes(key) or {}
    local cp = N.curPrep
    local hid = key and NW.charDB.prepSkip and NW.charDB.prepSkip[key] or {}
    if (not context() and ((cur and key) or cp)) or #skippedNow > 0 or next(hid) then
      root:CreateDivider()
      -- a "make first" row you don't want (you'll buy them, or have them elsewhere): off the list
      if cp and key and not context() then
        root:CreateButton(("Skip %s x%d"):format(cp.prep.recipe.name, cp.prep.crafts), function()
          NW.charDB.prepSkip = NW.charDB.prepSkip or {}
          NW.charDB.prepSkip[key] = NW.charDB.prepSkip[key] or {}
          NW.charDB.prepSkip[key][cp.prepId] = true
          N.curPrep = nil
          sel.leveling = nil
          N.Refresh()
        end)
      end
      for pid in pairs(hid) do
        local a, b = pid:match("^(.-)>(.*)$")
        root:CreateCheckbox(("Skipped: %s (%s)"):format(b or pid, a or ""), function() return true end, function() hid[pid] = nil; N.Refresh() end)
      end
      if cur and key and not context() then
        root:CreateButton(("Skip %s"):format(cur.name), function() NW.SkipRecipe(key, cur.name, true); sel.leveling = nil; N.Refresh() end)
      end
      for _, name in ipairs(skippedNow) do
        root:CreateCheckbox(("Skipped: %s"):format(name), function() return true end, function() NW.SkipRecipe(key, name, false); N.Refresh() end)
      end
    end
    root:CreateDivider()
    -- a draft follows prices; Lock plan keeps it as it is (as buying from it would)
    local ks, ki = "none", nil
    if key and NW.KitState then ks, ki = NW.KitState(key) end
    if ks == "draft" and not (ki and ki.waiting) and NW.LockPlan then
      root:CreateButton("Lock plan", function() if NW.LockPlan(key) then N.Refresh() end end)
    end
    root:CreateButton("Re-plan at today's prices", function() if key then NW.RebuildKit(key) end; changed() end)
  end)
  planOpts:SetPoint("TOPRIGHT", -8, -9)
  controls.leveling = { levelTo, planOpts }

  W.cookMode = menuButton(list, 210, false, function() return COOK_MODES[view] or "Cooking plan" end, function(root)
    for _, mode in ipairs({ "leveling", "combined", "finder", "journal" }) do
      root:CreateRadio(COOK_MODES[mode] or "Cooking plan", function() return view == mode end, function() N.SetView(mode) end)
    end
  end)
  W.cookMode:SetPoint("TOPLEFT", 13, -6)

  -- Fishing Leveling and the fishing tools inside Cooking Leveling.
  local function fcfg() return NW.FISHING.cfg() end
  local function fishTitle(text)
    local f = CreateFrame("Frame", nil, list)
    f:SetPoint("TOPLEFT", 13, -6)
    f:SetSize(170, 25)
    local t = fs(f, "GameFontNormal")
    t:SetPoint("LEFT", 4, 0)
    t:SetText(text)
    return f
  end
  local function radios(root, title, opts, get, set)
    root:CreateTitle(title)
    for _, o in ipairs(opts) do
      root:CreateRadio(o[2], function() return get() == o[1] end, function() set(o[1]); N.Refresh() end)
    end
  end
  local fishTools = menuButton(list, 100, true, function() return "Tools" end, function(root)
    root:CreateCheckbox("Fishing HUD", function() return st().fishHud end, function() if NW.ToggleFishHUD then NW.ToggleFishHUD() end end)
  end)
  fishTools:SetPoint("TOPRIGHT", -8, -9)
  controls["f:leveling"] = { fishTitle("Where to fish"), fishTools }
  local finderFilter = menuButton(list, 90, true, function() return FILTER or "Filter" end, function(root)
    root:CreateCheckbox("Catchable now", function() return fcfg().fNow end, function() fcfg().fNow = not fcfg().fNow or nil; N.Refresh() end)
    root:CreateCheckbox("Used in Cooking", function() return fcfg().fCook end, function() fcfg().fCook = not fcfg().fCook or nil; N.Refresh() end)
    root:CreateCheckbox("In my Fishing + Cooking plan", function() return fcfg().fPlan end, function() fcfg().fPlan = not fcfg().fPlan or nil; N.Refresh() end)
  end, function() local c = fcfg(); return not (c.fNow or c.fCook or c.fPlan) end,
  function() local c = fcfg(); c.fNow, c.fCook, c.fPlan = nil, nil, nil end)
  finderFilter:SetPoint("TOPRIGHT", -8, -39)
  controls["f:finder"] = { finderFilter }
  local journalFilter = menuButton(list, 90, true, function() return FILTER or "Filter" end, function(root)
    radios(root, "Show", { { "fish", "Collection" }, { "zones", "Zones" }, { "sessions", "Sessions" } },
      function() return fcfg().jView or "fish" end, function(v) fcfg().jView = v; NW.FISHING.sel = nil end)
    radios(root, "Characters", { { "char", "This character" }, { "all", "All characters" } },
      function() return fcfg().jScope or "char" end, function(v) fcfg().jScope = v end)
    radios(root, "Sort by", { { "n", "Most caught" }, { "name", "Name" }, { "first", "First caught" }, { "last", "Latest" },
      { "value", "Value" }, { "cook", "Cooking uses" } }, function() return fcfg().jSort or "n" end, function(v) fcfg().jSort = v end)
  end, function() local c = fcfg(); return (c.jView or "fish") == "fish" and (c.jScope or "char") == "char" and (c.jSort or "n") == "n" end,
  function() local c = fcfg(); c.jView, c.jScope, c.jSort = nil, nil, nil; NW.FISHING.sel = nil end)
  journalFilter:SetPoint("TOPRIGHT", -8, -39)
  controls["f:journal"] = { journalFilter }
  local caps = { { 75, "75" }, { 150, "150" }, { 225, "225" }, { 300, "300" } }
  local comboOpts = menuButton(list, 100, true, function() return "Options" end, function(root)
    radios(root, "Fishing to", caps, function() return fcfg().fishTo or 300 end, function(v) fcfg().fishTo = v end)
    radios(root, "Cooking to", caps, function() return fcfg().cookTo or 300 end, function(v) fcfg().cookTo = v end)
    radios(root, "Fish", { { false, "Catch them" }, { true, "Catch or buy" } },
      function() return fcfg().buyFish or false end, function(v) fcfg().buyFish = v or nil end)
    root:CreateDivider()
    root:CreateCheckbox("Non-fish recipes", function() return fcfg().nonFish end, function() fcfg().nonFish = not fcfg().nonFish or nil; N.Refresh() end)
    root:CreateCheckbox("Recipes to buy", function() return not fcfg().noRecipes end, function() fcfg().noRecipes = not fcfg().noRecipes or nil; N.Refresh() end)
    root:CreateCheckbox("Vendor supplies", function() return not fcfg().noVendor end, function() fcfg().noVendor = not fcfg().noVendor or nil; N.Refresh() end)
  end)
  comboOpts:SetPoint("TOPRIGHT", -8, -39)
  controls["f:combined"] = { comboOpts }

  -- Missing and Profit: the recipe list's search box and Filter button
  local function setSources(fn)
    local t = {}
    for _, o in ipairs(MISSING_FILTER) do t[o[1]] = fn(o[1]) end
    st().missingShow = t
    N.Refresh()
  end
  local missingFilter = menuButton(list, 90, true, function() return FILTER or "Filter" end, function(root)
    local sub = root:CreateButton(SOURCES or "Sources")
    sub:CreateButton(CHECK_ALL or "Check All", function() setSources(function() return true end); return MenuResponse and MenuResponse.Refresh end)
    sub:CreateButton(UNCHECK_ALL or "Uncheck All", function() setSources(function() return false end); return MenuResponse and MenuResponse.Refresh end)
    for _, o in ipairs(MISSING_FILTER) do
      sub:CreateCheckbox(o[2], function() return sourceShown(o[1]) end, function()
        local on = sourceShown(o[1])
        setSources(function(k) if k == o[1] then return not on end return sourceShown(k) end)
      end)
    end
  end, sourcesDefault, function() st().missingShow = nil end)
  missingFilter:SetPoint("TOPRIGHT", -8, -9)
  local profitFilter = menuButton(list, 90, true, function() return FILTER or "Filter" end, function(root)
    root:CreateTitle("Sort by")
    for _, o in ipairs(SORTS) do
      root:CreateRadio(o[2], function() return (st().profitSort or "profit") == o[1] end, function() st().profitSort = o[1]; N.Refresh() end)
    end
    root:CreateTitle("Profit at least")
    for _, o in ipairs(MINS) do
      root:CreateRadio(o[2], function() return (st().profitMin or 1000) == o[1] end, function() st().profitMin = o[1]; N.Refresh() end)
    end
    root:CreateDivider()
    root:CreateCheckbox(CRAFT_IS_MAKEABLE or "Have materials", function() return st().profitHaveMats end, function() st().profitHaveMats = not st().profitHaveMats or nil; N.Refresh() end)
    root:CreateCheckbox("Complete prices only", function() return st().profitComplete end, function() st().profitComplete = not st().profitComplete or nil; N.Refresh() end)
    root:CreateCheckbox("10% return or more", function() return st().profitMinRoi end, function() st().profitMinRoi = not st().profitMinRoi or nil; N.Refresh() end)
    root:CreateCheckbox("Recent prices only", function() return st().profitFresh end, function() st().profitFresh = not st().profitFresh or nil; N.Refresh() end)
  end, function()
    local s = st()
    return (s.profitSort or "profit") == "profit" and (s.profitMin or 1000) == 1000 and not s.profitHaveMats
      and not s.profitComplete and not s.profitMinRoi and not s.profitFresh
  end, function()
    local s = st()
    s.profitSort, s.profitMin, s.profitHaveMats, s.profitComplete, s.profitMinRoi, s.profitFresh = nil, nil, nil, nil, nil, nil
  end)
  profitFilter:SetPoint("TOPRIGHT", -8, -9)
  controls.missing = { missingFilter }
  controls.profit = { profitFilter }

  searchBox = UI.EditBox(list, 10, 20, true)
  searchBox:SetPoint("TOPLEFT", 13, -8)
  searchBox:SetPoint("RIGHT", missingFilter, "LEFT", -4, 0)
  -- typing: one rebuild a moment after the last key
  local typing
  searchBox:HookScript("OnTextChanged", function(self)
    local raw = strtrim(self:GetText() or "")
    local t = raw:lower()
    if t == search then return end
    search = t
    local F = NW.FISHING
    if F then F.search, F.jq = raw, t end
    if typing then return end
    typing = true
    C_Timer.After(0.25, function() typing = false; N.Refresh() end)
  end)
  searchBox:Hide()
end

------------------------------------------------------------------------
-- Build (once, when the game's window exists)
------------------------------------------------------------------------
local function buildPage()
  page = CreateFrame("Frame", nil, frame)
  page:SetAllPoints()
  page:SetFrameLevel(frame.CraftingPage:GetFrameLevel())
  page:Hide()
  -- the recipe page's own background (a child of CraftingPage, so it goes when that page hides)
  local pageBg = page:CreateTexture(nil, "BACKGROUND", nil, -3)
  if UI.SetAtlas(pageBg, "Profession-Background-Template2", true) then pageBg:SetPoint("TOPLEFT", 3, -21) else pageBg:Hide() end

  -- the rank bar, where the recipe page has it
  local bar = UI.TryTemplate("Frame", nil, page, "ProfessionsRankBarTemplate")
  if bar and bar.Update then
    bar.ownerManagesEvents = true
    bar:SetFrameStrata("HIGH")
    bar:SetPoint("TOPLEFT", 110, -40) -- (where the recipe page has it)
    if bar.Rank then bar.Rank:SetFrameLevel(bar:GetFrameLevel() + 5) end
    W.bar = bar
  elseif bar then
    bar:Hide()
  end

  -- a profession you're browsing has no bar: its name instead
  W.barText = fs(page, font("GameFontHighlightLarge", "GameFontHighlight"))
  W.barText:SetPoint("TOPLEFT", 110, -42)
  W.barText:Hide()

  -- Every profession, two clicks away on every Nodewalker tab: the rank bar's own arrow menu (the
  -- recipe page's skill-line menu: the profession's name as its title, a radio each with
  -- "skill/max" at the right, 250 wide) lists every other profession, learned or not (your learned
  -- crafting ones are also the window's side tabs). Where the bar isn't shown (Cooldowns,
  -- Characters) or the client lacks its arrow, a dropdown at the top right lists them all.
  local function pickerMenu(root, rich)
    local cur, curP = pageKey()
    local open = tradeKey()
    local wide = view == "cooldowns" or view == "characters"
    local function pick(p, rank)
      -- (Cooldowns and Characters are every profession's: a profession picked there opens its Leveling)
      if wide then view = "leveling" end
      if p.key == open then browse = nil; resync()
      elseif rank and not isGather(p.key) and N.Open(p.key, view) then browse = nil
      else
        -- one you can't open (not learned, gathering): its pages all the same
        browse = p.key
        if NW.db then st().profSelected = p.key end
        sel[view] = nil
        resync()
      end
    end
    local function listed(p)
      if not rich then return true end
      return p.key ~= cur
    end
    local function add(p)
      local rank, max = NW.ProfSkill(p.key)
      local label = ("|T%s:16:16:0:0:64:64:5:59:5:59|t %s"):format(tostring(p.icon or "Interface\\Icons\\INV_Misc_QuestionMark"), p.name)
      local right = rank and ("%d/%d"):format(rank, max or rank) or "Not learned"
      if not rich then label = label .. "  " .. (rank and ("|cffffffff%d|r"):format(rank) or HEX.dim .. "Not learned|r") end
      local r = root:CreateRadio(label, function() return pageKey() == p.key end, function() pick(p, rank) end)
      if rich and r and r.AddInitializer then
        r:AddInitializer(function(frame)
          if frame.fontString then pcall(frame.fontString.SetFontObject, frame.fontString, "GameFontHighlightOutline") end
          local f2 = frame.AttachFontString and frame:AttachFontString()
          if not f2 then return end
          f2:SetHeight(20)
          f2:SetPoint("RIGHT")
          f2:SetFontObject("GameFontHighlightOutline")
          if f2.SetTextToFit then f2:SetTextToFit(right) else f2:SetText(right) end
          local c = rank and S.text or S.disabled
          f2:SetTextColor(c[1], c[2], c[3])
        end)
      end
    end
    if rich then
      local t = root:CreateTitle(curP and curP.name or (TRADE_SKILLS or "Professions"))
      if t and t.AddInitializer then
        t:AddInitializer(function(frame)
          local f = frame.fontString
          if not f then return end
          f:SetPoint("RIGHT")
          f:SetPoint("LEFT")
          f:SetFontObject("GameFontNormal")
          f:SetJustifyH("CENTER")
        end)
      end
      if root.SetMinimumWidth then root:SetMinimumWidth(250) end
    end
    local groups = {
      { TRADE_SKILLS or "Professions", function(p) return p.kind == "craft" and not p.secondary end },
      { "Secondary", function(p) return p.kind == "craft" and p.secondary end },
      { "Gathering", function(p) return p.kind ~= "craft" end },
    }
    for _, g in ipairs(groups) do
      local any = false
      for _, p in ipairs(NW.PROFS) do if g[2](p) and listed(p) then any = true end end
      if any then
        root:CreateTitle(g[1])
        for _, p in ipairs(NW.PROFS) do if g[2](p) and listed(p) then add(p) end end
      end
    end
  end
  local arrow = W.bar and W.bar.ExpansionDropdownButton
  if arrow and arrow.SetupMenu then
    -- (replaces the game's skill-line menu, which hides the arrow when there's one skill line)
    arrow:SetupMenu(function(_, root) pcall(pickerMenu, root, true) end)
    arrow:Show()
    arrow.nwPicker = true
    W.arrow = arrow
  elseif arrow then
    arrow:Hide()
  end
  -- the dropdown at the top right: where the bar's arrow isn't (no arrow; Cooldowns, Characters)
  W.picker = menuButton(page, 148, false, function()
    local _, p = pageKey()
    if view == "cooldowns" or view == "characters" or not p then return TRADE_SKILLS or "Professions" end
    return p.name
  end, function(root) pickerMenu(root, false) end)
  W.picker:SetPoint("TOPRIGHT", -10, -37)
  W.picker.nwPicker = true

  -- the list, the recipe list's size and art
  local list = CreateFrame("Frame", nil, page)
  list:SetPoint("TOPLEFT", 5, -72)
  list:SetPoint("BOTTOMLEFT", 5, 5)
  list:SetWidth(304)
  local lbg = list:CreateTexture(nil, "BACKGROUND")
  lbg:SetAllPoints()
  if not UI.SetAtlas(lbg, "Professions-background-summarylist") then lbg:SetColorTexture(unpack(S.sunk)) end
  W.empty = fs(list, "GameFontNormal", "CENTER")
  W.empty:SetPoint("TOP", 0, -60)
  W.empty:SetWidth(240)
  W.empty:SetWordWrap(true)
  W.empty:Hide()
  W.recipeCompletion = fs(list, "GameFontHighlightSmall")
  W.recipeCompletion:SetPoint("TOPLEFT", 13, -34)
  W.recipeCompletion:Hide()

  local scroll = CreateFrame("ScrollFrame", nil, list)
  scroll:SetPoint("TOPLEFT", 8, -35)
  scroll:SetPoint("BOTTOMRIGHT", -20, 5)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(276, 1)
  scroll:SetScrollChild(child)
  W.child, W.scroll = child, scroll
  -- the mouse wheel (the game's scroll bar doesn't add one to a plain scroll frame)
  -- (a step of one entry: a list row and its spacing, a reagent row)
  local function wheelBy(step)
    return function(self, d)
      local c = self:GetScrollChild()
      local max = math.max(0, c:GetHeight() - self:GetHeight())
      self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - d * step)))
    end
  end
  local lbar = UI.ScrollBar(scroll, 0)
  if lbar and lbar.SetHideIfUnscrollable then lbar:SetHideIfUnscrollable(true) end
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", wheelBy(21))
  buildControls(list)

  -- the details, where the recipe page has the recipe
  local det = CreateFrame("Frame", nil, page)
  W.det = det
  det:SetPoint("TOPLEFT", list, "TOPRIGHT", 2, 0)
  det:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -6, 38)
  W.detBg = det:CreateTexture(nil, "BACKGROUND")
  W.detBg:SetAllPoints()
  local border = det:CreateTexture(nil, "BORDER")
  border:SetAllPoints()
  if not UI.SetAtlas(border, "common-insideframe") then border:Hide() end

  -- the recipe page's output button (a round item button; Camelot draws its icon 53x53),
  -- else a plain square
  local icon = UI.TryTemplate("Button", nil, det, "ProfessionsOutputButtonTemplate")
  if icon and icon.Icon then
    icon.game = true
    icon.tex = icon.Icon
    icon.Icon:SetSize(53, 53)
  else
    if icon then icon:Hide() end
    icon = CreateFrame("Button", nil, det)
    icon:SetSize(53, 53)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
  end
  icon:SetPoint("TOPLEFT", 28, -33)
  icon:SetScript("OnEnter", function(self)
    if not (self.item or self.spell) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.item and GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.item)
    elseif self.spell and GameTooltip.SetSpellByID then GameTooltip:SetSpellByID(self.spell) end
    GameTooltip:Show()
  end)
  icon:SetScript("OnLeave", GameTooltip_Hide)
  icon:SetScript("OnClick", function(self)
    local link = self.item and select(2, NW.ItemInfo(self.item))
    if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
  end)
  W.icon = icon
  -- the title: the recipe page's OutputText (GameFontHighlightMed2, LEFT of the icon's RIGHT +14,+17, 225 wide)
  W.name = fs(det, font("GameFontHighlightMed2", "GameFontHighlightMedium"))
  W.name:SetPoint("LEFT", icon, "RIGHT", 14, 17)
  W.name:SetWidth(TITLE_W)
  W.name:SetWordWrap(true)
  W.name:SetJustifyV("TOP")
  if W.name.SetMaxLines then W.name:SetMaxLines(2) end
  -- the line under it: the recipe page's RequiredTools (GameFontHighlightSmall2, 3 under the title)
  W.sub = fs(det, font("GameFontHighlightSmall2", "GameFontHighlightSmall"))
  W.sub:SetPoint("TOPLEFT", W.name, "BOTTOMLEFT", 0, -3)
  W.sub:SetPoint("RIGHT", det, "RIGHT", -24, 0)
  W.sub:SetWordWrap(true)
  W.sub:SetJustifyV("TOP")
  W.cd = fs(det, font("GameFontRedSmall", "GameFontHighlightSmall"))
  W.cd:SetPoint("TOPLEFT", W.sub, "BOTTOMLEFT", 0, -4)
  W.cd:Hide()
  -- the note (where the recipe comes from, Keep N for ...): as wide as the sub line, wrapping
  W.note = fs(det, "GameFontNormal")
  W.note:SetPoint("TOPLEFT", W.sub, "BOTTOMLEFT", 0, -4)
  W.note:SetPoint("RIGHT", det, "RIGHT", -24, 0)
  W.note:SetWordWrap(true)
  W.note:SetJustifyV("TOP")

  -- the reagents' label: the recipe page's container label (GameFontNormalSmall)
  W.reagentsLabel = fs(det, "GameFontNormalSmall")
  W.reagentsLabel:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -24)
  W.farmMaterials = UI.Button(det, "Farm materials", 116, function()
    if W.farmMaterials.go then W.farmMaterials.go() end
  end, 20)
  W.farmMaterials:SetPoint("LEFT", W.reagentsLabel, "RIGHT", 12, 0)
  UI.Tip(W.farmMaterials, "Farm missing materials", "Track missing reagents and open Item Finder to choose a source.")
  W.farmMaterials:Hide()
  -- the materials scroll between the label and the totals
  W.reagents = {}
  local rscroll = CreateFrame("ScrollFrame", nil, det)
  rscroll:SetPoint("TOPLEFT", W.reagentsLabel, "BOTTOMLEFT", 0, -8)
  rscroll:SetPoint("BOTTOMRIGHT", det, "BOTTOMRIGHT", -34, 64)
  local rchild = CreateFrame("Frame", nil, rscroll)
  rchild:SetSize(10, 1)
  rscroll:SetScrollChild(rchild)
  rscroll:SetScript("OnSizeChanged", function(self, w) rchild:SetWidth(w) end)
  W.rscroll, W.rchild = rscroll, rchild
  local rbar = UI.ScrollBar(rscroll, 6)
  if rbar and rbar.SetHideIfUnscrollable then rbar:SetHideIfUnscrollable(true) end
  rscroll:EnableMouseWheel(true)
  rscroll:SetScript("OnMouseWheel", wheelBy(38))
  -- totals: one line each, bottom up, wrapping inside the panel; the materials end above them
  -- (one font string per line: coins in multi-line text drift off their line)
  local statLines = {}
  for i = 1, 5 do
    local t = fs(det, "GameFontHighlight")
    -- (its natural size, as the reagent prices are: coins sit off the line in a sized, wrapping string)
    if i == 1 then t:SetPoint("BOTTOMLEFT", det, "BOTTOMLEFT", 28, 16) else t:SetPoint("BOTTOMLEFT", statLines[i - 1], "TOPLEFT", 0, 8) end
    statLines[i] = t
  end
  W.stats = { lines = statLines }
  function W.stats:SetText(text)
    local l = {}
    for x in (text or ""):gmatch("[^\n]+") do l[#l + 1] = x end
    local h = 0
    for i, t in ipairs(self.lines) do
      local v = l[#l - i + 1]
      -- one line unless it doesn't fit: coins sit above the text's line in wrapping text
      t:SetWordWrap(false)
      t:SetWidth(0)
      t:SetText(v or "")
      local room = (det:GetWidth() or 0) - 56
      -- (left of Save for alts when it's shown at the bottom right)
      local ac = W.altCheck
      if ac and ac:IsShown() then
        room = math.min(room, (det:GetWidth() or 0) - 28 - ((ac.Text:GetStringWidth() or 0) + 20 + (ac:GetWidth() or 26)) - 8)
      end
      if v and room > 0 and (t:GetStringWidth() or 0) > room then t:SetWordWrap(true); t:SetWidth(room) end
      if v then h = h + t:GetStringHeight() + 8 end
    end
    rscroll:SetPoint("BOTTOMRIGHT", det, "BOTTOMRIGHT", -34, 16 + math.max(h, 40) + 8)
  end
  function W.stats:SetShown(on) for _, t in ipairs(self.lines) do t:SetShown(on) end end

  -- the buttons, where the recipe page has Create
  local tmpl = "UIPanelButtonTemplate"
  if frame.CraftingPage.GetButtonTemplate then
    local ok, t = pcall(frame.CraftingPage.GetButtonTemplate, frame.CraftingPage)
    if ok and type(t) == "string" then tmpl = t end
  end
  local function bottomButton(text, w)
    local b = UI.TryTemplate("Button", nil, page, tmpl) or UI.Button(page, text, w)
    b:SetWidth(w)
    b:SetText(text)
    b:SetScript("OnClick", function(self) if self.go then self.go() end end)
    return b
  end
  W.create = bottomButton(CREATE_PROFESSION or "Create", 126)
  W.create:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -9, 7)
  W.search = bottomButton("Search AH", 104)
  W.search:SetPoint("RIGHT", W.create, "LEFT", -6, 0)
  W.search.go = function()
    -- searching for the Shopping list is shopping from it: the plan locks first
    local lk = W.search.lockKey
    if lk and NW.LockPlan and NW.LockPlan(lk) then N.Refresh() end
    if not (W.short and #W.short > 0 and NW.SearchAH(W.short)) then ahError() end
  end
  W.alt = bottomButton("Journal", 104)
  W.alt:SetPoint("RIGHT", W.create, "LEFT", -6, 0)
  W.alt:Hide()
  -- (three across must stay inside the detail panel: wider, the left one ran under the list)
  W.alt2 = bottomButton("", 104)
  W.alt2:SetPoint("RIGHT", W.alt, "LEFT", -6, 0)
  W.alt2:Hide()
  W.map = bottomButton("Show vendor", 126)
  W.map:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -9, 7)
  W.map:Hide()
  -- Save for alts: a check box at the details' bottom right, as the recipe page's Track Recipe
  -- (CheckboxWithLabelTemplate 26x26, light grey text, BOTTOMRIGHT -(text + 20), 11)
  local ALTS = "Save for alts"
  local ac = UI.TryTemplate("CheckButton", nil, det, "CheckboxWithLabelTemplate")
  if ac and ac.Text then
    ac:SetSize(26, 26)
    ac.Text:SetText(ALTS)
    ac.Text:SetTextColor(S.lightgray[1], S.lightgray[2], S.lightgray[3])
    ac:SetScript("OnClick", function(self)
      local kit = SOUNDKIT and (SOUNDKIT.UI_PROFESSION_TRACK_RECIPE_CHECKBOX or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
      if PlaySound and kit then PlaySound(kit) end
      if self.set then self.set(self:GetChecked() and true or false) end
    end)
    function ac:Refresh() self:SetChecked(self.get and self.get() and true or false) end
  else
    if ac then ac:Hide() end
    ac = UI.Check(det, ALTS, function() return ac.get and ac.get() end, function(v) if ac.set then ac.set(v) end end)
    ac.Text = ac.label
  end
  ac:ClearAllPoints()
  ac:SetPoint("BOTTOMRIGHT", det, "BOTTOMRIGHT", -((ac.Text:GetStringWidth() or 0) + 20), 11)
  ac:Hide()
  W.altCheck = ac

  -- right to left: the main one, then the others (laid out after each redraw)
  W.buttons = { W.create, W.map, W.search, W.alt, W.alt2 }
  -- a disabled Create says why (the template's own tooltip shows only while enabled)
  if W.create.SetMotionScriptsWhileDisabled then W.create:SetMotionScriptsWhileDisabled(true) end
  W.create:HookScript("OnEnter", function(self)
    if self:IsEnabled() or not self.reason then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.reason, S.red[1], S.red[2], S.red[3], 1, true)
    GameTooltip:Show()
  end)
  W.create:HookScript("OnLeave", GameTooltip_Hide)
  setDetailShown(false)

  page:SetScript("OnShow", N.Refresh)
  -- cooldown times count down while that tab is open
  page.t = 0
  page:SetScript("OnUpdate", function(self, el)
    if view ~= "cooldowns" then return end
    self.t = self.t + el
    if self.t >= 15 then self.t = 0; N.Refresh() end
  end)
end

local queued, syncedFor, openKey
local forcedFrom -- the tab you were on before a profession without it showed Leveling instead
local tradeView -- the tab to come back to after the overview
local function sync()
  queued = nil
  if not (frame and frame:IsShown()) then return end
  local book = bookHidden or (frame.BookPage and frame.BookPage:IsShown()) or false
  if book and not onBook then
    -- onto the overview: it shows first; the tabs under it open a profession's pages
    onBook, tradeView = true, view
    view = "recipes"
    openKey = nil
  elseif onBook and not book then
    onBook = false
    view = tradeView or view
  end
  local key = tradeKey()
  if not book and not key then
    holder:Hide()
    page:Hide()
    if not frame.CraftingPage:IsShown() then frame.CraftingPage:Show() end
    return
  end
  if wantView then view, wantView, forcedFrom = wantView, nil, nil end
  if not book and openKey ~= key then openKey = key; browse = nil end
  -- (the tabs are the shown profession's: the open one, or one being browsed)
  local pk = pageKey() or key
  -- a tab this profession lacks: Leveling, and back to the one you were on where it's there again
  if not viewOK(pk, view) then forcedFrom = forcedFrom or view; view = "leveling"
  elseif forcedFrom and view == "leveling" and viewOK(pk, forcedFrom) then view, forcedFrom = forcedFrom, nil end
  if holder.layout then holder.layout(pk) end
  holder:Show()
  if view ~= "recipes" then
    if book then
      if frame.BookPage:IsShown() then bookHidden = true; frame.BookPage:Hide() end
    end
    if frame.CraftingPage:IsShown() then frame.CraftingPage:Hide() end
    -- rebuild only for another profession or tab (the same one redraws on its own changes)
    local now = pk .. ":" .. view
    if not page:IsShown() then page:Show() elseif syncedFor ~= now then N.Refresh() end
    syncedFor = now
  else
    page:Hide()
    if book then
      if not frame.BookPage:IsShown() then bookHidden = false; frame.BookPage:Show() end
    elseif not frame.CraftingPage:IsShown() then frame.CraftingPage:Show() end
  end
  if PanelTemplates_SetTab and holder.numTabs then
    local tabView = COOK_MODES[view] and "leveling" or view
    for i, v in ipairs(VIEWS) do if v == tabView then PanelTemplates_SetTab(holder, i) end end
  end
end
resync = sync
local function queueSync()
  if queued then return end
  queued = true
  C_Timer.After(0, sync)
end

function N.SetView(v)
  forcedFrom = nil -- (a tab you pick yourself)
  if v == "recipes" and not onBook then browse = nil end -- (the game's page is always the open profession)
  view = v
  if NW.db and not onBook then st().nativeView = v end
  sync()
end

local function buildTabs()
  holder = CreateFrame("Frame", nil, frame)
  holder:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 22, 2)
  holder:SetSize(10, 32)
  local tabsByView = {}
  local prev
  for i, v in ipairs(VIEWS) do
    local label = v == "recipes" and (PROFESSIONS_RECIPES_TAB_NAME or "Recipes") or LABELS[v]
    local t = UI.TryTemplate("Button", nil, holder, "PanelTabButtonTemplate")
    local game = t and t.Text and t.LeftActive and PanelTemplates_TabResize
    if not game then
      if t then t:Hide() end
      t = UI.Button(holder, label, 90, nil, 24)
      holder.flat = true
    end
    t:SetID(i)
    t:SetText(label)
    if game then PanelTemplates_TabResize(t, 0, nil, 70) end
    if prev then t:SetPoint("TOPLEFT", prev, "TOPRIGHT", 1, 0) else t:SetPoint("TOPLEFT") end
    t:SetScript("OnClick", function()
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
      N.SetView(v)
    end)
    if v == "leveling" then
      t:HookScript("OnEnter", function(self)
        if not N.next then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Next", 1, 0.82, 0)
        GameTooltip:AddLine(N.next, 1, 1, 1)
        GameTooltip:Show()
      end)
      t:HookScript("OnLeave", GameTooltip_Hide)
    end
    prev = t
    tabsByView[v] = t
  end
  -- Fishing has no recipes to miss or sell: those tabs go, the rest close up
  local laidFor
  holder.layout = function(key)
    local kind = (key == "fishing" and "f" or isGather(key) and "g" or "c") .. (onBook and "b" or "")
    if laidFor == kind then return end
    laidFor = kind
    local first = tabsByView.recipes
    if first then first:SetText(onBook and "Overview" or (PROFESSIONS_RECIPES_TAB_NAME or "Recipes")) end
    if PanelTemplates_SetTab and holder.numTabs then
      local tabView = COOK_MODES[view] and "leveling" or view
      for i, v in ipairs(VIEWS) do if v == tabView then PanelTemplates_SetTab(holder, i) end end
    end
    local last
    for _, v in ipairs(VIEWS) do
      local t = tabsByView[v]
      if t then
        local on = viewOK(key, v)
        t:SetShown(on)
        if on then
          if not holder.flat then PanelTemplates_TabResize(t, 0, nil, 100, 150) end
          t:ClearAllPoints()
          if last then t:SetPoint("TOPLEFT", last, "TOPRIGHT", 1, 0) else t:SetPoint("TOPLEFT") end
          last = t
        end
      end
    end
  end
  if not holder.flat then
    holder.numTabs = #VIEWS
    PanelTemplates_SetTab(holder, 1)
  end
  holder:Hide()
end

local function buildAll()
  if frame then return true end
  local f = _G.ProfessionsFrame
  if not (f and f.CraftingPage and f.CraftingPage.Hide) then return false end
  frame = f
  view = NW.db and st().nativeView or "recipes"
  if not (LABELS[view] or COOK_MODES[view]) then view = "recipes" end
  buildTabs()
  buildPage()
  if NW.AttachFeatureSearch then NW.AttachFeatureSearch(f) end
  -- The rank bar's glow sits at the end of its fill. Near a full bar (299/300) that is on top of
  -- the bar's arrow, where it reads as a stray blob: no glow there. The game's bar and ours.
  local function tameFlare(bar)
    if not (bar and bar.Flare and bar.Mask and bar.Update and hooksecurefunc) then return end
    local function fix(self, info)
      local max, cur = info and tonumber(info.maxSkillLevel), info and tonumber(info.skillLevel)
      local full = self:GetWidth()
      if not (max and cur and max > 0 and full and full > 0) then return end
      if (cur / max) * full > full - 34 then self.Flare:SetAlpha(0) end
    end
    hooksecurefunc(bar, "Update", function(self, info) pcall(fix, self, info) end)
  end
  pcall(tameFlare, f.CraftingPage.RankBar)
  pcall(tameFlare, W.bar)
  f:HookScript("OnShow", queueSync)
  -- closed: the overview is the overview again next time
  f:HookScript("OnHide", function()
    if onBook then onBook = false; view = tradeView or view end
    bookHidden = false
    browse = nil
  end)
  -- a profession opened: off the overview
  f.CraftingPage:HookScript("OnShow", function() bookHidden = false; queueSync() end)
  if f.BookPage then
    -- (shown by the game, not by the Overview tab here: the overview itself)
    f.BookPage:HookScript("OnShow", function()
      if bookHidden then bookHidden = false; view = "recipes" end
      queueSync()
    end)
    f.BookPage:HookScript("OnHide", queueSync)
  end
  if f:IsShown() then queueSync() end
  return true
end

------------------------------------------------------------------------
-- Opening it from elsewhere in Nodewalker
------------------------------------------------------------------------
-- for the headless harness (tools/harness): the page's pieces and state, to read only
function N.Debug() return { W = W, rows = rows, view = view, sel = sel, key = (pageKey()), browse = browse, onBook = onBook, trade = (tradeKey()) } end

function N.IsHost(f) return f ~= nil and f == _G.ProfessionsFrame end

-- the next leveling step, for the Leveling tab's tooltip (set by Professions/UI.lua)
function N.SetNext(recipe, crafts, to, tag)
  N.next = recipe and ("|T%s:16:16:0:0:64:64:5:59:5:59|t %s x%d  to %d%s"):format(recipeIcon(recipe), recipe.name, crafts, to, tag or "") or nil
end

-- Open a crafting profession you know in the game's window, on a view (default Leveling).
-- Returns false when it can't (gathering, not learned): the caller falls back.
function N.Open(key, v)
  key = key or NW.currentTradeKey
  local p = key and NW.PROF_BY_KEY[key]
  if not p then return false end
  if not ((p.kind == "craft" or key == "fishing") and NW.ProfSkill(key)) then return N.Browse(key, v) end
  wantView = ((v == "recipes" or LABELS[v] or COOK_MODES[v]) and viewOK(key, v)) and v or "leveling"
  local f = _G.ProfessionsFrame
  if f and f:IsShown() and tradeKey() == key and not (f.BookPage and f.BookPage:IsShown()) then
    if buildAll() then
      local w = wantView
      browse, wantView = nil, nil
      N.SetView(w)
    end
    return true
  end
  local T = C_TradeSkillUI
  local line = NW.SKILL_LINE and NW.SKILL_LINE[key]
  if not (T and T.OpenTradeSkill and line) then wantView = nil return false end
  if InCombatLockdown and InCombatLockdown() then
    wantView = nil
    if UIErrorsFrame then UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT or "Not in combat", 1, 0.1, 0.1) end
    return true
  end
  local ok, res = pcall(T.OpenTradeSkill, line)
  if not ok or res == false then wantView = nil return false end
  return true
end

-- Open an exact extension row, clearing any filter that would leave it out.
function N.OpenFeatureRow(key, targetView, id)
  if InCombatLockdown and InCombatLockdown() then return false end
  if searchBox then searchBox:SetText("") end
  search = ""
  sel[targetView] = id
  if W.scroll then W.scroll:SetVerticalScroll(0) end
  forcedFrom = nil
  if tradeKey() == key then browse = nil end
  if not N.Open(key, targetView) then return false end
  if page and page:IsVisible() and view == targetView and pageKey() == key then N.Refresh() end
  return true
end

-- A profession with no window of its own (gathering, one you haven't learned), or Characters:
-- its pages beside the open profession, else on the overview
function N.Browse(key, v)
  if InCombatLockdown and InCombatLockdown() then
    if UIErrorsFrame then UIErrorsFrame:AddMessage(ERR_NOT_IN_COMBAT or "Not in combat", 1, 0.1, 0.1) end
    return true
  end
  local f = _G.ProfessionsFrame
  if not f and ProfessionsFrame_LoadUI then pcall(ProfessionsFrame_LoadUI); f = _G.ProfessionsFrame end
  if not (f and f.BookPage and f.SelectBookPage and buildAll()) then return false end
  v = ((LABELS[v] or COOK_MODES[v]) and viewOK(key, v)) and v or "leveling"
  if not f:IsShown() then
    if not (ShowUIPanel and pcall(ShowUIPanel, f) and f:IsShown()) then return false end
    if not f.BookPage:IsShown() then pcall(f.SelectBookPage, f) end
    if not f.BookPage:IsShown() then HideUIPanel(f) return false end
  end
  browse = key
  if NW.db then st().profSelected = key end
  wantView = v
  sync()
  return true
end

-- Open or close the Professions window (/nw profs)
function N.Toggle()
  local f = _G.ProfessionsFrame
  if f and f:IsShown() then HideUIPanel(f) return true end
  local key = NW.currentTradeKey or (NW.db and st().profSelected)
  if N.Open(key, "leveling") then return true end
  for _, p in ipairs(NW.PROFS) do
    if p.kind == "craft" and NW.ProfSkill(p.key) and N.Open(p.key, "leveling") then return true end
  end
  return false
end

------------------------------------------------------------------------
-- /nw check: every crafting profession's recipes, reagents, sources and
-- trainers laid into test text with the pages' own fonts and widths. Lists
-- what would be cut short or run into its neighbour.
------------------------------------------------------------------------
local probe
local function testString(obj, width, text, maxLines)
  if not probe then
    probe = CreateFrame("Frame", nil, UIParent)
    probe:SetSize(1, 1)
    probe:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -4000, 4000)
    probe:SetAlpha(0)
    probe.fs = probe:CreateFontString(nil, "OVERLAY")
  end
  local t = probe.fs
  t:SetFontObject(obj)
  t:SetWidth(0)
  t:SetWordWrap(false)
  t:SetText(text)
  local natural = t:GetStringWidth() or 0
  if not maxLines then return natural <= width + 0.5, natural, 1 end
  t:SetWidth(width)
  t:SetWordWrap(true)
  if t.SetMaxLines then t:SetMaxLines(0) end
  t:SetText(text)
  local lines = t.GetNumLines and t:GetNumLines() or math.ceil((t:GetStringHeight() or 0) / math.max(1, select(2, t:GetFont()) or 12))
  return lines <= maxLines, natural, lines
end
local function natural(obj, text) local _, w = testString(obj, 9999, text) return w end

function N.Check()
  if not page then
    NW.Print("Open a crafting profession once, then /nw check.")
    return
  end
  local report, problems, tested, uncached = {}, 0, 0, 0
  local function w(region, fallback)
    local v = region and region.GetWidth and region:GetWidth() or 0
    return v > 1 and v or fallback
  end
  local LABEL = font("GameFontHighlight_NoShadow", "GameFontHighlight")
  local listW = w(W.child, 276)
  local titleW = w(W.name, TITLE_W)
  local subW = w(W.sub, 300)
  local statW = w(W.stats.lines[1], 380)
  local itemW = w(W.rchild, 380)
  local headFont = (headers[1] and headers[1].GetFontString and headers[1]:GetFontString() and headers[1]:GetFontString():GetFontObject()) or "Game15Font_Shadow"
  if type(headFont) ~= "string" and not (headFont and headFont.GetFont) then headFont = "GameFontNormal" end
  -- a row under a heading: 10 in, the range, the skill-up slot, the name, [n], the count at the right
  local labelRoom = function(countText, can)
    return listW - 10 - 6 - 50 - (SKILL_ICONS and SKILL_W or 1) - 4 - (can and natural(LABEL, " [99] ") or 0)
      - (countText ~= "" and (natural("GameFontHighlightSmall", countText) + 6) or 0) - 6
  end
  local priceText = NW.Money(999999)
  local itemRoom = itemW - 44 - natural("GameFontHighlight", priceText) - 8 - 4

  local section
  local function note(kind, what, text, need, have)
    problems = problems + 1
    if section then report[#report + 1] = section; section = nil end
    report[#report + 1] = ("  %s  %s: %s%s"):format(kind, what, (text:gsub("\n", " / ")), need and ("  (%d wide, room %d)"):format(need, have) or "")
  end
  local function line(obj, room, text, what)
    tested = tested + 1
    local ok, need = testString(obj, room, text)
    if not ok then note("cut", what, text, math.floor(need + 0.5), math.floor(room)) end
  end
  local function wrapped(obj, room, text, maxLines, what)
    tested = tested + 1
    local ok, _, lines = testString(obj, room, text, maxLines)
    if not ok then note(("%d lines"):format(lines), what, text) end
  end

  -- headings: the text runs from the left to the count, which sits 30 from the right
  section = "Headings"
  local heads = {}
  for _, rk in ipairs(NW.RANKS) do heads[#heads + 1] = rk.name end
  for _, g in ipairs(GROUPS) do heads[#heads + 1] = g[2] end
  for _, h in ipairs(heads) do line(headFont, listW - 8 - 30 - natural("GameFontHighlightSmall", "999") - 6, h, "heading") end
  line("GameFontDisableSmall", 50, "300-300", "skill range")
  -- the bottom buttons side by side, each its text + 30 (at least 80), inside the details
  section = "Buttons"
  local okC, createText = pcall(string.format, PROFESSIONS_CREATE_ALL_FORMAT or "%s [%d]", CREATE_PROFESSION or "Create", 99)
  if not okC then createText = "Create [99]" end
  local room = w(W.det, 356) - 3
  for _, set in ipairs({ { createText, "Search AH", "Show recipe" }, { "Show vendor", "Search AH", "Search recipe" },
    { "Show trainer", "Search AH", "Search recipe" }, { "Prepare mail", "Search AH", REMOVE or "Remove" }, { "Build route", "Item Finder" } }) do
    tested = tested + 1
    local total = 0
    for i, t in ipairs(set) do total = total + math.max(80, natural("GameFontNormal", t) + 30) + (i > 1 and 6 or 0) end
    if total > room then note("wide", "buttons", table.concat(set, " | "), math.floor(total + 0.5), math.floor(room)) end
  end
  section = nil

  for _, p in ipairs(NW.PROFS) do
    if p.kind == "craft" and NW.RECIPES[p.key] then
      section = p.name
      local seen = {}
      for _, src in ipairs({ NW.RECIPES[p.key] or {}, NW.CATALOG[p.key] or {} }) do
        for _, r in ipairs(src) do
          if r.name and not seen[r.name] then
            seen[r.name] = true
            -- list rows: Leveling (a craft count), Missing (none), Profit (its profit)
            line(LABEL, labelRoom("x999", true), r.name, "Leveling row")
            line(LABEL, labelRoom(""), r.name, "Missing row")
            if r.item then
              local profit = NW.RecipeProfit(r)
              line(LABEL, labelRoom(profit and ("~" .. signed(profit)) or "?", true) + 10 + (50 - 20) + ((SKILL_ICONS and SKILL_W or 1) - 1), r.name, "Profit row") -- (no headings: not indented; a narrow range, no skill slot)
            end
            wrapped(font("GameFontHighlightMed2", "GameFontHighlightMedium"), titleW, r.name, 2, "title")
            for _, re in ipairs(r.reagents or {}) do
              local n = NW.ItemName(re[1])
              if n then
                line(font("GameFontHighlight_NoShadow", "GameFontHighlight"), itemRoom, ("%d/%d %s"):format(999, 999, n), "reagent")
              else
                uncached = uncached + 1
                if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(re[1]) end
              end
            end
            if NW.RecipeSource then
              local ok, text = pcall(NW.RecipeSource, p.key, r, NW.ProfSkill(p.key))
              if ok and text then wrapped("GameFontHighlight", statW, "Source:  " .. text, 2, "source") end
            end
          end
        end
      end
      for _, rk in ipairs(NW.RANKS) do
        local who, where = NW.RankWhere(p.key, rk.name)
        if who then wrapped(font("GameFontHighlightSmall2", "GameFontHighlightSmall"), subW, where and (who .. "\n" .. where) or who, 3, "trainer") end
      end
      section = nil
    end
  end

  local head = ("Nodewalker text check: %d strings, %d problems%s"):format(tested, problems,
    uncached > 0 and ("; %d reagent names not loaded yet, run /nw check again in a moment"):format(uncached) or "")
  table.insert(report, 1, head)
  if problems == 0 then report[#report + 1] = "Nothing cut or overlapping." end
  if NW.ShowCopyText then NW.ShowCopyText(table.concat(report, "\n"), "Nodewalker text check  ·  Ctrl+A, Ctrl+C to copy")
  else NW.Print(head) end
end

local function onTrade()
  if buildAll() then queueSync() end
end
-- right away, and once more when the profession's data has settled (quick switching
-- between professions can leave the first look at the one before)
local function onTradeSoon()
  C_Timer.After(0.1, onTrade)
  C_Timer.After(0.8, onTrade)
end
NW.On("TRADE_SKILL_SHOW", onTradeSoon)
NW.On("TRADE_SKILL_DATA_SOURCE_CHANGED", onTradeSoon)
NW.On("TRADE_SKILL_LIST_UPDATE", function() if frame then queueSync() end end)
NW.On("ADDON_LOADED", function(name) if name == "Blizzard_Professions" then C_Timer.After(0, buildAll) end end)
local pending, lastGuide = nil, 0
local function later()
  if pending or view == "recipes" or not (page and page:IsVisible()) then return end
  pending = true
  -- the fishing guide re-plans on every catch: at most once in 15 seconds
  local wait = 0.4
  if view == "combined" then wait = math.max(0.4, 15 - (GetTime() - lastGuide)) end
  C_Timer.After(wait, function()
    pending = nil
    lastGuide = GetTime()
    N.Refresh()
  end)
end
N.Later = later
-- (recipe, skill and price changes redraw through NW.InvalidatePlans; bags update the counts)
NW.On("BAG_UPDATE_DELAYED", later)
-- a rank trained or a skill-up: the bar and the plan follow (once now, once when the game has caught up)
NW.On("SKILL_LINES_CHANGED", function()
  later()
  C_Timer.After(1.5, function() if page and page:IsShown() then N.Refresh() end end)
end)
