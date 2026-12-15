T.case("item finder map: compare zones at a larger scale and review a route", { templates = false }, function()
  SC.character{profs={herbalism=75}}
  local NW = SC.load({savedVariables={quickTourSeen=true}})
  NW.PlayerPos = function() return 1429, .48, .49 end
  for _, map in ipairs({1429, 1420}) do
    for i = 1, 8 do
      NW.AddNode(map, .22 + i * .06, .31 + i * .025, "Silverleaf", "herb", "test")
    end
  end
  T.ok(NW.FindMaterial(765), "opens Silverleaf in Item Finder")
  WOW.settle()
  local selection, W = NW.MaterialSelection()
  T.eq(W.previewMapID, 1429, "starts in current zone when it has spots")
  T.ok(W.previewPlayer:IsShown() and W.previewPlayerLabel:IsShown(), "marks your current position")
  T.ok(not W.cols[3]:IsShown(), "theoretical gold is not a default comparison column")
  local map = W.expand:GetParent()
  W.expand:Click()
  WOW.settle()
  T.ok(map:GetScale() > 1.2, "larger map uses the freed item-list space")
  T.ok(W.plate.text:GetText():find("Silverleaf", 1, true), "the large map names the selected material")
  local other
  for _, row in ipairs(W.zrows) do
    if row:IsVisible() and row.row and row.row.mapID == 1420 then other = row break end
  end
  if not T.ok(other, "zone comparison stays visible while expanded") then return end
  other:Click()
  WOW.settle()
  T.eq(W.previewMapID, 1420, "selecting another zone redraws the larger map")
  T.ok(not W.previewPlayer:IsShown(), "does not draw your position in a different zone")
  local build = SC.button("Build route", NW.window)
  if not T.ok(build and build:IsEnabled(), "route review remains visible") then return end
  W.expand:Click()
  WOW.settle()
  T.eq(selection.id, 765, "back to items keeps the selected material")
  T.eq(W.previewMapID, 1420, "back to items keeps the selected zone")
  W.expand:Click()
  build:Click()
  WOW.settle()
  T.ok(NW.routeDraft and NW.routeDraft.map == 1420, "route review opens for the selected zone")
  T.eq(NW.db.routes[1420], nil, "viewing and reviewing does not start the route")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("item finder map: a source with no location gets a compact explanation", function()
  SC.character{profs={herbalism=75}}
  local NW = SC.load({savedVariables={quickTourSeen=true}})
  local original = NW.Mat.Sources
  NW.Mat.Sources = function(e)
    if e.id == 765 then return {} end
    return original(e)
  end
  NW.FindMaterial(765)
  WOW.settle()
  local _, W = NW.MaterialSelection()
  T.eq(W.previewMapID, nil, "unmapped source")
  T.ok(not W.expand:IsShown(), "does not offer to enlarge a blank map")
  T.ok(W.expand:GetParent():GetHeight() < 160, "unmapped sources use a short message box")
  T.ok(W.mapNone:GetText() ~= "", "shows a useful source status")
end)
