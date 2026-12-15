local function containsText(root, text)
  return #SC.findAll(function(obj)
    local label = obj:IsObjectType("FontString") and SC.textOf(obj)
    return label and label:find(text, 1, true) ~= nil
  end, root) > 0
end

T.case("Gathering first run: empty pages offer recording or optional import", { templates = false }, function()
  SC.character{ map = 1429, profs = { herbalism = 50 }, ah = false }
  local NW = SC.load()
  local itemID = 765
  local x = .38
  NW.PlayerPos = function() return 1429, x, .40 end
  NW.FindMaterial(itemID)
  SC.settle()
  local finder = NW.ItemFinderPage
  T.eq(SC.button("Import now", finder), nil, "Finder opens without an import interruption")
  T.ok(containsText(finder, "Gather this herb to record its spots"), "Finder explains how to record a spot")
  T.eq(SC.button("Build route", finder), nil, "the empty Finder has no dead Build route button")
  local finderImport = SC.button("Import spots", finder)
  if not T.ok(finderImport, "Finder offers optional import inside its empty state") then return end
  finderImport:Click()
  local import = SC.button("Import now", finder)
  if not T.ok(import and not import:IsEnabled(), "import help only opens when clicked and handles a missing dependency") then return end
  T.ok(containsText(finder, "Nodewalker records those spots as you gather"), "help gives a no-addon path")
  local close = SC.button("Close", import:GetParent())
  if not T.ok(close, "import help can be closed") then return end
  close:Click()

  NW.ShowRoutes(1429)
  SC.settle()
  local routes = NW.Routes.page
  T.eq(SC.button("Import now", routes), nil, "Routes opens without an import interruption")
  T.ok(containsText(routes, "Gather herbs or mine ore"), "Routes explains the no-addon path")
  T.ok(SC.button("Import spots", routes), "Routes offers optional import")
  T.eq(SC.button("Optimize loop", routes), nil, "Routes hides unusable Optimize beside the empty map")

  for i = 1, 2 do
    x = x + .05
    local cast = "Cast-silverleaf-" .. i
    WOW.fire("UNIT_SPELLCAST_SENT", "player", "Silverleaf", cast, 2366)
    WOW.fire("UNIT_SPELLCAST_SUCCEEDED", "player", cast, 2366)
  end
  WOW.fire("BAG_UPDATE_DELAYED")
  SC.settle(.5)
  T.eq(#(NW.db.nodes[1429] or {}), 2, "gathering records spots without optional addons")
  local optimize = SC.button("Optimize loop", routes)
  T.ok(optimize and optimize:IsEnabled(), "Routes resumes the normal flow after recording")
  T.eq(SC.button("Import spots", routes), nil, "the empty state goes away when spots exist")

  NW.Routes.Close()
  NW.FindMaterialAt(itemID, "nodes", "Elwynn Forest")
  SC.settle(.5)
  local build = SC.button("Build route", finder)
  T.ok(build and build:IsEnabled(), "Finder can build a route from gathered spots")
  T.eq(#T.errorsSince(), 0, "no Lua errors on first run")
end)
