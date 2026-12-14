-- Run with the Nodewalker harness in this checkout.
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

-- Force the craft path so auction quotes cannot change this batch test.
for _,bank in ipairs({0,1,2,3,4}) do
  T.case("Fire Oil bank "..bank,function()
    SC.character{profs={},ah="default"}
    local NW=SC.load()
    NW.db.settings.planUseBags=true
    NW.db.settings.planSellBack=false
    SC.give(6371,bank,"bank")
    T.eq(NW.ItemCount(6371),bank)
    local oil
    for _,r in ipairs(NW.RECIPES.alchemy) do if r.item==6371 then oil=r end end
    T.ok(oil,"Fire Oil recipe")
    local p={from=250,to=251,steps={}}
    for _,r in ipairs(NW.RECIPES.alchemy) do
      if r.item==6049 or r.item==21546 then table.insert(p.steps,{recipe=r,mats=r.reagents,crafts=1,from=250,to=251,make={[6371]=oil}}) end
    end
    T.eq(#p.steps,2)
    local prep=NW.PlanPrep("alchemy",p)
    local crafts=0
    for _,entries in pairs(prep) do for _,e in ipairs(entries) do if e.recipe.item==6371 then crafts=crafts+e.crafts end end end
    T.eq(crafts,math.ceil((4-bank)/2),"prep crafts")
    local fish=0
    for _,e in ipairs(NW.ShoppingList("alchemy",p)) do if e.id==6359 then fish=e.buy end end
    T.eq(fish,crafts*2,"fish purchases")
  end)
end

for _,k in ipairs({"alchemy","tailoring","blacksmithing","engineering","leatherworking","enchanting","cooking"}) do
for _,r in ipairs({1,75,150,225}) do
T.case(k..r,function()
 SC.character{profs={[k]=r},known={[k]="trainer"},ah="default"}
 local NW=SC.load()
 T.ok(NW.ProfSkill(k))
 local to=math.min(300,r==1 and 75 or r+75)
 local p=SC.plan(k,r,to)
 T.ok(#p.shopping>0)
 for _,e in ipairs(p.shopping) do if e.buy>0 then WOW.giveItem(e.id,e.buy) end end
 SC.advance(5)
 local q=SC.plan(k,r,to)
 for _,e in ipairs(q.shopping) do T.eq(e.buy,0,"extra "..e.id) end
 T.eq(#q.steps,#p.steps)
 for i,s in ipairs(q.steps) do T.eq(s.recipe,p.steps[i].recipe) T.eq(s.crafts,p.steps[i].crafts) end
end)
end
end
for _,k in ipairs({"alchemy","tailoring","blacksmithing","engineering","leatherworking","enchanting","cooking"}) do
T.case(k.." craft",function()
 SC.character{profs={[k]=1},known={[k]="trainer"},ah="default"}
 local NW=SC.load()
 local p=SC.plan(k,1,75)
 for _,e in ipairs(p.shopping) do if e.buy>0 then WOW.giveItem(e.id,e.buy) end end
 SC.advance(5)
 local name=p.steps[1].recipe
 SC.learn(k,name)
 local gain=SC.craft(k,name,1)
 T.ok(gain>0,"no gain from "..name)
 local q=SC.plan(k,1+gain,75)
 for _,e in ipairs(q.shopping) do T.eq(e.buy,0,"extra "..e.id.." after "..name) end
end)
end

for _,mode in ipairs({"absent","quoted","empty","error","zero"}) do
T.case("Auctionator "..mode,function()
 local ah=false
 if mode=="quoted" then ah={[2447]={price=321,age=2}} elseif mode~="absent" then ah={} end
 SC.character{profs={alchemy=1},ah=ah}
 local NW=SC.load()
 if mode=="error" then Auctionator.API.v1.GetAuctionPriceByItemID=function() error("simulated") end end
 if mode=="zero" then Auctionator.API.v1.GetAuctionPriceByItemID=function() return 0 end end

 NW.InvalidatePlans(false)
 T.eq(NW.HasAuctionator(),mode~="absent")
 if mode=="quoted" then T.eq(NW.PriceAge(2447),2) T.eq(NW.BuyPrice(2447),321) else T.eq(NW.BuyPrice(2447),nil) end
 T.ok(#SC.plan("alchemy",1,75).steps>0)
end)
end
