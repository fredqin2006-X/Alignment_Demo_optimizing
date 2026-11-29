-- Replay actual WP1 connection records through the production post-submit phase.
local lib = assert(arg[1])
local edit, json = dofile(lib .. "/road_edit.lua"), dofile(lib .. "/json.lua")
local evidence = lib .. "/../../../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl"
local samples, reloads = {}, {}
for line in io.lines(evidence) do
    local event = json.decode(line)
    if event.source_line == 636 or event.source_line == 878 then reloads[#reloads+1] = event.data end
    if event.event == "BaseRampObject" then
        local row = event.data.state
        samples[row.m_RoadOut and "exit" or "entry"] = row
    end
end
local function obj(id, props)
    props.GetAddress = function() return id end
    props.IsValid = function() return true end
    return props
end
local world, old = obj(10, {}), obj(11, {})
local function owner() return world end
local function array(t)
    function t:ForEach(f)
        for i, row in ipairs(self) do f(i, {get = function() return row end}) end
    end
    return t
end
local key = {ToString = function() return "ramp" end}
local function actor(id)
    return obj(20 + id, {GetWorld = owner, m_RightRoadID = id, m_LeftRoadID = -1,
        m_CrossSectionKey = key, m_CrossSectionLaneParam = array({})})
end
local map = "/Game/Maps/Levels/MapLevel05"
local pawn = obj(1, {GetWorld = owner, GetFullName = function() return map .. ".Pawn" end})
local level = obj(2, {GetOuter = owner, GetSelectedActor = function() end})
local builder = obj(3, {GetWorld = owner, m_Core = {RampManager = {Map_Ramps = array({})}}})
function StaticFindObject() return {RoadBuilding = function(_, out) out.Result = 0; return builder end} end
local objects = {DSGameLevelSubsystem = {level}, RoadBuildingActor = {builder}}
level.IsCanSave = function() error("undo checked backup before its edit boundary") end
builder.Undo = function() error("undo reached the engine undo stack") end
function FindAllOf(name) return objects[name] or {} end

local function trial(method, sample, mode, expected)
    local native = obj(30, json.decode(json.encode(assert(samples[sample]))))
    local data = native.m_ConnetData
    local id = data.SubRoadID.RoadId
    native.GetWorld = owner
    local main, ramp = actor(0), actor(id)
    local two_main = mode == "two_main" or mode == "two_wrong_direction" or mode == "two_missing"
    local destination = two_main and actor(17) or nil
    objects.DualRoadGeom = {main, ramp}
    if destination then objects.DualRoadGeom[3] = destination end
    objects.BaseRampObject = {native}
    if mode == "stale" then native.GetWorld = function() return old end end
    if mode == "ambiguous" or mode == "outside_reload_duplicate" then objects.BaseRampObject[2] = native end
    if mode == "conflict" then data.outIsSubHead = not native.m_RoadOut end
    if mode == "absent_flag" then native.m_RoadOut = nil end
    if mode == "other_parent" then data.MainRoadId.RoadId = 17 end
    builder.m_Core.RampManager.Map_Ramps = array({})
    if mode == "left_alias" or mode == "outside_reload_duplicate" then
        if mode == "left_alias" then main.m_LeftRoadID, data.MainRoadId.RoadId = 100000, 100000 end
        local exit = {MainRoadId = 0, RampRoadId = id, bAsOut = true}
        local none = {MainRoadId = -1, RampRoadId = -1}
        builder.m_Core.RampManager.Map_Ramps = {ForEach = function(_, visit)
            visit(0, {get = function() return {Ramps = array({exit}), RampIn = none, RampOut = none} end})
            visit(id, {get = function() return {Ramps = array({}), RampIn = none, RampOut = exit} end})
        end}
    end
    if two_main then
        local exit = {MainRoadId = 0, RampRoadId = id, bAsOut = true}
        local entry = {MainRoadId = 17, RampRoadId = id, bAsOut = false}
        local none = {MainRoadId = -1, RampRoadId = -1}
        local finish = mode ~= "two_missing"
        if finish then
            local wrong = mode == "two_wrong_direction"
            objects.BaseRampObject[2] = obj(31, {GetWorld = owner, m_RoadOut = wrong, m_ConnetData = {
                MainRoadId = {RoadId = 17}, SubRoadID = {RoadId = id}, outMainRoadS = 201.125, outIsSubHead = wrong}})
        end
        builder.m_Core.RampManager.Map_Ramps = {ForEach = function(_, visit)
            visit(0, {get = function() return {Ramps = array({exit}), RampIn = none, RampOut = none} end})
            visit(id, {get = function() return {Ramps = array({}), RampIn = finish and entry or none, RampOut = exit} end})
            if finish then
                visit(17, {get = function() return {Ramps = array({entry}), RampIn = none, RampOut = none} end})
            end
        end}
    end
    local core = {}
    for _, road_id in ipairs({0, id, destination and 17 or nil}) do
        core[#core+1] = {RoadId = road_id, CrossSectionKey = key, Geometries = array({}),
            Elevations = {ControlPoints = array({}), Curves = array({})}}
    end
    builder.m_Core.Map_Road = array(core)
    local clock = 0
    local state = {phase = "created_readback", did_submit = true, current_pawn = function() return pawn end,
        world = world, pawn = pawn, level = level, builder = builder, method = method, branch = true,
        before = {[0] = main}, stamps = {}, ready = 5500, preview_id = id, profile = {key = "ramp"},
        params = {parent = 0, side = (mode == "wrong_side" or mode == "left_alias") and "Left" or "Right"}}
    if destination then
        state.before[17] = destination
        state.params.destination_id, state.params.destination = 17, {road_id = "17", side = "Right"}
    end
    local api = {clock = function() return clock end}
    local r = edit.advance(state, api)
    if expected ~= "verified" then
        assert(not r)
        clock = 5500
        r = edit.advance(state, api)
    end
    assert(r.connection_status == expected and r.effect == (expected == "verified" and "applied" or "partial"))
    assert(r.ramp_road_id == tostring(id) and r.requested_main_road_id == "0")
    if two_main then
        assert(r.requested_destination_road_id == "17" and r.main_road_id == "0" and r.native_station_m == data.outMainRoadS)
        assert(r.native_destination_station_m == (mode ~= "two_missing" and 201.125 or nil))
    elseif mode == "left_alias" then
        assert(r.native_station_m == data.outMainRoadS and r.main_road_id == "0")
        local link = r.observed_connections[1]
        assert(#r.observed_connections == 1 and link.native_main_id == 100000 and link.side == "Left")
        assert(link.core_direction == "exit" and #link.core_evidence == 2)
    elseif mode == "stale" or mode == "ambiguous" or mode == "outside_reload_duplicate" then
        assert(not r.native_station_m and not r.main_road_id)
    else
        assert(r.native_station_m == data.outMainRoadS and r.main_road_id == tostring(data.MainRoadId.RoadId))
        local link = r.observed_connections[1]
        assert(link.m_RoadOut == native.m_RoadOut and link.outIsSubHead == data.outIsSubHead)
    end
    edit.complete(state, true, r)
    api.level_supported = function(level_map) return level_map == map end
    api.remove_element = function() error("undo reached the engine deletion path") end
    local native_objects, road_objects, core_roads = objects.BaseRampObject, objects.DualRoadGeom, builder.m_Core.Map_Road
    for _, dry_run in ipairs({true, false}) do
        local started, failure = pcall(edit.begin,
            {method = "edit.undo", params = {dry_run = dry_run, backup = "slot"}}, pawn, api)
        assert(not started and failure.code == "E_GAME_STATE" and failure.message:find("检查点", 1, true))
        local count = two_main and 3 or 2
        assert(objects.BaseRampObject == native_objects and objects.DualRoadGeom == road_objects and #road_objects == count)
        assert(builder.m_Core.Map_Road == core_roads and #core_roads == count)
    end
end
trial("road.merge", "entry", nil, "verified")
trial("road.diverge", "exit", nil, "verified")
trial("road.diverge", "exit", "left_alias", "verified")
trial("road.diverge", "exit", "outside_reload_duplicate", "ambiguous")
trial("road.diverge", "exit", "two_main", "verified")
trial("road.diverge", "exit", "two_wrong_direction", "direction_unverified")
trial("road.diverge", "exit", "two_missing", "missing")
trial("road.merge", "exit", nil, "opposite_direction")
trial("road.diverge", "entry", nil, "opposite_direction")
for mode, status in pairs({stale = "missing", wrong_side = "side_unverified", conflict = "direction_unverified",
    absent_flag = "direction_unverified", ambiguous = "ambiguous", other_parent = "different_parent"}) do
    trial("road.merge", "entry", mode, status)
end
-- Both core and actor have lost the ramp. Independently compare the parent.
local main = actor(0)
main.m_strOpenDRIVE_Right = {ToString = function() return "<laneSection s='0'>" end}
objects.DualRoadGeom, objects.BaseRampObject = {main}, {}
builder.HasRoad = function(_, id) return id == 0 end
builder.m_Core.Map_Road = array({{RoadId = 0, CrossSectionKey = key, Geometries = array({}),
    Elevations = {ControlPoints = array({}), Curves = array({})}}})
local function undo_readback(geometry, sections, expected)
    local baseline = {geometry = geometry, lanes = "ramp", sections = sections, connections = ""}
    local state = {phase = "delete_readback", method = "edit.undo", current_pawn = function() return pawn end,
        world = world, pawn = pawn, level = level, builder = builder, before = {[0] = main}, stamps = {},
        params = {parent = 2}, undo = {id = 2, main = 0, parent_before = baseline, operation = "road.diverge"}}
    local clock, api = 0, {}
    api.clock = function() return clock end
    assert(not edit.advance(state, api) and state.phase == "ramp_readback")
    assert(state.ramp_receipt.effect == "partial" and state.ramp_receipt.restoration.ramp_removed)
    clock = 5500
    local r = edit.advance(state, api)
    assert(r.effect == expected and r.restoration.ramp_removed and r.restoration.connections and r.restoration.lanes)
    assert(r.restoration.geometry == (geometry == "ramp") and r.restoration.sections == (sections == 1))
    assert(r.ramp_road_id == "2" and r.main_road_id == "0")
end
undo_readback("original geometry", 1, "partial")
undo_readback("ramp", 0, "partial")
undo_readback("ramp", 1, "applied")
builder.HasRoad = function() return true end
local stale = {phase = "ramp_readback", method = "edit.undo", current_pawn = function() return pawn end,
    world = world, pawn = pawn, level = level, builder = builder, stamps = {}, ready = 0,
    ramp_receipt = {effect = "partial", restoration = {ramp_removed = true}},
    undo = {id = 2, main = 0, parent_before = {geometry = "ramp", lanes = "ramp", sections = 1, connections = ""}}}
local ok, failure = pcall(edit.advance, stale, {clock = function() return 1 end})
assert(not ok and failure.code == "E_GAME_STATE" and failure.data.core_present and not failure.data.actor_present)
assert(not stale.ramp_receipt)
local function edge(tuple)
    return {MainRoadId = tuple[1], RampRoadId = tuple[2], bAsOut = tuple[3]}
end
assert(#reloads == 2)
for _, snapshot in ipairs(reloads) do
    local editors, active = {}, nil
    for i, captured in ipairs(snapshot.editors) do
        local rows = {}
        for _, row in ipairs(captured.connections) do
            local ramps = {}
            for _, tuple in ipairs(row.ramps) do ramps[#ramps+1] = edge(tuple) end
            rows[row.id] = {Ramps = array(ramps), RampIn = edge(row.RampIn), RampOut = edge(row.RampOut)}
        end
        local editor = obj(100+i, {GetWorld = owner, m_Core = {RampManager = {Map_Ramps = {
            ForEach = function(_, visit)
                for id, row in pairs(rows) do visit({get = function() return id end}, {get = function() return row end}) end
            end}}}})
        editors[i] = editor
        if captured.object == snapshot.singleton then active = editor end
    end
    function StaticFindObject() return {RoadBuilding = function(_, out) out.Result = snapshot.Result; return active end} end
    objects.RoadBuildingActor, objects.BaseRampObject = editors, {}
    objects.DualRoadGeom = {actor(0), actor(1), actor(2)}
    local current = edit.editor_in_world(world)
    assert(current == active)
    local links = edit.connections(nil, false, world, current)["0"]
    assert(#links == 2)
    for _, link in ipairs(links) do
        assert(link.direction == (link.ramp_road_id == "2" and "entry" or "exit"))
        assert(link.source == "Map_Ramps" and link.native_station_m == nil and link.station_source == "unavailable")
        assert(#link.core_evidence == 2 and link.m_RoadOut == nil)
    end
end
print("WP1 entry/exit and active-editor reloads at source lines 636 and 878 passed")

-- Native cancel can leave a selected source in EditGeo even with no preview.
objects.RoadBuildingActor, objects.DualRoadGeom, objects.BaseRampObject = {builder}, {}, {}
function StaticFindObject() return {RoadBuilding = function(_, out) out.Result = 0; return builder end} end
pawn.IsLocallyControlled = function() return true end
builder.m_Core.Map_Road = array({})
builder.m_CreateParams = {}
builder.IsDragging = function() return false end
builder.GetEditRoadId = function(self) return self.m_Core.EditRoadId end
builder.GetEditGeoIndex = function(self) return self.m_Core.EditGeoIndex end
local cancelled = 0
local mode = 10
builder.GetOperateType = function() return mode end
builder.CancelOperate = function() cancelled = cancelled + 1; mode = 1 end
local state = {method = "road.connect", selected = true, source = 0, world = world, level = level,
    pawn = pawn, builder = builder, current_pawn = function() return pawn end, map = map,
    original_id = -1, original_geo = -1, before = {}, stamps = {}}
local anchor = obj(200, {GetWorld = owner})
local selected = anchor
builder.GetCloRoadAnchor = function(_, id) if id == 0 then return anchor end end
level.GetSelectedActor = function() return selected end
level.ClearSelectedActor = function() selected = nil end
builder.m_Core.EditRoadId, builder.m_Core.EditGeoIndex = 0, 2
local outcome = {}
edit.complete(state, false, outcome)
assert(cancelled == 1 and mode == 1 and builder:GetEditRoadId() == -1 and builder:GetEditGeoIndex() == -1)
assert(selected == nil and outcome.data.cleanup_verified and outcome.data.submitted == false)

builder.m_Core.EditRoadId, builder.m_Core.EditGeoIndex = 99, 2
outcome = {}
edit.complete(state, false, outcome)
assert(cancelled == 1 and builder:GetEditRoadId() == 99 and builder:GetEditGeoIndex() == 2)
assert(outcome.data.cleanup_verified == false and outcome.data.submitted == false)
