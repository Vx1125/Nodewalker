-- Run with the Nodewalker harness from 1864a86 against this checkout.
-- python tools/harness/run.py tools/test_shopping.lua
T.case("unlearned alchemy shopping list remains valid after purchase",function()
  SC.character{profs={}, ah="default"}
  local NW=SC.load()
  NW.db.settings.planUseBags=true
  T.ok(not NW.ProfSkill("alchemy"),"expected unlearned alchemy")
  local function steps(p)
    local t={}
    for _,s in ipairs(p.steps) do t[#t+1]=(s.recipe or "gap").."x"..tostring(s.crafts) end
    return table.concat(t,", ")
  end
  local p=SC.plan("alchemy",1,75)
  T.ok(#p.shopping>0 and #p.steps>0,"expected a plan")
  for _,e in ipairs(p.shopping) do if e.buy>0 then WOW.giveItem(e.id,e.buy) end end
  SC.advance(5)
  local q=SC.plan("alchemy",1,75)
  for _,e in ipairs(q.shopping) do T.eq(e.buy,0,"unexpected additional purchase for item "..e.id) end
  T.eq(steps(q),steps(p),"plan changed after buying the list")
  T.eq(q.shoppingTotal,0,"shopping subtotal after purchase")
end)

for _,n in ipairs({0,1,2}) do
T.case("owned "..n,function()
  SC.character{name="Sender",profs={enchanting=80},bags={[10938]=n},ah={[10940]=20000}}
  local NW=SC.load()
  local M=NW.ProfMS
  local ck="Alt-"..M.myRealm()
  M.setTracked(ck,"enchanting",true)
  NW.db.altShop={[ck]={enchanting={from=80,to=81,t=time(),items={{g="m",id=10938,need=2,have=0},{g="m",id=10940,need=1,have=0}}}}}
  SC.open("enchanting");SC.tab("Characters");SC.advance(2)
  local p=M.altPlans()[1]
  local _,entries,sum,missing=M.altEntries(p)
  T.eq(sum,20000);T.eq(missing,n<2 and 1 or 0)
  local found=false
  for i=1,50 do
    local key,w=debug.getupvalue(NW.Native.Render,i)
    if key=="W" then
      found=true
      local buy={}
      for _,e in ipairs(w.short) do buy[e[1]]=e[2] end
      T.eq(buy[NW.ItemName(10938)] or 0,2-n,"Search AH should subtract sendable stock")
      T.eq(buy[NW.ItemName(10940)],1,"priced dust")
    end
  end
  T.ok(found)
end)
end
