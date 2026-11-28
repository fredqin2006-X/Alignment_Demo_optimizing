-- Optional observer for the WP6 survey. No rule, road or selection changes.
local function valid(obj) return obj and obj:IsValid() end
local function guid(g) return string.format("%08x-%08x-%08x-%08x", g.A & 0xffffffff,
    g.B & 0xffffffff, g.C & 0xffffffff, g.D & 0xffffffff) end

local function inspect(pawn, map)
    local world = pawn:GetWorld()
    local result = {}
    local builder = StaticFindObject("/Script/DSGame.Default__RoadBuildingActor"):RoadBuilding(result)
    assert(result.Result == 0 and valid(builder) and builder:GetWorld():GetAddress() == world:GetAddress(),
        "Active editor and survey world do not match")
    local core = builder.m_Core
    local data = {map = map, world = world:GetFullName(), editor = builder:GetFullName(),
        bEnforceForbidArea = builder.m_Rules.bEnforceForbidArea, selected = builder:GetEditRoadId(),
        history_cursor = builder.m_SnapshotCursor, roads = {}, actors = {}, covering = {}, passing = {}}
    core.Map_Road:ForEach(function(_, ref)
        local road = ref:get()
        local r = {id = road.RoadId, bAllowModify = road.PrimaryData.bAllowModify,
            bAllowCreateRamp = road.PrimaryData.bAllowCreateRamp, sync_od = road.bSync_od, geometry = {}}
        road.Geometries:ForEach(function(_, gr)
            local g = gr:get()
            r.geometry[#r.geometry+1] = {BS = g.BS, ES = g.ES, BP = {g.BP.Pos.X,g.BP.Pos.Y}, EP = {g.EP.Pos.X,g.EP.Pos.Y}}
        end)
        data.roads[#data.roads+1] = r
    end)
    table.sort(data.roads, function(a,b) return a.id < b.id end)
    core.ForbidAreaManager.Map_ForbidArea:ForEach(function(k,v)
        local ids = {}
        v:get().RoadIds:ForEach(function(_,r) ids[#ids+1] = r:get() end)
        data.covering[guid(k:get())] = ids
    end)
    core.ForbidAreaManager.Map_Passing:ForEach(function(k,v)
        local ids = {}
        v:get().AreaGuids:ForEach(function(_,r) ids[#ids+1] = guid(r:get()) end)
        data.passing[tostring(type(k) == "number" and k or k:get())] = ids
    end)
    for _,actor in ipairs(FindAllOf("ForbidAreaActor") or {}) do
        if valid(actor) and valid(actor:GetWorld()) and actor:GetWorld():GetAddress() == world:GetAddress() then
            local pos = actor:K2_GetActorLocation()
            local row = {name = actor:GetFullName(), origin_cm = {pos.X,pos.Y,pos.Z}}
            local center, extent = {}, {}
            local ok = pcall(function() actor:GetActorBounds(false, center, extent, false) end)
            if ok and type(center.X) == "number" and type(extent.X) == "number" then
                row.bounds_center_cm = {center.X, center.Y, center.Z}
                row.bounds_extent_cm = {extent.X, extent.Y, extent.Z}
            end
            data.actors[guid(actor.m_Guid)] = row
        end
    end
    return data
end

return function(emit, map, encode)
    assert(map == "MapLevel05" or map == "MapLevel_Kurokami")
    local previous
    LoopInGameThreadWithDelay(800, function()
        for _,pawn in ipairs(FindAllOf("DSPawnGameLevel") or {}) do
            if valid(pawn) and pawn:IsLocallyControlled() and pawn:GetFullName():find("/"..map..".",1,true) then
                local ok, data = pcall(inspect, pawn, map)
                local key = ok and encode(data) or tostring(data)
                if key ~= previous then
                    emit(ok and "wp6_survey" or "wp6_survey_error", ok and data or {map = map, error = key})
                    previous = key
                end
                break
            end
        end
        return false
    end)
end
