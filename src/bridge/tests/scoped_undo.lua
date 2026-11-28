-- A real road_edit transaction against deterministic reflected-object doubles.
local scripts = assert(arg[1])
local map = "/Game/Maps/Levels/MapLevel05"
local function yes() return true end
local function noop() end
local world = {IsValid = yes, GetAddress = function() return 100 end}
local function array(items)
    function items:ForEach(visit)
        for i, value in ipairs(self) do visit(i, {get = function() return value end}) end
    end
    return items
end
local function object(id, fields)
    fields.IsValid, fields.GetAddress = yes, function() return id end
    fields.GetWorld = function() return world end
    fields.GetFullName = function() return map .. "." .. id end
    return fields
end
local function str(value) return {ToString = function() return value end} end

local function trial(mode)
    local edit = dofile(scripts .. "/road_edit.lua")
    local key = str("EXPWY")
    local levels = object(1, {m_OperationTypeFirst = 8, GetSelectedActor = function() return nil end, GetOuter = function() return world end})
    local pawn = object(2, {IsLocallyControlled = yes,
        BroadcastMouseRightPressed = noop, BroadcastMouseRightReleased = noop,
        Controller = {GetViewportSize = function(_, x, y) x[1], y[1] = 1000, 800 end,
            ProjectWorldLocationToScreen = function(_, _, screen) screen.X, screen.Y = 400, 300; return true end,
            SetMouseLocation = noop}})
    local geometry = {Type = 1, BS = 0, ES = 200, BP = {Pos = {X = 0, Y = 0}}, EP = {Pos = {X = 200, Y = 0}}, DK = 0, DK2 = 0}
    local road = {RoadId = 7, CrossSectionKey = key, Geometries = array({geometry}),
        Elevations = {ControlPoints = array({}), Curves = array({})}}
    local actor = object(3, {m_RightRoadID = 7, m_CrossSectionLaneParam = array({}), m_LeftRoadID = -1, m_PredecessorRoadIds = -1, m_SuccessorRoadIds = -1,
        m_CrossSectionKey = key, m_RoadGeomDrawPoints_Right = {
            RoadGeomDrawPoints_L = array({{S = 0, T = 1, Point = {X = 0, Y = 100, Z = 3}},
                {S = 2, T = 1, Point = {X = 200, Y = 100, Z = 3}}}),
            RoadGeomDrawPoints_R = array({{S = 0, T = -1, Point = {X = 0, Y = -100, Z = 3}},
                {S = 2, T = -1, Point = {X = 200, Y = -100, Z = 3}}})}})
    local roads = {}
    local function core(items)
        return {Map_Road = array(items), EditRoadId = -1, NextRoadId = 8, RecycledIds = array({}),
            JunctionManager = {Map_RoadPassing = array({}), Map_Junctions = array({}),
                Map_Junction_WaitUpdate = array({}), WaitRemoveJunctions = array({}), JunctionIdCount = 0},
            OverlapManager = {Map_Overlaps = array({}), Map_Passing = array({}), IdCount = 0},
            SeparateManager = {Map_Separates = array({}), WaitUpdate = array({})},
            RampManager = {Map_Ramps = array({}), WaitUpdate = array({})},
            ConnectRoadManager = {Map_ConnectRoads = array({})},
            ForbidAreaManager = {Map_Passing = array({}), Map_ForbidArea = array({})}}
    end
    local empty, created = core({}), core({road})
    function created.Map_Road:ForEach(visit)
        visit({get = function() return 7 end}, {get = function() return road end})
    end
    local undo_calls, remove_calls = 0, 0
    local builder = object(4, {m_Core = empty, m_Snapshots = array({empty}), m_SnapshotCursor = 0,
        m_CreateParams = {bFirst_Click = false, bCreateRamp = false, SelectedCrossSectionKey = key, UsedCrossSectionKey = key}, op = 1,
        GetOperateType = function(b) return b.op end, SetOperateType = function(b, op) b.op = op end,
        GetEditRoadId = function(b) return b.m_Core.EditRoadId end,
        IsDragging = function() return false end,
        GetEditGeoIndex = function(b) return b.m_Core.EditGeoIndex end, IsCanPushRoads = yes,
        OnCrossSectionKeyChanged = function(b) b.op = 2 end,
        GetRoadsNeedSync = function(_, id, out)
            if #roads == 0 then out[1] = {get = function() return {X = id, Y = 1} end} end
        end,
        SubmitDualRoads = function(b) roads = {actor}; b.m_CreateParams.bFirst_Click = false end,
        IsCanUndo = function() return mode ~= "fallback" end,
        HasRoad = function(b, id) return id == 7 and b.m_Core == created end,
        Undo = function(b)
            undo_calls = undo_calls + 1
            b.m_Core, b.m_SnapshotCursor = empty, 0
            if mode ~= "stale_actor" then roads = {} end
        end})
    local anchor = object(30, {})
    function builder:GetCloRoadAnchor(id) if id == 7 then return anchor end end
    pawn.BroadcastMouseLeftPressed = noop
    function pawn:BroadcastMouseLeftReleased()
        if builder.m_CreateParams.bFirst_Click then
            builder.m_Core = created
            if mode == "preview_anchor" or mode == "foreign_anchor" or mode == "other_anchor" then
                created.EditRoadId = 7
                if mode == "foreign_anchor" then
                    local foreign_world = object(88, {})
                    anchor.GetWorld = function() return foreign_world end
                end
                local selected = mode == "other_anchor" and object(31, {}) or anchor
                levels.GetSelectedActor = function() return selected end
            end
            builder.m_Snapshots[2], builder.m_SnapshotCursor = created, 1
        end
        builder.m_CreateParams.bFirst_Click = true
    end
    local resource = object(5, {GetCrossSections = function()
        return {{TypeCode = key, SectionExpr = str("(T3.5)"), RoadClass = 0, DesignSpeed = 120}}
    end})
    function FindFirstOf(class) if class == "ResourceManage" then return resource end end
    -- Both editors survive in the same UWorld. Enumeration deliberately starts with the stale one.
    local stale = object(44, {})
    local resolved, success = builder, 0
    local subsystems = {levels}
    function StaticFindObject(path)
        assert(path == "/Script/DSGame.Default__RoadBuildingActor")
        return {RoadBuilding = function(_, out) out.Result = success; return resolved end}
    end
    function FindAllOf(class)
        return ({RoadBuildingActor = {stale, builder}, DSGameLevelSubsystem = subsystems, DualRoadGeom = roads})[class] or {}
    end
    local now = 0
    local api = {level_supported = yes, foreground = yes, current_pawn = function() return pawn end,
        cm = function(n) return n * 100 end, clock = function() return now end,
        remove_element = function(b, id, visible_dialog)
            assert(id == 7 and b:GetEditRoadId() == id and not visible_dialog())
            remove_calls = remove_calls + 1
            b.m_Core, roads = empty, {}
        end}
    local function start(method, params)
        local state = edit.begin({method = method, params = params}, pawn, api)
        assert(state.phase == "editor" and state.backup_name == nil)
        return state
    end
    local function advance(state) now = now + 300; return edit.advance(state, api) end
    local write = start("road.create", {road_class = "Expressway", template_key = "EXPWY", design_speed_kmh = 120,
        points = {{x = 0, y = 0, z = 0}, {x = 2, y = 0, z = 0}}})
    local receipt
    if mode == "foreign_anchor" or mode == "other_anchor" then
        local ok, err = pcall(function() for _ = 1, 4 do advance(write) end end)
        assert(not ok and err.code == "E_GAME_STATE" and err.message == "关卡选区与活动编辑器不一致")
        assert(err.data.edit_road_id == 7 and #roads == 0)
        return
    end
    for _ = 1, 4 do receipt = advance(write) end
    assert(receipt and receipt.road_id == "7")
    edit.complete(write, true, receipt)

    local function denied(fn)
        local ok, err = pcall(fn)
        assert(not ok and type(err) == "table" and err.code == "E_GAME_STATE")
        assert(undo_calls == 0 and remove_calls == 0)
    end
    if mode == "reload_checks" then
        local function preflight() return edit.begin({method = "edit.undo", params = {dry_run = true}}, pawn, api) end
        local snapshot = edit.operation_readback(pawn, false)
        assert(#snapshot.roads == 1 and snapshot.roads[1].road_id == "7" and snapshot.roads[1].length_m == 2)
        assert(snapshot.roads[1].start_m.x == 0 and snapshot.roads[1].end_m.x == 2 and snapshot.slots == nil)
        assert(preflight().ready)
        success = 1
        denied(preflight)
        success = 0
        resolved = object(45, {})
        denied(preflight)
        resolved = builder
        subsystems[2] = object(46, {GetOuter = function() return world end})
        denied(preflight)
        subsystems[2] = nil
        geometry.EP.Pos.X = 250
        denied(preflight)
        geometry.EP.Pos.X = 200
        geometry.ES = 300
        denied(preflight)
        geometry.ES = 200
        road.RoadId = 9
        denied(preflight)
        road.RoadId = 7
        levels.GetSelectedActor = function() return actor end
        denied(preflight)
        levels.GetSelectedActor = function() return nil end
        local pending = start("edit.undo", {})
        resolved = stale
        denied(function() return advance(pending) end)
        return
    end
    if mode == "preview_anchor" then return end
    if mode == "foreign_snapshot" then builder.m_Snapshots[1] = core({{RoadId = 99}}) end
    if mode == "foreign_junction" then
        builder.m_Snapshots[1] = core({})
        builder.m_Snapshots[1].JunctionManager.WaitRemoveJunctions = array({{}})
    end
    local undo = start("edit.undo", {})
    if mode == "changed_during_backup" then builder.m_SnapshotCursor = 2 end
    if mode == "changed_during_backup" then
        local ok, err = pcall(advance, undo)
        assert(not ok and err.code == "E_GAME_STATE" and undo_calls == 0 and remove_calls == 0)
    elseif mode == "fallback" or mode == "foreign_snapshot" or mode == "foreign_junction" then
        assert(advance(undo).operation == "road.create" and undo_calls == 0 and remove_calls == 1)
    else
        assert(advance(undo) == nil and undo_calls == 1)
        if mode == "stale_actor" then
            assert(advance(undo) == nil)
            now = now + 6000
            local ok, err = pcall(advance, undo)
            assert(not ok and err.code == "E_GAME_STATE" and remove_calls == 0 and undo_calls == 1)
        else
            assert(advance(undo).operation == "road.create" and remove_calls == 0)
        end
    end
end
for _, mode in ipairs({"preview_anchor", "foreign_anchor", "other_anchor", "reload_checks", "native", "fallback", "foreign_snapshot", "foreign_junction", "changed_during_backup", "stale_actor"}) do trial(mode) end

-- Raised UE getters after the verified edit must leave a reply for native.cpp
-- to tag/cache. The partial removal already measured by the editor survives.
local edit = dofile(scripts .. "/road_edit.lua")
local function bad_observation() error("getter unavailable") end
local state = {method="road.diverge", did_submit=true}
local ok, failure = edit.finish_observations(state,true,{main_road_id="0",ramp_road_id="1"},bad_observation)
assert(not ok and failure.code == "E_GAME_STATE" and failure.data.effect == "unknown")
assert(failure.data.confirmed.ramp_road_id == "1" and failure.data.recovery == "operation_get")
ok, failure = edit.finish_observations({method="edit.undo",undo={id=1}},false,
    {code="E_GAME_STATE",data={ramp_present=false}},bad_observation)
assert(not ok and failure.data.effect == "partial" and failure.data.observation_unavailable and failure.data.ramp_present == false)
