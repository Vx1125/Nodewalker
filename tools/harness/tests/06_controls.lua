-- Selecting a row shows exactly that row's controls: nothing stays visible from the row or tab
-- selected before. Guards the wireframe bug where "Save for alts" (the Shopping list's own check
-- box) stayed at the bottom right of the detail panel on an ordinary recipe step, and every other
-- leftover of the same kind: bottom buttons (Create, Show vendor/trainer, Search AH, the guide's
-- and Characters' buttons), the note, the totals, the cooldown line, the guide's rows and the
-- fishing map, the reagent rows.
-- Two checks per selection:
--   1. rules by the kind of row (Save for alts only on a learned profession's Shopping list entry;
--      Create only for the open profession, never on the Shopping list, a rank to train, a step
--      whose recipe you don't know, a gathering or fishing entry; guide rows only on gathering and
--      fishing pages);
--   2. the same row looks the same whatever was selected before it: each row's controls are
--      recorded on a forward pass and compared on a backward pass, then after a visit to every
--      other tab.

local function vis(o) return o ~= nil and o:IsVisible() and true or false end
local function txt(o) return (o and o:IsVisible() and o.GetText and SC.textOf(o)) or "" end

-- what the detail panel shows now, as one comparable string, plus the parts the rules need
local function snapshot()
  local D = SC.NW.Native.Debug()
  local W = D.W
  local s = {}
  local function put(k, v) s[#s + 1] = k .. "=" .. tostring(v) end
  local parts = {}
  for _, k in ipairs({ "create", "map", "search", "alt", "alt2" }) do
    local b = W[k]
    parts[k] = vis(b)
    put(k, vis(b) and (txt(b) .. (b:IsEnabled() and "" or "(off)")) or "-")
  end
  parts.altCheck = vis(W.altCheck)
  put("altCheck", parts.altCheck)
  put("note", txt(W.note)); parts.note = txt(W.note)
  put("cd", (txt(W.cd):gsub("%d", "#"))) -- (a running cooldown counts down between passes)
  local st = {}
  for _, l in ipairs(W.stats.lines) do st[#st + 1] = txt(l) end
  put("stats", table.concat(st, "|"))
  put("name", txt(W.name)); put("sub", txt(W.sub)); put("rlabel", txt(W.reagentsLabel))
  local nr = 0
  for _, r in ipairs(W.reagents) do if r:IsVisible() then nr = nr + 1 end end
  put("reagents", nr); parts.reagents = nr
  local ng = 0
  for _, g in ipairs(W.grows or {}) do if g:IsVisible() then ng = ng + 1 end end
  put("guideRows", ng); parts.guide = ng
  local F = SC.NW.FISHING
  parts.fishMap = F and F.W and F.W.map and vis(F.W.map) or false
  put("fishMap", parts.fishMap)
  put("bar", vis(W.bar)); put("heading", txt(W.barText))
  return table.concat(s, "; "), parts, D
end

-- the row the page has selected (by id), and its kind
local function selectedRow(D)
  for _, r in ipairs(D.rows) do if not r.header and r.id == D.sel[D.view] then return r end end
end
local function kindOf(D, row)
  if D.rows.fdetail then return "fishing" end
  if D.rows.gather then return row and row.train and "gather-train" or "gather" end
  if not row then return "none" end
  if row.shop then return "shop" end
  if row.prep then return "make-first" end
  if row.tool then return "tool" end
  if row.train then return "train" end
  if row.step then return row.step.needsRecipe and "needs-recipe" or (row.step.fee and "learn-at-trainer") or "step" end
  if row.cd then return "cooldown" end
  if row.alt then return "character" end
  if row.profit then return "profit" end
  if row.recipe then return "missing" end
  return "other"
end

local function rules(where, D, row, kind, p)
  local learned = SC.NW.ProfSkill(D.key) and true or false
  local open = D.trade == D.key
  T.eq(p.altCheck, D.view == "leveling" and kind == "shop" and learned and open, where .. ": Save for alts shown only on the Shopping list")
  if p.create then
    T.ok(open, where .. ": Create only for the open profession")
    T.ok(kind ~= "shop" and kind ~= "train" and kind ~= "needs-recipe" and kind ~= "learn-at-trainer" and kind ~= "gather"
      and kind ~= "gather-train" and kind ~= "fishing" and kind ~= "character", where .. ": no Create on a " .. kind .. " entry")
  end
  if p.guide > 0 then T.ok(kind == "gather" or kind == "gather-train" or kind == "fishing", where .. ": guide rows only on gathering and fishing") end
  if kind == "gather" then T.ok(p.guide > 0, where .. ": a bracket shows its guide rows") end
  if kind ~= "fishing" then T.ok(not p.fishMap, where .. ": no fishing map") end
  if kind == "gather" or kind == "gather-train" or kind == "fishing" then T.eq(p.reagents, 0, where .. ": no reagent rows") end
  if kind == "needs-recipe" or kind == "learn-at-trainer" then T.ok(p.note ~= "", where .. ": says where the recipe comes from") end
  if kind == "train" or kind == "character" or kind == "cooldown" or kind == "missing" then
    T.eq(p.note, "", where .. ": no note")
  end
  -- the Shopping list's note is the plan's state and nothing else (Draft..., Locked..., n blocked)
  if kind == "shop" then
    local first = p.note:match("^[^\n]*")
    T.ok(first:find("^Draft: ") or first:find("^Locked"), where .. ": the note is the plan's state (" .. p.note .. ")")
  end
  if D.view == "cooldowns" or D.view == "characters" then
    T.ok(not vis(D.W.bar), where .. ": no profession bar")
    T.ok(txt(D.W.barText) ~= "", where .. ": its own heading")
  end
end

-- every row of every tab: forward, backward, then again after the other tabs
local function sweep(label)
  local seen = {}
  local tabs = {}
  for i, t in ipairs(SC.tabs()) do if i > 1 then tabs[#tabs + 1] = t.text end end
  local kinds = {}
  local function visit(tab, pass)
    SC.tab(tab)
    local n = #SC.rows()
    local order = {}
    if pass == 2 then for i = n, 1, -1 do order[#order + 1] = i end else for i = 1, n do order[#order + 1] = i end end
    for _, i in ipairs(order) do
      local r = SC.rows()[i]
      if r then
        r.button:Click()
        SC.settle(0.1)
        local snap, p, D = snapshot()
        local row = selectedRow(D)
        local kind = kindOf(D, row)
        kinds[kind] = true
        local where = ("%s / %s / row %d %s (%s)"):format(label, tab, i, tostring(r.text), kind)
        rules(where, D, row, kind, p)
        local k = tab .. "#" .. i .. "#" .. tostring(r.text)
        if seen[k] then
          T.eq(snap, seen[k], where .. ": the same controls whatever was selected before (pass " .. pass .. ")")
        else
          seen[k] = snap
        end
      end
    end
  end
  for _, tab in ipairs(tabs) do visit(tab, 1) end
  for _, tab in ipairs(tabs) do visit(tab, 2) end
  for i = #tabs, 1, -1 do visit(tabs[i], 3) end
  local ks = {}
  for k in pairs(kinds) do ks[#ks + 1] = k end
  table.sort(ks)
  T.note(label .. " kinds: " .. table.concat(ks, ", "))
  return kinds
end

local function setup()
  SC.character{ profs = { tailoring = 150, engineering = 60, mining = 120, fishing = 80, cooking = 60 },
    known = { tailoring = "trainer", engineering = "trainer", cooking = "trainer" },
    bags = { [2589] = 60, [2996] = 10, [2835] = 20, [2840] = 10 }, money = 500000 }
  SC.load()
  local NW = SC.NW
  -- cooldowns: one of yours (ready), one of another character's (running)
  local me = WOW.char.name .. "-" .. WOW.char.realm
  NW.db.profCD = NW.db.profCD or {}
  NW.db.profCD[me] = { class = WOW.char.class, cds = { [18560] = { n = "Mooncloth", k = "tailoring", r = 1, d = 345600 } } }
  NW.db.profCD["Alt-" .. WOW.char.realm] = { class = "MAGE", cds = { [17187] = { n = "Transmute: Arcanite", k = "alchemy", r = time() + 7200, d = 172800 } } }
  T.errorsSince()
end

T.case("controls: every row kind on every tab, Tailoring (open) then Characters", function()
  setup()
  SC.open("tailoring")
  SC.tab("Leveling")
  -- the Shopping list first, ticked: Characters gets an entry
  local shop
  for i, r in ipairs(SC.rows()) do if r.text and r.text:find("Shopping list", 1, true) then shop = i end end
  T.ok(shop, "a Shopping list entry")
  if shop then
    SC.select(shop)
    local W = SC.NW.Native.Debug().W
    T.ok(W.altCheck:IsVisible(), "Save for alts on the Shopping list")
    W.altCheck:Click()
    SC.settle(0.5)
    -- then an ordinary step right after it: the check box goes (the wireframe bug)
    for i, r in ipairs(SC.rows()) do
      local D = SC.NW.Native.Debug()
      SC.select(i)
      local D2 = SC.NW.Native.Debug()
      local row = selectedRow(D2)
      if row and row.step and not row.shop and not row.train then
        T.ok(not W.altCheck:IsVisible(), "Save for alts gone on the step after the Shopping list (" .. tostring(r.text) .. ")")
        break
      end
      SC.select(shop)
    end
  end
  local kinds = sweep("tailoring open")
  for _, k in ipairs({ "shop", "step", "train", "cooldown", "character", "missing", "profit" }) do
    T.ok(kinds[k], "covered a " .. k .. " row")
  end
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("controls: every row kind on every tab, Engineering (tools, make-first)", function()
  setup()
  SC.open("engineering")
  local kinds = sweep("engineering open")
  T.ok(kinds.tool or kinds["make-first"], "covered a tool or make-first row")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("controls: browsing an unlearned profession, a gathering one, Fishing", function()
  setup()
  SC.open("tailoring")
  SC.tab("Leveling")
  SC.browse("Alchemy")
  sweep("alchemy browsed")
  SC.close(); SC.open("tailoring"); SC.tab("Leveling")
  SC.browse("Mining")
  local k = sweep("mining browsed")
  T.ok(k.gather, "covered a gathering row")
  SC.close(); SC.open("fishing")
  local f = sweep("fishing open")
  T.ok(f.fishing, "covered a fishing row")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)

T.case("controls: every row kind, no game templates", { templates = false }, function()
  setup()
  SC.open("tailoring")
  sweep("tailoring open flat")
  SC.close(); SC.open("engineering")
  sweep("engineering open flat")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)
