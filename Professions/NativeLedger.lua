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
  if c >= 0 then return HEX.green .. "+|r" .. money(c) end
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
    text = "Delete %s?", button1 = DELETE or "Delete", button2 = CANCEL or "Cancel",
    OnAccept = function(_, data) if data then data() end end, timeout = 0, whileDead = true, hideOnEscape = true,
    showAlert = true, preferredIndex = 3 }
  StaticPopup_Show("NODEWALKER_LOT_DELETE", l.name, nil, go)
end
function NV.NewLot()
  local l = LG.NewLot()
  if l then N.ext.select("led:" .. l.id, true) end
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
  if what ~= "untracked" then
    R[#R + 1] = { head = "Bought" }
    R[#R + 1] = { "Items", countMoney(s.bought, s.paid) }
    if s.bought > 1 then R[#R + 1] = { "Average", money(s.avg) } end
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
  if l.closed then return ("Closed %s  ·  from %s"):format(day(l.closed), day(l.t)) end
  return ("Open  ·  from %s"):format(day(l.t))
end

local function lotDetail(id)
  local l = LG.Lot(id)
  if not l or l.id == 0 then return nil end
  local s = LG.Summary(id)
  local d = { icon = ICON, title = l.name, sub = lotSub(l), head = "", rows = {}, sum = totals(s) }
  pipeline(d.rows, s, "lot")
  d.b1 = not l.closed and { "Close lot", function() LG.CloseLot(id); N.Refresh() end } or nil
  d.b2 = { "Rename", function() NV.Rename(id) end }
  d.rows[#d.rows + 1] = { button = { DELETE or "Delete", function() NV.Delete(id) end } }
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
    R[#R + 1] = { "Gear you buy on the auction house starts a lot." }
  else
    R[#R + 1] = { head = "All lots" }
    R[#R + 1] = { "Bought", countMoney(s.bought, s.paid) }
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
  local anyU = u.de + u.soldN + u.inBags + u.onAH + u.used + u.ret
  if anyU > 0 then
    R[#R + 1] = "gap"
    R[#R + 1] = { head = "Untracked" }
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
  if NW.ProfSkill("enchanting") then d.b1 = { "New lot", NV.NewLot } end
  return d
end

local function detail(key, rank, row)
  if row.id == "led:all" then return allDetail() end
  if row.lot then return lotDetail(row.lot) end
end

N.extensions.profit = N.extensions.profit or {}
table.insert(N.extensions.profit, { rows = rows, detail = detail })

-- a purchase, a disenchant, a sale: the page follows (one redraw for a burst)
LG.onChange = function() if N.Later then N.Later() end end
