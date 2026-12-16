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
  { "Fishing journal", "Cooking > Leveling", "fish fishing catches locations bait lure", function()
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

local function wordScore(text, token)
  local partial = false
  for word in text:gmatch("%S+") do
    if word == token then return 3 end
    if word:sub(1, #token) == token then partial = true end
  end
  if partial then return 2 end
  return text:find(token, 1, true) and 1 or 0
end

local optionTools
local function searchableSettings()
  if optionTools then return optionTools end
  optionTools = {}
  for _, entry in ipairs(NW.SearchableOptions and NW.SearchableOptions() or {}) do
    optionTools[#optionTools + 1] = { entry.label, "Settings › " .. entry.page.searchLabel, entry.hint,
      function() return NW.OpenSearchOption(entry) end }
  end
  return optionTools
end

local function matches(text)
  local query, found = normalize(text), {}
  local tokens = {}
  for token in query:gmatch("%S+") do tokens[#tokens + 1] = token end
  local function include(tool)
    if not tool.words then tool.words = { normalize(tool[1]), normalize(tool[2]), normalize(tool[3]) } end
    local name, path, aliases = unpack(tool.words)
    local score = 0
    for _, token in ipairs(tokens) do
      local best = math.max(wordScore(name, token) * 4, wordScore(aliases, token) * 2, wordScore(path, token))
      if best == 0 then return end
      score = score + best
    end
    if query ~= "" then
      if name == query then score = score + 100
      elseif name:sub(1, #query) == query then score = score + 15 end
    end
    found[#found + 1] = { tool = tool, score = score, index = #found + 1 }
  end

  for index, tool in ipairs(tools) do
    if (not tool[5] or tool[5]()) and (query ~= "" or index <= 5) then include(tool) end
  end
  if query ~= "" then
    for _, tool in ipairs(searchableSettings()) do include(tool) end
  end
  table.sort(found, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.index < b.index
  end)
  return found, query
end

local WIDTH, HEIGHT, ROW_H = 480, 360, 36
local win, input, status, scroll, child, clear
local activeInput, title, close, keys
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
  local query
  local text = activeInput:GetText() or ""
  local inline = activeInput ~= input
  results, query = matches(text)
  if clear then clear:SetShown(not inline and text ~= "") end
  -- Keep the field in place while its results grow underneath it.
  win:SetHeight(math.min(HEIGHT, (inline and 42 or 130) + math.max(1, #results) * ROW_H))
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
    local title = result.tool[1]
    local a = query ~= "" and title:lower():find(query, 1, true)
    if a then
      local b = a + #query - 1
      title = title:sub(1, a - 1) .. "|cffffefba" .. title:sub(a, b) .. "|r" .. title:sub(b + 1)
    end
    row:SetText(title)
    row.path:SetText(result.tool[2])
    row:Show()
  end
  for i = #results + 1, #rows do rows[i]:Hide() end
  child:SetHeight(math.max(1, #results * ROW_H))
  scroll:SetVerticalScroll(0)
  selectResult(1)
  if #results == 0 then
    status:SetText("No matches. Try a shorter term or a setting name.")
  elseif query == "" then
    status:SetText("Suggested tools")
  else
    status:SetText(("%d result%s"):format(#results, #results == 1 and "" or "s"))
  end
end

local function bindInput(field)
  field:SetMaxLetters(80)
  field:HookScript("OnTextChanged", function(self)
    if activeInput == self then refresh() end
  end)
  field:SetScript("OnArrowPressed", function(self, direction)
    if activeInput ~= self then return end
    if direction == "UP" then selectResult(selected - 1)
    elseif direction == "DOWN" then selectResult(selected + 1) end
  end)
  field:SetScript("OnEnterPressed", function(self)
    if activeInput == self then activate(selected) end
  end)
  field:SetScript("OnEscapePressed", function(self)
    if activeInput == self then win:Hide() end
  end)
end

local function build()
  win = UI.Panel("NodewalkerFeatureSearch", UIParent, WIDTH, HEIGHT)
  win:SetFrameStrata("DIALOG")
  win:SetToplevel(true)
  win:SetClampedToScreen(true)
  win:EnableMouse(true)
  win:Hide()
  tinsert(UISpecialFrames, win:GetName())
  close = UI.Close(win, function() win:Hide() end)
  close:SetPoint("TOPRIGHT", -6, -6)
  title = UI.Text(win, 15, S.gold)
  title:SetPoint("TOPLEFT", 16, -14)
  title:SetText("Find a Nodewalker tool")
  input = UI.EditBox(win, WIDTH - 36, 26, true)
  input:SetPoint("TOPLEFT", 18, -42)
  bindInput(input)
  if input.Instructions then input.Instructions:SetText("Try disenchant, routes, or terrain opacity") end
  if not input.ClearButton then
    input:SetWidth(WIDTH - 64)
    clear = UI.Close(win, function()
      input:SetText("")
      input:SetFocus()
    end, 22)
    clear:SetPoint("LEFT", input, "RIGHT", 4, 0)
    UI.Tip(clear, "Clear search")
  end
  status = UI.Text(win, 11, S.dim)
  scroll = CreateFrame("ScrollFrame", nil, win)
  keys = UI.Text(win, 11, S.dim)
  keys:SetPoint("BOTTOMLEFT", 18, 9)
  keys:SetText("Up/Down to select  ·  Enter to open  ·  Esc to close")
  child = CreateFrame("Frame", nil, scroll)
  child:SetSize(WIDTH - 50, 1)
  scroll:SetScrollChild(child)
  UI.ScrollBar(scroll, 6)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, delta)
    local limit = math.max(0, child:GetHeight() - self:GetHeight())
    self:SetVerticalScroll(math.max(0, math.min(limit, self:GetVerticalScroll() - delta * ROW_H)))
  end)
  win:SetScript("OnEvent", function()
    for _, focus in ipairs(GetMouseFoci()) do
      while focus do
        if focus == win or focus == activeInput then return end
        focus = focus:GetParent()
      end
    end
    win:Hide()
  end)
  win:SetScript("OnHide", function()
    win:UnregisterEvent("GLOBAL_MOUSE_DOWN")
    local field = activeInput
    activeInput = nil
    if field then
      field:ClearFocus()
      field:SetText("")
    end
  end)
end

local function showResults(field)
  if activeInput and activeInput ~= field then win:Hide() end
  activeInput = field
  local inline = field ~= input
  win:ClearAllPoints()
  if inline then
    win:SetPoint("TOPRIGHT", field, "BOTTOMRIGHT", 0, -5)
    if GetMouseFoci then win:RegisterEvent("GLOBAL_MOUSE_DOWN") end
  else
    win:SetPoint("TOP", UIParent, "CENTER", 0, 180)
  end
  input:SetShown(not inline)
  title:SetShown(not inline)
  close:SetShown(not inline)
  keys:SetShown(not inline)
  status:SetPoint("TOPLEFT", 18, inline and -11 or -77)
  scroll:SetPoint("TOPLEFT", 18, inline and -27 or -99)
  scroll:SetPoint("BOTTOMRIGHT", -30, inline and 14 or 29)
  win:Show()
  refresh()
end

function NW.OpenFeatureSearch(query)
  if not NW.db then return end
  if not win then build() end
  showResults(input)
  input:SetText(query or "")
  input:SetFocus()
  input:HighlightText()
end

function NW.AttachFeatureSearch(parent)
  local field = UI.EditBox(parent, 176, 20, true)
  field:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -34, -2)
  field:SetFrameLevel(parent:GetFrameLevel() + 12)
  if field.Instructions then field.Instructions:SetText("Search tools and settings") end
  parent.nwFeatureSearch = field
  bindInput(field)
  field:HookScript("OnEditFocusGained", function(self)
    if not NW.db then return end
    if not win then build() end
    showResults(self)
  end)
  parent:HookScript("OnHide", function()
    if activeInput == field then win:Hide() end
  end)
end

NW.AttachFeatureSearch(NW.window)
