-- Run from the addon root with Lua 5.1.
local f = assert(io.open("Widgets.lua"))
local src = f:read("*a")
f:close()
local first = assert(src:find("local function fitScale", 1, true))
local last = assert(src:find("-- A size grip", first, true))

local w, h, scale, left, top = 1900, 1000, 1, 100, 800
local events = {}
local settings = { winScale = 1 }
local parent = {GetWidth = function() return w end, GetHeight = function() return h end}
local win = {
  GetScale = function() return scale end,
  SetScale = function(_, v) scale = v end,
  GetLeft = function() return left end,
  GetTop = function() return top end,
  ClearAllPoints = function() end,
  SetPoint = function(_, _, _, _, x, y) left, top = x, y end,
  GetPoint = function() return "TOPLEFT", parent, "BOTTOMLEFT", left, top end,
}
local env = setmetatable({
  NW = { db = { settings = settings }, On = function(event, fn) events[event] = fn end },
  UIParent = parent, win = win, WIN_W = 1020, WIN_H = 622,
}, {__index = _G})
setfenv(assert(loadstring(src:sub(first, last - 1))), env)()

env.NW.SetWindowScale(1.5)
assert(scale == 1.5 and settings.winScale == 1.5)
assert(math.abs(left * scale - 100) < 0.01)
assert(math.abs(top * scale - 800) < 0.01)
local savedPos = settings.winPos
w, h = 800, 450
events.DISPLAY_SIZE_CHANGED()
assert(scale * env.WIN_W <= w and scale * env.WIN_H <= h)
assert(settings.winScale == 1.5 and settings.winPos == savedPos)
w, h = 1900, 1000
events.UI_SCALE_CHANGED()
assert(scale == 1.5)
assert(math.abs(left * scale - 100) < 0.01)
print("Window fit and preferred scale passed")
