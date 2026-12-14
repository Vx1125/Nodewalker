-- Every profession is reachable in at most two clicks (open the picker, pick it) from every
-- Nodewalker tab, in every state the page can be in: an open crafting profession, a browsed
-- unlearned one, a browsed gathering one, the overview, Fishing, the Cooldowns and Characters
-- tabs (no rank bar there), and the flat look (no game templates: no rank bar arrow).
-- Guards: the ui-polish move of the picker into the rank bar's arrow left Cooldowns/Characters
-- with no picker at all, and hid learned crafting professions from it.
-- (The game's own Recipes and Overview pages are Blizzard's: not covered here.)
local SPEC = {
  profs = { tailoring = 150, enchanting = 100, cooking = 60, mining = 120, fishing = 80 },
  known = { tailoring = "trainer", enchanting = "trainer", cooking = "trainer" },
  money = 50000,
}

-- the states: a name and how to get there from anywhere
-- (each reset closes the window first: closing ends any browsing, as in the game; the overview
-- shows the profession looked at last, so the reset sets it)
local function fresh(key) SC.close(); SC.open(key) end
local STATES = {
  { "open Tailoring", function() fresh("tailoring") end },
  { "browsing Alchemy (not learned)", function() fresh("tailoring"); SC.tab("Leveling"); SC.browse("Alchemy") end },
  { "browsing Mining (gathering)", function() fresh("tailoring"); SC.tab("Leveling"); SC.browse("Mining") end },
  { "browsing Herbalism (gathering, not learned)", function() fresh("tailoring"); SC.tab("Leveling"); SC.browse("Herbalism") end },
  { "overview", function() SC.close(); SC.NW.db.settings.profSelected = "tailoring"; SC.overview() end },
  { "open Fishing", function() fresh("fishing") end },
}

local function check(mode, stt)
  SC.character(SPEC)
  SC.load()
  local NW = SC.NW
  T.errorsSince()
  local worst = 0
  stt[2]()
  -- every Nodewalker tab this state has (the first is the game's Recipes/Overview)
  local tabs = {}
  for i, t in ipairs(SC.tabs()) do if i > 1 then tabs[#tabs + 1] = t.text end end
  T.ok(#tabs >= 3, mode .. " " .. stt[1] .. ": tabs " .. #tabs)
  for _, tab in ipairs(tabs) do
    for _, p in ipairs(NW.PROFS) do
      stt[2]()
      SC.tab(tab)
      local where = ("%s / %s / %s -> %s"):format(mode, stt[1], tab, p.name)
      if not T.ok(SC.picker() ~= nil, where .. ": a profession picker is shown") then break end
      local ok, clicks = pcall(SC.browse, p.name)
      if T.ok(ok, where .. ": the picker has it (" .. tostring(not ok and clicks or "") .. ")") then
        worst = math.max(worst, clicks)
        T.ok(clicks <= 2, where .. ": in two clicks")
        T.eq(SC.shown(), p.key, where .. ": the page shows it")
        T.ok(SC.page() ~= nil, where .. ": on a Nodewalker page")
        if clicks > 0 and NW.ProfSkill(p.key) and (p.kind == "craft" or p.key == "fishing") then
          T.eq(NW.Native.Debug().trade, p.key, where .. ": a learned one opens in the window")
        end
        T.layout(where, SC.frame())
      end
    end
  end
  T.note(mode .. " " .. stt[1] .. ": most clicks " .. worst)
  T.eq(#T.errorsSince(), 0, mode .. ": no Lua errors")
end

for _, stt in ipairs(STATES) do
  T.case("picker, " .. stt[1], function() check("templates", stt) end)
  T.case("picker, " .. stt[1] .. ", no game templates", { templates = false }, function() check("flat", stt) end)
end
