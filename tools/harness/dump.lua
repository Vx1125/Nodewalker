------------------------------------------------------------------------
-- dump.lua: the visible UI as data, for render.py (a labelled wireframe).
--   local json = WOW.dumpJSON(root, findings)  -- root: default UIParent
-- Every visible region: resolved rect (pixels, origin top left), strata,
-- level and draw layer (z-order), kind, text laid out by the mock's metric
-- (glyph x positions and |c colours), texture atlas/file/colour, button
-- state, effective alpha, and the layout-check kinds it was flagged with.
------------------------------------------------------------------------
local WOW = WOW
local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }

local function enc(v)
  local t = type(v)
  if t == "nil" then return "null" end
  if t == "boolean" then return v and "true" or "false" end
  if t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "null" end
    return string.format("%.3f", v):gsub("%.?0+$", "")
  end
  if t == "string" then
    return '"' .. v:gsub('[%c"\\]', function(c)
      if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" elseif c == "\n" then return "\\n" end
      return string.format("\\u%04x", c:byte())
    end) .. '"'
  end
  if t == "table" then
    if #v > 0 or next(v) == nil then
      local out = {}
      for i = 1, #v do out[i] = enc(v[i]) end
      return "[" .. table.concat(out, ",") .. "]"
    end
    local out = {}
    for k, x in pairs(v) do out[#out + 1] = enc(tostring(k)) .. ":" .. enc(x) end
    return "{" .. table.concat(out, ",") .. "}"
  end
  return "null"
end
WOW.json = enc

local function frameOf(o) local s = o.__s if s.region then return s.parent end return o end

-- What a frame is, for the renderer: row (a list row; selected when its selection art shows),
-- header (a collapsible list header), tab (the window's bottom tabs), dropdown, check, icon (an
-- item or output button), button (a push button with text), or nil.
local function roleOf(o, tabs)
  local s = o.__s
  if s.region then return nil end
  if tabs[o] then return "tab" end
  if s.type == "CheckButton" then return "check" end
  if s.type == "DropdownButton" or rawget(o, "menuGenerator") or rawget(o, "nwMenu") then return "dropdown" end
  if not o:IsObjectType("Button") then return nil end
  if rawget(o, "label") and rawget(o, "range") then return "row" end
  if rawget(o, "foldKey") ~= nil or rawget(o, "CollapseButton") then return "header" end
  local t = s.template or ""
  if t:find("Tab") then return "tab" end
  if s.type == "ItemButton" or t:find("ItemButton") or t:find("OutputButton") or rawget(o, "tex") or rawget(o, "Icon") then return "icon" end
  local fs = s.fontString
  if fs and fs.__s.text and fs.__s.text ~= "" then return "button" end
  return nil
end
local function selectedRow(o)
  for _, r in ipairs(o.__s.regions) do
    if r.__s.shown and (r.__s.layer == "OVERLAY" or r.__s.layer == "BACKGROUND") and ((r.__s.atlas or ""):find("Active") or (r.__s.sublevel == 3 and r.__s.color)) then return true end
  end
  return false
end

function WOW.dumpScene(root, findings)
  root = root or WOW.UIParent
  local flagged = {}
  for _, f in ipairs(findings or {}) do
    local l = flagged[f.id] or {}
    flagged[f.id] = l
    l[#l + 1] = f.kind
  end
  local scale = WOW.uiScale
  local H = WOW.UIParent:GetHeight()
  local out = {}
  local function px(l, b, w, h) return { l * scale, (H - b - h) * scale, w * scale, h * scale } end
  local seen = {}
  local tabs = {}
  if rawget(_G, "SC") and SC.tabs then for _, t in ipairs(SC.tabs()) do tabs[t.button] = true end end
  local function emit(o, clip)
    local s = o.__s
    if s.dead then return end
    local l, b, w, h = WOW.rectOf(o)
    if not l then return end
    local f = frameOf(o)
    local fs = f and f.__s or s
    local e = { id = s.id, parent = s.parent and s.parent.__s.id or nil, type = s.type, rect = px(l, b, w, h),
      strata = WOW.STRATA[fs.strata] or 3, level = fs.level or 0, layer = s.region and (LAYER[s.layer or "ARTWORK"] or 3) or 0,
      sub = s.sublevel or 0, alpha = o:GetEffectiveAlpha(), blizz = s.blizz or nil, flags = flagged[s.id],
      label = s.name or (s.template and s.template) or nil, clip = clip and px(clip[1], clip[2], clip[3], clip[4]) or nil }
    if s.type == "FontString" then
      local lay = WOW.drawnText(o)
      local font = s.font and s.font.__font or { size = 12, color = { 1, 1, 1 } }
      local c = s.color or font.color or { 1, 1, 1 }
      e.kind = "text"
      e.size = (font.size or 12) * scale
      e.color = { c[1] or 1, c[2] or 1, c[3] or 1 }
      e.justifyH = s.justifyH or "CENTER"
      e.justifyV = s.justifyV or "MIDDLE"
      e.truncated = lay.truncated
      e.wrap = s.wordWrap ~= false
      local lh = (font.size or 12) + (s.spacing or 0)
      local total = lay.height
      local top
      local jv = e.justifyV:upper()
      if jv == "TOP" then top = b + h elseif jv == "BOTTOM" then top = b + total else top = b + h / 2 + total / 2 end
      local lines = {}
      for i, line in ipairs(lay.lines) do
        local jh = e.justifyH:upper()
        local x = jh == "LEFT" and l or jh == "RIGHT" and (l + w - line.w) or (l + (w - line.w) / 2)
        local y = top - (i - 1) * lh
        local gl = {}
        local gx = x
        for _, g in ipairs(line.glyphs or {}) do
          gl[#gl + 1] = { g.icon and "" or g.ch, gx * scale, g.w * scale, g.col, g.icon and (g.tex and tostring(g.tex) or true) or nil }
          gx = gx + g.w
        end
        lines[#lines + 1] = { y = (H - y) * scale, glyphs = gl }
      end
      e.lines = lines
      e.text = WOW.stripMarkup(s.text or "")
    elseif s.region then
      e.kind = "texture"
      e.atlas = s.atlas
      e.file = s.texture and tostring(s.texture) or nil
      e.color = s.color
      e.vertex = s.vertex
      e.highlight = s.layer == "HIGHLIGHT" or nil
      e.stateTexture = s.stateTexture
    else
      e.kind = o:IsObjectType("Button") and "button" or (s.type == "EditBox" and "editbox") or (s.type == "ScrollFrame" and "scroll") or "frame"
      e.enabled = o.IsEnabled and o:IsEnabled() or nil
      if e.enabled == nil and o.IsEnabled then e.enabled = false end
      e.role = roleOf(o, tabs)
      if e.role == "row" then e.selected = selectedRow(o) or nil end
      if e.role == "check" then e.checked = o.GetChecked and o:GetChecked() and true or nil end
      if e.role == "tab" then e.selected = (o.GetID and rawget(o:GetParent() or {}, "selectedTab") == o:GetID()) or nil end
      if s.type == "EditBox" then e.text = s.text end
      e.backdrop = s.backdrop and { bg = s.bdColor, border = s.bdBorder } or nil
      e.clips = (s.type == "ScrollFrame" or s.clips) or nil
    end
    out[#out + 1] = e
  end
  local function walk(f, clip)
    if seen[f] or not f:IsVisible() then return end
    seen[f] = true
    emit(f, clip)
    -- (state textures: only the checked one, and only while checked)
    local checked = f.GetChecked and f:GetChecked()
    for _, r in ipairs(f.__s.regions) do
      local st = r.__s.stateTexture
      if r.__s.shown and (not st or (st == "texChecked" and checked)) then emit(r, clip) end
    end
    local s = f.__s
    if s.type == "ScrollFrame" or s.clips then
      local l, b, w, h = WOW.rectOf(f)
      if l then
        if clip then
          local l2, b2 = math.max(l, clip[1]), math.max(b, clip[2])
          local r2, t2 = math.min(l + w, clip[1] + clip[3]), math.min(b + h, clip[2] + clip[4])
          clip = { l2, b2, math.max(0, r2 - l2), math.max(0, t2 - b2) }
        else clip = { l, b, w, h } end
      end
    end
    for _, c in ipairs(f.__s.children) do walk(c, clip) end
  end
  walk(root)
  return out
end

function WOW.dumpJSON(root, findings)
  return enc({ scale = WOW.uiScale, width = WOW.screen.w, height = WOW.screen.h, regions = WOW.dumpScene(root, findings) })
end
return WOW
