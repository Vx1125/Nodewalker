------------------------------------------------------------------------
-- layout.lua: checks over every visible region, run after any scenario
-- step. Global LAYOUT.
--
--   local found = LAYOUT.check(root, opts)  -- root: default UIParent
--   print(LAYOUT.format(found))
--
-- Kinds of finding:
--   truncated   text cut short (wider than its string, more lines than fit)
--   overflow    text drawn past its parent frame's edge
--   overlap     sibling text over text, or button over button
--   outside     a region partly outside its window (the top frame it sits in)
--   zeroSize    a shown button, text or textured region of zero width or height
--   buttonText  a button's text wider than the button
--   unanchored  a shown region with content but no position
-- Regions inside a scroll frame's (or clipping frame's) hidden part are skipped.
-- Blizzard's own frames (the mock's ProfessionsFrame skeleton) are not checked
-- themselves; Nodewalker's regions inside them are.
-- Every number depends on the mock's text metric (+-15%): see README.
------------------------------------------------------------------------
local WOW = WOW
local L = {}
_G.LAYOUT = L
local TOL = 1.5 -- pixels of slack before anything counts

local function rect(o)
  local l, b, w, h = WOW.rectOf(o)
  if not l then return nil end
  return { l = l, b = b, r = l + w, t = b + h, w = w, h = h }
end
L.rect = rect

local function inter(a, b)
  local w = math.min(a.r, b.r) - math.max(a.l, b.l)
  local h = math.min(a.t, b.t) - math.max(a.b, b.b)
  if w <= 0 or h <= 0 then return nil end
  return { l = math.max(a.l, b.l), b = math.max(a.b, b.b), r = math.min(a.r, b.r), t = math.min(a.t, b.t), w = w, h = h }
end
L.inter = inter

-- where a font string's glyphs actually are: its text's size, placed in its rect by justification
local function textBox(o)
  local r = rect(o)
  if not r then return nil end
  local s = o.__s
  local lay = WOW.drawnText(o)
  local w = math.min(lay.width, r.w)
  local h = math.min(lay.height, r.h > 0 and r.h or lay.height)
  local jh = (s.justifyH or "CENTER"):upper()
  local jv = (s.justifyV or "MIDDLE"):upper()
  local l = jh == "LEFT" and r.l or jh == "RIGHT" and (r.r - w) or (r.l + (r.w - w) / 2)
  local t = jv == "TOP" and r.t or jv == "BOTTOM" and (r.b + h) or (r.t - (r.h - h) / 2)
  return { l = l, r = l + w, t = t, b = t - h, w = w, h = h }
end
L.textBox = textBox

-- a readable name for a region: its global name, else the key its parent keeps it under, else Type#n
local function keyIn(parent, o)
  if not parent then return nil end
  for k, v in pairs(parent) do
    if v == o and type(k) == "string" and k ~= "__s" then return k end
  end
end
local function label(o)
  local s = o.__s
  if s.name then return s.name end
  local k = keyIn(s.parent, o)
  local t = s.type .. (s.template and ("(" .. s.template .. ")") or "")
  local txt
  if o.IsObjectType and o:IsObjectType("Button") then
    local fs = s.fontString
    txt = fs and fs.__s.text and fs.__s.text ~= "" and WOW.stripMarkup(fs.__s.text) or nil
  end
  local base = k and (k .. ":" .. t) or (t .. "#" .. s.id)
  if txt then base = base .. ("[%q]"):format(txt:sub(1, 30)) end
  return base
end
function L.path(o)
  local parts = {}
  local cur = o
  while cur and not cur.__s.isRoot do
    table.insert(parts, 1, label(cur))
    cur = cur.__s.parent
  end
  return table.concat(parts, " > ")
end

-- the visible part of the screen a region can draw in (scroll frames and clipping frames cut it)
local clipGen, clipMemo = -1, {}
local clipOf0
local function clipOf(o)
  local g = WOW.gen()
  if g ~= clipGen then clipGen, clipMemo = g, {} end
  local p = o.__s.parent
  if not p then return nil end
  local c = clipMemo[p]
  if c == nil then c = clipOf0(o) or false; clipMemo[p] = c end
  return c or nil
end
clipOf0 = function(o)
  local c
  local p = o.__s.parent
  while p and not p.__s.isRoot do
    local ps = p.__s
    if ps.type == "ScrollFrame" or ps.clips then
      local r = rect(p)
      if r then c = c and inter(c, r) or r end
      if not c then return { l = 0, r = 0, t = 0, b = 0, w = 0, h = 0 } end
    end
    p = ps.parent
  end
  return c
end
-- the top frame a region sits in (the one parented to UIParent)
local function windowOf(o)
  local cur = o
  while cur.__s.parent and not cur.__s.parent.__s.isRoot do cur = cur.__s.parent end
  return cur
end
local function blizzOwned(o) return o.__s.blizz end

-- a frame hung outside its window on purpose (tabs under it, a side panel): its center is outside
local function attachment(o, win, wr)
  local cur = o
  while cur and cur ~= win do
    if not cur.__s.region then
      local r = rect(cur)
      if r then
        local cx, cy = r.l + r.w / 2, r.b + r.h / 2
        if cx < wr.l or cx > wr.r or cy < wr.b or cy > wr.t then return true end
      end
    end
    cur = cur.__s.parent
  end
  return false
end

local function hasContent(o)
  local s = o.__s
  if s.layer == "HIGHLIGHT" then return false end -- (drawn only under the mouse)
  if s.type == "FontString" then return s.text and s.text ~= "" end
  if s.type == "Texture" or s.type == "Line" or s.type == "MaskTexture" then return (s.texture or s.atlas or s.color) and (s.alpha or 1) > 0 end
  return false
end

-- opts: { kinds = { truncated = true, ... } (default all), includeBlizzard = false }
function L.check(root, opts)
  opts = opts or {}
  root = root or WOW.UIParent
  local found = {}
  local function add(kind, o, detail, text)
    if opts.kinds and not opts.kinds[kind] then return end
    found[#found + 1] = { kind = kind, path = L.path(o), detail = detail, text = text and WOW.stripMarkup(text) or nil, obj = o, id = o.__s.id }
  end
  local visible = {}
  local seen = {}
  local function walk(f)
    if seen[f] or not f:IsVisible() then return end
    seen[f] = true
    visible[#visible + 1] = f
    for _, r in ipairs(f.__s.regions) do if r.__s.shown then visible[#visible + 1] = r end end
    for _, c in ipairs(f.__s.children) do walk(c) end
  end
  walk(root)

  local siblings = {} -- [parent] = { text = {}, buttons = {} }
  for _, o in ipairs(visible) do
    local s = o.__s
    local skip = blizzOwned(o) and not opts.includeBlizzard
    local r = rect(o)
    local clip = clipOf(o)
    local clipped = false
    if r and clip then
      local vis = inter(r, clip)
      if not vis then clipped = true end
    end
    if not skip and not clipped and (o.__s.alpha or 1) > 0 then
      if s.type == "FontString" and s.text and s.text ~= "" then
        local lay, availW = WOW.drawnText(o)
        if lay.truncated then
          add("truncated", o, ("text %.0f wide in %.0f%s"):format(lay.natural, availW or (r and r.w or 0),
            #lay.lines > 1 and (", %d lines shown"):format(#lay.lines) or ""), s.text)
        end
        local tb = textBox(o)
        local pr = s.parent and rect(s.parent)
        -- (only text that starts inside its parent: a checkbox's label sits beside the box on purpose)
        if tb and pr and pr.w > 0 and pr.h > 0 and not s.parent.__s.isRoot and r and r.l >= pr.l - TOL and r.l < pr.r then
          local over = math.max(pr.l - tb.l, tb.r - pr.r)
          if over > TOL then add("overflow", o, ("text runs %.0f past its parent"):format(over), s.text) end
        elseif tb and pr and r and (r.l >= pr.r - TOL or r.r <= pr.l + TOL) and s.parent.__s.type == "CheckButton" then
          -- a check box's label beside the box: it must stay inside the panel the box is in
          local gp = s.parent.__s.parent
          local gr = gp and not gp.__s.isRoot and rect(gp)
          if gr and gr.w > 0 then
            local over = math.max(gr.l - tb.l, tb.r - gr.r)
            if over > TOL then add("overflow", o, ("label runs %.0f past the check box's panel"):format(over), s.text) end
          end
        end
        if r and (r.w <= 0 or r.h <= 0) then add("zeroSize", o, ("text in a %.0f x %.0f string"):format(r.w, r.h), s.text) end
        if not r and not s.fromTemplate then add("unanchored", o, "text with no position", s.text) end
        -- (a check box's label beside the box counts as text of the box's panel: it must not run
        -- over the panel's other text)
        local owner = s.parent
        if r and pr and owner.__s.type == "CheckButton" and (r.l >= pr.r - TOL or r.r <= pr.l + TOL) and owner.__s.parent then owner = owner.__s.parent end
        local sib = siblings[owner] or { text = {}, buttons = {} }
        siblings[owner] = sib
        if tb then sib.text[#sib.text + 1] = { o = o, box = clip and inter(tb, clip) or tb } end
      elseif s.type == "Button" or s.type == "CheckButton" or s.type == "DropdownButton" or s.type == "ItemButton" or s.type == "EventButton" then
        if r then
          if (r.w <= 0 or r.h <= 0) and not s.fromTemplate then add("zeroSize", o, ("button %.0f x %.0f"):format(r.w, r.h)) end
          local fs = s.fontString or rawget(o, "Text")
          -- (a check box's label sits beside the box, not on it (CheckboxWithLabelTemplate: LEFT of
          -- the label at the box's RIGHT +3): it is checked against the box's parent below instead)
          local fr = fs and WOW.isWidget(fs) and rect(fs)
          if fr and (fr.l >= r.r - TOL or fr.r <= r.l + TOL) then fs = nil end
          if fs and WOW.isWidget(fs) and fs.__s.text and fs.__s.text ~= "" and fs:IsVisible() then
            local nat = WOW.textLayout(fs, nil).natural
            local room = r.w - 4
            if nat > room + TOL and r.w > 0 then add("buttonText", o, ("text %.0f wide on a %.0f button"):format(nat, r.w), fs.__s.text) end
          end
          local sib = siblings[s.parent] or { text = {}, buttons = {} }
          siblings[s.parent] = sib
          sib.buttons[#sib.buttons + 1] = { o = o, box = clip and inter(r, clip) or r }
        elseif not s.fromTemplate then
          add("unanchored", o, "button with no position")
        end
      elseif hasContent(o) and r and (r.w <= 0 or r.h <= 0) and s.type ~= "Line" and not s.fromTemplate then
        add("zeroSize", o, ("texture %.0f x %.0f"):format(r.w, r.h))
      end
      -- partly outside its window
      -- (template art may hang outside on purpose: a frame's border and portrait; its text may not)
      if r and r.w > 0 and r.h > 0 and (hasContent(o) or o:IsObjectType("Button")) and not ((s.fromTemplate or (s.region and s.parent and s.parent.__s.fromTemplate)) and s.type ~= "FontString") then
        local win = windowOf(o)
        local wr = win ~= o and rect(win)
        if wr and wr.w > 0 and not attachment(o, win, wr) then
          local rr = clip and inter(r, clip) or r
          local iw = rr and inter(rr, wr)
          r = rr or r
          if iw and (iw.w < r.w - TOL or iw.h < r.h - TOL) then
            local out = math.max(wr.l - r.l, r.r - wr.r, wr.b - r.b, r.t - wr.t)
            if out > TOL then add("outside", o, ("%.0f outside %s"):format(out, label(win)), s.type == "FontString" and s.text or nil) end
          end
        end
      end
    end
  end
  -- overlapping siblings
  for parent, sib in pairs(siblings) do
    for _, kind in ipairs({ "text", "buttons" }) do
      local list = sib[kind]
      for i = 1, #list do
        for j = i + 1, #list do
          local a, b = list[i], list[j]
          if a.box and b.box then
            local x = inter(a.box, b.box)
            if x and x.w > TOL and x.h > TOL then
              local what = kind == "text" and (("%q over %q"):format(WOW.stripMarkup(a.o.__s.text):sub(1, 40), WOW.stripMarkup(b.o.__s.text):sub(1, 40)))
                or (("%s over %s"):format(label(a.o), label(b.o)))
              add("overlap", a.o, ("%s (%.0f x %.0f) with %s"):format(what, x.w, x.h, L.path(b.o)), kind == "text" and a.o.__s.text or nil)
            end
          end
        end
      end
    end
  end
  table.sort(found, function(a, b) if a.kind ~= b.kind then return a.kind < b.kind end return a.id < b.id end)
  return found
end

function L.format(found, max)
  local out = {}
  for i, f in ipairs(found) do
    if max and i > max then out[#out + 1] = ("  ... %d more"):format(#found - max) break end
    out[#out + 1] = ("  %-10s %s: %s%s"):format(f.kind, f.path, f.detail or "", f.text and ("  text: %q"):format(f.text:sub(1, 80)) or "")
  end
  return table.concat(out, "\n")
end

-- one line per distinct finding (the same row cut in every view counts once)
function L.key(f) return f.kind .. "|" .. (f.path:gsub("#%d+", "#")) .. "|" .. (f.text or "") end

return L
