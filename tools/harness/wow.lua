------------------------------------------------------------------------
-- wow.lua: a World of Warcraft client mock for Lua 5.1 (headless).
--
-- WOW (global) is the control table: the clock, events, the character,
-- the recorder of everything the mock does not model, and the switches.
-- This file holds the core: recorder, widgets, geometry, fonts, templates,
-- clock and events. wow_api.lua adds the game APIs; wow_blizz.lua the
-- SharedXMLBase shims, the Blizzard Lua the mock loads, and hand mixins.
--
-- Unknown globals and methods are RECORDED with their call site:
--   * a name the real client has but the mock does not model -> a recording
--     no-op (lenient) or an error (WOW.strict)
--   * any other unknown global -> nil (recorded; an error when strict)
--   * an unknown capitalised key read on a widget -> nil (recorded as a key)
------------------------------------------------------------------------
local HDIR = HARNESS_DIR or "tools/harness"
local rawpcall, rawxpcall, rawtype, rawerror = pcall, xpcall, type, error
local unpack, select, tostring, tonumber, pairs, ipairs, next = unpack, select, tostring, tonumber, pairs, ipairs, next
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs

local WOW = rawget(_G, "WOW") or {}
_G.WOW = WOW
WOW.strict = WOW.strict or false
WOW.templatesOff = WOW.templatesOff or false
WOW.unmocked = {}      -- [kind .. " " .. name] = { kind, name, n, sites = { [site] = n } }
WOW.errors = {}        -- Lua errors: { msg, trace, ctx, origin = "addon" | "blizzard" | "mock" | "harness" }
WOW.swallowed = {}     -- errors the addon caught with pcall: { msg, site, mock = bool }
WOW.chat = {}          -- DEFAULT_CHAT_FRAME / UIErrorsFrame lines
WOW.ctx = "load"       -- what is running (for error reports)
WOW.blizzardFiles = {} -- Blizzard Lua the mock loaded (path -> ok)
WOW.pack = function(...) return { n = select("#", ...), ... } end

------------------------------------------------------------------------
-- Recorder
------------------------------------------------------------------------
function WOW.shortPath(src)
  src = tostring(src)
  src = src:gsub("^.*/BlizzardInterfaceCode/Interface/AddOns/", "Blizzard:")
  src = src:gsub("^.*/tools/harness/", "harness/")
  if WOW.addonRoot then src = src:gsub("^" .. WOW.addonRoot:gsub("%p", "%%%0") .. "/", "") end
  return src
end
local function site(level)
  -- the first frame outside the mock files
  for l = level or 3, 20 do
    local info = debug.getinfo(l, "Sl")
    if not info then break end
    local src = info.source or "?"
    src = src:sub(1, 1) == "@" and src:sub(2) or src
    if not src:find("tools/harness/wow", 1, true) and info.what ~= "C" and info.what ~= "tail" and (info.currentline or -1) >= 0 then
      return WOW.shortPath(src) .. ":" .. tostring(info.currentline)
    end
  end
  return "?"
end
WOW.site = site

local QUIET_WHILE_BUILDING = { mixin = true, template = true, anchorKey = true, anchorName = true, anchorFailed = true, scriptMethod = true, atlasUnverified = true, key = true }
local function record(kind, name, lvl)
  if WOW.building == "blizzard" and QUIET_WHILE_BUILDING[kind] then return end
  local s0 = (kind == "key" or kind == "atlasUnverified") and site(lvl or 4)
  if s0 and s0:find("^Blizzard:") then return end -- (Blizzard code reading its own optional fields)
  local key = kind .. " " .. name
  local e = WOW.unmocked[key]
  if not e then e = { kind = kind, name = name, n = 0, sites = {} }; WOW.unmocked[key] = e end
  e.n = e.n + 1
  local s = site(lvl or 4)
  e.sites[s] = (e.sites[s] or 0) + 1
end
WOW.record = record

local MOCK_TAG = "[mock] "
local function mockError(msg, lvl) rawerror(MOCK_TAG .. msg, lvl or 3) end
WOW.mockError = mockError

-- run a handler the way the client runs a script: errors are reported, the caller goes on
local function classify(trace)
  local t = tostring(trace)
  if t:find(MOCK_TAG, 1, true) then return "mock" end
  local first = t:match("^[^\n]*") or ""
  if first:find("[xml ", 1, true) or first:find("BlizzardInterfaceCode", 1, true) or first:find("Blizzard_", 1, true) or first:find("Blizzard:", 1, true) then return "blizzard" end
  if first:find("tools/harness", 1, true) then return "harness" end
  return "addon"
end
local lastOrigin
local function onError(err)
  -- where it broke: the first Lua frame (the function that raised it)
  lastOrigin = nil
  for l = 2, 6 do
    local info = debug.getinfo(l, "S")
    if not info then break end
    if info.what ~= "C" then
      local src = info.source or ""
      if src:find("BlizzardInterfaceCode", 1, true) or src:find("^=%[xml ") then lastOrigin = "blizzard"
      elseif src:find("tools/harness/", 1, true) then lastOrigin = "harness" end
      break
    end
  end
  return debug.traceback(tostring(err), 2)
end
function WOW.safecall(ctx, fn, ...)
  local args = WOW.pack(...)
  local res = WOW.pack(rawxpcall(function() return fn(unpack(args, 1, args.n)) end, onError))
  if not res[1] then
    local trace = res[2]
    local origin = classify(trace)
    if origin == "addon" and lastOrigin then origin = lastOrigin end
    WOW.errors[#WOW.errors + 1] = { msg = (tostring(trace):match("^[^\n]*")), trace = trace, ctx = ctx or WOW.ctx, origin = origin }
    return false, trace
  end
  return true, unpack(res, 2, res.n)
end

-- the addon's own pcall: failures it swallows are worth seeing
local function wrappedPcall(fn, ...)
  local res = WOW.pack(rawpcall(fn, ...))
  if not res[1] then
    local m = tostring(res[2])
    WOW.swallowed[#WOW.swallowed + 1] = { msg = m, site = site(3), mock = m:find(MOCK_TAG, 1, true) ~= nil, ctx = WOW.ctx }
  end
  return unpack(res, 1, res.n)
end
WOW.rawpcall = rawpcall
_G.pcall = wrappedPcall

------------------------------------------------------------------------
-- Clock and timers
------------------------------------------------------------------------
WOW.now = 1000          -- GetTime()
WOW.epoch = 1765700000  -- time() at GetTime() == WOW.now (2025-12-14)
WOW.timers = {}
local timerSeq = 0
local function addTimer(delay, fn, ticker)
  timerSeq = timerSeq + 1
  local t = { at = WOW.now + max(0, delay or 0), fn = fn, seq = timerSeq, ticker = ticker }
  WOW.timers[#WOW.timers + 1] = t
  return t
end
WOW.addTimer = addTimer

-- run every timer due at the current time (repeatedly: a timer may add a 0-delay one)
function WOW.runTimers()
  for _ = 1, 200 do
    local due
    for _, t in ipairs(WOW.timers) do
      if not t.cancelled and t.at <= WOW.now + 1e-9 and (not due or t.at < due.at or (t.at == due.at and t.seq < due.seq)) then due = t end
    end
    if not due then return end
    for i, t in ipairs(WOW.timers) do if t == due then table.remove(WOW.timers, i) break end end
    local tk = due.ticker
    if tk then
      if not tk.cancelled then
        tk.count = tk.count + 1
        WOW.safecall("timer", due.fn, tk.handle)
        if not tk.cancelled and (not tk.iterations or tk.count < tk.iterations) then
          local nt = addTimer(tk.interval, due.fn, tk); nt.at = due.at + tk.interval
        end
      end
    else
      WOW.safecall("timer", due.fn, due.handle)
    end
  end
  WOW.errors[#WOW.errors + 1] = { msg = "[mock] timers still due after 200 rounds (a timer loop?)", trace = "", ctx = WOW.ctx, origin = "mock" }
end

local onUpdateFrames = {} -- set of frames with an OnUpdate script
WOW.onUpdateFrames = onUpdateFrames
-- Advance the clock by dt seconds in steps (default 0.1 s): timers fire at
-- their time, then OnUpdate runs on every visible frame that has one.
function WOW.advance(dt, step)
  dt = dt or 0
  step = step or 0.1
  local target = WOW.now + dt
  WOW.runTimers()
  while WOW.now < target - 1e-9 do
    local s = min(step, target - WOW.now)
    -- timers due inside this step fire at their own time
    local nextT
    for _, t in ipairs(WOW.timers) do if not t.cancelled and (not nextT or t.at < nextT) then nextT = t.at end end
    if nextT and nextT < WOW.now + s and nextT > WOW.now then s = nextT - WOW.now end
    WOW.now = WOW.now + s
    WOW.runTimers()
    local list = {}
    for f in pairs(onUpdateFrames) do list[#list + 1] = f end
    table.sort(list, function(a, b) return a.__s.id < b.__s.id end)
    for _, f in ipairs(list) do
      local fn = f.__s.scripts.OnUpdate
      if fn and f:IsVisible() then WOW.safecall("OnUpdate", fn, f, s) end
    end
    if WOW.layoutPass then WOW.layoutPass() end
  end
  WOW.runTimers()
end
-- zero-delay timers (C_Timer.After(0, ...)) and anything already due
function WOW.flush() WOW.runTimers() end

------------------------------------------------------------------------
-- Objects
------------------------------------------------------------------------
local GEN = 0 -- bumped on every change that can move or resize anything
local function bump() GEN = GEN + 1 end
WOW.bump = bump
function WOW.gen() return GEN end
local objSeq = 0
WOW.all = {}      -- every widget and region, in creation order
WOW.byName = {}

local METHODS = {}   -- [widget type] = method table (with __parent chain)
local CLASS_PARENT = {}
local REAL = {}      -- [widget type] = { [method] = true }: in the real client, not modelled here
local function class(name, parent)
  METHODS[name] = METHODS[name] or {}
  CLASS_PARENT[name] = parent
  return METHODS[name]
end
WOW.METHODS = METHODS

local function findMethod(typ, k)
  local t = typ
  while t do
    local m = METHODS[t][k]
    if m ~= nil then return m end
    t = CLASS_PARENT[t]
  end
end
local function isReal(typ, k)
  local t = typ
  while t do
    if REAL[t] and REAL[t][k] then return true end
    t = CLASS_PARENT[t]
  end
end

local stubCache = {}
local MT = {}
local function makeMT(typ)
  if MT[typ] then return MT[typ] end
  local mt = {}
  local cache = {}
  mt.__index = function(self, k)
    local m = cache[k]
    if m ~= nil then return m end
    m = findMethod(typ, k)
    if m ~= nil then cache[k] = m return m end
    if rawtype(k) ~= "string" then return nil end
    if isReal(typ, k) then
      local key = typ .. ":" .. k
      local stub = stubCache[key]
      if not stub then
        stub = function()
          record("method", key, 3)
          if WOW.strict then mockError("unmodelled method " .. key, 2) end
        end
        stubCache[key] = stub
      end
      return stub
    end
    local c = k:byte(1)
    if c and c >= 65 and c <= 90 then record("key", typ .. "." .. k, 3) end
    return nil
  end
  mt.__tostring = function(self) return typ .. "<" .. tostring(self.__s.name or self.__s.id) .. ">" end
  MT[typ] = mt
  return mt
end
WOW.makeMT = makeMT

local function newObject(typ, name, parent, isRegion)
  objSeq = objSeq + 1
  local s = {
    id = objSeq, type = typ, name = name, parent = parent, shown = true, region = isRegion,
    points = {}, pointOrder = {}, alpha = 1, scale = 1, children = {}, regions = {},
    scripts = {}, events = {}, level = 0, strata = "MEDIUM", width = 0, height = 0,
    blizz = WOW.building == "blizzard" or nil, site = WOW.trackSites and site(4) or nil,
  }
  local o = setmetatable({ __s = s }, makeMT(typ))
  WOW.all[#WOW.all + 1] = o
  if name then
    WOW.byName[name] = o
    rawset(_G, name, o)
  end
  return o
end
WOW.newObject = newObject

local function S(o)
  local s = rawtype(o) == "table" and rawget(o, "__s")
  if not s then rawerror("[mock] not a widget: " .. tostring(o), 3) end
  return s
end
WOW.S = S
local function isWidget(o) return rawtype(o) == "table" and rawget(o, "__s") ~= nil end
WOW.isWidget = isWidget

------------------------------------------------------------------------
-- Visibility and scripts
------------------------------------------------------------------------
local isVisible0
local function isVisible(o)
  local s = o.__s
  if s.visGen == GEN then return s.visV end
  local v = isVisible0(o)
  s.visGen, s.visV = GEN, v
  return v
end
isVisible0 = function(o)
  local s = o.__s
  while s do
    if not s.shown then return false end
    if s.isRoot then return true end
    local p = s.parent
    if not p then return true end
    s = p.__s
  end
  return true
end
WOW.isVisible = isVisible

-- the scripts a widget type accepts (as far as the mock knows: see README)
local SCRIPTS = {
  Frame = { OnLoad = 1, OnShow = 1, OnHide = 1, OnEvent = 1, OnUpdate = 1, OnSizeChanged = 1, OnEnter = 1, OnLeave = 1,
    OnMouseDown = 1, OnMouseUp = 1, OnMouseWheel = 1, OnDragStart = 1, OnDragStop = 1, OnReceiveDrag = 1, OnKeyDown = 1,
    OnKeyUp = 1, OnChar = 1, OnAttributeChanged = 1, OnEnable = 1, OnDisable = 1, OnGamePadButtonDown = 1,
    OnGamePadButtonUp = 1, OnGamePadStick = 1, OnHyperlinkEnter = 1, OnHyperlinkLeave = 1, OnHyperlinkClick = 1 },
  Button = { OnClick = 1, PreClick = 1, PostClick = 1, OnDoubleClick = 1 },
  EditBox = { OnTextChanged = 1, OnEnterPressed = 1, OnEscapePressed = 1, OnEditFocusGained = 1, OnEditFocusLost = 1,
    OnTabPressed = 1, OnSpacePressed = 1, OnCursorChanged = 1, OnTextSet = 1, OnArrowPressed = 1, OnInputLanguageChanged = 1,
    OnCharComposition = 1 },
  ScrollFrame = { OnScrollRangeChanged = 1, OnVerticalScroll = 1, OnHorizontalScroll = 1 },
  Slider = { OnValueChanged = 1, OnMinMaxChanged = 1 },
  StatusBar = { OnValueChanged = 1, OnMinMaxChanged = 1 },
  Cooldown = { OnCooldownDone = 1 },
  GameTooltip = { OnTooltipSetItem = 1, OnTooltipSetSpell = 1, OnTooltipSetUnit = 1, OnTooltipCleared = 1, OnTooltipAddMoney = 1, OnTooltipSetDefaultAnchor = 1 },
  AnimationGroup = { OnPlay = 1, OnFinished = 1, OnStop = 1, OnLoop = 1, OnPause = 1, OnUpdate = 1, OnLoad = 1 },
  Animation = { OnPlay = 1, OnFinished = 1, OnStop = 1, OnLoop = 1, OnPause = 1, OnUpdate = 1, OnLoad = 1 },
}
local function scriptOK(typ, name)
  local t = typ
  while t do
    if SCRIPTS[t] and SCRIPTS[t][name] then return true end
    t = CLASS_PARENT[t]
  end
  return false
end
WOW.scriptOK = scriptOK

local function fire(o, name, ...)
  local fn = o.__s.scripts[name]
  if fn then return WOW.safecall(name, fn, o, ...) end
end
WOW.fireScript = fire

local function propagate(o, vis)
  fire(o, vis and "OnShow" or "OnHide")
  local kids = {}
  for _, c in ipairs(o.__s.children) do kids[#kids + 1] = c end
  for _, c in ipairs(kids) do
    if c.__s.shown and c.__s.parent == o then propagate(c, vis) end
  end
end
local function setShown(o, on)
  local s = o.__s
  on = on and true or false
  if s.shown == on then return end
  local before = isVisible(o)
  s.shown = on
  bump()
  if s.region then return end
  local after = isVisible(o)
  if before ~= after then propagate(o, after) end
end
WOW.setShown = setShown

------------------------------------------------------------------------
-- Geometry
------------------------------------------------------------------------
local HF = { TOPLEFT = 0, LEFT = 0, BOTTOMLEFT = 0, TOP = 0.5, CENTER = 0.5, BOTTOM = 0.5, TOPRIGHT = 1, RIGHT = 1, BOTTOMRIGHT = 1 }
local VF = { TOPLEFT = 1, TOP = 1, TOPRIGHT = 1, LEFT = 0.5, CENTER = 0.5, RIGHT = 0.5, BOTTOMLEFT = 0, BOTTOM = 0, BOTTOMRIGHT = 0 }
WOW.HF, WOW.VF = HF, VF

local function relScale(o)
  -- scale relative to UIParent's units
  local os_ = o.__s
  if os_.scaleGen == GEN then return os_.scaleV end
  local sc, s = 1, os_
  if s.region then s = s.parent and s.parent.__s end
  while s and not s.isRoot do
    sc = sc * (s.scale or 1)
    s = s.parent and s.parent.__s
  end
  os_.scaleGen, os_.scaleV = GEN, sc
  return sc
end
WOW.relScale = relScale

local textLayout -- (fonts, below)

local rectOf
local function dependsOn(o, target, seen)
  -- does o's position depend on target? (anchor cycles)
  if o == target then return true end
  seen = seen or {}
  if seen[o] then return false end
  seen[o] = true
  local s = o.__s
  for _, p in pairs(s.points) do
    local r = p.rel
    if r and dependsOn(r, target, seen) then return true end
  end
  return false
end

local function resolveRel(o, rel)
  if rel == nil then return o.__s.parent or WOW.UIParent end
  if rawtype(rel) == "string" then
    local name = rel:gsub("%$parent", function() local p = o.__s.parent; return p and p.__s.name or "" end)
    local f = WOW.byName[name] or rawget(_G, name)
    if not isWidget(f) then mockError("SetPoint: unknown frame name " .. name, 4) end
    return f
  end
  return rel
end

-- One axis from its anchors. ASSUMPTION (see README): edges win over centres. Two edges
-- (left+right, top+bottom) fix the size; a centre (the vertical one of LEFT/RIGHT/CENTER,
-- the horizontal one of TOP/BOTTOM/CENTER) places the region only when no edge does.
-- So TOPLEFT + RIGHT sets the left, right and top, and the height stays the region's own.
local function axis(constraints, explicit, natural)
  -- constraints: { {frac, pos}, ... } -> start, size, sizeFixedByAnchors
  local lo, hi, mid
  for _, c in ipairs(constraints) do
    if c[1] == 0 then lo = c elseif c[1] == 1 then hi = c else mid = c end
  end
  if lo and hi then return lo[2], hi[2] - lo[2], true end
  local a = lo or hi or mid
  local size = explicit
  if (not size or size == 0) and natural then size = natural end
  size = size or 0
  if a then return a[2] - a[1] * size, size, false end
  return nil, size, false
end

-- left, bottom, width, height in UIParent units, or nil when not anchored
rectOf = function(o)
  local s = o.__s
  if s.isRoot then return 0, 0, s.width, s.height end
  if s.rectGen == GEN then return s.rl, s.rb, s.rw, s.rh end
  if s.resolving then return nil end
  s.resolving = true
  local sc = relScale(o)
  local hs, vs = {}, {}
  local ok = #s.pointOrder > 0
  for _, name in ipairs(s.pointOrder) do
    local p = s.points[name]
    local l, b, w, h = rectOf(p.rel)
    if not l then ok = false break end
    local tx = l + HF[p.relPoint] * w + p.x * sc
    local ty = b + VF[p.relPoint] * h + p.y * sc
    hs[#hs + 1] = { HF[name], tx }
    vs[#vs + 1] = { VF[name], ty }
  end
  -- a scroll child with no anchors sits at its scroll frame's top left, moved by the scroll
  local sf = s.scrollParent
  if sf and #s.pointOrder == 0 then
    local l, b, w, h = rectOf(sf)
    if l then
      ok = true
      hs = { { 0, l - (sf.__s.hscroll or 0) } }
      vs = { { 1, b + h + (sf.__s.vscroll or 0) } }
    end
  end
  local L, B, Wd, Ht
  if ok then
    if s.type == "FontString" and textLayout then
      -- width: two anchors, else explicit, else the text's own (unwrapped)
      local x0, w0, fixedW = axis(hs, (s.width or 0) * sc, nil)
      local boundW = fixedW and w0 / sc or ((s.width or 0) > 0 and s.width) or nil
      if not fixedW and (s.width or 0) <= 0 then
        x0, w0 = axis(hs, nil, textLayout(o, nil).width * sc)
      end
      L, Wd = x0, w0
      -- height: two anchors, else explicit, else the wrapped text's
      local y0, h0, fixedH = axis(vs, (s.height or 0) * sc, nil)
      if not fixedH and (s.height or 0) <= 0 then
        y0, h0 = axis(vs, nil, textLayout(o, boundW).height * sc)
      end
      B, Ht = y0, h0
    else
      L, Wd = axis(hs, s.width * sc, nil)
      B, Ht = axis(vs, s.height * sc, nil)
      if s.type == "Texture" and s.atlasSize and (Wd or 0) == 0 then Wd = s.atlasSize[1] * sc; L = axis(hs, Wd, nil) end
      if s.type == "Texture" and s.atlasSize and (Ht or 0) == 0 then Ht = s.atlasSize[2] * sc; B = axis(vs, Ht, nil) end
    end
  end
  s.resolving = nil
  if not ok or not L or not B then
    s.rectGen, s.rl, s.rb, s.rw, s.rh = GEN, nil, nil, nil, nil
    return nil
  end
  s.rectGen, s.rl, s.rb, s.rw, s.rh = GEN, L, B, Wd, Ht
  return L, B, Wd, Ht
end
WOW.rectOf = rectOf

local function setPoint(o, point, a, b, c, d)
  local s = o.__s
  point = rawtype(point) == "string" and point:upper() or point
  if not HF[point] then rawerror("SetPoint: invalid point " .. tostring(point), 3) end
  local rel, relPoint, x, y
  if rawtype(a) == "number" or (a == nil and b == nil and c == nil) then
    rel, relPoint, x, y = nil, point, a or 0, b or 0
  else
    rel = a
    if rawtype(b) == "string" then relPoint, x, y = b:upper(), c or 0, d or 0
    else relPoint, x, y = point, b or 0, c or 0 end
  end
  if not HF[relPoint] then rawerror("SetPoint: invalid relative point " .. tostring(relPoint), 3) end
  local target = resolveRel(o, rel)
  if target == o then rawerror("Cannot anchor to itself", 3) end
  if target and dependsOn(target, o) then rawerror("Cannot anchor to a region dependent on it", 3) end
  if not s.points[point] then s.pointOrder[#s.pointOrder + 1] = point end
  s.points[point] = { rel = target, relPoint = relPoint, x = x, y = y, site = WOW.trackSites and site(3) or nil }
  bump()
end
WOW.setPoint = setPoint

------------------------------------------------------------------------
-- Fonts and text metrics
--
-- Approximate metric: each character has a width in em (fraction of the
-- font size), by class, for Friz Quadrata (FRIZQT__, the game's default);
-- Arial Narrow (ARIALN) is 0.82 of that, Morpheus 1.05, Skurri 1.1.
-- Expected error against the real client: about +-15% per string, more on
-- short strings of unusual letters. Line height = font size (+ spacing).
------------------------------------------------------------------------
local EM = {}
local function setEm(chars, w) for i = 1, #chars do EM[chars:byte(i)] = w end end
setEm("abcdeghknopqsuvxyz", 0.52)
setEm("ftr", 0.36)
setEm("ijl", 0.26)
setEm("mw", 0.80)
setEm("ABCDEFGHJKLNOPQRSTUVXYZ", 0.66)
setEm("I", 0.30)
setEm("MW", 0.88)
setEm("0123456789", 0.56)
setEm(" ", 0.28)
setEm(".,:;!'|", 0.26)
setEm("-()[]/\\\"", 0.36)
setEm("+=<>?#$%&*@^_~{}", 0.58)
local DEFAULT_EM = 0.55
local FAMILY = { FRIZQT = 1, ARIALN = 0.82, MORPHEUS = 1.05, SKURRI = 1.1 }
WOW.FONT_METRIC_ERROR = 0.15

local function familyScale(file)
  file = tostring(file or ""):upper()
  for k, v in pairs(FAMILY) do if file:find(k, 1, true) then return v end end
  return 1
end

-- Font objects (GameFontNormal & co.): file, size, flags, colour
WOW.fonts = {}
local FONTDEF = {
  -- name = { file, size, colour }
  GameFontNormal = { "FRIZQT", 12, "gold" }, GameFontHighlight = { "FRIZQT", 12, "white" },
  GameFontDisable = { "FRIZQT", 12, "grey" }, GameFontGreen = { "FRIZQT", 12, "green" }, GameFontRed = { "FRIZQT", 12, "red" },
  GameFontBlack = { "FRIZQT", 12, "black" }, GameFontWhite = { "FRIZQT", 12, "white" },
  GameFontNormalSmall = { "FRIZQT", 10, "gold" }, GameFontHighlightSmall = { "FRIZQT", 10, "white" },
  GameFontDisableSmall = { "FRIZQT", 10, "grey" }, GameFontRedSmall = { "FRIZQT", 10, "red" }, GameFontGreenSmall = { "FRIZQT", 10, "green" },
  GameFontNormalMed1 = { "FRIZQT", 13, "gold" }, GameFontHighlightMedium = { "FRIZQT", 14, "white" }, GameFontNormalMed3 = { "FRIZQT", 15, "gold" },
  GameFontNormalLarge = { "FRIZQT", 16, "gold" }, GameFontHighlightLarge = { "FRIZQT", 16, "white" }, GameFontDisableLarge = { "FRIZQT", 16, "grey" },
  GameFontNormalLarge2 = { "FRIZQT", 18, "gold" }, GameFontHighlightLarge2 = { "FRIZQT", 18, "white" },
  GameFontNormalHuge = { "FRIZQT", 20, "gold" }, GameFontHighlightHuge = { "FRIZQT", 20, "white" },
  GameFontNormalSmall2 = { "FRIZQT", 11, "gold" }, GameFontHighlightSmall2 = { "FRIZQT", 11, "white" },
  GameFontHighlight_NoShadow = { "FRIZQT", 12, "white" }, GameFontNormal_NoShadow = { "FRIZQT", 12, "gold" },
  GameFontHighlightLeft = { "FRIZQT", 12, "white" }, GameFontHighlightCenter = { "FRIZQT", 12, "white" }, GameFontHighlightRight = { "FRIZQT", 12, "white" },
  GameFontNormalLeft = { "FRIZQT", 12, "gold" }, GameFontNormalCenter = { "FRIZQT", 12, "gold" }, GameFontNormalRight = { "FRIZQT", 12, "gold" },
  GameFontHighlightSmallLeft = { "FRIZQT", 10, "white" }, GameFontNormalSmallLeft = { "FRIZQT", 10, "gold" },
  GameFontHighlightOutline = { "FRIZQT", 12, "white" }, GameFontNormalOutline = { "FRIZQT", 12, "gold" },
  GameFontHighlightSmallOutline = { "FRIZQT", 10, "white" }, GameFontNormalShadowHuge2 = { "FRIZQT", 24, "gold" },
  Game11Font = { "FRIZQT", 11, "white" }, Game12Font = { "FRIZQT", 12, "white" }, Game13Font = { "FRIZQT", 13, "white" },
  Game15Font = { "FRIZQT", 15, "white" }, Game15Font_Shadow = { "FRIZQT", 15, "white" }, Game16Font = { "FRIZQT", 16, "white" },
  Game18Font = { "FRIZQT", 18, "white" }, Game20Font = { "FRIZQT", 20, "white" }, Game24Font = { "FRIZQT", 24, "white" },
  SystemFont_Small = { "FRIZQT", 10, "white" }, SystemFont_Med1 = { "FRIZQT", 12, "white" }, SystemFont_Med2 = { "FRIZQT", 13, "white" },
  SystemFont_Med3 = { "FRIZQT", 14, "white" }, SystemFont_Large = { "FRIZQT", 16, "white" }, SystemFont_Huge1 = { "FRIZQT", 20, "white" },
  SystemFont_Shadow_Small = { "FRIZQT", 10, "white" }, SystemFont_Shadow_Med1 = { "FRIZQT", 12, "white" },
  SystemFont_Shadow_Med2 = { "FRIZQT", 13, "white" }, SystemFont_Shadow_Med3 = { "FRIZQT", 14, "white" },
  SystemFont_Shadow_Large = { "FRIZQT", 16, "white" }, SystemFont_Shadow_Huge1 = { "FRIZQT", 20, "white" },
  NumberFontNormal = { "ARIALN", 14, "white" }, NumberFontNormalSmall = { "ARIALN", 12, "white" },
  NumberFontNormalLarge = { "ARIALN", 16, "white" }, NumberFontNormalHuge = { "ARIALN", 30, "white" },
  NumberFontNormalSmallGray = { "ARIALN", 12, "grey" }, NumberFontNormalRight = { "ARIALN", 14, "white" },
  NumberFont_Shadow_Small = { "ARIALN", 12, "white" }, NumberFont_Shadow_Med = { "ARIALN", 14, "white" },
  NumberFont_Outline_Med = { "ARIALN", 14, "white" }, NumberFont_Outline_Large = { "ARIALN", 16, "white" },
  ChatFontNormal = { "ARIALN", 14, "white" }, ChatFontSmall = { "ARIALN", 12, "white" },
  QuestFont = { "FRIZQT", 13, "black" }, QuestFontNormalSmall = { "FRIZQT", 12, "black" },
  Fancy16Font = { "MORPHEUS", 16, "white" }, Fancy18Font = { "MORPHEUS", 18, "white" }, Fancy22Font = { "MORPHEUS", 22, "white" },
  Fancy24Font = { "MORPHEUS", 24, "white" }, QuestTitleFont = { "MORPHEUS", 18, "black" },
  GameTooltipHeaderText = { "FRIZQT", 14, "white" }, GameTooltipText = { "FRIZQT", 12, "white" }, GameTooltipTextSmall = { "FRIZQT", 10, "white" },
  ObjectiveFont = { "FRIZQT", 12, "white" }, SubZoneTextFont = { "FRIZQT", 26, "gold" }, ZoneTextFont = { "FRIZQT", 32, "gold" },
  GameFontNormalTiny = { "FRIZQT", 9, "gold" }, GameFontHighlightTiny = { "FRIZQT", 9, "white" },
  GameFontNormalTiny2 = { "FRIZQT", 8, "gold" }, GameFontHighlightExtraSmall = { "FRIZQT", 9, "white" },
}
local COLOURS = { gold = { 1, 0.82, 0 }, white = { 1, 1, 1 }, grey = { 0.5, 0.5, 0.5 }, green = { 0.1, 1, 0.1 }, red = { 1, 0.1, 0.1 }, black = { 0, 0, 0 } }
WOW.FONTDEF = FONTDEF

local FontMethods = {}
local fontMT = { __index = function(self, k)
  local m = FontMethods[k]
  if m then return m end
  if rawtype(k) == "string" and k:match("^[A-Z]") then record("key", "Font." .. k, 3) end
end }
local function newFont(name, file, size, flags, colour)
  local f = setmetatable({ __font = { name = name, file = file, size = size, flags = flags or "", color = { unpack(colour or { 1, 1, 1 }) }, justifyH = "CENTER", spacing = 0 } }, fontMT)
  if name then WOW.fonts[name] = f; rawset(_G, name, f) end
  return f
end
function FontMethods:GetFont() local d = self.__font return "Fonts\\" .. d.file .. "__.TTF", d.size, d.flags end
function FontMethods:SetFont(file, size, flags) local d = self.__font d.file = tostring(file):match("([%w_]+)__?%.") or tostring(file); d.size = size or d.size; d.flags = flags or ""; bump() end
function FontMethods:GetName() return self.__font.name end
function FontMethods:SetTextColor(r, g, b, a) self.__font.color = { r, g, b, a or 1 } end
function FontMethods:GetTextColor() local c = self.__font.color return c[1], c[2], c[3], c[4] or 1 end
function FontMethods:SetJustifyH(j) self.__font.justifyH = j end
function FontMethods:GetJustifyH() return self.__font.justifyH end
function FontMethods:SetJustifyV(j) self.__font.justifyV = j end
function FontMethods:SetShadowColor() end
function FontMethods:SetShadowOffset() end
function FontMethods:GetShadowOffset() return 1, -1 end
function FontMethods:SetSpacing(v) self.__font.spacing = v or 0 end
function FontMethods:GetSpacing() return self.__font.spacing end
function FontMethods:SetFontObject(o) local src = WOW.fontOf(o); if src then for k, v in pairs(src.__font) do if k ~= "name" then self.__font[k] = v end end end end
function FontMethods:CopyFontObject(o) self:SetFontObject(o) end
function FontMethods:GetFontObject() return self end
function FontMethods:IsObjectType(t) return t == "Font" end
function FontMethods:GetObjectType() return "Font" end
function FontMethods:SetIndentedWordWrap() end
for name, d in pairs(FONTDEF) do newFont(name, d[1], d[2], "", COLOURS[d[3]]) end
WOW.newFont = newFont

function WOW.fontOf(o)
  if o == nil then return nil end
  if rawtype(o) == "string" then
    local f = WOW.fonts[o]
    if not f then
      record("font", o, 4)
      f = newFont(o, "FRIZQT", 12, "", COLOURS.white) -- (a real font object the mock doesn't list: assumed 12pt)
    end
    return f
  end
  if rawtype(o) == "table" and rawget(o, "__font") then return o end
  if isWidget(o) and o.__s.font then return o.__s.font end
  return nil
end

-- parse WoW markup into glyphs: { w = width in em-units * size }, newlines as { nl = true }
local function glyphs(text, size, fam)
  local out = {}
  local s = tostring(text or "")
  local i, n = 1, #s
  local col -- the |c colour in force ("ffrrggbb"), for the renderer
  local stack = {}
  while i <= n do
    local c = s:sub(i, i)
    if c == "|" and i < n then
      local d = s:sub(i + 1, i + 1)
      if d == "c" then stack[#stack + 1] = col; col = s:sub(i + 2, i + 9); i = i + 10
      elseif d == "r" then col = table.remove(stack); i = i + 2
      elseif d == "n" then out[#out + 1] = { nl = true }; i = i + 2
      elseif d == "|" then out[#out + 1] = { w = 0.26 * size * fam, ch = "|" }; i = i + 2
      elseif d == "T" or d == "A" then
        local close = d == "T" and "|t" or "|a"
        local j = s:find(close, i + 2, true)
        local body = s:sub(i + 2, (j or n + 1) - 1)
        local parts = {}
        for p in (body .. ":"):gmatch("([^:]*):") do parts[#parts + 1] = p end
        local h = tonumber(parts[2]) or 0
        local w = tonumber(parts[3]) or 0
        if d == "A" then h = tonumber(parts[2]) or 0; w = tonumber(parts[3]) or 0 end
        if h == 0 then h = size end
        if w == 0 then w = h end
        out[#out + 1] = { w = w, ch = "\1", icon = true, h = h, tex = parts[1] }
        i = (j or n) + 2
      elseif d == "H" then
        local j = s:find("|h", i + 2, true)
        i = (j or n) + 2
      elseif d == "h" then i = i + 2
      elseif d == "K" then
        local j = s:find("|k", i + 2, true)
        out[#out + 1] = { w = 4 * 0.55 * size * fam, ch = "?" }
        i = (j or n) + 2
      elseif d == "4" then
        local j = s:find(";", i + 2, true)
        local body = s:sub(i + 2, (j or n + 1) - 1)
        local first = body:match("^([^:]*)") or ""
        for k = 1, #first do out[#out + 1] = { w = (EM[first:byte(k)] or DEFAULT_EM) * size * fam, ch = first:sub(k, k) } end
        i = (j or n) + 1
      else
        out[#out + 1] = { w = 0.26 * size * fam, ch = "|" }; i = i + 1
      end
    elseif c == "\n" then out[#out + 1] = { nl = true }; i = i + 1
    else
      local b = s:byte(i)
      local len = 1
      if b >= 240 then len = 4 elseif b >= 224 then len = 3 elseif b >= 192 then len = 2 end
      out[#out + 1] = { w = (EM[b] or DEFAULT_EM) * size * fam, ch = s:sub(i, i + len - 1), col = col }
      i = i + len
    end
  end
  return out
end
WOW.glyphs = glyphs

local function stripMarkup(text)
  local t = tostring(text or "")
  t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|n", "\n")
  return t
end
WOW.stripMarkup = stripMarkup

-- Lay text into lines. maxW nil = unbounded. Returns { lines = { {w=, text=} }, width, natural, height, truncated, lh }
local layoutMemo, memoN = {}, 0
local layoutText0
local function layoutText(text, font, maxW, wrap, maxLines, fixedH, spacing, nonSpaceWrap)
  local fd = font.__font
  local key = table.concat({ tostring(text), fd.file or "", fd.size or 12, tostring(maxW), tostring(wrap), tostring(maxLines), tostring(fixedH), tostring(spacing or fd.spacing) }, "\0")
  local hit = layoutMemo[key]
  if hit then return hit end
  hit = layoutText0(text, font, maxW, wrap, maxLines, fixedH, spacing, nonSpaceWrap)
  memoN = memoN + 1
  if memoN > 50000 then layoutMemo, memoN = {}, 0 end
  layoutMemo[key] = hit
  return hit
end
layoutText0 = function(text, font, maxW, wrap, maxLines, fixedH, spacing, nonSpaceWrap)
  local fd = font.__font
  local size, fam = fd.size or 12, familyScale(fd.file)
  local gl = glyphs(text, size, fam)
  local lines, cur, curW = {}, {}, 0
  local natural, lineW = 0, 0
  for _, g in ipairs(gl) do
    if g.nl then natural = max(natural, lineW); lineW = 0 else lineW = lineW + g.w end
  end
  natural = max(natural, lineW)
  local function push()
    while #cur > 0 and cur[#cur].ch == " " and maxW and wrap do curW = curW - cur[#cur].w; table.remove(cur) end
    local t = {}
    for _, g in ipairs(cur) do t[#t + 1] = g.ch end
    lines[#lines + 1] = { w = curW, text = table.concat(t), glyphs = cur }
    cur, curW = {}, 0
  end
  if not (maxW and wrap) then
    for _, g in ipairs(gl) do
      if g.nl then push() else cur[#cur + 1] = g; curW = curW + g.w end
    end
    push()
  else
    -- greedy word wrap; a word wider than the line breaks by characters
    local word, wordW = {}, 0
    local function flushWord()
      if #word == 0 then return end
      if curW > 0 and curW + wordW > maxW + 0.01 then push() end
      if wordW > maxW + 0.01 then
        for _, g in ipairs(word) do
          if curW > 0 and curW + g.w > maxW + 0.01 then push() end
          cur[#cur + 1] = g; curW = curW + g.w
        end
      else
        for _, g in ipairs(word) do cur[#cur + 1] = g end
        curW = curW + wordW
      end
      word, wordW = {}, 0
    end
    for _, g in ipairs(gl) do
      if g.nl then
        flushWord()
        push()
      elseif g.ch == " " then
        flushWord()
        if curW > 0 then cur[#cur + 1] = g; curW = curW + g.w end
      else
        word[#word + 1] = g; wordW = wordW + g.w
      end
    end
    flushWord()
    push()
  end
  local truncated = false
  if maxW and not wrap and natural > maxW + 0.5 then truncated = true end
  if maxW and wrap then
    for _, l in ipairs(lines) do if l.w > maxW + 0.5 then truncated = true end end
  end
  local lh = size
  spacing = spacing or fd.spacing or 0
  if maxLines and maxLines > 0 and #lines > maxLines then
    truncated = true
    for k = #lines, maxLines + 1, -1 do lines[k] = nil end
  end
  if fixedH and fixedH > 0 then
    local fit = max(0, floor((fixedH + spacing + 0.5) / (lh + spacing)))
    if fixedH >= lh * 0.6 and fit < 1 then fit = 1 end
    if #lines > fit then
      truncated = true
      for k = #lines, fit + 1, -1 do lines[k] = nil end
    end
  end
  local widest = 0
  for _, l in ipairs(lines) do widest = max(widest, l.w) end
  if tostring(text or "") == "" then lines = {} end
  local nl = #lines
  return { lines = lines, width = (maxW and wrap) and min(widest, natural) or natural, natural = natural,
    height = nl > 0 and (nl * lh + (nl - 1) * spacing) or 0, truncated = truncated, lh = lh }
end
WOW.layoutText = layoutText

textLayout = function(o, availW)
  local s = o.__s
  local font = s.font or WOW.fonts.GameFontNormal
  local key = tostring(availW) .. "|" .. GEN
  if s.layKey == key then return s.lay end
  local wrap = s.wordWrap ~= false
  local lay = layoutText(s.text, font, availW and availW > 0 and availW or nil, wrap, s.maxLines, nil, s.spacing, s.nonSpaceWrap)
  s.layKey, s.lay = key, lay
  return lay
end
WOW.textLayout = textLayout

-- the layout as drawn: in its resolved rect (width and height limits applied)
function WOW.drawnText(o)
  local s = o.__s
  local font = s.font or WOW.fonts.GameFontNormal
  local l, b, w, h = rectOf(o)
  local sc = relScale(o)
  local availW = (s.width and s.width > 0) and s.width or nil
  local fixedH = (s.height and s.height > 0) and s.height or nil
  if l then
    -- two horizontal anchors fix the width; two vertical fix the height
    local fh, fv = {}, {}
    for _, name in ipairs(s.pointOrder) do fh[HF[name]] = true; fv[VF[name]] = true end
    if fh[0] and fh[1] then availW = w / sc end
    if fv[0] and fv[1] then fixedH = h / sc end
  end
  local wrap = s.wordWrap ~= false
  return layoutText(s.text, font, availW, wrap, s.maxLines, fixedH, s.spacing, s.nonSpaceWrap), availW, fixedH
end


------------------------------------------------------------------------
-- Widget classes
------------------------------------------------------------------------
local Object = class("Object", nil)
local Region = class("Region", "Object")
local Layered = class("LayeredRegion", "Region")
local Tex = class("Texture", "LayeredRegion")
class("MaskTexture", "Texture")
class("Line", "Texture")
local FS = class("FontString", "LayeredRegion")
local LineC = METHODS.Line
local Frame = class("Frame", "Region")
local Button = class("Button", "Frame")
local Check = class("CheckButton", "Button")
local Edit = class("EditBox", "Frame")
local Scroll = class("ScrollFrame", "Frame")
local Slider = class("Slider", "Frame")
local Bar = class("StatusBar", "Frame")
local Cool = class("Cooldown", "Frame")
local Tip = class("GameTooltip", "Frame")
class("Model", "Frame")
class("PlayerModel", "Model")
class("DressUpModel", "PlayerModel")
class("ModelScene", "Frame")
class("MessageFrame", "Frame")
class("ScrollingMessageFrame", "Frame")
class("SimpleHTML", "Frame")
class("ColorSelect", "Frame")
class("Minimap", "Frame")
class("MovieFrame", "Frame")
class("EventFrame", "Frame")
class("DropdownButton", "Button")
class("EventButton", "Button")
class("ItemButton", "Button")
class("DropDownToggleButton", "Button")
class("ContainedAlertFrame", "Button")
class("UnitButton", "Button")
local Anim = class("AnimationGroup", "Object")
local Animation = class("Animation", "Object")
for _, t in ipairs({ "Alpha", "Scale", "Translation", "Rotation", "Path", "FlipBook", "TextureCoordTranslation", "LineScale", "LineTranslation", "VertexColor" }) do class(t, "Animation") end
WOW.FRAME_TYPES = { Frame = 1, Button = 1, CheckButton = 1, EditBox = 1, ScrollFrame = 1, Slider = 1, StatusBar = 1,
  Cooldown = 1, GameTooltip = 1, Model = 1, PlayerModel = 1, DressUpModel = 1, ModelScene = 1, MessageFrame = 1,
  ScrollingMessageFrame = 1, SimpleHTML = 1, ColorSelect = 1, Minimap = 1, MovieFrame = 1, EventFrame = 1,
  DropdownButton = 1, EventButton = 1, ItemButton = 1, DropDownToggleButton = 1, ContainedAlertFrame = 1, UnitButton = 1 }

local function realList(typ, names) REAL[typ] = REAL[typ] or {}; for n in names:gmatch("%S+") do REAL[typ][n] = true end end
-- in the real client, not modelled here (calls are recorded no-ops; errors when strict)
realList("Region", "SetIgnoreParentScale IsIgnoringParentScale SetIgnoreParentAlpha IsIgnoringParentAlpha GetSourceLocation SetCollapsesLayout IsCollapsed IsAnchoringRestricted IsDragging SetSnapToPixelGrid IsSnappingToPixelGrid SetTexelSnappingBias GetTexelSnappingBias SetParentKey")
realList("Frame", "EnableKeyboard IsKeyboardEnabled SetPropagateKeyboardInput GetPropagateKeyboardInput SetClampRectInsets GetClampRectInsets StartSizing SetDontSavePosition SetUserPlaced IsUserPlaced EnableGamePadButton EnableGamePadStick SetHyperlinksEnabled GetHyperlinksEnabled SetFlattensRenderLayers SetFrameBuffer SetIsFrameBuffer SetDrawLayerEnabled SetUsingParentLevel IsUsingParentLevel DesaturateHierarchy SetHighlightLocked RegisterAllEvents UnregisterAllEvents LockHighlight SetShadowColor SetResizeBounds GetResizeBounds SetWindow GetWindow ExecuteAttribute SetPassThroughButtons SetMouseClickEnabled SetMouseMotionEnabled IsMouseClickEnabled IsMouseMotionEnabled SetAlphaFromBoolean SetFixedFrameStrata SetFixedFrameLevel HasFixedFrameStrata HasFixedFrameLevel GetBoundsRect GetEffectivelyFlattensRenderLayers InterceptStartDrag")
realList("Button", "SetPushedTextOffset GetPushedTextOffset RegisterForMouse SetHighlightAtlas SetPushedAtlas SetNormalAtlas SetDisabledAtlas ClearNormalTexture ClearPushedTexture ClearHighlightTexture ClearDisabledTexture")
realList("CheckButton", "SetCheckedAtlas SetDisabledCheckedTexture GetDisabledCheckedTexture")
realList("EditBox", "SetHistoryLines AddHistoryLine ClearHistory SetCountInvisibleLetters SetSecurityDisablePaste SetSecureText SetBlinkSpeed SetAltArrowKeyMode SetHighlightColor SetVisibleTextByteLimit GetInputLanguage ToggleInputLanguage SetIndentedWordWrap GetDisplayText ResetInputMode")
realList("Texture", "SetGradient SetRotation GetRotation SetMask AddMaskTexture RemoveMaskTexture SetTextureSliceMargins SetTextureSliceMode SetBlockingLoadsRequested SetNonBlocking SetSpriteSheetCell SetTexCoordModifiesRect SetHorizTile SetVertTile GetHorizTile GetVertTile SetDesaturation GetDesaturation SetPortrait SetStartPoint SetEndPoint SetThickness")
realList("FontString", "SetAlphaGradient SetTextScale GetTextScale SetIndentedWordWrap SetFixedColor CalculateScreenAreaFromCharacterSpan FindCharacterIndexAtCoordinate SetTextHeight GetFieldSize")
realList("StatusBar", "SetFillStyle SetRotatesTexture SetColorFill GetFillStyle")
realList("Cooldown", "SetDrawEdge SetDrawSwipe SetDrawBling SetSwipeColor SetSwipeTexture SetHideCountdownNumbers SetReverse SetEdgeTexture SetBlingTexture SetUseCircularEdge SetCountdownFont SetEdgeScale SetCooldownDuration SetCooldownUNIX Pause Resume")
realList("GameTooltip", "SetBagItem SetInventoryItem SetUnit SetUnitAura SetUnitBuff SetAction SetMerchantItem SetLootItem SetQuestItem SetTradeSkillItem SetRecipeResultItem SetRecipeReagentItem FadeOut SetAnchorType GetAnchorType SetPadding AddSpellByID SetCompareItem SetItemKey SetCurrencyByID SetMinimumWidth AppendText")
realList("Model", "SetModel SetDisplayInfo SetUnit SetCamera SetPosition SetFacing SetModelScale SetCreature ClearModel SetCamDistanceScale SetPortraitZoom SetRotation SetSequence SetAnimation RefreshUnit")
realList("Minimap", "SetZoom GetZoom GetZoomLevels SetBlipTexture SetMaskTexture SetArchBlobRingScalar SetQuestBlobRingScalar SetTaskBlobRingScalar PingLocation GetPingPosition SetPlayerTexture SetIconTexture SetStaticPOIArrowTexture SetCorpsePOIArrowTexture SetPOIArrowTexture")
realList("MessageFrame", "AddMessage Clear SetTimeVisible SetFadeDuration SetInsertMode SetFading SetMaxLines")
realList("ScrollingMessageFrame", "AddMessage Clear SetTimeVisible SetFadeDuration SetInsertMode SetFading SetMaxLines ScrollUp ScrollDown ScrollToBottom")
realList("Animation", "SetSmoothing SetSmoothProgress SetOrigin SetDegrees SetRadians SetChildKey SetTarget SetTargetKey SetTargetParent SetEndDelay SetStartDelay SetFromAlpha SetToAlpha SetScaleFrom SetScaleTo SetOffset SetFlipBookRows SetFlipBookColumns SetFlipBookFrames SetFlipBookFrameWidth SetFlipBookFrameHeight SetFromScale SetToScale SetScale SetCurveType CreateControlPoint")
realList("AnimationGroup", "SetToFinalAlpha SetPlaying Pause Finish GetLoopState SetAnimationSpeedMultiplier GetAnimationSpeedMultiplier")

-- Object
function Object:GetName() return self.__s.name end
function Object:GetDebugName() return self.__s.name or (self.__s.type .. "#" .. self.__s.id) end
function Object:GetParent() return self.__s.parent end
function Object:GetObjectType() return self.__s.type end
function Object:IsObjectType(t)
  local c = self.__s.type
  while c do if c == t then return true end c = CLASS_PARENT[c] end
  return false
end
function Object:IsForbidden() return false end
function Object:SetForbidden() end
function Object:IsProtected() return false, false end
function Object:CanChangeProtectedState() return not WOW.inCombat end
function Object:IsPreventingSecretValues() return false end

-- Region
function Region:Show() setShown(self, true) end
function Region:Hide() setShown(self, false) end
function Region:SetShown(on) setShown(self, on) end
function Region:IsShown() return self.__s.shown end
function Region:IsVisible() return isVisible(self) end
function Region:SetPoint(point, a, b, c, d) setPoint(self, point, a, b, c, d) end
function Region:ClearAllPoints() local s = self.__s s.points, s.pointOrder = {}, {}; bump() end
function Region:ClearPoint(name)
  local s = self.__s
  name = tostring(name):upper()
  if s.points[name] then
    s.points[name] = nil
    for i, p in ipairs(s.pointOrder) do if p == name then table.remove(s.pointOrder, i) break end end
    bump()
  end
end
function Region:ClearPointsOffset() for _, p in pairs(self.__s.points) do p.x, p.y = 0, 0 end bump() end
function Region:AdjustPointsOffset(x, y) for _, p in pairs(self.__s.points) do p.x, p.y = p.x + (x or 0), p.y + (y or 0) end bump() end
function Region:SetAllPoints(rel, doResize)
  if rel == true then rel = nil end
  self:ClearAllPoints()
  setPoint(self, "TOPLEFT", rel or self.__s.parent or WOW.UIParent, "TOPLEFT", 0, 0)
  setPoint(self, "BOTTOMRIGHT", rel or self.__s.parent or WOW.UIParent, "BOTTOMRIGHT", 0, 0)
end
function Region:GetNumPoints() return #self.__s.pointOrder end
function Region:GetPoint(i)
  local s = self.__s
  local name = s.pointOrder[i or 1]
  if not name then return nil end
  local p = s.points[name]
  return name, p.rel, p.relPoint, p.x, p.y
end
function Region:GetPointByName(name)
  local p = self.__s.points[tostring(name):upper()]
  if p then return name, p.rel, p.relPoint, p.x, p.y end
end
function Region:SetSize(w, h) local s = self.__s s.width, s.height = tonumber(w) or 0, tonumber(h or w) or 0; bump() end
function Region:SetWidth(w) self.__s.width = tonumber(w) or 0; bump() end
function Region:SetHeight(h) self.__s.height = tonumber(h) or 0; bump() end
local function dims(self)
  local l, b, w, h = rectOf(self)
  local sc = relScale(self)
  if l then return w / sc, h / sc end
  local s = self.__s
  if s.type == "FontString" then
    local lay = textLayout(self, s.width > 0 and s.width or nil)
    return s.width > 0 and s.width or lay.width, s.height > 0 and s.height or lay.height
  end
  return s.width, s.height
end
function Region:GetWidth() local w = dims(self) return w end
function Region:GetHeight() local _, h = dims(self) return h end
function Region:GetSize() return dims(self) end
function Region:GetLeft() local l = rectOf(self) if l then return l / relScale(self) end end
function Region:GetBottom() local _, b = rectOf(self) if b then return b / relScale(self) end end
function Region:GetRight() local l, _, w = rectOf(self) if l then return (l + w) / relScale(self) end end
function Region:GetTop() local _, b, _, h = rectOf(self) if b then return (b + h) / relScale(self) end end
function Region:GetCenter() local l, b, w, h = rectOf(self) if l then local sc = relScale(self) return (l + w / 2) / sc, (b + h / 2) / sc end end
function Region:GetRect() local l, b, w, h = rectOf(self) if l then local sc = relScale(self) return l / sc, b / sc, w / sc, h / sc end end
function Region:GetScaledRect() local l, b, w, h = rectOf(self) if l then local e = WOW.uiScale return l * e, b * e, w * e, h * e end end
function Region:IsRectValid() return rectOf(self) ~= nil end
function Region:IsAnchoringRestricted() return false end
function Region:SetAlpha(a) self.__s.alpha = tonumber(a) or 1 end
function Region:GetAlpha() return self.__s.alpha end
function Region:GetEffectiveAlpha()
  local a, s = 1, self.__s
  while s do a = a * (s.alpha or 1); s = s.parent and s.parent.__s end
  return a
end
function Region:GetScale() return self.__s.scale or 1 end
function Region:SetScale(sc) if self.__s.region then self.__s.scale = tonumber(sc) or 1 else self.__s.scale = tonumber(sc) or 1; bump() end end
function Region:GetEffectiveScale() return relScale(self) * WOW.uiScale end
function Region:IsMouseOver() return WOW.mouseFocus == self end
function Region:IsMouseMotionFocus() return WOW.mouseFocus == self end
function Region:SetParent(p)
  local s = self.__s
  if rawtype(p) == "string" then p = WOW.byName[p] end
  local old = s.parent
  if old == p then return end
  local before = isVisible(self)
  if old then
    local list = s.region and old.__s.regions or old.__s.children
    for i, c in ipairs(list) do if c == self then table.remove(list, i) break end end
  end
  s.parent = p
  if p then
    local list = s.region and p.__s.regions or p.__s.children
    list[#list + 1] = self
    if not s.region then
      s.strata = p.__s.strata
      s.level = (p.__s.level or 0) + 1
    end
  end
  bump()
  if not s.region and before ~= isVisible(self) then propagate(self, not before) end
end
function Region:CreateAnimationGroup(name, template)
  local g = newObject("AnimationGroup", name, nil, true)
  g.__s.parent = self
  g.__s.anims = {}
  return g
end
function Region:SetVertexColor(r, g, b, a) self.__s.vertex = { r, g, b, a or 1 } end
function Region:GetVertexColor() local v = self.__s.vertex or { 1, 1, 1, 1 } return v[1], v[2], v[3], v[4] end

-- Layered regions (textures, font strings)
function Layered:SetDrawLayer(layer, sub) self.__s.layer, self.__s.sublevel = layer, sub or 0 end
function Layered:GetDrawLayer() return self.__s.layer or "ARTWORK", self.__s.sublevel or 0 end

-- Texture
function Tex:SetTexture(t, wrapH, wrapV, filter)
  self.__s.texture = t
  self.__s.atlas = nil
  self.__s.color = nil
  return t ~= nil
end
function Tex:GetTexture() return self.__s.texture or (self.__s.atlas and ("atlas:" .. self.__s.atlas)) end
function Tex:GetTextureFileID() return rawtype(self.__s.texture) == "number" and self.__s.texture or nil end
function Tex:GetTextureFilePath() return rawtype(self.__s.texture) == "string" and self.__s.texture or nil end
function Tex:SetAtlas(name, useAtlasSize, filter)
  local s = self.__s
  if name == nil or name == "" then s.atlas = nil return end
  local info = WOW.atlasInfo(name)
  if not info then
    record("atlas", tostring(name), 3)
    return false
  end
  s.atlas, s.texture, s.color = name, nil, nil
  if useAtlasSize then
    s.width, s.height = info.width, info.height
    bump()
  end
  return true
end
function Tex:GetAtlas() return self.__s.atlas end
function Tex:SetColorTexture(r, g, b, a) self.__s.color = { r, g, b, a or 1 }; self.__s.texture = nil; self.__s.atlas = nil end
function Tex:SetTexCoord(...) self.__s.texCoord = { ... } end
function Tex:GetTexCoord() local t = self.__s.texCoord or { 0, 1, 0, 1 } return unpack(t) end
function Tex:SetDesaturated(on) self.__s.desat = on and true or false end
function Tex:IsDesaturated() return self.__s.desat or false end
function Tex:SetBlendMode(m) self.__s.blend = m end
function Tex:GetBlendMode() return self.__s.blend or "BLEND" end
function Tex:SetHorizTile(on) self.__s.htile = on end
function Tex:SetVertTile(on) self.__s.vtile = on end
function Tex:GetHorizTile() return self.__s.htile or false end
function Tex:GetVertTile() return self.__s.vtile or false end
function Tex:SetRotation(r) self.__s.rotation = r end
function Tex:GetRotation() return self.__s.rotation or 0 end
function Tex:SetGradient(...) self.__s.gradient = { ... } end
function Tex:SetMask(m) self.__s.mask = m end
function Tex:AddMaskTexture(m) self.__s.mask = m end
function Tex:RemoveMaskTexture() self.__s.mask = nil end
function Tex:SetSnapToPixelGrid() end
function Tex:SetTexelSnappingBias() end
function Tex:IsAtlasValid() return self.__s.atlas ~= nil end

-- Line (its rect is the box between its two ends)
function LineC:SetThickness(t) self.__s.thickness = t end
function LineC:GetThickness() return self.__s.thickness or 1 end
function LineC:SetStartPoint(point, rel, x, y) self.__s.lineStart = { point, rel, x, y } end
function LineC:SetEndPoint(point, rel, x, y) self.__s.lineEnd = { point, rel, x, y } end

-- FontString
local function fsSetFont(self, o)
  local f = WOW.fontOf(o)
  if not f then
    if o ~= nil then record("font", tostring(o), 4) end
    return
  end
  local s = self.__s
  s.font = f
  s.color = s.color or nil
  bump()
end
function FS:SetFontObject(o) fsSetFont(self, o) end
function FS:GetFontObject() return self.__s.font end
function FS:SetFont(file, size, flags)
  local s = self.__s
  local base = s.font and s.font.__font or { file = "FRIZQT", size = 12, color = { 1, 1, 1 } }
  local f = newFont(nil, tostring(file):match("([%w_]+)__?%.") or tostring(file), size or base.size, flags, base.color)
  s.font = f
  bump()
  return true
end
function FS:GetFont()
  local f = self.__s.font
  if not f then return nil, 0, "" end
  return f:GetFont()
end
local function fontCheck(self)
  if not self.__s.font then
    record("fontNotSet", "FontString:SetText", 4)
    if WOW.strict then rawerror("FontString:SetText(): Font not set", 3) end
  end
end
function FS:SetText(t)
  fontCheck(self)
  if t ~= nil and rawtype(t) ~= "string" and rawtype(t) ~= "number" then rawerror("bad argument #1 to 'SetText' (string expected)", 2) end
  self.__s.text = t ~= nil and tostring(t) or ""
  bump()
end
function FS:SetFormattedText(fmt, ...) self:SetText(fmt:format(...)) end
function FS:SetTextToFit(t) self:SetText(t); self.__s.width = textLayout(self, nil).width; bump() end
function FS:GetText() local t = self.__s.text if t == nil or t == "" then return t == "" and "" or nil end return t end
function FS:SetTextColor(r, g, b, a) self.__s.color = { r, g, b, a or 1 } end
function FS:GetTextColor()
  local c = self.__s.color or (self.__s.font and self.__s.font.__font.color) or { 1, 1, 1 }
  return c[1], c[2], c[3], c[4] or 1
end
function FS:SetJustifyH(j) self.__s.justifyH = j end
function FS:GetJustifyH() return self.__s.justifyH or "CENTER" end
function FS:SetJustifyV(j) self.__s.justifyV = j end
function FS:GetJustifyV() return self.__s.justifyV or "MIDDLE" end
function FS:SetWordWrap(on) self.__s.wordWrap = on and true or false; bump() end
function FS:CanWordWrap() return self.__s.wordWrap ~= false end
function FS:SetNonSpaceWrap(on) self.__s.nonSpaceWrap = on; bump() end
function FS:CanNonSpaceWrap() return self.__s.nonSpaceWrap or false end
function FS:SetMaxLines(n) self.__s.maxLines = n; bump() end
function FS:GetMaxLines() return self.__s.maxLines or 0 end
function FS:SetSpacing(v) self.__s.spacing = v; bump() end
function FS:GetSpacing() return self.__s.spacing or 0 end
function FS:GetLineHeight() local f = self.__s.font return f and f.__font.size or 12 end
function FS:GetNumLines() return #WOW.drawnText(self).lines end
function FS:GetStringWidth() local lay = WOW.drawnText(self) return lay.width end
function FS:GetUnboundedStringWidth() return textLayout(self, nil).natural end
function FS:GetWrappedWidth() return WOW.drawnText(self).width end
function FS:GetStringHeight() return WOW.drawnText(self).height end
function FS:IsTruncated() return WOW.drawnText(self).truncated end
function FS:SetShadowColor() end
function FS:GetShadowColor() return 0, 0, 0, 1 end
function FS:SetShadowOffset() end
function FS:GetShadowOffset() return 1, -1 end
function FS:SetTextHeight(h) self:SetFont(self.__s.font and self.__s.font.__font.file or "FRIZQT", h) end

-- Frame
local LAYER_ORDER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }
function Frame:CreateTexture(name, layer, template, sub)
  if rawtype(name) == "string" then name = name:gsub("%$parent", self.__s.name or "") end
  local t = newObject("Texture", name, self, true)
  t.__s.layer, t.__s.sublevel = layer or "ARTWORK", sub or 0
  local r = self.__s.regions
  r[#r + 1] = t
  if template then WOW.applyTemplates(t, template) end
  return t
end
function Frame:CreateMaskTexture(name, layer, template, sub)
  local t = self:CreateTexture(name, layer, template, sub)
  t.__s.type = "MaskTexture"
  setmetatable(t, makeMT("MaskTexture"))
  return t
end
function Frame:CreateLine(name, layer, template, sub)
  local t = self:CreateTexture(name, layer, template, sub)
  t.__s.type = "Line"
  setmetatable(t, makeMT("Line"))
  return t
end
function Frame:CreateFontString(name, layer, template)
  if rawtype(name) == "string" then name = name:gsub("%$parent", self.__s.name or "") end
  local t = newObject("FontString", name, self, true)
  t.__s.layer = layer or "ARTWORK"
  t.__s.text = ""
  local r = self.__s.regions
  r[#r + 1] = t
  if template then
    if WOW.fonts[template] or (rawtype(template) == "table" and rawget(template, "__font")) then fsSetFont(t, template)
    elseif WOW.TEMPLATES[template] then WOW.applyTemplates(t, template)
    else fsSetFont(t, template) end
  end
  return t
end
function Frame:GetChildren() return unpack(self.__s.children) end
function Frame:GetRegions() return unpack(self.__s.regions) end
function Frame:GetNumChildren() return #self.__s.children end
function Frame:GetNumRegions() return #self.__s.regions end
local function setLevel(f, lvl)
  local s = f.__s
  local d = lvl - s.level
  s.level = lvl
  for _, c in ipairs(s.children) do
    if not c.__s.fixedLevel then setLevel(c, c.__s.level + d) end
  end
end
function Frame:SetFrameLevel(l) setLevel(self, max(0, floor(tonumber(l) or 0))) end
function Frame:GetFrameLevel() return self.__s.level end
local STRATA = { WORLD = 0, BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
WOW.STRATA = STRATA
local function setStrata(f, st)
  f.__s.strata = st
  for _, c in ipairs(f.__s.children) do if not c.__s.ownStrata then setStrata(c, st) end end
end
function Frame:SetFrameStrata(st)
  if not STRATA[st] then rawerror("SetFrameStrata: invalid strata " .. tostring(st), 2) end
  self.__s.ownStrata = true
  setStrata(self, st)
end
function Frame:GetFrameStrata() return self.__s.strata end
function Frame:SetToplevel(on) self.__s.toplevel = on end
function Frame:IsToplevel() return self.__s.toplevel or false end
function Frame:Raise() end
function Frame:Lower() end
function Frame:SetScale(sc) self.__s.scale = tonumber(sc) or 1; bump() end
function Frame:SetScript(name, fn)
  local s = self.__s
  if not scriptOK(s.type, name) then
    record("script", s.type .. ":" .. tostring(name), 3)
    if WOW.strict then rawerror(s.type .. " doesn't have a \"" .. tostring(name) .. "\" script", 2) end
  end
  if fn ~= nil and rawtype(fn) ~= "function" then rawerror("SetScript: handler must be a function", 2) end
  s.scripts[name] = fn
  if name == "OnUpdate" then onUpdateFrames[self] = fn and true or nil end
  if name == "OnSizeChanged" then WOW.sizeWatch[self] = fn and true or nil end
end
function Frame:GetScript(name) return self.__s.scripts[name] end
function Frame:HasScript(name) return scriptOK(self.__s.type, name) end
function Frame:HookScript(name, fn)
  local s = self.__s
  local old = s.scripts[name]
  if old then
    self:SetScript(name, function(...) old(...); return fn(...) end)
  else
    self:SetScript(name, fn)
  end
end
WOW.events = {}   -- [event] = { frames in registration order }
function Frame:RegisterEvent(ev)
  if rawtype(ev) ~= "string" then rawerror("RegisterEvent: event name expected", 2) end
  if WOW.unknownEvents and WOW.unknownEvents[ev] then rawerror("Attempt to register unknown event \"" .. ev .. "\"", 2) end
  local list = WOW.events[ev] or {}
  WOW.events[ev] = list
  if not self.__s.events[ev] then
    self.__s.events[ev] = true
    list[#list + 1] = self
  end
  return true
end
function Frame:RegisterUnitEvent(ev, ...) return self:RegisterEvent(ev) end
function Frame:UnregisterEvent(ev)
  if not self.__s.events[ev] then return end
  self.__s.events[ev] = nil
  local list = WOW.events[ev] or {}
  for i, f in ipairs(list) do if f == self then table.remove(list, i) break end end
end
function Frame:UnregisterAllEvents() for ev in pairs(self.__s.events) do self:UnregisterEvent(ev) end end
function Frame:IsEventRegistered(ev) return self.__s.events[ev] or false end
function Frame:EnableMouse(on) self.__s.mouse = on and true or false end
function Frame:IsMouseEnabled() return self.__s.mouse or false end
function Frame:EnableMouseWheel(on) self.__s.wheel = on and true or false end
function Frame:IsMouseWheelEnabled() return self.__s.wheel or false end
function Frame:SetMovable(on) self.__s.movable = on end
function Frame:IsMovable() return self.__s.movable or false end
function Frame:SetResizable(on) self.__s.resizable = on end
function Frame:IsResizable() return self.__s.resizable or false end
function Frame:SetClampedToScreen(on) self.__s.clamped = on end
function Frame:IsClampedToScreen() return self.__s.clamped or false end
function Frame:RegisterForDrag(...) self.__s.drag = { ... } end
function Frame:StartMoving() end
function Frame:StopMovingOrSizing() end
function Frame:SetID(id) self.__s.idv = tonumber(id) or 0 end
function Frame:GetID() return self.__s.idv or 0 end
function Frame:SetAttribute(k, v)
  local s = self.__s
  s.attrs = s.attrs or {}
  s.attrs[k] = v
  if s.scripts.OnAttributeChanged then fire(self, "OnAttributeChanged", k, v) end
end
function Frame:GetAttribute(k) return self.__s.attrs and self.__s.attrs[k] end
function Frame:SetHitRectInsets(...) self.__s.hitRect = { ... } end
function Frame:GetHitRectInsets() return unpack(self.__s.hitRect or { 0, 0, 0, 0 }) end
function Frame:SetClipsChildren(on) self.__s.clips = on and true or false end
function Frame:DoesClipChildren() return self.__s.clips or false end

-- Button
local function buttonFS(self, create)
  local s = self.__s
  if s.fontString or not create then return s.fontString end
  local t = self:CreateFontString(nil, "ARTWORK")
  t:SetPoint("CENTER")
  local f = s.fontNormal
  if f then fsSetFont(t, f) end
  s.fontString = t
  return t
end
function Button:SetText(t)
  local s = self.__s
  local fs = buttonFS(self, true)
  if not fs.__s.font then
    -- (no font object: the client draws nothing)
    record("fontNotSet", "Button:SetText", 3)
  end
  fs.__s.text = t ~= nil and tostring(t) or ""
  bump()
end
function Button:SetFormattedText(fmt, ...) self:SetText(fmt:format(...)) end
function Button:GetText() local fs = buttonFS(self) return fs and fs:GetText() end
function Button:GetFontString() return buttonFS(self) end
function Button:SetFontString(fs) self.__s.fontString = fs; bump() end
function Button:GetTextWidth() local fs = buttonFS(self) return fs and fs:GetStringWidth() or 0 end
function Button:GetTextHeight() local fs = buttonFS(self) return fs and fs:GetStringHeight() or 0 end
local function fontSlot(slot)
  return function(self, o)
    local f = WOW.fontOf(o)
    self.__s[slot] = f
    local fs = self.__s.fontString
    local enabled = self.__s.enabled ~= false
    if fs and f and ((slot == "fontNormal" and enabled) or (slot == "fontDisabled" and not enabled)) then fsSetFont(fs, f) end
  end
end
Button.SetNormalFontObject = fontSlot("fontNormal")
Button.SetHighlightFontObject = fontSlot("fontHighlight")
Button.SetDisabledFontObject = fontSlot("fontDisabled")
function Button:GetNormalFontObject() return self.__s.fontNormal end
function Button:GetHighlightFontObject() return self.__s.fontHighlight end
function Button:GetDisabledFontObject() return self.__s.fontDisabled end
local function texSlot(slot, layer)
  return function(self, t)
    local s = self.__s
    local tex = s[slot]
    if isWidget(t) then
      tex = t
      if tex.__s.parent ~= self then tex:SetParent(self) end
    else
      if not tex then
        tex = self:CreateTexture(nil, layer)
        tex:SetAllPoints()
      end
      if rawtype(t) == "string" or rawtype(t) == "number" then tex:SetTexture(t) end
    end
    if slot == "texHighlight" then tex.__s.layer = "HIGHLIGHT" end
    if slot == "texPushed" or slot == "texDisabled" or slot == "texChecked" or slot == "texDisabledChecked" then tex.__s.stateTexture = slot end
    s[slot] = tex
  end
end
local function texGet(slot) return function(self) return self.__s[slot] end end
Button.SetNormalTexture, Button.GetNormalTexture = texSlot("texNormal", "ARTWORK"), texGet("texNormal")
Button.SetPushedTexture, Button.GetPushedTexture = texSlot("texPushed", "ARTWORK"), texGet("texPushed")
Button.SetHighlightTexture, Button.GetHighlightTexture = texSlot("texHighlight", "HIGHLIGHT"), texGet("texHighlight")
Button.SetDisabledTexture, Button.GetDisabledTexture = texSlot("texDisabled", "ARTWORK"), texGet("texDisabled")
Check.SetCheckedTexture, Check.GetCheckedTexture = texSlot("texChecked", "OVERLAY"), texGet("texChecked")
Check.SetDisabledCheckedTexture, Check.GetDisabledCheckedTexture = texSlot("texDisabledChecked", "OVERLAY"), texGet("texDisabledChecked")
local function atlasSlot(slot, layer)
  return function(self, name)
    local s = self.__s
    local tex = s[slot]
    if not tex then tex = self:CreateTexture(nil, layer); tex:SetAllPoints(); s[slot] = tex end
    tex:SetAtlas(name)
  end
end
Button.SetNormalAtlas = atlasSlot("texNormal", "ARTWORK")
Button.SetPushedAtlas = atlasSlot("texPushed", "ARTWORK")
Button.SetHighlightAtlas = atlasSlot("texHighlight", "HIGHLIGHT")
Button.SetDisabledAtlas = atlasSlot("texDisabled", "ARTWORK")
Check.SetCheckedAtlas = atlasSlot("texChecked", "OVERLAY")
function Button:ClearNormalTexture() self.__s.texNormal = nil end
function Button:ClearHighlightTexture() self.__s.texHighlight = nil end
function Button:ClearPushedTexture() self.__s.texPushed = nil end
function Button:ClearDisabledTexture() self.__s.texDisabled = nil end
function Button:Enable() self:SetEnabled(true) end
function Button:Disable() self:SetEnabled(false) end
function Button:SetEnabled(on)
  local s = self.__s
  on = on and true or false
  local was = s.enabled ~= false
  s.enabled = on
  local fs = s.fontString
  if fs then
    local f = on and s.fontNormal or s.fontDisabled or s.fontNormal
    if f then fsSetFont(fs, f) end
  end
  if was ~= on then fire(self, on and "OnEnable" or "OnDisable") end
end
function Button:IsEnabled() return self.__s.enabled ~= false end
function Button:RegisterForClicks(...) self.__s.clicks = { ... } end
function Button:LockHighlight() self.__s.locked = true end
function Button:UnlockHighlight() self.__s.locked = false end
function Button:IsHighlightLocked() return self.__s.locked or false end
function Button:SetButtonState(st, lock) self.__s.state = st end
function Button:GetButtonState() return self.__s.state or "NORMAL" end
function Button:SetMotionScriptsWhileDisabled(on) self.__s.motionDisabled = on end
function Button:GetMotionScriptsWhileDisabled() return self.__s.motionDisabled or false end
function Button:Click(button, down)
  local s = self.__s
  if s.enabled == false then return end
  button = button or "LeftButton"
  if s.type == "CheckButton" then s.checked = not s.checked end
  fire(self, "PreClick", button, down)
  fire(self, "OnClick", button, down)
  fire(self, "PostClick", button, down)
end
function Check:SetChecked(on) self.__s.checked = on and true or false end
function Check:GetChecked() return self.__s.checked or false end

-- EditBox
function Edit:SetText(t)
  local s = self.__s
  t = t ~= nil and tostring(t) or ""
  if s.maxLetters and s.maxLetters > 0 and #t > s.maxLetters then t = t:sub(1, s.maxLetters) end
  local changed = s.text ~= t
  s.text = t
  s.cursor = #t
  bump()
  if s.scripts.OnTextSet then fire(self, "OnTextSet") end
  if changed then fire(self, "OnTextChanged", s.typing or false) end
end
function Edit:GetText() return self.__s.text or "" end
function Edit:Insert(t) self:SetText((self.__s.text or "") .. tostring(t)) end
function Edit:SetFocus()
  if WOW.focus == self then return end
  local old = WOW.focus
  WOW.focus = self
  if old then fire(old, "OnEditFocusLost") end
  fire(self, "OnEditFocusGained")
end
function Edit:ClearFocus()
  if WOW.focus ~= self then return end
  WOW.focus = nil
  fire(self, "OnEditFocusLost")
end
function Edit:HasFocus() return WOW.focus == self end
function Edit:SetAutoFocus(on) self.__s.autoFocus = on end
function Edit:IsAutoFocus() return self.__s.autoFocus ~= false end
function Edit:SetMaxLetters(n) self.__s.maxLetters = n end
function Edit:GetMaxLetters() return self.__s.maxLetters or 0 end
function Edit:SetMaxBytes(n) self.__s.maxBytes = n end
function Edit:GetNumLetters() return #(self.__s.text or "") end
function Edit:SetNumeric(on) self.__s.numeric = on end
function Edit:IsNumeric() return self.__s.numeric or false end
function Edit:GetNumber() return tonumber(self.__s.text) or 0 end
function Edit:SetNumber(n) self:SetText(tostring(n)) end
function Edit:HighlightText() end
function Edit:SetCursorPosition(p) self.__s.cursor = p end
function Edit:GetCursorPosition() return self.__s.cursor or 0 end
function Edit:SetMultiLine(on) self.__s.multi = on end
function Edit:IsMultiLine() return self.__s.multi or false end
function Edit:SetTextInsets(...) self.__s.insets = { ... } end
function Edit:GetTextInsets() return unpack(self.__s.insets or { 0, 0, 0, 0 }) end
function Edit:SetFontObject(o) self.__s.font = WOW.fontOf(o) end
function Edit:GetFontObject() return self.__s.font end
function Edit:SetFont(file, size, flags) self.__s.font = newFont(nil, "FRIZQT", size or 12, flags, { 1, 1, 1 }) return true end
function Edit:GetFont() local f = self.__s.font if f then return f:GetFont() end return nil, 0, "" end
function Edit:SetTextColor(r, g, b, a) self.__s.color = { r, g, b, a } end
function Edit:GetTextColor() local c = self.__s.color or { 1, 1, 1, 1 } return unpack(c) end
function Edit:SetJustifyH(j) self.__s.justifyH = j end
function Edit:SetJustifyV(j) self.__s.justifyV = j end
function Edit:Enable() self.__s.enabled = true end
function Edit:Disable() self.__s.enabled = false end
function Edit:SetEnabled(on) self.__s.enabled = on and true or false end
function Edit:IsEnabled() return self.__s.enabled ~= false end
function Edit:SetPassword() end
function Edit:IsInIMECompositionMode() return false end

-- ScrollFrame
function Scroll:SetScrollChild(c)
  local s = self.__s
  if s.scrollChild then s.scrollChild.__s.scrollParent = nil end
  s.scrollChild = c
  if c then
    c.__s.scrollParent = self
    if c.__s.parent ~= self then c:SetParent(self) end
  end
  bump()
end
function Scroll:GetScrollChild() return self.__s.scrollChild end
local function scrollRange(self, horiz)
  local c = self.__s.scrollChild
  if not c then return 0 end
  local cw, ch = c:GetSize()
  local w, h = self:GetSize()
  if horiz then return max(0, cw - w) end
  return max(0, ch - h)
end
function Scroll:GetVerticalScrollRange() return scrollRange(self) end
function Scroll:GetHorizontalScrollRange() return scrollRange(self, true) end
function Scroll:SetVerticalScroll(v) self.__s.vscroll = tonumber(v) or 0; bump(); fire(self, "OnVerticalScroll", self.__s.vscroll) end
function Scroll:GetVerticalScroll() return self.__s.vscroll or 0 end
function Scroll:SetHorizontalScroll(v) self.__s.hscroll = tonumber(v) or 0; bump(); fire(self, "OnHorizontalScroll", self.__s.hscroll) end
function Scroll:GetHorizontalScroll() return self.__s.hscroll or 0 end
function Scroll:UpdateScrollChildRect() bump() end

-- Slider and StatusBar
local function valueClass(C, stepped)
  function C:SetMinMaxValues(a, b)
    local s = self.__s
    s.minV, s.maxV = tonumber(a) or 0, tonumber(b) or 0
    if s.value then
      local v = min(max(s.value, s.minV), s.maxV)
      if v ~= s.value then s.value = v; fire(self, "OnValueChanged", v, false) end
    end
    fire(self, "OnMinMaxChanged", s.minV, s.maxV)
  end
  function C:GetMinMaxValues() local s = self.__s return s.minV or 0, s.maxV or 0 end
  function C:SetValue(v, treatAsMouse)
    local s = self.__s
    v = tonumber(v) or 0
    if s.minV then v = min(max(v, s.minV), s.maxV) end
    if stepped and s.step and s.step > 0 and s.obey then v = (s.minV or 0) + floor((v - (s.minV or 0)) / s.step + 0.5) * s.step end
    local changed = s.value ~= v
    s.value = v
    if changed then fire(self, "OnValueChanged", v, treatAsMouse and true or false) end
  end
  function C:GetValue() return self.__s.value or 0 end
  function C:SetOrientation(o) self.__s.orientation = o end
  function C:GetOrientation() return self.__s.orientation or "HORIZONTAL" end
end
valueClass(Slider, true)
valueClass(Bar, false)
function Slider:SetValueStep(v) self.__s.step = v end
function Slider:GetValueStep() return self.__s.step or 0 end
function Slider:SetObeyStepOnDrag(on) self.__s.obey = on end
function Slider:SetStepsPerPage(n) self.__s.page = n end
function Slider:SetThumbTexture(t)
  local s = self.__s
  if isWidget(t) then s.thumb = t return end
  s.thumb = s.thumb or self:CreateTexture(nil, "OVERLAY")
  s.thumb:SetTexture(t)
end
function Slider:GetThumbTexture() return self.__s.thumb end
function Slider:Enable() self.__s.enabled = true end
function Slider:Disable() self.__s.enabled = false end
function Slider:SetEnabled(on) self.__s.enabled = on and true or false end
function Slider:IsEnabled() return self.__s.enabled ~= false end
function Bar:SetStatusBarTexture(t)
  local s = self.__s
  if isWidget(t) then s.barTex = t return end
  s.barTex = s.barTex or self:CreateTexture(nil, "ARTWORK")
  if rawtype(t) == "string" or rawtype(t) == "number" then s.barTex:SetTexture(t) end
end
function Bar:GetStatusBarTexture() local s = self.__s s.barTex = s.barTex or self:CreateTexture(nil, "ARTWORK") return s.barTex end
function Bar:SetStatusBarColor(r, g, b, a) self.__s.barColor = { r, g, b, a } end
function Bar:GetStatusBarColor() return unpack(self.__s.barColor or { 1, 1, 1, 1 }) end
function Bar:SetReverseFill(on) self.__s.reverse = on end
function Bar:SetStatusBarDesaturated() end

-- Cooldown
function Cool:SetCooldown(start, dur) self.__s.cd = { start, dur } end
function Cool:GetCooldownTimes() local c = self.__s.cd or { 0, 0 } return c[1] * 1000, c[2] * 1000 end
function Cool:Clear() self.__s.cd = nil end

-- Animation groups (they never run: see README)
function Anim:Play() self.__s.playing = true; fire(self, "OnPlay") end
function Anim:Stop() if self.__s.playing then self.__s.playing = false; fire(self, "OnStop") end end
function Anim:Restart() self.__s.playing = true end
function Anim:IsPlaying() return self.__s.playing or false end
function Anim:IsPaused() return false end
function Anim:IsDone() return not self.__s.playing end
function Anim:SetLooping(l) self.__s.looping = l end
function Anim:GetLooping() return self.__s.looping or "NONE" end
function Anim:CreateAnimation(typ, name, template)
  typ = typ or "Animation"
  if not METHODS[typ] then typ = "Animation" end
  local a = newObject(typ, name, nil, true)
  a.__s.parent = self
  local list = self.__s.anims
  list[#list + 1] = a
  return a
end
function Anim:GetAnimations() return unpack(self.__s.anims) end
function Anim:SetScript(name, fn) self.__s.scripts[name] = fn end
function Anim:GetScript(name) return self.__s.scripts[name] end
function Anim:HookScript(name, fn) local o = self.__s.scripts[name]; self.__s.scripts[name] = o and function(...) o(...) return fn(...) end or fn end
function Anim:GetDuration() local d = 0 for _, a in ipairs(self.__s.anims) do d = max(d, a:GetDuration()) end return d end
function Animation:SetDuration(d) self.__s.duration = d end
function Animation:GetDuration() return self.__s.duration or 0 end
function Animation:SetOrder(o) self.__s.order = o end
function Animation:GetOrder() return self.__s.order or 1 end
function Animation:Play() self.__s.playing = true end
function Animation:Stop() self.__s.playing = false end
function Animation:IsPlaying() return self.__s.playing or false end
function Animation:SetScript(name, fn) self.__s.scripts[name] = fn end
function Animation:GetScript(name) return self.__s.scripts[name] end
function Animation:GetRegionParent() return self.__s.parent and self.__s.parent.__s.parent end
function Animation:GetFlipBookColumns() return self.__s.fbCols or 1 end
function Animation:GetFlipBookRows() return self.__s.fbRows or 1 end
function Animation:GetFlipBookFrames() return self.__s.fbFrames or 1 end
function Animation:SetFlipBookColumns(n) self.__s.fbCols = n end
function Animation:SetFlipBookRows(n) self.__s.fbRows = n end
function Animation:SetFlipBookFrames(n) self.__s.fbFrames = n end

-- GameTooltip: its lines are kept for tests (WOW.tooltipLines)
local function tipLine(self, i, side)
  local s = self.__s
  s.lineFS = s.lineFS or {}
  local key = side .. i
  local fs = s.lineFS[key]
  if not fs then
    local nm = s.name and (s.name .. "Text" .. side .. i) or nil
    fs = self:CreateFontString(nm, "ARTWORK", i == 1 and "GameTooltipHeaderText" or "GameTooltipText")
    s.lineFS[key] = fs
  end
  return fs
end
function Tip:SetOwner(owner, anchor, x, y) local s = self.__s s.owner, s.anchor = owner, anchor; self:ClearLines() end
function Tip:GetOwner() return self.__s.owner end
function Tip:IsOwned(f) return self.__s.owner == f end
function Tip:ClearLines()
  local s = self.__s
  s.lines = {}
  s.item, s.spell = nil, nil
  for _, fs in pairs(s.lineFS or {}) do fs.__s.text = "" end
end
function Tip:AddLine(text, r, g, b, wrap)
  local s = self.__s
  s.lines = s.lines or {}
  s.lines[#s.lines + 1] = { left = text ~= nil and tostring(text) or "", color = { r, g, b }, wrap = wrap }
  tipLine(self, #s.lines, "Left"):SetText(text ~= nil and tostring(text) or "")
end
function Tip:AddDoubleLine(l, r, ...)
  self:AddLine(l)
  local s = self.__s
  s.lines[#s.lines].right = r ~= nil and tostring(r) or ""
  tipLine(self, #s.lines, "Right"):SetText(r ~= nil and tostring(r) or "")
end
function Tip:SetText(text, r, g, b, a, wrap) self:ClearLines(); self:AddLine(text, r, g, b, wrap) end
function Tip:NumLines() return #(self.__s.lines or {}) end
function Tip:AddTexture() end
function Tip:GetItem() local id = self.__s.item if id then local n, l = WOW.api.itemNameLink(id) return n, l, id end end
function Tip:GetSpell() local id = self.__s.spell if id then return WOW.api.spellName(id), id end end
function Tip:SetItemByID(id)
  self:ClearLines()
  self.__s.item = id
  local name = WOW.api.itemNameLink(id)
  self:AddLine(name or RETRIEVING_ITEM_INFO or "Retrieving item information")
  WOW.api.tooltipPostCall(self, "Item", { id = id, type = 0 })
end
function Tip:SetSpellByID(id)
  self:ClearLines()
  self.__s.spell = id
  self:AddLine(WOW.api.spellName(id) or ("Spell " .. tostring(id)))
  WOW.api.tooltipPostCall(self, "Spell", { id = id, type = 1 })
end
function Tip:SetHyperlink(link)
  self:ClearLines()
  local id = tonumber(tostring(link):match("item:(%d+)"))
  if id then self:SetItemByID(id) return end
  local sid = tonumber(tostring(link):match("spell:(%d+)"))
  if sid then self:SetSpellByID(sid) return end
  self:AddLine(tostring(link))
end
function Tip:SetMinimumWidth(w) self.__s.minWidth = w end
function Tip:GetMinimumWidth() return self.__s.minWidth or 0 end
function Tip:SetPadding() end
function Tip:GetTooltipData() return self.__s.item and { id = self.__s.item, type = 0, lines = {} } or nil end
function Tip:IsTooltipType() return false end

------------------------------------------------------------------------
-- Root frames, CreateFrame and templates
------------------------------------------------------------------------
WOW.screen = { w = 1920, h = 1080 }
WOW.uiScale = 1080 / 768          -- UIParent's effective scale at 1080p with the default UI scale
local UIParentObj = newObject("Frame", "UIParent", nil)
UIParentObj.__s.isRoot = true
UIParentObj.__s.width, UIParentObj.__s.height = 1920 / WOW.uiScale, 768
UIParentObj.__s.level = 0
WOW.UIParent = UIParentObj
local WorldFrameObj = newObject("Frame", "WorldFrame", nil)
WorldFrameObj.__s.isRoot = true
WorldFrameObj.__s.width, WorldFrameObj.__s.height = UIParentObj.__s.width, 768

function WOW.setScreen(w, h, scale)
  WOW.screen = { w = w, h = h }
  WOW.uiScale = (h / 768) * (scale or 1)
  UIParentObj.__s.width, UIParentObj.__s.height = w / WOW.uiScale, h / WOW.uiScale
  bump()
end

WOW.TEMPLATES = {}
WOW.HAND_TEMPLATES = {}     -- [name] = function(o): templates the mock defines in Lua
WOW.ALWAYS_TEMPLATES = { BackdropTemplate = true, SecureActionButtonTemplate = true, GameTooltipTemplate = true,
  CooldownFrameTemplate = true, SecureHandlerBaseTemplate = true, SecureFrameTemplate = true }
WOW.templateUse = {}        -- [name] = count of instantiations
WOW.sizeWatch = {}

local function splitList(str)
  local out = {}
  for n in tostring(str or ""):gmatch("[^,]+") do
    n = n:gsub("^%s+", ""):gsub("%s+$", "")
    if n ~= "" then out[#out + 1] = n end
  end
  return out
end
WOW.splitList = splitList

local function subst(name, parent)
  if not name then return nil end
  if not name:find("$parent", 1, true) then return name end
  local pn = parent and parent.__s.name
  if not pn then return nil end -- (an unnamed parent: no global name)
  return (name:gsub("%$parent", pn))
end

local function typedValue(kv)
  local v, t = kv.value, kv.type
  if t == "number" then return tonumber(v) end
  if t == "boolean" then return v == "true" end
  if t == "global" then
    local g
    if v:find(".", 1, true) then
      g = _G
      for part in v:gmatch("[^%.]+") do g = rawtype(g) == "table" and g[part] or nil end
      if g == nil then record("global", v, 6) end
      return g
    end
    g = rawget(_G, v)
    if g == nil then record("global", v, 6) end
    return g
  end
  return v
end

local REGION_LAYERS = { BACKGROUND = true, BORDER = true, ARTWORK = true, OVERLAY = true, HIGHLIGHT = true }
local CreateFrameRaw
local applyDef

local function scriptHandler(o, sc)
  local name = sc.name
  if sc.method then
    local method = sc.method
    return function(self, ...)
      local m = self[method]
      if rawtype(m) ~= "function" then
        record("scriptMethod", (self.__s.template or "?") .. ":" .. method, 3)
        return
      end
      return m(self, ...)
    end
  elseif sc["function"] then
    local fname = sc["function"]
    return function(...)
      local f = rawget(_G, fname)
      if rawtype(f) ~= "function" then record("global", fname, 3) return end
      return f(...)
    end
  elseif sc.body then
    local params = ({ OnClick = "self, button, down", PreClick = "self, button, down", PostClick = "self, button, down",
      OnEvent = "self, event, ...", OnUpdate = "self, elapsed", OnTextChanged = "self, userInput",
      OnValueChanged = "self, value, userInput", OnMouseDown = "self, button", OnMouseUp = "self, button",
      OnMouseWheel = "self, delta", OnSizeChanged = "self, width, height", OnEnter = "self, motion", OnLeave = "self, motion",
      OnVerticalScroll = "self, offset", OnHorizontalScroll = "self, offset", OnAttributeChanged = "self, name, value",
      OnKeyDown = "self, key", OnKeyUp = "self, key", OnChar = "self, text", OnHyperlinkClick = "self, link, text, button" })[name] or "self, ..."
    local chunk, err = loadstring("return function(" .. params .. ") " .. sc.body .. "\nend", "=[xml " .. (o.__s.template or "?") .. ":" .. name .. "]")
    if not chunk then record("xmlScriptSyntax", tostring(err), 3) return nil end
    local ok, fn = rawpcall(chunk)
    return ok and fn or nil
  end
end

local function applyRegionDef(r, def, ctx)
  local s = r.__s
  local a = def.attrs or {}
  if def.inherits then
    for _, inh in ipairs(splitList(def.inherits)) do
      local td = WOW.TEMPLATES[inh]
      if s.type == "FontString" and (WOW.fonts[inh] or not td or td.tag == "Font") then
        if td and td.tag == "Font" and not WOW.fonts[inh] then
          local fa = td.attrs or {}
          newFont(inh, "FRIZQT", tonumber(fa.height) or 12, fa.outline, { 1, 1, 1 })
        end
        fsSetFont(r, inh)
      elseif td then
        applyDef(r, td, ctx, true)
      else
        record("template", inh, 5)
      end
    end
  end
  if def.mixin then for _, m in ipairs(splitList(def.mixin)) do local mt = rawget(_G, m) if rawtype(mt) == "table" then for k, v in pairs(mt) do rawset(r, k, v) end else record("mixin", m, 5) end end end
  if def.size then
    if def.size[1] then s.width = def.size[1] end
    if def.size[2] then s.height = def.size[2] end
  end
  if a.hidden == "true" then s.shown = false elseif a.hidden == "false" then s.shown = true end
  if a.alpha then s.alpha = tonumber(a.alpha) end
  if s.type == "FontString" then
    if a.font then fsSetFont(r, a.font) end
    if a.justifyH then s.justifyH = a.justifyH end
    if a.justifyV then s.justifyV = a.justifyV end
    if a.wordwrap then s.wordWrap = a.wordwrap ~= "false" end
    if a.maxLines then s.maxLines = tonumber(a.maxLines) end
    if a.nonspacewrap then s.nonSpaceWrap = a.nonspacewrap == "true" end
    if a.text then s.text = tostring(rawget(_G, a.text) or a.text) end
    if def.color then s.color = def.color end
  else
    if a.atlas then
      local info = WOW.atlasInfo(a.atlas)
      if info then
        s.atlas = a.atlas
        if a.useAtlasSize == "true" and not def.size then s.width, s.height = info.width, info.height end
      else
        record("atlas", a.atlas, 5)
      end
    end
    if a.file then s.texture = a.file end
    if a.alphaMode then s.blend = a.alphaMode end
    if def.color then s.color = def.color end
  end
  if def.keyvalues then for _, kv in ipairs(def.keyvalues) do rawset(r, kv.key, typedValue(kv)) end end
  if def.anchors or a.setAllPoints == "true" then ctx.anchors[#ctx.anchors + 1] = { r, def.anchors, a.setAllPoints == "true" } end
  WOW.applyAnims(r, def)
end
function WOW.applyAnims(o, def)
  for _, g in ipairs(def.anims or {}) do
    local ag = o:CreateAnimationGroup()
    if g.looping then ag:SetLooping(g.looping) end
    for _, an in ipairs(g.anims or {}) do
      local a = ag:CreateAnimation(an.tag)
      if an.parentKey then rawset(ag, an.parentKey, a) end
    end
    if g.parentKey then rawset(o, g.parentKey, ag) end
  end
end

local function addRegion(o, item, layer, sub, ctx)
  local name = subst(item.name, o)
  local r
  if item.tag == "FontString" then
    r = newObject("FontString", name, o, true)
    r.__s.text = ""
  else
    r = newObject(item.tag == "Line" and "Line" or item.tag == "MaskTexture" and "MaskTexture" or "Texture", name, o, true)
  end
  r.__s.layer, r.__s.sublevel = layer, sub or 0
  r.__s.fromTemplate = true
  local regs = o.__s.regions
  regs[#regs + 1] = r
  applyRegionDef(r, item, ctx)
  if item.parentKey then rawset(o, item.parentKey, r) end
  if item.parentArray then
    local arr = rawget(o, item.parentArray) or {}
    rawset(o, item.parentArray, arr)
    arr[#arr + 1] = r
  end
  return r
end

-- apply one template definition (or an inline element definition) to a frame
applyDef = function(o, def, ctx, skipInherits)
  local s = o.__s
  if s.region then return applyRegionDef(o, def, ctx) end
  if def.inherits and not skipInherits then
    for _, inh in ipairs(splitList(def.inherits)) do WOW.applyTemplate(o, inh, ctx) end
  end
  if def.name and def.virtual then s.template = def.name end
  if def.mixin then
    for _, m in ipairs(splitList(def.mixin)) do
      local mt = rawget(_G, m)
      if rawtype(mt) == "table" then for k, v in pairs(mt) do rawset(o, k, v) end
      else record("mixin", m, 5) end
    end
  end
  if def.secureMixin then
    for _, m in ipairs(splitList(def.secureMixin)) do
      local mt = rawget(_G, m)
      if rawtype(mt) == "table" then for k, v in pairs(mt) do rawset(o, k, v) end else record("mixin", m, 5) end
    end
  end
  local a = def.attrs or {}
  if a.hidden == "true" then s.shown = false elseif a.hidden == "false" then s.shown = true end
  if a.frameStrata and STRATA[a.frameStrata] then s.strata = a.frameStrata; s.ownStrata = true end
  if a.frameLevel then s.level = tonumber(a.frameLevel) or s.level; s.fixedLevel = true end
  if a.id then s.idv = tonumber(a.id) end
  if a.alpha then s.alpha = tonumber(a.alpha) end
  if a.enableMouse then s.mouse = a.enableMouse == "true" end
  if a.toplevel then s.toplevel = a.toplevel == "true" end
  if a.scale then s.scale = tonumber(a.scale) or 1 end
  if a.clipChildren then s.clips = a.clipChildren == "true" end
  if a.motionScriptsWhileDisabled then s.motionDisabled = a.motionScriptsWhileDisabled == "true" end
  if def.size then
    if def.size[1] then s.width = def.size[1] end
    if def.size[2] then s.height = def.size[2] end
  end
  if def.keyvalues then for _, kv in ipairs(def.keyvalues) do rawset(o, kv.key, typedValue(kv)) end end
  WOW.applyAnims(o, def)
  for _, layer in ipairs(def.layers or {}) do
    for _, item in ipairs(layer.items) do addRegion(o, item, layer.level, layer.sub, ctx) end
  end
  for _, child in ipairs(def.frames or {}) do
    local c = CreateFrameRaw(child.tag, subst(child.name, o), o, child.inherits, ctx)
    c.__s.fromTemplate = true
    applyDef(c, child, ctx, true)
    if child.parentKey then rawset(o, child.parentKey, c) end
    if child.parentArray then
      local arr = rawget(o, child.parentArray) or {}
      rawset(o, child.parentArray, arr)
      arr[#arr + 1] = c
    end
  end
  local sp = def.special or {}
  local SLOT = { NormalTexture = { "texNormal", "ARTWORK" }, PushedTexture = { "texPushed", "ARTWORK" },
    HighlightTexture = { "texHighlight", "HIGHLIGHT" }, DisabledTexture = { "texDisabled", "ARTWORK" },
    CheckedTexture = { "texChecked", "OVERLAY" }, DisabledCheckedTexture = { "texDisabledChecked", "OVERLAY" },
    ThumbTexture = { "thumb", "OVERLAY" }, BarTexture = { "barTex", "ARTWORK" } }
  for tag, item in pairs(sp) do
    if tag == "ButtonText" or tag == "FontString" then
      local fsItem = { tag = "FontString", name = item.name, parentKey = item.parentKey, inherits = item.inherits,
        attrs = item.attrs, size = item.size, anchors = item.anchors, keyvalues = item.keyvalues, color = item.color }
      local existing = s.fontString
      local fs = existing
      if fs then applyRegionDef(fs, fsItem, ctx); if item.parentKey then rawset(o, item.parentKey, fs) end
      else fs = addRegion(o, fsItem, "ARTWORK", 0, ctx) end
      s.fontString = fs
      if not item.anchors and not existing then ctx.anchors[#ctx.anchors + 1] = { fs, { { point = "CENTER", x = 0, y = 0 } }, false } end
      if s.fontNormal and not fs.__s.font then fsSetFont(fs, s.fontNormal) end
    elseif SLOT[tag] then
      local slot = SLOT[tag]
      local tex = s[slot[1]]
      if tex then applyRegionDef(tex, item, ctx) else
        tex = addRegion(o, { tag = "Texture", name = item.name, parentKey = item.parentKey, inherits = item.inherits,
          attrs = item.attrs, size = item.size, anchors = item.anchors, keyvalues = item.keyvalues, color = item.color }, slot[2], 0, ctx)
        if not item.anchors and not (item.attrs and item.attrs.setAllPoints) and tag ~= "ThumbTexture" then ctx.anchors[#ctx.anchors + 1] = { tex, nil, true } end
      end
      if tag ~= "HighlightTexture" and tag ~= "NormalTexture" and tag ~= "ThumbTexture" and tag ~= "BarTexture" then tex.__s.stateTexture = slot[1] end
      s[slot[1]] = tex
      if item.parentKey then rawset(o, item.parentKey, tex) end
    end
  end
  for slot, style in pairs(def.fonts or {}) do
    local f = WOW.fontOf(style)
    if slot == "NormalFont" then s.fontNormal = f elseif slot == "HighlightFont" then s.fontHighlight = f else s.fontDisabled = f end
    if slot == "NormalFont" and s.fontString then fsSetFont(s.fontString, f) end
  end
  if def.scrollChild then
    local c = CreateFrameRaw(def.scrollChild.tag, subst(def.scrollChild.name, o), o, def.scrollChild.inherits, ctx)
    applyDef(c, def.scrollChild, ctx, true)
    if def.scrollChild.parentKey then rawset(o, def.scrollChild.parentKey, c) end
    if o.SetScrollChild then o:SetScrollChild(c) end
  end
  if a.text and s.type ~= "EditBox" then
    ctx.texts[#ctx.texts + 1] = { o, tostring(rawget(_G, a.text) or a.text) }
  end
  if def.anchors or a.setAllPoints == "true" then ctx.anchors[#ctx.anchors + 1] = { o, def.anchors, a.setAllPoints == "true" } end
  -- (the Blizzard frames the mock builds itself run only scripts bound to mixin methods the mock
  -- has: their inline XML scripts call Blizzard Lua the mock doesn't load)
  for _, sc in ipairs(def.scripts or {}) do
    local h = (WOW.building ~= "blizzard" or (sc.method and rawtype(o[sc.method]) == "function")) and scriptHandler(o, sc)
    if h then
      local old = s.scripts[sc.name]
      local fn = h
      if old and sc.inherit == "prepend" then fn = function(...) h(...); return old(...) end
      elseif old and sc.inherit == "append" then fn = function(...) old(...); return h(...) end end
      s.scripts[sc.name] = fn
      if sc.name == "OnUpdate" then onUpdateFrames[o] = true end
      if sc.name == "OnSizeChanged" then WOW.sizeWatch[o] = true end
    end
  end
end

local function relFromKey(r, key)
  -- "$parent.Foo.$parent.Bar": walk from the anchored region
  local cur = r
  for part in key:gmatch("[^%.]+") do
    if part == "$parent" then cur = cur and cur.__s.parent
    elseif part == "$this" then cur = cur
    else cur = cur and rawget(cur, part) end
    if not cur then return nil end
  end
  return cur
end

local function resolveAnchors(ctx)
  for _, e in ipairs(ctx.anchors) do
    local r, anchors, all = e[1], e[2], e[3]
    if all then WOW.safecall("template anchors", r.SetAllPoints, r) end
    for _, an in ipairs(anchors or {}) do
      local rel
      local bad = false
      if an.relativeKey then
        rel = relFromKey(r, an.relativeKey)
        if not rel then bad = true; record("anchorKey", (r.__s.template or r.__s.type) .. " -> " .. an.relativeKey, 4) end
      elseif an.relativeTo then
        local nm = subst(an.relativeTo, r.__s.parent)
        rel = nm and WOW.byName[nm]
        if not rel then bad = true; record("anchorName", tostring(an.relativeTo), 4) end
      end
      if not bad then
        local ok = rawpcall(setPoint, r, an.point, rel or r.__s.parent or UIParentObj, an.relativePoint or an.point, an.x or 0, an.y or 0)
        if not ok then record("anchorFailed", (r.__s.template or r.__s.type) .. " " .. tostring(an.point), 4) end
      end
    end
  end
  ctx.anchors = {}
end

function WOW.applyTemplate(o, name, ctx)
  if WOW.templatesOff and not WOW.ALWAYS_TEMPLATES[name] then
    mockError("Couldn't find inherited node \"" .. name .. "\"", 5)
  end
  WOW.templateUse[name] = (WOW.templateUse[name] or 0) + 1
  local hand = WOW.HAND_TEMPLATES[name]
  local def = WOW.TEMPLATES[name]
  if def then
    local prev = o.__s.template
    o.__s.template = name
    applyDef(o, def, ctx)
    o.__s.template = prev or name
    -- a template's own parentKey / parentArray put the new frame on its parent
    local p = o.__s.parent
    if p and def.parentArray then
      local arr = rawget(p, def.parentArray) or {}
      rawset(p, def.parentArray, arr)
      local dup = false
      for _, x in ipairs(arr) do if x == o then dup = true end end
      if not dup then arr[#arr + 1] = o end
    end
    if p and def.parentKey and rawget(p, def.parentKey) == nil then rawset(p, def.parentKey, o) end
  end
  if hand then hand(o, ctx) end
  if not def and not hand then
    record("template", name, 5)
    if WOW.unknownTemplatesMissing then mockError("Couldn't find inherited node \"" .. name .. "\"", 5) end
  end
end

function WOW.applyTemplates(o, list)
  local ctx = { anchors = {}, loads = {}, texts = {} }
  for _, name in ipairs(splitList(list)) do WOW.applyTemplate(o, name, ctx) end
  WOW.finishTemplates(ctx)
end

function WOW.finishTemplates(ctx)
  resolveAnchors(ctx)
  for _, t in ipairs(ctx.texts) do if t[1].SetText then WOW.safecall("template text", t[1].SetText, t[1], t[2]) end end
  for _, f in ipairs(ctx.loads) do
    local fn = f.__s.scripts.OnLoad
    if fn then WOW.safecall("OnLoad " .. tostring(f.__s.template or f.__s.type), fn, f) end
  end
  ctx.loads = {}
  resolveAnchors(ctx)
end

local TYPE_CASE = {}
CreateFrameRaw = function(typ, name, parent, template, ctx)
  if rawtype(typ) == "string" and not WOW.FRAME_TYPES[typ] then
    if not next(TYPE_CASE) then for k in pairs(WOW.FRAME_TYPES) do TYPE_CASE[k:lower()] = k end end
    typ = TYPE_CASE[typ:lower()] or typ
  end
  if not WOW.FRAME_TYPES[typ] then rawerror("CreateFrame: Unknown frame type '" .. tostring(typ) .. "'", 3) end
  if rawtype(parent) == "string" then parent = WOW.byName[parent] end
  if parent ~= nil and not isWidget(parent) then rawerror("CreateFrame: parent is not a frame", 3) end
  if name then name = subst(name, parent) end
  local o = newObject(typ, name, parent)
  local s = o.__s
  if parent then
    local kids = parent.__s.children
    kids[#kids + 1] = o
    s.level = (parent.__s.level or 0) + 1
    s.strata = parent.__s.strata or "MEDIUM"
  end
  if typ == "EditBox" then s.text = ""; s.font = nil end
  if WOW.FRAME_TYPES[typ] and (typ == "DropdownButton") and WOW.HAND_TEMPLATES.__DropdownButton then WOW.HAND_TEMPLATES.__DropdownButton(o) end
  if template then
    for _, tn in ipairs(splitList(template)) do WOW.applyTemplate(o, tn, ctx) end
  end
  ctx.loads[#ctx.loads + 1] = o
  return o
end

local function discardSince(seq)
  -- a CreateFrame that failed: the client makes no frame, so drop what was half built
  for i = #WOW.all, 1, -1 do
    local o = WOW.all[i]
    local s = o.__s
    if s.id <= seq then break end
    s.dead, s.shown = true, false
    local p = s.parent
    if p then
      local list = s.region and p.__s.regions or p.__s.children
      for k, c in ipairs(list) do if c == o then table.remove(list, k) break end end
    end
    if s.name and rawget(_G, s.name) == o then rawset(_G, s.name, nil); WOW.byName[s.name] = nil end
    onUpdateFrames[o] = nil
    WOW.sizeWatch[o] = nil
    for ev in pairs(s.events) do
      local l = WOW.events[ev] or {}
      for k, f in ipairs(l) do if f == o then table.remove(l, k) break end end
    end
    table.remove(WOW.all, i)
  end
  bump()
end

function WOW.CreateFrame(typ, name, parent, template, id)
  local ctx = { anchors = {}, loads = {}, texts = {} }
  local seq = objSeq
  local ok, o = rawpcall(CreateFrameRaw, typ, name, parent, template, ctx)
  if not ok then
    discardSince(seq)
    rawerror(o, 2)
  end
  WOW.finishTemplates(ctx)
  if id then o:SetID(id) end
  return o
end

------------------------------------------------------------------------
-- Events and the layout pass
------------------------------------------------------------------------
WOW.fired = {}   -- [event] = count (what tests drove)
function WOW.fire(ev, ...)
  WOW.fired[ev] = (WOW.fired[ev] or 0) + 1
  local list = {}
  for _, f in ipairs(WOW.events[ev] or {}) do list[#list + 1] = f end
  for _, f in ipairs(list) do
    if f.__s.events[ev] then
      local fn = f.__s.scripts.OnEvent
      if fn then WOW.safecall("event " .. ev, fn, f, ev, ...) end
    end
  end
end

-- OnSizeChanged fires when a frame's resolved size changes (the client does this when it lays out the next frame)
function WOW.layoutPass()
  for _ = 1, 10 do
    local changed = false
    local list = {}
    for f in pairs(WOW.sizeWatch) do list[#list + 1] = f end
    table.sort(list, function(a, b) return a.__s.id < b.__s.id end)
    for _, f in ipairs(list) do
      local w, h = f:GetSize()
      local s = f.__s
      if s.lastW ~= w or s.lastH ~= h then
        s.lastW, s.lastH = w, h
        if (w or 0) > 0 or (h or 0) > 0 then
          changed = true
          fire(f, "OnSizeChanged", w, h)
        end
      end
    end
    if not changed then return end
  end
end
-- what the client does between frames: zero-delay timers, then layout
function WOW.settle()
  WOW.runTimers()
  WOW.layoutPass()
  WOW.runTimers()
end

------------------------------------------------------------------------
-- The rest: game APIs and Blizzard code
------------------------------------------------------------------------
dofile(HDIR .. "/wow_api.lua")
dofile(HDIR .. "/wow_blizz.lua")
return WOW
