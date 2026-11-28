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
        if type(values) == "table" and not values.ForEach then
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
local quality_fields = record({
    Name = text, Description = text, Unit = text, Value = number, Score = number,
})
local quality = array_of(function(item)
    local copy = quality_fields(item)
    copy.comparison_granularity = "native_read_only"
    return copy
end)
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

-- One selector covers all entries of a repeated native field. Only include
-- numeric fields actually present in the observation.
local function quantity_items(report)
    local paths, items = {}, {}
    local function collect(value, path)
        if type(value) == "number" then paths[path] = true end
        if type(value) ~= "table" then return end
        for key, child in pairs(value) do
            local field = type(key) == "number" and path .. "[]" or
                (path == "" and key or path .. "." .. key)
            collect(child, field)
        end
    end
    collect(report, "")
    for path in pairs(paths) do
        -- Both game detail cards and the native report agree on these fields
        -- for the sampled main road and ramp in the v1.0 build.
        if path == "Earthwork.CutVolume" or path == "Earthwork.FillVolume" then
            items[#items+1] = {field_path = path, unit = "m³",
                unit_source = "same_road_ui", comparison_granularity = "same_road_ui"}
        else
            items[#items+1] = {field_path = path, unit_source = "not_reported", comparison_granularity = "native_read_only"}
        end
    end
    table.sort(items, function(a, b) return a.field_path < b.field_path end)
    return items
end

local function observed(read)
    local ok, value = pcall(read)
    if ok then return {ok = true, value = value} end
    return {ok = false, error = type(value) == "table" and value.message or tostring(value)}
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

local function read_road(actor, world, editor, editor_error)
    local id, dual = actor.m_RightRoadID, actor.m_DualID
    if math.type(id) ~= "integer" or id < 0 or math.type(dual) ~= "integer" or dual < 0 then
        error({code = "E_GAME_STATE", message = "注册道路的原生 ID 无效"}, 0)
    end
    local function core_road()
        assert(editor, editor_error)
        local road = editor.m_Core.Map_Road:Find(id):get()
        assert(road.RoadId == id, "Map_Road key and RoadId disagree")
        return road
    end
    local observed_at_utc = os.date("!%Y-%m-%dT%H:%M:%SZ")
    local property = observed(function() return logs(core_road().Logs_DesignStandard) end)
    local getter = observed(function()
        core_road()
        local out = {}
        cdo("CloRoadLib"):GetLog_DesignStandard(id, out)
        return logs(out)
    end)
    local items = observed(function()
        return quality(cdo("RoadQualityBPLib"):GetAllRoadQualityItems({dual}))
    end)
    local report = observed(function()
        return quantity(cdo("RoadQualityBPLib"):CalcRoadQuantityReport({dual}))
    end)
    return {
        road_id = tostring(id), dual_id = dual, observed_at_utc = observed_at_utc,
        _feedback_context = (property.ok or getter.ok) and
            (tostring(world:GetAddress()) .. "/" .. tostring(editor:GetAddress())) or nil,
        design_standard_logs = {property = property, getter = getter},
        quality_items = items, quantity_report = report, quantity_items = quantity_items(report.value),
        coverage = {world = string.format("0x%x", world:GetAddress()), actor = actor:GetFullName(),
            phase = "evaluation", dual_ids = {dual},
            quantity_source = "RoadQualityBPLib.CalcRoadQuantityReport",
            quantity_attribution = "unknown", road_version_known = false, verdict = "not_evaluated"},
    }
end

-- Callable by the public tool and by WP3 for the same registered road in the same tick.
return function(engine, world, road_id, resolve_editor)
    local target
    local registered, roads = pcall(built_roads, engine, world)
    if not registered then error({code = "E_GAME_STATE", message = tostring(roads)}, 0) end
    for _, actor in ipairs(roads) do
        if tostring(actor.m_RightRoadID) == road_id then
            if target then error({code = "E_GAME_STATE", message = "原生道路编号重复"}, 0) end
            target = actor
        end
    end
    if not target then error({code = "E_NOT_FOUND", message = "当前世界未注册此道路"}, 0) end
    local ok, editor = pcall(resolve_editor, world)
    local reason = not ok and (type(editor) == "table" and editor.message or tostring(editor))
    return read_road(target, world, ok and editor, reason)
end
