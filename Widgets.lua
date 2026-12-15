local ADDON, NW = ...

------------------------------------------------------------------------
-- Widget kit and the main Nodewalker window, built from the game's own
-- templates and art (the Professions window's look). Any piece the client
-- lacks falls back to a plain flat version, so nothing breaks.
------------------------------------------------------------------------
local WHITE = "Interface\\Buttons\\WHITE8X8"
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

-- the game's font colours, read from the client where it has them
local function rgb(c, r, g, b)
  if c and c.GetRGB then local x, y, z = c:GetRGB(); return { x, y, z, 1 } end
  return { r, g, b, 1 }
end
local function hex(c) return ("|cff%02x%02x%02x"):format(c[1] * 255, c[2] * 255, c[3] * 255) end

local S = {
  -- fills for pieces still drawn flat (fallbacks and pages not yet restyled)
  bg       = { 0.035, 0.035, 0.035, 0.92 },
  cell     = { 0.06, 0.06, 0.06, 0.85 },
  header   = { 0.10, 0.08, 0.06, 0.95 },
  edge     = { 0.29, 0.25, 0.20, 1 },
  hover    = { 0.14, 0.12, 0.09, 1 },
  select   = { 0.22, 0.17, 0.08, 1 },
  sunk     = { 0.02, 0.02, 0.02, 0.85 },
  alt      = { 1, 1, 1, 0 },
  sep      = { 0.29, 0.25, 0.20, 0.8 },
  -- text: gold labels, white values, grey notes
  gold     = rgb(NORMAL_FONT_COLOR, 1, 0.82, 0),
  text     = rgb(HIGHLIGHT_FONT_COLOR, 1, 1, 1),
  dim      = rgb(GRAY_FONT_COLOR, 0.5, 0.5, 0.5),
  disabled = rgb(DISABLED_FONT_COLOR, 0.5, 0.5, 0.5),
  bad      = rgb(RED_FONT_COLOR, 1, 0.125, 0.125),
  good     = rgb(GREEN_FONT_COLOR, 0.1, 1, 0.1),
  -- one meaning each (the client's own values where it has them):
  -- a recipe row's name, a warning that isn't an error, the skill-up chances
  recipe   = rgb(PROFESSION_RECIPE_COLOR, 1, 1, 1),
  yellow   = rgb(YELLOW_FONT_COLOR, 1, 1, 0),
  lightgray = rgb(LIGHTGRAY_FONT_COLOR, 0.75, 0.75, 0.75),
  optimal  = rgb(DIFFICULT_DIFFICULTY_COLOR, 1, 0.5, 0.25),
  medium   = rgb(FAIR_DIFFICULTY_COLOR, 1, 1, 0),
  easy     = rgb(EASY_DIFFICULTY_COLOR, 0.25, 0.75, 0.25),
}
S.red, S.green = S.bad, S.good -- short, unmet, a loss / ready, done, a gain
S.HEX = { gold = hex(S.gold), text = hex(S.text), dim = hex(S.dim), good = hex(S.good), bad = hex(S.bad),
  red = hex(S.bad), green = hex(S.good), yellow = hex(S.yellow), disabled = hex(S.disabled) }
S.PAD, S.GAP, S.ROW_H, S.ICON = 16, 10, 34, 24
NW.STYLE = S

local UI = {}
NW.UI = UI
UI.FONT = FONT

-- does the client have this atlas / template?
local function hasAtlas(name)
  return name and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end
UI.HasAtlas = hasAtlas
local function make(kind, name, parent, template)
  local ok, f = pcall(CreateFrame, kind, name, parent, template)
  if ok then return f end
end
UI.TryTemplate = make
-- set an atlas if the client has it; returns whether it did
local function atlas(tex, name, useSize)
  if not hasAtlas(name) then return false end
  tex:SetAtlas(name, useSize and true or false)
  return true
end
UI.SetAtlas = atlas

-- Older code tints borders and fills on kit pieces; on game art that means nothing,
-- except a gold edge, which was "this one is on": the button lights up instead.
local function isGold(r, g, b)
  if type(r) == "table" then r, g, b = r[1], r[2], r[3] end
  return r and math.abs(r - S.gold[1]) < 0.01 and math.abs(g - S.gold[2]) < 0.01 and math.abs(b - S.gold[3]) < 0.01
end
local function backdropShim(f)
  f.SetBackdrop = function() end
  f.SetBackdropColor = function() end
  f.SetBackdropBorderColor = function(self, r, g, b)
    if self.LockHighlight and self.UnlockHighlight then
      if isGold(r, g, b) then self:LockHighlight() else self:UnlockHighlight() end
    end
  end
end

-- Tint a piece's edge where it has one; on game art a gold edge lights the
-- button instead. Never errors, whatever the piece is.
function UI.Edge(f, r, g, b, a)
  if type(r) == "table" then r, g, b, a = r[1], r[2], r[3], r[4] end
  if f.LockHighlight and not f.backdropInfo then
    if isGold(r, g, b) then f:LockHighlight() else f:UnlockHighlight() end
    return
  end
  if f.SetBackdropBorderColor then pcall(f.SetBackdropBorderColor, f, r, g, b, a) end
end

local FLAT = { bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 }
function UI.Flat(f, bg, edge)
  if not f.SetBackdrop then Mixin(f, BackdropTemplateMixin) end
  f:SetBackdrop(FLAT)
  f:SetBackdropColor(unpack(bg or S.cell))
  f:SetBackdropBorderColor(unpack(edge or S.edge))
end

------------------------------------------------------------------------
-- Panels
------------------------------------------------------------------------
-- A floating panel (menus, small windows): the game's dark dialog box
function UI.Panel(name, parent, w, h)
  local f = CreateFrame("Frame", name, parent or UIParent, "BackdropTemplate")
  if w then f:SetSize(w, h) end
  local border = make("Frame", nil, f, "DialogBorderDarkTemplate")
  if border then
    border:SetAllPoints()
    f.Border = border
    backdropShim(f)
  else
    UI.Flat(f, S.bg, S.edge)
  end
  return f
end

-- A sunken content box (lists, maps): the game's inset frame
function UI.Box(parent, w, h)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  if w then f:SetSize(w, h) end
  local inset = make("Frame", nil, f, "InsetFrameTemplate")
  if inset then
    inset:SetAllPoints()
    f.Inset = inset
    backdropShim(f)
  else
    UI.Flat(f, S.sunk, S.edge)
  end
  return f
end

-- A profession's own background art in a box (Professions' recipe card art).
-- prof: the profession's English name (Enum.Profession key), or nil for the plain one.
function UI.ProfessionBackground(tex, prof)
  for _, fmt in ipairs({ "Profession-background-card-%s", "Professions-Recipe-Background-%s" }) do
    if prof and atlas(tex, fmt:format(prof)) then return true end
  end
  return atlas(tex, "Professions-Recipe-Background") or atlas(tex, "Professions-background-summarylist")
end

------------------------------------------------------------------------
-- Text
------------------------------------------------------------------------
-- Set a line's text at its size; if it doesn't fit its width, a point or two
-- smaller (never under min). Lines that still don't fit stay cut, with the
-- whole text on hover where the row has a tooltip.
function UI.FitText(fs, text, size, min)
  local font, _, flags = fs:GetFont()
  fs:SetFont(font or FONT, size, flags or "")
  fs:SetText(text or "")
  local w = fs:GetWidth() or 0
  if w <= 0 then return end
  for s = size - 1, min or (size - 2), -1 do
    if (fs:GetStringWidth() or 0) <= w then return end
    fs:SetFont(font or FONT, s, flags or "")
  end
end

-- Text in the game's own font objects: the size picks the object (10 Small, 11 Small2,
-- 12 plain, 13-14 Med2, 15 and up Large), the colour its kind (gold Normal, white Highlight,
-- grey Disable); any other colour is set on top. flags (OUTLINE) keep the object's font and size.
-- A client without the object: the old way, the standard font at that size.
local function textObject(size, c)
  local kind = (c == S.gold and "Normal") or ((c == S.dim or c == S.disabled) and "Disable") or "Highlight"
  local n
  if size <= 10 then n = "GameFont%sSmall"
  elseif size <= 11 then n = "GameFont%sSmall2"
  elseif size <= 12 then n = "GameFont%s"
  elseif size <= 14 then n = "GameFont%sMed2"
  else n = "GameFont%sLarge" end
  n = n:format(kind)
  return _G[n] and n or nil, kind
end
function UI.Text(parent, size, color, justify, flags)
  local c = color or S.text
  local obj, kind = textObject(size or 12, c)
  local fs = parent:CreateFontString(nil, "OVERLAY", obj or "GameFontNormal")
  if obj then
    if flags and flags ~= "" then
      local f, sz = fs:GetFont()
      fs:SetFont(f or FONT, sz or size or 12, flags)
    end
    -- (the object's own colour is the one asked for; anything else on top)
    if not (c == S.gold or c == S.text or c == S.dim or c == S.disabled) then fs:SetTextColor(c[1], c[2], c[3], c[4] or 1) end
  else
    fs:SetFont(FONT, size or 12, flags or "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  end
  fs:SetJustifyH(justify or "LEFT")
  return fs
end

-- The game's gold divider line (Professions' "Unlearned" divider), one texture
local function divider(parent, layer)
  local t = parent:CreateTexture(nil, layer or "ARTWORK")
  if atlas(t, "Options_HorizontalDivider") then
    t:SetVertexColor(S.gold[1], S.gold[2], S.gold[3], 0.8)
    t:SetHeight(2)
  else
    t:SetColorTexture(unpack(S.sep))
    t:SetHeight(1)
  end
  return t
end
UI.Divider = divider

-- Gold section heading with the game's divider running to the right
function UI.Heading(parent, text, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width or 300, 18)
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.text:SetPoint("LEFT")
  f.text:SetText(text)
  local line = divider(f)
  line:SetPoint("LEFT", f.text, "RIGHT", 8, -1)
  line:SetPoint("RIGHT")
  f.line = line
  return f
end

function UI.Tip(frame, title, body)
  frame:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(type(title) == "function" and title() or title, 1, 1, 1)
    local b = type(body) == "function" and body() or body
    if b then GameTooltip:AddLine(b, NORMAL_FONT_COLOR and NORMAL_FONT_COLOR.r or S.gold[1], NORMAL_FONT_COLOR and NORMAL_FONT_COLOR.g or S.gold[2], NORMAL_FONT_COLOR and NORMAL_FONT_COLOR.b or S.gold[3], true) end
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", GameTooltip_Hide)
end

------------------------------------------------------------------------
-- Button: the game's red panel button (UIPanelButtonTemplate), the one the
-- Professions window uses for Create. style is kept for callers: every style
-- is the same red button; "primary" and "craft" stay as names only.
------------------------------------------------------------------------
local function flatButton(parent, text, w, onClick, h, style)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(w, h or 26)
  local craft = style == "craft"
  -- (solid: a see-through button shows whatever sits behind it)
  local base = craft and { 0.42, 0.07, 0.05, 1 } or { S.cell[1], S.cell[2], S.cell[3], 1 }
  local over = craft and { 0.58, 0.11, 0.07, 1 } or S.hover
  UI.Flat(b, base, S.edge)
  local fs = UI.Text(b, 12, S.gold, "CENTER")
  fs:SetPoint("LEFT", 6, 0)
  fs:SetPoint("RIGHT", -6, 0)
  fs:SetWordWrap(false)
  b:SetFontString(fs)
  b:SetText(text or "")
  b.label = fs
  b:SetScript("OnEnter", function(self) if self:IsEnabled() then self:SetBackdropColor(unpack(over)) end end)
  b:SetScript("OnLeave", function(self) if self:IsEnabled() then self:SetBackdropColor(unpack(base)) end end)
  b:SetScript("OnDisable", function(self) fs:SetTextColor(unpack(S.disabled)); self:SetBackdropColor(unpack(S.sunk)) end)
  b:SetScript("OnEnable", function(self) fs:SetTextColor(unpack(S.gold)); self:SetBackdropColor(unpack(base)) end)
  if onClick then b:SetScript("OnClick", onClick) end
  return b
end

-- Buttons are 22 high in a page's body (UIPanelButtonTemplate), 20 only inside list rows.
-- style "primary": a page's main action, the red three-slice button the Professions window uses
-- for Create (SharedButtonSmallTemplate, 28 high), where the client has it.
function UI.Button(parent, text, w, onClick, h, style)
  if style == "primary" then
    local p = make("Button", nil, parent, "SharedButtonSmallTemplate")
    if p then p:SetText(text or "") end
    local pfs = p and p.GetFontString and p:GetFontString()
    if pfs then
      p:SetSize(w, h or 28)
      p.label = pfs
      pfs:SetWordWrap(false)
      if p.SetMotionScriptsWhileDisabled then p:SetMotionScriptsWhileDisabled(true) end
      backdropShim(p)
      if onClick then p:SetScript("OnClick", onClick) end
      return p
    end
    if p then p:Hide() end
  end
  local b = make("Button", nil, parent, "UIPanelButtonTemplate")
  local fs = b and b.GetFontString and b:GetFontString()
  if not (fs and b:GetNormalTexture()) then
    if b then b:Hide() end -- (not left behind, shown and unplaced, under the parent)
    return flatButton(parent, text, w, onClick, h, style)
  end
  b:SetSize(w, h or 22)
  b:SetText(text or "")
  b.label = fs
  fs:SetWordWrap(false)
  fs:ClearAllPoints()
  fs:SetPoint("LEFT", 6, 0)
  fs:SetPoint("RIGHT", -6, 0)
  if (h or 22) < 20 then b:SetNormalFontObject("GameFontNormalSmall"); b:SetHighlightFontObject("GameFontHighlightSmall"); b:SetDisabledFontObject("GameFontDisableSmall") end
  if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end -- (the tooltip says why)
  backdropShim(b)
  if onClick then b:SetScript("OnClick", onClick) end
  return b
end

------------------------------------------------------------------------
-- Check box: the game's dark minimal check box, gold label. get() -> bool, set(bool)
------------------------------------------------------------------------
function UI.Check(parent, label, get, set, tip)
  local cb = make("CheckButton", nil, parent, "MinimalCheckboxTemplate")
  local game = cb and cb.GetNormalTexture and cb:GetNormalTexture()
  if game then
    cb:SetSize(22, 22)
    for _, t in ipairs({ cb:GetNormalTexture(), cb:GetPushedTexture(), cb:GetHighlightTexture(), cb:GetCheckedTexture(), cb:GetDisabledCheckedTexture() }) do
      if t then t:ClearAllPoints(); t:SetAllPoints() end
    end
  else
    cb = CreateFrame("CheckButton", nil, parent, "BackdropTemplate")
    cb:SetSize(15, 15)
    UI.Flat(cb, S.sunk, S.edge)
    local mark = cb:CreateTexture(nil, "OVERLAY")
    mark:SetSize(20, 20)
    mark:SetPoint("CENTER", 1, 1)
    mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    cb:SetCheckedTexture(mark)
  end
  cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  cb.label:SetJustifyH("LEFT")
  function cb:SetLabel(t)
    self.label:SetText(t)
    self:SetHitRectInsets(-2, -(self.label:GetStringWidth() + 8), -2, -2)
  end
  cb:SetLabel(label)
  function cb:Refresh() self:SetChecked(get() and true or false) end
  cb:SetScript("OnShow", cb.Refresh)
  cb:SetScript("OnClick", function(self)
    if PlaySound and SOUNDKIT then PlaySound(self:GetChecked() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF) end
    set(self:GetChecked() and true or false)
  end)
  cb:SetScript("OnDisable", function(self) self.label:SetFontObject("GameFontDisable") end)
  cb:SetScript("OnEnable", function(self) self.label:SetFontObject("GameFontNormal") end)
  if game then backdropShim(cb) end
  if tip then UI.Tip(cb, label, tip) end
  return cb
end

-- Radio button: the game's round radio. get() -> bool, set()
function UI.Radio(parent, label, get, set, tip)
  local rb = make("CheckButton", nil, parent, "UIRadioButtonTemplate")
  if not rb then return UI.Check(parent, label, get, function() set() end, tip) end
  rb.label = rb.text or _G[(rb:GetName() or "") .. "Text"]
  if not rb.label then
    rb.label = rb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rb.label:SetPoint("LEFT", rb, "RIGHT", 5, 0)
  end
  rb.label:SetFontObject("GameFontNormal")
  function rb:SetLabel(t)
    self.label:SetText(t)
    self:SetHitRectInsets(-2, -(self.label:GetStringWidth() + 8), -2, -2)
  end
  rb:SetLabel(label)
  function rb:Refresh() self:SetChecked(get() and true or false) end
  rb:SetScript("OnShow", rb.Refresh)
  rb:SetScript("OnClick", function(self) set(); self:Refresh() end)
  if tip then UI.Tip(rb, label, tip) end
  return rb
end

------------------------------------------------------------------------
-- Slider: gold label left, white value right, the game's minimal slider bar.
-- fmtValue(v) -> text shown on the right.
------------------------------------------------------------------------
function UI.Slider(parent, width, label, minV, maxV, step, fmtValue, get, set, tip)
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(width, 36)
  holder.label = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  holder.label:SetPoint("TOPLEFT", 0, 0)
  holder.label:SetText(label)
  holder.value = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  holder.value:SetPoint("TOPRIGHT", 0, 0)

  local s = make("Slider", nil, holder, "MinimalSliderTemplate")
  if s and s.Thumb then
    s:SetHeight(19)
  else
    s = CreateFrame("Slider", nil, holder)
    s:SetOrientation("HORIZONTAL")
    s:SetHeight(14)
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(unpack(S.sunk))
    track:SetPoint("LEFT"); track:SetPoint("RIGHT"); track:SetHeight(6)
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(unpack(S.gold))
    thumb:SetSize(8, 14)
    s:SetThumbTexture(thumb)
  end
  s:SetPoint("BOTTOMLEFT", 0, 0)
  s:SetPoint("BOTTOMRIGHT", 0, 0)
  s:SetHitRectInsets(0, 0, -4, -4)
  s:SetMinMaxValues(minV, maxV)
  s:SetValueStep(step)
  s:SetObeyStepOnDrag(true)
  local function show(v) holder.value:SetText(fmtValue(v)) end
  s:SetScript("OnValueChanged", function(_, v, userInput)
    v = math.floor(v / step + 0.5) * step
    show(v)
    if userInput then set(v) end
  end)
  s:EnableMouseWheel(true)
  s:SetScript("OnMouseWheel", function(self, d)
    local v = math.max(minV, math.min(maxV, self:GetValue() + d * step))
    self:SetValue(v)
    set(v)
  end)
  function holder:Refresh() local v = get(); s:SetValue(v); show(v) end
  holder:SetScript("OnShow", holder.Refresh)
  holder.slider = s
  if tip then holder:EnableMouse(true); UI.Tip(holder, label, tip) end
  return holder
end

------------------------------------------------------------------------
-- Dropdown: gold label left, the game's dropdown (WowStyle1DropdownTemplate)
-- on the right, its menu the game's own. items = { { value, text }, ... }
------------------------------------------------------------------------
-- a getter that can't break a menu (e.g. before saved settings load)
local function safeGet(fn)
  local ok, v = pcall(fn)
  if ok then return v end
end
local openMenu -- the flat fallback's open list
local function autoClose(menu)
  menu:SetScript("OnUpdate", function(self)
    if (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
      and not self:IsMouseOver() and not (self.anchor and self.anchor:IsMouseOver()) then
      self:Hide()
    end
  end)
end

local function flatDropdown(f, items, get, set, btnW)
  local b = flatButton(f, "", btnW, nil, 22)
  b:SetPoint("RIGHT")
  b.label:ClearAllPoints()
  b.label:SetPoint("LEFT", 8, 0)
  b.label:SetPoint("RIGHT", -8, 0)
  b.label:SetJustifyH("LEFT")
  local RH = 20
  local menu = UI.Panel(nil, UIParent, btnW, 2 + #items * RH + 16)
  menu:SetFrameStrata("FULLSCREEN_DIALOG")
  menu:SetClampedToScreen(true)
  menu:Hide()
  menu.anchor = b
  autoClose(menu)
  menu.rows = {}
  for i, it in ipairs(items) do
    local r = CreateFrame("Button", nil, menu)
    r:SetHeight(RH)
    r:SetPoint("TOPLEFT", 8, -8 - (i - 1) * RH)
    r:SetPoint("RIGHT", -8, 0)
    r.text = UI.Text(r, 12, S.text)
    r.text:SetPoint("LEFT", 6, 0)
    r.text:SetText(it[2])
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(S.gold[1], S.gold[2], S.gold[3], 0.12)
    r:SetScript("OnClick", function() set(it[1]); menu:Hide(); f:Refresh() end)
    r.value = it[1]
    menu.rows[i] = r
  end
  b:SetScript("OnClick", function()
    if menu:IsShown() then menu:Hide() return end
    if openMenu and openMenu ~= menu then openMenu:Hide() end
    openMenu = menu
    for _, r in ipairs(menu.rows) do r.text:SetTextColor(unpack(r.value == get() and S.gold or S.text)) end
    menu:SetScale(b:GetEffectiveScale() / UIParent:GetEffectiveScale())
    menu:ClearAllPoints()
    menu:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", 0, -2)
    menu:Show()
  end)
  f:SetScript("OnHide", function() menu:Hide() end)
  function f:Refresh()
    local cur = get()
    for _, it in ipairs(items) do if it[1] == cur then b:SetText(it[2]) return end end
    b:SetText(tostring(cur or ""))
  end
  f.button = b
end

function UI.Dropdown(parent, width, label, items, get, set, btnW, tip)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width, 26)
  f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.label:SetPoint("LEFT")
  f.label:SetJustifyH("LEFT")
  f.label:SetText(label)
  btnW = btnW or 170
  local dd = make("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
  if dd and dd.SetupMenu then
    dd:SetWidth(btnW)
    dd:SetPoint("RIGHT", -8, 0) -- (its art reaches 8px past the frame)
    -- built on first show: saved settings aren't loaded when the addon builds its pages
    local built
    local function build()
      if built then return end
      built = true
      dd:SetupMenu(function(_, root)
        for _, it in ipairs(items) do
          root:CreateRadio(it[2], function() return safeGet(get) == it[1] end, function() set(it[1]) end, it[1])
        end
      end)
    end
    function f:Refresh() if built then dd:GenerateMenu() else build() end end
    f:SetScript("OnHide", function() if dd:IsMenuOpen() then dd:CloseMenu() end end)
    f.button = dd
  else
    flatDropdown(f, items, get, set, btnW)
  end
  f:SetScript("OnShow", f.Refresh)
  if tip then f:EnableMouse(true); UI.Tip(f, label, tip) end
  return f
end

------------------------------------------------------------------------
-- A filter button that opens a short list of check boxes (the Professions
-- window's Filter button and menu). items = { { label, get, set, tip }, ... }
-- or { label, action = fn, enabled = fn, tip }. onChange() after a click.
------------------------------------------------------------------------
local function flatCheckMenu(parent, text, w, items, onChange)
  local b = flatButton(parent, text, w, nil, 22)
  local RH = 22
  local menu = UI.Panel(nil, UIParent, 200, 10)
  menu:SetFrameStrata("FULLSCREEN_DIALOG")
  menu:SetClampedToScreen(true)
  menu:Hide()
  menu.anchor = b
  autoClose(menu)
  local checks, acts, widest = {}, {}, 0
  for i, it in ipairs(items) do
    local y = -12 - (i - 1) * RH
    if it.action then
      local a = CreateFrame("Button", nil, menu)
      a:SetHeight(RH - 2)
      a:SetPoint("TOPLEFT", 10, y + 3)
      a:SetPoint("RIGHT", -10, 0)
      a.label = UI.Text(a, 12, S.gold)
      a.label:SetPoint("LEFT", 4, 0)
      a.label:SetText(it[1])
      a:SetScript("OnClick", function() menu:Hide(); it.action(); if onChange then onChange() end end)
      if it.tip then UI.Tip(a, it[1], it.tip) end
      acts[#acts + 1] = { a, it }
      widest = math.max(widest, a.label:GetStringWidth() - 24)
    else
      local cb = UI.Check(menu, it[1], it[2], function(v) it[3](v) if onChange then onChange() end b:Refresh() end, it[4])
      cb:SetPoint("TOPLEFT", 12, y)
      checks[#checks + 1] = cb
      widest = math.max(widest, cb.label:GetStringWidth())
    end
  end
  menu:SetSize(math.max(w, widest + 50), 20 + #items * RH)
  function b:Refresh()
    local n = 0
    for _, it in ipairs(items) do if not it.action and it[2]() then n = n + 1 end end
    self:SetText(n > 0 and ("%s (%d)"):format(text, n) or text)
  end
  b:SetScript("OnClick", function()
    if menu:IsShown() then menu:Hide() return end
    if openMenu and openMenu ~= menu then openMenu:Hide() end
    openMenu = menu
    for _, cb in ipairs(checks) do cb:Refresh() end
    for _, x in ipairs(acts) do
      local on = not x[2].enabled or x[2].enabled()
      x[1]:SetEnabled(on)
      x[1].label:SetTextColor(unpack(on and S.gold or S.dim))
    end
    menu:SetScale(b:GetEffectiveScale() / UIParent:GetEffectiveScale())
    menu:ClearAllPoints()
    menu:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", 0, -2)
    menu:Show()
  end)
  b:HookScript("OnHide", function() menu:Hide() end)
  b:HookScript("OnShow", function(self) self:Refresh() end)
  return b
end

-- items.filter = true: a filter menu. Its button then shows the game's red reset X while any
-- check box differs from its default (item.default, else off), as the Professions Filter does,
-- instead of a count in its text; the X sets them all back.
local function atDefaults(items)
  for _, it in ipairs(items) do
    if not it.action and (safeGet(it[2]) and true or false) ~= (it.default and true or false) then return false end
  end
  return true
end
function UI.CheckMenu(parent, text, w, items, onChange)
  local b = make("DropdownButton", nil, parent, "WowStyle1FilterDropdownTemplate")
  if not (b and b.SetupMenu and b.Text) then return flatCheckMenu(parent, text, w, items, onChange) end
  local resets = items.filter and b.SetIsDefaultCallback and b.SetDefaultCallback and true or false
  if resets then
    -- (the template's own size: as wide as its text plus 60)
    b:SetIsDefaultCallback(function() return atDefaults(items) end)
    b:SetDefaultCallback(function()
      for _, it in ipairs(items) do
        if not it.action and (safeGet(it[2]) and true or false) ~= (it.default and true or false) then it[3](it.default and true or false) end
      end
      if onChange then onChange() end
      b:Refresh()
    end)
  else
    b.resizeToText = false
    b:SetSize(w, 22)
  end
  -- built on first show: saved settings aren't loaded when the addon builds its pages
  local built
  local function build()
    if built then return end
    built = true
    b:SetupMenu(function(_, root)
    for _, it in ipairs(items) do
      if it.action then
        local e = root:CreateButton(it[1], function() it.action(); if onChange then onChange() end end)
        if it.enabled and e.SetEnabled then e:SetEnabled(it.enabled) end
        if it.tip and e.SetTooltip then e:SetTooltip(function(tt) GameTooltip_SetTitle(tt, it[1]); GameTooltip_AddNormalLine(tt, it.tip) end) end
      else
        local e = root:CreateCheckbox(it[1], function() return safeGet(it[2]) and true or false end, function()
          it[3](not safeGet(it[2]))
          if onChange then onChange() end
          b:Refresh()
        end)
        if it[4] and e.SetTooltip then e:SetTooltip(function(tt) GameTooltip_SetTitle(tt, it[1]); GameTooltip_AddNormalLine(tt, it[4]) end) end
      end
    end
    end)
  end
  -- a filter: the reset X says it's on; anything else: the button shows how many are on
  function b:Refresh()
    build()
    if resets then
      if self.SetText then pcall(self.SetText, self, text) else self.Text:SetText(text) end
      if self.ValidateResetState then pcall(self.ValidateResetState, self) end
      return
    end
    local n = 0
    for _, it in ipairs(items) do if not it.action and safeGet(it[2]) then n = n + 1 end end
    self.Text:SetText(n > 0 and ("%s (%d)"):format(text, n) or text)
  end
  b:HookScript("OnShow", function(self) self:Refresh() end)
  b.label = b.Text
  b.Text:SetText(text)
  backdropShim(b)
  return b
end

------------------------------------------------------------------------
-- Close button: the game's red X (UIPanelCloseButton)
------------------------------------------------------------------------
function UI.Close(parent, onClick, size)
  local nb = make("Button", nil, parent, "UIPanelCloseButton")
  if nb and nb.GetNormalTexture and nb:GetNormalTexture() then
    nb:SetSize(size or 24, size or 24)
    nb:SetScript("OnClick", onClick)
    return nb
  end
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(22, 22)
  local lines = {}
  for i = 1, 2 do
    local l = b:CreateLine(nil, "OVERLAY")
    l:SetThickness(2)
    l:SetColorTexture(unpack(S.dim))
    lines[i] = l
  end
  lines[1]:SetStartPoint("TOPLEFT", b, 6, -6); lines[1]:SetEndPoint("BOTTOMRIGHT", b, -6, 6)
  lines[2]:SetStartPoint("TOPRIGHT", b, -6, -6); lines[2]:SetEndPoint("BOTTOMLEFT", b, 6, 6)
  b:SetScript("OnEnter", function() for _, l in ipairs(lines) do l:SetColorTexture(unpack(S.bad)) end end)
  b:SetScript("OnLeave", function() for _, l in ipairs(lines) do l:SetColorTexture(unpack(S.dim)) end end)
  b:SetScript("OnClick", onClick)
  return b
end

------------------------------------------------------------------------
-- List rows: the recipe list's hover and selected art
------------------------------------------------------------------------
-- As the recipe list's rows (RecipeList.xml:191-204): hover at half alpha on HIGHLIGHT, the
-- selection on OVERLAY 2, both their atlas's own size centred 1 px down; a selected row shows no
-- hover. A row wider than the art (most lists outside the Professions window) stretches it instead.
function UI.RowHighlight(row)
  local hl = row:CreateTexture(nil, "HIGHLIGHT")
  local sel = row:CreateTexture(nil, "OVERLAY", nil, 2)
  local gameHl = atlas(hl, "Professions_Recipe_Hover", true)
  if gameHl then hl:SetAlpha(0.5) else hl:SetAllPoints(); hl:SetColorTexture(S.gold[1], S.gold[2], S.gold[3], 0.07) end
  local gameSel = atlas(sel, "Professions_Recipe_Active", true)
  if not gameSel then
    -- (the flat selection stays under the text)
    sel:SetDrawLayer("BACKGROUND", 3)
    sel:SetAllPoints()
    sel:SetColorTexture(unpack(S.select))
  end
  sel:Hide()
  local info = (gameHl or gameSel) and C_Texture.GetAtlasInfo(gameHl and "Professions_Recipe_Hover" or "Professions_Recipe_Active")
  local artW = info and info.width or 0
  local art = {}
  if gameHl then art[#art + 1] = hl end
  if gameSel then art[#art + 1] = sel end
  local function fit(self)
    local w = self:GetWidth() or 0
    for _, t in ipairs(art) do
      t:ClearAllPoints()
      if artW > 0 and w <= artW + 8 then
        t:SetPoint("CENTER", 0, -1)
      else
        t:SetAllPoints()
      end
    end
  end
  if gameHl or gameSel then
    fit(row)
    row:HookScript("OnSizeChanged", fit)
  end
  function row:SetSelected(on)
    on = on and true or false
    sel:SetShown(on)
    hl:SetShown(not on)
  end
end

-- A sub-tab inside a page: the game's minimal tab (the Settings panel's tabs, MinimalTabTemplate),
-- else a panel button with a gold line under it. b.label, b:SetText, b.mark:SetShown(on) work on both.
function UI.SubTab(parent, text, w, onClick, h)
  local b = make("Button", nil, parent, "MinimalTabTemplate")
  if b and b.Text and b.SetSelected then
    b:SetSize(w, h or 24)
    b.label = b.Text
    b.Text:SetText(text or "")
    b.SetText = function(self, t) self.Text:SetText(t or "") end
    b.GetText = function(self) return self.Text:GetText() end
    b.mark = {
      SetShown = function(_, on) b:SetSelected(on and true or false) end,
      Show = function() b:SetSelected(true) end, Hide = function() b:SetSelected(false) end,
    }
    b:SetScript("OnClick", function(self)
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
      if onClick then onClick(self) end
    end)
    return b
  end
  if b then b:Hide() end
  b = UI.Button(parent, text, w, onClick, h)
  b.mark = b:CreateTexture(nil, "OVERLAY")
  b.mark:SetPoint("BOTTOMLEFT", 1, 1)
  b.mark:SetPoint("BOTTOMRIGHT", -1, 1)
  b.mark:SetHeight(2)
  b.mark:SetColorTexture(unpack(S.gold))
  b.mark:Hide()
  return b
end

-- The game's lists aren't striped; kept so callers don't change
function UI.RowStripe(row)
  function row:SetStripe() end
end

-- A collapsible list header: gold text on the game's dark red bar with a
-- minus/plus at the right (the recipe list's category header).
-- Returns a button; header:SetCollapsed(bool), header.text.
function UI.ListHeader(parent, text, onClick)
  local h = make("Button", nil, parent, "ListHeaderVisualTemplate")
  if not (h and h.CollapseButton) then
    h = CreateFrame("Button", nil, parent)
    local bg = h:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(S.header))
    h.text = UI.Text(h, 13, S.gold)
    h.text:SetPoint("LEFT", 8, 0)
    h:SetFontString(h.text) -- (so h:SetText writes the title)
    function h:SetCollapsed() end
  else
    h.text = h.ButtonText or h:GetFontString()
    local icon = h.CollapseButton.Icon
    h.CollapseButton:EnableMouse(false)
    -- the recipe list's category: ListHeaderMixin (pushed text 1,-1, the +/- held lit under the
    -- mouse, the whole title on hover when it's cut short), gold title turning white under the mouse
    local mixed = ListHeaderMixin and h.CheckHighlightTitle and h.SetTitleColor and NORMAL_FONT_COLOR and true or false
    if mixed then
      Mixin(h, ListHeaderMixin)
      h:SetTitleColor(false, NORMAL_FONT_COLOR)
      h:SetTitleColor(true, HIGHLIGHT_FONT_COLOR)
      if h.OnLoad then pcall(h.OnLoad, h) end
      for _, k in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
        if h[k] then h:SetScript(k, h[k]) end
      end
    end
    function h:SetCollapsed(c)
      c = c and true or false
      if self.UpdateCollapsedState and self.CollapseButton.UpdateCollapsedState then
        pcall(self.UpdateCollapsedState, self, c)
        return
      end
      local a = c and "common-button-list-plus" or "common-button-list-minus"
      if icon then atlas(icon, a, true) end
    end
    h:SetCollapsed(false)
    if not mixed and h.SetTitleColor and h.CheckHighlightTitle and NORMAL_FONT_COLOR then
      h:SetTitleColor(false, NORMAL_FONT_COLOR)
      h:SetTitleColor(true, HIGHLIGHT_FONT_COLOR)
      h:HookScript("OnEnter", function(self) self:CheckHighlightTitle(true) end)
      h:HookScript("OnLeave", function(self) self:CheckHighlightTitle(false) end)
    end
  end
  h:SetHeight(25)
  h:SetText(text or "")
  if onClick then h:SetScript("OnClick", onClick) end
  return h
end

-- A panel with its caption across the top: the game's inset with a plain gold title, as the
-- game's static panel captions (no bar art: the list-header bar reads as something to click).
-- Returns the panel and the header strip (24 high, for anything laid out beside the title).
function UI.Section(parent, w, h, title)
  local f = UI.Box(parent, w, h)
  local hd = CreateFrame("Frame", nil, f)
  hd:SetPoint("TOPLEFT", 3, -3)
  hd:SetPoint("TOPRIGHT", -3, -3)
  hd:SetHeight(24)
  hd.text = hd:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  hd.text:SetPoint("LEFT", 10, 0)
  hd.text:SetText(title or "")
  f.header = hd
  return f, hd
end

------------------------------------------------------------------------
-- Edit box: the game's input box, or its search box (magnifier and clear X)
------------------------------------------------------------------------
-- A search box keeps the game's behaviour: Escape and Enter only drop the focus, the X clears it,
-- the grey hint (e.Instructions, SEARCH by default) shows while it's empty. Hook OnTextChanged
-- rather than set it: the template's own handler shows the X and the hint.
function UI.EditBox(parent, w, h, search)
  local e = make("EditBox", nil, parent, search and "SearchBoxTemplate" or "InputBoxTemplate")
  if not e then
    e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    UI.Flat(e, S.sunk, S.edge)
    e:SetFontObject("ChatFontNormal")
    e:SetTextInsets(6, 6, 0, 0)
    if search then
      local hint = UI.Text(e, 10, S.disabled)
      hint:SetPoint("LEFT", 6, 0)
      hint:SetText(SEARCH or "Search")
      e.Instructions = hint
      local function update(self) hint:SetShown((self:GetText() or "") == "" and not self:HasFocus()) end
      e:SetScript("OnTextChanged", update)
      e:SetScript("OnEditFocusGained", update)
      e:SetScript("OnEditFocusLost", update)
    end
  end
  e:SetSize(w, h or 20)
  e:SetAutoFocus(false)
  e:SetScript("OnEscapePressed", e.ClearFocus)
  e:SetScript("OnEnterPressed", e.ClearFocus)
  return e
end

-- The game's thin scroll bar with arrows (MinimalScrollBar) on a ScrollFrame,
-- at its right edge. Returns the bar, or nil where the client lacks it.
function UI.ScrollBar(scrollFrame, x)
  local bar = make("EventFrame", nil, scrollFrame:GetParent(), "MinimalScrollBar")
  if not (bar and ScrollUtil and ScrollUtil.InitScrollFrameWithScrollBar) then
    if bar then bar:Hide() end
    return nil
  end
  bar:SetPoint("TOPLEFT", scrollFrame, "TOPRIGHT", x or 4, 0)
  bar:SetPoint("BOTTOMLEFT", scrollFrame, "BOTTOMRIGHT", x or 4, 0)
  ScrollUtil.InitScrollFrameWithScrollBar(scrollFrame, bar)
  return bar
end

------------------------------------------------------------------------
-- Skill bar: the Professions window's rank bar, each profession's own fill.
-- bar = UI.SkillBar(parent, width); bar:SetValue(cur, max, prof); bar.text
-- prof: the Enum.Profession key ("Blacksmithing", ...), nil for the blue one.
------------------------------------------------------------------------
function UI.SkillBar(parent, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width or 300, 24)
  local game = hasAtlas("Professions-skillbar-bg") and hasAtlas("Professions-skillbar-frame")
  f.bg = f:CreateTexture(nil, "ARTWORK", nil, 1)
  f.fill = f:CreateTexture(nil, "ARTWORK", nil, 2)
  f.border = f:CreateTexture(nil, "ARTWORK", nil, 3)
  if game then
    atlas(f.bg, "Professions-skillbar-bg")
    f.bg:SetPoint("TOPLEFT", 0, 0); f.bg:SetPoint("BOTTOMRIGHT", 0, 6)
    atlas(f.border, "Professions-skillbar-frame")
    f.border:SetPoint("TOPLEFT", 0, 0); f.border:SetPoint("BOTTOMRIGHT", 0, -5)
    f.fill:SetPoint("TOPLEFT", 5, -3)
    f.fill:SetHeight(13)
  else
    f.bg:SetAllPoints(); f.bg:SetColorTexture(unpack(S.sunk))
    f.fill:SetPoint("TOPLEFT", 1, -1); f.fill:SetPoint("BOTTOMLEFT", 1, 1)
    f.fill:SetColorTexture(0.25, 0.25, 0.75, 1)
  end
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.text:SetPoint("CENTER", 0, game and 0 or 0)
  -- a flipbook sheet (2 columns x 30 rows): show its first frame, cut to the fill
  local function setFill(frac, prof)
    local inner = f:GetWidth() - (game and 12 or 2)
    local w = math.max(0.01, inner * frac)
    f.fill:SetWidth(w)
    f.fill:SetShown(frac > 0)
    if not game then return end
    local name = prof and ("Skillbar_Fill_Flipbook_" .. prof)
    if not hasAtlas(name) then name = "Skillbar_Fill_Flipbook_DefaultBlue" end
    local info = C_Texture.GetAtlasInfo(name)
    if info and info.file or info and info.filename then
      f.fill:SetTexture(info.file or info.filename)
      local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
      local cw, ch = (r - l) / 2, (b - t) / 30
      f.fill:SetTexCoord(l, l + cw * frac, t, t + ch)
    else
      f.fill:SetColorTexture(0.25, 0.25, 0.75, 1)
    end
  end
  function f:SetValue(cur, max, prof)
    max = (max and max > 0) and max or 1
    setFill(math.max(0, math.min(1, (cur or 0) / max)), prof)
    self.text:SetText(("%d/%d"):format(cur or 0, max))
  end
  f:SetValue(0, 1)
  return f
end

------------------------------------------------------------------------
-- Main window: the game's portrait frame (Professions' frame), title and red X
-- on its top bar, tabs and summary in the strip under it, pages below.
------------------------------------------------------------------------
local WIN_W, WIN_H = 1020, 622
local ICON = "Interface\\AddOns\\Nodewalker\\Media\\Icon"

local win = make("Frame", "NodewalkerWindow", UIParent, "PortraitFrameTemplate")
local GAME = win and win.NineSlice and win.TitleContainer and win.CloseButton and true or false
if not GAME then
  if win then win:Hide() end
  win = UI.Panel("NodewalkerWindowFlat", UIParent)
  _G.NodewalkerWindow = win
end
UI.GAME_WINDOW = GAME
win:SetSize(WIN_W, WIN_H)
win:SetPoint("CENTER")
win:SetFrameStrata("HIGH")
win:SetToplevel(true)
win:SetMovable(true)
win:SetClampedToScreen(true)
win:EnableMouse(true)
win:Hide()
tinsert(UISpecialFrames, win:GetName()) -- Escape closes it
NW.window = win

local TITLE_H = 22            -- the frame's top bar
local STRIP_TOP = TITLE_H + 2 -- the strip under it: tabs and summary
local TABS_H = 37
UI.CONTENT_TOP = STRIP_TOP + TABS_H + 8
UI.CONTENT_W, UI.CONTENT_H = WIN_W, WIN_H - UI.CONTENT_TOP

local close
if GAME then
  -- the Professions window's own background, its top streaks off
  if win.Bg and hasAtlas("Profession-Background-Overview") then
    if SetTextureWithAddressModeOptions then SetTextureWithAddressModeOptions(win.Bg, "Profession-Background-Overview")
    else win.Bg:SetAtlas("Profession-Background-Overview") end
  end
  if win.TopTileStreaks then win.TopTileStreaks:Hide() end
  if win.SetPortraitToAsset then win:SetPortraitToAsset(ICON) end
  win:SetTitle("Nodewalker")
  win.title = win.TitleContainer.TitleText
  close = win.CloseButton
  close:SetScript("OnClick", function() win:Hide() end)
else
  local logo = win:CreateTexture(nil, "ARTWORK")
  logo:SetSize(20, 20)
  logo:SetPoint("TOPLEFT", 10, -2)
  logo:SetTexture(ICON)
  win.title = UI.Text(win, 14, S.gold)
  win.title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
  win.title:SetText("Nodewalker")
  close = UI.Close(win, function() win:Hide() end, 24)
  close:SetPoint("TOPRIGHT", -2, -1)
end

-- the top bar moves the window
local drag = CreateFrame("Frame", nil, win)
drag:SetPoint("TOPLEFT", GAME and 58 or 0, 0)
drag:SetPoint("TOPRIGHT", -28, 0)
drag:SetHeight(TITLE_H)
drag:EnableMouse(true)
drag:RegisterForDrag("LeftButton")
drag:SetScript("OnDragStart", function() win:StartMoving() end)
drag:SetScript("OnDragStop", function()
  win:StopMovingOrSizing()
  local p, _, rp, x, y = win:GetPoint()
  if NW.db then NW.db.settings.winPos = { p, rp, x, y } end
end)

-- the version: no game window shows one in its title bar; it's on the portrait's tooltip
local function addonVersion()
  local v = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")
    or (GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version"))
  return (v and not v:find("@")) and ("v" .. v:gsub("^[vV]", "")) or nil
end
local portraitHit = CreateFrame("Frame", nil, win)
portraitHit:SetPoint("TOPLEFT", GAME and -5 or 0, GAME and 7 or 0)
portraitHit:SetSize(GAME and 62 or 30, GAME and 62 or 22)
portraitHit:EnableMouse(true)
portraitHit:SetScript("OnEnter", function(self)
  local v = addonVersion()
  if not v then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText("Nodewalker", 1, 1, 1)
  GameTooltip:AddLine(v, S.gold[1], S.gold[2], S.gold[3])
  GameTooltip:Show()
end)
portraitHit:SetScript("OnLeave", GameTooltip_Hide)

-- the summary: white text at the right of the strip under the title
win.sub = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
win.sub:SetPoint("BOTTOMRIGHT", win, "TOPRIGHT", -16, -(STRIP_TOP + TABS_H - 6))
win.sub:SetJustifyH("RIGHT")
win.sub:SetWordWrap(false)

-- the line the tabs stand on
local tabLine = divider(win)
tabLine:SetPoint("TOPLEFT", 6, -(STRIP_TOP + TABS_H + 1))
tabLine:SetPoint("TOPRIGHT", -6, -(STRIP_TOP + TABS_H + 1))

-- The portrait: the Nodewalker icon, or a page's own (e.g. the open profession)
function NW.SetWindowPortrait(tex)
  if GAME and win.SetPortraitToAsset then win:SetPortraitToAsset(tex or ICON) end
end

local tabs, tabOrder, current = {}, {}, nil
local ticker
-- Left to right; tabs not listed go at the end
local ORDER = { "guide", "find", "consumes", "settings" }
local rank = {}
for i, k in ipairs(ORDER) do rank[k] = i end
-- Pages grouped under one tab (Settings): small switches at the right of the tab row
local groups = {} -- name -> { button, label, keys = {}, last, subs = {} }

local function setSub(text) win.sub:SetText(text or "") end
NW.SetWindowSubtitle = setSub

-- a tab: the game's options tab (MinimalTabTemplate), or a flat one
local function tabButton(label, onClick)
  local b = make("Button", nil, win, "MinimalTabTemplate")
  if b and b.Text and b.SetSelected and b.UpdateAtlas then
    b.tabText = label
    b.Text:SetText(label)
    b:SetSize(b.Text:GetStringWidth() + 40, TABS_H)
    b.game = true
    b.text = b.Text
    b:SetScript("OnClick", function(self)
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
      onClick(self)
    end)
    return b
  end
  b = CreateFrame("Button", nil, win)
  b.text = UI.Text(b, 13, S.dim, "CENTER")
  b.text:SetPoint("CENTER", 0, 1)
  b.text:SetText(label)
  b:SetSize(b.text:GetStringWidth() + 26, TABS_H)
  b.line = b:CreateTexture(nil, "OVERLAY")
  b.line:SetPoint("BOTTOMLEFT", 8, 0)
  b.line:SetPoint("BOTTOMRIGHT", -8, 0)
  b.line:SetHeight(2)
  b.line:SetColorTexture(unpack(S.gold))
  b.line:Hide()
  b:SetScript("OnClick", onClick)
  b:SetScript("OnEnter", function(self) if not self.on then self.text:SetTextColor(unpack(S.text)) end end)
  b:SetScript("OnLeave", function(self) if not self.on then self.text:SetTextColor(unpack(S.dim)) end end)
  return b
end
local function setOn(b, on)
  b.on = on
  if b.game then
    b:SetSelected(on and true or false)
  else
    b.text:SetTextColor(unpack(on and S.gold or S.dim))
    b.line:SetShown(on)
  end
end

local TABS_X = GAME and 62 or 10 -- clear of the portrait
local function layoutTabs()
  table.sort(tabOrder, function(x, y)
    local rx, ry = rank[x] or 99, rank[y] or 99
    if rx ~= ry then return rx < ry end
    return x < y
  end)
  local prev
  for _, k in ipairs(tabOrder) do
    local b = tabs[k] and tabs[k].button or groups[k] and groups[k].button
    b:ClearAllPoints()
    if prev then b:SetPoint("BOTTOMLEFT", prev, "BOTTOMRIGHT", 2, 0) else b:SetPoint("BOTTOMLEFT", win, "TOPLEFT", TABS_X, -(STRIP_TOP + TABS_H)) end
    prev = b
  end
end

-- A group's switches sit at the right of the tab row, in whatever room the main tabs leave
local function layoutSubs(g)
  local prev
  for i = #g.keys, 1, -1 do
    local sb = g.subs[g.keys[i]]
    sb:ClearAllPoints()
    if prev then sb:SetPoint("BOTTOMRIGHT", prev, "BOTTOMLEFT", -2, 0) else sb:SetPoint("BOTTOMRIGHT", win, "TOPRIGHT", -12, -(STRIP_TOP + TABS_H)) end
    prev = sb
  end
end

function NW.ShowTab(key)
  -- an old tab's key (saved, or from a link) opens where it lives now
  local alias = NW.TAB_ALIAS and NW.TAB_ALIAS[key]
  if alias then key = alias() end
  if groups[key] then key = groups[key].last or groups[key].keys[1] end
  local t = tabs[key] or tabs[tabOrder[1]] or (groups[tabOrder[1]] and tabs[groups[tabOrder[1]].keys[1]])
  if not t then return end
  if current and current ~= t and current.onHide then current.onHide() end
  current = t
  if NW.db then NW.db.settings.lastTab = t.key end
  for _, o in pairs(tabs) do
    o.page:SetShown(o == t)
    if o.button then setOn(o.button, o == t) end
  end
  for name, g in pairs(groups) do
    local inside = t.group == name
    if inside and not g.noSubs then layoutSubs(g) end
    setOn(g.button, inside)
    if inside then g.last = t.key end
    for k, sb in pairs(g.subs) do
      sb:SetShown(inside and not g.noSubs)
      setOn(sb, k == t.key)
    end
  end
  setSub("")
  NW.SetWindowPortrait(nil)
  if t.onShow then t.onShow() end
end

function NW.CurrentTab() return current and current.key end
function NW.TabPage(key) return tabs[key] and tabs[key].page end

-- A group that draws its own navigation (Settings' sidebar): no switches in the tab row
function UI.HideGroupSubs(group)
  local g = groups[group:lower()]
  if g then g.noSubs = true; for _, sb in pairs(g.subs) do sb:Hide() end end
end

-- key, label, onShow, onHide, onTick (once a second while shown), group
-- (a tab name its page goes under, e.g. "Settings"), hidden (no tab button: the page
-- opens only through NW.ShowTab). Returns the page.
function UI.AddTab(key, label, onShow, onHide, onTick, group, hidden)
  local page = CreateFrame("Frame", nil, win)
  page:SetPoint("TOPLEFT", 0, -UI.CONTENT_TOP)
  page:SetPoint("BOTTOMRIGHT")
  page:Hide()
  local t = { key = key, page = page, onShow = onShow, onHide = onHide, onTick = onTick }
  tabs[key] = t
  if group then
    local gk = group:lower()
    local g = groups[gk]
    if not g then
      g = { keys = {}, subs = {} }
      g.button = tabButton(group, function() NW.ShowTab(gk) end)
      groups[gk] = g
      tabOrder[#tabOrder + 1] = gk
    end
    t.group = gk
    g.keys[#g.keys + 1] = key
    local sb = tabButton(label, function() NW.ShowTab(key) end)
    sb:Hide()
    g.subs[key] = sb
    layoutSubs(g)
  elseif hidden then
    t.hidden = true
  else
    t.button = tabButton(label, function() NW.ShowTab(key) end)
    tabOrder[#tabOrder + 1] = key
  end
  layoutTabs()
  return page
end

win:SetScript("OnShow", function()
  if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end
  -- a hidden page opens only when asked for; otherwise the window opens on a tab
  local last = NW.db and NW.db.settings.lastTab
  if win.wantHidden then last = win.wantHidden; win.wantHidden = nil
  elseif last and tabs[last] and tabs[last].hidden then last = nil end
  NW.ShowTab(last or tabOrder[1])
  ticker = C_Timer.NewTicker(1, function()
    if current and current.onTick then current.onTick() end
  end)
end)
win:SetScript("OnHide", function()
  if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end
  if ticker then ticker:Cancel(); ticker = nil end
  if current and current.onHide then current.onHide() end
  if openMenu then openMenu:Hide() end
end)

-- Open the window on a tab; if it's already open on that tab, close it.
function NW.ToggleWindow(key)
  if key == "route" and NW.TogglePlanner then return NW.TogglePlanner() end
  local alias = NW.TAB_ALIAS and NW.TAB_ALIAS[key]
  if alias then key = alias() end
  if win:IsShown() and (not key or NW.CurrentTab() == key) then
    win:Hide()
    return
  end
  if win:IsShown() then NW.ShowTab(key) return end
  if key and NW.db then NW.db.settings.lastTab = key end
  win:Show()
end

local SCALE_MIN, SCALE_MAX = 0.6, 1.5
local function fitScale(preferred)
  local width, height = UIParent:GetWidth(), UIParent:GetHeight()
  if width <= 24 or height <= 24 then return preferred end
  -- Leave room for the outer border on either side.
  return math.min(preferred, (width - 24) / WIN_W, (height - 24) / WIN_H)
end

local function applyWindowScale(preferred, savePosition)
  local scale = fitScale(preferred)
  local old = win:GetScale()
  if scale == old then return end
  -- Keep the visible top-left corner anchored across scale changes.
  local left, top = win:GetLeft(), win:GetTop()
  win:SetScale(scale)
  if left and top then
    win:ClearAllPoints()
    win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, top * old / scale)
    if savePosition then
      local point, _, relative, x, y = win:GetPoint()
      NW.db.settings.winPos = { point, relative, x, y }
    end
  end
end

function NW.SetWindowScale(v)
  NW.db.settings.winScale = v
  applyWindowScale(v, true)
end
local function refitWindow()
  if NW.db then applyWindowScale(NW.db.settings.winScale or 1, false) end
end
NW.On("DISPLAY_SIZE_CHANGED", refitWindow)
NW.On("UI_SCALE_CHANGED", refitWindow)

-- A size grip in the bottom-right corner: drag to make the whole window
-- bigger or smaller (it scales; the top-left corner stays put). Saved as
-- the same Window scale as in Settings › Appearance.
local grip = CreateFrame("Button", nil, win)
grip:SetSize(16, 16)
grip:SetPoint("BOTTOMRIGHT", -4, 4)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
grip:SetFrameLevel(math.max(win:GetFrameLevel() + 20, GAME and win.NineSlice:GetFrameLevel() + 2 or 0))
local function cursorX() return GetCursorPosition() / UIParent:GetEffectiveScale() end
grip:SetScript("OnMouseDown", function(self, button)
  if button ~= "LeftButton" then return end
  self.startX, self.startScale = cursorX(), win:GetScale()
  self:SetScript("OnUpdate", function(g)
    -- the window's right edge follows the cursor
    local w = WIN_W * g.startScale + (cursorX() - g.startX)
    local v = math.max(SCALE_MIN, math.min(SCALE_MAX, w / WIN_W))
    v = math.floor(v * 100 + 0.5) / 100
    if math.abs(fitScale(v) - win:GetScale()) >= 0.01 then NW.SetWindowScale(v) end
  end)
end)
grip:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
grip:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
grip:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
  GameTooltip:SetText("Scale", 1, 1, 1)
  GameTooltip:AddLine(("%d%%"):format(math.floor(win:GetScale() * 100 + 0.5)), S.gold[1], S.gold[2], S.gold[3])
  GameTooltip:Show()
end)
grip:SetScript("OnLeave", GameTooltip_Hide)
table.insert(NW.OnLoad, function()
  win:SetScale(fitScale(NW.db.settings.winScale or 1))
  local p = NW.db.settings.winPos
  if p then
    win:ClearAllPoints()
    win:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  end
end)

------------------------------------------------------------------------
-- Shared helpers for the map pages
------------------------------------------------------------------------
-- Object pool: get() returns a shown object, reset() hides them all.
-- One pool per marker kind, shared by every material and zone: it grows to the most
-- shown at once and its frames are reused, never destroyed. A name lists it in /nw perf.
function UI.Pool(make, name)
  local list, n = {}, 0
  local function stats() return #list, n end
  if name and NW.Perf then NW.Perf.pools[#NW.Perf.pools + 1] = { name = name, stats = stats } end
  return function()
    n = n + 1
    local o = list[n] or make()
    list[n] = o
    o:Show()
    return o
  end, function()
    for i = 1, #list do list[i]:Hide() end
    n = 0
  end, stats
end

-- The zone's world map art, drawn into frame at W x H, muted gold.
function UI.DrawZoneArt(id, frame, tiles, W, H, full)
  for _, t in ipairs(tiles) do t:Hide() end
  tiles.reveal = tiles.reveal or {}
  for _, t in ipairs(tiles.reveal) do t:Hide() end
  local layers = id and C_Map.GetMapArtLayers(id)
  local layer = layers and layers[1]
  local textures = layer and C_Map.GetMapArtLayerTextures(id, 1)
  if not textures then return end
  local cols = math.ceil(layer.layerWidth / layer.tileWidth)
  local tw = W * layer.tileWidth / layer.layerWidth
  local th = H * layer.tileHeight / layer.layerHeight
  for i, fileID in ipairs(textures) do
    local t = tiles[i] or frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    tiles[i] = t
    t:ClearAllPoints()
    t:SetSize(tw, th)
    t:SetPoint("TOPLEFT", frame, "TOPLEFT", ((i - 1) % cols) * tw, -math.floor((i - 1) / cols) * th)
    t:SetTexture(fileID)
    -- full: the map as the game draws it; otherwise a quiet gold wash
    t:SetDesaturated(not full)
    if full then t:SetVertexColor(1, 1, 1) t:SetAlpha(1) else t:SetVertexColor(0.95, 0.8, 0.45) t:SetAlpha(0.45) end
    t:Show()
  end
  -- The full map is drawn fully explored: every explored-area piece laid over
  -- the base art, cut into 256 px tiles as the game's own map does it.
  local art = full and NW.MapReveal and C_Map.GetMapArtID and C_Map.GetMapArtID(id)
  local pieces = art and NW.MapReveal[art]
  if not pieces then return end
  local sx, sy = W / layer.layerWidth, H / layer.layerHeight
  local n = 0
  local function fileSize(px) -- the texture file is the next power of two up
    local f = 256
    while f / 2 >= px and f > 16 do f = f / 2 end
    return f
  end
  for key, files in pairs(pieces) do
    local pw, ph, ox, oy = key:match("^(%d+):(%d+):(%d+):(%d+)$")
    pw, ph, ox, oy = tonumber(pw), tonumber(ph), tonumber(ox), tonumber(oy)
    if pw then
      local across = math.ceil(pw / 256)
      local k = 0
      for fid in files:gmatch("%d+") do
        local col, row = k % across, math.floor(k / across)
        k = k + 1
        local cw = math.min(256, pw - col * 256)
        local ch = math.min(256, ph - row * 256)
        if cw > 0 and ch > 0 then
          n = n + 1
          local t = tiles.reveal[n] or frame:CreateTexture(nil, "BACKGROUND", nil, 2)
          tiles.reveal[n] = t
          t:SetTexture(tonumber(fid))
          t:SetTexCoord(0, cw / fileSize(cw), 0, ch / fileSize(ch))
          t:ClearAllPoints()
          t:SetSize(cw * sx, ch * sy)
          t:SetPoint("TOPLEFT", frame, "TOPLEFT", (ox + col * 256) * sx, -(oy + row * 256) * sy)
          t:SetVertexColor(1, 1, 1)
          t:SetAlpha(1)
          t:Show()
        end
      end
    end
  end
end

------------------------------------------------------------------------
-- Reagent strip: a recipe's reagents as their item icons in full colour, in
-- a grid (a second row of icons when they don't fit across), with the count
-- one craft takes on each, always shown, outlined. The state shows on the
-- icon's edge and count: "ok" plain, "made" a gold edge (steps before make
-- what's missing), "short" a red edge and a red count. The art itself never
-- changes. Icons are made once per strip and reused; a view passes one handler
-- table for tooltips and clicks, so nothing is created per refresh.
--   strip = UI.ReagentStrip(parent, handler, size)  handler.tip(icon), handler.click(icon, button)
--   strip:Begin()  strip:Add(id, qty, state)  strip:AddStatus(tex, kind)  rows = strip:Finish(width)
--   UI.ReagentRows(n, width, size): how many rows n icons take
-- Each icon carries id, qty, state, kind and whatever the view sets in icon.ctx.
------------------------------------------------------------------------
do
  local GAP = 5
  local QMARK = "Interface\\Icons\\INV_Misc_QuestionMark"
  local EDGE = { ok = { 0, 0, 0, 0.85 }, made = { 0.839, 0.698, 0.400, 0.9 }, short = { 0.760, 0.440, 0.390, 0.7 },
    -- gathering: the node's colour at your skill, as the game shows it (red: not yet)
    orange = { 1, 0.5, 0.25, 0.9 }, yellow = { 1, 1, 0, 0.8 }, green = { 0.25, 0.75, 0.25, 0.8 }, grey = { 0.5, 0.5, 0.5, 0.8 },
    red = { 0.760, 0.440, 0.390, 0.7 }, capped = { 0.5, 0.5, 0.5, 0.8 } }
  local COUNT = { ok = { 1, 1, 1, 1 }, made = { 1, 1, 1, 1 }, short = { 1, 0.62, 0.54, 1 },
    orange = { 1, 0.62, 0.4, 1 }, yellow = { 1, 1, 0.4, 1 }, green = { 0.5, 0.9, 0.5, 1 }, grey = { 0.75, 0.75, 0.75, 1 }, red = { 1, 0.55, 0.45, 1 }, capped = { 0.6, 0.58, 0.55, 1 } }
  local function iconOnEnter(self)
    local h = self.strip.handler
    if h and h.tip then h.tip(self) end
  end
  local function iconOnClick(self, button)
    local h = self.strip.handler
    if h and h.click then h.click(self, button) end
  end
  local function newIcon(strip)
    local size = strip.size
    local b = CreateFrame("Button", nil, strip)
    b:SetSize(size, size)
    b:RegisterForClicks("LeftButtonUp")
    b.edge = b:CreateTexture(nil, "BACKGROUND")
    b.edge:SetPoint("TOPLEFT", -1, 1)
    b.edge:SetPoint("BOTTOMRIGHT", 1, -1)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- one craft's count, where the game puts a stack's
    b.count = b:CreateFontString(nil, "OVERLAY")
    b.count:SetFont(FONT, size >= 24 and 12 or 10, size >= 24 and "THICKOUTLINE" or "OUTLINE") -- readable on any icon
    b.count:SetPoint("BOTTOMRIGHT", -1, 2)
    b.count:SetJustifyH("RIGHT")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.15)
    b.strip = strip
    b.ctx = {} -- what the view needs for its tooltip and click (wiped on reuse)
    b:SetScript("OnEnter", iconOnEnter)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnClick", iconOnClick)
    return b
  end
  local function nextIcon(strip)
    strip.n = strip.n + 1
    local b = strip.icons[strip.n]
    if not b then b = newIcon(strip); strip.icons[strip.n] = b end
    b.id, b.qty, b.state, b.kind = nil, nil, nil, nil
    for k in pairs(b.ctx) do b.ctx[k] = nil end
    return b
  end
  local Strip = {}
  function Strip:Begin()
    self.n = 0
  end
  function Strip:Add(id, qty, state)
    local b = nextIcon(self)
    state = state or "ok"
    b.id, b.qty, b.state, b.kind = id, qty or 1, state, "item" -- (qty false: no number)
    b.tex:SetTexture(NW.ItemIcon(id) or QMARK)
    b.edge:SetColorTexture(unpack(EDGE[state] or EDGE.ok))
    b.count:SetText(qty == false and "" or tostring(b.qty))
    b.count:SetTextColor(unpack(COUNT[state] or COUNT.ok))
    return b
  end
  -- a state that isn't a reagent (needs a recipe): its own icon, first in line
  function Strip:AddStatus(tex, kind)
    local b = nextIcon(self)
    b.kind, b.state = kind, "short"
    b.tex:SetTexture(tex or QMARK)
    b.edge:SetColorTexture(1, 0.5, 0.25, 1) -- a blocker: orange-edged, like the "needs recipe" it stands for
    b.count:SetText("")
    return b
  end
  function UI.ReagentRows(n, width, size)
    local cols = math.max(1, math.floor((width + GAP) / (size + GAP)))
    return math.max(1, math.ceil(n / cols)), cols
  end
  -- lay the icons out across width, wrapping to more rows; returns the rows
  function Strip:Finish(width)
    local size = self.size
    local rows, cols = UI.ReagentRows(self.n, width or 150, size)
    for k, b in ipairs(self.icons) do
      if k <= self.n then
        local c, r = (k - 1) % cols, math.floor((k - 1) / cols)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", self, "TOPLEFT", c * (size + GAP) + 1, -r * (size + GAP) - 1)
        b:Show()
      else
        b:Hide()
      end
    end
    self.shown = self.n
    self:SetSize(width or 150, rows * (size + GAP))
    return rows
  end
  function Strip:Clear()
    self.n, self.shown = 0, 0
    for _, b in ipairs(self.icons) do b:Hide() end
  end
  function UI.ReagentStrip(parent, handler, size)
    local strip = CreateFrame("Frame", nil, parent)
    strip.size = size or 16
    strip:SetSize(150, strip.size + 2)
    for k, fn in pairs(Strip) do strip[k] = fn end
    strip.handler = handler
    strip.icons = {}
    strip.n, strip.shown = 0, 0
    return strip
  end
end
