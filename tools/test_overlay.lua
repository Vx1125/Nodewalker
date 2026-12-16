-- Exercise the actual draw path in the Forever UI mock.
local function up(fn, name)
  for i=1,100 do
    local k,v=debug.getupvalue(fn,i)
    if k==name then return v end
    if not k then break end
  end
  error("missing "..name)
end
for _,templates in ipairs({true,false}) do
T.case("overlay destination and reuse "..tostring(templates),{templates=templates},function()
  SC.character{profs={herbalism=50}}
  local NW=SC.load()
  local s=NW.db.settings
  s.tint,s.showNextLabel,s.liveDots,s.showRangeRing="none",true,false,false
  s.groupSpots,s.groupPx,s.scale=true,26,1
  local map=85
  NW.PlayerPos=function() return map,0.5,0.5 end
  NW.MapSize=function() return 1000,1000 end
  NW.Facing=function() return 0 end
  NW.UpdateProgress=function() end
  NW.db.nodes[85]={}
  NW.db.routes[85]={open=3,stops={{x=.37,y=.5,kind="herb"},{x=.50,y=.56,kind="herb"},{x=.63,y=.5,kind="herb"}}}
  NW.progress[85]={index=2,visited={},direction=1}
  local draw=up(up(NW.DrawOverlay,"draw"),"drawInner")
  local view=up(draw,"view")
  s.overlaySize=1
  NW.SizeOverlay()
  local _, _, _, _, lift = view:GetPoint(1)
  T.ok(lift > 0, "the player marker is raised off the character")
  T.ok(view:GetHeight() + lift * 2 <= NW.overlay:GetHeight(), "the largest overlay fits the screen")
  view:SetSize(640,420)
  NW.DrawOverlay()
  local label=up(draw,"nextLabel")
  T.eq(NW.overlayDestination,NW.db.routes[85].stops[2])
  T.ok(label:IsShown(),"label shown")
  T.ok(label.sub:GetText():find("Stop 2 of 3",1,true))
  local lines=up(up(draw,"getLine"),"lines")
  T.eq(lines[1]:GetThickness(),4,"forward leg")
  T.ok(lines[2]:GetThickness()<4)
  local ticks=up(up(draw,"drawTick"),"ticks")
  T.eq(#ticks,6,"one double and one single chevron")
  T.ok(ticks[1].under:GetThickness()>ticks[1]:GetThickness())
  local marks=up(up(draw,"getMarker"),"markers")
  T.eq(marks[1]:GetWidth(),28)
  T.eq(marks[2]:GetWidth(),34)
  T.eq(marks[2].icon:GetAlpha(),s.fadedAlpha)
  NW.progress[85].index=3
  NW.DrawOverlay()
  T.eq(marks[2].icon:GetAlpha(),1)
  T.eq(marks[3]:GetWidth(),34)
  NW.progress[85].direction=-1
  NW.progress[85].index=2
  s.showNextLabel=false
  NW.DrawOverlay()
  T.ok(not label:IsShown())
  T.eq(lines[2]:GetThickness(),4,"return leg")
  T.ok(lines[1]:GetThickness()<4)
  NW.progress[85].visited[2]=GetTime()
  NW.DrawOverlay()
  T.ok(lines[2]:GetThickness()<4,"picked stops lose gold")
  T.eq(marks[2]:GetWidth(),12)
  T.ok(not ticks[5]:IsShown() and not ticks[5].under:IsShown(),"hide extra chevron and outline")
  T.ok(not NW.overlayDestination,"compass must not highlight a picked stop")
  NW.progress[85].visited[1]=GetTime()
  NW.DrawOverlay()
  T.eq(lines[1]:GetThickness(),1.5,"completed leg is subdued")
  T.ok(lines[2]:GetThickness()>1.5,"unvisited leg keeps normal weight")
  NW.db.routes[85]=nil
  NW.DrawOverlay()
  T.ok(not marks[1]:IsShown())
  T.ok(not ticks[1]:IsShown() and not ticks[1].under:IsShown(),"no stale direction marks")
  -- At high zoom a leg can cross the view with both stops off screen.
  NW.db.routes[85]={open=2,stops={{x=.05,y=.55,kind="herb"},{x=.95,y=.55,kind="herb"}}}
  NW.progress[85]={index=2,visited={},direction=1}
  NW.DrawOverlay()
  T.ok(lines[1]:IsShown(),"crossing leg should be visible")
  T.eq(lines[1]:GetThickness(),4,"active offscreen destination")
  T.ok(not lines[2]:IsShown(),"omit open return leg")
  T.ok(ticks[1]:IsShown(),"visible direction on crossing")
  NW.db.routes[85].stops[1].y=.95
  NW.db.routes[85].stops[2].y=.95
  NW.DrawOverlay()
  T.ok(not lines[1]:IsShown(),"outside view")
  NW.db.routes[85].stops[1]={x=.5,y=.05,kind="herb"}
  NW.db.routes[85].stops[2]={x=.5,y=.95,kind="herb"}
  NW.DrawOverlay()
  T.ok(lines[1]:IsShown(),"vertical crossing")
  map=nil
  NW.DrawOverlay()
  T.ok(not up(draw,"player"):IsShown())
end)
end

T.case("zone map retries missing Forever art and caches success",function()
  SC.character{profs={}}
  local NW=SC.load()
  local draw=up(up(NW.DrawOverlay,"draw"),"drawInner")
  local build=up(draw,"buildTiles")
  NW.db.settings.tint="slate"
  local calls=0
  C_Map.GetMapArtLayers=function()
    calls=calls+1
    if calls==1 then return nil end
    return {{layerWidth=256,layerHeight=256,tileWidth=256,tileHeight=256}}
  end
  C_Map.GetMapArtLayerTextures=function() return {123} end
  build(85,500,500)
  build(85,500,500)
  T.eq(calls,1)
  WOW.advance(0.6)
  build(85,500,500)
  build(85,500,500)
  T.eq(calls,2)
  T.ok(up(build,"tiles")[1]:IsShown())
end)

for _, templates in ipairs({true, false}) do
T.case("Map & Overlay presets restore terrain and live tracking (" .. tostring(templates) .. ")", {templates = templates}, function()
  SC.character{profs = {}}
  local NW = SC.load()
  NW.window:Show()
  NW.ShowTab("map")
  SC.settle()
  local s = NW.db.settings
  local style = SC.findAll(function(o)
    local label, button = rawget(o, "label"), rawget(o, "button")
    return button and label and SC.textOf(label) == "Map style"
  end, NW.window)[1]
  T.ok(style, "map style control is visible")
  if not style then return end
  local function choose(label)
    local button = SC.button(label, NW.window)
    T.ok(button, label .. " preset is visible")
    if button then button:Click(); SC.settle() end
  end
  choose("Farming")
  T.eq(s.liveDots, true)
  T.ok(style.button:IsEnabled())
  choose("Minimal")
  T.eq(s.liveDots, false)
  T.eq(s.tint, "none")
  T.ok(not style.button:IsEnabled(), "no map style interaction with terrain off")
  choose("Questing")
  T.eq(s.liveDots, false)
  T.ok(style.button:IsEnabled(), "map style becomes interactive again")
end)
end
