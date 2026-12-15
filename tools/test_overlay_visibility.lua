-- Run from the addon root with Lua 5.1. Exercise the real event and preview handlers.
local function section(path, first, last)
  local f = assert(io.open(path))
  local src = f:read("*a")
  f:close()
  local start = assert(src:find(first, 1, true))
  return src:sub(start, assert(src:find(last, start, true)) - 1)
end

local events, hooks, timers, settings = {}, {}, {}, {}
local shown, status, strata, click, message, resting, instance
local env = setmetatable({
  NW = {
    db = {settings = settings}, TRACKING_NAMES = {Herbs = true},
    On = function(k, fn) events[k] = fn end,
    Print = function(s) message = s end,
    SetLive = function() end, RecentreOverlay = function() end,
  },
  overlay = {
    SetShown = function(_, v) shown = v end, IsShown = function() return shown end,
    SetFrameStrata = function(_, v) strata = v end,
  },
  IsResting = function() return resting end,
  IsInInstance = function() return instance end,
  C_Timer = {After = function(_, fn) table.insert(timers, fn) end},
  page = {HookScript = function(_, k, fn) hooks[k] = fn end},
  UI = {
    Button = function(_, _, _, fn) click = fn return {SetText = function() end} end,
    Text = function() return {SetPoint = function() end, SetWidth = function() end,
      SetText = function(_, v) status = v end} end,
    Tip = function() end,
  },
  S = {}, COL_W = 360, place = function() end,
}, {__index = _G})
env.NW.overlay = env.overlay
local src = section("Overlay.lua", "local inCombat = false", "local slow, alphaNow")
  .. section("Overlay.lua", 'NW.On("PLAYER_REGEN_DISABLED"', "function NW.RefreshOverlayArt")
  .. section("Options.lua", "local mapPage = page", 'heading(2, "Visibility")')
setfenv(assert(loadstring(src)), env)()

local function expect(v, label)
  assert(shown == v and status == label and env.NW.OverlayShouldShow() == v, tostring(status))
end
hooks.OnShow()
expect(false, "Off")
settings.hideResting, resting = true, true
env.NW.ToggleOverlay()
expect(false, "Hidden while resting")
assert(message:find(status, 1, true))
click()
expect(true, "Preview")
settings.hideCombat = true
events.PLAYER_REGEN_DISABLED()
expect(false, "Hidden in combat")
assert(strata == "BACKGROUND" and settings.overlayShown)
events.PLAYER_REGEN_ENABLED()
expect(false, "Hidden while resting")
click()
timers[1]()
expect(true, "Preview")
hooks.OnHide()
expect(false, "Hidden while resting")
resting, settings.hideInstances, instance = false, true, true
events.ZONE_CHANGED_NEW_AREA()
expect(false, "Hidden in instance")
instance, settings.onlyTracking = false, true
env.C_Minimap = {GetNumTrackingTypes = function() return 1 end}
local function tracking(fn, v)
  env.C_Minimap.GetTrackingInfo = fn
  events.MINIMAP_UPDATE_TRACKING()
  expect(v, v and "Visible" or "Needs herb or ore tracking")
end
tracking(nil, true)
tracking(function() error("unavailable") end, true)
tracking(function() return "Herbs", 0, false end, false)
tracking(function() return "Herbs", 0, true end, true)
tracking(function() return {name = "Herbs", active = true} end, true)
env.NW.ToggleOverlay()
click()
timers[#timers]()
expect(false, "Off")
print("Overlay visibility and preview passed")
