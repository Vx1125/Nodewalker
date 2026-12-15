-- Run from the addon root with Lua 5.1.
local time = 100
local queue = {}
local function frame(text)
  local f = { text = text, scripts = {} }
  function f:SetText(s) self.text = s end
  function f:GetText() return self.text or "" end
  function f:GetName() return "Directory" end
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:Hide() if self.scripts.OnHide then self.scripts.OnHide() end end
  f.HookScript = f.SetScript
  return setmetatable(f, { __index = function() return function() end end })
end

local function client(name, modern, learns)
  local events, buttons, labels, timers = {}, {}, {}, {}
  local entry, guild = frame(), "Herbalists"
  local NW = {
    STYLE = {}, PROFS = {{ key = "tailoring", name = "Tailoring" }},
    charDB = { known = { tailoring = learns or {} } },
    On = function(ev, fn) events[ev] = fn; return true end,
    UI = {
      Panel = frame, Close = frame, EditBox = function() return entry end, Tip = function() end,
      Text = function()
        local f = frame()
        labels[#labels + 1] = f
        return f
      end,
      Button = function(_, text, _, click) buttons[text] = click; return frame(text) end,
    },
  }
  local register = function(prefix) assert(prefix == "NodewalkerGD1"); return true end
  local send = function(prefix, message, channel)
    assert(#message <= 230 and channel == "GUILD" and prefix == "NodewalkerGD1")
    queue[#queue + 1] = { prefix, message, channel, name .. "-TestRealm" }
    if modern then return 0 end
  end
  local env = setmetatable({
    GetTime = function() return time end,
    GetRealmName = function() return "Test Realm" end,
    UnitFullName = function() return name, "" end,
    IsInGuild = function() return guild ~= nil end,
    GetGuildInfo = function() return guild end,
    SlashCmdList = {}, UISpecialFrames = {},
    C_Timer = { After = function(_, f) timers[#timers + 1] = f end },
    Enum = { SendAddonMessageResult = { Success = 0 } },
  }, { __index = _G })
  if modern then env.C_ChatInfo = { RegisterAddonMessagePrefix = register, SendAddonMessage = send }
  else env.RegisterAddonMessagePrefix, env.SendAddonMessage = register, send end
  local module = assert(loadfile("Professions/GuildDirectory.lua"))
  setfenv(module, env)("Nodewalker", NW)
  env.SlashCmdList.NODEWALKERGUILD()
  return {
    events = events, buttons = buttons, timers = timers,
    look = function(query) entry:SetText(query); buttons["Search recipes"]() end,
    label = function(i) return labels[i].text end,
    swap = function(g) guild = g; events.PLAYER_GUILD_UPDATE() end,
  }
end

local a = client("Requester", true, {["Linen Bag"] = true})
local b = client("Crafter", false, {
  ["Linen Bag"] = true, ["Green Linen Bag"] = true, ["Unlearned Linen Bag"] = false, ["Unsafe|Linen Bag"] = true,
})
assert(#queue == 0, "opening a directory sends nothing")
b.events.CHAT_MSG_ADDON = b.events.CHAT_MSG_ADDON or false
a.look("Linen Bag")
assert(#queue == 1)
assert(not b.events.CHAT_MSG_ADDON, "opening a directory does not enable sharing")
b.buttons["Share this session"]()
b.events.CHAT_MSG_ADDON(queue[1][1], queue[1][2], "PARTY", queue[1][4])
assert(#queue == 1, "requests in other channels ignored")
b.events.CHAT_MSG_ADDON(unpack(queue[1]))
assert(#queue == 2 and queue[2][2]:find("\tLinen Bag$", 1) and not queue[2][2]:find("Green"))
b.events.CHAT_MSG_ADDON(unpack(queue[1]))
assert(#queue == 2, "duplicate requests rate limited")
local prefix, message = queue[2][1], queue[2][2]
a.events.CHAT_MSG_ADDON(prefix, message:gsub("^R\t%d+\t", "R\t1\t"), "GUILD", "WrongNonce-TestRealm")
a.events.CHAT_MSG_ADDON(prefix, message:gsub("Linen Bag", "Unknown"), "GUILD", "WrongRecipe-TestRealm")
a.events.CHAT_MSG_ADDON(unpack(queue[2]))
a.events.CHAT_MSG_ADDON(unpack(queue[2]))
assert(a.label(3):find("Crafter-TestRealm", 1, true))
assert(a.label(4) == "", "duplicate replies and unsolicited results ignored")
assert(a.label(2):find("1 replied", 1, true))
time = time + 12
a.timers[1]()
assert(a.label(2):find("1 matching guildmate replied", 1, true))
b.buttons["Share this session"]()
a.look("linen")
assert(#queue == 3)
b.events.CHAT_MSG_ADDON(unpack(queue[3]))
assert(#queue == 3, "stopping sharing ends replies")
b.buttons["Share this session"]()
b.swap("A different guild")
b.events.CHAT_MSG_ADDON(unpack(queue[3]))
assert(#queue == 3, "guild change revokes consent")
time = time + 12
a.events.CHAT_MSG_ADDON(unpack(queue[2]))
a.timers[2]()
assert(a.label(2):find("No matching guildmate replied", 1, true))
a.look("|bad")
assert(#queue == 3, "markup and control text cannot be sent")
print("Guild directory opt-in, lookups, rate limits, and guild changes passed")
