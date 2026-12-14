-- (c) The overview (no profession open): Nodewalker's tabs under it; Leveling opens its page;
-- Overview brings the game's page back.
T.case("overview: tabs show, Leveling opens, Overview returns", function()
  SC.character{ profs = { tailoring = 120, herbalism = 100 }, known = { tailoring = "trainer" } }
  SC.load()
  local f = SC.overview()
  T.ok(f:IsShown() and f.BookPage:IsShown(), "the overview (book page) is shown")
  local tabs = SC.tabs()
  local names = {}
  for _, t in ipairs(tabs) do names[#names + 1] = t.text end
  T.ok(#tabs >= 3, "tabs under the overview: " .. table.concat(names, ", "))
  T.eq(names[1], "Overview", "the first tab reads Overview")
  T.layout("overview", f)
  SC.tab("Leveling")
  T.ok(SC.page() ~= nil, "Leveling shows Nodewalker's page")
  T.ok(not f.BookPage:IsShown(), "and hides the overview")
  T.ok(#SC.rows() > 0, "with rows (" .. #SC.rows() .. ")")
  T.layout("overview / Leveling", f)
  SC.tab("Overview")
  T.ok(f.BookPage:IsShown(), "Overview brings the book page back")
  T.ok(SC.page() == nil, "and hides Nodewalker's page")
  T.layout("overview again", f)
  -- open a profession from here, then close: the overview is the overview again next time
  SC.open("tailoring")
  T.ok(f.CraftingPage:IsShown() or SC.page() ~= nil, "a profession opened over the overview")
  SC.close()
  SC.overview()
  T.eq(SC.tabs()[1] and SC.tabs()[1].text, "Overview", "reopened: Overview again")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)
