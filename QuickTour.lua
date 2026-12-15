local _, NW = ...
local UI, S = NW.UI, NW.STYLE
local tour, queued

local function findTool()
  tour:Hide()
  if NW.OpenFeatureSearch then
    NW.OpenFeatureSearch()
  elseif NW.window:IsShown() then
    NW.ShowTab("guide")
  else
    NW.ToggleWindow("guide")
  end
end

function NW.OpenQuickTour()
  if not NW.db then return end
  if not tour then
    tour = UI.Panel("NodewalkerQuickTour", UIParent, 404, 248)
    tour:SetPoint("TOP", UIParent, "TOP", 0, -65)
    tour:SetFrameStrata("DIALOG")
    tour:SetClampedToScreen(true)
    tour:EnableMouse(true)
    if UISpecialFrames then table.insert(UISpecialFrames, tour:GetName()) end
    local close = UI.Close(tour, function() tour:Hide() end)
    close:SetPoint("TOPRIGHT", -5, -5)

    local title = UI.Text(tour, 15, S.gold)
    title:SetPoint("TOPLEFT", 17, -15)
    title:SetText("Welcome to Nodewalker")
    local steps = {
      { "Make something", "Select a recipe in Leveling, Missing, or Profit. Farm materials appears when you need reagents." },
      { "Go gathering", "Choose a material and zone in Item Finder. Review a route before starting it." },
      { "Know where to look", "Use Search tools to open features such as Disenchanting, Fishing, or overlay settings." },
    }
    for i, step in ipairs(steps) do
      local heading = UI.Text(tour, 12, S.gold)
      heading:SetPoint("TOPLEFT", 17, -43 - (i - 1) * 48)
      heading:SetText(step[1])
      local text = UI.Text(tour, 12, S.text)
      text:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -3)
      text:SetWidth(369)
      text:SetWordWrap(true)
      text:SetText(step[2])
    end

    local done = UI.Button(tour, "Done", 76, function() tour:Hide() end, 24)
    done:SetPoint("BOTTOMRIGHT", -17, 14)
    local find = UI.Button(tour, "Find a tool", 108, findTool, 24, "primary")
    find:SetPoint("RIGHT", done, "LEFT", -8, 0)
    local hint = UI.Text(tour, 11, S.dim)
    hint:SetPoint("BOTTOMLEFT", 17, 21)
    hint:SetText("Replay in Settings › General.")
  end
  NW.db.quickTourSeen = true
  tour:Show()
end

local function offer()
  if queued or not NW.db or NW.db.quickTourSeen then return end
  queued = true
  C_Timer.After(0, function()
    queued = nil
    if NW.db.quickTourSeen or (InCombatLockdown and InCombatLockdown()) then return end
    if NW.window:IsVisible() or (ProfessionsFrame and ProfessionsFrame:IsVisible()) then
      NW.OpenQuickTour()
    end
  end)
end

table.insert(NW.OnLoad, function() NW.window:HookScript("OnShow", offer) end)
NW.On("TRADE_SKILL_SHOW", offer)
NW.On("CRAFT_SHOW", offer)
SLASH_NODEWALKERTOUR1 = "/nwtour"
SlashCmdList.NODEWALKERTOUR = NW.OpenQuickTour
