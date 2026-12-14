------------------------------------------------------------------------
-- ledger_states.lua: the disenchanting ledger driven through its states in one session, for
-- the pictures (shots_ledger.py) and the layout test (tests/20_ledger.lua). Needs wow_ledger.lua.
--   LEDGER_STATES = { { name }, ... } in order; LEDGER_STATE(name) plays up to it and selects
--   the row that shows it.
------------------------------------------------------------------------
local ESS, DUST, SHARD = 16202, 11176, 14343
local done = {}

local function profit(row)
  SC.open("enchanting")
  SC.tab("Profit")
  if row then SC.select(row) end
  SC.settle(0.5)
end

local function start()
  SC.character{ profs = { enchanting = 300 }, known = { enchanting = "trainer" }, money = 100000000 }
  LM.setup()
  for i = 1, 5 do LM.gear(30000 + i, ({ "Bonecrusher Mace", "Gleaming Claymore", "Sentry's Shortsword", "Ironwood Staff", "Raider's Crossbow" })[i], 50 + i) end
  local NW = SC.load()
  WOW.ah[ESS] = { price = 30000, age = 0 }
  WOW.ah[DUST] = { price = 4000, age = 0 }
  WOW.ah[SHARD] = { price = 9000, age = 0 }
  NW.InvalidatePlans()
  SC.settle(2)
end

local aids = {}
LEDGER_STATES = {
  { name = "empty", run = function() start(); profit("Disenchanting") end },
  { name = "bought", run = function()
    for i = 1, 20 do LM.buy(30000 + i % 5 + 1, 20000 + (i * 7919) % 15000) end
    LM.collect()
    profit("Lot 1")
  end },
  { name = "disenchanted", run = function()
    for i = 1, 15 do LM.disenchant(30000 + i % 5 + 1, i % 4 == 0 and { { DUST, 3 } } or { { ESS, 1 + i % 2 } }) end
    SC.advance(10)
    profit("Lot 1")
  end },
  { name = "posted", run = function()
    for i = 1, 8 do aids[i] = LM.post(ESS, 1, 31000) end
    aids[9] = LM.post(DUST, 3, 4200)
    SC.advance(10)
    profit("Lot 1")
  end },
  { name = "sold", run = function()
    for i = 1, 5 do LM.sell(aids[i]) end
    LM.expire(aids[6])
    LM.sell(aids[9], 1)
    LM.collect()
    SC.advance(10)
    profit("Lot 1")
  end },
  { name = "summary", run = function()
    -- an item bought elsewhere, disenchanted: untracked
    LM.gear(30009, "Hand-me-down Blade", 52)
    WOW.giveItem(30009, 1)
    LM.disenchant(30009, { { ESS, 2 } })
    SC.advance(10)
    profit("Disenchanting")
  end },
  { name = "long-name", run = function()
    local LG = SC.NW.Ledger
    LG.RenameLot(LG.Lots()[1].id, "Stranglethorn greens from the Tuesday reset")
    SC.NW.Native.Refresh()
    profit("Stranglethorn")
  end },
  { name = "many-materials", run = function()
    local LG = SC.NW.Ledger
    LG.CloseLot(LG.Lots()[1].id)
    LM.gear(30010, "Crested Heater Shield", 53, 2, 4, 6)
    LM.buy(30010, 26000)
    LM.collect()
    local loot = {}
    for id in pairs(LM.MATS) do loot[#loot + 1] = { id, 1 + id % 3 } end
    table.sort(loot, function(a, b) return a[1] < b[1] end)
    LM.disenchant(30010, loot)
    SC.advance(10)
    profit("Lot 2")
  end },
  { name = "many-lots", run = function()
    local LG = SC.NW.Ledger
    for i = 1, 44 do
      LG.NewLot()
      LM.buy(30000 + i % 5 + 1, 21000 + i * 13)
    end
    LM.collect()
    SC.NW.db.settings.ledgerHistory = true
    SC.NW.Native.Refresh()
    profit("Disenchanting")
  end },
  { name = "many-lots-history", run = function() profit(nil); local rows = SC.rows(); rows[#rows > 12 and 12 or #rows].button:Click(); SC.settle(0.5) end },
}

function LEDGER_STATE(name)
  for _, s in ipairs(LEDGER_STATES) do
    if not done[s.name] then
      done[s.name] = true
      s.run()
    end
    if s.name == name then return end
  end
  error("no ledger state " .. tostring(name))
end
