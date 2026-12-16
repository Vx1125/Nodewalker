local ADDON, NW = ...

local C, S, UI = NW.COLORS, NW.STYLE, NW.UI

------------------------------------------------------------------------
-- Item Finder (the tab key stays "guide": saved tabs and links keep working)
--
-- Left: categories and search.  Centre: materials.  Right: the selected
-- material, a switch per way to get it, and that way's zones, creatures,
-- vendors or recipes with a map. Herb and ore zone ranking is the old Farm
-- Guide's (rankZones below), unchanged.
------------------------------------------------------------------------
local M, H = NW.Mat, NW.Hunt
local refresh
local page
-- Routes (Planner.lua) is a view of this tab: it takes the page's place while open
page = UI.AddTab("guide", "Item Finder", function()
  local R = NW.Routes
  if R then
    local keep = R.keep
    R.keep = nil
    -- the tab clicked while Routes shows: back to the Finder
    if R.IsOpen() and not keep then R.Close() return end
    if R.Wanted() then R.Open() return end
  end
  refresh()
end, function() if NW.Routes then NW.Routes.Leave() end end,
function() if NW.Routes then NW.Routes.Tick() end end)
NW.ItemFinderPage = page -- (Compare crafts, Professions/UI.lua, lives on it)
-- the old Find a craft tab's key (saved, or from a link) opens Item Finder
NW.TAB_ALIAS = NW.TAB_ALIAS or {}
NW.TAB_ALIAS.find = function() return "guide" end

local function st() return NW.db.settings end
local DIM = S.HEX.dim
local W = {}      -- widgets, kept in one table (Lua's upvalue limit)
local sel = {}    -- what's selected: cat, id, src, zone, from

------------------------------------------------------------------------
-- Herb and ore zones (the Farm Guide's ranking)
------------------------------------------------------------------------
local KIND = {
  herb = { guide = NW.HERB_GUIDE, skill = "Herbalism", edge = "herbEdge" },
  ore = { guide = NW.ORE_GUIDE, skill = "Mining", edge = "oreEdge" },
  both = { guide = { { "Herbs and ore", "Every herb and ore node your skills and filters allow, ranked by what a loop is worth.", {} } }, edge = "herbEdge" },
}
local function matches(entry, nd, both)
  local name = nd.name
  if both then
    local skill, req = NW.GetSkill(nd.kind), NW.RequiredSkill(name)
    return skill ~= nil and (not req or req <= skill) and NW.NodeWanted(nd, NW.db.settings)
  end
  for _, alt in ipairs(entry[4]) do if alt == name then return true end end
  return false
end

-- Zone name -> map ID, from the game's own map tree
local zoneIDs
local function norm(name) return (name or ""):lower():gsub("^the ", ""):gsub("[^%w]", "") end
local function zoneID(name)
  if not zoneIDs then
    zoneIDs = {}
    local function add(id)
      local info = C_Map.GetMapInfo(id)
      if info and info.name then zoneIDs[norm(info.name)] = zoneIDs[norm(info.name)] or id end
    end
    for _, cont in ipairs({ 1414, 1415, 947, 1945 }) do
      local ok, kids = pcall(C_Map.GetMapChildrenInfo, cont, nil, true)
      if ok and kids then
        for _, k in ipairs(kids) do
          if k.mapType == 3 or (Enum and Enum.UIMapType and k.mapType == Enum.UIMapType.Zone) then add(k.mapID) end
        end
      end
    end
    for id in pairs(NW.db.nodes) do add(id) end
  end
  return zoneIDs[norm(name)]
end
NW.ZoneID = function(name) return zoneID(name) end

local function quickLoop(pts)
  local n = #pts
  if n < 2 then return 0, { 1 } end
  local used, order = { [1] = true }, { 1 }
  local cur, len = 1, 0
  for _ = 2, n do
    local best, bd = nil, math.huge
    local cx, cy = pts[cur][1], pts[cur][2]
    for j = 2, n do
      if not used[j] then
        local dx, dy = pts[j][1] - cx, pts[j][2] - cy
        local d = dx * dx + dy * dy
        if d < bd then best, bd = j, d end
      end
    end
    used[best] = true
    order[#order + 1] = best
    len = len + math.sqrt(bd)
    cur = best
  end
  local dx, dy = pts[cur][1] - pts[1][1], pts[cur][2] - pts[1][2]
  return len + math.sqrt(dx * dx + dy * dy), order
end

local cache = {}
local function totalNodes()
  local n = 0
  for _, list in pairs(NW.db.nodes) do n = n + #list end
  return n
end
local RARE = { ["Black Lotus"] = 0.02, ["Silver Vein"] = 0.15, ["Ooze Covered Silver Vein"] = 0.15, ["Gold Vein"] = 0.15,
  ["Ooze Covered Gold Vein"] = 0.15, ["Truesilver Deposit"] = 0.15, ["Ooze Covered Truesilver Deposit"] = 0.15 }
-- Ranked zones: { mapID, name, note, recommended, count, loop, rate, gold, pts }
local function rankZones(entry, both)
  local sig = totalNodes()
  if both then
    local st0, hid = NW.db.settings, 0
    for _ in pairs(st0.hiddenNodes or {}) do hid = hid + 1 end
    sig = ("%d:%s:%s:%s:%s:%s:%s:%d"):format(sig, tostring((NW.GetSkill("herb"))), tostring((NW.GetSkill("ore"))),
      tostring(st0.includeHerb), tostring(st0.includeOre), tostring(st0.onlyGatherable), tostring(st0.onlySkillUps), hid)
  end
  local c = cache[entry[1]]
  if c and c.sig == sig then return c.rows end
  local rows, seen = {}, {}
  local function measure(id, name, note, rec)
    local w, h = NW.MapSize(id)
    local pts = {}
    for _, nd in ipairs(NW.db.nodes[id] or {}) do
      if matches(entry, nd, both) then pts[#pts + 1] = { (w and nd.x * w) or nd.x, (h and nd.y * h) or nd.y, nd.x, nd.y, nd.kind, nd.name } end
    end
    -- what one lap is worth at today's prices (about two per node)
    -- Theoretical: every known spot up every lap, two items each. Known
    -- spots are where nodes have spawned, not nodes up at once, so this is an
    -- upper bound, never income. A spot with no price makes it partial (+?).
    local worth, priced, unpriced = 0, false, 0
    for _, pt in ipairs(pts) do
      local item = NW.NODE_ITEMS[pt[6]]
      local price, src
      if item and NW.Price then price, src = NW.Price(item) end
      if price and src ~= "est" then worth, priced = worth + price * 2 * (RARE[pt[6]] or 1), true
      else unpriced = unpriced + 1 end
    end
    local row = { mapID = id, name = name, note = note, recommended = rec, count = #pts, pts = pts }
    if w and #pts >= 3 then
      row.loop, row.order = quickLoop(pts)
      local minutes = row.loop / NW.MOUNT_YPS / 60
      row.rate = minutes > 0 and #pts / minutes or 0
      if priced and minutes > 0 then row.gold = worth / minutes * 60; row.goldPartial = unpriced > 0 end
      row.score = row.rate * math.min(1, #pts / 25)
      if both and row.gold then row.score = row.gold * math.min(1, #pts / 25) end
    end
    rows[#rows + 1] = row
  end
  for _, z in ipairs(entry[3]) do
    local id = zoneID(z[1])
    if id and not seen[id] then
      seen[id] = true
      measure(id, z[1], z[2], true)
    elseif not id then
      rows[#rows + 1] = { name = z[1], note = z[2], recommended = true, count = 0, missing = true, pts = {} }
    end
  end
  for id, list in pairs(NW.db.nodes) do
    if not seen[id] then
      for _, nd in ipairs(list) do
        if matches(entry, nd, both) then
          seen[id] = true
          local info = C_Map.GetMapInfo(id)
          measure(id, info and info.name or ("Map " .. id), nil, false)
          break
        end
      end
    end
  end
  table.sort(rows, function(a, b)
    local sa, sb = a.score or -1, b.score or -1
    if sa ~= sb then return sa > sb end
    if a.count ~= b.count then return a.count > b.count end
    if a.recommended ~= b.recommended then return a.recommended end
    return a.name < b.name
  end)
  cache[entry[1]] = { sig = sig, rows = rows }
  return rows
end

-- A node material as a guide entry: { first node name, tip, zones, every node name }
local entryCache = {}
local function nodeEntry(e)
  if e.id == "both" then return { "Herbs and ore", KIND.both.guide[1][2], {}, {} } end
  if entryCache[e.id] then return entryCache[e.id] end
  local names = M.NodeNames(e.id) or { e.name }
  local zones, seenZ, tip = {}, {}, nil
  for _, n in ipairs(names) do
    for _, g in ipairs(KIND[e.nodeKind].guide) do
      if g[1] == n then
        tip = tip or g[2]
        for _, z in ipairs(g[3]) do
          if not seenZ[z[1]] then seenZ[z[1]] = true; zones[#zones + 1] = z end
        end
      end
    end
  end
  local entry = { names[1], tip or "", zones, names }
  entryCache[e.id] = entry
  return entry
end
-- For /nw perf: zone rankings kept (materials, node points) and node entries
function NW.GuideCacheStats()
  local n, pts, e = 0, 0, 0
  for _, c in pairs(cache) do
    n = n + 1
    for _, row in ipairs(c.rows) do pts = pts + #row.pts end
  end
  for _ in pairs(entryCache) do e = e + 1 end
  return n, pts, e
end
function NW.GuideClearCaches()
  for k in pairs(cache) do cache[k] = nil end
  for k in pairs(entryCache) do entryCache[k] = nil end
end
local function focusOf(entry)
  local f = {}
  for _, n in ipairs(entry[4]) do f[n] = true end
  return f
end


------------------------------------------------------------------------
-- Layout (second pass): categories | materials and the source table |
-- the material, its target, a large map workspace, actions.
------------------------------------------------------------------------
local LIST_W = 290
local L_W = LIST_W
local R_X = 16 + LIST_W + 16
local R_W = UI.CONTENT_W - R_X - 16
local MAP_W, MAP_H = 468, 312
local ZL_X = MAP_W + 2 + 10      -- the zone list, beside the map
local ZL_W = R_W - ZL_X
local C_W = ZL_W                 -- (the zone list's width: its rows and columns)
local SIDE_W = R_W               -- the strip under the map runs the full width
local WS_Y = -92 -- top of the map
local SKILL_HEX = { red = "|cffff4033", orange = "|cffff8040", yellow = "|cffffe633", green = "|cff59cc59", grey = "|cff8c8c8c" }
local TEAL = "|cff59bfb8"
local function fmtTime(sec) return ("%d:%02d"):format(math.floor(sec / 60), math.floor(sec % 60)) end
local function dash() return DIM .. "–|r" end
local function heading(parent, text, w)
  local h = UI.Heading(parent, text, w)
  return h
end
-- the map's mode buttons: the picked one stays lit (the game's button), a gold line on a flat one
local function tabMark(b)
  if b.LockHighlight and b.GetNormalTexture and b:GetNormalTexture() then
    b.mark = {
      SetShown = function(_, on) if on then b:LockHighlight() else b:UnlockHighlight() end end,
      Show = function() b:LockHighlight() end, Hide = function() b:UnlockHighlight() end,
    }
    return
  end
  b.mark = b:CreateTexture(nil, "OVERLAY")
  b.mark:SetPoint("BOTTOMLEFT", 1, 1)
  b.mark:SetPoint("BOTTOMRIGHT", -1, 1)
  b.mark:SetHeight(2)
  b.mark:SetColorTexture(unpack(S.gold))
end
-- a font string that shows its whole text on hover when it's cut short
local function fullOnHover(owner, fs)
  owner:HookScript("OnEnter", function(self)
    if fs:IsShown() and fs.IsTruncated and fs:IsTruncated() then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(fs:GetText() or "", 1, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  owner:HookScript("OnLeave", GameTooltip_Hide)
end

------------------------------------------------------------------------
-- Left: search, category, filters, the materials
------------------------------------------------------------------------
local ROUTES_W = 72
local search = UI.EditBox(page, L_W - ROUTES_W - 6, 20, true)
search:SetPoint("TOPLEFT", 16, -10)
search:SetMaxLetters(40)
-- (the hint says what it finds: items and recipes)
if search.Instructions then search.Instructions:SetText("Search items and recipes") end
-- Routes: your saved routes and the one you're on, no material needed
W.routes = UI.Button(page, "Routes", ROUTES_W, function() if NW.ShowRoutes then NW.ShowRoutes(false) end end, 22)
W.routes:SetPoint("LEFT", search, "RIGHT", 6, 0)
UI.Tip(W.routes, "Routes", "Saved routes, the route where you are, and the editor.")
local searchText = ""
search:HookScript("OnTextChanged", function(self, userInput)
  local t = self:GetText() or ""
  if t ~= searchText then
    searchText = t
    -- typed by you: a new browse (code clears the search through clearSearch)
    if userInput ~= false then
      W.listOffset = 0
      sel.hist, sel.from, sel.linkedID = nil, nil, nil
    end
    if NW.SetFindText then NW.SetFindText(t) end
    refresh()
  end
end)
-- Clear the search from code: the text is emptied first, so whenever the
-- game fires OnTextChanged (now or next frame) there's nothing to redo
local function clearSearch()
  if searchText == "" and (search:GetText() or "") == "" then return end
  searchText = ""
  search:SetText("")
end
-- put a search back (Back to where a reagent link came from)
function W.setSearch(t)
  t = t or ""
  searchText = t
  search:SetText(t)
end

-- Category: a button that opens the list of categories
local CAT_H, CAT_N = 24, 15
local CAT_BTN_W = L_W - 106
W.catBtn = UI.Button(page, "", CAT_BTN_W, nil, 22)
W.catBtn:SetPoint("TOPLEFT", 16, -38)
W.catBtn.label:ClearAllPoints()
W.catBtn.label:SetPoint("LEFT", 8, 0)
W.catBtn.label:SetPoint("RIGHT", -44, 0)
W.catBtn.label:SetJustifyH("LEFT")
W.catBtn.count = UI.Text(W.catBtn, 11, S.dim, "RIGHT")
W.catBtn.count:SetPoint("RIGHT", -20, 0)
local catArrow = W.catBtn:CreateTexture(nil, "OVERLAY")
catArrow:SetSize(10, 10)
catArrow:SetPoint("RIGHT", -6, 0)
catArrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
catArrow:SetRotation(-math.pi / 2)
catArrow:SetVertexColor(unpack(S.gold))
local catBox = UI.Panel(nil, UIParent, 210, CAT_N * CAT_H + 6)
catBox:SetFrameStrata("FULLSCREEN_DIALOG")
catBox:SetClampedToScreen(true)
catBox:Hide()
catBox.anchor = W.catBtn
if UI.AutoClose then UI.AutoClose(catBox) end
W.catBtn:SetScript("OnClick", function()
  if catBox:IsShown() then catBox:Hide() return end
  catBox:SetScale(W.catBtn:GetEffectiveScale() / UIParent:GetEffectiveScale())
  catBox:ClearAllPoints()
  catBox:SetPoint("TOPLEFT", W.catBtn, "BOTTOMLEFT", 0, -2)
  catBox:Show()
end)
W.catBtn:HookScript("OnHide", function() catBox:Hide() end)
W.cats = {}
for i = 1, CAT_N do
  local b = CreateFrame("Button", nil, catBox)
  b:SetSize(208, CAT_H)
  b:SetPoint("TOPLEFT", 1, -3 - (i - 1) * CAT_H)
  UI.RowHighlight(b)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(16, 16)
  b.icon:SetPoint("LEFT", 8, 0)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.count = UI.Text(b, 11, S.dim, "RIGHT")
  b.count:SetPoint("RIGHT", -8, 0)
  b.count:SetWidth(30)
  b.text = UI.Text(b, 12, S.text)
  b.text:SetPoint("LEFT", b.icon, "RIGHT", 7, 0)
  b.text:SetPoint("RIGHT", b.count, "LEFT", -4, 0)
  b.text:SetWordWrap(false)
  b:SetScript("OnClick", function(self)
    sel.cat = self.key
    if self.key ~= "recipeNeeds" then st().matCat = self.key end
    sel.hist, sel.from, sel.linkedID = nil, nil, nil
    W.listOffset = 0
    catBox:Hide()
    clearSearch()
    refresh()
  end)
  W.cats[i] = b
end

-- Filters: what to leave out, and the order
local function sortSet(key) return function(v) st().matSort = v and key or nil end end
W.filters = UI.CheckMenu(page, "Filters", 100, {
  { "In my bags", function() return st().matHave end, function(v) st().matHave = v or nil end },
  { "Has a price", function() return st().matPriced end, function(v) st().matPriced = v or nil end },
  { "I can gather it", function() return st().matCan end, function(v) st().matCan = v or nil end,
    "Herbs, ore, fish and skins your professions can collect now." },
  { "Hide crafted items", function() return st().ifNoMade end, function(v) st().ifNoMade = v or nil end,
    "Leave finished items a recipe makes out of searches." },
  { "Hide recipes", function() return st().ifNoRecipes end, function(v) st().ifNoRecipes = v or nil end,
    "Leave recipe scrolls (Recipe:, Pattern:, Plans: ...) out of searches." },
  { "Sort by name", function() return st().matSort == "name" end, sortSet("name") },
  { "Sort by price", function() return st().matSort == "price" or st().matSort == "priceAsc" end, sortSet("price") },
  { "Sort by owned", function() return st().matSort == "have" end, sortSet("have") },
  filter = true,
}, function() W.listOffset = 0; refresh() end)
W.filters:SetPoint("TOPRIGHT", page, "TOPLEFT", 16 + L_W, -38)

local LROW_H, LROW_MAX = 22, 20
W.midHead = UI.Text(page, 10, S.dim)
W.midHead:SetPoint("TOPLEFT", 24, -68)
W.midHead:SetText("Item")
W.midCap = UI.Text(page, 10, S.dim, "RIGHT")
W.midCap:SetPoint("TOPRIGHT", page, "TOPLEFT", 16 + L_W - 8, -68)
W.midCap:SetText("Price")
W.midArrow = page:CreateTexture(nil, "OVERLAY")
W.midArrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
W.midArrow:SetSize(9, 8)
W.midArrow:SetPoint("LEFT", W.midCap, "RIGHT", 3, 0)
W.midArrow:Hide()
-- click Price: most gold first, then least first, then the normal order
W.midCapHit = CreateFrame("Button", nil, page)
W.midCapHit:SetPoint("TOPRIGHT", page, "TOPLEFT", 16 + L_W - 4, -64)
W.midCapHit:SetSize(70, 18)
W.midCapHit:SetScript("OnClick", function()
  if W.midCap:GetText() == "Target" then return end
  local s = st()
  if s.matSort == "price" then s.matSort = "priceAsc"
  elseif s.matSort == "priceAsc" then s.matSort = nil
  else s.matSort = "price" end
  W.listOffset = 0
  refresh()
end)
W.midCapHit:SetScript("OnEnter", function() W.midCap:SetTextColor(unpack(S.gold)) end)
W.midCapHit:SetScript("OnLeave", function() W.midCap:SetTextColor(unpack(S.dim)) end)
local mid = UI.Box(page, L_W, 5 * LROW_H + 4)
mid:SetPoint("TOPLEFT", 16, -82)
mid:EnableMouseWheel(true)
W.midCount = UI.Text(page, 10, S.dim, "RIGHT")
W.midCount:SetPoint("TOPRIGHT", mid, "BOTTOMRIGHT", -2, -4)
-- every craft the search finds, side by side (materials, what's left to buy, the auction price)
W.compare = UI.Button(page, "", 150, function()
  if not NW.CompareCrafts then return end
  if NW.SetFindText then NW.SetFindText(searchText) end
  NW.CompareCrafts:Show()
end, 20)
W.compare.label:SetFont(UI.FONT, 11, "")
W.compare:SetPoint("TOPLEFT", mid, "BOTTOMLEFT", 0, -3)
W.compare:Hide()
UI.Tip(W.compare, "Compare crafts", "Every recipe the search finds, in every profession: its materials at today's prices, what's left to buy after your bags, and buying it ready-made. It counts recipes, enchants included, so it can differ from the item count.")
W.midEmpty = UI.Text(mid, 12, S.dim, "CENTER")
W.midEmpty:SetPoint("TOP", 0, -20)
W.midEmpty:SetWidth(L_W - 20)
W.rows = {}
W.listOffset = 0
for i = 1, LROW_MAX do
  local r = CreateFrame("Button", nil, mid)
  r:SetSize(L_W - 2, LROW_H)
  r:SetPoint("TOPLEFT", 1, -2 - (i - 1) * LROW_H)
  UI.RowStripe(r)
  r:SetStripe(i % 2 == 0)
  UI.RowHighlight(r)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(16, 16)
  r.icon:SetPoint("LEFT", 6, 0)
  r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  r.right = UI.Text(r, 11, S.dim, "RIGHT")
  r.right:SetPoint("RIGHT", -8, 0)
  r.name = UI.Text(r, 12, S.text)
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  r.name:SetWordWrap(false)
  r:SetScript("OnClick", function(self)
    if not self.e then return end
    if IsShiftKeyDown() and type(self.e.id) == "number" and NW.ChatLink and NW.ChatLink(self.e.id, nil, true) then return end
    sel.id, sel.src, sel.zone, sel.hist, sel.from, sel.linkedID = self.e.id, nil, nil, nil, nil, nil
    st().matSel = self.e.id
    refresh()
  end)
  r:SetScript("OnEnter", function(self)
    if not self.e then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if type(self.e.id) == "number" then GameTooltip:SetItemByID(self.e.id)
    else GameTooltip:SetText(self.name:GetText() or "", 1, 1, 1) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", GameTooltip_Hide)
  W.rows[i] = r
end
mid:SetScript("OnMouseWheel", function(_, d)
  local max = math.max(0, (W.listN or 0) - (W.listShown or 5))
  local o = math.max(0, math.min(max, W.listOffset - d * 3))
  if o ~= W.listOffset then
    W.listOffset = o
    if W.listCache and W.drawRows then W.drawRows() else refresh() end
  end
end)
-- (the old Tracked list: tracked materials are a category now)
W.trackHead = CreateFrame("Frame", nil, page)
W.track = {}

------------------------------------------------------------------------
-- Right: header (name, target, Search AH), source switches
------------------------------------------------------------------------
local right = CreateFrame("Frame", nil, page)
right:SetPoint("TOPLEFT", R_X, 0)
right:SetSize(R_W, UI.CONTENT_H)
local iconBox = UI.Box(right, 40, 40)
iconBox:SetPoint("TOPLEFT", 0, -8)
W.icon = iconBox:CreateTexture(nil, "ARTWORK")
W.icon:SetPoint("TOPLEFT", 1, -1)
W.icon:SetPoint("BOTTOMRIGHT", -1, 1)
W.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
iconBox:EnableMouse(true)
iconBox:SetScript("OnEnter", function(self)
  if type(sel.id) ~= "number" then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetItemByID(sel.id)
  GameTooltip:Show()
end)
iconBox:SetScript("OnLeave", GameTooltip_Hide)
W.iconBox = iconBox
W.name = UI.Text(right, 17, S.gold)
W.name:SetPoint("TOPLEFT", iconBox, "TOPRIGHT", 10, -1)
W.name:SetWordWrap(false)
W.sub = UI.Text(right, 11, S.dim)
W.sub:SetPoint("BOTTOMLEFT", iconBox, "BOTTOMRIGHT", 10, 2)
W.sub:SetWordWrap(false)
-- hover areas for the two lines, for when they're cut short
W.nameHit = CreateFrame("Frame", nil, right)
W.nameHit:SetAllPoints(W.name)
W.nameHit:EnableMouse(true)
fullOnHover(W.nameHit, W.name)
W.subHit = CreateFrame("Frame", nil, right)
W.subHit:SetAllPoints(W.sub)
W.subHit:EnableMouse(true)
-- the recipes it's used in, by name (the line only says how many)
W.subHit:SetScript("OnEnter", function(self)
  local list = type(sel.id) == "number" and M.UsedBy and M.UsedBy(sel.id)
  local cut = W.sub.IsTruncated and W.sub:IsTruncated()
  if not (list and #list > 0) and not cut then return end
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
  if cut then GameTooltip:AddLine(W.sub:GetText() or "", 1, 1, 1, true) end
  if list and #list > 0 then
    GameTooltip:AddLine(("Used in %d recipe%s"):format(#list, #list == 1 and "" or "s"), S.gold[1], S.gold[2], S.gold[3])
    local MAX = 20
    for i = 1, math.min(MAX, #list) do
      local u = list[i]
      local prof = NW.PROF_BY_KEY and NW.PROF_BY_KEY[u[1]]
      GameTooltip:AddDoubleLine(u[2].name .. ((u[3] or 1) > 1 and ("  x" .. u[3]) or ""), prof and prof.name or u[1], 1, 1, 1, S.dim[1], S.dim[2], S.dim[3])
    end
    if #list > MAX then GameTooltip:AddLine(("and %d more"):format(#list - MAX), S.dim[1], S.dim[2], S.dim[3]) end
  end
  GameTooltip:Show()
end)
W.subHit:SetScript("OnLeave", GameTooltip_Hide)
W.ah = UI.Button(right, "Search AH", 86, function()
  if type(sel.id) ~= "number" or not NW.SearchAH then return end
  local n = NW.ItemName(sel.id)
  local g = M.Goal(sel.id)
  local need = g and M.Progress(g).remaining or 1
  if n then NW.SearchAH({ { n, math.max(1, need) } }) end
end, 22)
W.ah:SetPoint("TOPRIGHT", 0, -8)
UI.Tip(W.ah, "Search AH", "Searches Auctionator for it (at the auction house). With a target, for what's still missing.")
W.back = UI.Button(right, "", 120, function()
  local hist = sel.hist
  if hist and #hist > 0 then
    local prev = table.remove(hist)
    local pe = M.Get(prev.id)
    if pe then
      sel.id, sel.src, sel.zone, sel.cat = prev.id, prev.src, nil, prev.cat or pe.cat
      sel.need, sel.needFor, sel.linkedID = prev.need, prev.id, prev.linkedID
      W.setSearch(prev.search)
      W.listOffset = prev.off or 0
      W.lastSel = prev.id
      refresh()
      return
    end
  end
  if sel.returnTo then
    local go = sel.returnTo
    sel.returnTo, sel.recipe, sel.from, sel.need, sel.needFor = nil, nil, nil, nil, nil
    if sel.cat == "recipeNeeds" then sel.cat = st().matCat or "herb" end
    go()
    return
  end
  if sel.from == "consumes" then NW.ShowTab("consumes") return end
  if sel.from and NW.OpenProfession then NW.OpenProfession(sel.from) end
end, 22)
W.back:SetPoint("RIGHT", W.ah, "LEFT", -4, 0)

-- target: owned, the number, the mode, Track (header, second line)
local goalBar = CreateFrame("Frame", nil, right)
goalBar:SetSize(350, 22)
goalBar:SetPoint("TOPRIGHT", 0, -30)
W.goalBar = goalBar
W.goalClear = UI.Button(goalBar, "Clear", 46, function() M.ClearGoal(sel.id); refresh() end, 20)
W.goalClear:SetPoint("RIGHT", 0, 0)
local function trackNow()
  local n = tonumber(W.goalEdit:GetText() or "")
  if type(sel.id) ~= "number" then return end
  if not n or n < 1 or n ~= math.floor(n) or n > 99999 then
    W.goalEdit:SetText("")
    W.goalEdit:ClearFocus()
    return
  end
  local _, err = M.SetGoal(sel.id, W.mode or "total", n, sel.from)
  if err == "full" then W.note:SetText("|cffd17665Up to 8 targets: clear one first|r") return end
  W.goalEdit:ClearFocus()
  W.goalOpen = false
  refresh()
end
-- Track opens the target controls (number and mode); the second press sets it
W.goalSet = UI.Button(goalBar, "Track", 56, function()
  if not W.goalOpen then
    W.goalOpen = true
    refresh()
    W.goalEdit:SetFocus()
    return
  end
  trackNow()
end, 20)
local MODES = { { "total", "Own total" }, { "more", "Collect more" } }
W.goalMode = UI.Dropdown(goalBar, 114, "", MODES, function() return W.mode or "total" end, function(v) W.mode = v end, 114,
  "Own total: have this many in your bags and bank.\nCollect more: get this many more than you have now.")
W.goalMode:SetPoint("RIGHT", W.goalSet, "LEFT", -4, 0)
W.goalEdit = CreateFrame("EditBox", nil, goalBar, "BackdropTemplate")
W.goalEdit:SetSize(56, 20)
UI.Flat(W.goalEdit, S.sunk, S.edge)
W.goalEdit:SetFont(UI.FONT, 12, "")
W.goalEdit:SetTextColor(unpack(S.text))
W.goalEdit:SetTextInsets(6, 6, 0, 0)
W.goalEdit:SetAutoFocus(false)
W.goalEdit:SetNumeric(true)
W.goalEdit:SetMaxLetters(5)
W.goalEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
W.goalEdit:SetScript("OnEnterPressed", trackNow)
W.goalEdit:SetPoint("RIGHT", W.goalMode, "LEFT", -4, 0)
W.goalHint = UI.Text(W.goalEdit, 12, S.disabled)
W.goalHint:SetPoint("LEFT", 6, 0)
W.goalHint:SetText("Target")
W.goalEdit:HookScript("OnTextChanged", function(self) W.goalHint:SetShown((self:GetText() or "") == "" and not self:HasFocus()) end)
W.goalEdit:HookScript("OnEditFocusGained", function() W.goalHint:Hide() end)
W.goalEdit:HookScript("OnEditFocusLost", function(self) W.goalHint:SetShown((self:GetText() or "") == "") end)
W.goalText = UI.Text(goalBar, 12, S.text, "RIGHT")
W.goalText:SetPoint("RIGHT", W.goalEdit, "LEFT", -8, 0)
W.goalText:SetWordWrap(false)
W.goalLabel = W.goalHint
-- the whole count (session, lifetime) on hover
W.goalHit = CreateFrame("Frame", nil, goalBar)
W.goalHit:SetAllPoints(W.goalText)
W.goalHit:EnableMouse(true)
W.goalHit:SetScript("OnEnter", function(self)
  if not W.goalTip then return end
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:SetText(W.goalTipTitle or "", 1, 1, 1)
  for _, l in ipairs(W.goalTip) do GameTooltip:AddDoubleLine(l[1], l[2], S.dim[1], S.dim[2], S.dim[3], 1, 1, 1) end
  GameTooltip:Show()
end)
W.goalHit:SetScript("OnLeave", GameTooltip_Hide)

-- what you need for the selected way to get it, beside its switch
W.req = CreateFrame("Frame", nil, right)
W.req:SetSize(260, 24)
W.req:EnableMouse(true)
W.req.text = UI.Text(W.req, 11, S.dim, "RIGHT")
W.req.text:SetPoint("RIGHT")
W.req.text:SetWidth(260)
W.req.text:SetWordWrap(false)
W.srcBtns = {}
local SRC_ORDER = { "nodes", "obj", "fishing", "skin", "loot", "rdrop", "vendor", "craft" }
for _, k in ipairs(SRC_ORDER) do
  -- (a source's sub-tab: the game's minimal tab)
  local b = UI.SubTab(right, k, 90, function() sel.src = k; sel.zone = nil; W.zoneOffset = 0; refresh() end, 24)
  W.srcBtns[k] = b
end

-- the zone list beside the map: heading (+ sort), captions, rows, checks
local tbl = CreateFrame("Frame", nil, page)
tbl:SetSize(C_W, MAP_H + 2)
W.tblHead = heading(tbl, "", C_W)
W.tblHead:SetPoint("TOPLEFT", 0, -2)
W.colName = UI.Text(tbl, 10, S.dim)
W.colName:SetPoint("TOPLEFT", 8, -26)
W.cols = {}
for k = 1, 3 do
  local t = UI.Text(tbl, 10, S.dim, "RIGHT")
  W.cols[k] = t
end
local TROW_H, TROWS = 22, 12
local tbox = UI.Box(tbl, C_W, 5 * TROW_H + 4)
tbox:SetPoint("TOPLEFT", 0, -40)
tbox:EnableMouseWheel(true)
W.zrows = {}
for i = 1, TROWS do
  local r = CreateFrame("Button", nil, tbox)
  r:SetSize(C_W - 2, TROW_H)
  r:SetPoint("TOPLEFT", 1, -2 - (i - 1) * TROW_H)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  UI.RowStripe(r)
  r:SetStripe(i % 2 == 0)
  UI.RowHighlight(r)
  r.name = UI.Text(r, 12, S.text)
  r.name:SetPoint("LEFT", 8, 0)
  r.name:SetWidth(C_W - 66) -- ends before the number
  r.name:SetWordWrap(false)
  r.cells = {}
  for k = 1, 3 do r.cells[k] = UI.Text(r, 12, S.text, "RIGHT") end
  r:SetScript("OnClick", function(self, button) if self.onClick then self.onClick(self, button) end end)
  r:SetScript("OnEnter", function(self) if self.onEnter then self.onEnter(self) end end)
  r:SetScript("OnLeave", GameTooltip_Hide)
  W.zrows[i] = r
end
W.zoneOffset = 0
tbox:SetScript("OnMouseWheel", function(_, d)
  local max = math.max(0, (W.zoneN or 0) - (W.tRows or 5))
  local o = math.max(0, math.min(max, W.zoneOffset - d * 2))
  if o ~= W.zoneOffset then W.zoneOffset = o; refresh() end
end)
-- long zone names, the way players shorten them, for when the full one won't fit
local SHORT_ZONE = {
  ["Eastern Plaguelands"] = "E. Plaguelands", ["Western Plaguelands"] = "W. Plaguelands",
  ["Stranglethorn Vale"] = "Stranglethorn", ["Hillsbrad Foothills"] = "Hillsbrad",
  ["Alterac Mountains"] = "Alterac", ["Redridge Mountains"] = "Redridge",
  ["Silverpine Forest"] = "Silverpine", ["Tirisfal Glades"] = "Tirisfal",
  ["Stonetalon Mountains"] = "Stonetalon", ["Dustwallow Marsh"] = "Dustwallow",
  ["Arathi Highlands"] = "Arathi", ["Deadwind Pass"] = "Deadwind", ["Elwynn Forest"] = "Elwynn",
}
-- a zone name in a table row: shortened only when the whole one doesn't fit
local function zoneText(fs, prefix, name)
  fs:SetText(prefix .. name)
  local short = SHORT_ZONE[name]
  if short and fs:GetStringWidth() > fs:GetWidth() then fs:SetText(prefix .. short) end
end
-- One number per row beside the map (the others are in the strip under it).
-- names: the three column captions a view has; W.showCol: which one shows.
local function setCols(names, show)
  local k0 = show
  if not k0 then for k = 3, 1, -1 do if names[k] then k0 = k break end end end
  W.showCol = k0
  for k = 1, 3 do
    local on = k == k0
    W.cols[k]:ClearAllPoints()
    W.cols[k]:SetPoint("TOPRIGHT", tbl, "TOPLEFT", C_W - 8, -26)
    W.cols[k]:SetText(on and names[k] or "")
    W.cols[k]:SetShown(on)
    for _, r in ipairs(W.zrows) do
      r.cells[k]:ClearAllPoints()
      r.cells[k]:SetPoint("RIGHT", r, "RIGHT", -8, 0)
      r.cells[k]:SetText("")
      r.cells[k]:SetShown(on)
    end
  end
  local oneCol = k0 and k0 > 0
  for _, r in ipairs(W.zrows) do r.name:SetWidth(oneCol and (C_W - 66) or (C_W - 16)) end
end

-- the table under the map: creatures in the selected zone (or what a fish is used in)
W.fold = CreateFrame("Button", nil, page)
W.fold:SetSize(R_W, 18)
W.fold.sign = UI.Text(W.fold, 12, S.gold)
W.fold.sign:SetPoint("LEFT", 6, 0)
W.fold.sign:Hide()
W.fold.text = UI.Text(W.fold, 10, S.dim)
W.fold.text:SetPoint("LEFT", 8, 0)
W.fold.n = UI.Text(W.fold, 10, S.dim, "RIGHT")
W.fold.n:SetPoint("RIGHT", -8, 0)
W.fold.c1 = UI.Text(W.fold, 10, S.dim, "RIGHT")
W.fold.c1:SetPoint("RIGHT", W.fold, "RIGHT", -250, 0)
W.fold.c2 = UI.Text(W.fold, 10, S.dim, "RIGHT")
W.fold.c2:SetPoint("RIGHT", W.fold, "RIGHT", -170, 0)
W.fold.c3 = UI.Text(W.fold, 10, S.dim, "RIGHT")
W.fold.c3:SetPoint("RIGHT", W.fold, "RIGHT", -90, 0)
-- 3 rows under the map; more when the hunting view hides the map
W.cRows = 3
W.crows = {}
for i = 1, 14 do
  local r = CreateFrame("Button", nil, page)
  r:SetSize(R_W, 18)
  r:SetPoint("TOPLEFT", W.fold, "BOTTOMLEFT", 0, -(i - 1) * 18)
  UI.RowStripe(r)
  r:SetStripe(i % 2 == 0)
  UI.RowHighlight(r)
  r:SetScript("OnClick", function(self) if self.npc and W.onCreature then W.onCreature(self.npc) end end)
  r:EnableMouseWheel(true)
  r:SetScript("OnMouseWheel", function(_, d)
    local max = math.max(0, (W.cN or 0) - W.cRows)
    local o = math.max(0, math.min(max, (W.cOffset or 0) - d))
    if o ~= W.cOffset then W.cOffset = o; refresh() end
  end)
  r.name = UI.Text(r, 12, S.text)
  r.name:SetPoint("LEFT", 8, 0)
  r.name:SetPoint("RIGHT", r, "RIGHT", -270, 0)
  r.name:SetWordWrap(false)
  r.lvl = UI.Text(r, 12, S.dim, "RIGHT")
  r.lvl:SetPoint("RIGHT", r, "RIGHT", -250, 0)
  r.ch = UI.Text(r, 12, S.text, "RIGHT")
  r.ch:SetPoint("RIGHT", r, "RIGHT", -170, 0)
  r.req = UI.Text(r, 12, S.text, "RIGHT")
  r.req:SetPoint("RIGHT", r, "RIGHT", -90, 0)
  r.extra = UI.Text(r, 12, S.text, "RIGHT")
  r.extra:SetPoint("RIGHT", -8, 0)
  r:SetScript("OnEnter", function(self) if self.onEnter then self.onEnter(self) end end)
  r:SetScript("OnLeave", GameTooltip_Hide)
  W.crows[i] = r
end
W.checkA = UI.Check(tbl, "", function() return W.checkAGet and W.checkAGet() end, function(v) if W.checkASet then W.checkASet(v) end refresh() end)
W.checkB = UI.Check(tbl, "", function() return W.checkBGet and W.checkBGet() end, function(v) if W.checkBSet then W.checkBSet(v) end refresh() end)

-- sorts for the zone list, shown with their views
local function sortItems()
  local items = {}
  for _, s in ipairs(H.SORTS) do items[#items + 1] = { s[1], s[2] } end
  return items
end
W.huntSort = UI.Dropdown(tbl, 136, "", sortItems(), function() return st().huntSort or "density" end,
  function(v) st().huntSort = v ~= "density" and v or nil; refresh() end, 136,
  "Most spawns: known spawn points, each counted at its creature's drop chance (Classic data). Not creatures alive now.\nNearest my level: zones whose creature levels are closest to yours, then most spawns.\nMy history: where you've collected it most, from your own log.")
W.huntSort:SetPoint("TOPRIGHT", 0, 1)
W.nodeSort = UI.Dropdown(tbl, 136, "", { { "best", "Best" }, { "rate", "Spots per minute" }, { "gold", "Theoretical g/h" }, { "count", "Known spots" }, { "loop", "Shortest loop" } },
  function() return st().guideSort or "best" end, function(v) st().guideSort = v ~= "best" and v or nil; refresh() end, 136,
  "Best: known spots passed per minute on a mounted loop through all of them, scaled down for zones with under 25 known spots. For all herbs and ore: theoretical gold per hour the same way.\nZones with fewer than 3 known spots come last.")
W.nodeSort:SetPoint("TOPRIGHT", 0, 1)

------------------------------------------------------------------------
-- Map workspace: the map (its tabs on it), the zone list beside it
------------------------------------------------------------------------
local ws = CreateFrame("Frame", nil, right)
ws:SetPoint("TOPLEFT", 0, WS_Y)
ws:SetSize(R_W, MAP_H + 2)
local preview = UI.Box(ws, MAP_W + 2, MAP_H + 2)
preview:SetPoint("TOPLEFT", 0, 0)
preview:SetClipsChildren(true)
local pvArt = CreateFrame("Frame", nil, preview)
pvArt:SetPoint("TOPLEFT", 1, -1)
pvArt:SetSize(MAP_W, MAP_H)
local pvShade = pvArt:CreateTexture(nil, "BORDER")
pvShade:SetAllPoints()
pvShade:SetColorTexture(0, 0, 0, 0.15)
local pvTiles = {}
-- a click on the map away from any hunting ground clears the selection
pvArt:EnableMouse(true)
pvArt:SetScript("OnMouseUp", function() if W.onMapClick then W.onMapClick() end end)
local function plate(parent)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  f:SetFrameLevel(pvArt:GetFrameLevel() + 5)
  UI.Flat(f, { S.bg[1], S.bg[2], S.bg[3], 0.85 }, S.edge)
  return f
end
W.plate = plate(preview)
W.plate:SetPoint("TOPLEFT", 8, -8)
W.plate.text = UI.Text(W.plate, 12, S.gold)
W.plate.text:SetPoint("LEFT", 8, 0)
W.plate.text:SetWordWrap(false)
W.plate:SetHeight(20)
-- map modes and Expand, small, on the map's top right
local MODES_MAP = { { "known", "Spots" }, { "mine", "History" }, { "route", "Route" }, { "heat", "Heatmap" } }
W.mapTabs = {}
W.expand = UI.Button(preview, "Larger map", 96, function()
  W.expanded = not W.expanded
  refresh()
end, 20)
W.expand:SetFrameLevel(pvArt:GetFrameLevel() + 6)
W.expand.label:SetFont(UI.FONT, 11, "")
W.expand:SetPoint("TOPRIGHT", -8, -8)
UI.Tip(W.expand, "Larger map", "Inspect the selected zone at a larger scale. The source list and route action remain available.")
local prevTab = W.expand
for i = #MODES_MAP, 1, -1 do
  local m = MODES_MAP[i]
  local b = UI.Button(preview, m[2], 54, function(self)
    if not self.ok then return end
    st().huntMap = m[1]
    refresh()
  end, 20)
  b:SetFrameLevel(pvArt:GetFrameLevel() + 6)
  b.label:SetFont(UI.FONT, 11, "")
  b:SetWidth(math.max(44, b.label:GetStringWidth() + 16))
  b:SetPoint("RIGHT", prevTab, "LEFT", i == #MODES_MAP and -6 or -2, 0)
  tabMark(b)
  b.key = m[1]
  W.mapTabs[i] = b
  prevTab = b
end
W.legend = plate(preview)
W.legend:SetPoint("BOTTOMRIGHT", -8, 8)
W.legend:SetSize(132, 18)
W.legend.text = UI.Text(W.legend, 10, S.dim)
W.legend.text:SetPoint("CENTER")
W.mapNone = UI.Text(preview, 12, S.dim, "CENTER")
W.mapNone:SetPoint("CENTER")
W.mapNone:SetWidth(MAP_W - 60)
-- the caption: on the map's bottom left, its caveat on hover
W.capPlate = plate(preview)
W.capPlate:SetPoint("BOTTOMLEFT", 8, 8)
W.capPlate:SetHeight(18)
W.capPlate:EnableMouse(true)
W.caption = UI.Text(W.capPlate, 10, S.text)
W.caption:SetPoint("LEFT", 6, 0)
W.caption:SetWordWrap(false)
local capSet = W.caption.SetText
W.caption.SetText = function(self, t)
  capSet(self, t or "")
  local w = self:GetStringWidth() or 0
  local room = MAP_W - 16 - (W.legend:IsShown() and 150 or 0)
  self:SetWidth(math.min(w + 2, room - 12))
  W.capPlate:SetWidth(math.min(w + 14, room))
  W.capPlate:SetShown((t or "") ~= "")
end
W.capHit = W.capPlate
W.capHit:SetScript("OnEnter", function(self)
  local cut = W.caption.IsTruncated and W.caption:IsTruncated()
  if not (W.capTip or cut) then return end
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText(W.caption:GetText() or "", 1, 1, 1, 1, true)
  if W.capTip then GameTooltip:AddLine(W.capTip, S.dim[1], S.dim[2], S.dim[3], true) end
  GameTooltip:Show()
end)
W.capHit:SetScript("OnLeave", GameTooltip_Hide)

local getDot, resetDots = UI.Pool(function()
  local t = pvArt:CreateTexture(nil, "OVERLAY")
  local mask = pvArt:CreateMaskTexture()
  mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(t)
  t:AddMaskTexture(mask)
  t:SetSize(5, 5)
  return t
end, "Finder map dots")
local getCell, resetCells = UI.Pool(function() return pvArt:CreateTexture(nil, "ARTWORK") end, "Finder heatmap cells")
local getLine, resetLines = UI.Pool(function()
  local l = pvArt:CreateLine(nil, "OVERLAY")
  l:SetThickness(2)
  return l
end, "Finder map lines")
local getNum, resetNums = UI.Pool(function()
  local f = pvArt:CreateFontString(nil, "OVERLAY")
  f:SetFont(UI.FONT, 13, "OUTLINE")
  return f
end, "Finder map numbers")
-- invisible hover areas over hunting grounds: who lives there
local getHot, resetHots = UI.Pool(function()
  local b = CreateFrame("Frame", nil, pvArt)
  b:EnableMouse(true)
  b:SetScript("OnMouseUp", function(self) if W.onHot then W.onHot(self.ground) end end)
  b:SetScript("OnEnter", function(self)
    local g = self.g
    if not g then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.title or "Hunting ground", 1, 1, 1)
    local list = {}
    for npc, n in pairs(g.npcs or {}) do list[#list + 1] = { u = H.Unit(npc), n = n } end
    table.sort(list, function(a, b2) return a.n > b2.n end)
    local skill = NW.ProfSkill and NW.ProfSkill("skinning")
    for i = 1, math.min(5, #list) do
      local u = list[i].u
      if u then
        local lv = u.object and "" or u.min == u.max and tostring(u.min) or (u.min .. "-" .. u.max)
        local right2 = lv
        if self.method == "skin" then
          local req = H.SkinReq(u.max)
          right2 = lv .. "   " .. (SKILL_HEX[NW.SkillColor(req, skill)] or "") .. req .. "|r"
        end
        GameTooltip:AddDoubleLine(u.name, right2, 0.88, 0.86, 0.82, S.dim[1], S.dim[2], S.dim[3])
      end
    end
    GameTooltip:AddLine(("%d spawn points"):format(g.n or 0) .. (g.respawn and ("  ·  respawn ~%d min"):format(math.ceil(g.respawn / 60)) or ""), S.dim[1], S.dim[2], S.dim[3])
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", GameTooltip_Hide)
  return b
end, "Finder ground hover areas")
local function px(x, y) return x * MAP_W, -y * MAP_H end
W.previewPlayer = pvArt:CreateTexture(nil, "OVERLAY", nil, 7)
W.previewPlayer:SetTexture("Interface\\Minimap\\MinimapArrow")
W.previewPlayer:SetSize(21, 21)
W.previewPlayer:Hide()
W.previewPlayerLabel = UI.Text(pvArt, 11, S.gold, "CENTER", "OUTLINE")
W.previewPlayerLabel:SetPoint("TOP", W.previewPlayer, "BOTTOM", 0, -2)
W.previewPlayerLabel:SetText("You")
W.previewPlayerLabel:Hide()
local function clearMap()
  resetDots(); resetCells(); resetLines(); resetNums(); resetHots()
  for _, t in ipairs(pvTiles) do t:Hide() end
  if pvTiles.reveal then for _, t in ipairs(pvTiles.reveal) do t:Hide() end end
  W.previewMapID = nil
  W.previewPlayer:Hide()
  W.previewPlayerLabel:Hide()
  W.plate:Hide(); W.legend:Hide(); W.mapNone:SetText("")
end
local function drawArt(mapID, title)
  clearMap()
  W.previewMapID = mapID
  if mapID then
    UI.DrawZoneArt(mapID, pvArt, pvTiles, MAP_W, MAP_H, true)
    local here, x, y = NW.PlayerPos()
    if here == mapID and x and y then
      W.previewPlayer:ClearAllPoints()
      W.previewPlayer:SetPoint("CENTER", pvArt, "TOPLEFT", px(x, y))
      W.previewPlayer:SetRotation(NW.Facing())
      W.previewPlayer:Show()
      W.previewPlayerLabel:Show()
    end
  end
  if title then
    W.plate:Show()
    local label = W.expanded and sel.id and M.Get(sel.id)
    W.plate.text:SetWidth(0)
    W.plate.text:SetText(label and (M.Name(label) .. "  ·  " .. title) or title)
    local width = math.min(MAP_W - 32, W.plate.text:GetStringWidth() or 0)
    W.plate.text:SetWidth(width)
    W.plate:SetWidth(width + 16)
  end
end
local function heat(t)
  if t < 0.5 then local k = t * 2 return 0.56 + 0.29 * k, 0.68 - 0.03 * k, 0.35 - 0.1 * k end
  local k = (t - 0.5) * 2
  return 0.85 - 0.03 * k, 0.65 - 0.27 * k, 0.25 - 0.02 * k
end
local function drawBins(bins, size)
  local maxW = 0
  for _, b in pairs(bins) do maxW = math.max(maxW, b.w) end
  if maxW <= 0 then return end
  local s = size / 100
  for _, b in pairs(bins) do
    local t = b.w / maxW
    local c = getCell()
    local r, g, bl = heat(t)
    c:SetColorTexture(r, g, bl, 0.25 + 0.4 * t)
    c:ClearAllPoints()
    c:SetSize(s * MAP_W, s * MAP_H)
    c:SetPoint("TOPLEFT", pvArt, "TOPLEFT", px(b.bx * s, b.by * s))
  end
  W.legend:Show()
  W.legend.text:SetText("Low  |cff8fae5a■|r |cffd9a640■|r |cffd0603a■|r  High")
end
local RING = {
  selected = { 0.95, 0.82, 0.50, 1, 3 },
  current = { 0.84, 0.70, 0.40, 1, 2.4 }, upcoming = { 0.66, 0.55, 0.36, 0.8, 1.5 },
  hunted = { 0.5, 0.5, 0.5, 0.55, 1.4 }, skipped = { 0.5, 0.5, 0.5, 0.55, 1.4 }, plain = { 0.66, 0.55, 0.36, 0.75, 1.4 },
}
local function ring(s, look)
  local c = RING[look] or RING.plain
  local SEG = 28
  for k = 1, SEG do
    local a1, a2 = (k - 1) / SEG * 2 * math.pi, k / SEG * 2 * math.pi
    local l = getLine()
    l:SetThickness(c[5])
    l:SetColorTexture(c[1], c[2], c[3], c[4])
    l:SetStartPoint("TOPLEFT", pvArt, px(s.x + math.cos(a1) * s.rx, s.y + math.sin(a1) * s.ry))
    l:SetEndPoint("TOPLEFT", pvArt, px(s.x + math.cos(a2) * s.rx, s.y + math.sin(a2) * s.ry))
  end
end
local function hot(s, g, method, title, ground)
  local h = getHot()
  h:ClearAllPoints()
  h:SetSize(math.max(16, s.rx * 2 * MAP_W), math.max(16, s.ry * 2 * MAP_H))
  h:SetPoint("CENTER", pvArt, "TOPLEFT", px(s.x, s.y))
  h.g, h.method, h.title, h.ground = g, method, title, ground
end
local function drawRoute(stops, states, cur)
  local n = #stops
  local Cr = C.route
  if n > 1 then
    for i = 1, n do
      local a, b = stops[i], stops[(i % n) + 1]
      local into = (i % n) + 1 == cur
      local l = getLine()
      l:SetThickness(into and 3 or 2)
      l:SetColorTexture(Cr[1], Cr[2], Cr[3], into and 0.95 or 0.4)
      l:SetStartPoint("TOPLEFT", pvArt, px(a.x, a.y))
      l:SetEndPoint("TOPLEFT", pvArt, px(b.x, b.y))
    end
  end
  for i, s in ipairs(stops) do
    local look = states and states[i] or (i == cur and "current" or "upcoming")
    ring(s, look)
    local f = getNum()
    f:ClearAllPoints()
    f:SetPoint("CENTER", pvArt, "TOPLEFT", px(s.x, s.y))
    f:SetText(i)
    local c = RING[look] or RING.plain
    if look == "current" then f:SetTextColor(0.91, 0.77, 0.42) elseif look == "upcoming" then f:SetTextColor(0.85, 0.81, 0.73) else f:SetTextColor(c[1], c[2], c[3]) end
  end
  W.legend:Show()
  W.legend.text:SetText("|cffd6b266o|r Current   |cffa88c5co|r Next   |cff808080o|r Done")
end
local function drawMine(mapID, id)
  local spots = NW.GatherLog and mapID and NW.GatherLog.Spots(mapID, id) or {}
  local maxN = 1
  for _, p in ipairs(spots) do maxN = math.max(maxN, p.n) end
  for _, p in ipairs(spots) do
    local d = getDot()
    local sz = 4 + 7 * math.sqrt(p.n / maxN)
    d:SetSize(sz, sz)
    d:SetColorTexture(0.35, 0.75, 0.72, 0.85)
    d:ClearAllPoints()
    d:SetPoint("CENTER", pvArt, "TOPLEFT", px(p.x, p.y))
  end
  return #spots
end
local function dotAt(x, y, size, r, g, b, a)
  local d = getDot()
  d:SetSize(size, size)
  d:SetColorTexture(r, g, b, a or 1)
  d:ClearAllPoints()
  d:SetPoint("CENTER", pvArt, "TOPLEFT", px(x, y))
end

-- the strip under the map: what's selected (zone, ground, creature) and its facts
local strip = CreateFrame("Frame", nil, right)
strip:SetSize(R_W, 20)
strip:SetPoint("TOPLEFT", ws, "BOTTOMLEFT", 0, -6)
strip:EnableMouse(true)
W.strip = strip
W.sideTitle = UI.Text(strip, 13, S.gold)
W.sideTitle:SetPoint("LEFT", 0, 0)
W.sideTitle:SetWordWrap(false)
W.sideLine = UI.Text(strip, 11, S.text)
W.sideLine:SetPoint("LEFT", W.sideTitle, "RIGHT", 12, 0)
W.sideLine:SetPoint("RIGHT", strip, "RIGHT", 0, 0)
W.sideLine:SetWordWrap(false)
W.sideLine:SetJustifyH("LEFT")
W.sideStats = {}
-- every fact on its own line, on hover (the strip is one line)
strip:SetScript("OnEnter", function(self)
  if #W.sideStats == 0 then return end
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText(W.sideTitle:GetText() or "", 1, 1, 1)
  for _, s in ipairs(W.sideStats) do GameTooltip:AddDoubleLine(s[1], s[2], S.dim[1], S.dim[2], S.dim[3], 1, 1, 1) end
  GameTooltip:Show()
end)
strip:SetScript("OnLeave", GameTooltip_Hide)
W.next = UI.Button(right, "Next", 52, function() H.Advance() end, 22)
W.skip = UI.Button(right, "Skip", 48, function() H.Advance(true) end, 22)
UI.Tip(W.next, "Next hunting ground", "Marks this one hunted and moves on.")
UI.Tip(W.skip, "Skip", "Moves on without marking it hunted.")
W.sideBtns = {}
for _, k in ipairs({ "reverse", "restore", "startHere", "showAll" }) do
  local label = ({ reverse = "Reverse", restore = "Restore", startHere = "Start here", showAll = "Show all" })[k]
  local b = UI.Button(right, label, 80, function() if W.sideClick[k] then W.sideClick[k]() end end, 22)
  b:SetWidth(b.label:GetStringWidth() + 26)
  W.sideBtns[k] = b
end
W.sideClick = {}
W.sideOrder = {}
UI.Tip(W.sideBtns.reverse, "Reverse", "Run the loop the other way, from this ground.")
UI.Tip(W.sideBtns.restore, "Restore", "Back to the route Nodewalker suggests for this zone.")
UI.Tip(W.sideBtns.startHere, "Start here", "Start the loop at the selected ground.")
UI.Tip(W.sideBtns.showAll, "Show all", "Back to every hunting ground and creature in this zone.")
local function sideDraw()
  local parts = {}
  for _, s in ipairs(W.sideStats) do parts[#parts + 1] = DIM .. s[1] .. "|r " .. s[2] end
  W.sideTitle:SetWidth(math.min(260, (W.sideTitle:GetStringWidth() or 0) + 2))
  W.sideLine:SetText(table.concat(parts, "    "))
end
local function sideReset(title)
  W.sideTitle:SetWidth(0)
  W.sideTitle:SetText(title or "")
  for k in pairs(W.sideStats) do W.sideStats[k] = nil end
  for k in pairs(W.sideOrder) do W.sideOrder[k] = nil end
  W.next:Hide(); W.skip:Hide()
  for _, b in pairs(W.sideBtns) do b:Hide() end
  sideDraw()
end
local function sideButton(k, fn)
  W.sideBtns[k]:Show()
  W.sideClick[k] = fn
  W.sideOrder[#W.sideOrder + 1] = W.sideBtns[k]
end
local function sideStat(label, value)
  W.sideStats[#W.sideStats + 1] = { label, value }
  sideDraw()
end
local function sideButtons()
  W.next:Show(); W.skip:Show()
  table.insert(W.sideOrder, 1, W.skip)
  table.insert(W.sideOrder, 1, W.next)
end

------------------------------------------------------------------------
-- Craft workspace (in place of the map for crafted materials)
------------------------------------------------------------------------
local craft = CreateFrame("Frame", nil, right)
craft:SetPoint("TOPLEFT", 0, WS_Y)
craft:SetSize(R_W, 384)
-- one column, the item sheet: ways to get it (materials under the row they belong to), then details
local CL_W = R_W
local CR_X = 0
local CR_W = R_W
-- Left: the ways to get it (each with its price and its action), then the materials (folded)
W.cWaysHead = heading(craft, "", CL_W)
W.cWaysHead:SetPoint("TOPLEFT")
local WAY_H, WAYS = 36, 5
local wbox = UI.Box(craft, CL_W, WAYS * WAY_H + 4)
wbox:SetPoint("TOPLEFT", 0, -22)
W.cWays = {}
for i = 1, WAYS do
  local r = CreateFrame("Frame", nil, wbox)
  r:SetSize(CL_W - 2, WAY_H)
  r:SetPoint("TOPLEFT", 1, -2 - (i - 1) * WAY_H)
  UI.RowStripe(r)
  r:SetStripe(i % 2 == 0)
  r:EnableMouse(true)
  r.a = UI.Text(r, 12, S.text)
  r.a:SetPoint("TOPLEFT", 8, -4)
  r.a:SetWordWrap(false)
  r.tag = UI.Text(r, 10, S.good)
  r.tag:SetPoint("LEFT", r.a, "RIGHT", 6, 0)
  r.b = UI.Text(r, 10, S.dim)
  r.b:SetPoint("BOTTOMLEFT", 8, 5)
  r.b:SetWidth(CL_W - 190)
  r.b:SetWordWrap(false)
  r.btn = UI.Button(r, "", 86, function(self) if self.fn then self.fn() end end, 20)
  r.btn.label:SetFont(UI.FONT, 11, "")
  r.btn:SetPoint("RIGHT", -6, 0)
  r.c = UI.Text(r, 12, S.text, "RIGHT")
  r.c:SetPoint("RIGHT", r.btn, "LEFT", -10, 0)
  r:SetScript("OnEnter", function(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.a:GetText() or "", 1, 1, 1)
    GameTooltip:AddLine(self.tip, S.dim[1], S.dim[2], S.dim[3], true)
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", GameTooltip_Hide)
  W.cWays[i] = r
end
-- Materials: one line with the reagent icons and what's missing; click for the table
W.cMatHead = CreateFrame("Button", nil, craft)
W.cMatHead:SetSize(CL_W, 34)
W.cMatHead.text = UI.Text(W.cMatHead, 11, S.dim)
W.cMatHead.text:SetPoint("LEFT", 26, 0)
W.cMatHead.sign = UI.Text(W.cMatHead, 11, S.gold, "RIGHT")
W.cMatHead.sign:SetPoint("RIGHT", W.cMatHead, "TOPRIGHT", -8, -17) -- on the first icon row
W.cMatHead.sum = UI.Text(W.cMatHead, 11, S.text, "RIGHT")
W.cMatHead.sum:SetPoint("RIGHT", W.cMatHead.sign, "LEFT", -12, 0)
-- the reagents as their icons: count for what you're making, red edge when you're short; click one to open it
W.cPrevHandler = {
  tip = function(icon)
    local id = icon.id
    GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetItemByID, GameTooltip, id) then GameTooltip:SetText(NW.ItemName(id) or ("item " .. id), 1, 1, 1) end
    local d = S.dim
    GameTooltip:AddLine(("%d / %d in bags"):format(math.min(icon.ctx.have or 0, icon.qty or 0), icon.qty or 0), 1, 1, 1)
    if M.Get(id) then GameTooltip:AddLine("Click: open it here", d[1], d[2], d[3]) end
    GameTooltip:Show()
  end,
  click = function(icon)
    if IsShiftKeyDown and IsShiftKeyDown() then
      local link = select(2, NW.ItemInfo(icon.id))
      if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
      return
    end
    if M.Get(icon.id) and W.goTo then W.goTo(icon.id, icon.ctx.missing) end
  end,
}
W.cPrev = UI.ReagentStrip(W.cMatHead, W.cPrevHandler, 26)
W.cMatHead:SetScript("OnClick", function() W.matsOpen = not W.matsOpen if W.matsOpen then W.detOpen = false end refresh() end)
-- Materials, open: one compact row per reagent inside the crafting section (icon, name, "0 / 24"
-- or a check); the whole row opens it, the tooltip has the exact counts
local cbox = UI.Box(craft, CL_W, 4 * 22 + 4)
W.cMatCaps = {}
W.cbox = cbox
W.cMats = {}
for i = 1, 8 do
  local r = CreateFrame("Button", nil, cbox)
  r:SetHeight(22)
  r:SetPoint("TOPLEFT", 1, -2 - (i - 1) * 22)
  r:SetPoint("RIGHT", cbox, "RIGHT", -1, 0)
  UI.RowStripe(r)
  r:SetStripe(i % 2 == 0)
  UI.RowHighlight(r)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(16, 16)
  r.icon:SetPoint("LEFT", 6, 0)
  r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  r.count = UI.Text(r, 12, S.text, "RIGHT")
  r.count:SetPoint("RIGHT", -8, 0)
  r.name = UI.Text(r, 12, S.text)
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  r.name:SetPoint("RIGHT", r.count, "LEFT", -8, 0)
  r.name:SetWordWrap(false)
  -- the whole row opens it, in this tab (with the amount still missing)
  r:SetScript("OnClick", function(self) if self.id and M.Get(self.id) and W.goTo then W.goTo(self.id, self.missing) end end)
  r:SetScript("OnEnter", function(self)
    if not self.id then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetItemByID, GameTooltip, self.id) then GameTooltip:SetText(NW.ItemName(self.id) or ("item " .. self.id), 1, 1, 1) end
    local d = S.dim
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Need", self.need or 0, d[1], d[2], d[3], 1, 1, 1)
    GameTooltip:AddDoubleLine("In bags and bank", self.have or 0, d[1], d[2], d[3], 1, 1, 1)
    if (self.missing or 0) > 0 then GameTooltip:AddDoubleLine("Missing", self.missing, d[1], d[2], d[3], 0.82, 0.46, 0.4) end
    if M.Get(self.id) then GameTooltip:AddLine("Click: open it here", d[1], d[2], d[3]) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", GameTooltip_Hide)
  W.cMats[i] = r
end
-- Right: details, folded: the recipe and its skill-up colours, and what it's used in
W.cDetHead = CreateFrame("Button", nil, craft)
W.cDetHead:SetSize(CR_W, 22)
W.cDetHead:SetPoint("TOPLEFT", CR_X, 0)
W.cDetHead.sign = UI.Text(W.cDetHead, 12, S.gold)
W.cDetHead.sign:SetPoint("LEFT", 0, 0)
W.cDetHead.text = UI.Text(W.cDetHead, 12, S.gold)
W.cDetHead.text:SetPoint("LEFT", 16, 0)
W.cDetHead.text:SetText("Recipe details")
W.cDetHead:SetScript("OnClick", function()
  -- (a recipe's Teaches heading opens its materials' list)
  if W.teachMode then W.matsOpen = not W.matsOpen
  else W.detOpen = not W.detOpen if W.detOpen then W.matsOpen = false end end
  refresh()
end)
-- the summary on the heading's line
W.cDetSum = UI.Text(craft, 11, S.dim)
W.cDetSum:SetPoint("LEFT", W.cDetHead.text, "RIGHT", 12, 0)
W.cDetSum:SetWidth(CR_W - 160)
W.cDetSum:SetWordWrap(false)
local det = CreateFrame("Frame", nil, craft)
det:SetPoint("TOPLEFT", CR_X, -26)
det:SetSize(CR_W, 356)
W.cDet = det
local cIconBox = UI.Box(det, 24, 24)
cIconBox:SetPoint("TOPLEFT", 0, 0)
W.cIcon = cIconBox:CreateTexture(nil, "ARTWORK")
W.cIcon:SetPoint("TOPLEFT", 1, -1)
W.cIcon:SetPoint("BOTTOMRIGHT", -1, 1)
W.cIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
W.cName = UI.Text(det, 12, S.text)
W.cName:SetPoint("TOPLEFT", cIconBox, "TOPRIGHT", 8, 0)
W.cName:SetWidth(CR_W - 34)
W.cName:SetWordWrap(false)
W.cDesc = UI.Text(det, 11, S.dim)
W.cDesc:SetPoint("BOTTOMLEFT", cIconBox, "BOTTOMRIGHT", 8, 0)
W.cDesc:SetWidth(CR_W - 34)
W.cDesc:SetWordWrap(false)
-- (the header already shows the item: the details start at the skill-up chart)
cIconBox:Hide() W.cName:Hide() W.cDesc:Hide()
W.cBar = {}
local BAR_COL = { { 1, 0.5, 0.25 }, { 1, 0.9, 0.2 }, { 0.35, 0.8, 0.35 }, { 0.44, 0.44, 0.44 } }
for k = 1, 4 do
  local t = det:CreateTexture(nil, "ARTWORK")
  t:SetColorTexture(BAR_COL[k][1], BAR_COL[k][2], BAR_COL[k][3], 1)
  t:SetHeight(6)
  W.cBar[k] = t
end
W.cBarMark = det:CreateTexture(nil, "OVERLAY")
W.cBarMark:SetColorTexture(1, 1, 1, 1)
W.cBarMark:SetSize(2, 10)
W.cBarLbl = {}
for k = 1, 4 do W.cBarLbl[k] = UI.Text(det, 10, S.dim) end
W.cSkill = UI.Text(det, 11, S.text)
W.cSkill:SetPoint("TOPLEFT", 0, -30)
W.cSkill:SetWidth(CR_W)
W.cUsedHead = heading(det, "", CR_W)
W.cUsedHead:SetPoint("TOPLEFT", 0, -52)
local ubox = UI.Box(det, CR_W, 10 * 20 + 4)
W.ubox = ubox
ubox:SetPoint("TOPLEFT", 0, -74)
W.cUsed = {}
for i = 1, 10 do
  local r = CreateFrame("Frame", nil, ubox)
  r:SetSize(CR_W - 2, 20)
  r:SetPoint("TOPLEFT", 1, -2 - (i - 1) * 20)
  UI.RowStripe(r)
  r:SetStripe(i % 2 == 0)
  r.name = UI.Text(r, 11, S.text)
  r.name:SetPoint("LEFT", 6, 0)
  r.name:SetWidth(CR_W - 72)
  r.name:SetWordWrap(false)
  r.n = UI.Text(r, 11, S.text, "RIGHT")
  r.n:SetPoint("RIGHT", r, "LEFT", CR_W - 40, 0)
  r.req = UI.Text(r, 11, S.text, "RIGHT")
  r.req:SetPoint("RIGHT", -6, 0)
  W.cUsed[i] = r
end
W.cUsedMore = UI.Text(det, 10, S.dim)
W.cUsedMore:SetPoint("TOPLEFT", ubox, "BOTTOMLEFT", 0, -4)
W.cUsedMore:SetWidth(CR_W)
-- Lay the sheet out top to bottom: the ways (n rows), the materials under the row that uses them
-- (owner), or under a Teaches heading (teaches), then the details heading and, open, the details.
-- Everything snug: boxes fit their rows. Returns the height used.
W.cReq = UI.Text(craft, 11, S.text)
W.cReq:SetWordWrap(false)
-- a recipe's cost per application, under its Teaches materials, with a search for what's missing
W.cTeachCost = UI.Text(craft, 11, S.text)
W.cTeachCost:SetWordWrap(false)
W.cTeachCostHit = CreateFrame("Frame", nil, craft)
W.cTeachCostHit:SetAllPoints(W.cTeachCost)
W.cTeachCostHit:EnableMouse(true)
W.cTeachCostHit:SetScript("OnEnter", function(self)
  if not W.cTeachCost.tip or not W.cTeachCost:IsShown() then return end
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:SetText("Cost per application", 1, 1, 1)
  GameTooltip:AddLine(W.cTeachCost.tip, S.dim[1], S.dim[2], S.dim[3], true)
  GameTooltip:Show()
end)
W.cTeachCostHit:SetScript("OnLeave", GameTooltip_Hide)
W.cTeachSearch = UI.Button(craft, "Search missing", 104, function(self) if self.fn then self.fn() end end, 20)
W.cTeachSearch.label:SetFont(UI.FONT, 11, "")
W.cTeachSearch:Hide()
W.sheetFlow = function(n, owner, reagN, teaches)
  local SHEET_H = 384
  -- the ways keep a readable width: label, price and button close together
  local SW = math.min(CL_W, 480)
  wbox:SetWidth(SW)
  W.cWaysHead:SetWidth(SW)
  W.cMatHead:SetWidth(SW)
  for _, wr in ipairs(W.cWays) do wr:SetWidth(SW - 2) wr.b:SetWidth(SW - 200) end
  local y = 22 + 2
  local function mats()
    W.cMatHead:ClearAllPoints()
    W.cMatHead:SetPoint("TOPLEFT", craft, "TOPLEFT", 0, -y)
    y = y + (W.matH or 34)
    if W.matsOpen and reagN > 0 then
      local k = math.min(#W.cMats, reagN)
      cbox:ClearAllPoints()
      cbox:SetPoint("TOPLEFT", craft, "TOPLEFT", 8, -y)
      cbox:SetWidth(SW - 16)
      cbox:SetHeight(k * 22 + 4)
      y = y + k * 22 + 4 + 6
    end
  end
  for i, wr in ipairs(W.cWays) do
    if i <= n then
      -- one line when there's no second line (source, price and action read together)
      local two = (wr.b:GetText() or "") ~= ""
      local h = two and WAY_H or 26
      wr:SetHeight(h)
      wr.a:ClearAllPoints()
      if two then wr.a:SetPoint("TOPLEFT", 8, -4) else wr.a:SetPoint("LEFT", 8, 0) end
      wr:ClearAllPoints()
      wr:SetPoint("TOPLEFT", craft, "TOPLEFT", 1, -y)
      y = y + h
      if i == owner and reagN > 0 then mats() end
    end
  end
  -- what crafting it yourself needs, once, under the materials
  local reqText = not teaches and W.cReq:GetText() or ""
  W.cReq:SetShown(reqText ~= "")
  if reqText ~= "" then
    W.cReq:ClearAllPoints()
    W.cReq:SetPoint("TOPLEFT", craft, "TOPLEFT", 8, -(y + 4))
    W.cReq:SetWidth(SW - 16)
    y = y + 22
  end
  wbox:SetHeight(y - 22 + 2)
  y = y + 10
  W.cDetHead:ClearAllPoints()
  W.cDetHead:SetPoint("TOPLEFT", craft, "TOPLEFT", 0, -y)
  y = y + 24
  if teaches and reagN > 0 then
    mats()
    local t = W.cTeachCost:GetText() or ""
    W.cTeachCost:SetShown(t ~= "")
    if t ~= "" then
      W.cTeachCost:ClearAllPoints()
      W.cTeachCost:SetPoint("TOPLEFT", craft, "TOPLEFT", 8, -(y + 4))
      W.cTeachSearch:ClearAllPoints()
      W.cTeachSearch:SetPoint("LEFT", W.cTeachCost, "RIGHT", 10, 0)
      y = y + 26
    end
  else
    W.cTeachCost:Hide() W.cTeachSearch:Hide()
  end
  if not teaches and W.detOpen and W.cDetHead:IsShown() then
    det:ClearAllPoints()
    det:SetPoint("TOPLEFT", craft, "TOPLEFT", 0, -y)
    -- as many Used in rows as fit; the rest are counted under them
    local rows = math.max(2, math.min(#W.cUsed, math.floor((SHEET_H - y - 74 - 22) / 20)))
    -- snug: only the rows it has (none: no Used in at all)
    local have = W.usedCount or rows
    rows = math.min(rows, have)
    ubox:SetHeight(rows * 20 + 4)
    for k, ur in ipairs(W.cUsed) do if k > rows then ur:Hide() end end
    W.usedRows = rows
    y = y + (have > 0 and (74 + rows * 20 + 22) or 40)
  end
  W.sheetH = y
  return y
end

------------------------------------------------------------------------
-- Action row
------------------------------------------------------------------------
W.main = UI.Button(right, "", 120, function() if W.mainClick then W.mainClick() end end, 22, "primary")
W.second = UI.Button(right, "", 100, function() if W.secondClick then W.secondClick() end end, 22)
W.third = UI.Button(right, "", 100, function() if W.thirdClick then W.thirdClick() end end, 22)
-- the hunting view's map, on demand (the zone and creature stay selected)
W.mapBtn = UI.Button(right, "Preview map", 100, function() W.huntMapOpen = not W.huntMapOpen; refresh() end, 22)
W.mapBtn:Hide()
W.note = UI.Text(right, 11, S.dim, "RIGHT")
-- (beside the buttons a long note takes a second line rather than being cut)
W.note:SetWordWrap(true)
if W.note.SetMaxLines then W.note:SetMaxLines(2) end
local function liveTip(f)
  f:HookScript("OnEnter", function(self)
    if not self.tipBody then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.tipTitle or "", 1, 1, 1)
    GameTooltip:AddLine(self.tipBody, S.dim[1], S.dim[2], S.dim[3], true)
    GameTooltip:Show()
  end)
  f:HookScript("OnLeave", GameTooltip_Hide)
end
liveTip(W.checkA); liveTip(W.checkB); liveTip(W.main); liveTip(W.second); liveTip(W.req)
local function action(btn, text, fn, tipTitle, tipBody, enabled)
  btn:Show()
  btn:SetText(text)
  btn:SetWidth(math.max(btn == W.main and 110 or 80, btn.label:GetStringWidth() + 26))
  btn:SetEnabled(enabled ~= false)
  btn.tipTitle, btn.tipBody = tipTitle, tipBody
  if btn == W.main then W.mainClick = fn elseif btn == W.second then W.secondClick = fn else W.thirdClick = fn end
end

------------------------------------------------------------------------
-- Per-view helpers
------------------------------------------------------------------------
local function setCheck(cb, label, get, set, tip)
  cb:Show()
  cb:SetLabel(label)
  cb.tipTitle, cb.tipBody = label, tip
  if cb == W.checkA then W.checkAGet, W.checkASet = get, set else W.checkBGet, W.checkBSet = get, set end
  cb:Refresh()
end
-- which map tabs a view offers; returns the mode to draw
local function mapTabs(avail, default)
  local mode = st().huntMap or default
  if not avail[mode] then mode = default end
  if not avail[mode] then for _, m in ipairs(MODES_MAP) do if avail[m[1]] then mode = m[1] break end end end
  local count, anchor = 0, W.expand
  for _, b in ipairs(W.mapTabs) do if avail[b.key] then count = count + 1 end end
  W.plate:ClearAllPoints()
  W.plate:SetPoint("TOPLEFT", 8, count > 1 and -32 or -8)
  for i = #W.mapTabs, 1, -1 do
    local b = W.mapTabs[i]
    b.ok = avail[b.key] and true or false
    b:SetShown(count > 1 and b.ok)
    if b:IsShown() then
      b:ClearAllPoints()
      b:SetPoint("RIGHT", anchor, "LEFT", -3, 0)
      anchor = b
    end
    b:SetEnabled(b.ok)
    b.mark:SetShown(b.key == mode)
    if b.ok then b.label:SetTextColor(unpack(b.key == mode and S.gold or S.dim)) end
  end
  return mode
end
local function tableRows(rows)
  W.zoneN = #rows
  local n = W.tRows or 5
  W.zoneOffset = math.min(W.zoneOffset, math.max(0, #rows - n))
  for i, r in ipairs(W.zrows) do
    local row = i <= n and rows[i + W.zoneOffset] or nil
    r.row = row or false
    r:SetShown(row ~= nil)
    r:SetSelected(false)
    r.onClick, r.onEnter = nil, nil
  end
end
local function foldState()
  local open = st()["huntFold" .. (sel.src or "")]
  if open == nil then open = sel.src ~= "skin" end
  return open
end

------------------------------------------------------------------------
-- Views
------------------------------------------------------------------------
-- a recipe's colour at a skill
local function diffColor(r, skill)
  if not skill then return nil end
  local o, y, g, gr = r.orange or r.yellow, r.yellow, r.green, r.grey
  if o and skill < o then return "red" end
  if y and skill < y then return "orange" end
  if g and skill < g then return "yellow" end
  if gr and skill < gr then return "green" end
  return "grey"
end
-- Herbs and ore
local function viewNodes(e)
  local both = e.id == "both"
  local entry = nodeEntry(e)
  local rows = rankZones(entry, both)
  local by = st().guideSort
  if by then
    local sorted = {}
    for i, row in ipairs(rows) do sorted[i] = row end
    local key = ({ rate = "rate", gold = "gold", count = "count", loop = "loop" })[by]
    table.sort(sorted, function(a, b)
      local x, y = a[key], b[key]
      if (x ~= nil) ~= (y ~= nil) then return x ~= nil end
      if x and x ~= y then if by == "loop" then return x < y end return x > y end
      return a.name < b.name
    end)
    rows = sorted
  end
  W.tblHead.text:SetText("Zones")
  W.nodeSort:Show()
  W.colName:SetText("Zone   |cffd6b266*|r guide pick")
  local goldSort = by == "gold"
  local compareLoop = W.expanded and not goldSort and by ~= "loop"
  setCols({ compareLoop and "Spots · Loop" or "Spots", "Loop", goldSort and "Max g/h" or nil },
    goldSort and 3 or (by == "loop" and 2) or 1)
  local here = NW.PlayerPos()
  local pick = rows[1]
  if not sel.zone and not by and here then
    for _, row in ipairs(rows) do
      if row.mapID == here and row.count > 0 then pick = row break end
    end
  end
  for _, row in ipairs(rows) do
    if sel.zone and row.name == sel.zone then
      pick = row
      if row.mapID then break end
    end
  end
  tableRows(rows)
  for _, r in ipairs(W.zrows) do
    local row = r.row
    if row then
      zoneText(r.name, row.recommended and "|cffd6b266*|r " or "", row.name)
      r.name:SetTextColor(unpack(row.count > 0 and S.text or S.dim))
      local spotText = row.count > 0 and tostring(row.count) or dash()
      if compareLoop and row.loop then spotText = spotText .. " · " .. fmtTime(row.loop / NW.MOUNT_YPS) end
      r.cells[1]:SetText(spotText)
      r.cells[2]:SetText(row.loop and fmtTime(row.loop / NW.MOUNT_YPS) or dash())
      r.cells[3]:SetText(row.gold and ("~" .. NW.Money(row.gold, true) .. (row.goldPartial and "|cffd17665+|r" or "")) or dash())
      r:SetSelected(row == pick)
      r.onClick = function(self, button)
        sel.zone = self.row.name
        refresh()
        if button == "RightButton" and self.row.count > 0 and W.mainClick then W.mainClick() end
      end
      r.onEnter = function(self)
        local rw = self.row
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(rw.name, 1, 1, 1)
        if rw.recommended then GameTooltip:AddLine("Recommended by farming guides" .. (rw.note and (": " .. rw.note) or ""), S.gold[1], S.gold[2], S.gold[3], true)
        elseif not rw.missing then GameTooltip:AddLine("Found in your own node data", S.dim[1], S.dim[2], S.dim[3]) end
        if rw.missing then GameTooltip:AddLine("Not on your client's map list", S.dim[1], S.dim[2], S.dim[3]) end
        if goldSort then
          GameTooltip:AddLine("Theoretical maximum assumes every spot is up each lap, two items per spot, Auctionator prices and no gathering time.", S.dim[1], S.dim[2], S.dim[3], true)
        else
          GameTooltip:AddLine("Spots are recorded locations. Loop time estimates mounted travel before gathering.", S.dim[1], S.dim[2], S.dim[3], true)
        end
        if rw.mapID and rw.mapID == here then GameTooltip:AddLine("You are in this zone", C.next[1], C.next[2], C.next[3]) end
        if goldSort and rw.goldPartial then GameTooltip:AddLine("Some nodes here have no price yet (+): left out, not counted as zero.", S.bad[1], S.bad[2], S.bad[3], true) end
        if rw.mapID and rw.count > 0 then GameTooltip:AddLine("Right-click: build its route", S.dim[1], S.dim[2], S.dim[3]) end
        GameTooltip:Show()
      end
    end
  end
  if not both then
    setCheck(W.checkA, "Also pick other herbs and ore", function() return st().guideAlsoOthers end,
      function(v) st().guideAlsoOthers = v end, "The route also stops at every other herb and ore your filters allow.")
  end
  -- map
  local row = pick
  local route = row and row.mapID and NW.db.routes[row.mapID]
  local isFocus = route and ((route.focus and route.focus[entry[1]]) or (both and not route.focus)) and #route.stops > 1
  local mode = mapTabs({ known = true, mine = not both, route = true, heat = true }, isFocus and "route" or "known")
  drawArt(row and row.mapID, row and row.name)
  local function p(x, y) return x * MAP_W, -y * MAP_H end
  if row and not row.mapID then
    W.mapNone:SetText("Not on your client's map list")
  elseif row and mode == "route" then
    if isFocus then
      local stp = route.stops
      for i = 1, #stp do
        local pts = i == route.open and {} or NW.LegPoints(route, i)
        for q = 1, #pts - 1 do
          local l = getLine()
          l:SetThickness(2.5)
          l:SetColorTexture(C.route[1], C.route[2], C.route[3], 0.9)
          l:SetStartPoint("TOPLEFT", pvArt, p(pts[q][1], pts[q][2]))
          l:SetEndPoint("TOPLEFT", pvArt, p(pts[q + 1][1], pts[q + 1][2]))
        end
      end
      for _, a in ipairs(stp) do
        local ed = a.kind == "ore" and C.oreEdge or C.herbEdge
        dotAt(a.x, a.y, 7, ed[1], ed[2], ed[3], 1)
      end
      W.caption:SetText(("Your route  ·  %d stops, %s %s%s"):format(#stp, fmtTime(route.seconds or 0), route.open and "each way" or "per loop",
        route.alsoOthers and "  ·  mixed: other herbs and ore you can gather" or ""))
    else
      if row.order and #row.pts <= 400 then
        for i = 1, #row.order do
          local a, b = row.pts[row.order[i]], row.pts[row.order[(i % #row.order) + 1]]
          local l = getLine()
          l:SetThickness(1)
          l:SetColorTexture(1, 1, 1, 0.45)
          l:SetStartPoint("TOPLEFT", pvArt, p(a[3], a[4]))
          l:SetEndPoint("TOPLEFT", pvArt, p(b[3], b[4]))
        end
      end
      W.caption:SetText("Quick loop past every known spot  ·  no route built")
      W.capTip = "Known spots are where nodes have spawned before, not nodes up now."
    end
  elseif row and mode == "mine" then
    local n = drawMine(row.mapID, e.id)
    W.caption:SetText(n > 0 and (TEAL .. "Where you gathered it|r") or "Nothing gathered here yet")
  elseif row and mode == "heat" then
    local bins = {}
    for _, pt in ipairs(row.pts) do
      local bx, by2 = math.floor(pt[3] * 100 / 3), math.floor(pt[4] * 100 / 3)
      local k = bx * 100 + by2
      bins[k] = bins[k] or { bx = bx, by = by2, w = 0 }
      bins[k].w = bins[k].w + 1
    end
    drawBins(bins, 3)
    W.caption:SetText("Known spots per area")
    W.capTip = "Known spots are where nodes have spawned before, not nodes up now."
  elseif row then
    W.caption:SetText(row.count > 0 and (("%d known spots%s"):format(row.count,
      row.loop and ("  ·  loop " .. fmtTime(row.loop / NW.MOUNT_YPS)) or "")) or "No spots saved yet")
    W.capTip = row.count > 0 and ("Known spots are where nodes have spawned before, not nodes up now. The loop is one mounted lap past all of them, no time to gather.") or nil
  end
  if row and row.mapID and mode ~= "mine" and mode ~= "heat" and not (mode == "route" and isFocus) then
    for _, pt in ipairs(row.pts) do
      local ed = pt[5] == "ore" and C.oreEdge or C.herbEdge
      dotAt(pt[3], pt[4], 5, ed[1], ed[2], ed[3], 1)
    end
  end
  -- side
  sideReset(row and row.name or "")
  if row then
    local all = both and row.mapID and #(NW.db.nodes[row.mapID] or {}) or 0
    sideStat("Known spots", tostring(row.count) .. (all > row.count and (DIM .. " of " .. all .. "|r") or ""))
    if row.rate then
      sideStat("Loop", fmtTime(row.loop / NW.MOUNT_YPS))
      if goldSort then sideStat("Theoretical max g/h", row.gold and ("~" .. NW.Money(row.gold, true) .. (row.goldPartial and " |cffd17665+?|r" or "")) or DIM .. "no prices|r") end
    end
    if isFocus then sideStat("Your route", ("%d stops"):format(#route.stops)) end
    local mine = NW.GatherLog and row.mapID and NW.GatherLog.ZoneCount(row.mapID, not both and e.id or nil) or 0
    if mine > 0 then sideStat("You gathered here", TEAL .. mine .. "|r") end
  end
  if route and #route.stops > 1 then
    action(W.second, "Edit route", function() NW.ShowRoutes(row.mapID) end, "Edit route",
      "This zone's saved route in Routes: avoid zones, Optimize loop, Restart.")
  end
  if not row or row.count == 0 then
    local guidance = both and "Gather herbs or mine ore to record spots." or
      (e.nodeKind == "ore" and "Mine this ore to record its spots." or "Gather this herb to record its spots.")
    W.caption:SetText(guidance)
    if NW.MaybeImportPrompt then
      action(W.main, "Import spots", function() NW.MaybeImportPrompt(page, true) end,
        "Import gathering spots", "Optional. Bring in GatherMate2 spots, or gather the material yourself to start recording.")
    end
    return
  end
  action(W.main, "Build route", function()
    if not row.mapID then return end
    -- Routes builds, reviews and starts it; the saved route stays until then
    NW.ProposeRoute({ kind = "nodes", item = e.id, src = sel.src, zone = row.name, map = row.mapID,
      opts = both and {} or { focus = focusOf(entry), alsoOthers = st().guideAlsoOthers } })
  end, "Build route", "Opens it in Routes to review. This zone's saved route changes only when you start the new one.",
    row ~= nil and row.mapID ~= nil and row.count > 0)
end

-- Fishing
local function viewFishing(e)
  local F = NW.FISHING
  local f = F and F.FISH[e.id]
  W.tblHead.text:SetText("Waters")
  W.colName:SetText("Zone")
  setCols({ nil, nil, "Caught" })
  local zones, seen, mine = {}, {}, {}
  for _, z in ipairs(NW.GatherLog and NW.GatherLog.ZonesFor(e.id) or {}) do mine[z.map] = z.n end
  for _, z in ipairs(F and F.zonesFor(e.id) or {}) do
    local name = type(z) == "table" and (z.name or z[1]) or z
    if name and not seen[name] then seen[name] = true; zones[#zones + 1] = { name = name, mapID = zoneID(name) } end
  end
  for m in pairs(mine) do
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    local name = info and info.name
    if name and not seen[name] then seen[name] = true; zones[#zones + 1] = { name = name, mapID = m } end
  end
  for _, z in ipairs(zones) do z.n = z.mapID and mine[z.mapID] or 0 end
  table.sort(zones, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
  local pick = zones[1]
  for _, z in ipairs(zones) do if sel.zone == z.name then pick = z end end
  tableRows(zones)
  for _, r in ipairs(W.zrows) do
    if r.row then
      zoneText(r.name, "", r.row.name)
      r.name:SetTextColor(unpack(S.text))
      r.cells[3]:SetText(r.row.n > 0 and (TEAL .. r.row.n .. "|r") or dash())
      r:SetSelected(r.row == pick)
      r.onClick = function(self) sel.zone = self.row.name; refresh() end
      r.onEnter = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.row.name, 1, 1, 1)
        if self.row.n > 0 then GameTooltip:AddDoubleLine("You caught here", self.row.n, S.dim[1], S.dim[2], S.dim[3], 1, 1, 1) end
        GameTooltip:Show()
      end
    end
  end
  mapTabs({ mine = true }, "mine")
  drawArt(pick and pick.mapID, pick and pick.name)
  local n = pick and pick.mapID and drawMine(pick.mapID, e.id) or 0
  W.caption:SetText(n > 0 and (TEAL .. "Your catches|r") or "Fishing data is by zone, not by spot")
  sideReset(pick and pick.name or "")
  if f then
    sideStat("Fishing skill", f.skill and tostring(f.skill) or DIM .. "unknown|r")
    if f.note then sideStat("When", f.note) end
  end
  if pick and pick.n > 0 then sideStat("You caught here", TEAL .. pick.n .. "|r") end
  if not f then W.note:SetText("Not in Nodewalker's fishing data.") end
  local cskill = NW.ProfSkill and NW.ProfSkill("cooking")
  local used = {}
  for _, rr in ipairs(NW.RECIPES and NW.RECIPES.cooking or {}) do
    for _, re in ipairs(rr.reagents) do if re[1] == e.id then used[#used + 1] = { r = rr, n = re[2] } break end end
  end
  if #used > 0 then
    W.fold:Show()
    W.cN = #used
    W.cOffset = math.max(0, math.min(W.cOffset or 0, #used - W.cRows))
    W.fold.text:SetText("Used in Cooking" .. (#used > W.cRows and ("  ·  %d-%d of %d"):format(W.cOffset + 1, math.min(#used, W.cOffset + W.cRows), #used) or ""))
    W.fold.c1:SetText("Uses"); W.fold.c2:SetText("Learn"); W.fold.c3:SetText("Grey"); W.fold.n:SetText("")
    for i, r in ipairs(W.crows) do
      local u = i <= W.cRows and used[i + W.cOffset] or nil
      r:SetShown(u ~= nil)
      r.npc = nil
      if u then
        local col = cskill and diffColor(u.r, cskill)
        r.name:SetText((SKILL_HEX[col] or "") .. u.r.name .. "|r")
        r.lvl:SetText(u.n)
        r.ch:SetText(u.r.orange or u.r.yellow or "?")
        r.req:SetText(u.r.grey or "?")
        r.extra:SetText("")
        r:SetSelected(false)
      end
    end
  end
  action(W.main, "Fishing + Cooking plan", function() if NW.OpenFishCook then NW.OpenFishCook() end end, nil, nil, NW.OpenFishCook ~= nil)

end

-- Skinning and creature loot: Hunting Grounds
local function huntOpts(method)
  local o = { elites = st().huntElites or false }
  if method == "skin" and st().huntSkill ~= false then o.skill = NW.ProfSkill and NW.ProfSkill("skinning") or nil end
  return o
end
local function lv(lo, hi)
  if not lo then return "?" end
  if not hi or lo == hi then return tostring(lo) end
  return lo .. "-" .. hi
end
local function sameXY(a, b) return a and b and math.abs(a.x - b.x) < 1e-4 and math.abs(a.y - b.y) < 1e-4 end
local function viewHunt(e, method)
  local g = H.Grounds(e.id, method, huntOpts(method))
  local zones = H.Sort(g.zones, st().huntSort or "density", e.id)
  if st().huntSort == "mine" then
    local f = {}
    for _, z in ipairs(zones) do if z.mapID and NW.GatherLog.ZoneCount(z.mapID, e.id) > 0 then f[#f + 1] = z end end
    zones = f
  end
  local skill = NW.ProfSkill and NW.ProfSkill("skinning")
  local OBJ = method == "obj"
  local GOT = method == "skin" and "Skinned" or (OBJ and "Picked" or "Looted")
  -- skinning and creature loot: the map stays hidden until asked for
  W.huntCollapsed = not OBJ and not W.huntMapOpen
  W.cRows = W.huntCollapsed and 14 or 3
  W.tblHead.text:SetText(OBJ and "Zones" or "Grounds")
  W.huntSort:Show()
  W.colName:SetText("Zone")
  if method == "skin" then setCols({ "Spawns", "Skill", GOT }, 1) elseif OBJ then setCols({ "", "Spots", GOT }, 2) else setCols({ "Level", "Spawns", GOT }, 2) end
  local pick = zones[1]
  for _, z in ipairs(zones) do if sel.zone == z.name then pick = z end end
  local hunt = H.Route()
  tableRows(zones)
  for _, r in ipairs(W.zrows) do
    local z = r.row
    if z then
      local active = hunt and hunt.item == e.id and hunt.method == method and hunt.zone == z.name
      zoneText(r.name, active and "|cff5fd4e0›|r " or "", z.name)
      r.name:SetTextColor(unpack(z.mapID and S.text or S.dim))
      local mine = z.mapID and NW.GatherLog and NW.GatherLog.ZoneCount(z.mapID, e.id) or 0
      if method == "skin" then
        local req = H.SkinReq(z.maxL)
        r.cells[1]:SetText(z.n)
        r.cells[2]:SetText(req and ((SKILL_HEX[NW.SkillColor(req, skill)] or "") .. req .. "|r") or dash())
      else
        r.cells[1]:SetText(OBJ and "" or lv(z.minL, z.maxL))
        r.cells[2]:SetText(z.n)
      end
      r.cells[3]:SetText(mine > 0 and (TEAL .. mine .. "|r") or dash())
      r:SetSelected(z == pick)
      r.onClick = function(self) sel.zone = self.row.name; sel.ground, sel.npc, W.cOffset = nil, nil, 0; refresh() end
      r.onEnter = function(self)
        local zz = self.row
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(zz.name, 1, 1, 1)
        if not OBJ then GameTooltip:AddDoubleLine("Creature levels", lv(zz.minL, zz.maxL), S.dim[1], S.dim[2], S.dim[3], 1, 1, 1) end
        GameTooltip:AddDoubleLine(OBJ and "Known spots" or "Known spawn points", zz.n, S.dim[1], S.dim[2], S.dim[3], 1, 1, 1)
        if not OBJ then GameTooltip:AddDoubleLine("Expected per clear", ("~%d"):format(math.floor(zz.w + 0.5)), S.dim[1], S.dim[2], S.dim[3], 1, 1, 1) end
        GameTooltip:AddDoubleLine(OBJ and "Areas" or "Hunting grounds", #zz.grounds, S.dim[1], S.dim[2], S.dim[3], 1, 1, 1)
        local m2 = zz.mapID and NW.GatherLog and NW.GatherLog.ZoneCount(zz.mapID, e.id) or 0
        if m2 > 0 then GameTooltip:AddDoubleLine("You collected here", m2, 0.35, 0.75, 0.72, 1, 1, 1) end
        if method == "skin" then GameTooltip:AddLine("Skill: the most any creature here needs (Classic rule).", S.dim[1], S.dim[2], S.dim[3], true) end
        GameTooltip:AddLine(GOT .. ": what you've collected here yourself.", S.dim[1], S.dim[2], S.dim[3], true)
        if not zz.mapID then GameTooltip:AddLine("Not on your client's map list", S.bad[1], S.bad[2], S.bad[3]) end
        GameTooltip:AddLine(OBJ and "Classic data (pfQuest): spots may differ in WoW Forever." or "Classic data (pfQuest, cMaNGOS): creatures and chances may differ in WoW Forever.", S.dim[1], S.dim[2], S.dim[3], true)
        GameTooltip:Show()
      end
    end
  end
  -- what's selected inside the zone: a hunting ground, a creature
  local ground
  if pick and sel.ground then
    for _, gr in ipairs(pick.grounds) do if sameXY(gr, sel.ground) then ground = gr end end
    if not ground then sel.ground = nil end
  end
  local chance = {}
  for _, sr in ipairs(H.Sources(e.id, method)) do chance[sr.npc] = sr end
  local list = {}
  if pick then
    for npc, n in pairs((ground or pick).npcs) do if chance[npc] then list[#list + 1] = { u = H.Unit(npc), n = n, s = chance[npc] } end end
    table.sort(list, function(a, b) return a.n * a.s.chance > b.n * b.s.chance end)
  end
  local npcSel
  if sel.npc then
    for _, c in ipairs(list) do if c.u and c.u.npc == sel.npc then npcSel = c end end
    if not npcSel then sel.npc = nil end
  end
  -- the fold: creatures in the zone, or in the selected ground
  local open = true
  W.fold:Show()
  W.cN = #list
  W.cOffset = math.max(0, math.min(W.cOffset or 0, #list - W.cRows))
  W.fold.text:SetText((ground and (OBJ and "Objects here" or "Creatures in this ground") or (method == "skin" and "Creatures to skin" or (OBJ and "Objects" or "Creatures")))
    .. (#list > W.cRows and ("  ·  %d-%d of %d"):format(W.cOffset + 1, math.min(#list, W.cOffset + W.cRows), #list) or ("  ·  " .. #list)))
  W.fold.c1:SetText(OBJ and "" or "Level"); W.fold.c2:SetText("Chance"); W.fold.c3:SetText(method == "skin" and "Skill" or ""); W.fold.n:SetText("Spawns")
  local shown = 0
  for i, r in ipairs(W.crows) do
    local c = open and i <= W.cRows and list[i + W.cOffset]
    r:SetShown(c and true or false)
    r.npc = c and c.u and c.u.npc or nil
    if c and c.u then
      shown = i
      local u = c.u
      r:SetSelected(npcSel == c)
      r.name:SetText(u.name)
      r.lvl:SetText(OBJ and "" or lv(u.min, u.max))
      r.ch:SetText(H.ChanceText(c.s.chance))
      r.extra:SetText(c.n)
      if method == "skin" then
        local req = H.SkinReq(u.max)
        r.req:SetText((SKILL_HEX[NW.SkillColor(req, skill)] or "") .. req .. "|r")
      else
        r.req:SetText("")
      end
      r.onEnter = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(u.name, 1, 1, 1)
        local kind = (H.TYPE[u.type] or "") .. ((u.rank and u.rank > 0) and ("  ·  " .. (H.RANK[u.rank] or "")) or "")
        if kind ~= "" and not OBJ then GameTooltip:AddLine(kind, S.dim[1], S.dim[2], S.dim[3]) end
        if not OBJ then GameTooltip:AddDoubleLine("Level", lv(u.min, u.max), S.dim[1], S.dim[2], S.dim[3], 1, 1, 1) end
        GameTooltip:AddDoubleLine(method == "skin" and "Skinning gives it" or (OBJ and "Gives it" or "Drops it (ordinary loot)"), H.ChanceText(c.s.chance, true) .. (c.s.calc and " (calculated)" or ""), S.dim[1], S.dim[2], S.dim[3], 1, 1, 1)
        if c.s.max and c.s.max > 1 then GameTooltip:AddDoubleLine("Each time", c.s.min .. "-" .. c.s.max, S.dim[1], S.dim[2], S.dim[3], 1, 1, 1) end
        if method == "skin" then GameTooltip:AddDoubleLine("Skinning needed", H.SkinReq(u.max) .. " (Classic rule)", S.dim[1], S.dim[2], S.dim[3], 1, 1, 1) end
        GameTooltip:AddDoubleLine(ground and "Known spawns in this ground" or "Known spawns here", c.n, S.dim[1], S.dim[2], S.dim[3], 1, 1, 1)
        if u.respawn and u.respawn > 0 then GameTooltip:AddDoubleLine("Respawn (Classic)", ("~%d min"):format(math.ceil(u.respawn / 60)), S.dim[1], S.dim[2], S.dim[3], 1, 1, 1) end
        local mine = NW.GatherLog and NW.GatherLog.Npc(u.npc)
        if mine and (mine.skin + mine.loot + (mine.obj or 0)) > 0 then
          local got = mine.items[e.id] or 0
          local times = method == "skin" and mine.skin or (OBJ and (mine.obj or 0) or mine.loot)
          GameTooltip:AddLine(" ")
          GameTooltip:AddLine("Your own log (not the server's drop rate)", 0.35, 0.75, 0.72)
          GameTooltip:AddDoubleLine(method == "skin" and "You skinned" or (OBJ and "You picked" or "You looted"), times .. "x", S.dim[1], S.dim[2], S.dim[3], 1, 1, 1)
          GameTooltip:AddDoubleLine("It gave you", got, S.dim[1], S.dim[2], S.dim[3], 1, 1, 1)
          if times >= 10 then GameTooltip:AddDoubleLine("Each time", ("%.2f"):format(got / times), S.dim[1], S.dim[2], S.dim[3], 1, 1, 1) end
        end
        GameTooltip:AddLine(OBJ and "Classic data (pfQuest)" or "Classic data (pfQuest, cMaNGOS)", S.dim[1], S.dim[2], S.dim[3])
        GameTooltip:AddLine(npcSel == c and (OBJ and "Click: show all objects" or "Click: show all creatures") or "Click: show only its spawns on the map", S.gold[1], S.gold[2], S.gold[3])
        GameTooltip:Show()
      end
    end
  end
  -- (hidden without Skinning, where it does nothing; the setting is kept)
  local skinChk = method == "skin" and skill ~= nil
  if skinChk then
    setCheck(W.checkA, "Only what I can skin", function() return st().huntSkill ~= false end,
      function(v) st().huntSkill = v end, "Leaves out creatures above your Skinning skill (Classic rule: level × 5 from level 20).")
  end
  if not OBJ then setCheck(skinChk and W.checkB or W.checkA, "Include elites and rares", function() return st().huntElites end, function(v) st().huntElites = v end) end
  -- clicks: a ground on the map, a creature in the list, the map's empty space
  W.onHot = function(gr)
    if not gr then return end
    if sameXY(gr, sel.ground) then sel.ground = nil else sel.ground = { x = gr.x, y = gr.y } end
    sel.npc, W.cOffset = nil, 0
    refresh()
  end
  W.onCreature = function(npc)
    sel.npc = sel.npc ~= npc and npc or nil
    refresh()
  end
  W.onMapClick = function()
    if sel.ground or sel.npc then sel.ground, sel.npc = nil, nil; refresh() end
  end
  -- map
  local plan = pick and H.Plan(pick) or {}
  local active = hunt and hunt.item == e.id and hunt.method == method and pick and hunt.zone == pick.name
  local mode = mapTabs({ known = true, mine = true, route = true, heat = true }, active and "route" or "heat")
  drawArt(pick and pick.mapID, pick and pick.name)
  if pick and not pick.mapID then W.mapNone:SetText("Not on your client's map list") end
  local function groundOf(st2)
    for _, gr in ipairs(pick.grounds) do if sameXY(gr, st2) then return gr end end
  end
  if pick and pick.mapID then
    if npcSel and mode ~= "mine" and mode ~= "route" then
      -- one creature: only its spawns, the grounds faint behind them
      for _, gr in ipairs(pick.grounds) do ring(gr, "hunted") end
      local pts = H.SpawnsIn(npcSel.u.npc, pick.name)
      for _, c in ipairs(pts) do dotAt(c[1], c[2], 6, 0.95, 0.82, 0.50, 0.95) end
      W.caption:SetText(("%s  ·  %d known %s  ·  Classic data"):format(npcSel.u.name, #pts, OBJ and "spots" or "spawn points"))
      W.capTip = OBJ and "Where it spawned in WoW Classic. Not where one is now." or "Where this creature spawned in WoW Classic. Not where one is now. Click it again in the list, or Show all, for every creature."
    elseif mode == "known" or mode == "heat" then
      if mode == "known" then
        for _, b in pairs(pick.bins) do
          for _, c in ipairs(b.cells) do dotAt(c[1], c[2], 4, 0.85, 0.72, 0.45, 0.8) end
        end
        W.caption:SetText(OBJ and "Known spots  ·  Classic data" or "Known spawn points  ·  Classic data")
      else
        drawBins(pick.bins, 3)
        W.caption:SetText(OBJ and "Known spots per area  ·  Classic data" or "Expected per clear  ·  Classic data")
      end
      W.capTip = OBJ and "Where it spawned in WoW Classic, not objects up now. Click a ring to select that area." or "Where creatures that give it spawned in WoW Classic; the heatmap weights each spawn by its drop chance and count. Not creatures alive now. Click a ring to select that hunting ground."
      for i, gr in ipairs(pick.grounds) do
        ring(gr, gr == ground and "selected" or "plain")
        hot(gr, gr, method, (OBJ and "Area " or "Hunting ground ") .. i, gr)
      end
    elseif mode == "mine" then
      local n = drawMine(pick.mapID, e.id)
      if ground then ring(ground, "selected") end
      W.caption:SetText(n > 0 and (TEAL .. "Where you collected it|r") or "Nothing collected here yet")
      W.capTip = n > 0 and "Your own gathering log: where you skinned, looted or picked it. Purchases, mail and trades aren't counted." or nil
    else
      local stops, states, cur = plan, nil, 1
      if active then
        stops, states, cur = hunt.stops, {}, hunt.cur
        for i in ipairs(hunt.stops) do states[i] = H.State(i) end
      end
      drawRoute(stops, states, cur)
      for i, s2 in ipairs(stops) do
        local gr = groundOf(s2)
        if gr and gr == ground then ring(s2, "selected") end
        hot(s2, gr or { npcs = {}, n = s2.n, respawn = s2.respawn }, method, "Ground " .. i .. (states and states[i] and ("  ·  " .. states[i]) or ""), gr)
      end
      local len = H.Length(pick.mapID, stops)
      W.caption:SetText(#stops == 1 and (OBJ and "One area" or "One area: stay and hunt") or
        (("%d %s  ·  ~%d yd loop, straight lines"):format(#stops, OBJ and "areas" or "grounds", len and math.floor(len / 10 + 0.5) * 10 or 0)))
      W.capTip = (OBJ and "Areas" or "Hunting grounds") .. " from Classic spawn data. Distances are straight lines, not paths. Click a ring to select it."
    end
  end
  -- side column: the creature, else the ground, else the route, else the zone
  local inRoute = ground and active and H.StopFor(ground)
  if npcSel then
    local u = npcSel.u
    sideReset(u.name)
    if not OBJ then sideStat("Level", lv(u.min, u.max) .. ((u.rank and u.rank > 0) and ("  " .. (H.RANK[u.rank] or "")) or "")) end
    sideStat(method == "skin" and "Skinning gives it" or (OBJ and "Gives it" or "Drops it"), H.ChanceText(npcSel.s.chance, true) .. (npcSel.s.calc and " (calculated)" or ""))
    if method == "skin" then
      local req = H.SkinReq(u.max)
      sideStat("Skinning needed", (SKILL_HEX[NW.SkillColor(req, skill)] or "") .. req .. "|r")
    end
    sideStat(OBJ and "Known spots here" or "Known spawns here", tostring(#H.SpawnsIn(u.npc, pick.name)))
    local mine = NW.GatherLog and NW.GatherLog.Npc(u.npc)
    if mine and (mine.skin + mine.loot + (mine.obj or 0)) > 0 then
      sideStat(method == "skin" and "You skinned" or (OBJ and "You picked" or "You looted"), TEAL .. ((method == "skin" and mine.skin or (OBJ and mine.obj or mine.loot)) .. "x") .. "|r")
    end
    sideButton("showAll", function() sel.npc, sel.ground = nil, nil; refresh() end)
  elseif ground then
    local idx
    for i, gr in ipairs(pick.grounds) do if gr == ground then idx = i end end
    sideReset((OBJ and "Area " or "Ground ") .. (idx or ""))
    if not OBJ then sideStat("Creature levels", lv(ground.minL, ground.maxL)) end
    sideStat(OBJ and "Spots" or "Spawn points", tostring(ground.n))
    if method == "skin" and ground.maxL then
      local req = H.SkinReq(ground.maxL)
      sideStat("Skinning needed", (SKILL_HEX[NW.SkillColor(req, skill)] or "") .. req .. "|r")
    end
    if ground.respawn then sideStat("Respawn (Classic)", ("~%d min"):format(math.ceil(ground.respawn / 60))) end
    -- your own collecting inside this ground
    local mineHere = 0
    for _, sp in ipairs(NW.GatherLog and NW.GatherLog.Spots(pick.mapID, e.id) or {}) do
      local dx, dy = (sp.x - ground.x) / ground.rx, (sp.y - ground.y) / ground.ry
      if dx * dx + dy * dy <= 1 then mineHere = mineHere + sp.n end
    end
    if mineHere > 0 then sideStat("You collected here", TEAL .. mineHere .. "|r") end
    if inRoute and inRoute ~= hunt.cur then sideButton("startHere", function() H.SetStart(inRoute); refresh() end) end
    sideButton("showAll", function() sel.npc, sel.ground = nil, nil; refresh() end)
  elseif active then
    sideReset("Route")
    local here = H.Here()
    sideStat("Ground", ("%d of %d"):format(hunt.cur, #hunt.stops) .. (here == hunt.cur and "  |cff94ba78here|r" or ""))
    if #hunt.stops > 1 then sideButtons() end
    for i = 1, #hunt.stops do
      local back = H.Revisit(i)
      if back and i ~= hunt.cur then sideStat("Ground " .. i, back > 0 and ("back ~%d min"):format(math.ceil(back / 60)) or "back now") break end
    end
    local sess = NW.GatherLog and NW.GatherLog.Session(e.id) or 0
    if sess > 0 then sideStat("This session", TEAL .. sess .. "|r") end
    if #hunt.stops > 2 then sideButton("reverse", function() H.Reverse(); refresh() end) end
    if hunt.custom then sideButton("restore", function() H.Start(e.id, method, pick); refresh() end) end
  else
    sideReset(pick and pick.name or "")
    if pick then
      if not OBJ then sideStat("Creature levels", lv(pick.minL, pick.maxL)) end
      sideStat(OBJ and "Areas" or "Hunting grounds", tostring(#pick.grounds))
      sideStat(OBJ and "Spots" or "Spawn points (Classic)", tostring(pick.n))
      if plan[1] and plan[1].respawn then sideStat("Respawn (Classic)", ("~%d min"):format(math.ceil(plan[1].respawn / 60))) end
      local mine = pick.mapID and NW.GatherLog and NW.GatherLog.ZoneCount(pick.mapID, e.id) or 0
      if mine > 0 then sideStat("You collected here", TEAL .. mine .. "|r") end
    end
  end
  -- note: empty lists, filtered creatures
  local outN = 0
  for _, n in pairs(g.out or {}) do outN = outN + n end
  if #zones == 0 then
    W.mapNone:SetText(st().huntSort == "mine" and "You haven't collected it anywhere yet."
      or (outN > 0 and "No creatures left with these filters." or (OBJ and "No known spots outdoors." or "No known spawns outdoors.")))
  elseif g.out and g.out.skill then
    W.note:SetText(("%d creature%s need more Skinning"):format(g.out.skill, g.out.skill == 1 and "" or "s"))
  end
  -- actions: a selected ground first, then the route
  local ok = pick ~= nil and pick.mapID ~= nil
  if ground then
    action(W.main, "Farm this area", function() NW.ProposeRoute(H.Propose(e.id, method, pick, huntOpts(method), ground)) end,
      "Farm this area", OBJ and "A route of just this area. Opens in Routes to review and start." or "A route of just this hunting ground: stay and hunt. Opens in Routes to review and start.", ok)
    if active then
      if inRoute then
        action(W.second, "Remove from route", function() H.RemoveStop(inRoute); refresh() end)
      else
        action(W.second, "Add to route", function() H.AddGround(ground); refresh() end, "Add to route", "Joins the loop where it adds the least distance.")
      end
    end
    action(W.third, "Show on world map", function() if NW.PinMap then NW.PinMap(pick.mapID, ground.x * 100, ground.y * 100, OBJ and M.Name(e) or "Hunting ground") end end)
  else
    if active then
      action(W.main, "Stop route", function() H.Stop(); refresh() end)
      if W.note:GetText() == "" then W.note:SetText("Next and Skip are in the session panel too") end
    else
      action(W.main, #plan > 1 and (OBJ and "Build route" or "Build hunting route") or (OBJ and "Farm here" or "Hunt here"), function()
        if pick then NW.ProposeRoute(H.Propose(e.id, method, pick, huntOpts(method))) end
      end, OBJ and "Route" or "Hunting route", OBJ and "Circles the densest areas of known spots, nearest first. Opens in Routes to review. Straight-line distances, not paths." or "Circles the densest hunting grounds, nearest first. Opens in Routes to review; your current hunt stays until you start the new one. Straight-line distances, not paths. Click a ring on the map to farm one ground.",
        ok and #plan > 0)
    end
    action(W.second, "Show on world map", function()
      local s2 = (active and hunt.stops[hunt.cur]) or plan[1]
      if s2 and NW.PinMap then NW.PinMap(pick.mapID, s2.x * 100, s2.y * 100, OBJ and M.Name(e) or "Hunting ground") end
    end, nil, nil, ok and plan[1] ~= nil)
  end
  if not OBJ then
    W.mapBtn:Show()
    W.mapBtn:SetText(W.huntMapOpen and "Hide map" or "Preview map")
    W.mapBtn:SetWidth(math.max(80, W.mapBtn.label:GetStringWidth() + 26))
    W.mapBtn:SetEnabled(ok)
  end
  -- with the map hidden, its message goes beside the buttons
  if W.huntCollapsed and W.note:GetText() == "" then W.note:SetText(W.mapNone:GetText() or "") end
end
do -- time it for /nw perf (a no-op unless timings are on)
  local inner = viewHunt
  viewHunt = function(e, method)
    local t0 = NW.PerfStart()
    inner(e, method)
    NW.PerfStop("Finder hunt view (grounds, list and map)", t0)
  end
end

-- Vendors
local function viewVendor(e)
  local SR = NW.SRC
  local list = {}
  local fac = UnitFactionGroup and UnitFactionGroup("player")
  local myF = fac == "Alliance" and "A" or fac == "Horde" and "H" or ""
  for _, npc in ipairs(SR and SR.vendors[e.id] or {}) do
    local u = H.Unit(npc)
    local at = SR.vendorAt[npc]
    if u and at then
      local zname = SR.zones[at[1]]
      local ok = u.fac == "" or myF == "" or u.fac:find(myF, 1, true) ~= nil
      list[#list + 1] = { u = u, zone = zname, x = at[2], y = at[3], ok = ok, mapID = zoneID(zname) }
    end
  end
  -- WoW Forever vendors the Classic data doesn't have, with their cost
  for _, v in ipairs(SR and SR.fvendors and SR.fvendors[e.id] or {}) do
    local zname = SR.zones[v[2]]
    list[#list + 1] = { u = { name = v[1], fac = v[5] or "" }, zone = zname, x = v[3], y = v[4], ok = true, mapID = zoneID(zname),
      cost = v[6] ~= "" and v[6] or nil, forever = true }
  end
  table.sort(list, function(a, b)
    if a.ok ~= b.ok then return a.ok end
    if a.zone ~= b.zone then return a.zone < b.zone end
    return a.u.name < b.u.name
  end)
  W.tblHead.text:SetText("Vendors")
  W.colName:SetText("Vendor")
  setCols({ nil, nil, "Zone" }, 0)
  local pick = list[1]
  for _, v in ipairs(list) do if sel.zone == v.u.name then pick = v end end
  tableRows(list)
  for _, r in ipairs(W.zrows) do
    local v = r.row
    if v then
      r.name:SetText(v.u.name)
      r.name:SetTextColor(unpack(v.ok and S.text or S.dim))
      r.cells[3]:SetText(v.zone)
      r:SetSelected(v == pick)
      r.onClick = function(self) sel.zone = self.row.u.name; refresh() end
      r.onEnter = function(self)
        local vv = self.row
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(vv.u.name, 1, 1, 1)
        GameTooltip:AddLine(("%s  %.1f, %.1f"):format(vv.zone, vv.x, vv.y), S.dim[1], S.dim[2], S.dim[3])
        if not vv.ok then GameTooltip:AddLine("Other faction", S.bad[1], S.bad[2], S.bad[3]) end
        if vv.cost then GameTooltip:AddLine(vv.cost, 1, 1, 1) end
        GameTooltip:AddLine(vv.forever and "WoW Forever" or "Classic data", S.dim[1], S.dim[2], S.dim[3])
        GameTooltip:Show()
      end
    end
  end
  mapTabs({ known = true }, "known")
  drawArt(pick and pick.mapID, pick and pick.zone)
  if pick and pick.mapID then
    dotAt(pick.x / 100, pick.y / 100, 11, 0.84, 0.70, 0.40, 1)
    for _, v in ipairs(list) do
      if v ~= pick and v.mapID == pick.mapID then dotAt(v.x / 100, v.y / 100, 7, 0.66, 0.55, 0.36, 0.9) end
    end
  elseif pick then
    W.mapNone:SetText(pick.zone .. " isn't on your client's map list")
  end
  W.caption:SetText(#list > 0 and ("Vendor locations  ·  " .. (pick and pick.forever and "WoW Forever" or "Classic data")) or "")
  sideReset(pick and pick.u.name or "")
  if pick then
    sideStat("Where", ("%s  %.0f, %.0f"):format(pick.zone, pick.x, pick.y))
    if not pick.ok then sideStat("Faction", "|cffd17665Other faction|r") end
  end
  local vp = NW.BuyPrice and NW.BuyPrice(e.id)
  if pick and pick.cost then sideStat("Cost", pick.cost)
  else sideStat("Vendor price", vp and NW.Money(vp) or DIM .. "visit a vendor|r") end
  if #list == 0 then W.mapNone:SetText("Sold by vendors; no vendor locations in Nodewalker's data.") end
  action(W.main, "Show on map", function()
    if pick and pick.mapID and NW.PinMap then NW.PinMap(pick.mapID, pick.x, pick.y, pick.u.name) end
  end, nil, nil, pick ~= nil and pick.mapID ~= nil)
end

-- Recipes: who drops the recipe, where, and the chance (instances have no map)
W.viewDrop = function(e)
  local list = {}
  local drops = M.RecipeDrops(e.id)
  for _, d in ipairs(drops) do
    list[#list + 1] = { d = d, mapID = d.zone and zoneID(d.place) or nil }
  end
  W.tblHead.text:SetText("Dropped by")
  W.colName:SetText("Creature")
  setCols({ nil, nil, "Chance" }, 0)
  local pick = list[1]
  for _, v in ipairs(list) do if sel.zone == v.d.npc then pick = v end end
  tableRows(list)
  for _, r in ipairs(W.zrows) do
    local v = r.row
    if v then
      r.name:SetText(v.d.name)
      r.name:SetTextColor(unpack(S.text))
      r.cells[3]:SetText(H.ChanceText(v.d.chance, true))
      r:SetSelected(v == pick)
      r.onClick = function(self) sel.zone = self.row.d.npc; refresh() end
      r.onEnter = function(self)
        local d = self.row.d
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(d.name, 1, 1, 1)
        if d.place ~= "" then GameTooltip:AddLine(d.zone and ("%s  %.1f, %.1f"):format(d.place, d.x, d.y) or d.place, S.dim[1], S.dim[2], S.dim[3]) end
        GameTooltip:AddLine("Classic data", S.dim[1], S.dim[2], S.dim[3])
        GameTooltip:Show()
      end
    end
  end
  mapTabs({ known = true }, "known")
  local d = pick and pick.d
  drawArt(pick and pick.mapID, d and d.place)
  if pick and pick.mapID then
    dotAt(d.x / 100, d.y / 100, 11, 0.84, 0.70, 0.40, 1)
  elseif d and d.zone then
    W.mapNone:SetText(d.place .. " isn't on your client's map list")
  elseif d then
    W.mapNone:SetText(d.place ~= "" and ("Inside " .. d.place) or "Location not in Nodewalker's data")
  else
    W.mapNone:SetText("World drop: no creature drops it often. Check the auction house.")
  end
  W.caption:SetText(#list > 0 and "Drop chances  ·  Classic data" or "")
  sideReset(d and d.name or "World drop")
  if d then
    if d.place ~= "" then sideStat("Where", d.zone and ("%s  %.0f, %.0f"):format(d.place, d.x, d.y) or d.place) end
    sideStat("Level", (d.min == d.max or not d.max) and tostring(d.min) or (d.min .. "-" .. d.max))
    sideStat("Chance", H.ChanceText(d.chance, true))
  end
  if drops.world > 0 then sideStat("World drop", ("%d more creature%s, rarely"):format(drops.world, drops.world == 1 and "" or "s")) end
  action(W.main, "Show on map", function()
    if pick and pick.mapID and NW.PinMap then NW.PinMap(pick.mapID, d.x, d.y, d.name) end
  end, nil, nil, pick ~= nil and pick.mapID ~= nil)
end


-- an item's name, or "item <id>" while the game hasn't sent it (asked for once;
-- the Finder refreshes when it arrives)
local namesPending = false
local function craftName(id)
  local n = NW.ItemName(id)
  if n then return n end
  namesPending = true
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return "item " .. id
end
local function namesArrived() local p = namesPending namesPending = false return p end

-- The materials line: reagent icons (count for what you're making, red edge when short), what's
-- missing and its cost, and the list's toggle; open, the table with need, have and missing.
W.fillMats = function(reag, crafts, cost, unknown, label)
  local mh = W.cMatHead
  mh:SetShown(#reag > 0)
  local open = W.matsOpen and #reag > 0
  W.cPrev:Begin()
  local miss = 0
  for _, re in ipairs(reag) do
    local need = re[2] * crafts
    local have = NW.ItemCount(re[1]) or 0
    local m = math.max(0, need - have)
    if m > 0 then miss = miss + 1 end
    local ic = W.cPrev:Add(re[1], need, m > 0 and "short" or "ok")
    ic.ctx.have, ic.ctx.missing = have, m > 0 and m or nil
  end
  -- up to 8 a row; more wrap and the line grows down (never up into the row above)
  local n = W.cPrev:Finish(math.min(#reag, 8) * 31)
  W.cPrev:ClearAllPoints()
  W.cPrev:SetPoint("TOPLEFT", mh, "TOPLEFT", 26, -4)
  W.matH = open and 34 or (34 + (n - 1) * 31)
  mh:SetHeight(W.matH)
  -- open: the rows replace the icons
  W.cPrev:SetShown(not open)
  mh.text:ClearAllPoints()
  mh.text:SetPoint("LEFT", W.cPrev, "TOPRIGHT", 8, -13)
  mh.text:SetText(label or "")
  mh.sign:SetText((open and "–  " or "+  ") .. "Materials")
  mh.sum:SetText(miss == 0 and (S.HEX.good .. "All in your bags|r") or ("%d missing"):format(miss))
  W.cbox:SetShown(open)
  for i, mr in ipairs(W.cMats) do
    local re = open and reag[i]
    mr:SetShown(re and true or false)
    if re then
      local need = re[2] * crafts
      local have = NW.ItemCount(re[1]) or 0
      local m = math.max(0, need - have)
      mr.id, mr.missing, mr.need, mr.have = re[1], m > 0 and m or nil, need, have
      mr.icon:SetTexture(NW.ItemIcon(re[1]))
      mr.name:SetText(craftName(re[1]))
      local _, psrc = NW.Price(re[1])
      mr.count:SetText((psrc == "vendor" and m > 0 and "|cff938c80Vendor|r  " or "") .. (m == 0 and ("|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12:0:0|t |cff94ba78%d|r"):format(need)
        or ("%s%d|r |cff938c80/ %d|r"):format(have > 0 and "|cffe0dbd0" or "|cffd17665", math.min(have, need), need)))
    end
  end
end

-- Crafting: the ways to get it first (buy it, craft it, have it crafted, vendor, farm), each
-- with its price and action; the materials folded under them; the recipe's details folded
-- beside them. Cheapest only among complete prices you can use.
local function viewCraft(e)
  local r, key = NW.RecipeFor(e.id)
  ws:Hide()
  craft:Show()
  W.cDetHead.text:SetText("Recipe details")
  local p = r and NW.PROF_BY_KEY[key]
  local pname = p and p.name or (key or "the profession")
  local skill = key and NW.ProfSkill and NW.ProfSkill(key)
  local req = r and (r.orange or r.yellow)
  -- how many: the target's remaining (the amount a plan or a reagent link brought), else one
  local goal = M.Goal(e.id)
  local want = goal and M.Progress(goal).remaining or (sel.need or 0)
  local n = want > 0 and want or 1
  local crafts = r and math.ceil(n / (r.yield or 1)) or 1
  -- the reagents: what's missing and what it costs
  local missingList, buyCost, buyUnknown = {}, 0, false
  if r then
    for _, re in ipairs(r.reagents) do
      local miss = math.max(0, re[2] * crafts - NW.ItemCount(re[1]))
      if miss > 0 then
        missingList[#missingList + 1] = { id = re[1], n = miss }
        local pr, src = NW.Price(re[1])
        if pr and src ~= "est" then buyCost = buyCost + pr * miss else buyUnknown = true end
      end
    end
  end
  local vendorP, ahP = NW.PriceParts(e.id)
  local hasAH = NW.HasAuctionator and NW.HasAuctionator()
  local function money(c, partial) return NW.Money(c, "mid") .. (partial and " |cffd17665+?|r" or "") end
  local NOPRICE = "|cffd17665No price|r"
  local function searchMissing()
    local q = {}
    for _, m in ipairs(missingList) do
      local _, src = NW.Price(m.id)
      local nm = NW.ItemName(m.id)
      if nm and src ~= "vendor" then q[#q + 1] = { nm, m.n } end
    end
    if NW.SearchAH then NW.SearchAH(q) end
  end
  -- the ways, in the order you'd consider them
  local ways = {}
  -- buy it ready-made
  if hasAH or ahP then
    ways[#ways + 1] = { "Buy ready-made", not ahP and "Auctionator has no price yet" or "",
      price = ahP and ahP * n, text = "Search AH", fn = hasAH and function()
        local nm = NW.ItemName(e.id) if nm and NW.SearchAH then NW.SearchAH({ { nm, n } }) end end or nil,
      tip = "The lowest buyout Auctionator last saw, for the amount shown. Buying it doesn't give skill-ups." }
  end
  -- craft it yourself
  if r then
    local can = skill and req and skill >= req
    local cprice = nil
    if can then if buyUnknown then cprice = false else cprice = buyCost end end
    local w = { "Craft", nil, price = cprice, usable = can }
    if not skill then
      w[2], w.off = ("Requires %s %s"):format(pname, req or ""), true
    elseif req and skill < req then
      w[2], w.off = ("Requires %s %d  ·  you have %d"):format(pname, req, skill), true
    else
      w[2] = ""
      w.tip = #missingList == 0 and "You have the materials." or "The price is the missing materials."
      w.text, w.fn = "Open " .. pname, function() if NW.OpenProfession then NW.OpenProfession(key) end end
    end
    w.partial = buyUnknown
    -- (blocked: a short requirement under the materials says so, not a disabled row)
    if not w.off then ways[#ways + 1] = w end
    local selfCraft = not w.off
    -- have someone craft it: you bring the reagents
    -- (the reagents' cost only: a crafter's fee isn't known, so it's never ranked;
    -- left out when you can craft it yourself, which costs the same materials)
    if not selfCraft then ways[#ways + 1] = { "Have it crafted", "",
      price = (not buyUnknown) and buyCost or false, partial = buyUnknown, fee = true,
      label = #missingList == 0 and (S.HEX.good .. "In your bags|r") or nil,
      text = #missingList > 0 and hasAH and "Search materials" or nil, fn = #missingList > 0 and hasAH and searchMissing or nil,
      tip = #missingList == 0 and "A crafter makes it from your materials (you have them all). Their fee is extra." or "A crafter makes it from your materials. The price is the missing materials, before the crafter's fee." } end
  end
  -- a vendor
  if vendorP then
    local v = NW.RecipeVendors and NW.RecipeVendors(e.id)[1]
    ways[#ways + 1] = { "Vendor", v and (v.name .. ", " .. v.zone) or "Sold by vendors", price = vendorP * n,
      text = v and v.mapID and "Show vendor" or nil, fn = v and v.mapID and function() NW.PinMap(v.mapID, v.x, v.y, v.name) end or nil }
  end
  -- farm or loot: its own sources (herbs, ore, fish, skins, drops)
  for _, k in ipairs(M.Sources(e)) do
    if k ~= "craft" and k ~= "vendor" then
      ways[#ways + 1] = { "Farm or loot", M.SourceText(e, k), free = true, text = "Show", fn = function() sel.src = k; sel.zone = nil; refresh() end }
      break
    end
  end
  -- cheapest: only among complete prices you can act on (Craft only when you can make it)
  -- (Have it crafted leaves out the crafter's fee: never complete). With fewer than two
  -- complete totals there's nothing to rank, so no badge.
  local best, ranked = nil, 0
  for _, w in ipairs(ways) do
    local ok = type(w.price) == "number" and not w.partial and not w.off and (w[1] ~= "Craft" or w.usable) and not w.fee
    if ok then ranked = ranked + 1 if not best or w.price < best.price then best = w end end
  end
  if ranked < 2 then best = nil end
  W.cWaysHead.text:SetText(n > 1 and ("Ways to get %d"):format(n) or "Ways to get it")
  for i, wr in ipairs(W.cWays) do
    local w = ways[i]
    wr:SetShown(w ~= nil)
    if w then
      wr.a:SetText(w[1])
      wr.a:SetTextColor(unpack(w.off and S.dim or S.text))
      wr.tag:SetText(w == best and "Cheapest" or "")
      wr.b:SetText((w.off and "|cffd17665" or "") .. (w[2] or "") .. (w.off and "|r" or ""))
      if w.free then wr.c:SetText(DIM .. "time|r")
      elseif w.off then wr.c:SetText("")
      elseif w.label then wr.c:SetText(w.label)
      elseif w.price == nil or w.price == false and not w.partial then wr.c:SetText(NOPRICE)
      elseif w.price == false then wr.c:SetText(buyCost > 0 and ("~" .. money(buyCost, true) .. (w.fee and (DIM .. " + fee|r") or "")) or NOPRICE)
      else wr.c:SetText("~" .. money(w.price, w.partial) .. (w.fee and (DIM .. " + fee|r") or "")) end
      wr.btn:SetShown(w.text ~= nil)
      if w.text then
        wr.btn:SetText(w.text)
        wr.btn:SetWidth(math.max(70, (wr.btn.label:GetStringWidth() or 50) + 18))
        wr.btn.fn = w.fn
        wr.btn:SetEnabled(w.fn ~= nil)
      end
      wr.tip = w.tip
    end
  end
  -- materials: under the row that uses them (Craft when you can make it, else Have it crafted)
  local owner
  for i, w in ipairs(ways) do
    if (w[1] == "Craft" and w.usable) or (not owner and w[1] == "Have it crafted") then owner = i end
  end
  W.fillMats(r and r.reagents or {}, crafts, buyCost, buyUnknown, r and (want > 0 and ("for %d"):format(n) or "") or "")
  -- details: the recipe, its colours and what it's used in
  local dopen = W.detOpen and r ~= nil
  W.cDetHead:SetShown(r ~= nil)
  W.cDetHead.sign:SetText(dopen and "–" or "+")
  W.cDetHead.text:SetText("Recipe details")
  W.teachMode = false
  W.cTeachCost:SetText("")
  W.cDet:SetShown(dopen)
  W.cDetSum:SetShown(r ~= nil)
  W.cDetSum:ClearAllPoints()
  W.cDetSum:SetPoint("LEFT", W.cDetHead.text, "RIGHT", 12, 0)
  W.cDetSum:SetJustifyH("LEFT")
  W.cDetSum:SetWidth(CR_W - 160)
  local used = r and M.UsedBy and M.UsedBy(e.id) or {}
  W.usedCount = #used
  -- crafting it yourself: the short requirement under the materials, when you can't yet
  W.cReq:SetText(r and not (skill and req and skill >= req)
    and ("|cffd17665Crafting requires %s %s|r"):format(pname, req or "") .. (skill and (DIM .. ("  ·  you have %d|r"):format(skill)) or "") or "")
  W.sheetFlow(#ways, owner, r and #r.reagents or 0, false)
  if not r then return end
  W.cDetSum:SetText(("%s %s  ·  skill-ups to %d"):format(pname, req or "?", r.grey or r.green or req or 0) .. (#used > 0 and ("  ·  used in %d"):format(#used) or ""))
  if not dopen then return end
  W.cIcon:SetTexture(NW.ItemIcon(e.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
  W.cName:SetText(r.name)
  W.cDesc:SetText(pname .. ((r.yield or 1) > 1 and ("  ·  makes " .. r.yield) or ""))
  -- skill bar: orange, yellow, green, grey
  local o, y, g, gr = r.orange or r.yellow or 1, r.yellow or r.orange or 1, r.green or r.yellow or 1, r.grey or r.green or 1
  local lo, hi = o, gr + math.max(10, math.floor((gr - o) * 0.25))
  local span = math.max(1, hi - lo)
  local edges = { o, y, g, gr, hi }
  local x0 = 0
  for k = 1, 4 do
    local w = math.max(1, (edges[k + 1] - edges[k]) / span * CR_W)
    W.cBar[k]:ClearAllPoints()
    W.cBar[k]:SetPoint("TOPLEFT", W.cDet, "TOPLEFT", x0, -6)
    W.cBar[k]:SetWidth(w)
    W.cBarLbl[k]:ClearAllPoints()
    W.cBarLbl[k]:SetPoint("TOPLEFT", W.cDet, "TOPLEFT", x0, -15)
    W.cBarLbl[k]:SetText(edges[k])
    x0 = x0 + w
  end
  if skill and skill >= lo then
    W.cBarMark:Show()
    W.cBarMark:ClearAllPoints()
    W.cBarMark:SetPoint("TOPLEFT", W.cDet, "TOPLEFT", math.min(CR_W - 2, (skill - lo) / span * CR_W), -4)
  else
    W.cBarMark:Hide()
  end
  local col = diffColor(r, skill)
  local WORDS = { red = "too high for you", orange = "always a skill-up", yellow = "usually a skill-up", green = "small chance of a skill-up", grey = "no skill-ups" }
  W.cSkill:SetText(skill and ((SKILL_HEX[col] or "") .. (col and (col:sub(1, 1):upper() .. col:sub(2)) or "") .. " at your " .. skill .. "|r" .. DIM .. ": " .. WORDS[col] .. "|r") or "")
  -- used in
  local RANK = { orange = 1, yellow = 2, green = 3, red = 4, grey = 5 }
  local list = {}
  for _, u in ipairs(used) do
    local c = diffColor(u[2], NW.ProfSkill and NW.ProfSkill(u[1]))
    list[#list + 1] = { r = u[2], n = u[3], col = c, rank = RANK[c or ""] or 6 }
  end
  table.sort(list, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return (a.r.orange or a.r.yellow or 0) < (b.r.orange or b.r.yellow or 0)
  end)
  W.cUsedHead.text:SetText(("Used in %d"):format(#list))
  -- nothing uses it: no empty Used in box
  W.cUsedHead:SetShown(#list > 0)
  W.ubox:SetShown(#list > 0)
  W.cUsedMore:SetShown(#list > 0)
  local fit = W.usedRows or #W.cUsed
  for i, ur in ipairs(W.cUsed) do
    local u = i <= fit and list[i]
    ur:SetShown(u and true or false)
    if u then
      UI.FitText(ur.name, u.r.name, 11, 9)
      ur.n:SetText(u.n)
      ur.req:SetText((SKILL_HEX[u.col] or S.HEX.dim) .. (u.r.orange or u.r.yellow or "?") .. "|r")
    end
  end
  W.cUsedMore:SetText(#list > fit and ("%d more"):format(#list - fit) or "")
end

-- A recipe, pattern or formula: the same "Ways to get it" rows (drop, vendor, auction), each
-- with its price and action, and what it teaches (the recipe's materials) folded under them.
-- No map: a drop's place goes in its row ("Show on map" only where the place is on the map).
W.viewRecipe = function(e)
  ws:Hide()
  craft:Show()
  local rr, rkey = e.recipe, e.recipeKey
  local SR = NW.SRC
  local hasAH = NW.HasAuctionator and NW.HasAuctionator()
  local NOPRICE = "|cffd17665No price|r"
  local ways = {}
  -- drops: the likeliest creature in the row, the rest on hover
  local drops = M.RecipeDrops(e.id)
  if drops[1] or drops.world > 0 then
    local d = drops[1]
    local mapID = d and d.zone and zoneID(d.place) or nil
    local tip = {}
    for k = 1, math.min(8, #drops) do
      local x = drops[k]
      tip[#tip + 1] = ("%s  ·  %s  ·  %s"):format(x.name, x.place ~= "" and x.place or "?", H.ChanceText(x.chance, true))
    end
    if drops.world > 0 then tip[#tip + 1] = ("World drop: %d more creature%s, rarely"):format(drops.world, drops.world == 1 and "" or "s") end
    tip[#tip + 1] = "Classic data"
    ways[#ways + 1] = { "Drop",
      d and ("%s  ·  %s  ·  %s (Classic)"):format(d.name, d.place ~= "" and d.place or "?", H.ChanceText(d.chance, true))
        .. ((#drops > 1) and ("  " .. DIM .. "+" .. (#drops - 1) .. "|r") or "") or "World drop, rarely (Classic)",
      free = true, tip = table.concat(tip, "\n"),
      text = mapID and "Show on map" or nil, fn = mapID and function() NW.PinMap(mapID, d.x, d.y, d.name) end or nil }
  end
  -- vendors: yours first (Classic data, and Forever's own vendors with their cost)
  local fac = UnitFactionGroup and UnitFactionGroup("player")
  local myF = fac == "Alliance" and "A" or fac == "Horde" and "H" or ""
  local vlist = {}
  for _, npc in ipairs(SR and SR.vendors[e.id] or {}) do
    local u, at = H.Unit(npc), SR.vendorAt[npc]
    if u and at then
      local ok = u.fac == "" or myF == "" or u.fac:find(myF, 1, true) ~= nil
      vlist[#vlist + 1] = { name = u.name, zone = SR.zones[at[1]], x = at[2], y = at[3], ok = ok }
    end
  end
  for _, v in ipairs(SR and SR.fvendors and SR.fvendors[e.id] or {}) do
    vlist[#vlist + 1] = { name = v[1], zone = SR.zones[v[2]], x = v[3], y = v[4], ok = true, cost = v[6] ~= "" and v[6] or nil, forever = true }
  end
  -- WoW Forever's own vendors first, then yours
  table.sort(vlist, function(a, b)
    if (a.forever or false) ~= (b.forever or false) then return a.forever or false end
    if a.ok ~= b.ok then return a.ok end
    return a.name < b.name
  end)
  local vendorP, ahP = NW.PriceParts(e.id)
  if vlist[1] then
    local v = vlist[1]
    local mapID = v.zone and zoneID(v.zone)
    local tip = {}
    for k = 1, math.min(6, #vlist) do
      local x = vlist[k]
      tip[#tip + 1] = ("%s  ·  %s%s%s"):format(x.name, x.zone or "?", x.cost and ("  ·  " .. x.cost) or "", x.forever and "  (WoW Forever)" or (x.ok and "" or "  (other faction)"))
    end
    if not vlist[1].forever then tip[#tip + 1] = "Classic data" end
    -- a cost in tokens goes in the line (too long for the price column)
    ways[#ways + 1] = { "Vendor", ("%s  ·  %s"):format(v.name, v.zone or "?") .. (v.cost and ("  ·  " .. v.cost) or "") .. (#vlist > 1 and ("  " .. DIM .. "+" .. (#vlist - 1) .. "|r") or ""),
      price = not v.cost and vendorP or nil, label = v.cost and "" or nil, tip = table.concat(tip, "\n"), off = not v.ok,
      text = mapID and "Show vendor" or nil, fn = mapID and function() NW.PinMap(mapID, v.x, v.y, v.name) end or nil }
  end
  -- WoW Forever's own sources from the recipe list (One For All), where Classic data has no row
  if rr and rr.where and rr.where ~= "" then
    local FV = "WoW Forever data (One For All)"
    local dn, dfirst, dmore, vmine, vother, hadDrop, hadVendor = 0, nil, nil, {}, {}, drops[1] or drops.world > 0, vlist[1] ~= nil
    for tok in rr.where:gmatch("[^;]+") do
      local c, rest = tok:sub(1, 1), tok:sub(2)
      if c == "D" then dn = dn + 1; dfirst = dfirst or rest
      elseif c == "+" then dmore = tonumber(rest)
      elseif c == "V" then
        local f = rest:sub(1, 1)
        local t = (f == "*" or myF == "" or f == myF) and vmine or vother
        t[#t + 1] = (rest:sub(2):gsub(", %?$", ""):gsub(", ", "  ·  "))
      elseif tok == "F" then if not hadVendor then ways[#ways + 1] = { "Merchant's Favor", "Your faction's Favor vendor", free = true, label = "", tip = FV } end
      elseif c == "Q" then ways[#ways + 1] = { "Quest", rest, free = true, tip = FV }
      elseif c == "N" then ways[#ways + 1] = { "Taught by", (rest:gsub(", ", "  ·  ")), free = true, label = "", tip = FV }
      elseif c == "O" then ways[#ways + 1] = { "Object", (rest:gsub(", ", "  ·  ")), free = true, tip = FV }
      elseif c == "I" then ways[#ways + 1] = { "Found in", rest, free = true, tip = FV }
      elseif c == "M" then ways[#ways + 1] = { "Made with", rest, free = true, label = "", tip = FV }
      elseif tok == "Z" then ways[#ways + 1] = { "Fished up", "", free = true, tip = FV }
      end
    end
    if dfirst and not hadDrop then
      local more = (dn - 1) + (dmore or 0)
      ways[#ways + 1] = { "Drop", (dfirst:gsub(", ", "  ·  ")) .. " (WoW Forever)" .. (more > 0 and ("  " .. DIM .. "+" .. more .. "|r") or ""), free = true, tip = FV }
    end
    if not hadVendor and (vmine[1] or vother[1]) then
      local mine = vmine[1] ~= nil
      local list = mine and vmine or vother
      ways[#ways + 1] = { "Vendor", list[1] .. (mine and "" or "  (other faction)") .. (#list > 1 and ("  " .. DIM .. "+" .. (#list - 1) .. "|r") or ""),
        price = mine and vendorP or nil, label = (not mine or not vendorP) and "" or nil, off = not mine, tip = table.concat(list, "\n") .. "\n" .. FV }
    end
  end
  -- the auction house
  if hasAH or ahP then
    -- no auction price: the list's dim "~" is 4x the vendor sell price; say so here too
    local estP, estSrc = nil, nil
    if not ahP and NW.Price then estP, estSrc = NW.Price(e.id) end
    local isEst = estP and estSrc == "est"
    ways[#ways + 1] = { "Buy on the auction house", ahP and "Lowest buyout" or (isEst and ("No auction price  ·  " .. DIM .. "~" .. NW.Money(estP, true) .. " estimate|r") or "Auctionator has no price yet"), price = ahP,
      label = isEst and "" or nil, tip = isEst and "Estimate: 4x the vendor sell price. Not an auction price; scan with Auctionator." or nil,
      text = hasAH and "Search AH" or nil, fn = hasAH and function()
        local nm = NW.ItemName(e.id) if nm and NW.SearchAH then NW.SearchAH({ { nm, 1 } }) end end or nil }
  end
  if #ways == 0 then ways[1] = { "Source unknown", "Not in Nodewalker's data", off = true } end
  -- cheapest: only between real prices (gold), never against time
  local best, priced = nil, 0
  for _, w in ipairs(ways) do if type(w.price) == "number" and not w.off then priced = priced + 1 if not best or w.price < best.price then best = w end end end
  if priced < 2 then best = nil end
  W.cWaysHead.text:SetText("Ways to get it")
  for i, wr in ipairs(W.cWays) do
    local w = ways[i]
    wr:SetShown(w ~= nil)
    if w then
      wr.a:SetText(w[1])
      wr.a:SetTextColor(unpack(w.off and S.dim or S.text))
      wr.tag:SetText(w == best and "Cheapest" or "")
      wr.b:SetText(w[2] or "")
      if w.free then wr.c:SetText(DIM .. "time|r")
      elseif w.label then wr.c:SetText(w.label)
      elseif w.price then wr.c:SetText(NW.Money(w.price, true))
      else wr.c:SetText(NOPRICE) end
      wr.btn:SetShown(w.text ~= nil)
      if w.text then
        wr.btn:SetText(w.text)
        wr.btn:SetWidth(math.max(70, (wr.btn.label:GetStringWidth() or 50) + 18))
        wr.btn.fn = w.fn
        wr.btn:SetEnabled(w.fn ~= nil)
      end
      wr.tip = w.tip
    end
  end
  -- what it teaches: the recipe, then its materials under it (separate from getting the formula)
  W.teachMode = true
  W.cReq:SetText("")
  local reag = rr and rr.reagents or {}
  -- one application: every reagent bought (Materials), and only what your bags lack (To buy)
  local miss, cost, unknown = 0, 0, false
  local all, noPrice, search = 0, 0, {}
  for _, re in ipairs(reag) do
    local m = math.max(0, re[2] - (NW.ItemCount(re[1]) or 0))
    local pr, src = NW.Price(re[1])
    local priced = pr and src ~= "est"
    if priced then all = all + pr * re[2] else noPrice = noPrice + 1 end
    if m > 0 then
      miss = miss + 1
      if priced then cost = cost + pr * m else unknown = true end
      local nm = NW.ItemName(re[1])
      if nm and src ~= "vendor" then search[#search + 1] = { nm, m } end
    end
  end
  W.fillMats(reag, 1, cost, unknown, "")
  local function gold(c) return "~" .. NW.Money(c, "mid") end
  local inc = noPrice > 0 and (" |cffd17665+? (%d price%s missing)|r"):format(noPrice, noPrice == 1 and "" or "s") or ""
  local line
  if #reag == 0 then line = ""
  elseif miss == 0 then line = S.HEX.good .. "Mats ready|r"
  elseif noPrice == #reag then line = DIM .. "Materials|r  |cffd17665No price|r"
  elseif math.abs(all - cost) < 1 and not unknown then line = DIM .. "Materials to buy|r  " .. gold(cost)
  else line = DIM .. "Materials|r  " .. gold(all) .. inc .. "     " .. DIM .. "To buy|r  " .. (cost > 0 and (gold(cost) .. (unknown and " |cffd17665+?|r" or "")) or "|cffd17665No price|r") end
  W.cTeachCost:SetText(line)
  W.cTeachCost.tip = "One application, at today's prices: Materials buys every reagent, To buy only what your bags lack. Materials only: an enchanter's fee isn't included. Vendor-only supplies aren't searched."
  W.cTeachSearch.fn = #search > 0 and NW.SearchAH and function() NW.SearchAH(search) end or nil
  W.cTeachSearch:SetShown(miss > 0 and NW.HasAuctionator and NW.HasAuctionator() and #search > 0 or false)
  local p = rkey and NW.PROF_BY_KEY[rkey]
  local req = rr and (rr.orange or rr.yellow)
  W.cDetHead:SetShown(rr ~= nil)
  W.cDetHead.sign:SetText("")
  W.cDetHead.text:SetText(rr and ("Teaches  " .. rr.name) or "")
  W.cDet:Hide()
  W.cDetSum:SetShown(rr ~= nil)
  W.cDetSum:ClearAllPoints()
  W.cDetSum:SetPoint("RIGHT", W.cDetHead, "RIGHT", -8, 0)
  W.cDetSum:SetJustifyH("RIGHT")
  W.cDetSum:SetWidth(180)
  W.cDetSum:SetText(rr and ("%s %s  ·  skill-ups to %d"):format(p and p.name or "", req or "?", rr.grey or rr.green or req or 0) or "")
  W.sheetFlow(#ways, nil, #reag, true)
  local item = rr and rr.item and M.Get(rr.item) and rr.item or nil
  if item then action(W.second, "Open " .. craftName(item), function() W.goTo(item) end) end
end
------------------------------------------------------------------------
-- Refresh
------------------------------------------------------------------------
local BOTH = { id = "both", name = "All herbs and ore", cat = "herb", src = { nodes = true }, nodeKind = "both", uses = 0 }
-- named for what you can gather: "All herbs", "All ore", or both
local function bothName()
  local h, o = NW.GetSkill("herb"), NW.GetSkill("ore")
  if h and not o then return "All herbs", "herb" end
  if o and not h then return "All ore", "ore" end
  return "All herbs and ore", "node"
end
local function ownedText(e)
  if type(e.id) ~= "number" then return "" end
  local g = M.Goal(e.id)
  if g then
    local p = M.Progress(g)
    return (p.done and S.HEX.good or S.HEX.text) .. p.shown .. DIM .. "/" .. p.target .. "|r"
  end
  local n = NW.ItemCount(e.id)
  return n > 0 and tostring(n) or DIM .. "0|r"
end
local function iconOf(e)
  if e.id == "both" then
    if NW.GetSkill("ore") and not NW.GetSkill("herb") then return NW.NodeIcon("Copper Vein", "ore") end
    return NW.NodeIcon("Peacebloom", "herb")
  end
  return NW.ItemIcon(e.id) or (e.src.nodes and NW.NodeIcon(e.name, e.nodeKind)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end
local function subText(e)
  if e.id == "both" then return "One route past every node you can gather" end
  local parts = {}
  for _, k in ipairs(M.Sources(e)) do parts[#parts + 1] = M.SourceText(e, k) end
  local nn = e.src.nodes and M.NodeNames(e.id)
  local req = nn and nn[1] and NW.RequiredSkill(nn[1])
  local rr, rk
  if e.src.craft and not e.src.nodes then rr, rk = NW.RecipeFor(e.id) end
  local txt = table.concat(parts, " · ")
  if req then txt = txt .. " " .. req
  elseif rr and #parts == 1 and rr.orange then txt = txt .. " · " .. ((NW.PROF_BY_KEY[rk] or {}).name or "") .. " " .. rr.orange end
  return txt
end

-- What the selected way to get it needs from you: shown beside its switch.
-- Never blocks a preview; says what gathering would take.
W.eligibility = function(e, src)
  local BAD, DIMC = "|cffd17665", DIM
  local function prof(key) local p = NW.PROF_BY_KEY[key] return p and p.name or key end
  if src == "nodes" then
    if e.id == "both" then
      return ("Herbalism %s  ·  Mining %s"):format(NW.GetSkill("herb") or "-", NW.GetSkill("ore") or "-")
    end
    local kind = e.nodeKind
    local name = kind == "ore" and "Mining" or "Herbalism"
    local entry = nodeEntry(e)
    local req = NW.RequiredSkill(entry[1])
    local skill = NW.GetSkill(kind)
    if not skill then
      return BAD .. name .. " not learned|r" .. DIMC .. "  ·  preview only|r",
        ("This route can be previewed, but gathering needs %s%s."):format(name, req and (" " .. req) or "")
    end
    if req and skill < req then
      return BAD .. ("Needs %s %d"):format(name, req) .. "|r" .. DIMC .. ("  ·  you have %d|r"):format(skill),
        ("Your %s is too low to gather it yet. Routes still preview."):format(name)
    end
    if req then
      local c = NW.SkillColor(req, skill)
      return DIMC .. ("%s %d  ·  you have %d|r"):format(name, req, skill) .. (c == "grey" and DIMC .. "  ·  no skill-ups|r" or "")
    end
  elseif src == "skin" then
    local skill = NW.ProfSkill and NW.ProfSkill("skinning")
    if not skill then return BAD .. "Skinning not learned|r" .. DIMC .. "  ·  preview only|r", "Hunting grounds and routes preview, but skinning needs Skinning." end
    return DIMC .. ("Skinning %d  ·  creatures you can skin are coloured|r"):format(skill)
  elseif src == "fishing" then
    local f = NW.FISHING and NW.FISHING.FISH[e.id]
    local skill = NW.ProfSkill and NW.ProfSkill("fishing")
    if not skill then return BAD .. "Fishing not learned|r", "Fishing is taught by any fishing trainer." end
    if f and f.skill and skill < f.skill then
      return BAD .. ("Guides fish it at %d"):format(f.skill) .. "|r" .. DIMC .. ("  ·  you have %d|r"):format(skill)
    end
    return DIMC .. ("Fishing %d|r"):format(skill)
  elseif e.recipe then
    -- a recipe: the profession it needs, and whether you know it
    local r, key = e.recipe, e.recipeKey
    local skill = NW.ProfSkill and NW.ProfSkill(key)
    local need = r.orange or r.yellow
    local known = NW.charDB and NW.charDB.known and NW.charDB.known[key] and NW.charDB.known[key][r.name]
    if known then return DIMC .. "Known|r" end
    if not skill then return BAD .. ("Requires %s %s"):format(prof(key), need and need > 0 and need or "") .. "|r" .. DIMC .. "  ·  not learned|r" end
    if need and skill < need then return BAD .. ("Requires %s %d"):format(prof(key), need) .. "|r" .. DIMC .. ("  ·  you have %d|r"):format(skill) end
    return DIMC .. ("Requires %s %d  ·  you have %d|r"):format(prof(key), need or 0, skill)
  elseif src == "craft" then
    -- only when you can't make it yourself (the Craft row is left out then)
    local r0, key0 = NW.RecipeFor(e.id)
    if not r0 then return nil end
    local sk0 = NW.ProfSkill and NW.ProfSkill(key0)
    local need0 = r0.orange or r0.yellow
    if sk0 or need0 or true then return nil end -- (the sheet says it, under the materials)
    local r, key = NW.RecipeFor(e.id)
    if not r then return nil end
    local skill = NW.ProfSkill and NW.ProfSkill(key)
    local need = r.orange or r.yellow
    if not skill then return BAD .. prof(key) .. " not learned|r", ("Made by %s%s."):format(prof(key), need and (" at " .. need) or "") end
    if need and skill < need then return BAD .. ("Needs %s %d"):format(prof(key), need) .. "|r" .. DIMC .. ("  ·  you have %d|r"):format(skill) end
    return DIMC .. ("%s %d|r"):format(prof(key), skill)
  end
  return nil
end

local function resetViews()
  for _, r in ipairs(W.crows) do r:Hide(); r.onEnter = nil; r.extra:SetText("") end
  W.fold:Hide()
  W.fold.c1:SetText(""); W.fold.c2:SetText(""); W.fold.c3:SetText(""); W.fold.n:SetText("")
  W.checkA:Hide(); W.checkB:Hide()
  W.checkAGet, W.checkASet, W.checkBGet, W.checkBSet = nil, nil, nil, nil
  W.checkAnchor = nil
  W.huntSort:Hide(); W.nodeSort:Hide()
  for _, b in ipairs({ W.main, W.second, W.third }) do b:Hide(); b.tipTitle, b.tipBody = nil, nil end
  W.mapBtn:Hide()
  W.huntCollapsed, W.cRows = false, 3
  W.mainClick, W.secondClick, W.thirdClick = nil, nil, nil
  W.note:SetText("")
  W.caption:SetText("")
  W.capTip = nil
  ws:Show()
  craft:Hide()
  tbl:Show()
  W.strip:Show()
end

-- the skill a material's main source asks for, if it has one
local function skillOf(e)
  if type(e.id) ~= "number" then return nil end
  if e.recipe then return e.recipe.orange or e.recipe.yellow end
  if e.src.nodes then
    local nn = M.NodeNames(e.id)
    return nn and nn[1] and NW.RequiredSkill(nn[1])
  end
  if e.src.fishing then
    local f = NW.FISHING and NW.FISHING.FISH[e.id]
    return f and f.skill
  end
  if e.src.craft then
    local r = NW.RecipeFor(e.id)
    return r and (r.orange or r.yellow)
  end
end
-- can you collect it now (herb, ore, fish, skins) with what you know
local function canGather(e)
  if e.src.nodes and e.nodeKind then
    local have = NW.GetSkill(e.nodeKind)
    local req = skillOf(e)
    if have and (not req or req <= have) then return true end
  end
  if e.src.fishing and NW.ProfSkill and NW.ProfSkill("fishing") then return true end
  if e.src.skin and NW.ProfSkill and NW.ProfSkill("skinning") then return true end
  return false
end

-- the material rows alone: scrolling redraws these, not the whole page
function W.drawRows()
  local list, e, shownN = W.listCache or {}, W.listSel, W.listShown or 5
  W.midCount:SetText(#list > shownN and ("%d-%d of %d"):format(W.listOffset + 1, math.min(#list, W.listOffset + shownN), #list) or (#list > 0 and (#list .. (#list == 1 and " item" or " items")) or ""))
  -- a search with crafts in it: compare them side by side
  if W.compareFor ~= searchText then
    W.compareFor = searchText
    W.compareN = NW.FindCraftCount and NW.FindCraftCount(searchText) or 0
  end
  W.compare:SetShown(searchText ~= "" and (W.compareN or 0) > 0)
  W.compare:SetText(("Compare %d craft%s"):format(W.compareN or 0, W.compareN == 1 and "" or "s"))
  W.midEmpty:SetText(#list == 0 and (searchText ~= "" and "Nothing matches." or "Nothing here with these filters.") or "")
  for i, r in ipairs(W.rows) do
    local x = i <= shownN and list[i + W.listOffset] or nil
    r.e = x or false
    r:SetShown(x ~= nil)
    if x then
      r.icon:SetTexture(iconOf(x))

      local g = type(x.id) == "number" and M.Goal(x.id)
      local txt
      if sel.cat == "recipeNeeds" and searchText == "" and sel.recipe and sel.recipe.totals[x.id] then
        local missing = math.max(0, sel.recipe.totals[x.id] - NW.ItemCount(x.id))
        txt = missing > 0 and tostring(missing) or "Ready"
      elseif g then
        txt = ownedText(x)
      else
        -- one detail: the price (a recipe's skill is on its sheet)
        local p, psrc = nil, nil
        if type(x.id) == "number" and NW.Price then p, psrc = NW.Price(x.id) end
        txt = p and (psrc == "est" and (DIM .. "~" .. NW.Money(p, true) .. "|r") or NW.Money(p, true)) or ""
        if x.id == "both" then txt = DIM .. "whole zone|r" end
      end
      r.right:SetText(txt)
      -- the name gets what the number leaves, a point smaller if that's not enough
      r.name:SetWidth(math.max(60, L_W - 2 - 28 - 16 - (r.right:GetStringWidth() or 0)))
      UI.FitText(r.name, (x.id == "both" and "|cffd6b266" or M.ACCENT[x.cat] or "") .. M.Name(x) .. "|r", 12, 10)
      r:SetSelected(x == e)
    end
  end
end

refresh = function()
  if not page:IsVisible() then return end
  local s = st()
  sel.cat = sel.cat or s.matCat or "herb"
  -- category menu
  local counts = M.Counts()
  local catList = {}
  local goals = M.Goals()
  if sel.recipe then
    catList[#catList + 1] = { key = "recipeNeeds", label = "Recipe reagents", n = #sel.recipe.ids,
      icon = "Interface\\Icons\\INV_Misc_Note_01" }
  end
  if #goals > 0 then catList[#catList + 1] = { key = "tracked", label = "Tracked", n = #goals, icon = "Interface\\Icons\\INV_Misc_Note_01" } end
  catList[#catList + 1] = { key = "all", label = "All materials", n = counts.all, icon = "Interface\\Icons\\INV_Misc_Bag_10" }
  for _, c in ipairs(M.CATS) do
    if (counts[c.key] or 0) > 0 then catList[#catList + 1] = { key = c.key, label = c.label, n = counts[c.key], icon = NW.ItemIcon(c.icon) } end
  end
  local catOk = false
  for _, c in ipairs(catList) do if c.key == sel.cat then catOk = true end end
  if not catOk then sel.cat = "herb" end
  local curCat
  for i, b in ipairs(W.cats) do
    local c = catList[i]
    b:SetShown(c ~= nil)
    if c then
      b.key = c.key
      b.icon:SetTexture(c.icon)
      b.text:SetText(c.label)
      b.count:SetText(c.n)
      local on = c.key == sel.cat
      if on then curCat = c end
      b:SetSelected(on)
      b.text:SetTextColor(unpack(on and S.gold or S.text))
    end
  end
  catBox:SetHeight(math.min(#catList, #W.cats) * CAT_H + 6)
  if searchText ~= "" then
    W.catBtn:SetText("Search: everything")
    W.catBtn.count:SetText("")
  else
    W.catBtn:SetText(curCat and curCat.label or "All materials")
    W.catBtn.count:SetText(curCat and curCat.n or "")
  end
  -- materials
  local recipeList = sel.cat == "recipeNeeds" and searchText == "" and sel.recipe
  local list
  if recipeList then
    list = {}
    for _, id in ipairs(recipeList.ids) do
      local item = M.Get(id)
      if item then list[#list + 1] = item end
    end
  else
    list = M.Search(searchText, sel.cat)
  end
  -- a search: finished items and recipe scrolls too, unless filtered out
  if searchText ~= "" and (s.ifNoMade or s.ifNoRecipes) then
    local f = {}
    for _, x in ipairs(list) do
      if not ((s.ifNoMade and x.cat == "made") or (s.ifNoRecipes and x.cat == "recipe")) then f[#f + 1] = x end
    end
    list = f
  end
  if not recipeList and (s.matHave or s.matPriced or s.matCan) then
    local f = {}
    for _, x in ipairs(list) do
      local ok = type(x.id) == "number"
      if ok and s.matHave and NW.ItemCount(x.id) <= 0 then ok = false end
      if ok and s.matPriced and not (NW.Price and NW.Price(x.id)) then ok = false end
      if ok and s.matCan and not canGather(x) then ok = false end
      if ok then f[#f + 1] = x end
    end
    list = f
  end
  local by = not recipeList and s.matSort
  if by then
    local key = {}
    for _, e in ipairs(list) do
      if by == "name" then key[e] = M.Name(e)
      elseif by == "have" then key[e] = type(e.id) == "number" and -NW.ItemCount(e.id) or 1
      elseif by == "price" then key[e] = type(e.id) == "number" and NW.Price and -(NW.Price(e.id) or 0) or 1
      -- least first; no price stays at the bottom
      elseif by == "priceAsc" then key[e] = type(e.id) == "number" and NW.Price and NW.Price(e.id) or math.huge end
    end
    table.sort(list, function(a, b)
      if key[a] ~= key[b] then return key[a] < key[b] end
      return M.Name(a) < M.Name(b)
    end)
  end
  -- the whole-zone route for everything you can gather: always the first row
  if searchText == "" and (sel.cat == "herb" or sel.cat == "ore" or sel.cat == "all" or not sel.cat) and not (s.matHave or s.matPriced) then
    BOTH.name = bothName()
    table.insert(list, 1, BOTH)
  end
  -- Explicit links should work even with browsing filters such as In my bags.
  if sel.linkedID and sel.linkedID == sel.id then
    local listed = false
    for _, item in ipairs(list) do if item.id == sel.linkedID then listed = true break end end
    local linked = not listed and M.Get(sel.linkedID)
    if linked then table.insert(list, 1, linked) end
  end
  -- One selection: the material must be in the list on screen. A category or
  -- search that leaves it out picks the first result (or nothing), and
  -- everything below (source, zone, map, actions) follows from that.
  sel.id = sel.id or s.matSel
  local e
  for _, x in ipairs(list) do if x.id == sel.id then e = x break end end
  if not e then
    e = list[1]
    sel.id, sel.src, sel.zone, sel.hist = e and e.id, nil, nil, nil
    W.zoneOffset = 0
  end
  if sel.id ~= nil then s.matSel = sel.id end
  if sel.recipe and e and sel.recipe.totals[e.id] then
    sel.need = math.max(0, sel.recipe.totals[e.id] - NW.ItemCount(e.id))
    sel.needFor = e.id
  elseif sel.needFor ~= sel.id then sel.need = nil end -- a shopping list's amount belongs to its material
  if W.shownID ~= sel.id then W.shownID = sel.id; W.expanded = false; W.goalOpen = false end
  local srcs = e and (e.id == "both" and { "nodes" } or M.Sources(e)) or {}
  local okSrc = false
  for _, k in ipairs(srcs) do if k == sel.src then okSrc = true end end
  if not okSrc then sel.src = srcs[1]; sel.zone = nil; W.zoneOffset = 0 end
  local selKey = tostring(sel.id) .. ":" .. tostring(sel.src) .. ":" .. tostring(sel.zone)
  if W.selKey ~= selKey then W.selKey = selKey; sel.ground, sel.npc, W.cOffset = nil, nil, 0 end
  W.onHot, W.onCreature, W.onMapClick = nil, nil, nil
  -- the list fills the column
  local pageH = page:GetHeight() or 0
  if pageH < 300 then pageH = UI.CONTENT_H end
  local shownN = math.max(5, math.min(LROW_MAX, math.floor((pageH - 82 - 22 - 4) / LROW_H)))
  W.listShown = shownN
  W.listN = #list
  W.listOffset = math.min(W.listOffset, math.max(0, #list - shownN))
  -- a newly selected material (from a shopping list, say) scrolls into view
  if e and W.lastSel ~= e.id then
    W.lastSel = e.id
    for i, x in ipairs(list) do
      if x == e and (i <= W.listOffset or i > W.listOffset + shownN) then
        W.listOffset = math.max(0, math.min(i - 1, #list - shownN))
      end
    end
  end
  mid:SetHeight(shownN * LROW_H + 4)
  local tgt = sel.cat == "tracked" and searchText == ""
  W.midCap:SetText(recipeList and "Needed" or tgt and "Target" or "Price")
  -- the sort arrow (the auction house's): down = most gold first
  local by2 = not recipeList and not tgt and (s.matSort == "price" or s.matSort == "priceAsc") and s.matSort
  W.midArrow:SetShown(by2 and true or false)
  if by2 == "price" then W.midArrow:SetTexCoord(0, 0.5625, 0, 1) else W.midArrow:SetTexCoord(0, 0.5625, 1, 0) end
  W.midCap:ClearAllPoints()
  W.midCap:SetPoint("TOPRIGHT", page, "TOPLEFT", 16 + L_W - (by2 and 20 or 8), -68)
  W.listCache, W.listSel = list, e
  W.drawRows()
  -- right
  right:SetShown(e ~= nil)
  tbl:SetShown(e ~= nil)
  W.fold:Hide()
  for _, r in ipairs(W.crows) do r:Hide() end
  if not e then
    W.expanded = false
    NW.SetWindowSubtitle("")
    return
  end
  W.icon:SetTexture(iconOf(e))
  W.name:SetText(M.Name(e))
  local cat = M.CAT[e.cat]
  local subParts = { cat and (cat.short or cat.label) or "" }
  if e.id == "both" then
    -- what the route takes in, and what your filters leave out
    local _, what = bothName()
    local hid = 0
    for _ in pairs(NW.db.settings.hiddenNodes or {}) do hid = hid + 1 end
    subParts = { ("One route past every %s you can gather"):format(what) }
    if hid > 0 then subParts[#subParts + 1] = ("|cffd17665%d hidden in Settings|r"):format(hid) end
  end
  -- one short line of what it is: "Formula · Enchanting 300", "Plate · Head"; prices are on the sheet
  local sheet = e.cat == "recipe" or sel.src == "craft"
  local _, _, _, _, _, itype, isub, _, iloc = nil, nil, nil, nil, nil, nil, nil, nil, nil
  if type(e.id) == "number" then _, _, _, _, _, itype, isub, _, iloc = NW.ItemInfo(e.id) end
  if e.cat == "recipe" and e.recipe then
    local kind = (M.Name(e):match("^(%a+):")) or "Recipe"
    local pr = NW.PROF_BY_KEY[e.recipeKey]
    subParts = { ("%s  ·  %s %s"):format(kind, pr and pr.name or "", e.recipe.orange or e.recipe.yellow or "") }
  elseif iloc and iloc ~= "" and _G[iloc] then
    subParts = { (isub and isub ~= "" and (isub .. "  ·  ") or "") .. _G[iloc] }
  elseif sheet then
    -- a crafted thing that isn't gear: its type, if the client says ("Trade Goods"); never a generic label
    subParts = { isub and isub ~= "" and isub or (itype or "") }
  end
  if not sheet and e.uses and e.uses > 0 then subParts[#subParts + 1] = ("Used in %d recipe%s"):format(e.uses, e.uses == 1 and "" or "s") end
  local p, psrc
  if not sheet and type(e.id) == "number" and NW.Price then p, psrc = NW.Price(e.id) end
  if p then subParts[#subParts + 1] = (psrc == "vendor" and "Vendor " or "~") .. NW.Money(p, "mid") end
  W.sub:SetText(table.concat(subParts, "  ·  "))
  local isItem = type(e.id) == "number"
  W.ah:SetShown(isItem and NW.HasAuctionator ~= nil and NW.HasAuctionator() and e.cat ~= "recipe" and sel.src ~= "craft")
  W.back:ClearAllPoints()
  if W.ah:IsShown() then W.back:SetPoint("RIGHT", W.ah, "LEFT", -4, 0) else W.back:SetPoint("TOPRIGHT", 0, -8) end
  -- back: to the material you came from (an ingredient's Find), else the profession
  local hist = sel.hist
  local prev = hist and hist[#hist]
  local fromP = sel.from and (sel.from == "consumes" and { name = "Consumes" } or NW.PROF_BY_KEY[sel.from])
  W.back:SetShown(prev ~= nil or fromP ~= nil or sel.returnTo ~= nil)
  if prev then
    local pe = M.Get(prev.id)
    W.back:SetText("‹ " .. (pe and M.Name(pe) or "Back"))
  elseif sel.returnTo then
    W.back:SetText("‹ Recipe")
  elseif fromP then
    W.back:SetText("‹ " .. fromP.name)
  end
  W.back:SetWidth(math.min(170, (W.back.label:GetStringWidth() or 60) + 24))
  -- the name runs up to the buttons, the line under it up to the target
  local topRight = (W.ah:IsShown() and 90 or 0) + (W.back:IsShown() and (W.back:GetWidth() + 4) or 0)
  W.name:SetWidth(math.max(80, R_W - 50 - topRight - 8))
  -- target (second line of the header)
  goalBar:SetShown(isItem)
  local goalW = 0
  if isItem then
    local g = M.Goal(e.id)
    local have = NW.ItemCount(e.id)
    local life = NW.GatherLog and NW.GatherLog.Item(e.id).n or 0
    local sess = NW.GatherLog and NW.GatherLog.Session(e.id) or 0
    local tip = { { "Owned", have } }
    local txt
    if g then
      local pr = M.Progress(g)
      if g.mode == "more" then
        txt = ("Collected %s / %d"):format((pr.done and S.HEX.good or "") .. pr.shown .. "|r", pr.target)
      else
        txt = ("Owned %s / %d"):format((pr.done and S.HEX.good or "") .. have .. "|r", pr.target)
      end
      tip[#tip + 1] = { "Target", pr.target .. (g.mode == "more" and " more" or "") }
      tip[#tip + 1] = { "Remaining", pr.done and "done" or pr.remaining }
    else
      txt = "Owned " .. have
    end
    if sess > 0 then tip[#tip + 1] = { "This session", sess } end
    if life > 0 then tip[#tip + 1] = { "Lifetime", life } end
    W.goalText:SetText(txt)
    W.goalTip, W.goalTipTitle = tip, M.Name(e)
    W.goalClear:SetShown(g ~= nil)
    W.goalSet:ClearAllPoints()
    if g then W.goalSet:SetPoint("RIGHT", W.goalClear, "LEFT", -4, 0) else W.goalSet:SetPoint("RIGHT", 0, 0) end
    local open = W.goalOpen
    W.goalSet:SetText(open and (g and "Update" or "Set") or (g and "Edit" or "Track"))
    W.goalEdit:SetShown(open)
    W.goalMode:SetShown(open)
    W.goalText:ClearAllPoints()
    if open then W.goalText:SetPoint("RIGHT", W.goalEdit, "LEFT", -8, 0) else W.goalText:SetPoint("RIGHT", W.goalSet, "LEFT", -8, 0) end
    local gkey = tostring(e.id) .. ":" .. tostring(g and g.at) .. ":" .. tostring(sel.need)
    if W.goalKey ~= gkey and not W.goalEdit:HasFocus() then
      W.goalKey = gkey
      if sel.need and not g then W.goalEdit:SetText(sel.need); W.mode = "more"
      elseif g then W.goalEdit:SetText(g.n); W.mode = g.mode
      else W.goalEdit:SetText(""); W.mode = "total" end
    end
    W.goalHint:SetShown((W.goalEdit:GetText() or "") == "" and not W.goalEdit:HasFocus())
    W.goalMode:Refresh()
    goalW = (W.goalText:GetStringWidth() or 60) + 8 + (open and (56 + 4 + 114 + 4) or 0) + 56 + (g and 50 or 0)
  end
  W.sub:SetWidth(math.max(80, R_W - 50 - goalW - 12))
  -- source switches, then what that way needs from you
  local x = 0
  local srcY = -58
  for _, k in ipairs(SRC_ORDER) do W.srcBtns[k]:Hide() end
  for _, k in ipairs(srcs) do
    local b = W.srcBtns[k]
    b:SetText(e.id == "both" and "Gathering" or M.SourceText(e, k))
    b:SetWidth(math.max(80, b.label:GetStringWidth() + 26))
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", right, "TOPLEFT", x, srcY)
    x = x + b:GetWidth() + 4
    b.mark:SetShown(k == sel.src)
    b.label:SetTextColor(unpack(k == sel.src and S.gold or S.dim))
    b:Show()
  end
  -- a recipe has one layout (its ways to get it): no source tabs
  if e.cat == "recipe" or #srcs == 1 then for _, k in ipairs(srcs) do W.srcBtns[k]:Hide() end x = 0 end
  local reqText, reqTip = W.eligibility(e, sel.src)
  W.req:ClearAllPoints()
  W.req:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, srcY)
  W.req:SetWidth(math.max(60, R_W - x - 8))
  W.req.text:SetWidth(math.max(60, R_W - x - 8))
  -- no tabs: the requirement starts the line, under the name
  W.req.text:SetJustifyH(x == 0 and "LEFT" or "RIGHT")
  W.req.text:SetText(reqText or "")
  W.req.tipTitle, W.req.tipBody = reqTip and "Requirement" or ((W.req.text.IsTruncated and W.req.text:IsTruncated()) and "Requirement" or nil), reqTip or (W.req.text.IsTruncated and W.req.text:IsTruncated() and reqText or nil)
  W.req:SetShown(reqText ~= nil)
  ws:ClearAllPoints(); ws:SetPoint("TOPLEFT", 0, WS_Y)
  -- the sheet moves up into an empty tab line
  craft:ClearAllPoints(); craft:SetPoint("TOPLEFT", 0, (x == 0 and not reqText) and srcY or WS_Y)
  -- the zone list beside the map: as many rows as fit above its checks
  tbl:ClearAllPoints()
  tbl:SetPoint("TOPLEFT", preview, "TOPRIGHT", 10, 0)
  local checks = (sel.src == "skin") and (NW.ProfSkill and NW.ProfSkill("skinning") and 2 or 1) or ((sel.src == "loot" or (sel.src == "nodes" and e.id ~= "both")) and 1 or 0)
  local tRows = math.max(4, math.min(TROWS, math.floor((MAP_H + 2 - 40 - 4 - (checks > 0 and (checks * 20 + 6) or 0)) / TROW_H)))
  W.tRows = tRows
  tbox:SetHeight(tRows * TROW_H + 4)
  resetViews()
  if e.cat == "recipe" then W.viewRecipe(e); tbl:Hide(); mapTabs({}, nil)
  elseif sel.src == "nodes" then viewNodes(e)
  elseif sel.src == "fishing" then viewFishing(e)
  elseif sel.src == "skin" or sel.src == "loot" or sel.src == "obj" then viewHunt(e, sel.src)
  elseif sel.src == "vendor" then viewVendor(e)
  elseif sel.src == "rdrop" then W.viewDrop(e)
  elseif sel.src == "craft" then viewCraft(e); tbl:Hide()
  else
    tbl:Hide()
    mapTabs({}, nil)
    drawArt(nil)
    sideReset("")
    W.mapNone:SetText("No known source in Nodewalker's data. Check the auction house.")
  end
  -- hunting with the map hidden: the place, the buttons and the creatures take its column
  local flat = W.huntCollapsed
  if flat then ws:Hide() end
  local noMap = ws:IsShown() and preview:IsShown() and W.previewMapID == nil
  ws:SetHeight(noMap and 100 or (MAP_H + 2))
  preview:SetHeight(noMap and 100 or (MAP_H + 2))
  if noMap then
    for _, button in ipairs(W.mapTabs) do button:Hide() end
    W.plate:Hide()
    if (W.mapNone:GetText() or "") == "" then W.mapNone:SetText("No map available for this source.") end
  end
  local colW = (flat or noMap) and (MAP_W + 2) or R_W
  W.strip:SetWidth(colW); W.fold:SetWidth(colW)
  for _, r in ipairs(W.crows) do r:SetWidth(colW) end
  W.strip:ClearAllPoints()
  if flat then W.strip:SetPoint("TOPLEFT", right, "TOPLEFT", 0, WS_Y) else W.strip:SetPoint("TOPLEFT", ws, "BOTTOMLEFT", 0, -6) end
  -- the map, larger: the same map frame scaled up over the whole page
  local mapView = ws:IsShown() and preview:IsShown()
  if not mapView then W.expanded = false end
  local mayExpand = mapView and W.previewMapID ~= nil
  if not mayExpand then W.expanded = false end
  local big = W.expanded and mayExpand
  local leftSide = { search, W.routes, W.catBtn, W.filters, W.midHead, W.midCap, mid, W.midCount }
  local head = { W.iconBox, W.name, W.sub, W.nameHit, W.subHit }
  if big then
    for _, f in ipairs(leftSide) do f:Hide() end
    for _, f in ipairs(head) do f:Hide() end
    for _, f in ipairs({ W.ah, W.back, W.goalBar, W.req, W.strip, W.fold, W.mapBtn }) do f:Hide() end
    for _, r in ipairs(W.crows) do r:Hide() end
    for _, k in ipairs(SRC_ORDER) do W.srcBtns[k]:Hide() end
  else
    for _, f in ipairs(leftSide) do f:Show() end
    for _, f in ipairs(head) do f:Show() end
  end
  ws:ClearAllPoints()
  preview:ClearAllPoints()
  if big then
    ws:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -8)
    local sourceWidth = tbl:IsShown() and (C_W + 18) or 0
    local sc = math.min((UI.CONTENT_W - 32 - sourceWidth) / (MAP_W + 2), (pageH - 8 - 6 - 22 - 12) / (MAP_H + 2))
    if tbl:IsShown() then
      tbl:ClearAllPoints()
      tbl:SetPoint("TOPLEFT", ws, "TOPLEFT", (MAP_W + 2) * sc + 18, 0)
    end
    preview:SetScale(sc)
    preview:SetPoint("TOPLEFT", ws, "TOPLEFT", 0, 0)
  else
    ws:SetPoint("TOPLEFT", 0, WS_Y)
    preview:SetScale(1)
    preview:SetPoint("TOPLEFT", 0, 0)
  end
  W.expand:SetShown(mayExpand)
  W.expand:SetText(big and "Back to items" or "Larger map")
  -- under the map: the strip, then the buttons, then the table
  local btnTop
  if craft:IsShown() then
    W.strip:Hide()
    btnTop = { craft, -390, cy = -((W.sheetH or 384) + 6) }
  elseif big then
    btnTop = { preview, "BOTTOMLEFT", 6 }
  else
    btnTop = { W.strip, "BOTTOMLEFT", 4 }
  end
  local row = {}
  for _, b in ipairs({ W.main, W.mapBtn, W.second, W.third }) do if b:IsShown() then row[#row + 1] = b end end
  if not big then for _, b in ipairs(W.sideOrder) do if b:IsShown() then row[#row + 1] = b end end
  else W.next:Hide(); W.skip:Hide(); for _, b in pairs(W.sideBtns) do b:Hide() end end
  local used = 0
  for i, b in ipairs(row) do
    b:ClearAllPoints()
    if i == 1 then
      if btnTop[2] == -390 then b:SetPoint("TOPLEFT", craft, "TOPLEFT", 0, btnTop.cy)
      elseif big then b:SetPoint("TOPLEFT", ws, "TOPLEFT", 0, -((MAP_H + 2) * preview:GetScale()) - 6)
      else b:SetPoint("TOPLEFT", btnTop[1], btnTop[2], 0, -btnTop[3]) end
    else
      b:SetPoint("LEFT", row[i - 1], "RIGHT", 6, 0)
    end
    used = used + b:GetWidth() + 6
  end
  local rowW = big and ((MAP_W + 2) * preview:GetScale()) or colW
  W.note:ClearAllPoints()
  if row[1] then
    W.note:SetPoint("LEFT", row[1], "LEFT", used + 4, 0)
  else
    if btnTop[2] == -390 then W.note:SetPoint("TOPLEFT", craft, "TOPLEFT", 0, btnTop.cy - 4)
    else W.note:SetPoint("TOPLEFT", btnTop[1], btnTop[2], 0, -btnTop[3] - 4) end
  end
  W.note:SetWidth(math.max(40, rowW - used - 4))
  -- the table under the buttons
  if W.fold:IsShown() and not big then
    W.fold:ClearAllPoints()
    W.fold:SetPoint("TOPLEFT", W.strip, "BOTTOMLEFT", 0, -(4 + 22 + 6))
  else
    W.fold:Hide()
    for _, r in ipairs(W.crows) do r:Hide() end
  end
  -- checks under the zone list
  W.checkA:ClearAllPoints()
  W.checkA:SetPoint("TOPLEFT", tbox, "BOTTOMLEFT", 2, -6)
  W.checkB:ClearAllPoints()
  W.checkB:SetPoint("TOPLEFT", W.checkA, "BOTTOMLEFT", 0, -5)
  local sk = sel.src == "skin" and "skinning" or (sel.src == "fishing" and "fishing") or (e.nodeKind == "herb" and "herbalism") or (e.nodeKind == "ore" and "mining")
    or (sel.src == "craft" and select(2, NW.RecipeFor(e.id)))
  local pr = sk and NW.PROF_BY_KEY[sk]
  local lv = sk and NW.ProfSkill and NW.ProfSkill(sk)
  NW.SetWindowSubtitle(pr and (pr.name .. "  " .. (lv or "·  Not learned")) or "")
end
do -- time a whole Finder refresh for /nw perf (a no-op unless timings are on)
  local inner = refresh
  refresh = function()
    local t0 = NW.PerfStart()
    inner()
    NW.PerfStop("Finder refresh (material selection)", t0)
  end
end

-- live: bags, objectives, routes, your log
local queued
local function later()
  if queued or not page:IsVisible() then return end
  queued = true
  C_Timer.After(0.3, function() queued = false; refresh() end)
end
M.OnChange(later)
H.OnChange(later)
if NW.GatherLog then NW.GatherLog.OnChange(later) end
NW.On("BAG_UPDATE_DELAYED", later)
NW.RefreshFinder = later -- prices changed (Auctionator scan, item info)
-- (an item the game can't load answers with success false: not a reason to redraw)
local namesQueued
NW.On("GET_ITEM_INFO_RECEIVED", function(_, success)
  -- names arrive in bursts: one redraw after the burst, not one per item
  if success == false or namesQueued or not namesPending then return end
  namesQueued = true
  C_Timer.After(1.5, function() namesQueued = false; if namesArrived() then later() end end)
end)

function NW.ToggleGuide()
  if NW.Routes and NW.Routes.IsOpen() then NW.Routes.Close() return end
  if NW.Routes and not NW.window:IsShown() then NW.Routes.Close() end -- opens on the Finder, not Routes
  NW.ToggleWindow("guide")
end
if NW.Routes then NW.Routes.Attach(page, function() refresh() end) end
-- what's selected (read-only use: tests, debugging)
function NW.MaterialSelection() return sel, W end
-- Compare crafts' row: that item, keeping the search (the item is in its results)
function NW.ItemFinderSelect(id)
  local e = M.Get(id)
  if not e then return end
  sel.id, sel.src, sel.zone, sel.linkedID = id, nil, nil, nil
  if searchText == "" then sel.cat = e.cat end
  refresh()
end
function NW.ItemFinderRefresh() refresh() end
local function open()
  if NW.Routes then NW.Routes.Close() end
  if NW.window:IsShown() then NW.ShowTab("guide") else st().lastTab = "guide"; NW.window:Show() end
  refresh()
end
-- Open on one material: from a profession's shopping list (from = its key,
-- need = what's missing, offered as a target), or anywhere else
function NW.FindMaterial(id, from, need, returnTo, recipeEntries)
  local e = M.Get(id)
  if not e then return false end
  sel.id, sel.src, sel.zone, sel.from, sel.need, sel.needFor, sel.hist = id, nil, nil, from, need, id, nil
  sel.returnTo, sel.linkedID = returnTo, id
  sel.recipe = nil
  if returnTo and recipeEntries then
    local recipe = { ids = {}, totals = {} }
    for _, entry in ipairs(recipeEntries) do
      if M.Get(entry.id) then
        recipe.ids[#recipe.ids + 1] = entry.id
        recipe.totals[entry.id] = entry.remain + NW.ItemCount(entry.id)
      end
    end
    if #recipe.ids > 0 then sel.recipe = recipe end
  end
  sel.cat = sel.recipe and "recipeNeeds" or e.cat
  clearSearch()
  open()
  return true
end
-- From an ingredient (a crafted material's Find): remember where you were,
-- at most five back, never the same material twice in the trail
W.goTo = function(id, need)
  local e = M.Get(id)
  if not e then return end
  local hist = sel.hist or {}
  for i = #hist, 1, -1 do
    if hist[i].id == id then for _ = i, #hist do table.remove(hist) end break end
  end
  local curE = sel.id and M.Get(sel.id)
  if sel.id and sel.id ~= id then
    -- where you were: the item, its view, the amount, and the search and list position
    hist[#hist + 1] = { id = sel.id, src = sel.src, cat = sel.cat or (curE and curE.cat), need = sel.need, search = searchText, off = W.listOffset, linkedID = sel.linkedID }
  end
  while #hist > 5 do table.remove(hist, 1) end
  sel.hist = hist
  sel.id, sel.src, sel.zone, sel.need, sel.needFor, sel.linkedID = id, nil, nil, need, id, id
  sel.cat = e.cat
  clearSearch()
  refresh()
end
-- Open on a material, source and zone (Routes' way back to where a route came from)
function NW.FindMaterialAt(id, src, zone)
  local e = M.Get(id)
  if not e then return false end
  if sel.id ~= id then sel.from, sel.need, sel.needFor, sel.hist = nil, nil, id, nil end -- same material: keep its shopping target and trail
  sel.id, sel.src, sel.zone, sel.linkedID = id, src, zone, id
  sel.cat = sel.recipe and sel.recipe.totals[id] and "recipeNeeds" or e.cat
  W.zoneOffset = 0
  clearSearch()
  open()
  return true
end
-- Open on a herb or ore node (old Farm Guide entry point)
function NW.GuideSelectHerb(name)
  local id = NW.NODE_ITEMS[name]
  if not (id and NW.FindMaterial(id)) then open() end
end
-- Open on a category, optionally a material and a source (Skinning's ranges)
function NW.FindMaterials(cat, id, src)
  sel.recipe = nil
  sel.cat, sel.from, sel.need, sel.hist, sel.returnTo, sel.linkedID = cat, nil, nil, nil, nil, id
  if id then sel.id = id end
  sel.src, sel.zone = src, nil
  clearSearch()
  open()
end
