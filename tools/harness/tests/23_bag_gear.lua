dofile(HARNESS_DIR .. "/wow_ledger.lua")

T.case("ledger: choose found gear and attribute its loot without a purchase", function()
  local green, other, dust = 30001, 30002, 11176
  SC.character{ profs = { enchanting = 300 }, known = { enchanting = "trainer" }, bags = { [green] = 1, [other] = 1 } }
  LM.setup()
  LM.gear(green, "Found Greensword", 45)
  LM.gear(other, "Found Coat", 45)
  local identity = { [green] = "Item-found-sword", [other] = "Item-found-coat" }
  rawset(_G, "ItemLocation", {
    CreateFromBagAndSlot = function(_, bag, slot)
      return { GetBagAndSlot = function() return bag, slot end }
    end,
  })
  rawset(C_Item, "GetItemGUID", function(location)
    return identity[C_Container.GetContainerItemID(location:GetBagAndSlot())]
  end)
  local NW = SC.load()
  local LG = NW.Ledger
  local rows = LG.BagCandidates()
  T.eq(#rows, 2, "both greens can be added")
  if #rows ~= 2 then return end
  local picked = rows[1]
  T.eq(LG.QueueBagItem(picked.bag, picked.slot, "stale"), nil, "stale row cannot add a different item")
  SC.open("enchanting")
  SC.tab("Profit")
  SC.select(1)
  local open = SC.button("Add from bags", ProfessionsFrame)
  if not T.ok(open, "visible entry on the ledger overview") then return end
  open:Click()
  local window = NodewalkerDisenchantBags
  if not T.ok(window and window:IsShown(), "bag picker opens") then return end
  local add = SC.button("Add", window)
  if not T.ok(add, "first item can be added") then return end
  add:Click()
  local lot = LG.OpenLot()
  if not T.ok(lot, "add creates the first lot") then return end
  local captured = LG.Summary(lot.id)
  T.eq(captured.added, 1, "added gear tracked")
  T.eq(captured.bought, 0, "added gear doesn't count as a purchase")
  T.eq(captured.paid, 0, "no purchase cost")
  T.eq(LG.QueueBagItem(picked.bag, picked.slot, picked.guid), nil, "cannot add a second copy of one instance")
  local bag, slot, _, n, guid = LG.NextGear(lot.id)
  T.eq(n, 1, "one item ready to disenchant")
  T.eq(guid, picked.guid, "next target matches the item instance")

  local remove = SC.button("Remove", window)
  if not T.ok(remove, "queued row can be removed") then return end
  remove:Click()
  T.eq(LG.Summary(lot.id).added, 0, "removing drops the unprocessed entry")
  T.eq(LG.QueueBagItem(bag, slot, guid), lot, "removed gear can be added again")
  identity[green] = "Item-same-link-different-instance"
  T.eq(select(4, LG.NextGear(lot.id)), 0, "an identical replacement isn't targeted")
  identity[green] = guid

  LM.disenchant(green, { { dust, 2 } }, { interrupt = true })
  T.eq(select(5, LG.NextGear(lot.id)), guid, "interrupted cast keeps the item queued")
  LM.disenchant(green, { { dust, 2 } })
  captured = LG.Summary(lot.id)
  T.eq(captured.added, 1, "finished found item stays in history")
  T.eq(captured.de, 1, "item counted as disenchanted in its lot")
  T.eq(captured.bought, 0, "no auction purchase created")
  T.eq(captured.mats[1] and captured.mats[1].got, 2, "loot follows found gear into its lot")
  T.eq(#T.errorsSince(), 0, "no Lua errors")
end)
