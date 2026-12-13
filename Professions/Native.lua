local ADDON, NW = ...

------------------------------------------------------------------------
-- Nodewalker inside the game's own Professions window.
-- Tabs along the bottom of the window (Recipes | Leveling), and a Leveling
-- page laid out like the game's recipe page: the plan as a list on the left,
-- the selected step on the right, built from the game's own templates.
------------------------------------------------------------------------
local UI, S = NW.UI, NW.STYLE
local N = {}
NW.Native = N

local frame      -- ProfessionsFrame
local holder     -- the bottom tabs
local page       -- the Leveling page
local W = {}     -- its pieces
local view = "recipes"
local collapsed = {}
local rows, selIndex = {}, 1

local ORANGE, YELLOW, GREEN, GREY = { 1, 0.5, 0.25 }, { 1, 1, 0 }, { 0.25, 0.75, 0.25 }, { 0.5, 0.5, 0.5 }
local function difficulty(r, skill)
  if skill < r.yellow then return ORANGE end
  if skill >= r.grey then return GREY end
  if skill < (r.yellow + r.grey) / 2 then return YELLOW end
  return GREEN
end

local function font(name, fallback) return _G[name] and name or fallback end
local function fs(parent, obj, justify)
  local t = parent:CreateFontString(nil, "OVERLAY", obj)
  t:SetJustifyH(justify or "LEFT")
  t:SetWordWrap(false)
  return t
end

local function recipeIcon(r)
  local tex = r.item and NW.ItemIcon(r.item) or (r.spell and NW.SpellIcon(r.spell))
  return tex or "Interface\\Icons\\Trade_Engraving"
end

local function tradeKey()
  local key = NW.currentTradeKey
  local p = key and NW.PROF_BY_KEY[key]
  if p and p.kind == "craft" and NW.RECIPES[key] then return key, p end
end

-- the target you set in the plan, unless you're already past it
local function target(key, rank)
  local t = NW.db and NW.db.settings.planTarget
  t = t and t[key] or 300
  if rank and rank >= t then t = 300 end
  return t
end

------------------------------------------------------------------------
-- The plan as rows: rank headers, a Train row at each rank-up, the steps
------------------------------------------------------------------------
local function rankOf(skill)
  for _, rk in ipairs(NW.RANKS) do if skill < rk.cap then return rk end end
  return NW.RANKS[#NW.RANKS]
end

local function buildRows(key)
  local out = {}
  local rank = NW.ProfSkill(key)
  if not rank then return out, nil, rank end
  local to = target(key, rank)
  if rank >= to then return out, nil, rank end
  local plan = NW.BuildPlan(key, rank, to)
  out[#out + 1] = { shop = true }
  local cur
  for _, st in ipairs(plan.steps) do
    local rk = rankOf(st.from)
    if rk ~= cur then
      cur = rk
      out[#out + 1] = { header = true, rank = rk }
    end
    if not collapsed[rk.name] then
      if st.rankUp then out[#out + 1] = { train = true, step = st } end
      out[#out + 1] = { step = st }
    end
  end
  return out, plan, rank
end

------------------------------------------------------------------------
-- Right side: the selected step, or the plan's shopping list
------------------------------------------------------------------------
local function setDetailShown(on)
  for _, k in ipairs({ "icon", "name", "sub", "reagentsLabel", "rscroll", "stats", "note", "create", "map", "search" }) do
    if W[k] then W[k]:SetShown(on) end
  end
end

local function getItemRow(i)
  local r = W.reagents[i]
  if r then return r end
  r = CreateFrame("Button", nil, W.rchild)
  r:SetHeight(34)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * 38)
  r:SetPoint("RIGHT")
  r.tex = r:CreateTexture(nil, "ARTWORK")
  r.tex:SetSize(32, 32)
  r.tex:SetPoint("LEFT")
  r.price = fs(r, "GameFontHighlight", "RIGHT")
  r.price:SetPoint("RIGHT", -4, 0)
  r.text = fs(r, "GameFontHighlight")
  r.text:SetPoint("LEFT", r.tex, "RIGHT", 10, 0)
  r.text:SetPoint("RIGHT", r.price, "LEFT", -8, 0)
  r:SetScript("OnEnter", function(self)
    if not (self.id and GameTooltip.SetItemByID) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(self.id)
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", GameTooltip_Hide)
  W.reagents[i] = r
  return r
end

-- items = { { id, have, need, cost }, ... }; what's short goes to W.short for Search
local function fillItems(items)
  W.short = {}
  for i, it in ipairs(items) do
    local r = getItemRow(i)
    local id, have, need = it[1], it[2], it[3]
    r.id = id
    r.tex:SetTexture(NW.ItemIcon(id) or "Interface\Icons\INV_Misc_QuestionMark")
    local name = NW.ItemName(id)
    local count = ("%d/%d"):format(have, need)
    if have < need then count = "|cffff2020" .. count .. "|r" end
    r.text:SetText(count .. " " .. (name or "..."))
    r.text:SetTextColor(S.text[1], S.text[2], S.text[3])
    local buy = math.max(0, need - have)
    r.price:SetText(buy > 0 and it[4] and NW.Money(it[4]) or "")
    if buy > 0 and name then W.short[#W.short + 1] = { name, buy } end
    r:Show()
  end
  for i = #items + 1, #W.reagents do W.reagents[i]:Hide() end
  W.rchild:SetHeight(math.max(1, #items * 38))
  W.rscroll:SetVerticalScroll(0)
  W.reagentsLabel:SetShown(#items > 0)
  W.search:SetEnabled(#W.short > 0)
end

local function profTexture()
  local T = C_TradeSkillUI
  local info = T and T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
  return info and info.professionID and T.GetTradeSkillTexture and T.GetTradeSkillTexture(info.professionID)
end

local function showShop(key, plan, to)
  setDetailShown(true)
  W.map:Hide()
  W.create:Hide()
  W.icon.tex:SetTexture("Interface\Icons\INV_Misc_Bag_08")
  W.icon.item, W.icon.spell = nil, nil
  W.name:SetText("Shopping list")
  W.name:SetTextColor(S.gold[1], S.gold[2], S.gold[3])
  W.sub:SetText(("Whole plan to %d"):format(to))
  local list, total = NW.ShoppingList(key, plan)
  local items = {}
  for _, e in ipairs(list) do items[#items + 1] = { e.id, e.have or 0, e.need, e.cost } end
  W.reagentsLabel:SetText("Materials:")
  fillItems(items)
  W.stats:SetText(("|cffffd100To buy:|r  %s"):format(NW.Money(total)))
  W.note:SetText("")
end

local function showStep(key, rank, row)
  local st = row.step
  setDetailShown(true)
  W.map:Hide()
  W.reagentsLabel:SetText((PROFESSIONS_COLUMN_HEADER_REAGENTS or "Reagents") .. ":")
  if row.train then
    local who, where, mapID, x, y = NW.RankWhere(key, st.rankUp.name)
    W.icon.tex:SetTexture(profTexture() or "Interface\Icons\Trade_Engraving")
    W.icon.item, W.icon.spell = nil, nil
    W.name:SetText(("Train %s"):format(st.rankUp.name))
    W.name:SetTextColor(S.gold[1], S.gold[2], S.gold[3])
    W.sub:SetText(who and (where and (who .. "\n" .. where) or who) or "Any trainer")
    fillItems({})
    W.stats:SetText(st.rankFee and ("|cffffd100Cost:|r  %s"):format(NW.Money(st.rankFee)) or "")
    W.note:SetText("")
    W.create:Hide()
    W.search:Hide()
    if mapID and x and y then
      W.map:Show()
      W.map.go = function() NW.PinMap(mapID, x, y, who) end
    end
    return
  end
  local r = st.recipe
  if not r then
    W.icon.tex:SetTexture("Interface\Icons\INV_Misc_QuestionMark")
    W.icon.item, W.icon.spell = nil, nil
    W.name:SetText("No recipe")
    W.name:SetTextColor(S.dim[1], S.dim[2], S.dim[3])
    W.sub:SetText(("Skill %d - %d"):format(st.from, st.to))
    fillItems({})
    W.stats:SetText("")
    W.note:SetText("")
    W.create:Hide()
    W.search:Hide()
    return
  end
  W.icon.tex:SetTexture(recipeIcon(r))
  W.icon.item, W.icon.spell = r.item, r.spell
  W.name:SetText(r.name)
  local c = difficulty(r, math.max(rank or 0, st.from))
  W.name:SetTextColor(c[1], c[2], c[3])
  W.sub:SetText(("Skill %d - %d"):format(st.shownFrom or st.from, st.to))
  local items = {}
  for _, re in ipairs(r.reagents or {}) do
    local id, need = re[1], re[2] * (st.crafts or 1)
    local have = NW.ItemCount(id)
    local price = NW.Price(id)
    items[#items + 1] = { id, have, need, price and price * math.max(0, need - have) }
  end
  fillItems(items)
  local lines = {}
  local spare = st.spare and st.spare > 0 and ("  |cff808080(%d spare)|r"):format(st.spare) or ""
  lines[#lines + 1] = ("|cffffd100Crafts:|r  %d%s"):format(st.crafts or 0, spare)
  if st.spend or st.cost then lines[#lines + 1] = ("|cffffd100Cost:|r  %s"):format(NW.Money(st.spend or st.cost)) end
  if st.fee then lines[#lines + 1] = ("|cffffd100Trainer:|r  %s"):format(NW.Money(st.fee)) end
  W.stats:SetText(table.concat(lines, "\n"))
  W.note:SetText(st.needsRecipe and "|cffff8040Needs recipe|r" or (st.fee and "|cffff8040Learn at trainer|r" or ""))
  -- Create: as many as your bags allow, up to what the step needs
  local can = NW.CanCraft(key, r)
  local n = can and math.min(can, st.crafts or can) or 0
  W.create:Show()
  W.create:SetText(("%s [%d]"):format(CREATE_PROFESSION or "Create", n))
  W.create:SetEnabled(n > 0)
  W.create.go = function()
    local ok, msg = NW.Craft(key, r, n)
    if not ok and msg and UIErrorsFrame then UIErrorsFrame:AddMessage(msg, 1, 0.1, 0.1) end
  end
end

------------------------------------------------------------------------
-- Left side: the list
------------------------------------------------------------------------
local headers, lines = {}, {}

local function getHeader(i)
  local h = headers[i]
  if not h then
    h = UI.ListHeader(W.child, "", function(self)
      collapsed[self.rankName] = not collapsed[self.rankName] or nil
      N.Refresh()
    end)
    h.range = fs(h, "GameFontHighlightSmall", "RIGHT")
    h.range:SetPoint("RIGHT", -30, 0)
    headers[i] = h
  end
  return h
end

local function getLine(i)
  local b = lines[i]
  if not b then
    b = CreateFrame("Button", nil, W.child)
    b:SetHeight(20)
    b.range = fs(b, "GameFontDisableSmall")
    b.range:SetPoint("LEFT", 6, 0)
    b.range:SetWidth(50)
    b.count = fs(b, "GameFontHighlightSmall", "RIGHT")
    b.count:SetPoint("RIGHT", -6, 0)
    b.label = fs(b, font("GameFontHighlight_NoShadow", "GameFontHighlight"))
    b.label:SetPoint("LEFT", b.range, "RIGHT", 4, 0)
    b.label:SetPoint("RIGHT", b.count, "LEFT", -4, 0)
    UI.RowHighlight(b)
    b:SetScript("OnClick", function(self)
      selIndex = self.index
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.UI_90_BLACKSMITHING_TREEITEMCLICK or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
      N.Refresh()
    end)
    lines[i] = b
  end
  return b
end

function N.Refresh()
  if not (page and page:IsShown()) then return end
  local key, prof = tradeKey()
  if not key then return end
  local plan, rank
  rows, plan, rank = buildRows(key)

  -- rank bar and background follow the open profession
  local info = Professions and Professions.GetProfessionInfo and Professions.GetProfessionInfo()
  if W.bar and W.bar.Update and info then pcall(W.bar.Update, W.bar, info) end
  local bgAtlas = info and Professions.GetProfessionBackgroundAtlas and Professions.GetProfessionBackgroundAtlas(info)
  if not (bgAtlas and UI.SetAtlas(W.detBg, bgAtlas)) then UI.ProfessionBackground(W.detBg) end

  local to = target(key, rank)
  W.title:SetText(("%s %d"):format("Leveling to", to))
  W.total:SetText("")

  local y, nh, nl = 0, 0, 0
  local width = W.child:GetWidth()
  -- keep the selection on a step
  if not (rows[selIndex] and not rows[selIndex].header) then
    selIndex = nil
    for i, row in ipairs(rows) do if row.step then selIndex = i break end end
  end
  for i, row in ipairs(rows) do
    if row.header then
      nh = nh + 1
      local h = getHeader(nh)
      h.rankName = row.rank.name
      h:SetText(row.rank.name)
      h:SetCollapsed(collapsed[row.rank.name] and true or false)
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", 0, -y)
      h:SetWidth(width)
      h:Show()
      y = y + 27
    else
      nl = nl + 1
      local b = getLine(nl)
      local st = row.step
      b.index = i
      if row.shop then
        b.range:SetText("|TInterface\\Icons\\INV_Misc_Bag_08:16:16:0:0:64:64:5:59:5:59|t")
        b.label:SetText("Shopping list")
        b.label:SetTextColor(S.gold[1], S.gold[2], S.gold[3])
        b.count:SetText(plan and NW.Money(plan.spend or plan.total, "gs") or "")
      elseif row.train then
        b.range:SetText(tostring(st.from))
        b.label:SetText(("Train %s"):format(st.rankUp.name))
        b.label:SetTextColor(S.gold[1], S.gold[2], S.gold[3])
        b.count:SetText("")
      elseif st.recipe then
        b.range:SetText(("%d-%d"):format(st.shownFrom or st.from, st.to))
        b.label:SetText(st.recipe.name)
        local c = difficulty(st.recipe, math.max(rank or 0, st.from))
        b.label:SetTextColor(c[1], c[2], c[3])
        b.count:SetText(("x%d"):format(st.crafts or 0))
      else
        b.range:SetText(("%d-%d"):format(st.from, st.to))
        b.label:SetText("No recipe")
        b.label:SetTextColor(S.dim[1], S.dim[2], S.dim[3])
        b.count:SetText("")
      end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", 0, -y)
      b:SetWidth(width)
      b:SetSelected(i == selIndex)
      b:Show()
      y = y + (row.shop and 26 or 20)
    end
  end
  for i = nh + 1, #headers do headers[i]:Hide() end
  for i = nl + 1, #lines do lines[i]:Hide() end
  W.child:SetHeight(math.max(1, y))

  if #rows == 0 then
    W.empty:SetText(rank and rank >= to and ("%s %d"):format(prof.name, rank) or "Open the profession once")
    W.empty:Show()
    setDetailShown(false)
  else
    W.empty:Hide()
    local row = selIndex and rows[selIndex]
    if row and row.shop then showShop(key, plan, to)
    elseif row then showStep(key, rank, row)
    else setDetailShown(false) end
  end
end

------------------------------------------------------------------------
-- Build (once, when the game's window exists)
------------------------------------------------------------------------
local function buildPage()
  page = CreateFrame("Frame", nil, frame)
  page:SetAllPoints()
  page:SetFrameLevel(frame.CraftingPage:GetFrameLevel())
  page:Hide()

  -- the rank bar, where the recipe page has it
  local bar = UI.TryTemplate("Frame", nil, page, "ProfessionsRankBarTemplate")
  if bar and bar.Update then
    bar.ownerManagesEvents = true
    bar:SetFrameStrata("HIGH")
    bar:SetPoint("TOPLEFT", 110, -40)
    if bar.ExpansionDropdownButton then bar.ExpansionDropdownButton:Hide() end
    -- its text sits on a fixed low level: lift it above the bar's art
    if bar.Rank then bar.Rank:SetFrameLevel(bar:GetFrameLevel() + 5) end
    W.bar = bar
  elseif bar then
    bar:Hide()
  end

  -- the list, the recipe list's size and art
  local list = CreateFrame("Frame", nil, page)
  list:SetPoint("TOPLEFT", 5, -72)
  list:SetPoint("BOTTOMLEFT", 5, 5)
  list:SetWidth(304)
  local lbg = list:CreateTexture(nil, "BACKGROUND")
  lbg:SetAllPoints()
  if not UI.SetAtlas(lbg, "Professions-background-summarylist") then lbg:SetColorTexture(unpack(S.sunk)) end
  W.title = fs(list, "GameFontNormal")
  W.title:SetPoint("TOPLEFT", 13, -13)
  W.total = fs(list, "GameFontHighlight", "RIGHT")
  W.total:SetPoint("TOPRIGHT", -24, -13)
  W.empty = fs(list, "GameFontNormal", "CENTER")
  W.empty:SetPoint("TOP", 0, -60)
  W.empty:SetWidth(200)
  W.empty:Hide()

  local scroll = CreateFrame("ScrollFrame", nil, list)
  scroll:SetPoint("TOPLEFT", 8, -35)
  scroll:SetPoint("BOTTOMRIGHT", -20, 5)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(276, 1)
  scroll:SetScrollChild(child)
  W.child = child
  if not UI.ScrollBar(scroll, 0) then
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, d)
      local max = math.max(0, child:GetHeight() - self:GetHeight())
      self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - d * 40)))
    end)
  end

  -- the details, where the recipe page has the recipe
  local det = CreateFrame("Frame", nil, page)
  det:SetPoint("TOPLEFT", list, "TOPRIGHT", 2, 0)
  det:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -6, 38)
  W.detBg = det:CreateTexture(nil, "BACKGROUND")
  W.detBg:SetAllPoints()
  local border = det:CreateTexture(nil, "BORDER")
  border:SetAllPoints()
  if not UI.SetAtlas(border, "common-insideframe") then border:Hide() end

  local icon = CreateFrame("Button", nil, det)
  icon:SetSize(53, 53)
  icon:SetPoint("TOPLEFT", 28, -33)
  icon.tex = icon:CreateTexture(nil, "ARTWORK")
  icon.tex:SetAllPoints()
  icon:SetScript("OnEnter", function(self)
    if not (self.item or self.spell) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.item and GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.item)
    elseif self.spell and GameTooltip.SetSpellByID then GameTooltip:SetSpellByID(self.spell) end
    GameTooltip:Show()
  end)
  icon:SetScript("OnLeave", GameTooltip_Hide)
  W.icon = icon
  W.name = fs(det, font("GameFontHighlightLarge2", "GameFontHighlightLarge"))
  W.name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 14, -4)
  W.name:SetPoint("RIGHT", det, "RIGHT", -24, 0)
  W.sub = fs(det, "GameFontHighlight")
  W.sub:SetPoint("TOPLEFT", W.name, "BOTTOMLEFT", 0, -6)
  W.sub:SetPoint("RIGHT", det, "RIGHT", -24, 0)
  W.sub:SetWordWrap(true)
  W.sub:SetJustifyV("TOP")
  W.note = fs(det, "GameFontNormal", "RIGHT")
  W.note:SetPoint("BOTTOMRIGHT", det, "BOTTOMRIGHT", -20, 14)

  W.reagentsLabel = fs(det, "GameFontNormal")
  W.reagentsLabel:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -24)
  W.reagentsLabel:SetText((PROFESSIONS_COLUMN_HEADER_REAGENTS or "Reagents") .. ":")
  -- the materials scroll between the label and the totals
  W.reagents = {}
  local rscroll = CreateFrame("ScrollFrame", nil, det)
  rscroll:SetPoint("TOPLEFT", W.reagentsLabel, "BOTTOMLEFT", 0, -8)
  rscroll:SetPoint("BOTTOMRIGHT", det, "BOTTOMRIGHT", -34, 84)
  local rchild = CreateFrame("Frame", nil, rscroll)
  rchild:SetSize(10, 1)
  rscroll:SetScrollChild(rchild)
  rscroll:SetScript("OnSizeChanged", function(self, w) rchild:SetWidth(w) end)
  W.rscroll, W.rchild = rscroll, rchild
  local rbar = UI.ScrollBar(rscroll, 6)
  if rbar and rbar.SetHideIfUnscrollable then rbar:SetHideIfUnscrollable(true) end
  if not rbar then
    rscroll:EnableMouseWheel(true)
    rscroll:SetScript("OnMouseWheel", function(self, d)
      local max = math.max(0, rchild:GetHeight() - self:GetHeight())
      self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - d * 38)))
    end)
  end
  -- totals: one line each, from the bottom up (coins in multi-line text drift off their line)
  local statLines = {}
  for i = 1, 3 do
    local t = fs(det, "GameFontHighlight")
    t:SetPoint("BOTTOMLEFT", det, "BOTTOMLEFT", 28, 16 + (i - 1) * 22)
    statLines[i] = t
  end
  W.stats = { lines = statLines }
  function W.stats:SetText(text)
    local list = {}
    for l in (text or ""):gmatch("[^\n]+") do list[#list + 1] = l end
    for i, t in ipairs(self.lines) do t:SetText(list[#list - i + 1] or "") end
  end
  function W.stats:SetShown(on) for _, t in ipairs(self.lines) do t:SetShown(on) end end

  -- the buttons, where the recipe page has Create
  local tmpl = "UIPanelButtonTemplate"
  if frame.CraftingPage.GetButtonTemplate then
    local ok, t = pcall(frame.CraftingPage.GetButtonTemplate, frame.CraftingPage)
    if ok and type(t) == "string" then tmpl = t end
  end
  local function bottomButton(text, w)
    local b = UI.TryTemplate("Button", nil, page, tmpl) or UI.Button(page, text, w)
    b:SetWidth(w)
    b:SetText(text)
    b:SetScript("OnClick", function(self) if self.go then self.go() end end)
    return b
  end
  W.create = bottomButton(CREATE_PROFESSION or "Create", 130)
  W.create:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -9, 7)
  W.search = bottomButton("Search AH", 110)
  W.search:SetPoint("RIGHT", W.create, "LEFT", -8, 0)
  W.search.go = function()
    if not (W.short and #W.short > 0 and NW.SearchAH(W.short)) and UIErrorsFrame then
      UIErrorsFrame:AddMessage(NW.HasAuctionator and not NW.HasAuctionator() and "Needs Auctionator" or "Open the auction house", 1, 0.1, 0.1)
    end
  end
  W.map = bottomButton("Show on map", 130)
  W.map:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -9, 7)
  W.map:Hide()
  setDetailShown(false)

  page:SetScript("OnShow", N.Refresh)
end

local queued
local function sync()
  queued = nil
  if not (frame and frame:IsShown()) then return end
  local book = frame.BookPage and frame.BookPage:IsShown()
  local key = tradeKey()
  if book or not key then
    holder:Hide()
    page:Hide()
    -- a profession with no plan: back to the game's own page
    if not book and not frame.CraftingPage:IsShown() then frame.CraftingPage:Show() end
    return
  end
  holder:Show()
  if view == "leveling" then
    if frame.CraftingPage:IsShown() then frame.CraftingPage:Hide() end
    if page:IsShown() then N.Refresh() else page:Show() end
  else
    page:Hide()
    if not frame.CraftingPage:IsShown() then frame.CraftingPage:Show() end
  end
  if PanelTemplates_SetTab and holder.numTabs then PanelTemplates_SetTab(holder, view == "leveling" and 2 or 1) end
end
local function queueSync()
  if queued then return end
  queued = true
  C_Timer.After(0, sync)
end

function N.SetView(v)
  view = v
  if NW.db then NW.db.settings.nativeView = v end
  sync()
end

local function buildTabs()
  holder = CreateFrame("Frame", nil, frame)
  holder:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 22, 2)
  holder:SetSize(10, 32)
  local labels = { PROFESSIONS_RECIPES_TAB_NAME or "Recipes", "Leveling" }
  local views = { "recipes", "leveling" }
  local prev
  for i, label in ipairs(labels) do
    local t = UI.TryTemplate("Button", nil, holder, "PanelTabButtonTemplate")
    local game = t and t.Text and t.LeftActive and PanelTemplates_TabResize
    if not game then
      if t then t:Hide() end
      t = UI.Button(holder, label, 90, nil, 24)
    end
    t:SetID(i)
    t:SetText(label)
    if game then PanelTemplates_TabResize(t, 0, nil, 70) end
    if prev then t:SetPoint("TOPLEFT", prev, "TOPRIGHT", 1, 0) else t:SetPoint("TOPLEFT") end
    t:SetScript("OnClick", function()
      if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
      N.SetView(views[i])
    end)
    prev = t
    if not game then holder.flat = true end
  end
  if not holder.flat then
    holder.numTabs = #labels
    PanelTemplates_SetTab(holder, 1)
  end
  holder:Hide()
end

local function build()
  if frame then return true end
  local f = _G.ProfessionsFrame
  if not (f and f.CraftingPage and f.CraftingPage.Hide) then return false end
  frame = f
  view = NW.db and NW.db.settings.nativeView or "recipes"
  buildTabs()
  buildPage()
  f:HookScript("OnShow", queueSync)
  f.CraftingPage:HookScript("OnShow", queueSync)
  if f.BookPage then
    f.BookPage:HookScript("OnShow", queueSync)
    f.BookPage:HookScript("OnHide", queueSync)
  end
  if f:IsShown() then queueSync() end
  return true
end

local function onTrade()
  if build() then queueSync() end
end
NW.On("TRADE_SKILL_SHOW", function() C_Timer.After(0.1, onTrade) end)
NW.On("TRADE_SKILL_DATA_SOURCE_CHANGED", function() C_Timer.After(0.1, onTrade) end)
NW.On("ADDON_LOADED", function(name) if name == "Blizzard_Professions" then C_Timer.After(0, build) end end)
-- skill-ups and bag changes: one look a moment later
local pending
local function later()
  if pending or not (page and page:IsShown()) then return end
  pending = true
  C_Timer.After(0.4, function() pending = nil; N.Refresh() end)
end
NW.On("TRADE_SKILL_LIST_UPDATE", later)
NW.On("BAG_UPDATE_DELAYED", later)
NW.On("SKILL_LINES_CHANGED", later)
