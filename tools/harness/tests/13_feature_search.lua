local function searchInput(panel)
  return SC.findAll(function(widget) return widget:IsObjectType("EditBox") and widget ~= panel.nwFeatureSearch end, panel)[1]
end

T.case("search tools: native header field finds the ledger even with a recipe filter", function()
  SC.character{ profs = { enchanting = 75 }, known = { enchanting = "trainer" } }
  local NW = SC.load()
  SC.open("enchanting")
  SC.tab("Profit")
  local existing = searchInput(ProfessionsFrame)
  if not T.ok(existing, "native page has the normal recipe search") then return end
  existing:SetText("zzzz")
  SC.settle(0.4)
  T.eq(NW.Native.Debug().rows[1], nil, "recipe filter would hide the ledger")

  local input = ProfessionsFrame.nwFeatureSearch
  if not T.ok(input and input:IsVisible(), "the profession title has a visible search field") then return end
  T.ok(input.Instructions:IsShown(), "the field shows its search hint before focus")
  T.ok(not NodewalkerFeatureSearch, "opening Professions requires no popup")
  input:SetFocus()
  local panel = NodewalkerFeatureSearch
  local _, anchor = panel:GetPoint(1)
  T.eq(anchor, input, "suggestions open directly under the field")
  T.eq(searchInput(panel), nil, "the open results use the same search field")
  T.ok(SC.button("Disenchanting ledger", panel), "empty search suggests the ledger")
  input:SetText("green gear")
  T.ok(SC.button("Disenchanting ledger", panel), "green gear is a ledger alias")
  input:SetText("disenchant")
  input:GetScript("OnEnterPressed")(input)
  SC.settle(0.4)
  local state = NW.Native.Debug()
  T.eq(state.view, "profit", "opens Profit view")
  T.eq(state.key, "enchanting", "opens Enchanting")
  T.eq(state.sel.profit, "led:all", "selects the actual ledger row")
  T.ok(not panel:IsShown(), "search closes after jumping")
  T.eq(existing:GetText(), "", "old recipe filter is cleared")
end)

T.case("search tools: flat window with no results, Escape, and settings link", { templates = false }, function()
  SC.character{ profs = {} }
  local NW = SC.load()
  NW.OpenOptions()
  local input = NW.window.nwFeatureSearch
  if not T.ok(input and input:IsVisible(), "the Nodewalker title has a visible search field") then return end
  input:SetFocus()
  local panel = NodewalkerFeatureSearch
  T.eq(searchInput(panel), nil, "the flat layout keeps the field in the title")
  input:SetText("xyzzy")
  T.ok(not SC.button("Disenchanting ledger", panel), "irrelevant results are hidden")
  input:GetScript("OnEnterPressed")(input)
  T.ok(panel:IsShown(), "Enter with no results leaves search open")
  input:GetScript("OnEscapePressed")(input)
  T.ok(not panel:IsShown(), "Escape closes search")
  T.eq(input:GetText(), "", "Escape restores the search hint")
  input:SetFocus()
  input:SetText("overlay")
  WOW.mouseFocus = SC.button("Map & Overlay", panel)
  WOW.fire("GLOBAL_MOUSE_DOWN", "LeftButton")
  T.ok(panel:IsShown(), "mouse down on a result keeps it available to click")
  WOW.mouseFocus = NW.window
  WOW.fire("GLOBAL_MOUSE_DOWN", "LeftButton")
  T.ok(not panel:IsShown(), "clicking outside dismisses the results")
  input:SetFocus()
  NW.window:Hide()
  T.ok(not panel:IsShown(), "closing the owning window dismisses the results")
  SlashCmdList.NODEWALKER("search overlay")
  T.ok(panel:IsShown(), "slash shortcut opens populated search")
  local result = SC.button("Map & Overlay", panel)
  if not T.ok(result, "overlay matches its settings page") then return end
  result:Click()
  T.eq(NW.CurrentTab(), "map", "opens Map & Overlay settings")
  T.ok(not panel:IsShown(), "click closes search")
end)

T.case("search tools: disenchant goes from another profession to the ledger", function()
  SC.character{ profs = { alchemy = 150, enchanting = 75 }, known = { alchemy = "trainer", enchanting = "trainer" } }
  local NW = SC.load()
  SC.open("alchemy")
  NW.OpenFeatureSearch("dust")
  local panel = NodewalkerFeatureSearch
  local result = SC.button("Disenchanting ledger", panel)
  if not T.ok(result, "dust finds the ledger") then return end
  result:Click()
  SC.settle(0.5)
  local state = NW.Native.Debug()
  T.eq(state.key, "enchanting", "switches to Enchanting")
  T.eq(state.view, "profit", "opens Profit")
  T.eq(state.sel.profit, "led:all", "lands on the exact ledger row")
end)

T.case("search tools: live narrowing, exact settings and keyboard navigation", { templates = false }, function()
  SC.character{profs={}}
  local NW = SC.load()
  NW.OpenFeatureSearch()
  local panel = NodewalkerFeatureSearch
  local input = searchInput(panel)
  T.ok(SC.button("Leveling plan", panel), "empty input shows tool suggestions")
  for _, typed in ipairs({"d", "di", "dis", "disen", "disenchant"}) do
    input:SetText(typed)
    T.ok(SC.button("Disenchanting ledger", panel), "ledger appears as soon as the query matches: " .. typed)
  end
  T.ok(not SC.button("Leveling plan", panel), "unrelated default suggestion disappears on typing")
  input:SetText("disenchanting tooltips")
  T.ok(SC.button("Disenchanting tooltips", panel), "indexes the exact option independently of the ledger")
  input:SetText("terrain opacity")
  local result = SC.button("Terrain opacity", panel)
  if not T.ok(result, "search finds the setting by its label") then return end
  local original = NW.db.settings.opacity
  input:GetScript("OnEnterPressed")(input)
  T.eq(NW.CurrentTab(), "map", "Enter opens the result's settings page")
  T.eq(NW.db.settings.opacity, original, "opening a setting leaves its value alone")
  local entry
  for _, option in ipairs(NW.SearchableOptions()) do if option.key == "opacity" then entry = option break end end
  T.ok(entry and entry.mark and entry.mark:IsShown(), "the exact setting is highlighted")
  NW.ShowTab("general")
  T.ok(entry and not entry.mark:IsShown(), "the highlight clears when leaving the page")

  NW.OpenFeatureSearch()
  local arrow = input:GetScript("OnArrowPressed")
  arrow(input, "DOWN")
  input:GetScript("OnEnterPressed")(input)
  SC.settle(0.5)
  T.eq(NW.Native.Debug().view, "leveling", "Down then Enter opens the second suggested result")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)
