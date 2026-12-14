-- (a) The whole addon loads clean, with the game's templates and without them.
for _, mode in ipairs({ true, false }) do
  T.case("load clean, " .. (mode and "game templates" or "no game templates"), { templates = mode }, function()
    SC.character{ profs = { tailoring = 50, mining = 60, fishing = 20, cooking = 30 }, known = { tailoring = "trainer", cooking = "trainer" } }
    local NW = SC.load()
    T.ok(NW and NW.db, "NodewalkerDB is set up at ADDON_LOADED")
    T.ok(NW.Native and NW.BuildPlan and NW.UI, "the planner, the pages and the widget kit are there")
    for f, st in pairs(WOW.loadedFiles) do T.ok(st == "ok" or st:find("^skipped"), f .. ": " .. st) end
    T.eq(#T.errorsSince(), 0, "no Lua errors loading and logging in")
    T.ok(rawget(_G, "NodewalkerWindow") ~= nil, "the Nodewalker window exists")
    T.eq(NW.UI.GAME_WINDOW, mode, "the window uses the game's portrait frame exactly when templates exist")
    -- a reload: the saved variables come back
    local saved = WOW.savedVariables()
    T.ok(type(saved) == "table" and saved.settings ~= nil, "settings are saved")
  end)
end
