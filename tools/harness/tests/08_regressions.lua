-- Regression tests for what the owner reported while testing in the game. Each case says what it
-- guards. All of it is against the mock (see README: what the mock does not model).

local function D() return SC.NW.Native.Debug() end
local function txt(o) return o and o:IsVisible() and SC.textOf(o) or "" end

-- Guards: the rank bar kept the old maximum after training a new rank (Artisan: 225/225 stayed
-- instead of 225/300) because the skill itself did not change.
T.case("regression: the rank bar follows a newly trained rank (225/225 -> 225/300)", function()
  SC.character{ profs = { tailoring = { rank = 225, max = 225 } }, known = { tailoring = "trainer" }, money = 500000 }
  SC.load()
  SC.open("tailoring")
  SC.tab("Leveling")
  local W = D().W
  T.ok(W.bar and W.bar:IsVisible(), "the rank bar is shown")
  T.ok(txt(W.bar.Rank.Text):find("225/225", 1, true), "before: 225/225 (" .. txt(W.bar.Rank.Text) .. ")")
  WOW.char.profs.tailoring.max = 300 -- (trained Artisan; skill unchanged)
  WOW.fire("SKILL_LINES_CHANGED")
  SC.settle(2)
  T.ok(txt(W.bar.Rank.Text):find("225/300", 1, true), "after training: 225/300 (" .. txt(W.bar.Rank.Text) .. ")")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

-- the first Leveling step whose recipe you know (not the shopping list, a rank or a make-first row)
local function firstKnownStep()
  for i, r in ipairs(SC.rows()) do
    SC.select(i)
    local d = D()
    local row
    for _, x in ipairs(d.rows) do if not x.header and x.id == d.sel[d.view] then row = x end end
    if row and row.step and not row.shop and not row.train and not row.prep and not row.tool and not row.step.needsRecipe and not row.step.fee then
      return row, i
    end
  end
end

-- Guards: Create showed the addon's own count instead of the game's, and was disabled when the step
-- needed more crafts than the bags could make (36 of 60 Flask of Mojo: it must craft the 36).
T.case("regression: Create shows the game's numAvailable and stays enabled when the step needs more", function()
  SC.character{ profs = { tailoring = 60 }, known = { tailoring = "trainer" }, bags = { [2589] = 200, [2320] = 50 }, money = 500000 }
  SC.load()
  SC.open("tailoring")
  SC.tab("Leveling")
  local row, i = firstKnownStep()
  T.ok(row, "a step with a known recipe")
  if not row then return end
  local id = SC.recipeID("tailoring", row.step.recipe.name)
  WOW.trade.numAvailable = { [id] = 3 } -- the game says 3 (whatever the bags look like to the addon)
  SC.give(2589, 1) -- (a bag change: the page redraws)
  SC.settle(1)
  SC.select(i)
  local W = D().W
  T.ok((row.step.crafts or 0) > 3, "the step needs more than 3 (" .. tostring(row.step.crafts) .. ")")
  T.ok(W.create:IsVisible(), "Create is shown")
  T.ok(txt(W.create):find("%[3%]"), "Create shows the game's count [3] (" .. txt(W.create) .. ")")
  T.ok(W.create:IsEnabled(), "Create is enabled for the 3 the bags allow")
  WOW.trade.numAvailable = { [id] = 0 }
  SC.give(2589, 1)
  SC.settle(1)
  SC.select(i)
  T.ok(not W.create:IsEnabled(), "none: Create is disabled")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

-- Guards: the [n] after a long name was cut off (the name ate the room). The name shrinks; [n]
-- stays whole, right after it, left of the counts.
local function canChecks(key, label)
  local reagents = {}
  for _, r in ipairs(SC.NW.RECIPES[key]) do for _, re in ipairs(r.reagents or {}) do reagents[re[1]] = 500 end end
  for id, n in pairs(reagents) do WOW.char.bags[id] = n end
  SC.give(2589, 1)
  SC.open(key)
  local seen = 0
  for _, tab in ipairs({ "Leveling", "Missing", "Profit" }) do
    SC.tab(tab)
    for _, r in ipairs(SC.rows()) do
      local b = r.button
      local can = SC.textOf(b.can) or ""
      if b.can:IsVisible() and can:find("%[%d+%]") then
        seen = seen + 1
        local where = label .. " " .. tab .. " " .. tostring(r.text)
        T.ok(not b.can:IsTruncated(), where .. ": [n] not cut")
        local cr, rr = LAYOUT.rect(b.can), LAYOUT.rect(b)
        local tb = LAYOUT.textBox(b.can)
        T.ok(tb and rr and tb.r <= rr.r + 0.5, where .. ": [n] inside the row")
        local cnt = b.count:IsVisible() and (SC.textOf(b.count) or "") ~= "" and LAYOUT.textBox(b.count)
        if cnt and tb then T.ok(tb.r <= cnt.l + 0.5, where .. ": [n] left of the count") end
        local kp = b.keep:IsVisible() and (SC.textOf(b.keep) or "") ~= "" and LAYOUT.textBox(b.keep)
        if kp and tb then T.ok(tb.r <= kp.l + 0.5, where .. ": [n] left of Keep") end
      end
    end
  end
  T.ok(seen > 0, label .. ": rows with [n] (" .. seen .. ")")
end
T.case("regression: the craftable [n] is never cut when the name is long", function()
  SC.character{ profs = { enchanting = 150, alchemy = 150 }, known = { enchanting = "all", alchemy = "all" }, money = 500000 }
  SC.load()
  canChecks("enchanting", "enchanting")
  canChecks("alchemy", "alchemy")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

-- Guards: Cooldowns and Characters showed the last profession's bar instead of their own heading.
local function headings(mode)
  SC.character{ profs = { tailoring = 150, mining = 100 }, known = { tailoring = "trainer" }, money = 500000 }
  SC.load()
  for _, start in ipairs({ "open", "browse", "overview" }) do
    if start == "open" then SC.close(); SC.open("tailoring")
    elseif start == "browse" then SC.close(); SC.open("tailoring"); SC.tab("Leveling"); SC.browse("Mining")
    else SC.close(); SC.overview() end
    for _, tab in ipairs({ "Cooldowns", "Characters" }) do
      SC.tab(tab)
      local W = D().W
      local where = mode .. " " .. start .. " " .. tab
      T.ok(not (W.bar and W.bar:IsVisible()), where .. ": no profession bar")
      T.eq(txt(W.barText), tab, where .. ": its own heading")
      T.ok(SC.picker() ~= nil, where .. ": a profession picker")
      T.layout(where, SC.frame())
      SC.tab("Leveling")
      T.ok(txt(W.barText) ~= tab, where .. ": the heading goes with the tab")
    end
  end
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end
T.case("regression: Cooldowns and Characters show their own heading and no profession bar", function() headings("templates") end)
T.case("regression: Cooldowns and Characters show their own heading, no game templates", { templates = false }, function() headings("flat") end)

-- Guards: switching quickly between professions left the tabs of the one before (Fishing's tabs on
-- Tailoring), the page on the wrong profession, the tab you were on, and Create on the other
-- profession's cooldown.
T.case("regression: fast switching between professions keeps the tabs and the right cooldowns", function()
  SC.character{ profs = { tailoring = 250, alchemy = 250, fishing = 100, cooking = 60 },
    known = { tailoring = "all", alchemy = "all", cooking = "trainer" }, money = 500000 }
  SC.load()
  local NW = SC.NW
  local me = WOW.char.name .. "-" .. WOW.char.realm
  local moon, arc = SC.recipeID("tailoring", "Mooncloth"), SC.recipeID("alchemy", "Transmute: Arcanite")
  NW.db.profCD = { [me] = { class = WOW.char.class, cds = {
    [moon] = { n = "Mooncloth", k = "tailoring", r = 1, d = 345600 },
    [arc] = { n = "Transmute: Arcanite", k = "alchemy", r = 1, d = 172800 } } } }
  WOW.trade.cooldowns = { [arc] = 3600 } -- (the transmute is running)
  SC.open("tailoring")
  SC.tab("Missing")
  -- switches one frame apart, no time for the data to settle in between
  for _, k in ipairs({ "alchemy", "tailoring", "alchemy" }) do WOW.openProfession(k); WOW.settle() end
  SC.settle(2)
  T.eq(SC.shown(), "alchemy", "the page shows the last one opened")
  local function names()
    local out = {}
    for _, t in ipairs(SC.tabs()) do out[#out + 1] = t.text end
    return table.concat(out, ",")
  end
  T.eq(names(), "Recipes,Leveling,Missing,Profit,Cooldowns,Characters", "Alchemy's tabs")
  T.eq(D().view, "missing", "the tab you were on stays (Missing)")
  -- through Fishing (no Missing tab there) and back: Missing again
  for _, k in ipairs({ "fishing", "tailoring", "fishing" }) do WOW.openProfession(k); WOW.settle() end
  SC.settle(2)
  T.eq(SC.shown(), "fishing", "the page shows Fishing")
  T.eq(names(), "Recipes,Leveling,Cooldowns,Characters", "Fishing keeps its own Leveling page")
  WOW.openProfession("alchemy"); WOW.settle(); WOW.openProfession("tailoring"); WOW.settle(); WOW.openProfession("alchemy")
  SC.settle(2)
  T.eq(names(), "Recipes,Leveling,Missing,Profit,Cooldowns,Characters", "Alchemy's tabs again")
  T.eq(D().view, "missing", "back on a profession with Missing: Missing again")
  SC.tab("Cooldowns")
  local rows = SC.rows()
  local rt = {} for _, r in ipairs(rows) do rt[#rt + 1] = tostring(r.text) end
  T.eq(#rows, 2, "both cooldowns listed (" .. table.concat(rt, ", ") .. ")")
  for i, r in ipairs(rows) do
    SC.select(i)
    local W = D().W
    if r.text == "Transmute: Arcanite" then
      T.ok(W.create:IsVisible(), "Create on Alchemy's own cooldown (Alchemy is open)")
      T.ok(not W.create:IsEnabled(), "disabled while it runs")
      T.ok(txt(W.cd) ~= "", "its time left shows")
    else
      T.ok(not W.create:IsVisible(), "no Create on " .. tostring(r.text) .. " (Tailoring's, not open)")
    end
  end
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

-- Guards: the coin icons in the totals sat above the text's line (coins in a sized, wrapping
-- string drift off the line). Every totals line holding a coin must be one plain line.
local function coinLines(where)
  local W = D().W
  for i, l in ipairs(W.stats.lines) do
    local t = l:IsVisible() and l:GetText() or ""
    if t:find("MoneyFrame", 1, true) then
      T.ok(not l:CanWordWrap(), where .. ": totals line " .. i .. " holding coins does not wrap")
      T.eq(l:GetNumLines(), 1, where .. ": totals line " .. i .. " holding coins is one line")
      T.ok(not l:IsTruncated(), where .. ": totals line " .. i .. " holding coins is whole")
    end
  end
end
T.case("regression: coins in the totals sit on the text's line (single-line, non-wrapping strings)", function()
  for _, key in ipairs({ "tailoring", "enchanting", "engineering" }) do
    if key ~= "tailoring" then SC.close() end
    SC.character{ profs = { [key] = 150 }, known = { [key] = "trainer" }, money = 500000 }
    SC.load()
    SC.open(key)
    for i, t in ipairs(SC.tabs()) do
      if i > 1 then
        SC.tab(t.text)
        for j = 1, #SC.rows() do
          SC.select(j)
          coinLines(key .. " " .. t.text .. " row " .. j)
        end
      end
    end
  end
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

-- Guards: a step whose recipe you don't have offered Create (which can't work) and didn't say where
-- the recipe comes from.
T.case("regression: a step whose recipe is not known shows its source and no Create", function()
  SC.character{ profs = { tailoring = 250 }, known = { tailoring = "trainer" }, money = 500000 }
  SC.load()
  SC.open("tailoring")
  SC.tab("Leveling")
  local n = 0
  for i = 1, #SC.rows() do
    SC.select(i)
    local d = D()
    local row
    for _, x in ipairs(d.rows) do if not x.header and x.id == d.sel[d.view] then row = x end end
    if row and row.step and row.step.needsRecipe and not row.train and not row.prep and not row.tool then
      n = n + 1
      local W = d.W
      local where = "row " .. i .. " " .. tostring(row.step.recipe and row.step.recipe.name)
      T.ok(not W.create:IsVisible(), where .. ": no Create")
      local note = txt(W.note)
      T.ok(note:find(TRADESKILL_UNLEARNED_RECIPE_HEADER or "Needs recipe", 1, true), where .. ": says it needs the recipe (" .. note .. ")")
      local src = SC.NW.RecipeSource(row.step.recipe and "tailoring", row.step.recipe, 250)
      if src and src ~= "" then T.ok(note:find(WOW.stripMarkup(src), 1, true), where .. ": and where it comes from") end
      T.layout(where, SC.frame())
    end
  end
  T.ok(n > 0, "steps whose recipe isn't known: " .. n)
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

-- Guards: the game spells "Double-stitched Woolen Shoulders" with a small s, the data with a
-- capital. A player who knew it was told "Learn at trainer" and had no Create (15 Dec).
T.case("regression: a recipe the game spells in another letter case is still known", function()
  SC.character{ profs = { tailoring = { rank = 95, max = 150 } }, known = { tailoring = "trainer" }, money = 500000 }
  WOW.trade.spell = { ["Double-Stitched Woolen Shoulders"] = "Double-stitched Woolen Shoulders" }
  local NW = SC.load()
  SC.open("tailoring")
  SC.settle(1)
  T.ok(NW.charDB.known.tailoring["Double-Stitched Woolen Shoulders"] == true, "known under the data's name")
  T.ok(NW.charDB.known.tailoring["Double-stitched Woolen Shoulders"] == nil, "not kept twice")
  local e = NW.charDB.recipeScan.tailoring["Double-Stitched Woolen Shoulders"]
  T.ok(e and e.learned and e.id, "the scan has it, learned, with the game's ID")
  WOW.trade.spell = nil
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("regression: fishing tools live in Cooking Leveling", function()
  SC.character{ profs = { cooking = 70, fishing = 110 }, known = { cooking = "trainer" } }
  local NW = SC.load({ savedVariables = { quickTourSeen = true } })
  SC.open("cooking")
  SC.tab("Leveling")
  local W = D().W
  T.ok(W.cookMode:IsVisible(), "Cooking plan menu is visible")
  T.eq(#SC.tabs(), 6, "Cooking has the normal crafting tabs")
  SC.pick(SC.menu(W.cookMode), "Fishing + Cooking")
  T.eq(D().key, "cooking", "the combined plan stays in Cooking")
  T.eq(D().view, "combined", "combined plan is open")
  T.ok(#D().rows > 0, "combined plan has steps")
  SC.pick(SC.menu(W.cookMode), "Find fish")
  T.eq(D().view, "finder", "fish lookup is open")
  T.ok(#D().rows > 0, "fish lookup has results")
  SC.pick(SC.menu(W.cookMode), "Catch journal")
  T.eq(D().view, "journal", "catch journal is open")
  NW.FishJournal.Record(6303, 2, 1, true)
  SC.settle(0.5)
  local found
  for _, row in ipairs(D().rows) do
    if row.id == "jf6303" and WOW.stripMarkup(row.right) == "2" then found = true end
  end
  T.ok(found, "journal shows a catch recorded while open")
  SC.pick(SC.menu(W.cookMode), "Cooking plan")
  T.eq(D().view, "leveling", "standard Cooking plan is one choice away")
  SC.open("fishing")
  T.ok(not W.cookMode:IsVisible(), "Fishing keeps its own Leveling page")
  NW.OpenFishJournal()
  SC.settle(1)
  T.eq(D().key, "cooking", "journal shortcut opens Cooking")
  T.eq(D().view, "journal", "journal shortcut opens the journal")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("regression: the combined plan opens before learning Cooking", { templates = false }, function()
  SC.character{ profs = { fishing = 75 } }
  local NW = SC.load({ savedVariables = { quickTourSeen = true } })
  NW.OpenFishCook()
  SC.settle(1)
  T.eq(D().key, "cooking", "the shortcut can browse an unlearned profession")
  T.eq(D().view, "combined", "the combined plan still opens")
  T.ok(D().W.cookMode:IsVisible(), "the Cooking plan menu is available")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("regression: Profit keeps reagent names while Item Finder loads", function()
  SC.character{ profs = { alchemy = 300 }, known = { alchemy = "all" } }
  local NW = SC.load({ savedVariables = { quickTourSeen = true } })
  SC.open("alchemy")
  NW.FindMaterial(10620)
  SC.settle(0.5)
  local original = NW.ItemName
  local info = nil
  NW.ItemName = function(id)
    if id == 12363 then return info end
    return original(id)
  end
  SC.tab("Profit")
  local search = SC.findAll(function(f) return f:IsObjectType("EditBox") end, SC.page())[1]
  search:SetText("Transmute: Arcanite")
  SC.settle(0.5)
  local function crystalLabel()
    for _, r in ipairs(D().W.reagents) do
      if r.id == 12363 and r:IsVisible() then return txt(r.text) end
    end
    return ""
  end
  T.ok(crystalLabel():find("Item #12363", 1, true), "uncached reagent without catalog data uses a stable ID label")
  info = RETRIEVING_ITEM_INFO
  NW.Native.Refresh()
  T.ok(crystalLabel():find("Item #12363", 1, true), "loading text does not replace the fallback label")
  info = "Client Arcane Crystal"
  NW.Native.Refresh()
  T.ok(crystalLabel():find(info, 1, true), "client name takes over once it is available")
  info = nil
  NW.Native.Refresh()
  T.ok(crystalLabel():find("Client Arcane Crystal", 1, true), "later cache misses keep the client name")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("regression: Settings selections fit the sidebar row", function()
  local NW = SC.load({ savedVariables = { quickTourSeen = true } })
  NW.OpenOptions()
  SC.settle(0.5)
  local general
  SC.walk(NW.window, function(f)
    if rawget(f, "key") == "general" and f:IsObjectType("Button") then general = f end
  end)
  if not T.ok(general, "General category row is visible") then return end
  local gold
  for _, region in ipairs({ general:GetRegions() }) do
    if region:IsObjectType("Texture") and region:GetAtlas() == "Professions_Recipe_Active" then gold = region end
  end
  if not T.ok(gold and gold:IsShown(), "General uses the selected recipe art") then return end
  T.eq(gold:GetLeft(), general:GetLeft(), "selection starts at the left edge of the row")
  T.eq(gold:GetRight(), general:GetRight(), "selection ends at the right edge of the row")
end)
