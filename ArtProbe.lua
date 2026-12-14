local ADDON, NW = ...

------------------------------------------------------------------------
-- /nw art [FrameName]: the art, fonts and templates a Blizzard window uses,
-- in a box to copy. Default: the Professions windows (open one first).
-- For building Nodewalker's look from the game's own pieces.
------------------------------------------------------------------------

-- Templates Nodewalker may build on: which ones this client has
local TEMPLATES = {
  { "Frame", "ButtonFrameTemplate" }, { "Frame", "PortraitFrameTemplate" }, { "Frame", "PortraitFrameFlatTemplate" },
  { "Frame", "DefaultPanelTemplate" }, { "Frame", "DefaultPanelFlatTemplate" },
  { "Frame", "InsetFrameTemplate" }, { "Frame", "InsetFrameTemplate3" },
  { "Frame", "TooltipBackdropTemplate" }, { "Frame", "DialogBorderTemplate" }, { "Frame", "DialogBorderDarkTemplate" },
  { "Button", "UIPanelButtonTemplate" }, { "Button", "UIPanelCloseButton" }, { "Button", "UIPanelCloseButtonDefaultAnchors" },
  { "Button", "UIMenuButtonStretchTemplate" }, { "Button", "UIPanelSquareButton" },
  { "Button", "PanelTabButtonTemplate" }, { "Button", "PanelTopTabButtonTemplate" }, { "Button", "LargeSideTabButtonTemplate" },
  { "DropdownButton", "WowStyle1DropdownTemplate" }, { "DropdownButton", "WowStyle1FilterDropdownTemplate" },
  { "DropdownButton", "WowStyle2DropdownTemplate" },
  { "CheckButton", "UICheckButtonTemplate" }, { "CheckButton", "UIRadioButtonTemplate" },
  { "EditBox", "SearchBoxTemplate" }, { "EditBox", "InputBoxTemplate" }, { "EditBox", "InputBoxInstructionsTemplate" },
  { "EditBox", "NumericInputSpinnerTemplate" },
  { "Slider", "MinimalSliderTemplate" }, { "Slider", "UISliderTemplate" }, { "Slider", "OptionsSliderTemplate" },
  { "Frame", "MinimalSliderWithSteppersTemplate" },
  { "EventFrame", "MinimalScrollBar" }, { "EventFrame", "WowTrimScrollBar" },
  { "Frame", "WowScrollBoxList" }, { "Frame", "WowScrollBox" },
  { "ScrollFrame", "ScrollFrameTemplate" }, { "ScrollFrame", "UIPanelScrollFrameTemplate" },
  { "Frame", "ProfessionsRankBarTemplate" },
  -- (the UI polish pass: each one has a fallback; this says which ones this client has)
  { "Button", "ProfessionsOutputButtonTemplate" }, { "CheckButton", "CheckboxWithLabelTemplate" },
  { "Button", "SharedButtonSmallTemplate" }, { "Button", "MinimalTabTemplate" }, { "Button", "ListHeaderVisualTemplate" }, { "Button", "ProfessionsButtonTemplate" }, { "Button", "TabSystemButtonTemplate" },
}

-- Atlases worth knowing about that the walk may not reach
local ATLASES = {
  "Options_HorizontalDivider", "Options_ListExpand_Right", "Options_ListExpand_Right_Expanded",
  "Options_ListExpand_Down", "UI-Frame-Bar-Fill-Blue", "common-dropdown-a-button", "common-dropdown-textholder",
  "checkbox-minimal", "checkmark-minimal", "common-search-border", "common-search-magnifyingglass",
  -- (the UI polish pass: each one has a flat fallback; /nw art says which this client has)
  "Profession-Background-Template2", "Professions-Icon-Skill-High", "Professions-Icon-Skill-Medium", "Professions-Icon-Skill-Low",
  "Professions-Slot-bg", "Professions-Slot-Frame", "Professions_Recipe_Hover", "Professions_Recipe_Active",
  "common-button-list-collapseExpand", "common-button-list-plus", "common-button-list-minus",
}

local ADDONS = { "Blizzard_Professions", "Blizzard_ProfessionsTemplates", "Blizzard_ProfessionsBook", "Blizzard_Menu" }

local function nameOf(o)
  local n = o.GetDebugName and o:GetDebugName()
  if not n or n == "" then n = o.GetName and o:GetName() end
  return n or ("<" .. (o.GetObjectType and o:GetObjectType() or "?") .. ">")
end

local function round(v) return math.floor((v or 0) + 0.5) end
local function hex(r, g, b) return ("%02x%02x%02x"):format(round((r or 1) * 255), round((g or 1) * 255), round((b or 1) * 255)) end

local function probe(root, seen, found)
  local function add(key, owner, extra, hidden)
    local e = found[key]
    if not e then
      e = { n = 0, owners = {}, extra = extra }
      found[key] = e
    end
    e.n = e.n + 1
    if #e.owners < 2 then e.owners[#e.owners + 1] = owner .. (hidden and " (hidden)" or "") end
  end
  local function region(r, hidden)
    local t = r.GetObjectType and r:GetObjectType()
    local owner = nameOf(r)
    local w, h = r:GetSize()
    local size = ("%dx%d"):format(round(w), round(h))
    hidden = hidden or not r:IsShown()
    if t == "Texture" or t == "MaskTexture" then
      local atlas = r.GetAtlas and r:GetAtlas()
      if atlas and atlas ~= "" then
        add("atlas  " .. atlas, owner, size, hidden)
      else
        local tex = r:GetTexture()
        if tex then
          local l, tp, _, b, rt = r:GetTexCoord()
          local tc = (l == 0 and tp == 0 and rt == 1 and b == 1) and "" or
            ("  coords %.3f %.3f %.3f %.3f"):format(l, rt, tp, b)
          add("file   " .. tostring(tex), owner, size .. tc, hidden)
        end
      end
    elseif t == "FontString" then
      local fo = r:GetFontObject()
      local fname = fo and fo.GetName and fo:GetName()
      local _, fsize, flags = r:GetFont()
      local cr, cg, cb = r:GetTextColor()
      local sample = (r:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):sub(1, 24)
      add(("font   %s  %d%s  #%s"):format(fname or "(no font object)", round(fsize),
        (flags and flags ~= "") and (" " .. flags) or "", hex(cr, cg, cb)),
        owner, sample ~= "" and ('"' .. sample .. '"') or nil, hidden)
    end
  end
  local function walk(f, hidden)
    if not f or seen[f] then return end
    seen[f] = true
    hidden = hidden or (f.IsShown and not f:IsShown())
    if type(f.layoutType) == "string" then add("nineslice  " .. f.layoutType, nameOf(f), nil, hidden) end
    if f.GetRegions then for _, r in ipairs({ f:GetRegions() }) do region(r, hidden) end end
    if f.GetChildren then for _, c in ipairs({ f:GetChildren() }) do walk(c, hidden) end end
  end
  walk(root)
end

local function resolve(path)
  local f
  for part in path:gmatch("[^%.]+") do
    f = (f == nil) and _G[part] or (type(f) == "table" and f[part]) or nil
    if not f then return nil end
  end
  return type(f) == "table" and f.GetObjectType and f or nil
end

local box
local function showText(text)
  if not box then
    local UI, S = NW.UI, NW.STYLE
    box = UI.Panel("NodewalkerArtProbe", UIParent, 820, 560)
    box:SetPoint("CENTER")
    box:SetFrameStrata("DIALOG")
    box:SetMovable(true)
    box:EnableMouse(true)
    box:RegisterForDrag("LeftButton")
    box:SetScript("OnDragStart", box.StartMoving)
    box:SetScript("OnDragStop", box.StopMovingOrSizing)
    tinsert(UISpecialFrames, "NodewalkerArtProbe")
    local title = UI.Text(box, 13, S.gold)
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Nodewalker art  ·  Ctrl+A, Ctrl+C to copy")
    box.titleText = title
    local close = UI.Close(box, function() box:Hide() end, 24)
    close:SetPoint("TOPRIGHT", -4, -4)
    local sf = CreateFrame("ScrollFrame", nil, box)
    sf:SetPoint("TOPLEFT", 10, -34)
    sf:SetPoint("BOTTOMRIGHT", -10, 10)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(0)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(790)
    eb:SetScript("OnEscapePressed", function() box:Hide() end)
    sf:SetScrollChild(eb)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, d)
      local v = math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * 60))
      self:SetVerticalScroll(v)
    end)
    box.eb = eb
  end
  box.eb:SetText(text)
  box:Show()
  box.eb:SetFocus()
  box.eb:HighlightText()
end

-- (also used by /nw check)
function NW.ShowCopyText(text, title)
  showText(text)
  if title and box and box.titleText then box.titleText:SetText(title) end
end

function NW.ArtProbe(path)
  local roots = {}
  if path and path ~= "" then
    local f = resolve(path)
    if not f then NW.Print(("No frame called %s."):format(path)) return end
    roots[1] = f
  else
    for _, n in ipairs({ "ProfessionsFrame", "ProfessionsBookFrame" }) do
      if _G[n] then roots[#roots + 1] = _G[n] end
    end
    if #roots == 0 then
      NW.Print("Open your Professions window first, or /nw art <FrameName>.")
      return
    end
  end

  local out = {}
  local function line(s) out[#out + 1] = s end
  local version, build, _, iface = GetBuildInfo()
  line(("Client %s (%s), interface %s"):format(tostring(version), tostring(build), tostring(iface)))
  for _, a in ipairs(ADDONS) do
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(a)
    line(("addon  %s: %s"):format(a, loaded and "loaded" or "not loaded"))
  end

  for _, root in ipairs(roots) do
    local found = {}
    probe(root, {}, found)
    local keys = {}
    for k in pairs(found) do keys[#keys + 1] = k end
    table.sort(keys)
    line("")
    line(("== %s (%d pieces)"):format(nameOf(root), #keys))
    for _, k in ipairs(keys) do
      local e = found[k]
      line(("%s  x%d  %s%s"):format(k, e.n, e.extra and (e.extra .. "  ") or "", table.concat(e.owners, ", ")))
    end
  end

  line("")
  line("== Templates")
  local holder = CreateFrame("Frame")
  holder:Hide()
  for _, t in ipairs(TEMPLATES) do
    local ok = pcall(CreateFrame, t[1], nil, holder, t[2])
    line(("%s  %s %s"):format(ok and "yes" or "no ", t[2], "(" .. t[1] .. ")"))
  end

  line("")
  line("== Atlases")
  for _, a in ipairs(ATLASES) do
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(a)
    line(("%s  %s%s"):format(info and "yes" or "no ", a, info and (" %dx%d"):format(info.width or 0, info.height or 0) or ""))
  end

  showText(table.concat(out, "\n"))
end
