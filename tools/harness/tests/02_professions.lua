-- (b) Every crafting profession, Fishing and Mining (a gathering profession), at skill 1, a
-- middle skill and near the top: open the window, visit every tab it has, select every row,
-- open every dropdown, and run the layout checks after each step.
local CRAFT = { "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking", "tailoring", "cooking", "firstaid" }
local PROFS = {}
for _, k in ipairs(CRAFT) do PROFS[#PROFS + 1] = k end
PROFS[#PROFS + 1] = "fishing"
PROFS[#PROFS + 1] = "mining"
local LEVELS = { { "skill 1", 1 }, { "skill 150", 150 }, { "skill 290", 290 } }
local MAX_ROWS = 25

-- materials for the first few recipes it knows, so "can make" counts and Create show
local function bags(key)
  local out = {}
  local n = 0
  for _, r in ipairs(SC.NW and SC.NW.RECIPES[key] or {}) do
    if r.src == "trainer" then
      for _, re in ipairs(r.reagents or {}) do out[re[1]] = (out[re[1]] or 0) + re[2] * 5 end
      n = n + 1
      if n >= 3 then break end
    end
  end
  return out
end

local function visit(key, rank, label)
  local profs = { [key] = rank }
  if key == "fishing" then profs.cooking = math.max(1, rank - 40) end
  SC.character{ profs = profs, known = { [key] = "trainer", cooking = "trainer" }, money = 50000 }
  SC.load()
  for id, n in pairs(bags(key)) do WOW.char.bags[id] = n end
  SC.settle(0.5)
  T.errorsSince()
  if key == "mining" then
    -- gathering has no recipe window here: its pages are browsed from the overview
    SC.overview()
    SC.tab("Leveling")
    SC.browse("Mining")
  else
    SC.open(key)
  end
  local f = SC.frame()
  T.ok(f and f:IsShown(), key .. " " .. label .. ": the Professions window is open")
  SC.tab(SC.tabs()[2].text)
  T.eq(SC.shown(), key, key .. " " .. label .. ": the pages show it")
  local tabs = SC.tabs()
  T.ok(#tabs >= 3, key .. " " .. label .. ": Nodewalker's tabs show (" .. #tabs .. ")")
  local names = {}
  for _, t in ipairs(tabs) do names[#names + 1] = t.text end
  T.note(key .. " " .. label .. " tabs: " .. table.concat(names, ", "))
  for _, name in ipairs(names) do
    SC.tab(name)
    local page = SC.page()
    local game = name == "Recipes" or name == "Overview"
    if game then
      T.ok(not page, key .. ": " .. name .. " shows the game's page, not Nodewalker's")
    else
      T.ok(page ~= nil, key .. ": " .. name .. " shows Nodewalker's page")
    end
    T.layout(key .. " " .. label .. " / " .. name, f)
    if page then
      local rows = SC.rows()
      for i = 1, math.min(#rows, MAX_ROWS) do
        local r = SC.rows()[i]
        if r then
          r.button:Click()
          SC.settle(0.1)
          T.layout(key .. " " .. label .. " / " .. name .. " / row " .. i .. " " .. tostring(r.text), SC.page() or f)
        end
      end
      -- a name cut short shows whole in the row's tooltip (as Blizzard's recipe list does); this
      -- is why truncated list names are on the allowlist
      for _, r in ipairs(SC.rows()) do
        local b = r.button
        if b.label:IsTruncated() then
          b:GetScript("OnEnter")(b)
          local l = GameTooltip.__s.lines and GameTooltip.__s.lines[1]
          T.eq(l and WOW.stripMarkup(l.left), (WOW.stripMarkup(b.label:GetText() or ""):gsub("^%s+", "")),
            key .. " " .. name .. ": a cut name shows whole in its tooltip")
          b:GetScript("OnLeave")(b)
        end
      end
      for _, d in ipairs(SC.dropdowns()) do
        local m = SC.openMenu(d.button)
        T.ok(m and #WOW.menuEntries(m) > 0, key .. " " .. name .. ": dropdown " .. tostring(d.text) .. " has entries")
      end
    end
    local errs = T.errorsSince()
    T.eq(#errs, 0, key .. " " .. label .. " / " .. name .. ": Lua errors")
    for _, e in ipairs(errs) do T.fail("  " .. e.msg) end
  end
end

for _, key in ipairs(PROFS) do
  for _, lv in ipairs(LEVELS) do
    T.case(key .. ", " .. lv[1], function() visit(key, lv[2], lv[1]) end)
  end
end

-- the flat look (no game templates or atlases): every profession at every level, as above
for _, key in ipairs(PROFS) do
  for _, lv in ipairs(LEVELS) do
    T.case(key .. ", " .. lv[1] .. ", no game templates", { templates = false }, function() visit(key, lv[2], lv[1] .. " flat") end)
  end
end
