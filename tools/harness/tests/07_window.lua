-- The separate Nodewalker window: every page (Item Finder, Professions, Consumes, the Settings
-- pages), Routes inside the Item Finder and the full-size route editor, with the same layout
-- checks as the Professions window, in both template modes.
local CHAR = { profs = { tailoring = 120, mining = 80, fishing = 60, cooking = 50 }, known = { tailoring = "trainer", cooking = "trainer" },
  bags = { [2589] = 30, [2592] = 10 }, money = 123456 }

local function win() return rawget(_G, "NodewalkerWindow") end

-- The Item Finder's strip under the map is one line by design: a fact it cuts off is on its
-- tooltip (Guide.lua strip OnEnter). Whenever its line is cut, hovering the strip lists every fact
-- (this is why that truncation is on the allowlist).
function stripTip(where, w)
  SC.walk(w, function(o)
    if o:IsObjectType("FontString") and o:IsTruncated() then
      local p = o:GetParent()
      local enter = p.GetScript and p:GetScript("OnEnter")
      local txt = WOW.stripMarkup(o:GetText() or "")
      if enter and txt:find("    ", 1, true) then
        enter(p)
        local lines = GameTooltip.__s.lines or {}
        local all = {}
        for _, l in ipairs(lines) do all[#all + 1] = WOW.stripMarkup((l.left or "") .. " " .. (l.right or "")) end
        local joined = table.concat(all, " | ")
        local first = txt:match("^(.-)    ")
        T.ok(#lines >= 2 and first and joined:find(first:match("^(%S+)"), 1, true), where .. ": the cut strip's facts are in its tooltip (" .. joined .. ")")
      end
    end
  end)
end

local function pages(mode)
  SC.character(CHAR)
  SC.load()
  local NW = SC.NW
  T.errorsSince()
  local w = win()
  T.ok(w ~= nil, "the window exists")
  if not w:IsShown() then w:Show() end
  SC.settle(0.5)
  T.ok((WOW.windowTabs and #WOW.windowTabs or 0) >= 5, "its pages: " .. tostring(WOW.windowTabs and #WOW.windowTabs))
  for _, t in ipairs(WOW.windowTabs or {}) do
    NW.ShowTab(t.key)
    SC.settle(0.5)
    T.eq(NW.CurrentTab(), t.key, mode .. ": " .. t.key .. " is the shown page")
    T.layout(mode .. " window / " .. t.key .. " (" .. tostring(t.label) .. ")", w)
    -- a page with a search box: type into it (Item Finder, Settings)
    local box
    SC.walk(w, function(o) if not box and o:IsObjectType("EditBox") and o:IsVisible() then box = o end end)
    if box then
      SC.type("cloth", box)
      T.layout(mode .. " window / " .. t.key .. " / searched", w)
      stripTip(mode .. " " .. t.key, w)
      SC.type("", box)
    end
    local errs = T.errorsSince()
    T.eq(#errs, 0, mode .. " " .. t.key .. ": Lua errors")
    for _, e in ipairs(errs) do T.fail("  " .. e.msg) end
  end
  -- Routes in the Item Finder, then the full-size editor on a zone (Elwynn Forest, 1429)
  NW.ShowRoutes(false)
  SC.settle(0.5)
  T.ok(NW.Routes.IsOpen(), mode .. ": Routes open in the Item Finder")
  T.layout(mode .. " window / Routes", w)
  NW.OpenRouteEditor(1429)
  SC.settle(0.5)
  local big = rawget(_G, "NodewalkerBigMap")
  T.ok(big and big:IsVisible(), mode .. ": the route editor is open")
  if big then T.layout(mode .. " route editor", big) end
  T.layout(mode .. " window / Routes after the editor", w)
  local errs = T.errorsSince()
  T.eq(#errs, 0, mode .. " Routes: Lua errors")
  for _, e in ipairs(errs) do T.fail("  " .. e.msg) end
end

T.case("window: every page, Routes and the route editor", function() pages("templates") end)
T.case("window: every page, Routes and the route editor, no game templates", { templates = false }, function() pages("flat") end)
