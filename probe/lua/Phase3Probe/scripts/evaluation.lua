-- WP1, build 7ead11e2. ObjectDump (unlike the generated header) includes both
-- RoadQualityBPLib ReturnValue properties. Keep every borrowed UE value on this tick.
local function live(object)
    return object and object:IsValid()
end

local function required(object, name)
    assert(live(object), name .. " unavailable")
    return object
end

local function text(value)
    if type(value) ~= "string" then value = value:ToString() end
    assert(type(value) == "string", "expected FText/FString")
    return value
end

local function number(value)
    assert(type(value) == "number" and value == value and math.abs(value) < math.huge,
        "expected finite native number")
    return value
end

local function boolean(value)
    assert(type(value) == "boolean", "expected native boolean")
    return value
end

local function array_of(read)
    return function(values)
        local copy = {}
        if type(values) == "table" then
            -- UE4SS 30afe5ff materializes UFunction return/out arrays as Lua
            -- tables of UnrealParam wrappers (also for arrays inside a return struct).
            local length = #values
            for i in pairs(values) do
                assert(math.type(i) == "integer" and i >= 1 and i <= length, "invalid native array key")
            end
            for i = 1, length do copy[i] = read(values[i]:get()) end
        else
            -- Reflected property TArray. ForEach stays inside the native length.
            values:ForEach(function(i, entry) copy[i] = read(entry:get()) end)
        end
        return copy
    end
end

local function record(fields)
    return function(row)
        local copy = {}
        for name, read in pairs(fields) do
            local value = row[name]
            assert(value ~= nil, "missing native field " .. name)
            copy[name] = read(value)
        end
        return copy
    end
end

local logs = array_of(text)
local quality = array_of(record({
    Name = text, Description = text, Unit = text, Value = number, Score = number,
}))
local quantity = record({
    Earthwork = record({
        CutVolume = number, FillVolume = number, Balance = number,
        StationData = array_of(record({Station = number, CutArea = number, FillArea = number})),
    }),
    Pavement = record({SlopeArea = number, BridgeArea = number, TunnelArea = number, TotalArea = number}),
    BridgeTunnel = record({
        BridgeCount = number, TotalBridgeLength = number, TotalBridgeArea = number,
        Bridges = array_of(record({
            Name = text, StartK = number, EndK = number, Length = number, Area = number,
            BeamType = text, PierType = text, Spans = array_of(number),
            StartAbutmentLen = number, EndAbutmentLen = number, SkewAngle = number, bRightSide = boolean,
        })),
        TunnelCount = number, TotalTunnelLength = number, TotalTunnelArea = number,
        Tunnels = array_of(record({
            Name = text, StartK = number, EndK = number, Length = number, Area = number,
            TunnelType = number, DoorType = number,
        })),
    }),
    ProtectionArea = number, LandUseArea = number,
})

local function observed(read)
    local ok, value = pcall(read)
    if ok then return {ok = true, value = value} end
    return {ok = false, error = tostring(value)}
end

local function cdo(class)
    return required(StaticFindObject("/Script/DSGame.Default__" .. class), class)
end

local function built_roads(engine, world)
    local registry = required(FindFirstOf("OpenDRIVE_AccessCtrl"), "OpenDRIVE_AccessCtrl")
    assert(registry:GetOuter():GetAddress() == engine:GetAddress(), "road registry belongs to another engine")
    local class = required(StaticFindObject("/Script/DSGame.DualRoadGeom"), "DualRoadGeom class")
    local roads, seen = {}, {}
    registry.m_GameRoad:ForEach(function(_, entry)
        local actor = entry:get()
        if live(actor) and actor:IsA(class) then
            local owner = actor:GetWorld()
            local address = actor:GetAddress()
            if live(owner) and owner:GetAddress() == world:GetAddress() and not seen[address] then
                seen[address] = true
                roads[#roads + 1] = actor
            end
        end
    end)
    return roads
end

local function active_editor(world)
    local result = {}
    local builder = required(cdo("RoadBuildingActor"):RoadBuilding(result), "active editor")
    assert(result.Result == 0, "RoadBuilding did not return Success")
    local owner = builder:GetWorld()
    assert(live(owner) and owner:GetAddress() == world:GetAddress(), "editor world mismatch")
    return builder
end

local function read_road(actor, world, editor, editor_error)
    local id, dual = actor.m_RightRoadID, actor.m_DualID
    assert(math.type(id) == "integer" and id >= 0, "invalid m_RightRoadID")
    local function dual_ids()
        assert(math.type(dual) == "integer" and dual >= 0, "invalid m_DualID")
        return {dual}
    end
    local data = {
        world = string.format("0x%x", world:GetAddress()), actor = actor:GetFullName(),
        road_id = tostring(id), dual_id = dual, left_road_id = actor.m_LeftRoadID,
    }
    data.Logs_DesignStandard = observed(function()
        assert(editor, editor_error)
        local road = editor.m_Core.Map_Road:Find(id):get()
        assert(road.RoadId == id, "Map_Road key and RoadId disagree")
        return logs(road.Logs_DesignStandard)
    end)
    data.GetLog_DesignStandard = observed(function()
        -- The static getter accepts only an ID. Verify its editor's world first.
        assert(editor, editor_error)
        local out = {}
        cdo("CloRoadLib"):GetLog_DesignStandard(id, out)
        return logs(out)
    end)
    data.GetAllRoadQualityItems = observed(function()
        return quality(cdo("RoadQualityBPLib"):GetAllRoadQualityItems(dual_ids()))
    end)
    data.CalcRoadQuantityReport = observed(function()
        return quantity(cdo("RoadQualityBPLib"):CalcRoadQuantityReport(dual_ids()))
    end)
    return data
end

return function(emit)
    local function sample()
        local engine = required(FindFirstOf("GameEngine"), "GameEngine")
        local viewport = required(engine.GameViewport, "GameViewport")
        local world = required(viewport.World, "GameViewport.World")
        if not world:GetFullName():find("/MapLevel05.", 1, true) then return end
        local roads = built_roads(engine, world)
        if #roads == 0 then
            emit("evaluation_empty", {world = string.format("0x%x", world:GetAddress()), registered_roads = 0})
            return
        end
        local found, editor = pcall(active_editor, world)
        for _, actor in ipairs(roads) do
            local ok, data = pcall(read_road, actor, world, found and editor, not found and tostring(editor))
            if ok then
                emit("evaluation", data)
            else
                emit("evaluation_read_error", {actor = actor:GetFullName(), error = tostring(data)})
            end
        end
    end
    LoopInGameThreadWithDelay(1000, function()
        local ok, detail = pcall(sample)
        if not ok then emit("evaluation_read_error", {error = tostring(detail)}) end
        return false
    end)
end
