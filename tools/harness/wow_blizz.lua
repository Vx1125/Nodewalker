------------------------------------------------------------------------
-- wow_blizz.lua: SharedXMLBase shims, atlases, the Blizzard XML templates
-- and the Blizzard Lua the mock loads, hand-written mixins (menus,
-- dropdowns, the Professions frame), global frames, and the global table's
-- recorder. Loaded last by wow.lua.
------------------------------------------------------------------------
local WOW = WOW
local G = _G
local record = WOW.record
local rawtype, unpack, select, floor, max, min = type, unpack, select, math.floor, math.max, math.min
local function def(name, v) rawset(G, name, v) end
local BLIZZ = BLIZZARD_ROOT or "/mnt/user-data/uploads/_forever_/BlizzardInterfaceCode/Interface/AddOns"
WOW.BLIZZARD_ROOT = BLIZZ

------------------------------------------------------------------------
-- Lua globals the client adds
------------------------------------------------------------------------
def("tinsert", table.insert)
def("tremove", table.remove)
def("sort", table.sort)
def("wipe", function(t) for k in pairs(t) do t[k] = nil end return t end)
def("table", table) ; table.wipe = G.wipe
def("strsplit", function(sep, s, limit)
  local out, i = {}, 1
  s = tostring(s or "")
  while true do
    if limit and #out == limit - 1 then out[#out + 1] = s:sub(i) break end
    local a, b = s:find(sep, i, true)
    if not a then out[#out + 1] = s:sub(i) break end
    out[#out + 1] = s:sub(i, a - 1)
    i = b + 1
  end
  return unpack(out)
end)
def("strjoin", function(sep, ...) return table.concat({ ... }, sep) end)
def("strtrim", function(s, chars)
  s = tostring(s or "")
  if chars then local p = "[" .. chars:gsub("%p", "%%%0") .. "]" return (s:gsub("^" .. p .. "+", ""):gsub(p .. "+$", "")) end
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end)
def("strmatch", string.match); def("strfind", string.find); def("strsub", string.sub); def("strlen", string.len)
def("strupper", string.upper); def("strlower", string.lower); def("strrep", string.rep); def("strrev", string.reverse)
def("strbyte", string.byte); def("strchar", string.char); def("gsub", string.gsub); def("format", string.format)
def("gmatch", string.gmatch); def("strcmputf8i", function(a, b) a, b = a:lower(), b:lower() return a < b and -1 or a > b and 1 or 0 end)
def("string", string) ; string.trim = G.strtrim; string.split = function(s, sep, ...) return G.strsplit(sep, s, ...) end
string.join = G.strjoin
def("floor", math.floor); def("ceil", math.ceil); def("abs", math.abs); def("max", math.max); def("min", math.min)
def("sqrt", math.sqrt); def("random", math.random); def("mod", math.fmod); def("fmod", math.fmod); def("exp", math.exp); def("log", math.log)
def("PI", math.pi)
def("getn", table.getn or function(t) return #t end)
def("tContains", function(t, v) for _, x in pairs(t) do if x == v then return true end end return false end)
def("tIndexOf", function(t, v) for i, x in ipairs(t) do if x == v then return i end end end)
def("tInvert", function(t) local o = {} for k, v in pairs(t) do o[v] = k end return o end)
def("tAppendAll", function(t, s) for _, v in ipairs(s) do t[#t + 1] = v end end)
def("tFilter", function(t, f, idx) local o = {} for k, v in pairs(t) do if f(v) then if idx then o[#o + 1] = v else o[k] = v end end end return o end)
def("TableIsEmpty", function(t) return next(t) == nil end)
def("CopyTable", function(t, shallow)
  local function cp(x) if rawtype(x) ~= "table" then return x end local o = {} for k, v in pairs(x) do o[k] = shallow and v or cp(v) end return o end
  return cp(t)
end)
def("Clamp", function(v, a, b) return min(max(v, a), b) end)
def("Saturate", function(v) return min(max(v, 0), 1) end)
def("Round", function(v) return floor(v + 0.5) end)
def("Lerp", function(a, b, t) return a + (b - a) * t end)
def("ClampedPercentageBetween", function(v, a, b) if b == a then return 0 end return min(max((v - a) / (b - a), 0), 1) end)
def("FormatLargeNumber", function(n) return G.BreakUpLargeNumbers(n) end)
def("Mixin", function(o, ...) for i = 1, select("#", ...) do local m = select(i, ...) if m then for k, v in pairs(m) do o[k] = v end end end return o end)
def("CreateFromMixins", function(...) return G.Mixin({}, ...) end)
def("CreateAndInitFromMixin", function(m, ...) local o = G.CreateFromMixins(m) if o.Init then o:Init(...) end return o end)
def("GetCurrentEnvironment", function() return G end)
def("securecall", function(f, ...) if rawtype(f) == "string" then f = G[f] end return f(...) end)
def("securecallfunction", function(f, ...) return f(...) end)
def("secureexecuterange", function(t, f, ...) for k, v in pairs(t) do f(k, v, ...) end end)
def("issecurevariable", function() return false, "Nodewalker" end)
def("issecure", function() return false end)
def("forceinsecure", function() end)
def("hooksecurefunc", function(a, b, c)
  local t, name, fn = G, a, b
  if rawtype(a) == "table" then t, name, fn = a, b, c end
  local orig = t[name]
  if rawtype(orig) ~= "function" then error("hooksecurefunc(): " .. tostring(name) .. " is not a function", 2) end
  t[name] = function(...) local r = WOW.pack(orig(...)); fn(...); return unpack(r, 1, r.n) end
end)
local errHandler = function(e) WOW.errors[#WOW.errors + 1] = { msg = tostring(e), trace = tostring(e), ctx = WOW.ctx, origin = "addon" } end
def("geterrorhandler", function() return errHandler end)
def("seterrorhandler", function(f) errHandler = f end)
def("CallErrorHandler", function(...) return errHandler(...) end)
def("GetCVarBool", G.GetCVarBool)
def("Ambiguate", function(n) return n end)
def("RunNextFrame", function(fn) WOW.addTimer(0, fn) end)
def("C_Timer", {
  After = function(s, fn) if rawtype(fn) ~= "function" then error("C_Timer.After: function expected", 2) end WOW.addTimer(s, fn) end,
  NewTimer = function(s, fn)
    local h = {}
    local t = WOW.addTimer(s, function() fn(h) end)
    h.Cancel = function() t.cancelled = true; h.cancelled = true end
    h.IsCancelled = function() return h.cancelled or false end
    return h
  end,
  NewTicker = function(s, fn, n)
    local h = {}
    local tk = { interval = s, iterations = n, count = 0, handle = h }
    h.Cancel = function() tk.cancelled = true end
    h.IsCancelled = function() return tk.cancelled or false end
    local t = WOW.addTimer(s, fn, tk)
    t.handle = h
    return h
  end,
})
def("CreateFrame", function(...) return WOW.CreateFrame(...) end)
def("CreateFont", function(name) local f = WOW.newFont(name, "FRIZQT", 12, "", { 1, 1, 1 }) return f end)
def("EnumUtil", {
  MakeEnum = function(...) local t = {} for i = 1, select("#", ...) do t[select(i, ...)] = i end return t end,
  GenerateNameTranslation = function(e) local inv = {} for k, v in pairs(e) do inv[v] = k end return function(v) return inv[v] end end,
  IsValid = function() return true end,
})
def("GetFinalNameFromTextureKit", function(fmt, kit)
  if kit == nil then return fmt end
  if rawtype(kit) == "table" then return fmt:format(unpack(kit)) end
  return fmt:format(kit)
end)
def("SetupTextureKitOnFrame", function() end)
def("SetupTextureKitOnRegions", function() end)
def("SecondsFormatter", { Abbreviation = { None = 1, Truncate = 2, OneLetter = 3 }, Interval = { Seconds = 1, Minutes = 2, Hours = 3, Days = 4 } })
def("SecondsFormatterMixin", { Init = function() end, SetStripIntervalWhitespace = function() end, Format = function(self, s) return tostring(math.floor(s or 0)) .. "s" end,
  SetDesiredUnitCount = function() end, SetMinInterval = function() end })
def("Flags_CreateMask", function(...) local m = 0 for i = 1, select("#", ...) do m = m + select(i, ...) end return m end)
def("FlagsUtil", { IsSet = function(a, b) return a % (b + b) >= b end })

-- colours
local ColorMixin = {}
function ColorMixin:GetRGB() return self.r, self.g, self.b end
function ColorMixin:GetRGBA() return self.r, self.g, self.b, self.a end
function ColorMixin:GetRGBAsBytes() return floor(self.r * 255 + 0.5), floor(self.g * 255 + 0.5), floor(self.b * 255 + 0.5) end
function ColorMixin:SetRGB(r, g, b) self.r, self.g, self.b = r, g, b end
function ColorMixin:SetRGBA(r, g, b, a) self.r, self.g, self.b, self.a = r, g, b, a end
function ColorMixin:GenerateHexColor() return ("ff%02x%02x%02x"):format(self:GetRGBAsBytes()) end
function ColorMixin:GenerateHexColorMarkup() return "|c" .. self:GenerateHexColor() end
function ColorMixin:WrapTextInColorCode(t) return "|c" .. self:GenerateHexColor() .. tostring(t) .. "|r" end
function ColorMixin:IsEqualTo(o) return self.r == o.r and self.g == o.g and self.b == o.b and self.a == o.a end
def("ColorMixin", ColorMixin)
def("CreateColor", function(r, g, b, a) local c = G.Mixin({}, ColorMixin) c.r, c.g, c.b, c.a = r, g, b, a or 1 return c end)
local function col(name, r, g, b) def(name, G.CreateColor(r, g, b, 1)) end
col("NORMAL_FONT_COLOR", 1, 0.82, 0); col("HIGHLIGHT_FONT_COLOR", 1, 1, 1); col("GRAY_FONT_COLOR", 0.5, 0.5, 0.5)
col("DISABLED_FONT_COLOR", 0.5, 0.5, 0.5); col("RED_FONT_COLOR", 1, 0.125, 0.125); col("GREEN_FONT_COLOR", 0.1, 1, 0.1)
col("WHITE_FONT_COLOR", 1, 1, 1); col("BLACK_FONT_COLOR", 0, 0, 0); col("YELLOW_FONT_COLOR", 1, 1, 0); col("ORANGE_FONT_COLOR", 1, 0.5, 0.25)
col("LIGHTGRAY_FONT_COLOR", 0.6, 0.6, 0.6); col("DARKGRAY_COLOR", 0.4, 0.4, 0.4); col("BLUE_FONT_COLOR", 0, 0.68, 0.94)
col("PASSIVE_SPELL_FONT_COLOR", 0.77, 0.64, 0); col("TRANSMOG_SOURCE_BOOST_COLOR", 1, 0.5, 1); col("EPIC_PURPLE_COLOR", 0.64, 0.21, 0.93)
col("WARNING_FONT_COLOR", 1, 0.28, 0); col("DIM_RED_FONT_COLOR", 0.8, 0.1, 0.1); col("PURE_GREEN_COLOR", 0, 1, 0)
col("TOOLTIP_DEFAULT_COLOR", 1, 1, 1); col("TOOLTIP_DEFAULT_BACKGROUND_COLOR", 0.09, 0.09, 0.19)
local QC = { [0] = { 0.62, 0.62, 0.62, "ff9d9d9d" }, { 1, 1, 1, "ffffffff" }, { 0.12, 1, 0, "ff1eff00" }, { 0, 0.44, 0.87, "ff0070dd" },
  { 0.64, 0.21, 0.93, "ffa335ee" }, { 1, 0.5, 0, "ffff8000" }, { 0.9, 0.8, 0.5, "ffe6cc80" }, { 0, 0.8, 1, "ff00ccff" } }
local IQC = {}
for q, c in pairs(QC) do IQC[q] = { r = c[1], g = c[2], b = c[3], hex = "|c" .. c[4], color = G.CreateColor(c[1], c[2], c[3], 1) } end
def("ITEM_QUALITY_COLORS", IQC)
def("C_ColorOverrides", { GetColorForQuality = function(q) return IQC[q] and IQC[q].color end })
def("ColorManager", { GetColorDataForItemQuality = function(q) return IQC[q] end, GetFormattedStringForItemQuality = function(t, q) return (IQC[q] and IQC[q].hex or "") .. t .. "|r" end })

-- events and callback registries (Blizzard code only)
local CallbackRegistryMixin = {}
function CallbackRegistryMixin:OnLoad() self.callbacks = {} end
function CallbackRegistryMixin:Init() self.callbacks = {} end
function CallbackRegistryMixin:GenerateCallbackEvents() end
function CallbackRegistryMixin:SetUndefinedEventsAllowed() end
function CallbackRegistryMixin:RegisterCallback(ev, fn, owner, ...) self.callbacks = self.callbacks or {}; local l = self.callbacks[ev] or {} self.callbacks[ev] = l; l[#l + 1] = { fn, owner, ... } end
function CallbackRegistryMixin:RegisterCallbackWithHandle(ev, fn, owner, ...) self:RegisterCallback(ev, fn, owner, ...) return { Unregister = function() end } end
function CallbackRegistryMixin:UnregisterCallback(ev, owner) local l = self.callbacks and self.callbacks[ev] if l then for i = #l, 1, -1 do if l[i][2] == owner then table.remove(l, i) end end end end
function CallbackRegistryMixin:TriggerEvent(ev, ...)
  for _, c in ipairs((self.callbacks or {})[ev] or {}) do
    if c[2] ~= nil and c[2] ~= self then c[1](c[2], ...) else c[1](...) end
  end
end
def("CallbackRegistryMixin", CallbackRegistryMixin)
def("EventRegistry", G.CreateFromMixins(CallbackRegistryMixin))
G.EventRegistry.callbacks = {}
G.EventRegistry.RegisterFrameEventAndCallback = function() end
def("FrameUtil", {
  RegisterFrameForEvents = function(f, evs) for _, e in ipairs(evs) do f:RegisterEvent(e) end end,
  UnregisterFrameForEvents = function(f, evs) for _, e in ipairs(evs) do f:UnregisterEvent(e) end end,
  RegisterFrameForUnitEvents = function(f, evs) for _, e in ipairs(evs) do f:RegisterEvent(e) end end,
  SpecializeFrameWithMixins = function(f, ...) G.Mixin(f, ...) if f.OnLoad then f:OnLoad() end end,
})
def("EventUtil", { ContinueOnAddOnLoaded = function(a, fn) if WOW.addonsLoaded[a] then fn() end end, RegisterOnceFrameEventAndCallback = function() end })
def("TextureKitConstants", { SetVisibility = true, DoNotSetVisibility = false, UseAtlasSize = true, IgnoreAtlasSize = false })
def("GameLimitedMode_IsActive", function() return false end)
def("GetRestrictedAccountData", function() return 0, 0, 0 end)
def("GetAppropriateTooltip", function() return G.GameTooltip end)
def("GameTooltip_Hide", function() G.GameTooltip:Hide() end)
def("GameTooltip_SetTitle", function(t, text, c) t:SetText(text) end)
def("GameTooltip_AddNormalLine", function(t, text) t:AddLine(text, 1, 0.82, 0) end)
def("GameTooltip_AddHighlightLine", function(t, text) t:AddLine(text, 1, 1, 1) end)
def("GameTooltip_AddErrorLine", function(t, text) t:AddLine(text, 1, 0.1, 0.1) end)
def("GameTooltip_AddBlankLineToTooltip", function(t) t:AddLine(" ") end)
def("GameTooltip_AddColoredLine", function(t, text) t:AddLine(text) end)
def("GameTooltip_SetDefaultAnchor", function(t, owner) t:SetOwner(owner, "ANCHOR_NONE") end)
def("InputUtil", { IsGamepadUIEnabled = function() return false end })
def("CreateInterpolator", function() return { Interpolate = function(self, a, b, d, fn, done) fn(b) if done then done() end end, Cancel = function() end } end)
def("InterpolatorUtil", { InterpolateEaseOut = function(...) return ... end, InterpolateLinear = function(a, b, t) return a + (b - a) * t end })
def("SetTextureWithAddressModeOptions", function(tex, file) if tex then tex:SetTexture(file) end end)
def("PixelUtil", { SetSize = function(r, w, h) r:SetSize(w, h) end, SetPoint = function(r, ...) r:SetPoint(...) end,
  SetWidth = function(r, w) r:SetWidth(w) end, SetHeight = function(r, h) r:SetHeight(h) end, GetNearestPixelSize = function(v) return v end })
def("ButtonStateBehaviorMixin", {
  OnLoad = function(self) self.over, self.down = false, false end,
  OnEnter = function(self) self.over = true; if self.OnButtonStateChanged then self:OnButtonStateChanged() end return true end,
  OnLeave = function(self) self.over = false; if self.OnButtonStateChanged then self:OnButtonStateChanged() end return true end,
  OnMouseDown = function(self) self.down = true return true end,
  OnMouseUp = function(self) self.down = false return true end,
  OnEnable = function(self) if self.OnButtonStateChanged then self:OnButtonStateChanged() end end,
  OnDisable = function(self) if self.OnButtonStateChanged then self:OnButtonStateChanged() end end,
  IsOver = function(self) return self.over end, IsDown = function(self) return self.down end,
  IsDownOver = function(self) return self.over and self.down end,
  SetDisplacedRegions = function() end, DesaturateIfDisabled = function() end,
})

------------------------------------------------------------------------
-- Atlases. The export lists the atlases Blizzard's own code uses; the
-- client has many more. Without game art (WOW.templatesOff) none exist.
-- Sizes are guesses unless listed in ATLAS_SIZES (recorded "atlasSize").
------------------------------------------------------------------------
WOW.knownAtlases = KNOWN_ATLASES or {}
WOW.ATLAS_SIZES = {
  ["uiframe-tab-left"] = { 20, 36 }, ["uiframe-tab-right"] = { 20, 36 }, ["_uiframe-tab-center"] = { 1, 36 },
  ["uiframe-activetab-left"] = { 20, 42 }, ["uiframe-activetab-right"] = { 20, 42 }, ["_uiframe-activetab-center"] = { 1, 42 },
  ["common-dropdown-a-button"] = { 27, 26 }, ["common-dropdown-textholder"] = { 120, 33 }, ["common-dropdown-b-button"] = { 135, 26 },
  ["common-search-magnifyingglass"] = { 14, 14 }, ["common-search-clearbutton"] = { 14, 14 },
  ["common-button-list-plus"] = { 14, 14 }, ["common-sidetab"] = { 50, 55 }, ["common-button-list-minus"] = { 14, 14 },
}
function WOW.atlasInfo(name)
  if WOW.templatesOff or WOW.noAtlases then return nil end
  if rawtype(name) ~= "string" then return nil end
  if WOW.missingAtlases and WOW.missingAtlases[name] then return nil end
  if not WOW.knownAtlases[name] and not WOW.knownAtlases[name:lower()] then record("atlasUnverified", name, 5) end
  local sz = WOW.ATLAS_SIZES[name]
  if not sz then sz = { 16, 16 } end
  return { width = sz[1], height = sz[2], file = "atlas:" .. name, filename = "atlas:" .. name, leftTexCoord = 0, rightTexCoord = 1,
    topTexCoord = 0, bottomTexCoord = 1, tilesHorizontally = false, tilesVertically = false, sliceData = nil }
end
def("C_Texture", { GetAtlasInfo = function(n) return WOW.atlasInfo(n) end, GetFilenameFromFileDataID = function(id) return tostring(id) end,
  IsTitleIconTextureReady = function() return true end })
def("GetAtlasInfo", G.C_Texture.GetAtlasInfo)

------------------------------------------------------------------------
-- Templates from the XML export
------------------------------------------------------------------------
if TEMPLATES_FILE then
  local chunk = assert(loadfile(TEMPLATES_FILE))
  WOW.TEMPLATES = chunk()
end

-- hand templates: the ones the export lacks (the real client has them)
local H = WOW.HAND_TEMPLATES
local BackdropTemplateMixin = {}
function BackdropTemplateMixin:SetBackdrop(info) self.backdropInfo = info; self.__s.backdrop = info end
function BackdropTemplateMixin:GetBackdrop() return self.backdropInfo end
function BackdropTemplateMixin:SetBackdropColor(r, g, b, a) self.__s.bdColor = { r, g, b, a or 1 } end
function BackdropTemplateMixin:GetBackdropColor() return unpack(self.__s.bdColor or { 1, 1, 1, 1 }) end
function BackdropTemplateMixin:SetBackdropBorderColor(r, g, b, a) self.__s.bdBorder = { r, g, b, a or 1 } end
function BackdropTemplateMixin:GetBackdropBorderColor() return unpack(self.__s.bdBorder or { 1, 1, 1, 1 }) end
function BackdropTemplateMixin:ApplyBackdrop() end
function BackdropTemplateMixin:ClearBackdrop() self.backdropInfo = nil; self.__s.backdrop = nil end
function BackdropTemplateMixin:OnBackdropLoaded() end
function BackdropTemplateMixin:OnBackdropSizeChanged() end
function BackdropTemplateMixin:HasBackdropInfo(i) return self.backdropInfo == i end
function BackdropTemplateMixin:SetupTextureCoordinates() end
def("BackdropTemplateMixin", BackdropTemplateMixin)
def("BACKDROP_TOOLTIP_16_16_5555", { bgFile = "x", edgeFile = "x", edgeSize = 16 })
H.BackdropTemplate = function(o) for k, v in pairs(BackdropTemplateMixin) do rawset(o, k, v) end end
H.TooltipBackdropTemplate = H.BackdropTemplate
H.SecureActionButtonTemplate = function(o) end
H.SecureHandlerBaseTemplate = function(o) end
H.SecureFrameTemplate = function(o) end
H.GameTooltipTemplate = function(o) end
H.CooldownFrameTemplate = function(o) end
H.UIPanelButtonNoTooltipTemplate = function(o)
  local s = o.__s
  s.fontNormal = WOW.fontOf("GameFontNormal")
  s.fontHighlight = WOW.fontOf("GameFontHighlight")
  s.fontDisabled = WOW.fontOf("GameFontDisable")
  if o.SetNormalTexture then
    for _, k in ipairs({ "Left", "Middle", "Right" }) do
      local t = o:CreateTexture(nil, "BACKGROUND")
      rawset(o, k, t)
      t.__s.atlas = "128-RedButton-" .. k
    end
    o.Left:SetPoint("TOPLEFT"); o.Left:SetPoint("BOTTOMLEFT"); o.Left:SetWidth(12)
    o.Right:SetPoint("TOPRIGHT"); o.Right:SetPoint("BOTTOMRIGHT"); o.Right:SetWidth(12)
    o.Middle:SetPoint("TOPLEFT", o.Left, "TOPRIGHT"); o.Middle:SetPoint("BOTTOMRIGHT", o.Right, "BOTTOMLEFT")
  end
  local fs = o:CreateFontString(nil, "ARTWORK")
  fs:SetFontObject("GameFontNormal")
  fs:SetPoint("CENTER")
  rawset(o, "Text", fs)
  s.fontString = fs
end
H.ScrollBarBaseTemplate = function(o) end
H.UIPanelScrollFrameTemplate = function(o)
  local bar = WOW.CreateFrame("Slider", o.__s.name and (o.__s.name .. "ScrollBar") or nil, o)
  bar:SetPoint("TOPLEFT", o, "TOPRIGHT", 6, -16)
  bar:SetPoint("BOTTOMLEFT", o, "BOTTOMRIGHT", 6, 16)
  bar:SetWidth(16)
  rawset(o, "ScrollBar", bar)
end
H.ScrollFrameTemplate = H.UIPanelScrollFrameTemplate
H.InsetFrameTemplate3 = function(o) end
H.UIPanelSquareButton = function(o) o:SetSize(32, 32) end
H.OptionsSliderTemplate = function(o)
  for _, k in ipairs({ "Text", "Low", "High" }) do
    local fs = o:CreateFontString(o.__s.name and (o.__s.name .. k) or nil, "ARTWORK", "GameFontHighlightSmall")
    rawset(o, k, fs)
  end
  o.Text:SetPoint("BOTTOM", o, "TOP"); o.Low:SetPoint("TOPLEFT", o, "BOTTOMLEFT"); o.High:SetPoint("TOPRIGHT", o, "BOTTOMRIGHT")
  o:SetSize(144, 17)
end

------------------------------------------------------------------------
-- The menu system (hand-written after Blizzard_Menu's API: SetupMenu,
-- element descriptions, MenuUtil, MenuResponse). Menus are data here: a
-- test opens one with WOW.openMenu(owner) and picks entries.
------------------------------------------------------------------------
local MenuResponse = { Open = 1, Refresh = 2, Close = 3, CloseAll = 4 }
def("MenuResponse", MenuResponse)
local Desc = {}
local descMT = { __index = function(t, k)
  local m = Desc[k]
  if m then return m end
  if rawtype(k) == "string" and k:match("^[A-Z]") then
    record("method", "MenuElementDescription:" .. k, 3)
    return function() end
  end
end }
local function newDesc(kind, text, parent)
  return setmetatable({ kind = kind, text = text, children = {}, parent = parent, initializers = {}, enabled = true }, descMT)
end
WOW.newMenuDescription = newDesc
local function add(self, d) self.children[#self.children + 1] = d; d.parent = self; return d end
function Desc:CreateButton(text, cb, data) local d = newDesc("button", text, self) d.callback, d.data = cb, data return add(self, d) end
function Desc:CreateCheckbox(text, isSel, setSel, data) local d = newDesc("checkbox", text, self) d.isSelected, d.setSelected, d.data = isSel, setSel, data return add(self, d) end
function Desc:CreateRadio(text, isSel, setSel, data) local d = newDesc("radio", text, self) d.isSelected, d.setSelected, d.data = isSel, setSel, data return add(self, d) end
function Desc:CreateTitle(text) return add(self, newDesc("title", text, self)) end
function Desc:CreateDivider() return add(self, newDesc("divider", nil, self)) end
function Desc:CreateSpacer() return add(self, newDesc("spacer", nil, self)) end
function Desc:CreateTemplate(t) local d = newDesc("template", nil, self) d.template = t return add(self, d) end
function Desc:CreateColorSwatch(text, cb, info) local d = newDesc("swatch", text, self) d.callback = cb return add(self, d) end
function Desc:QueueTitle(text) return self:CreateTitle(text) end
function Desc:QueueDivider() return self:CreateDivider() end
function Desc:QueueSpacer() return self:CreateSpacer() end
function Desc:ClearQueue() end
function Desc:Insert(d) return add(self, d) end
function Desc:SetTag(t) self.tag = t end
function Desc:SetScrollMode(h) self.scrollHeight = h end
function Desc:SetGridMode(...) self.grid = { ... } end
function Desc:SetMinimumWidth(w) self.minWidth = w end
function Desc:SetMaximumWidth(w) self.maxWidth = w end
function Desc:AddInitializer(fn) self.initializers[#self.initializers + 1] = fn end
function Desc:SetFinalInitializer(fn) self.initializers[#self.initializers + 1] = fn end
function Desc:SetTooltip(fn) self.tooltip = fn end
function Desc:SetTitleAndTextTooltip(a, b) self.tooltipText = { a, b } end
function Desc:SetEnabled(v) self.enabled = v end
function Desc:IsEnabled()
  local v = self.enabled
  if rawtype(v) == "function" then return v(self) and true or false end
  return v ~= false
end
function Desc:SetResponse(r) self.response = r end
function Desc:SetResponder(fn) self.responder = fn end
function Desc:SetRadio(on) self.isRadio = on end
function Desc:IsRadio() return self.kind == "radio" or self.isRadio end
function Desc:SetSelectionIgnored() self.selectionIgnored = true end
function Desc:IsSelectionIgnored() return self.selectionIgnored or false end
function Desc:SetCanSelect(fn) self.canSelect = fn end
function Desc:SetIsSelected(fn) self.isSelected = fn end
function Desc:IsSelected() if self.isSelected then return self.isSelected(self.data) and true or false end return false end
function Desc:GetData() return self.data end
function Desc:SetData(d) self.data = d end
function Desc:GetText() return self.text end
function Desc:SetText(t) self.text = t end
function Desc:SetOnEnter(fn) self.onEnter = fn end
function Desc:SetOnLeave(fn) self.onLeave = fn end
function Desc:SetShouldPlaySoundOnSubmenuClick() end
function Desc:SetShouldRespondIfSubmenu(v) self.respondIfSubmenu = v end
function Desc:SetSoundKit() end
function Desc:HasElements() return #self.children > 0 end
function Desc:EnumerateElementDescriptions() return ipairs(self.children) end
function Desc:AddMenuResponseCallback(fn) self.responseCallbacks = self.responseCallbacks or {} table.insert(self.responseCallbacks, fn) end
function Desc:AddMenuChangedCallback(fn) end
function Desc:AddMenuAcquiredCallback(fn) end
function Desc:AddMenuReleasedCallback(fn) end
function Desc:SetMenuMixin() end
function Desc:GetParent() return self.parent end
function Desc:CanOpenSubmenu() return #self.children > 0 end
-- pick an entry, as a click in the open menu would
function Desc:Pick(inputContext, button)
  if not self:IsEnabled() then return nil end
  local r
  if self.kind == "checkbox" or self.kind == "radio" then
    if self.setSelected then r = self.setSelected(self.data, { context = inputContext, buttonName = button or "LeftButton" }, nil) end
    if r == nil then r = self.kind == "radio" and MenuResponse.Close or MenuResponse.Refresh end
  elseif self.kind == "button" or self.kind == "swatch" then
    if self.callback then r = self.callback(self.data, { context = inputContext, buttonName = button or "LeftButton" }, nil) end
    if r == nil then r = self.response or MenuResponse.Close end
  else
    return nil
  end
  if self.responder then self.responder(self.data, r) end
  return r
end

local function traverse(d, fn)
  for _, c in ipairs(d.children) do
    if fn(c) then return true end
    if traverse(c, fn) then return true end
  end
end
local function selections(root)
  local out = {}
  traverse(root, function(c)
    if (c.kind == "radio" or c.kind == "checkbox") and c.isSelected and c.isSelected(c.data) then out[#out + 1] = c end
  end)
  return out
end
def("MenuUtil", {
  CreateRootMenuDescription = function() return newDesc("root") end,
  TraverseMenu = function(d, fn) return traverse(d, fn) end,
  GetSelections = selections,
  GetElementText = function(d) return d.text end,
  CreateContextMenu = function(owner, gen)
    local root = newDesc("root")
    gen(owner, root)
    local m = { owner = owner, root = root, context = true }
    WOW.openMenus = WOW.openMenus or {}
    table.insert(WOW.openMenus, m)
    WOW.lastMenu = m
    return m
  end,
  CreateButton = function(text, cb, data) local d = newDesc("button", text) d.callback, d.data = cb, data return d end,
  CreateCheckbox = function(text, a, b, data) local d = newDesc("checkbox", text) d.isSelected, d.setSelected, d.data = a, b, data return d end,
  CreateRadio = function(text, a, b, data) local d = newDesc("radio", text) d.isSelected, d.setSelected, d.data = a, b, data return d end,
  CreateRadioMenu = function() return nil end,
  CreateButtonMenu = function() return nil end,
  HideTooltip = function() end, ShowTooltip = function() end,
  SetElementText = function(d, t) d.text = t end,
})
def("Menu", { GetManager = function() return { GetOpenMenu = function() return WOW.lastMenu end } end, PopulateDescription = function(gen, owner, root) gen(owner, root) end,
  ModifyMenu = function(tag, fn) WOW.menuModifiers = WOW.menuModifiers or {}; WOW.menuModifiers[tag] = fn end })
def("MenuVariants", { GetDefaultMenuMixin = function() return nil end, GetDropdownOpenSoundKit = function() return 0 end, GetDropdownCloseSoundKit = function() return 0 end })

-- the DropdownButton intrinsic and its text mixins (after DropdownButton.lua / MenuTemplates.lua)
local DropdownButtonMixin = {}
function DropdownButtonMixin:SetupMenu(gen)
  assert(rawtype(gen) == "function", "DropdownButtonMixin:SetupMenu(generator): argument is not a function.")
  self.menuGenerator = gen
  if self:IsShown() then self:GenerateMenu() end
end
function DropdownButtonMixin:GenerateMenu()
  if not self.menuGenerator then return end
  local root = newDesc("root")
  self.menuGenerator(self, root)
  self.menuDescription = root
  self:SignalUpdate()
end
function DropdownButtonMixin:GetMenuDescription() return self.menuDescription end
function DropdownButtonMixin:HasElements() return self.menuDescription and self.menuDescription:HasElements() or false end
function DropdownButtonMixin:SignalUpdate() if self.menuDescription then self:UpdateToMenuSelections(self.menuDescription, selections(self.menuDescription)) end end
function DropdownButtonMixin:Update() self:SignalUpdate() end
function DropdownButtonMixin:UpdateToMenuSelections() end
function DropdownButtonMixin:IsMenuOpen() return self.menuOpen or false end
function DropdownButtonMixin:OpenMenu() WOW.openMenu(self) end
function DropdownButtonMixin:CloseMenu() self.menuOpen = false end
function DropdownButtonMixin:SetMenuOpen(o) if o then self:OpenMenu() else self:CloseMenu() end end
function DropdownButtonMixin:EnableRegenerateOnResponse() self.shouldRegenerateOnResponse = true end
function DropdownButtonMixin:OnMenuResponse() if self.shouldRegenerateOnResponse then self:GenerateMenu() else self:SignalUpdate() end end
function DropdownButtonMixin:SetMenuAnchor(a) self.menuAnchor = a end
function DropdownButtonMixin:RegisterCallback() end
function DropdownButtonMixin:UnregisterCallback() end
function DropdownButtonMixin:TriggerEvent() end
function DropdownButtonMixin:CollectSelectionData() return selections(self.menuDescription or newDesc("root")) end
function DropdownButtonMixin:GetSelectionData() return self:CollectSelectionData() end
function DropdownButtonMixin:SetDefaultText(t) self.defaultText = t; if self.UpdateText then self:UpdateText() end end
function DropdownButtonMixin:Pick(desc) local r = desc:Pick() if r then self:UpdateToMenuSelections(self:GetMenuDescription()) end end
def("DropdownButtonMixin", DropdownButtonMixin)
local DropdownTextMixin = {}
function DropdownTextMixin:OnLoad() if self.text then self:SetText(self.text) end end
function DropdownTextMixin:GetText() return self.text end
function DropdownTextMixin:SetText(t) self.text = t; self:UpdateText() end
function DropdownTextMixin:GetUpdateText() return self.text end
function DropdownTextMixin:UpdateText()
  if not self.Text then return end
  self.Text:SetText(self:GetUpdateText())
  if self.resizeToText then
    local w = self.Text:GetUnboundedStringWidth() + (self.resizeToTextPadding or 0)
    if self.resizeToTextMaxWidth then w = min(self.resizeToTextMaxWidth, w) end
    if self.resizeToTextMinWidth then w = max(self.resizeToTextMinWidth, w) end
    self:SetWidth(w)
  end
end
function DropdownTextMixin:UpdateToMenuSelections() self:UpdateText() end
def("DropdownTextMixin", DropdownTextMixin)
local DropdownSelectionTextMixin = G.CreateFromMixins(DropdownTextMixin)
function DropdownSelectionTextMixin:OnLoad() DropdownTextMixin.OnLoad(self) end
function DropdownSelectionTextMixin:GetUpdateText() return self.text or self.defaultText end
function DropdownSelectionTextMixin:GetDefaultText() return self.defaultText end
function DropdownSelectionTextMixin:SetDefaultText(t) self.defaultText = t; self:UpdateText() end
function DropdownSelectionTextMixin:SetSelectionTranslator(fn) self.selectionTranslator = fn end
function DropdownSelectionTextMixin:SetSelectionText(fn) self.selectionFunc = fn end
function DropdownSelectionTextMixin:OverrideText(t) if not t then return end self.disableSelectionText = true; self:SetText(t) end
function DropdownSelectionTextMixin:UpdateToMenuSelections(root, sels)
  if self.disableSelectionText then return end
  if not sels and root then sels = selections(root) end
  local text
  if self.selectionFunc then text = self.selectionFunc(sels) end
  if text == nil and sels then
    local texts = {}
    for _, s in ipairs(sels) do if not s:IsSelectionIgnored() then texts[#texts + 1] = self.selectionTranslator and self.selectionTranslator(s) or s.text end end
    if #texts > 0 then text = self.dontConcatenateText and texts[1] or table.concat(texts, G.LIST_DELIMITER) end
  end
  self:SetText(text or self.defaultText)
end
def("DropdownSelectionTextMixin", DropdownSelectionTextMixin)
def("WowStyle1DropdownMixin", G.CreateFromMixins(G.ButtonStateBehaviorMixin, DropdownSelectionTextMixin))
G.WowStyle1DropdownMixin.OnLoad = function(self) G.ButtonStateBehaviorMixin.OnLoad(self); DropdownSelectionTextMixin.OnLoad(self) end
def("WowStyle1FilterDropdownMixin", G.CreateFromMixins(G.ButtonStateBehaviorMixin, DropdownTextMixin))
G.WowStyle1FilterDropdownMixin.OnLoad = function(self) G.ButtonStateBehaviorMixin.OnLoad(self); DropdownTextMixin.OnLoad(self) end
def("WowStyle2DropdownMixin", G.CreateFromMixins(G.ButtonStateBehaviorMixin, DropdownSelectionTextMixin))
G.WowStyle2DropdownMixin.OnLoad = G.WowStyle1DropdownMixin.OnLoad
def("WowStyle1ArrowDropdownMixin", G.CreateFromMixins(G.ButtonStateBehaviorMixin))
-- the DropdownButton frame type carries DropdownButtonMixin (an intrinsic)
H.__DropdownButton = function(o) for k, v in pairs(DropdownButtonMixin) do rawset(o, k, v) end end

-- Behavioral fixtures for clean checkouts. XML exports, when supplied, take precedence.
local function dropdown(o, mixin, showText)
  for k, v in pairs(mixin) do rawset(o, k, v) end
  if showText then
    o.Text = o:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    o.Text:SetPoint("LEFT", 8, 0)
    o.Text:SetPoint("RIGHT", -18, 0)
  end
end
if not WOW.TEMPLATES.WowStyle1DropdownTemplate then
  H.WowStyle1DropdownTemplate = function(o) dropdown(o, G.WowStyle1DropdownMixin, true) end
end
if not WOW.TEMPLATES.WowStyle1FilterDropdownTemplate then
  H.WowStyle1FilterDropdownTemplate = function(o) dropdown(o, G.WowStyle1FilterDropdownMixin, true) end
end
if not WOW.TEMPLATES.UIPanelButtonTemplate then
  H.UIPanelButtonTemplate = H.UIPanelButtonNoTooltipTemplate
end
if not WOW.TEMPLATES.SharedButtonSmallTemplate then
  H.SharedButtonSmallTemplate = H.UIPanelButtonNoTooltipTemplate
end
if not WOW.TEMPLATES.PanelTabButtonTemplate then
  H.PanelTabButtonTemplate = function(o)
    H.UIPanelButtonNoTooltipTemplate(o)
    for _, part in ipairs({ "LeftActive", "MiddleActive", "RightActive" }) do
      o[part] = o:CreateTexture(nil, "BACKGROUND")
      o[part]:Hide()
    end
  end
end
if not WOW.TEMPLATES.PortraitFrameTemplate then
  H.PortraitFrameTemplate = function(o)
    o.NineSlice = WOW.CreateFrame("Frame", nil, o)
    o.NineSlice:SetAllPoints()
    o.TitleContainer = WOW.CreateFrame("Frame", nil, o)
    o.TitleContainer:SetPoint("TOPLEFT", 60, 0)
    o.TitleContainer:SetPoint("TOPRIGHT", -30, 0)
    o.TitleContainer:SetHeight(22)
    o.TitleContainer.TitleText = o.TitleContainer:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    o.TitleContainer.TitleText:SetPoint("CENTER")
    o.SetTitle = function(self, text) self.TitleContainer.TitleText:SetText(text) end
    o.CloseButton = WOW.CreateFrame("Button", nil, o)
    o.CloseButton:SetSize(24, 24)
    o.CloseButton:SetPoint("TOPRIGHT")
  end
end
if not WOW.TEMPLATES.ProfessionsRankBarTemplate then
  H.ProfessionsRankBarTemplate = function(o)
    o:SetSize(220, 20)
    o.Rank = WOW.CreateFrame("Frame", nil, o)
    o.Rank:SetAllPoints()
    o.Rank.Text = o.Rank:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    o.Rank.Text:SetPoint("CENTER")
    o.ExpansionDropdownButton = WOW.CreateFrame("DropdownButton", nil, o)
    o.ExpansionDropdownButton:SetSize(20, 20)
    o.ExpansionDropdownButton:SetPoint("RIGHT")
    o.Update = function(self, info)
      self.Rank.Text:SetText(("%s %d/%d"):format(info.professionName or "", info.skillLevel or 0, info.maxSkillLevel or 0))
    end
  end
end

-- open a dropdown's menu (as a click does) and return it: { owner, root, entries = { {desc, depth, path} } }
function WOW.openMenu(owner)
  local gen = rawget(owner, "menuGenerator")
  local root
  if gen then
    root = newDesc("root")
    local ok = WOW.safecall("menu generator", gen, owner, root)
    if not ok then return nil end
    rawset(owner, "menuDescription", root)
  elseif rawget(owner, "menuDescription") then
    root = owner.menuDescription
  else
    error("[mock] openMenu: no menu on " .. tostring(owner))
  end
  rawset(owner, "menuOpen", true)
  local m = { owner = owner, root = root }
  WOW.lastMenu = m
  return m
end
-- every entry of a menu, flattened: { desc, depth, path = "Parent > Child" }
function WOW.menuEntries(m)
  local out = {}
  local function walk(d, depth, path)
    for _, c in ipairs(d.children) do
      local p = c.text and ((path ~= "" and (path .. " > ") or "") .. WOW.stripMarkup(c.text)) or path
      out[#out + 1] = { desc = c, depth = depth, path = p, kind = c.kind, text = c.text, enabled = c:IsEnabled(),
        selected = (c.kind == "radio" or c.kind == "checkbox") and c.isSelected and c.isSelected(c.data) or false }
      walk(c, depth + 1, p)
    end
  end
  walk(m.root, 0, "")
  return out
end
-- pick an entry (desc or text pattern); updates the owner the way a response does
function WOW.pickMenu(m, which)
  local desc = which
  if rawtype(which) == "string" then
    for _, e in ipairs(WOW.menuEntries(m)) do
      if e.text and (WOW.stripMarkup(e.text) == which or WOW.stripMarkup(e.text):find(which, 1, true) or e.path == which) and (e.kind ~= "title") then desc = e.desc break end
    end
    if rawtype(desc) == "string" then error("[mock] no menu entry matching '" .. which .. "'") end
  end
  local ok, r = WOW.safecall("menu pick", desc.Pick, desc)
  local owner = m.owner
  if owner and rawget(owner, "OnMenuResponse") then WOW.safecall("menu response", owner.OnMenuResponse, owner, m, desc) end
  if r == MenuResponse.Close or r == MenuResponse.CloseAll then if owner then rawset(owner, "menuOpen", false) end end
  return r
end

------------------------------------------------------------------------
-- ScrollUtil (the part the addon uses)
------------------------------------------------------------------------
local ScrollBarMixin = {}
function ScrollBarMixin:SetHideIfUnscrollable(on) self.hideIfUnscrollable = on end
function ScrollBarMixin:SetScrollPercentage(p) self.scrollPercentage = p end
function ScrollBarMixin:GetScrollPercentage() return self.scrollPercentage or 0 end
function ScrollBarMixin:SetVisibleExtentPercentage(p) self.visibleExtent = p end
function ScrollBarMixin:SetPanExtentPercentage(p) self.panExtent = p end
function ScrollBarMixin:HasScrollableExtent() return (self.visibleExtent or 1) < 1 end
function ScrollBarMixin:RegisterCallback() end
function ScrollBarMixin:Update() end
function ScrollBarMixin:SetInterpolateScroll() end
def("ScrollBarMixin", ScrollBarMixin)
local function syncBar(sf, bar)
  local range = sf:GetVerticalScrollRange()
  local h = sf:GetHeight()
  local ch = h + range
  bar:SetVisibleExtentPercentage(ch > 0 and h / ch or 1)
  bar:SetScrollPercentage(range > 0 and sf:GetVerticalScroll() / range or 0)
  if bar.hideIfUnscrollable then bar:SetShown(range > 0.5) end
end
WOW.scrollBars = {}
def("ScrollUtil", {
  InitScrollFrameWithScrollBar = function(sf, bar)
    for k, v in pairs(ScrollBarMixin) do if rawget(bar, k) == nil then rawset(bar, k, v) end end
    WOW.scrollBars[sf] = bar
    sf:HookScript("OnVerticalScroll", function() syncBar(sf, bar) end)
    sf:HookScript("OnScrollRangeChanged", function() syncBar(sf, bar) end)
    syncBar(sf, bar)
  end,
  RegisterScrollBoxWithScrollBar = function() end,
  InitScrollBoxListWithScrollBar = function() end,
  AddManagedScrollBarVisibilityBehavior = function() end,
})
-- (the client updates scroll bars every frame; the mock syncs them in WOW.layoutPass)
local basePass = WOW.layoutPass
function WOW.layoutPass()
  basePass()
  for sf, bar in pairs(WOW.scrollBars) do syncBar(sf, bar) end
end

------------------------------------------------------------------------
-- Blizzard Lua the mock runs (real behaviour for these templates and functions)
------------------------------------------------------------------------
WOW.BLIZZARD_LUA = {
  "Blizzard_SharedXML/Mainline/NineSliceLayouts.lua",
  "Blizzard_SharedXML/Camelot/NineSliceLayoutOverrides.lua",
  "Blizzard_SharedXML/NineSlice.lua",
  "Blizzard_SharedXML/SelectableButton.lua",
  "Blizzard_SharedXML/Shared/Button/UIButtonTemplate.lua",
  "Blizzard_SharedXML/Shared/Button/ThreeSliceButtonTemplate.lua",
  "Blizzard_SharedXML/Shared/Button/UIPanelButtonTemplates.lua",
  "Blizzard_SharedXML/Shared/InputBox/InputBoxTemplates.lua",
  "Blizzard_SharedXML/Shared/Tabs/MinimalTab.lua",
  "Blizzard_SharedXML/Shared/Slider/MinimalSlider.lua",
  "Blizzard_SharedXML/ListTemplates.lua",
  "Blizzard_SharedXML/PortraitFrame.lua",
  "Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.lua",
  "Blizzard_SharedXML/Camelot/SharedUIPanelTemplates.lua",
  "Blizzard_ProfessionsTemplates/Blizzard_Professions.lua",
  "Blizzard_ProfessionsTemplates/Camelot/Blizzard_Professions.lua",
  "Blizzard_ProfessionsTemplates/Blizzard_ProfessionsRankBar.lua",
}
function WOW.loadBlizzardLua()
  for _, rel in ipairs(WOW.BLIZZARD_LUA) do
    local path = BLIZZ .. "/" .. rel
    local chunk, err = loadfile(path)
    if not chunk then
      WOW.blizzardFiles[rel] = "syntax: " .. tostring(err)
      WOW.errors[#WOW.errors + 1] = { msg = tostring(err), trace = tostring(err), ctx = "blizzard load", origin = "blizzard" }
    else
      local ok = WOW.safecall("blizzard load " .. rel, chunk)
      WOW.blizzardFiles[rel] = ok and "ok" or "error"
    end
  end
end
-- A client export is optional. When explicitly supplied, surface any broken paths.
local export = io.open(BLIZZ .. "/" .. WOW.BLIZZARD_LUA[1], "r")
if export or BLIZZARD_ROOT then WOW.loadBlizzardLua() end
if export then export:close() end

-- Use the mock's current skill line when the client's helper is unavailable.
if not rawget(G, "Professions") then def("Professions", {}) end
if not G.Professions.GetProfessionInfo then
  G.Professions.GetProfessionInfo = function() return WOW.profInfo(WOW.trade.open) end
end

if not rawget(G, "PanelTemplates_TabResize") then
  def("PanelTemplates_TabResize", function(tab, padding, absolute, minimum, maximum)
    local width = absolute or tab:GetTextWidth() + (padding or 0) + 20
    if minimum then width = max(width, minimum) end
    if maximum then width = min(width, maximum) end
    tab:SetWidth(width)
  end)
end

if not rawget(G, "PanelTemplates_SetTab") then
  def("PanelTemplates_SetTab", function(holder, index)
    holder.selectedTab = index
    for _, child in ipairs(holder.__s.children) do
      if child:IsObjectType("Button") and child.LeftActive then
        local selected = child:GetID() == index
        for _, part in ipairs({ child.LeftActive, child.MiddleActive, child.RightActive }) do part:SetShown(selected) end
      end
    end
  end)
end

-- mixins the export's XML names but whose Lua the mock doesn't run
local function ensure(name, t) if rawtype(rawget(G, name)) ~= "table" then def(name, t) end end
ensure("NarrationEditBoxMixin", {})
ensure("NarrationSearchBoxMixin", {})
ensure("NarrationSliderMixin", {})
ensure("FocusFramesInterfaceMixin", {})
ensure("ClearButtonMixin", { OnClick = function(self) local e = self:GetParent() e:SetText(""); e:ClearFocus() end,
  OnEnter = function() end, OnLeave = function() end, OnMouseDown = function() end, OnMouseUp = function() end })
ensure("DisabledTooltipButtonMixin", {})

------------------------------------------------------------------------
-- The Professions window (Blizzard_Professions, Camelot): built from the
-- XML skeleton; its behaviour here is hand-written after the Camelot Lua.
------------------------------------------------------------------------
local ProfessionsMixin = {}
function ProfessionsMixin:OnLoad() end
function ProfessionsMixin:OnShow() end
function ProfessionsMixin:OnHide()
  -- closing the window closes the trade skill (Blizzard_ProfessionsFrame.lua)
  if WOW.trade.open then WOW.trade.open = nil; WOW.fire("TRADE_SKILL_CLOSE") end
end
function ProfessionsMixin:OnEvent() end
function ProfessionsMixin:SelectBookPage()
  -- Camelot/Blizzard_ProfessionsFrame.lua
  G.ProfessionsFrame.BookPage:Show()
  G.ProfessionsFrame.CraftingPage:Hide()
  if self.SetPortraitToAsset then pcall(self.SetPortraitToAsset, self, "Interface/ICONS/INV_SideTab_Professions_c60") end
  if self.SetTitle then pcall(self.SetTitle, self, G.TRADE_SKILLS) end
end
function ProfessionsMixin:SetTitleFormatted(fmt, ...) if self.SetTitle then self:SetTitle(fmt:format(...)) end end
function ProfessionsMixin:RefreshRightTabs() end
function ProfessionsMixin:GetCurrentPage() return self.CraftingPage:IsShown() and self.CraftingPage or self.BookPage end
ensure("ProfessionsMixin", ProfessionsMixin)
local CraftingPageMixin = {}
function CraftingPageMixin:OnLoad() end
function CraftingPageMixin:OnShow() end
function CraftingPageMixin:OnHide() end
function CraftingPageMixin:OnEvent() end
function CraftingPageMixin:GetButtonTemplate() return "SharedButtonSmallTemplate" end -- Camelot override
function CraftingPageMixin:GetDesiredPageWidth() return 782 end
ensure("ProfessionsCraftingPageMixin", CraftingPageMixin)
ensure("ProfessionsBookPageFrameMixin", { OnLoad = function() end, OnShow = function() end, OnHide = function() end, OnEvent = function() end })
ensure("ProfessionsBookRightTabMixin", { OnLoad = function() end })

function WOW.ensureProfessionsLoaded()
  if rawget(G, "ProfessionsFrame") then return G.ProfessionsFrame end
  local f
  WOW.building = "blizzard"
  local ok, err = WOW.safecall("Blizzard_Professions load", function()
    f = WOW.CreateFrame("Frame", "ProfessionsFrame", G.UIParent, not WOW.templatesOff and "ProfessionsFrame" or nil)
  end)
  WOW.building = nil
  if not f then error("[mock] could not build ProfessionsFrame: " .. tostring(err)) end
  -- (game-art mode off: the skeleton is the same frame minus every template; the addon needs its pages)
  if not rawget(f, "CraftingPage") then
    f.CraftingPage = WOW.CreateFrame("Frame", nil, f); f.CraftingPage:SetAllPoints()
    for k, v in pairs(CraftingPageMixin) do f.CraftingPage[k] = v end
    f.BookPage = WOW.CreateFrame("Frame", nil, f); f.BookPage:SetAllPoints(); f.BookPage:Hide()
    for k, v in pairs(ProfessionsMixin) do f[k] = v end
  end
  f:HookScript("OnHide", ProfessionsMixin.OnHide)
  f:SetWidth(750) -- (Camelot: professionsFrameWidthOverride)
  f:SetHeight(594)
  if #f.__s.pointOrder == 0 then f:SetPoint("TOPLEFT", G.UIParent, "TOPLEFT", 16, -116) end
  f:Hide()
  for _, o in ipairs(WOW.all) do
    local s = o.__s
    local p = o
    while p do if p == f then s.blizz = true break end p = p.__s.parent end
  end
  WOW.addonsLoaded.Blizzard_Professions = true
  WOW.fire("ADDON_LOADED", "Blizzard_Professions")
  return f
end
def("ProfessionsFrame_LoadUI", function() WOW.ensureProfessionsLoaded() end)
def("ToggleProfessionsBook", function() local f = WOW.ensureProfessionsLoaded() if f:IsShown() then f:Hide() else WOW.openOverview() end end)

------------------------------------------------------------------------
-- Global frames
------------------------------------------------------------------------
local function blizzFrame(typ, name, parent, tmpl)
  local f = WOW.CreateFrame(typ, name, parent or G.UIParent, tmpl)
  f.__s.blizz = true
  return f
end
local tip = blizzFrame("GameTooltip", "GameTooltip", G.UIParent, "GameTooltipTemplate")
tip:Hide(); tip:SetFrameStrata("TOOLTIP"); tip:SetSize(200, 40); tip:SetPoint("BOTTOMRIGHT", -100, 100)
local tip2 = blizzFrame("GameTooltip", "ItemRefTooltip", G.UIParent, "GameTooltipTemplate")
tip2:Hide()
local mm = blizzFrame("Minimap", "Minimap", G.UIParent)
mm:SetSize(140, 140); mm:SetPoint("TOPRIGHT", -17, -22)
local mc = blizzFrame("Frame", "MinimapCluster", G.UIParent)
mc:SetSize(192, 192); mc:SetPoint("TOPRIGHT")
local acf = blizzFrame("Frame", "AddonCompartmentFrame", G.UIParent)
acf.registeredAddons = {}
acf.RegisterAddon = function(self, info) table.insert(self.registeredAddons, info) end
acf:Hide()
local sp = blizzFrame("Frame", "SettingsPanel", G.UIParent); sp:Hide()
local wm = blizzFrame("Frame", "WorldMapFrame", G.UIParent); wm:Hide()
wm.ScrollContainer = blizzFrame("ScrollFrame", nil, wm)
wm.GetMapID = function() return WOW.char.map end
wm.AddDataProvider = function() end
wm.RemoveDataProvider = function() end
local mf = blizzFrame("Frame", "MailFrame", G.UIParent); mf:Hide()
local smf = blizzFrame("Frame", "SendMailFrame", mf); smf:Hide()
blizzFrame("EditBox", "SendMailNameEditBox", smf)
blizzFrame("EditBox", "SendMailSubjectEditBox", smf)
blizzFrame("Button", "MailFrameTab2", mf)
blizzFrame("Frame", "PlayerFrame", G.UIParent)
def("BINDING_HEADER_OTHER", "Other")

------------------------------------------------------------------------
-- The global table: what is read and not there gets recorded
------------------------------------------------------------------------
-- Not present in this client or not loaded (another addon, a Blizzard addon not open): nil, silently
WOW.ABSENT = {}
for n in ([[
issecretvalue LibStub GatherMate2 TomTom Questie ElvUI TSM_API TradeSkillMaster Auctionator AuctionHouseFrame AuctionFrame
InterfaceOptions_AddCategory InterfaceOptionsFrame InterfaceOptionsFrame_OpenToCategory TradeSkillFrame CraftFrame ProfessionsBookFrame
ProfessionsFrame MerchantFrame ClassTrainerFrame BankFrame GossipFrame QuestFrame LootFrame WeakAuras Details Bagnon AdiBags ArkInventory
CraftSim CraftScan ProfessionShoppingList Baganator Syndicator Postal TSM GameTooltipTextLeft1 GameTooltipTextRight1 ItemRefTooltipTextLeft1
DLAPI BugGrabber BugSack ChatThrottleLib AceAddon RefreshAll TomTomDB GatherMateDB NodewalkerDB NodewalkerCharDB SLASH_NODEWALKER3
ToggleProfessionsFrame C_TradeSkillUI_Classic GetTradeSkillLine GetNumTradeSkills GetTradeSkillInfo GetTradeSkillReagentItemLink
GetTradeSkillNumReagents IsTradeSkillLinked GetFactionInfo C_CraftingOrders C_ProfSpecs C_PetJournal C_MountJournal
]]):gmatch("%S+") do WOW.ABSENT[n] = true end
WOW.unknownGlobals = {}
setmetatable(G, {
  __index = function(t, k)
    if rawtype(k) ~= "string" then return nil end
    if WOW.ABSENT[k] then return nil end
    record("global", k, 3)
    if WOW.strict then error("[mock] unknown global " .. k, 2) end
    return nil
  end,
})
