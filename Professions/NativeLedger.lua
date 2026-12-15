local ADDON, NW = ...

------------------------------------------------------------------------
-- Enchanting > Profit: the disenchanting ledger (Professions/Ledger.lua) on top of the
-- recipe list. "Disenchanting" (every lot together), the open lot under it, older lots under
-- History. A lot's page follows it down the pipe: bought, disenchanted, materials, auctions,
-- left; its totals where the recipe page has its totals; Close lot, Rename, Delete where
-- Create sits.
------------------------------------------------------------------------
local N, LG = NW.Native, NW.Ledger
if not (N and LG and N.extensions) then return end
local S = NW.STYLE
local HEX = S.HEX
local ICON = "Interface\\Icons\\INV_Enchant_Disenchant"
local NV = {}
N.Ledger = NV
LG.UI = NV

-- money in full (gold, silver, copper), as the game's own money string: a ledger keeps every copper
local COIN = { "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:1:0|t", "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:1:0|t",
  "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:1:0|t" }
local function money(c)
  if not c then return "?" end
  c = math.floor(c + 0.5)
  local parts, v = {}, { math.floor(c / 10000), math.floor(c / 100) % 100, c % 100 }
  for i = 1, 3 do if v[i] > 0 then parts[#parts + 1] = v[i] .. COIN[i] end end
  return #parts > 0 and table.concat(parts, " ") or ("0" .. COIN[3])
end
local function signed(c)
  if c == 0 then return money(0) end -- (nothing yet is not a gain)
  if c > 0 then return HEX.green .. "+|r" .. money(c) end
  return HEX.red .. "-|r" .. money(-c)
end
local function icon(tex) return ("|T%s:16:16:0:0:64:64:5:59:5:59|t"):format(tostring(tex)) end
local function day(t) return t and date and date("%d %b", t) or "" end
local function st() return NW.db.settings end

-- unsold figures: "~" (an estimate), "+?" where a price is missing
local function approx(c, unknown)
  return ("~%s%s"):format(money(c), unknown and ("  " .. HEX.red .. "+?|r") or "")
end

-- the bottom lines, as every Profit page has them (four at most)
local function totals(s)
  local l = {}
  l[1] = ("|cffffd100Paid:|r  %s     |cffffd100Returned:|r  %s"):format(money(s.spent), money(s.net))
  l[2] = ("|cffffd100Profit so far:|r  %s"):format(signed(s.profit))
  l[3] = ("|cffffd100Unsold value:|r  %s"):format(approx(s.unsold, s.unknown))
  local m = s.margin and ("  " .. HEX.dim .. "(%s%d%%)|r"):format(s.margin > 0 and "+" or "", s.margin) or ""
  l[4] = ("|cffffd100Expected profit:|r  %s%s%s"):format(s.unknown and "~" or "", signed(s.expected), m)
  return table.concat(l, "\n")
end
NV.totals = totals

local function tipLines(tt, title, lines)
  tt:SetText(title, 1, 1, 1)
  for _, x in ipairs(lines) do
    if x[2] ~= nil then tt:AddDoubleLine(x[1], tostring(x[2]), 1, 0.82, 0, 1, 1, 1) else tt:AddLine(x[1], 1, 1, 1, true) end
  end
end

------------------------------------------------------------------------
-- The list's rows
------------------------------------------------------------------------
local function rows(key, rank, ctx)
  if key ~= "enchanting" or (ctx.search or "") ~= "" then return nil end
  -- a character without Enchanting can't disenchant: the entry stays, and says so
  if not NW.ProfSkill("enchanting") then
    return { { id = "led:all", range = icon(ICON), narrow = true, label = "Disenchanting", color = S.recipe, right = "" } }
  end
  LG.Reconcile()
  local out = {}
  local lots = LG.Lots()
  out[1] = { id = "led:all", range = icon(ICON), narrow = true, label = "Disenchanting", color = S.recipe,
    right = #lots > 0 and N.ext.signed(LG.Profit()) or "" }
  local open, closed = LG.OpenLot(), {}
  for i = #lots, 1, -1 do if lots[i].closed then closed[#closed + 1] = lots[i] end end
  local function lotRow(l, indent)
    return { id = "led:" .. l.id, lot = l.id, range = "", narrow = true, label = indent .. l.name, color = S.recipe,
      right = N.ext.signed(LG.Profit(l.id)) }
  end
  if open then out[#out + 1] = lotRow(open, "    ") end
  if #closed > 0 then
    local on = st().ledgerHistory
    out[#out + 1] = { id = "led:hist", range = icon(on and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up"),
      narrow = true, label = "    History", color = S.recipe, right = HEX.dim .. #closed .. "|r",
      onPick = function() st().ledgerHistory = not on or nil; N.Refresh() end }
    if on then for _, l in ipairs(closed) do out[#out + 1] = lotRow(l, "        ") end end
  end
  out[#out].gap = 6
  return out
end

------------------------------------------------------------------------
-- Popups: rename, delete
------------------------------------------------------------------------
local function popupBox(self) return self.EditBox or self.editBox or (self.GetEditBox and self:GetEditBox()) end
function NV.Rename(id)
  local l = LG.Lot(id)
  if not (l and l.id ~= 0 and StaticPopupDialogs and StaticPopup_Show) then return end
  local function accept(self)
    local b = popupBox(self)
    if b and LG.RenameLot(id, b:GetText()) then N.Refresh() end
  end
  StaticPopupDialogs.NODEWALKER_LOT_RENAME = {
    text = "Rename lot", button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel", hasEditBox = true, maxLetters = 40,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    OnShow = function(self)
      local b = popupBox(self)
      if b then b:SetText(l.name); b:HighlightText(); b:SetFocus() end
    end,
    OnAccept = accept,
    EditBoxOnEnterPressed = function(e) local d = e:GetParent(); accept(d); d:Hide() end,
    EditBoxOnEscapePressed = function(e) e:GetParent():Hide() end,
  }
  StaticPopup_Show("NODEWALKER_LOT_RENAME")
end
function NV.Delete(id)
  local l = LG.Lot(id)
  if not (l and l.id ~= 0) then return end
  local function go() if LG.DeleteLot(id) then N.ext.select("led:all", true) end end
  if not (StaticPopupDialogs and StaticPopup_Show) then return go() end
  StaticPopupDialogs.NODEWALKER_LOT_DELETE = {
    text = l.bagGear and #l.bagGear > 0 and "Delete %s and release its bag queue? The items stay in your bags."
      or "Delete %s?", button1 = DELETE or "Delete", button2 = CANCEL or "Cancel",
    OnAccept = function(_, data) if data then data() end end, timeout = 0, whileDead = true, hideOnEscape = true,
    showAlert = true, preferredIndex = 3 }
  StaticPopup_Show("NODEWALKER_LOT_DELETE", l.name, nil, go)
end
function NV.NewLot()
  local previous = LG.OpenLot()
  local l, why = LG.NewLot()
  if l then
    if previous and previous.bagGear and #previous.bagGear > 0 then st().ledgerHistory = true end
    N.ext.select("led:" .. l.id, true)
  elseif why then
    NW.Print(why)
  end
end

------------------------------------------------------------------------
-- Details
------------------------------------------------------------------------
-- a material: count received (expected in grey), its value at today's price
local function matRow(e)
  local name = NW.ItemName(e.id) or ("Item " .. e.id)
  local exp = e.exp > 0 and (HEX.dim .. " (~%d)|r"):format(e.exp) or ""
  return { item = { e.id }, text = ("%d %s%s"):format(e.got, name, exp),
    info = e.value and money(e.value) or (HEX.dim .. "?|r"),
    tip = function(tt)
      local l = { { "Received", e.got } }
      if e.exp > 0 then l[#l + 1] = { "Expected", "~" .. e.exp } end
      l[#l + 1] = { "Price each", e.price and money(e.price) or "?" }
      if e.posted > 0 then l[#l + 1] = { "Posted", e.posted } end
      if e.sold > 0 then l[#l + 1] = { "Sold", e.sold } end
      if e.onAH > 0 then l[#l + 1] = { "On auction", e.onAH } end
      if e.out > 0 then l[#l + 1] = { "In the mail", e.out } end
      if e.inBags > 0 then l[#l + 1] = { "In bags", e.inBags } end
      if e.used > 0 then l[#l + 1] = { "Used or moved", e.used } end
      tipLines(tt, name, l)
    end }
end

-- "n  ·  money", or just n when there's no money in it
local function countMoney(n, c, pre) return c ~= 0 and ("%s%d  ·  %s"):format(pre or "", n, money(c)) or ((pre or "") .. n) end

-- the pipeline, stage by stage (rows that would only say 0 are left out)
local function pipeline(R, s, what)
  if what ~= "untracked" and (s.bought > 0 or s.added == 0) then
    R[#R + 1] = { head = "Bought" }
    R[#R + 1] = { "Items", countMoney(s.bought, s.paid) }
    if s.bought > 1 then R[#R + 1] = { "Average", money(s.avg) } end
    R[#R + 1] = "gap"
  end
  if s.added > 0 then
    R[#R + 1] = { "Added from bags", tostring(s.added) }
    R[#R + 1] = "gap"
  end
  R[#R + 1] = { head = "Disenchanted" }
  local done = ("%d of %d"):format(s.de, s.de + s.gearLeft)
  if s.deCost > 0 then done = done .. "  ·  " .. money(s.deCost) end
  R[#R + 1] = { "Done", what == "untracked" and tostring(s.de) or done,
    tip = s.de > 0 and what ~= "untracked" and function(tt)
      tipLines(tt, "Disenchanted", { { "Done", s.de }, { "Left", s.gearLeft }, { "Cost of the ones done", money(s.deCost) } })
    end or nil }
  if s.miss > 0 then
    R[#R + 1] = { "Not seen", HEX.yellow .. s.miss .. "|r",
      tip = function(tt) tipLines(tt, "Not seen", { { "Disenchants whose loot Nodewalker didn't see." } }) end }
  end
  local got = 0
  for _, e in ipairs(s.mats) do got = got + e.got end
  if got > 0 then
    R[#R + 1] = "gap"
    R[#R + 1] = { head = "Materials" }
    for _, e in ipairs(s.mats) do if e.got > 0 then R[#R + 1] = matRow(e) end end
  end
  R[#R + 1] = "gap"
  R[#R + 1] = { head = "Auctions" }
  R[#R + 1] = { "Posted", countMoney(s.posted, s.postVal) }
  if s.posted > 0 or s.soldN > 0 then
    R[#R + 1] = { "Deposits", money(s.dep) }
    if s.onAH > 0 then R[#R + 1] = { "On auction", tostring(s.onAH) } end
    R[#R + 1] = { "Sold", countMoney(s.soldN, s.gross, s.est > 0 and "~" or nil),
      tip = s.est > 0 and function(tt) tipLines(tt, "Sold", { { ("%d estimated from the sale message: no invoice on this client."):format(s.est) } }) end or nil }
    if s.soldN > 0 then
      R[#R + 1] = { "Auction cut", money(s.cut) }
      if s.depBack > 0 then R[#R + 1] = { "Deposits back", money(s.depBack) } end
      R[#R + 1] = { "Received", money(s.net) }
    end
    if s.ret > 0 then R[#R + 1] = { "Expired", tostring(s.ret) } end
    if s.out > 0 then R[#R + 1] = { "In the mail", tostring(s.out) } end
  end
  R[#R + 1] = "gap"
  R[#R + 1] = { head = "Left" }
  R[#R + 1] = { "In bags", s.inBags > 0 and ("%d  ·  %s"):format(s.inBags, approx(s.inBagsVal, false)) or "0" }
  if what ~= "untracked" then
    R[#R + 1] = { "Not disenchanted", s.gearLeft > 0 and ("%d  ·  %s"):format(s.gearLeft, approx(s.gearVal, false)) or "0" }
  end
  if s.used > 0 then
    R[#R + 1] = { "Used or moved", HEX.yellow .. s.used .. "|r",
      tip = function(tt) tipLines(tt, "Used or moved", { { "Materials no longer in your bags or bank that weren't posted: crafted, mailed or sold elsewhere." } }) end }
  end
end

local function lotSub(l)
  if l.closed then
    local state = l.bagGear and #l.bagGear > 0 and "Paused" or "Closed"
    return ("%s %s  ·  from %s"):format(state, day(l.closed), day(l.t))
  end
  return ("Open  ·  from %s"):format(day(l.t))
end

local function lotDetail(id)
  local l = LG.Lot(id)
  if not l or l.id == 0 then return nil end
  local s = LG.Summary(id)
  local d = { icon = ICON, title = l.name, sub = lotSub(l), head = "", rows = {}, sum = totals(s) }
  local queued = #(l.bagGear or {})
  if not l.closed then
    d.rows[#d.rows + 1] = { "Bag queue", queued .. " queued", click = NV.Bags,
      tip = function(tt)
        tipLines(tt, "Manage items from your bags", { { "Add gear you found or remove it from this lot." } })
      end }
    d.rows[#d.rows + 1] = "gap"
  elseif queued > 0 then
    d.rows[#d.rows + 1] = { "Saved bag queue", queued .. " queued",
      tip = function(tt) tipLines(tt, "Saved bag queue", { { "Resume this lot to disenchant its queued gear. Your current lot will keep its queue too." } }) end }
    d.rows[#d.rows + 1] = "gap"
  end
  pipeline(d.rows, s, "lot")
  -- Where Create sits: Disenchant, one bought item per click (the game needs your click for each).
  -- Then Close lot and Items (the list of what the lot bought, with Rename and Delete).
  local _, _, _, left = LG.NextGear(id)
  left = left or 0
  if not l.closed then
    d.b1 = { left > 0 and ("%s [%d]"):format(LG.DisenchantName(), left) or LG.DisenchantName(), left > 0 and function() end or nil }
    d.b2 = { queued > 0 and "Pause lot" or "Close lot", function()
      if queued > 0 then st().ledgerHistory = true end
      LG.CloseLot(id)
      N.Refresh()
    end }
  elseif queued > 0 then
    d.b1 = { "Resume lot", function()
      if LG.ResumeLot(id) then N.ext.select("led:" .. id, true) end
    end }
    d.b2 = { DELETE or "Delete", function() NV.Delete(id) end }
  else
    d.b1 = { DELETE or "Delete", function() NV.Delete(id) end }
  end
  d.rows[#d.rows + 1] = { button = { ITEMS or "Items", function() NV.Items(id) end } }
  NV.PlaceDisenchant(not l.closed and left > 0 and id or nil)
  if NV.win and NV.win:IsShown() then NV.Items(id, true) end
  return d
end

local function allDetail()
  local s = LG.Summary()
  local lots = LG.Lots()
  local d = { icon = ICON, title = "Disenchanting", head = "", rows = {}, sum = #lots > 0 and totals(s) or "",
    sub = #lots == 0 and "No lots yet" or (("%d lot%s  ·  %d open"):format(#lots, #lots == 1 and "" or "s", s.open)) }
  local R = d.rows
  if not NW.ProfSkill("enchanting") then
    d.sub = "Needs Enchanting"
    d.sum = ""
    R[#R + 1] = { "Tracked on the character that disenchants." }
    R[#R + 1] = { "Open this tab on your enchanter." }
  elseif #lots == 0 then
    R[#R + 1] = { "Add gear from your bags or buy gear on the auction house to start a lot." }
  else
    local open, savedCount = LG.OpenLot(), 0
    for _, l in ipairs(lots) do
      if l.closed then savedCount = savedCount + #(l.bagGear or {}) end
    end
    R[#R + 1] = { head = "Disenchant queue" }
    if open then
      local _, _, _, ready = LG.NextGear(open.id)
      R[#R + 1] = { "Ready in bags", tostring(ready or 0),
        click = function() N.ext.select("led:" .. open.id, true) end }
    else
      R[#R + 1] = { "No active lot" }
    end
    if savedCount > 0 then R[#R + 1] = { "Saved in paused lots", tostring(savedCount) } end
    R[#R + 1] = "gap"
    R[#R + 1] = { head = "All lots" }
    if s.bought > 0 or s.added == 0 then R[#R + 1] = { "Bought", countMoney(s.bought, s.paid) } end
    if s.added > 0 then R[#R + 1] = { "Added from bags", tostring(s.added) } end
    R[#R + 1] = { "Disenchanted", ("%d of %d"):format(s.de, s.de + s.gearLeft) }
    R[#R + 1] = { "Sold", countMoney(s.soldN, s.gross, s.est > 0 and "~" or nil) }
    R[#R + 1] = "gap"
    R[#R + 1] = { head = "Lots" }
    for i = #lots, 1, -1 do
      local l = lots[i]
      R[#R + 1] = { l.name, signed(LG.Profit(l.id)), click = function()
          -- (an older lot: History opens to show it)
          if l.closed then st().ledgerHistory = true end
          N.ext.select("led:" .. l.id, true)
        end,
        tip = function(tt)
          local ls = LG.Summary(l.id)
          tipLines(tt, l.name, { { lotSub(l) }, { "Paid", money(ls.spent) }, { "Returned", money(ls.net) },
            { "Expected profit", (ls.unknown and "~" or "") .. signed(ls.expected) } })
        end }
    end
  end
  -- what no lot accounts for
  local u = LG.Summary(0)
  local anyU = u.bought + u.de + u.soldN + u.inBags + u.onAH + u.used + u.ret
  if anyU > 0 then
    R[#R + 1] = "gap"
    R[#R + 1] = { head = "Untracked" }
    if u.bought > 0 then R[#R + 1] = { "Bought outside a lot", countMoney(u.bought, u.paid) } end
    if u.de > 0 then R[#R + 1] = { "Disenchanted", tostring(u.de) } end
    if u.inBags > 0 then R[#R + 1] = { "In bags", ("%d  ·  %s"):format(u.inBags, approx(u.inBagsVal, u.unknown)) } end
    if u.onAH > 0 then R[#R + 1] = { "On auction", tostring(u.onAH) } end
    if u.soldN > 0 then R[#R + 1] = { "Sold", (u.est > 0 and "~" or "") .. countMoney(u.soldN, u.net) } end
    if u.ret > 0 then R[#R + 1] = { "Expired", tostring(u.ret) } end
    if u.used > 0 then R[#R + 1] = { "Used or moved", tostring(u.used) } end
  end
  -- the auction house and the mailbox, where they disagree with what was seen
  for _, n in ipairs(LG.Notes()) do
    if n[1] == "mail" then R[#R + 1] = { "Sold, mail not taken", HEX.yellow .. n[2] .. "|r" }
    elseif n[1] == "owned" then
      R[#R + 1] = { "Up, not tracked", HEX.yellow .. n[2] .. "|r",
        tip = function(tt) tipLines(tt, "Up, not tracked", { { "On the auction house beyond what Nodewalker saw you post." } }) end }
    end
  end
  local miss = LG.Missing()
  if #miss > 0 then
    R[#R + 1] = "gap"
    R[#R + 1] = { HEX.dim .. "Not tracked here: " .. table.concat(miss, ", ") .. "|r" }
  end
  if NW.ProfSkill("enchanting") then
    d.b1 = { "Add from bags", NV.Bags }
    d.b2 = { "New lot", NV.NewLot }
  end
  return d
end

------------------------------------------------------------------------
-- Disenchant: the game only casts from your own click on a secure button, so one sits exactly
-- over the page's button and is aimed at the lot's next item just before each click.
------------------------------------------------------------------------
local deBtn
local placement = 0
local function hideDE()
  placement = placement + 1
  if deBtn and deBtn:IsShown() and not (InCombatLockdown and InCombatLockdown()) then deBtn:Hide() end
end
N.ext.onRender = hideDE
function NV.PlaceDisenchant(lotID)
  if not lotID then return hideDE() end
  -- (after the page has laid its buttons out)
  placement = placement + 1
  local request = placement
  C_Timer.After(0, function()
    if placement ~= request then return end
    if InCombatLockdown and InCombatLockdown() then return end
    local slot = N.ext.W and N.ext.W.map
    if not (slot and slot:IsShown()) then return end
    if not deBtn then
      local ok, b = pcall(CreateFrame, "Button", "NodewalkerDisenchantButton", slot, "SecureActionButtonTemplate")
      if not ok or not b then return end
      deBtn = b
      b:SetAllPoints(slot)
      b:SetFrameLevel(slot:GetFrameLevel() + 5)
      b:RegisterForClicks("AnyUp", "AnyDown")
      b:SetAttribute("type", "spell")
      local hl = b:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(1, 1, 1, 0.08)
      b:SetScript("PreClick", function(self)
        if InCombatLockdown and InCombatLockdown() then return end
        local bag, bslot, link, _, guid = LG.NextGear(self.lot)
        LG.MarkDisenchantTarget(link, guid, self.lot)
        self:SetAttribute("type", bag and bslot and "spell" or nil)
        self:SetAttribute("spell", bag and LG.DisenchantName() or nil)
        self:SetAttribute("target-bag", bag)
        self:SetAttribute("target-slot", bslot)
      end)
      b:SetScript("OnEnter", function(self)
        local _, _, link = LG.NextGear(self.lot)
        if not link then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(link)
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
      -- never clickable in a fight (it couldn't be re-aimed there)
      NW.On("PLAYER_REGEN_DISABLED", function() if deBtn then deBtn:Hide() end end)
    end
    deBtn.lot = lotID
    deBtn:Show()
  end)
end

------------------------------------------------------------------------
-- Items: what the lot bought, in a window beside the Professions window
------------------------------------------------------------------------
local UI = NW.UI
local bagWindow
local function drawBags(message)
  local win = bagWindow
  local items, unavailable = LG.BagCandidates()
  local lot = LG.OpenLot()
  local count = lot and #(lot.bagGear or {}) or 0
  win.sub:SetText(lot and ("%s  ·  %d queued"):format(lot.name, count) or "Selecting gear starts a lot.")
  win.note:SetText(message or (unavailable and "Some gear could not be identified by the client." or
    (#items == 0 and "No eligible gear to add. Auction purchases appear in the lot automatically." or
      "Choose gear to queue at zero purchase cost. Disenchant still takes your click.")))
  for i, item in ipairs(items) do
    local row = win.rows[i]
    if not row then
      row = CreateFrame("Button", nil, win.child)
      row:SetSize(386, 28)
      row:SetPoint("TOPLEFT", 0, -(i - 1) * 28)
      row.tex = row:CreateTexture(nil, "ARTWORK")
      row.tex:SetSize(20, 20)
      row.tex:SetPoint("LEFT", 2, 0)
      row.label = UI.Text(row, 12, S.text)
      row.label:SetPoint("LEFT", row.tex, "RIGHT", 7, 0)
      row.label:SetWidth(263)
      row.label:SetWordWrap(false)
      row.action = UI.Button(row, "Add", 84, function()
        local pick = row.item
        local wasOpen = LG.OpenLot()
        local updated, why
        if pick.queued then
          updated = LG.RemoveBagItem(pick.guid)
        else
          updated, why = LG.QueueBagItem(pick.bag, pick.slot, pick.guid)
        end
        if updated and not wasOpen then N.ext.select("led:" .. updated.id, true) end
        drawBags(not updated and (why or "That item could not be updated. The list has been refreshed.") or nil)
      end, 22)
      row.action:SetPoint("RIGHT")
      row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.item.link)
        if self.item.missing then GameTooltip:AddLine("Queued gear outside your bags.", 1, 0.82, 0) end
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", function() GameTooltip:Hide() end)
      win.rows[i] = row
    end
    row.item = item
    row.tex:SetTexture(NW.ItemIcon(item.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
    row.tex:SetDesaturated(item.missing or false)
    local name = item.link:match("%[(.-)%]") or NW.ItemName(item.id) or ("Item " .. item.id)
    row.label:SetText(name .. (item.missing and " (away)" or ""))
    row.action:SetText(item.queued and "Remove" or "Add")
    row:Show()
  end
  for i = #items + 1, #win.rows do win.rows[i]:Hide() end
  win.child:SetHeight(math.max(1, #items * 28))
  win.sf:SetVerticalScroll(math.min(win.sf:GetVerticalScroll(), math.max(0, win.child:GetHeight() - win.sf:GetHeight())))
end

function NV.Bags()
  if not LG.Active() then return end
  if not bagWindow then
    local win = UI.Panel("NodewalkerDisenchantBags", ProfessionsFrame or UIParent, 444, 392)
    bagWindow = win
    win:SetPoint("CENTER")
    win:SetClampedToScreen(true)
    win:SetFrameStrata("DIALOG")
    win:EnableMouse(true)
    if UISpecialFrames then table.insert(UISpecialFrames, win:GetName()) end
    local close = UI.Close(win, function() win:Hide() end)
    close:SetPoint("TOPRIGHT", -6, -6)
    local title = UI.Text(win, 15, S.gold)
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Disenchant bag gear")
    win.sub = UI.Text(win, 12, S.text)
    win.sub:SetPoint("TOPLEFT", 16, -39)
    win.sub:SetWidth(400)
    win.note = UI.Text(win, 12, S.dim)
    win.note:SetPoint("TOPLEFT", 16, -59)
    win.note:SetWidth(400)
    local sf = CreateFrame("ScrollFrame", nil, win)
    sf:SetPoint("TOPLEFT", 16, -103)
    sf:SetPoint("BOTTOMRIGHT", -30, 18)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(386, 1)
    sf:SetScrollChild(child)
    UI.ScrollBar(sf, 6)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, delta)
      local max = math.max(0, child:GetHeight() - self:GetHeight())
      self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 56)))
    end)
    win.sf, win.child, win.rows = sf, child, {}
  end
  bagWindow:Show()
  drawBags()
end

local function refreshBagWindow()
  if bagWindow and bagWindow:IsVisible() then drawBags() end
end
NW.On("BAG_UPDATE_DELAYED", refreshBagWindow)
NW.On("GET_ITEM_INFO_RECEIVED", refreshBagWindow)

function NV.Items(lotID, keepOpen)
  local l = LG.Lot(lotID)
  if not l or not UI then return end
  local win = NV.win
  if not win then
    win = UI.Panel("NodewalkerLotItems", ProfessionsFrame or UIParent, 310, 430)
    NV.win = win
    win:SetPoint("TOPLEFT", ProfessionsFrame or UIParent, "TOPRIGHT", 64, -18)
    win:SetFrameStrata("HIGH")
    -- (the dialog art is see-through: a solid back so the world's text doesn't read through the list)
    local back = win:CreateTexture(nil, "BACKGROUND", nil, -8)
    back:SetPoint("TOPLEFT", 6, -6)
    back:SetPoint("BOTTOMRIGHT", -6, 6)
    back:SetColorTexture(0.04, 0.04, 0.04, 1)
    win:EnableMouse(true)
    win.title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    win.title:SetPoint("TOPLEFT", 18, -16)
    win.title:SetPoint("RIGHT", -40, 0)
    win.title:SetJustifyH("LEFT")
    win.title:SetWordWrap(false)
    win.sub = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    win.sub:SetPoint("TOPLEFT", win.title, "BOTTOMLEFT", 0, -4)
    local close = UI.Close(win, function() win:Hide() end)
    close:SetPoint("TOPRIGHT", -6, -6)
    local sf = CreateFrame("ScrollFrame", nil, win)
    sf:SetPoint("TOPLEFT", 16, -54)
    sf:SetPoint("BOTTOMRIGHT", -30, 46)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(260, 1)
    sf:SetScrollChild(child)
    local bar = UI.ScrollBar(sf, 6)
    if bar and bar.SetHideIfUnscrollable then bar:SetHideIfUnscrollable(true) end
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, dlt)
      local max = math.max(0, child:GetHeight() - self:GetHeight())
      self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - dlt * 40)))
    end)
    win.sf, win.child, win.rows = sf, child, {}
    win.rename = UI.Button(win, "Rename", 100, function() NV.Rename(win.lot) end)
    win.rename:SetPoint("BOTTOMLEFT", 16, 14)
    win.delete = UI.Button(win, DELETE or "Delete", 100, function() NV.Delete(win.lot); win:Hide() end)
    win.delete:SetPoint("BOTTOMRIGHT", -16, 14)
  elseif win:IsShown() and win.lot == lotID and not keepOpen then
    win:Hide()
    return
  end
  win.lot = lotID
  local buys = LG.Buys(lotID)
  local done = 0
  for _, b in ipairs(buys) do if b[3] then done = done + 1 end end
  win.title:SetText(l.name)
  win.sub:SetText(("%d bought  ·  %d disenchanted"):format(l.bought or #buys, done))
  for i, b in ipairs(buys) do
    local r = win.rows[i]
    if not r then
      r = CreateFrame("Button", nil, win.child)
      r:SetSize(260, 20)
      r:SetPoint("TOPLEFT", 0, -(i - 1) * 20)
      r.icon = r:CreateTexture(nil, "ARTWORK")
      r.icon:SetSize(16, 16)
      r.icon:SetPoint("LEFT", 0, 0)
      r.price = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      r.price:SetPoint("RIGHT", 0, 0)
      r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
      r.name:SetPoint("RIGHT", r.price, "LEFT", -6, 0)
      r.name:SetJustifyH("LEFT")
      r.name:SetWordWrap(false)
      r:SetScript("OnEnter", function(self)
        if not self.id then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. self.id)
        if self.done then GameTooltip:AddLine("Disenchanted", 0.5, 0.5, 0.5) end
        GameTooltip:Show()
      end)
      r:SetScript("OnLeave", function() GameTooltip:Hide() end)
      win.rows[i] = r
    end
    local id = b[1]
    r.id, r.done = id, b[3]
    r.icon:SetTexture(NW.ItemIcon(id) or "Interface\\Icons\\INV_Misc_QuestionMark")
    r.icon:SetDesaturated(b[3] and true or false)
    local q = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
    local c = not b[3] and q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    r.name:SetText(NW.ItemName(id) or ("item " .. id))
    if c then r.name:SetTextColor(c.r, c.g, c.b) else r.name:SetTextColor(0.5, 0.5, 0.5) end
    r.price:SetText(money(b[2]))
    r:Show()
  end
  for i = #buys + 1, #win.rows do win.rows[i]:Hide() end
  win.child:SetHeight(math.max(1, #buys * 20))
  win:Show()
end

------------------------------------------------------------------------
-- The auction house: one button that puts the next disenchanting material from the bags on the
-- game's own Sell tab, all of it, at the game's suggested price. Post stays the player's click.
------------------------------------------------------------------------
local sellBtn, lastMat
local function sellLabel()
  if not sellBtn then return end
  local _, _, _, kinds = LG.NextMat(lastMat)
  kinds = kinds or 0
  sellBtn:SetText(kinds > 0 and ("Sell materials [%d]"):format(kinds) or "Sell materials")
  sellBtn:SetEnabled(kinds > 0)
end
function NV.SellNext()
  local AH = AuctionHouseFrame
  local bag, slot, id = LG.NextMat(lastMat)
  if not (AH and AH.SetPostItem and bag and ItemLocation) then return end
  lastMat = id
  local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
  local ok = pcall(AH.SetPostItem, AH, loc)
  if not ok then return end
  C_Timer.After(0, function()
    local f = AH.CommoditiesSellFrame
    if f and f:IsShown() and f.SetToMaxQuantity then pcall(f.SetToMaxQuantity, f) end
    sellLabel()
  end)
end
local function placeSell()
  local AH = AuctionHouseFrame
  if not (AH and LG.Active()) then return end
  if not sellBtn then
    sellBtn = UI.Button(AH, "Sell materials", 150, function() NV.SellNext() end, 22)
    sellBtn:SetPoint("TOPRIGHT", AH, "TOPRIGHT", -28, -1)
    -- (the window's border art is a frame at level 500 that covers the title bar; its close button is 510)
    sellBtn:SetFrameLevel(510)
    NV.sellBtn = sellBtn
  end
  lastMat = nil
  sellBtn:Show()
  sellLabel()
end
NW.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(0, placeSell) end)
NW.On("BAG_UPDATE_DELAYED", function() if sellBtn and sellBtn:IsVisible() then sellLabel() end end)

local function detail(key, rank, row)
  if row.id == "led:all" then NV.PlaceDisenchant(nil) return allDetail() end
  if row.lot then return lotDetail(row.lot) end
end

N.extensions.profit = N.extensions.profit or {}
table.insert(N.extensions.profit, { rows = rows, detail = detail })

-- a purchase, a disenchant, a sale: the page follows (one redraw for a burst)
LG.onChange = function()
  if N.Later then N.Later() end
  if bagWindow and bagWindow:IsVisible() then C_Timer.After(0, refreshBagWindow) end
end
