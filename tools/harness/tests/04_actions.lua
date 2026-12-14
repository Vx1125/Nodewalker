-- The scenario actions work end to end: the planner as tables, crafting, learning, typing,
-- picking from a menu, time passing.

T.case("planner as tables: steps, shopping list, make-first, tools", function()
  SC.character{ profs = { enchanting = 1, engineering = 1 }, known = { enchanting = "trainer", engineering = "trainer" } }
  SC.load()
  SC.NW.SetPlanMode("cheapest") -- (the price planner's plan: a Guide plan makes the rod as a step of its own, tests/11)
  local p = SC.plan("enchanting", 1, 75)
  T.ok(#p.steps > 0, "enchanting 1-75 has steps (" .. #p.steps .. ")")
  T.eq(p.steps[1].from, 1, "the first step starts at 1")
  T.eq(p.steps[#p.steps].to, 75, "the last ends at 75")
  for i = 2, #p.steps do T.eq(p.steps[i].from, p.steps[i - 1].to, "steps join up at " .. i) end
  T.ok(#p.shopping > 0, "a shopping list")
  local rod = false
  for _, t in ipairs(p.tools) do if t.item == 6218 then rod = true end end
  T.ok(rod, "Runed Copper Rod is a tool of the plan")
  local e = SC.plan("engineering", 1, 75)
  T.ok(#e.steps > 0 and #e.shopping > 0, "engineering 1-75 plans")
  T.note(("engineering 1-75: %d steps, %d to buy, %d make-first rows"):format(#e.steps, #e.shopping, #e.prep))
end)

T.case("craft N: reagents go, products come, skill rises, the page follows", function()
  SC.character{ profs = { tailoring = 1 }, known = { tailoring = "trainer" }, bags = { [2589] = 40 } }
  SC.load()
  SC.open("tailoring")
  SC.tab("Leveling")
  local before = GetItemCount(2589)
  local up = SC.craft("tailoring", "Bolt of Linen Cloth", 5)
  T.eq(GetItemCount(2589), before - 10, "ten Linen Cloth used")
  T.eq(GetItemCount(2996), 5, "five bolts made")
  T.ok(up >= 4, "skill rose (" .. up .. ")")
  T.ok((WOW.fired.BAG_UPDATE_DELAYED or 0) > 0 and (WOW.fired.SKILL_LINES_CHANGED or 0) > 0, "BAG_UPDATE_DELAYED and SKILL_LINES_CHANGED fired")
  T.eq(SC.NW.ProfSkill("tailoring"), SC.skill("tailoring"), "the addon sees the new skill")
  T.ok(SC.page() ~= nil and #SC.rows() > 0, "the Leveling page is still up")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("learn a recipe; type in the search box; pick from a menu; time passes", function()
  SC.character{ profs = { alchemy = 60 }, known = { alchemy = "trainer" } }
  SC.load()
  SC.open("alchemy")
  local name
  for _, r in ipairs(WOW.recipes.alchemy) do if not WOW.isLearned(r) then name = r.name break end end
  SC.learn("alchemy", name)
  T.ok(SC.NW.charDB.known.alchemy[name], "the addon knows " .. name .. " after the window rescans")
  SC.tab("Missing")
  local n0 = #SC.rows()
  SC.type("potion")
  local n1 = #SC.rows()
  T.ok(n1 < n0 or n0 == 0, ("typing filters the list (%d -> %d)"):format(n0, n1))
  for _, r in ipairs(SC.rows()) do T.ok(r.text and r.text:lower():find("potion", 1, true), "row matches: " .. tostring(r.text)) end
  SC.type("")
  SC.tab("Leveling")
  local m = SC.menu("Level to")
  local entries = SC.entries(m)
  T.ok(#entries > 1, "Level to has entries")
  SC.pick(m, "150")
  local lv
  for _, d in ipairs(SC.dropdowns()) do if d.text and d.text:find("Level to", 1, true) then lv = d.text end end
  T.eq(lv, "Level to 150", "the dropdown shows the new target")
  local t0 = GetTime()
  SC.advance(30)
  T.ok(GetTime() - t0 >= 29.99, "time passes")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)
