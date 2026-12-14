-- Synthetic prices isolate display behavior from changes to Auctionator data.
for _, mode in ipairs({"missing", "estimate", "owned", "priced"}) do
  T.case("Shopping price confidence " .. mode, function()
    SC.character{profs={tailoring={rank=1,max=75}}, known={tailoring="trainer"}, ah="default"}
    local NW=SC.load()
    local price=NW.Price
    NW.Price=function(id,...)
      if id==2589 then
        if mode=="estimate" then return 100,"est" end
        if mode=="priced" then return 100,"ah" end
        return nil
      end
      if NW.IsVendor(id) then return price(id,...) end
      return 100,"ah"
    end
    if mode=="owned" then WOW.giveItem(2589,2000) end
    NW.db.settings.planTarget={tailoring=75}
    NW.InvalidatePlans()
    SC.open("tailoring"); SC.tab("Leveling"); SC.settle(2); SC.selectWhere(function(r) return r.shop end)
    local d=NW.Native.Debug()
    local found
    for _,e in ipairs(NW.PlanCosts("tailoring",d.rows.plan).list) do
      if e.id==2589 then found=true; T.eq(e.buy>0,mode~="owned") end
    end
    T.ok(found,"linen in list")
    local linen
    for _,row in ipairs(d.W.reagents) do
      if row.id==2589 and row:IsShown() then linen=row.price:GetText() end
    end
    T.ok(linen,"linen row visible")
    local parts={}
    for _,line in ipairs(d.W.stats.lines) do if line:IsShown() then parts[#parts+1]=line:GetText() end end
    local stats=table.concat(parts,"\n")
    for _,s in ipairs({linen,d.rows[1].right,assert(stats:match("To buy:[^\n]*"),"missing total"),stats:match("Auction:[^\n]*") or ""}) do
      T.eq(s:find("?",1,true)~=nil,mode=="missing","unknown in "..s)
      T.eq(s:find("~",1,true)~=nil,mode=="estimate","estimate in "..s)
    end
    if mode=="owned" then return end
    SC.selectWhere(function(row)
      local st=row.step
      return st and not row.prep and not row.train and st.bought and (st.bought.mats[2589] or 0)>0
    end)
    for _,line in ipairs(d.W.stats.lines) do
      local value=line:GetText() or ""
      if value:find("Cost:",1,true) then
        T.eq(value:find("?",1,true)~=nil,mode=="missing","step unknown")
        T.eq(value:find("~",1,true)~=nil,mode=="estimate","step estimate")
        return
      end
    end
    T.fail("no step cost")
  end)
end

for _,n in ipairs({0,1,2}) do
  T.case("Alt purchases after sending "..n,function()
    SC.character{name="Sender",profs={enchanting=80},bags={[10938]=n},ah={[10940]=20000,[2320]=1}}
    local NW=SC.load()
    local M=NW.ProfMS
    local ck="Alt-"..M.myRealm()
    M.setTracked(ck,"enchanting",true)
    NW.db.altShop={[ck]={enchanting={from=80,to=81,t=time(),items={
      {g="m",id=10938,need=2,have=0},{g="m",id=10940,need=1,have=0},
      {g="m",id=2320,need=1,have=0}}}}}
    SC.open("enchanting"); SC.tab("Characters"); SC.advance(2)
    local d=NW.Native.Debug()
    local vendor=NW.PriceParts(2320)
    T.ok(vendor>1,"vendor test fixture")
    T.eq(d.rows[1].total,20000+vendor,"thread bought at vendor")
    T.eq(d.rows[1].right:find("?",1,true)~=nil,n<2,"alt row")
    for _,r in ipairs(d.W.reagents) do
      if r.id==10938 then
        T.eq(r.price:GetText():find("?",1,true)~=nil,n<2,"alt reagent")
        return
      end
    end
    T.fail("missing essence row")
  end)
end
for _,owned in ipairs({0,1,2}) do
  T.case("Enchant materials vs remaining "..owned,function()
    local name="Enchant Bracer - Minor Agility"
    SC.character{profs={enchanting=80},known={enchanting={name}},bags={[10938]=owned},ah={[10940]=20000}}
    local NW=SC.load()
    SC.open("enchanting"); SC.tab("Missing"); SC.type(name); SC.select(name)
    local d=NW.Native.Debug()
    for _,line in ipairs(d.W.stats.lines) do
      local text=line:GetText() or ""
      if text:find("Materials:",1,true) then
        local full,rest=text:match("^(.-)To buy:(.*)")
        T.ok((full or text):find("?",1,true),"full cost unknown")
        T.eq(rest~=nil,owned>0,"show separate purchase after partial ownership")
        if rest then T.eq(rest:find("?",1,true)~=nil,owned<2,"remaining cost") end
        return
      end
    end
    T.fail("no material totals")
  end)
end
