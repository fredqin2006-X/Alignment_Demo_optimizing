-- Read-only observer loaded as Phase3Probe by the project's development installer.
local scripts = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")
local bridge = scripts .. "../../AlignmentBridge/"
local json = assert(loadfile(bridge .. "scripts/json.lua"))()
local clock = assert(package.loadlib(bridge .. "alignment_native.dll", "alignment_clock_ms"))
local log = assert(io.open(scripts .. "../observations.jsonl", "a"))

local function emit(event, value)
    log:write(json.encode({event = event, tick_ms = clock(),
        utc = os.date("!%Y-%m-%dT%H:%M:%SZ"), value = value}), "\n")
    log:flush()
end

local function valid(obj)
    return obj and obj:IsValid()
end

local function in_map(obj)
    if not valid(obj) then return false end
    local name = obj:GetFullName()
    return name:find("/MapLevel05.", 1, true) ~= nil
end

local function as_array(values, read)
    local result = {}
    values:ForEach(function(_, ref) result[#result + 1] = read(ref:get()) end)
    return result
end

local function vector3(v)
    return {v.X, v.Y, v.Z}
end

local function vector2(v)
    return {v.X, v.Y}
end

local function profile(road)
    local e = road.Elevations
    return {road_id = road.RoadId, hermite = e.bUseHermite,
        points = as_array(e.ControlPoints, function(p) return {p.S, p.Z, p.Tangent.X, p.Tangent.Y} end),
        curves = as_array(e.Curves, function(c) return {c.S, c.A, c.B, c.C, c.D} end)}
end

local function structures(actor)
    local r = actor.m_RoadCtrParser
    local function bridge_row(row)
        return {start_k = row.Start_K, end_k = row.End_K, center_k = row.Center_K,
            is_culvert = row.IsCulvert, preset_key = row.PresetKey:ToString()}
    end
    return {dual_id = actor.m_DualID, left_road_id = actor.m_LeftRoadID,
        right_road_id = actor.m_RightRoadID, bridge_left = as_array(r.DataRows_Bridge_L, bridge_row),
        bridge_right = as_array(r.DataRows_Bridge_R, bridge_row),
        subgrade_left = as_array(r.DataRows_Subgrade_L, vector2),
        subgrade_right = as_array(r.DataRows_Subgrade_R, vector2),
        tunnels = as_array(r.DataRows_Tunnel, function(t)
            return {start_k = t.Start_K, end_k = t.End_K, tunnel_type = t.TunnelType, door_type = t.DoorType}
        end)}
end

local function road_edge(actor)
    local line = actor.m_Line
    local positions = line.EdgePositions
    local edges = {}
    for _, index in ipairs({1, math.max(1, math.floor(#positions / 2)), #positions}) do
        if #positions > 0 then
            local p = positions[index]
            edges[#edges + 1] = {road_id = p.RoadId, s = p.S, t = p.T, type = p.RoadBedType,
                loc = vector3(p.Loc), left = vector3(p.LeftPoint), right = vector3(p.RightPoint)}
        end
    end
    return {id = line.ID, right = line.bRight, count = #positions, sample = edges,
        sections = as_array(line.Sections, function(s) return {s.BS, s.Length, s.RoadBedType} end)}
end

local function slope(actor)
    local box = actor.m_BoundingBox2D
    return {name = actor:GetFullName(), index = actor.m_Index, side = actor.m_SlopeSideType,
        type = actor.m_SlopeType, intersect = actor.m_IsSlopeIntersect,
        patch_runs = #actor.m_SlopePatchRuns, patch_points = #actor.m_PatchPoint,
        bounds = {vector2(box.Min), vector2(box.Max)}}
end

local function snapshot(class, read)
    local data = {}
    for _, actor in ipairs(FindAllOf(class) or {}) do
        if in_map(actor) then
            local ok, value = pcall(read, actor)
            data[#data + 1] = {name = actor:GetFullName(), value = ok and value or nil,
                error = not ok and tostring(value) or nil}
        end
    end
    table.sort(data, function(a, b) return a.name < b.name end)
    return data
end

local function builder(actor)
    local rows = {}
    actor.m_Core.Map_Road:ForEach(function(key, ref)
        local ok, value = pcall(profile, ref:get())
        rows[#rows + 1] = {id = key:get(), value = ok and value or nil,
            error = not ok and tostring(value) or nil}
    end)
    table.sort(rows, function(a, b) return a.id < b.id end)
    return {selected_road = actor:GetEditRoadId(), operate = actor:GetOperateType(),
        snapshot_cursor = actor.m_SnapshotCursor, roads = rows}
end

local function describe(param)
    local read, value = pcall(function() return param:get() end)
    if not read then return {error = tostring(value)} end
    local t = type(value)
    if t == "number" or t == "string" or t == "boolean" then return value end
    local ok, result = pcall(function() return value:ToString() end)
    if ok then return result end
    local named, name = pcall(function() return value:GetFullName() end)
    if named then return name end
    local vector, coordinates = pcall(vector2, value)
    if vector and #coordinates == 2 then return coordinates end
    return {type = t, unavailable = true}
end

local paths = {
    "DSTipsWidget:ShowTip", "DSTools:ShowTip", "DSTools:Warning", "DSTools:Error",
    "BridgePageWidget:ApplyNewBridge", "BridgePageWidget:HandleSplitClicked",
    "BridgePageWidget:ApplyNewViaduct", "TunnelPageWidget:ApplyNewTunnel",
    "BriderTunnelManagerActor:ApplyNewBridge", "BriderTunnelManagerActor:CreateNewBridge",
    "BriderTunnelManagerActor:CreateNewViaduct", "BriderTunnelManagerActor:MouseLeftClick",
    "BriderTunnelManagerActor:SubmitBridgeList", "BriderTunnelManagerActor:ApplyNewTunnel",
    "BriderTunnelManagerActor:CreateNewTunnel", "BriderTunnelManagerActor:SubmitTunnelList",
    "RoadBedSegmentManagerActor:SetCreateParams", "RoadBedSegmentManagerActor:CreateRoadBedSegment",
    "RoadBuildingActor:EditElevation_Started", "RoadBuildingActor:EditElevation_Completed",
    "RoadBuildingActor:OnEditElevationIndexChanged", "RoadBuildingActor:SetOperateType",
    "RoadBuildingActor:GetElevationPoint_R", "RoadBuildingActor:SetElevationPoint_R",
    "RoadBuildingActor:SubmitDualRoads", "RoadBuildingActor:Undo", "RoadBuildingActor:Redo",
    "DSGameInstanceSubsystem:SaveGameArchive", "DSGameInstanceSubsystem:LoadGameArchive",
}
local active = false
local function install_hook(path)
    local full_path = "/Script/DSGame." .. path
    local ok, first, second = pcall(RegisterHook, full_path, function(context, ...)
        if not active then return end
        local args = {}
        for i = 1, select("#", ...) do args[i] = describe(select(i, ...)) end
        emit("native_call", {path = path, context = describe(context), args = args})
    end)
    emit("hook", {path = path, installed = ok, pre = ok and first or nil,
        post = ok and second or nil, error = not ok and tostring(first) or nil})
end

ExecuteInGameThreadWithDelay(1200, function()
    for _, path in ipairs(paths) do install_hook(path) end
    local previous = {}
    LoopInGameThreadWithDelay(750, function()
        active = false
        for _, pawn in ipairs(FindAllOf("DSPawnGameLevel") or {}) do
            if in_map(pawn) and pawn:IsLocallyControlled() then active = true; break end
        end
        if active then
            for _, item in ipairs({{"DualRoadGeom", structures}, {"RoadBuildingActor", builder},
                {"RoadEdgeLineActor", road_edge}, {"SlopePart", slope}}) do
                local class, read = item[1], item[2]
                local data = snapshot(class, read)
                local serialized = json.encode(data)
                if serialized ~= previous[class] then
                    emit(class, data)
                    previous[class] = serialized
                end
            end
        else
            previous = {}
        end
        return false
    end)
end)
