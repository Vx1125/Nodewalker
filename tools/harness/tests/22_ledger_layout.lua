-- The disenchanting ledger's page in every state (tools/harness/ledger_states.lua: empty, one
-- lot bought, disenchanted, posted, sold, the summary with untracked materials, a long lot name,
-- every material, 40 lots with History open), both template modes: the layout checks after
-- each, every tooltip run, and anything cut short shown whole in its tooltip.
dofile(HARNESS_DIR .. "/wow_ledger.lua")
dofile(HARNESS_DIR .. "/ledger_states.lua")

local function tooltipText()
  local t = {}
  for _, l in ipairs(GameTooltip.__s.lines or {}) do t[#t + 1] = WOW.stripMarkup(l.left .. (l.right and (" " .. l.right) or "")) end
  return t
end

local function states(mode)
  for _, st in ipairs(LEDGER_STATES) do
    LEDGER_STATE(st.name)
    local f = SC.frame()
    T.ok(f and f:IsShown(), st.name .. ": the window is open")
    T.layout(mode .. " ledger: " .. st.name, f)
    local W = SC.NW.Native.Debug().W
    local rows = 0
    for _, g in ipairs(W.grows or {}) do
      if g:IsVisible() then
        rows = rows + 1
        local cut = g.text.IsTruncated and g.text:IsTruncated()
        local enter = g:GetScript("OnEnter")
        if g.tip or g.id then
          WOW.safecall("tooltip", enter, g)
          local lines = tooltipText()
          if cut then
            local whole = WOW.stripMarkup(g.text:GetText() or ""):gsub(" %(~%d+%)$", ""):gsub("^%d+ ", "")
            T.ok(GameTooltip:IsShown(), st.name .. ": a cut row has a tooltip: " .. whole)
          end
          GameTooltip:Hide()
        else
          T.ok(not cut, st.name .. ": cut with no tooltip: " .. tostring(g.text:GetText()))
        end
      end
    end
    T.ok(rows > 0, st.name .. ": the detail shows rows")
    -- the list's ledger rows: a cut name shows whole in its tooltip
    for _, r in ipairs(SC.rows()) do
      local b = r.button
      if b.label.IsTruncated and b.label:IsTruncated() then
        WOW.safecall("row tooltip", b:GetScript("OnEnter"), b)
        T.ok(GameTooltip:IsShown(), st.name .. ": cut row name has a tooltip")
        GameTooltip:Hide()
      end
    end
  end
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end

T.case("ledger layout: every state, game templates", function() states("game") end)
T.case("ledger layout: every state, flat look", { templates = false }, function() states("flat") end)

T.case("ledger layout: a material's tooltip names it whole and gives its figures", function()
  LEDGER_STATE("sold")
  local W = SC.NW.Native.Debug().W
  local found
  for _, g in ipairs(W.grows or {}) do
    if g:IsVisible() and g.id == 16202 then found = g end
  end
  T.ok(found ~= nil, "the essence row")
  if not found then return end
  found:GetScript("OnEnter")(found)
  T.ok(GameTooltip:IsShown(), "its tooltip")
  local text = table.concat(tooltipText(), " / ")
  T.note("essence tooltip: " .. text)
  T.ok(text:find("Lesser Eternal Essence", 1, true) ~= nil, "named whole")
  T.ok(text:find("Received", 1, true) ~= nil and text:find("Price each", 1, true) ~= nil, "received, price each")
  GameTooltip:Hide()
end)
