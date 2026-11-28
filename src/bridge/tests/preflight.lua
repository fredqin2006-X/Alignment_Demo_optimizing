-- Exercise the actual bridge dispatcher offline. The fixtures provide read
-- methods only: any attempt to save, submit, or synthesize input fails.
local scripts = assert(arg[1])
local json = dofile(scripts .. "/json.lua")
local map = "/Game/Maps/Levels/MapLevel05"
local function object(name, fields)
    fields.IsValid = function() return true end
    fields.GetFullName = function() return map .. "." .. name end
    return fields
end
local pawn = object("pawn", {IsLocallyControlled = function() return true end})
local actor = object("road", {m_RightRoadID = 7})
local level = object("level", {
    m_OperationTypeFirst = 8,
    IsCanSave = function() return true end,
    GetGameLevel = function() return 5 end,
})
local builder = object("builder", {
    m_CreateParams = {bFirst_Click = false},
    GetEditRoadId = function() return -1 end,
    GetOperateType = function() return 2 end,
})
local slot = object("slot", {bValid = false})
local archive = object("archive", {GetGameArchive = function() return slot end})
local function string_field(value) return {ToString = function() return value end} end
local resources = object("templates", {GetCrossSections = function()
    return {{TypeCode = string_field("key"), SectionExpr = string_field("(T3.5)")}}
end})
local objects = {DSPawnGameLevel = {pawn}, DSGameLevelSubsystem = {level},
    RoadBuildingActor = {builder}, DualRoadGeom = {actor}}
function FindAllOf(class) return objects[class] or {} end
function FindFirstOf(class)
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
check("road.delete", {road_id = "7"})
check("game.save", {})
check("edit.undo", {}, "E_NOT_FOUND")
check("road.create", {cross_section = "absent"}, "E_NOT_FOUND")
check("road.create", {extend_road_id = "8"}, "E_NOT_FOUND")
check("road.diverge", {road_id = "8"}, "E_NOT_FOUND")
check("road.delete", {road_id = "8"}, "E_NOT_FOUND")

builder.m_CreateParams.bFirst_Click = true
for _, method in ipairs({"road.create", "road.diverge", "road.delete", "edit.undo", "game.save"}) do
    check(method, {}, "E_GAME_STATE")
end
builder.m_CreateParams.bFirst_Click = false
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
