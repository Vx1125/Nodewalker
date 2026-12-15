local function searchInput(panel)
  return SC.findAll(function(widget) return widget:IsObjectType("EditBox") end, panel)[1]
end

T.case("search tools: native button finds the ledger even with a recipe filter", function()
  SC.character{ profs = { enchanting = 75 }, known = { enchanting = "trainer" } }
  local NW = SC.load()
  SC.open("enchanting")
  SC.tab("Profit")
  local existing = searchInput(ProfessionsFrame)
  if not T.ok(existing, "native page has the normal recipe search") then return end
  existing:SetText("zzzz")
  SC.settle(0.4)
  T.eq(NW.Native.Debug().rows[1], nil, "recipe filter would hide the ledger")

  local launch = SC.button("Search tools", ProfessionsFrame)
  if not T.ok(launch, "native profession title has search") then return end
  launch:Click()
  local panel = NodewalkerFeatureSearch
  local input = searchInput(panel)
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
  local launch = SC.button("Search tools", NW.window)
  if not T.ok(launch, "Nodewalker title has search") then return end
  launch:Click()
  local panel = NodewalkerFeatureSearch
  local input = searchInput(panel)
  input:SetText("xyzzy")
  T.ok(not SC.button("Disenchanting ledger", panel), "irrelevant results are hidden")
  input:GetScript("OnEnterPressed")(input)
  T.ok(panel:IsShown(), "Enter with no results leaves search open")
  input:GetScript("OnEscapePressed")(input)
  T.ok(not panel:IsShown(), "Escape closes search")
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
