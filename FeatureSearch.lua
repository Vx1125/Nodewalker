local _, NW = ...
local UI, S = NW.UI, NW.STYLE

local function tab(key)
  return function()
    if not NW.TabPage(key) then return false end
    if key == "guide" and NW.Routes and NW.Routes.IsOpen() then NW.Routes.Close() end
    if NW.window:IsShown() then
      NW.ShowTab(key)
    else
      NW.db.settings.lastTab = key
      NW.window:Show()
    end
    return true
  end
end

local function professionKey(craftOnly)
  local key = NW.currentTradeKey or NW.db.settings.profSelected
  local prof = key and NW.PROF_BY_KEY[key]
  if prof and (not craftOnly or prof.kind == "craft") then return key end
  for _, candidate in ipairs(NW.PROFS) do
    if candidate.kind == "craft" and NW.ProfSkill(candidate.key) then return candidate.key end
  end
  return "alchemy"
end

local function profession(view)
  return function()
    local key = professionKey(view == "missing" or view == "profit")
    return NW.Native and NW.Native.Open(key, view) or false
  end
end

-- Suggested results are the first five. Each hit names its destination so players
-- can learn where the tool lives even when they use Search to get there.
local tools = {
  { "Disenchanting ledger", "Enchanting › Profit", "disenchant de ledger bag green greens gear dust essence shard add from bags", function()
    return NW.Native and NW.Native.OpenFeatureRow("enchanting", "profit", "led:all") or false
  end },
  { "Leveling plan", "Professions › Leveling", "level skill guide trainer shopping list crafts rank", profession("leveling") },
  { "Item Finder", "Nodewalker › Item Finder", "material reagent ingredient find gather vendor farm drop source", tab("guide") },
  { "Gathering routes", "Item Finder › Routes", "route map farm gather optimize path node loop record", function()
    if not NW.ShowRoutes then return false end
    NW.ShowRoutes(false)
    return true
  end },
  { "Map & Overlay", "Settings › Map & Overlay", "hud map overlay compass minimap tracker visibility terrain opacity", tab("map") },
  { "Missing recipes", "Professions › Missing", "unlearned train recipe completion source", profession("missing") },
  { "Crafting profit", "Professions › Profit", "auction value gold pricing price cost market", profession("profit") },
  { "Profession cooldowns", "Professions › Cooldowns", "cooldown timer transmute mooncloth salt", profession("cooldowns") },
  { "Characters", "Professions › Characters", "alt account snapshots learned recipes stock shopping list", profession("characters") },
  { "Fishing journal", "Fishing › Journal", "fish fishing catches locations bait lure", function()
    if not NW.OpenFishJournal then return false end
    NW.OpenFishJournal()
    return true
  end },
  { "Guild crafters", "Guild recipe directory", "guild crafter recipes sharing nwguild", function()
    if not NW.OpenGuildDirectory then return false end
    NW.OpenGuildDirectory()
    return true
  end },
  { "Consumes", "Nodewalker › Consumes", "consumables buff flasks potions raid prep", tab("consumes") },
  { "Gathering settings", "Settings › Gathering", "gather herbs ore nodes alerts tracking", tab("gather") },
  { "Import GatherMate2", "Settings › Data & Integrations", "import data pack gather mate spots nodes integrations", tab("data") },
  { "Tooltip settings", "Settings › Tooltips", "tooltip hover gold prices material hints", tab("tips") },
  { "Quick tour", "Nodewalker › Getting started", "tutorial help first run beginner getting started", function()
    if not NW.OpenQuickTour then return false end
    NW.OpenQuickTour()
    return true
  end, function() return NW.OpenQuickTour ~= nil end },
}

local function normalize(text)
  return (text:lower():gsub("[%p%s]+", " "):match("^%s*(.-)%s*$"))
end

local function matches(text)
  local query = normalize(text)
  local found = {}
  for index, tool in ipairs(tools) do
    if (not tool[5] or tool[5]()) and (query ~= "" or index <= 5) then
      local name = normalize(tool[1])
      local haystack = name .. " " .. normalize(tool[2] .. " " .. tool[3])
      local match = true
      for token in query:gmatch("%S+") do
        if not haystack:find(token, 1, true) then match = false break end
      end
      if match then
        local rank = name == query and 0 or (name:find(query, 1, true) == 1 and 1 or 2)
        found[#found + 1] = { tool = tool, rank = rank, index = index }
      end
    end
  end
  table.sort(found, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.index < b.index
  end)
  return found
end

local WIDTH, HEIGHT, ROW_H = 480, 360, 36
local win, input, status, scroll, child
local rows, selected, results = {}, 1, {}

local function selectResult(index)
  selected = math.max(1, math.min(#results, index))
  for i, row in ipairs(rows) do row:SetSelected(i == selected and results[i] ~= nil) end
  if not results[selected] then return end
  local top = (selected - 1) * ROW_H
  local height = scroll:GetHeight()
  local offset = scroll:GetVerticalScroll()
  if top < offset then scroll:SetVerticalScroll(top)
  elseif top + ROW_H > offset + height then scroll:SetVerticalScroll(top + ROW_H - height) end
end

local function activate(index)
  local hit = results[index]
  if not hit then return end
  if InCombatLockdown and InCombatLockdown() then
    status:SetText("Open this tool after combat.")
    return
  end
  if hit.tool[4]() == false then
    status:SetText("This tool is unavailable in the current window.")
    return
  end
  win:Hide()
end

local function refresh()
  results = matches(input:GetText() or "")
  for i, result in ipairs(results) do
    local row = rows[i]
    if not row then
      row = CreateFrame("Button", nil, child)
      row:SetSize(WIDTH - 50, ROW_H)
      row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
      UI.RowHighlight(row)
      row.title = UI.Text(row, 13, S.gold)
      row.title:SetPoint("TOPLEFT", 10, -3)
      row.title:SetPoint("TOPRIGHT", -8, -3)
      row.title:SetWordWrap(false)
      row:SetFontString(row.title)
      row.path = UI.Text(row, 11, S.dim)
      row.path:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
      row.index = i
      row:SetScript("OnClick", function(self) activate(self.index) end)
      rows[i] = row
    end
    row:SetText(result.tool[1])
    row.path:SetText(result.tool[2])
    row:Show()
  end
  for i = #results + 1, #rows do rows[i]:Hide() end
  child:SetHeight(math.max(1, #results * ROW_H))
  scroll:SetVerticalScroll(0)
  selectResult(1)
  if #results == 0 then
    status:SetText("No tools found. Try \"disenchant\", \"routes\", or \"overlay\".")
  elseif normalize(input:GetText() or "") == "" then
    status:SetText("Suggested tools")
  else
    status:SetText(("%d result%s"):format(#results, #results == 1 and "" or "s"))
  end
end

local function build()
  win = UI.Panel("NodewalkerFeatureSearch", UIParent, WIDTH, HEIGHT)
  win:SetPoint("CENTER")
  win:SetFrameStrata("DIALOG")
  win:SetToplevel(true)
  win:SetClampedToScreen(true)
  win:EnableMouse(true)
  win:Hide()
  tinsert(UISpecialFrames, win:GetName())
  local close = UI.Close(win, function() win:Hide() end)
  close:SetPoint("TOPRIGHT", -6, -6)
  local title = UI.Text(win, 15, S.gold)
  title:SetPoint("TOPLEFT", 16, -14)
  title:SetText("Find a Nodewalker tool")
  input = UI.EditBox(win, WIDTH - 36, 26, true)
  input:SetPoint("TOPLEFT", 18, -42)
  input:SetMaxLetters(80)
  if input.Instructions then input.Instructions:SetText("Try disenchant, routes, or leveling") end
  status = UI.Text(win, 11, S.dim)
  status:SetPoint("TOPLEFT", 18, -77)
  scroll = CreateFrame("ScrollFrame", nil, win)
  scroll:SetPoint("TOPLEFT", 18, -99)
  scroll:SetPoint("BOTTOMRIGHT", -30, 14)
  child = CreateFrame("Frame", nil, scroll)
  child:SetSize(WIDTH - 50, 1)
  scroll:SetScrollChild(child)
  UI.ScrollBar(scroll, 6)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, delta)
    local limit = math.max(0, child:GetHeight() - self:GetHeight())
    self:SetVerticalScroll(math.max(0, math.min(limit, self:GetVerticalScroll() - delta * ROW_H)))
  end)
  input:HookScript("OnTextChanged", refresh)
  input:SetScript("OnArrowPressed", function(_, direction)
    if direction == "UP" then selectResult(selected - 1)
    elseif direction == "DOWN" then selectResult(selected + 1) end
  end)
  input:SetScript("OnEnterPressed", function() activate(selected) end)
  input:SetScript("OnEscapePressed", function() win:Hide() end)
  win:SetScript("OnHide", function() input:ClearFocus() end)
end

function NW.OpenFeatureSearch(query)
  if not NW.db then return end
  if not win then build() end
  input:SetText(query or "")
  win:Show()
  refresh()
  input:SetFocus()
  input:HighlightText()
end

function NW.AttachFeatureSearchButton(parent)
  local button = UI.Button(parent, "Search tools", 106, function() NW.OpenFeatureSearch() end, 20)
  button:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -33, -2)
  button:SetFrameLevel(parent:GetFrameLevel() + 12)
  UI.Tip(button, "Search Nodewalker", "Find a tool or setting by name, then open its page.")
  return button
end

NW.AttachFeatureSearchButton(NW.window)
