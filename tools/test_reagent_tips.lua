T.case("Forever tips follow the current item on a reused reagent row",function()
  SC.character{profs={tailoring=1},known={tailoring="trainer"},ah="default"}
  local NW=SC.load()
  SC.open("tailoring"); SC.tab("Leveling"); SC.settle(2)
  SC.selectWhere(function(r) return r.shop end)
  local row=NW.Native.Debug().W.reagents[1]
  local enter=row:GetScript("OnEnter")
  local captured={}
  local noop=function() end
  local original=GameTooltip
  GameTooltip={SetOwner=noop,SetItemByID=noop,Show=noop,AddLine=function(_,s) captured[#captured+1]=s end}
  for id,term in pairs({[249427]="Deviate",[249428]="Basilisk",[248825]="Hyjal Bear",[274030]="Summit",[14344]="rare"}) do
    row.id=id; captured={}; enter(row)
    T.eq(captured[1],"Forever tip")
    T.ok(captured[2]:find(term,1,true))
  end
  row.id=2589; captured={}; enter(row)
  T.eq(#captured,0,"unrelated item inherits no suggestion")
  GameTooltip=original
end)
