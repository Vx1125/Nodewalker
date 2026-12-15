T.case("recipe farming: native recipe to filtered Finder and back", { templates = false }, function()
  SC.character{profs = {tailoring = 1}, known = {tailoring = "trainer"}}
  local NW = SC.load()
  SC.open("tailoring")
  SC.tab("Leveling")
  local native = NW.Native.Debug()
  local byId = {}
  for _, row in ipairs(native.rows) do
    if row.id then byId[row.id] = row end
  end
  local recipeRow
  for _, visible in ipairs(SC.rows()) do
    local row = byId[visible.id]
    if row and row.step and row.step.recipe and not (row.prep or row.train or row.tool or row.shop) then
      recipeRow = visible
      break
    end
  end
  if not T.ok(recipeRow, "there is a recipe step") then return end
  local settings = NW.db.settings
  settings.matHave, settings.matPriced, settings.matCan = true, true, true
  recipeRow.button:GetScript("OnClick")(recipeRow.button, "RightButton")
  SC.pick(WOW.lastMenu, "Farm missing materials")
  T.eq(NW.CurrentTab(), "guide", "opens Item Finder")
  local selection, widgets = NW.MaterialSelection()
  T.ok(selection.id and NW.Mat.Goal(selection.id), "selects and tracks a missing reagent")
  T.ok(settings.matHave and settings.matPriced and settings.matCan, "keeps the browsing filters")
  local material = selection.id
  NW.FindMaterialAt(material, selection.src, 1)
  WOW.settle()
  T.eq(selection.id, material, "route opens the same material with filters on")
  T.ok(widgets.back:IsShown(), "recipe return is available")
  widgets.back:Click()
  WOW.settle()
  local returned = NW.Native.Debug()
  T.eq(returned.view, "leveling", "returns to the originating view")
  T.eq(returned.sel.leveling, recipeRow.id, "reselects the originating recipe")
end)

-- Verify the player-facing recipe menu and the link back from Item Finder.
T.case("recipe farming: from a native plan step to Item Finder and back", function()
  SC.character{ profs = { alchemy = 1 }, known = { alchemy = "trainer" }, money = 500000 }
  local NW = SC.load()
  for _, name in ipairs({ "Silverleaf", "Peacebloom" }) do
    NW.AddNode(1429, .35, .35, name, "herb", "test", true)
    NW.AddNode(1429, .38, .39, name, "herb", "test", true)
    NW.AddNode(1429, .43, .41, name, "herb", "test", true)
  end
  SC.open("alchemy")
  SC.tab("Leveling")
  local row = SC.selectWhere(function(r) return r.step and r.step.recipe
    and r.step.recipe.name == "Elixir of Minor Defense" end)
  if not T.ok(row, "the Elixir of Minor Defense step is displayed") then return end
  local origin = row.id
  local controls = NW.Native.Debug().W
  T.ok(controls.reagentsLabel:GetText():find("Reagents for %d+ crafts"), "step quantities are labeled as a batch")
  T.ok(controls.note:GetText():find("One craft needs", 1, true), "the craft blocker identifies the single-craft quantity")
  NW.db.settings.overlayShown = false
  NW.db.settings.liveDots = false
  local farm = SC.button("Farm materials", ProfessionsFrame)
  if not T.ok(farm and farm:IsEnabled(), "missing reagents expose a visible farming action") then return end
  farm:Click()
  T.eq(NW.CurrentTab(), "guide", "opens Item Finder")
  local goal = NW.Mat.Active()
  T.ok(goal and goal.n > 0 and goal.from == "alchemy", "creates and selects a missing reagent goal")
  local build = SC.button("Build route", NW.window)
  if not T.ok(build and build:IsEnabled(), "Build route is available for seeded herbs") then return end
  build:Click()
  SC.settle(0.5)
  T.ok(NW.routeDraft and NW.Routes.IsOpen(), "route opens as a draft")
  T.eq(NW.db.routes[1429], nil, "draft preserves saved route")
  local start = SC.button("Save and start route", NW.window)
  if not T.ok(start and start:IsEnabled(), "the draft can be started") then return end
  start:Click()
  SC.settle(0.5)
  T.ok(NW.db.routes[1429] and #NW.db.routes[1429].stops >= 2, "start saves the gathering route")
  T.eq(NW.db.settings.overlayShown, false, "starting a route respects the overlay preference")
  local showOverlay = SC.button("Show overlay", NW.window)
  if T.ok(showOverlay, "the route offers to show a hidden overlay") then
    showOverlay:Click()
    SC.settle(0.5)
    T.eq(NW.db.settings.overlayShown, true, "the explicit click enables the overlay")
    T.ok(not showOverlay:IsShown(), "the action goes away once enabled")
  end
  NW.Routes.Close()
  SC.settle(0.5)
  local selection, widgets = NW.MaterialSelection()
  T.eq(selection.cat, "recipeNeeds", "returning from the route keeps this recipe's reagents")
  local chosen = selection.id
  local other
  for _, material in ipairs(widgets.rows) do
    if material:IsShown() and material.e and material.e.id ~= chosen then
      other = material
      break
    end
  end
  if not T.ok(other, "another missing reagent is visible alongside the first") then return end
  local second = other.e.id
  other:Click()
  T.eq(selection.id, second, "selects the second material")
  T.ok(selection.need and selection.need > 0, "selecting a reagent keeps its own remaining amount")
  WOW.giveItem(second, selection.need)
  SC.settle(0.5)
  T.eq(selection.need, 0, "the recipe shortage updates when the player gets the reagent")
  local back = SC.button("‹ Recipe", NW.window)
  if not T.ok(back, "Item Finder shows the recipe return button") then return end
  back:Click()
  SC.settle(0.5)
  local selected, state = SC.selected()
  T.eq(state.view, "leveling", "returns to Leveling")
  T.eq(selected and selected.id, origin, "restores the recipe row")
  SC.tab("Cooldowns")
  SC.settle()
  T.ok(not farm:IsShown(), "farming action is hidden on an unrelated tab")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)
