local _, NW = ...

-- Requests and replies use the server's guild channel. A reply shares only one
-- matched recipe with the guild, and only after the crafter enables sharing.
local PREFIX = "NodewalkerGD1"
local REPLY_WINDOW = 12
local MAX_RESULTS = 60
local sharing, registered, listening, guild, pending
local lastQuery, lastReply = -math.huge, -math.huge
local recent = {}
local refresh
local function now() return GetTime() end

local function clean(value, limit)
  return type(value) == "string" and #value > 0 and #value <= limit and not value:find("[|%c]")
end

local function currentGuild()
  local key
  if IsInGuild and IsInGuild() and GetGuildInfo then
    local name, _, _, realm = GetGuildInfo("player")
    if name then key = name .. "-" .. (realm or "") end
  end
  if guild ~= key then
    guild, sharing, pending = key, false, nil
    lastQuery, lastReply, recent = -math.huge, -math.huge, {}
    if refresh then refresh() end
  end
  return key
end

local function send(message)
  local api = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
  if not api then return false end
  local ok, result = pcall(api, PREFIX, message, "GUILD")
  if not ok or result == false then return false end
  local status = Enum and Enum.SendAddonMessageResult
  return not status or type(result) ~= "number" or result == status.Success
end

local function profName(key)
  for _, prof in ipairs(NW.PROFS) do
    if prof.key == key then return prof.name end
  end
end

local function matchRecipe(query)
  local known = NW.charDB and NW.charDB.known
  local bestName, bestProf, exact
  for _, prof in ipairs(NW.PROFS) do
    for name, learned in pairs(known and known[prof.key] or {}) do
      if learned == true and clean(name, 120) and #prof.key <= 20 then
        local lower = name:lower()
        if lower == query then
          if not exact or name < bestName then bestName, bestProf, exact = name, prof.key, true end
        elseif not exact and lower:find(query, 1, true) and (not bestName or name < bestName) then
          bestName, bestProf = name, prof.key
        end
      end
    end
  end
  return bestName, bestProf
end

local function fromSelf(sender)
  local name, realm
  if UnitFullName then name, realm = UnitFullName("player") end
  if not name and UnitName then name = UnitName("player") end
  if not name then return false end
  if sender == name then return true end
  if not realm or realm == "" then realm = (GetRealmName and GetRealmName()) or "" end
  return sender == name .. "-" .. realm:gsub("%s+", "")
end

local function receive(prefix, message, channel, sender)
  if NW.Readable and not (NW.Readable(prefix) and NW.Readable(message)
      and NW.Readable(channel) and NW.Readable(sender)) then return end
  if prefix ~= PREFIX or channel ~= "GUILD" or type(message) ~= "string" or #message > 230
      or not clean(sender, 100) or fromSelf(sender) or not currentGuild() then return end
  local op, id, body = message:match("^([QR])\t(%d+)\t(.+)$")
  if not id or #id > 10 then return end
  local t = now()
  if op == "Q" then
    if not sharing or not clean(body, 96) or #body < 3 or t - lastReply < 2 then return end
    for who, at in pairs(recent) do if t - at >= 12 then recent[who] = nil end end
    if recent[sender] then return end
    local name, prof = matchRecipe(body:lower())
    recent[sender], lastReply = t, t
    if name then send("R\t" .. id .. "\t" .. prof .. "\t" .. name) end
  elseif pending and pending.id == id and t < pending.expires
      and #pending.results < MAX_RESULTS and not pending.seen[sender] then
    local prof, name = body:match("^([a-z]+)\t(.+)$")
    local label = prof and profName(prof)
    if not label or not clean(name, 120) or not name:lower():find(pending.query, 1, true) then return end
    pending.seen[sender] = true
    pending.results[#pending.results + 1] = { sender = sender, prof = label, name = name }
    if refresh then refresh() end
  end
end

local function available()
  if not currentGuild() then return false, "Join a guild to find guild crafters." end
  if registered then return true end
  local register = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
  local transmit = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
  if not register or not transmit then return false, "Guild recipe lookup is unavailable on this client." end
  local ok, result = pcall(register, PREFIX)
  if not ok or result == false then return false, "Guild recipe messaging could not be enabled." end
  if not listening then listening = NW.On("CHAT_MSG_ADDON", receive) end
  if not listening then return false, "Guild recipe messaging is unavailable on this client." end
  registered = true
  return true
end

local window, entry, status, share, prevPage, nextPage, pageLabel
local rows, page = {}, 1
local function search()
  local q = entry:GetText():match("^%s*(.-)%s*$"):lower()
  if not clean(q, 96) or #q < 3 then status:SetText("Enter 3 to 96 bytes of plain recipe text.") return end
  local ok, why = available()
  if not ok then status:SetText(why) return end
  local t = now()
  if t - lastQuery < REPLY_WINDOW then status:SetText("Wait for the active search to finish.") return end
  local query = {
    id = tostring(math.random(1, 2147483646)), query = q, expires = t + REPLY_WINDOW,
    results = {}, seen = {},
  }
  pending, page = query, 1
  if not send("Q\t" .. query.id .. "\t" .. q) then
    pending = nil
    refresh()
    status:SetText("Guild search could not be sent.")
    return
  end
  lastQuery = t
  entry:ClearFocus()
  refresh()
  C_Timer.After(REPLY_WINDOW, function() if pending == query then refresh() end end)
end

refresh = function()
  if not window then return end
  share:SetText(sharing and "Stop sharing" or "Share this session")
  local results = pending and pending.results or {}
  local pages = math.max(1, math.ceil(#results / #rows))
  page = math.min(page, pages)
  prevPage:SetEnabled(page > 1)
  nextPage:SetEnabled(page < pages)
  pageLabel:SetText(("%d / %d"):format(page, pages))
  for i, row in ipairs(rows) do
    local hit = results[(page - 1) * #rows + i]
    row:SetText(hit and ("%s  ·  %s (%s)"):format(hit.sender, hit.name, hit.prof) or "")
  end
  local message = "Search recipes learned by guildmates who are online and sharing."
  if pending then
    if now() < pending.expires then
      message = ("Waiting for guildmates… %d replied."):format(#results)
    elseif #results == 0 then
      message = "No matching guildmate replied. Offline members cannot answer."
    else
      message = ("%d matching guildmate%s replied."):format(#results, #results == 1 and "" or "s")
    end
  end
  status:SetText(message)
end

local function toggleShare()
  if sharing then
    sharing = false
    refresh()
    return
  end
  local ok, why = available()
  if not ok then status:SetText(why) return end
  sharing = true
  refresh()
  status:SetText("Sharing is on for this login.")
end

function NW.OpenGuildDirectory(query)
  if not window then
    local UI = NW.UI
    window = UI.Panel("NodewalkerGuildDirectory", UIParent, 500, 356)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    table.insert(UISpecialFrames, window:GetName())
    local close = UI.Close(window, function() window:Hide() end)
    close:SetPoint("TOPRIGHT", -5, -5)

    local title = UI.Text(window, 15, NW.STYLE.gold)
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Guild crafters")
    entry = UI.EditBox(window, 343, 26, true)
    entry:SetPoint("TOPLEFT", 16, -48)
    entry:SetMaxLetters(96)
    entry:SetScript("OnEnterPressed", search)
    entry:SetScript("OnEscapePressed", function() window:Hide() end)
    local button = UI.Button(window, "Search recipes", 113, search, 26, "primary")
    button:SetPoint("LEFT", entry, "RIGHT", 8, 0)
    status = UI.Text(window, 12, NW.STYLE.dim)
    status:SetPoint("TOPLEFT", 16, -84)
    status:SetWidth(468)
    for i = 1, 6 do
      local row = UI.Text(window, 12)
      row:SetPoint("TOPLEFT", 16, -124 - (i - 1) * 20)
      row:SetWidth(468)
      row:SetWordWrap(false)
      rows[i] = row
    end
    prevPage = UI.Button(window, "Previous", 74, function() page = page - 1; refresh() end, 22)
    prevPage:SetPoint("TOPLEFT", 16, -246)
    pageLabel = UI.Text(window, 12, NW.STYLE.dim)
    pageLabel:SetPoint("LEFT", prevPage, "RIGHT", 10, 0)
    nextPage = UI.Button(window, "Next", 74, function() page = page + 1; refresh() end, 22)
    nextPage:SetPoint("TOPLEFT", 151, -246)

    local privacy = UI.Text(window, 12, NW.STYLE.dim)
    privacy:SetPoint("TOPLEFT", 16, -282)
    privacy:SetWidth(468)
    privacy:SetText("Sharing lets guildmates search your learned recipes. Each reply shares one matched recipe and your character name with your guild.")
    share = UI.Button(window, "Share this session", 142, toggleShare, 22)
    share:SetPoint("BOTTOMLEFT", 16, 13)
    UI.Tip(share, "Recipe sharing", "Off by default. Sharing stays active until you turn it off, change guilds, or log out. Other character data stays local.")
    window:HookScript("OnHide", function() entry:ClearFocus() end)
  end
  currentGuild()
  refresh()
  window:Show()
  if clean(query, 96) then entry:SetText(query) end
  entry:SetFocus()
end

NW.On("PLAYER_GUILD_UPDATE", currentGuild)
SLASH_NODEWALKERGUILD1 = "/nwguild"
SlashCmdList.NODEWALKERGUILD = NW.OpenGuildDirectory
