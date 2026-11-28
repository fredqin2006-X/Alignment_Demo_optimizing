-- Exercise the actual bridge dispatcher offline. The fixtures provide read
-- methods only: any attempt to save, submit, or synthesize input fails.
local scripts = assert(arg[1])
local json = dofile(scripts .. "/json.lua")
local map = "/Game/Maps/Levels/MapLevel05"
local world = {IsValid = function() return true end, GetAddress = function() return 100 end}
local function object(name, fields)
    fields.GetAddress = fields.GetAddress or function() return tostring(fields) end
    fields.IsValid = function() return true end
    fields.GetFullName = function() return map .. "." .. name end
    fields.GetWorld = function() return world end
    return fields
end
local pawn = object("pawn", {IsLocallyControlled = function() return true end})
local actor = object("road", {m_RightRoadID = 7})
local level = object("level", {
    GetSelectedActor = function() return nil end, GetOuter = function() return world end,
    m_OperationTypeFirst = 8,
    IsCanSave = function() return true end,
    GetGameLevel = function() return 5 end,
})
local mode, edit_id, dragging, pending_sync = 2, -1, false, false
local core_ids = {7}
local builder = object("builder", {
    m_CreateParams = {bFirst_Click = false},
    GetEditRoadId = function() return edit_id end, GetOperateType = function() return mode end,
    IsDragging = function() return dragging end,
    m_Core = {Map_Road = {ForEach = function(_, visit)
        for _, id in ipairs(core_ids) do
            if visit(id, {get = function() return {RoadId = id} end}) then break end
        end
    end}},
    GetRoadsNeedSync = function(_, id, out) if pending_sync then out[1] = {X = id, Y = 1} end end,
})
local slot = object("slot", {bValid = false})
local archive = object("archive", {GetGameArchive = function() return slot end})
local function string_field(value) return {ToString = function() return value end} end
local resources = object("templates", {GetCrossSections = function()
    return {{TypeCode = string_field("key"), SectionExpr = string_field("(T3.5)")}}
end})
local objects = {DSPawnGameLevel = {pawn}, DSGameLevelSubsystem = {level},
    RoadBuildingActor = {builder}, DualRoadGeom = {actor}}
function StaticFindObject(path)
    assert(path == "/Script/DSGame.Default__RoadBuildingActor")
    return {RoadBuilding = function(_, out) out.Result = 0; return builder end}
end
function FindAllOf(class) return objects[class] or {} end
function FindFirstOf(class)
    if class == "GameEngine" then
        local viewport = {IsValid = function() return true end, World = world}
        return {IsValid = function() return true end, GameViewport = viewport}
    end

    return ({DSGameInstanceSubsystem = archive, ResourceManage = resources})[class]
end

local pending, response, tick
local foreground = true
local bindings = {
    start = function() end,
    take = function() local job = pending; pending = nil; return job end,
    finish = function(_, value) response = json.decode(value) end,
    clock_ms = function() return 0 end,
    level_supported = function(path) return path == "/Game/Maps/Levels/MapLevel05" end,
    is_foreground = function() return foreground end,
}
package.loadlib = function(_, symbol)
    return bindings[symbol:sub(#"alignment_" + 1)] or function() error("unexpected native call: " .. symbol) end
end
function LoopInGameThreadWithDelay(_, callback) tick = callback end
dofile(scripts .. "/main.lua")

local function check(method, params, expected_error)
    params.dry_run = true
    pending = json.encode({method = method, params = params, generation = 1})
    response = nil
    tick()
    assert(response, method .. " queued a mutation or missed its reply")
    if expected_error then
        assert(response.error and response.error.code == expected_error, json.encode(response))
        return response.error.data
    else
        local r = assert(response.result, json.encode(response))
        assert(r.ready == true and r.dry_run == true)
        r.ready, r.dry_run = nil, nil
        assert(next(r) == nil, "unexpected fields in readiness receipt")
    end
end

check("road.create", {cross_section = "key", design_speed_kmh = 97})
check("road.create", {cross_section = "key", extend_road_id = "7"})
check("road.diverge", {road_id = "7", n_before = 8, n_main_after = 2})
check("road.merge", {road_id = "7"})
check("road.delete", {road_id = "7"})
check("game.save", {})
check("edit.undo", {}, "E_NOT_FOUND")
check("road.create", {cross_section = "absent"}, "E_NOT_FOUND")
check("road.create", {extend_road_id = "8"}, "E_NOT_FOUND")
check("road.diverge", {road_id = "8"}, "E_NOT_FOUND")
check("road.delete", {road_id = "8"}, "E_NOT_FOUND")

builder.m_CreateParams.bFirst_Click = true
for _, method in ipairs({"road.create", "road.diverge", "road.merge", "road.delete", "edit.undo", "game.save"}) do
    local d = check(method, {}, "E_GAME_STATE")
    assert(d.phase == "preflight" and d.edit_road_id == -1 and d.operation_mode == 2)
    assert(d.first_click and d.active_first_click and d.dragging == false and d.modal_visible == false)
end
-- Same-map reload: the old builder must never supply the idle proof.
local old_world = {IsValid = function() return true end, GetAddress = function() return 99 end}
local old_builder = object("old_builder", {})
old_builder.GetWorld = function() return old_world end
objects.RoadBuildingActor = {old_builder, builder}
mode = 1
check("road.diverge", {road_id = "7"})
edit_id = 7
local selected = check("road.diverge", {road_id = "7"}, "E_GAME_STATE")
assert(selected.edit_road_id == 7 and selected.operation_mode == 1 and selected.first_click and not selected.active_first_click)
edit_id, dragging = -1, true
assert(check("game.save", {}, "E_GAME_STATE").dragging == true)
dragging, pending_sync = false, true
assert(check("road.diverge", {road_id = "7"}, "E_GAME_STATE").pending_sync_road_id == 7)
pending_sync, core_ids[2] = false, 8
assert(check("game.save", {}, "E_GAME_STATE").preview_road_id == 8)
core_ids[2] = nil
local modal = object("modal", {IsInViewport = function() return true end})
objects.DSMessageWidget = {modal, modal}
local dialogs = check("game.save", {}, "E_GAME_STATE")
assert(dialogs.modal_visible and dialogs.modal_count == 2 and dialogs.dragging == false)
objects.DSMessageWidget = {}
local getter = builder.IsDragging
builder.IsDragging = nil
local unknown = check("game.save", {}, "E_GAME_STATE")
assert(unknown.dragging_supported == false and unknown.dragging == nil)
builder.IsDragging, mode = getter, 0
check("game.save", {})
-- None still cannot drive a pointer until the road panel has initialized the editor.
local uninitialized = check("road.diverge", {road_id = "7"}, "E_GAME_STATE")
assert(uninitialized.operation_mode == 0 and not uninitialized.active_first_click and uninitialized.level_operation_type == 8)
mode = 3
assert(check("game.save", {}, "E_GAME_STATE").operation_mode == 3)
mode = 2
builder.m_CreateParams.bFirst_Click = false
for _, flag in ipairs({"bSecond_Press", "bSecond_Release", "bThird_Click"}) do
    builder.m_CreateParams[flag] = true
    assert(check("game.save", {}, "E_GAME_STATE").active_first_click == false)
    builder.m_CreateParams[flag] = false
end
foreground = false
check("road.create", {}, "E_GAME_STATE")
check("game.save", {})
slot.bValid = true
check("game.save", {}, "E_GAME_STATE")
slot.bValid = false
map = "/Game/Maps/Levels/Other"
check("game.save", {}, "E_GAME_STATE")
objects.DSPawnGameLevel = {}
check("game.save", {}, "E_GAME_STATE")
