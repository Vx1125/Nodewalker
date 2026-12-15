T.case("quick tour: offered once, dismissible, and available on demand", function()
  SC.character{profs={tailoring=50}}
  local NW = SC.load()
  T.eq(NW.db.quickTourSeen, nil, "login does not interrupt the world")
  NW.ToggleWindow("guide")
  WOW.settle()
  local tour = NodewalkerQuickTour
  if not T.ok(tour and tour:IsShown(), "first addon window shows the tour") then return end
  T.eq(NW.db.quickTourSeen, true, "seen marker is account-wide")
  local done = SC.button("Done", tour)
  if not T.ok(done, "the tour can be dismissed") then return end
  done:Click()
  NW.window:Hide()
  NW.ToggleWindow("guide")
  WOW.settle()
  T.ok(not tour:IsShown(), "the next window open skips the tour")
  NW.ShowTab("general")
  WOW.settle()
  local replay = SC.button("Quick tour", NW.window)
  if not T.ok(replay, "general settings has a replay action") then return end
  replay:Click()
  T.ok(tour:IsShown(), "replay opens the tour")
  local found
  NW.OpenFeatureSearch = function() found = true end
  SC.button("Find a tool", tour):Click()
  T.ok(found and not tour:IsShown(), "tour hands off to feature search")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("quick tour: first native profession and persisted dismissal", function()
  SC.character{profs={alchemy=20}}
  local NW = SC.load({savedVariables = {quickTourSeen = true}})
  SC.open("alchemy")
  WOW.settle()
  T.ok(not (NodewalkerQuickTour and NodewalkerQuickTour:IsShown()), "a saved dismissal survives login")
  NW.db.quickTourSeen = nil
  WOW.fire("TRADE_SKILL_SHOW")
  WOW.settle()
  T.ok(NodewalkerQuickTour and NodewalkerQuickTour:IsShown(), "first native profession can offer the tour")
end)
