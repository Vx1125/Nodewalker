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
  end)
end
