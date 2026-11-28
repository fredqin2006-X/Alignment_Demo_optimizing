local pawn,lab=...
local b=FindFirstOf("RoadBuildingActor")
b:SetOperateType(1)
local core=b.m_Core
local roads=core.Map_Road
local links=core.ConnectRoadManager.Map_ConnectRoads
local id=1
local begin,span=28200,28125
local function unwrap(v) return type(v)=="userdata" and v:get() or v end
local function road(n) return unwrap(roads:Find(n)) end
local function geometry(r)
 local g
 r.Geometries:ForEach(function(_,item) g=item:get() end)
 return g
end
local function elevation(r)
 local first,last,curve
 r.Elevations.ControlPoints:ForEach(function(i,item) if i==1 then first=item:get() else last=item:get() end end)
 r.Elevations.Curves:ForEach(function(_,item)curve=item:get()end)
 return first,last,curve
end
if #roads~=4 or not roads:Contains(id) or #links~=0 or core.NextRoadId~=4 then error("unexpected baseline") end
local r=road(id)
local g=geometry(r)
local a,z,c=elevation(r)
if r.CrossSectionKey:ToString()~="EXPWY_3L_SR_34.5m_120" or #r.Geometries~=1 or g.Type~=1 or
 #r.Elevations.ControlPoints~=2 or #r.Elevations.Curves~=1 or c.C~=0 or c.D~=0 then error("not a single straight linear profile") end
local length=g.ES
local x,y=g.BP.Pos.X,g.BP.Pos.Y
local dx,dy=(g.EP.Pos.X-x)/length,(g.EP.Pos.Y-y)/length
local z0,grade=c.A,c.B
if length<=begin+span or math.abs(grade)>0.03 then error("invalid distance or grade") end
local downstream,connector=2,3
for _,roadID in ipairs({downstream,connector}) do
 local item=road(roadID)
 local geo=geometry(item)
 local _,_,old=elevation(item)
 if geo.Type~=1 or #item.Geometries~=1 or #item.Elevations.ControlPoints~=2 or #item.Elevations.Curves~=1 or old.C~=0 or old.D~=0 then
  error("unexpected placeholder road profile")
 end
end
local function move(p,s,zValue)
 p.Pos.X,p.Pos.Y=x+s*dx,y+s*dy
 p.Elevation=zValue
end
local function set_piece(roadId,start,finish,key)
 local item=road(roadId)
 local geo=geometry(item)
 local first,last,curve=elevation(item)
 local zBegin,zEnd=z0+grade*start,z0+grade*finish
 local extent=finish-start
 item.RoadId=roadId
 item.CrossSectionKey=key
 geo.BS,geo.ES,geo.Length=0,extent,extent
 move(geo.BP,start,zBegin); move(geo.MP,(start+finish)/2,zBegin); move(geo.EP,finish,zBegin)
 first.S,first.Z,last.S,last.Z=0,zBegin,extent,zEnd
 curve.S,curve.A,curve.B=0,zBegin,grade
end
roads:Add(downstream,road(id))
roads:Add(connector,road(id))
local wide,narrow="EXPWY_3L_SR_34.5m_120","EXPWY_2L_SR"
set_piece(id,0,begin,wide)
set_piece(connector,begin,begin+span,wide)
set_piece(downstream,begin+span,length,narrow)
local connected={PredecessorDualId=id,PredecessorIsHead=false,SuccessorDualId=downstream,SuccessorIsHead=true,ConnectRoadId=connector}
local empty={PredecessorDualId=-1,PredecessorIsHead=false,SuccessorDualId=-1,SuccessorIsHead=true,ConnectRoadId=-1}
links:Add(id,{HeadConnect=empty,TailConnect=connected})
links:Add(downstream,{HeadConnect=connected,TailConnect=empty})
links:Add(connector,{HeadConnect=connected,TailConnect=connected})
core.NextRoadId=connector+1
b:SubmitDualRoads({{X=id,Y=1},{X=downstream,Y=1},{X=connector,Y=1}})
return "native straight split submitted from "..(begin/100).." m, through "..(span/100).." m, total="..(length/100)
