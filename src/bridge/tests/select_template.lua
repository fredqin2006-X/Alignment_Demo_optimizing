-- Dispatch through main.lua. Only the empty-slot save and template setter exist
-- on these doubles: attempts to synthesize input or commit a road fail the test.
local scripts = assert(arg[1])
local json = dofile(scripts .. "/json.lua")
local make = dofile(scripts .. "/../tests/widget_fixture.lua")
local function text(value) return {ToString = function() return value end} end
local function object(fields)
    fields.GetAddress = fields.GetAddress or function() return tostring(fields) end
    fields.IsValid = function() return true end
    fields.GetFullName = function() return "/Game/Maps/Levels/MapLevel05.Fixture" end
    return fields
end
local world = object({GetAddress = function() return 101 end})
local function current_world() return world end
local generation, clock, saves, calls = 0, 0, 0, 0
local mode, tick, request, reply
local hooks = {}
function RegisterHook(path, callback) hooks[path] = callback end
local params = {SelectedCrossSectionKey = text("A"), UsedCrossSectionKey = text("A")}
local occupied = object({bValid = true})
local slot = object({bValid = false, FilePath = text("backup"), ArchiveName = text("saved")})
local archive = object({
    m_TipsWidget = make.tips(),
    GetGameArchive = function(_, _, _, index) return index == 1 and slot or occupied end,
    SaveGameArchive = function(_, _, _, index)
        assert(index == 1 and not slot.bValid)
        saves = saves + 1
        slot.bValid = true
        return true
    end,
})
local resources = object({GetCrossSections = function() return {{TypeCode = text("B")}} end})
local editor_mode, edit_id, dragging, pending_id = 2, -1, false, nil
local builder = object({GetWorld = current_world, m_CreateParams = params,
    GetOperateType = function() return editor_mode end, GetEditRoadId = function() return edit_id end,
    IsDragging = function() return dragging end,
    m_Core = {Map_Road = {ForEach = function(_, fn)
        for _, id in ipairs({0, 1}) do
            if fn(nil, {get = function() return {RoadId = id} end}) then break end
        end
    end}},
    GetRoadsNeedSync = function(_, id, out)
        if id == pending_id then out[1] = {X = id, Y = 1} end
    end,
    OnCrossSectionKeyChanged = function(_, key)
        assert(slot.bValid and key == "B")
        calls = calls + 1
        if mode == "apply" then params.SelectedCrossSectionKey = text(key) end
        if mode == "reject" or mode == "log only" then
            local raw = "  游戏原文！\n"
            local function arg(s) return {get = function() return text(s) end} end
            hooks["/Script/DSGame.DSTools:Warning"](nil, arg(raw), arg("warning"))
            if mode == "reject" then
                archive.m_TipsWidget.CanvasPanel.items[1] = make.widget({Text_Info = make.label(raw), Time = 1})
            end
        end
    end,
})
local pawn = object({IsLocallyControlled = function() return true end, GetWorld = current_world})
local level = object({GetSelectedActor = function() return nil end, GetOuter = current_world, IsCanSave = function() return true end, GetGameLevel = function() return 5 end})
function StaticFindObject(path)
    assert(path == "/Script/DSGame.Default__RoadBuildingActor")
    return {RoadBuilding = function(_, out) out.Result = 0; return builder end}
end
function FindAllOf(class)
    return ({RoadBuildingActor = {builder}, DSPawnGameLevel = {pawn}, DSGameLevelSubsystem = {level},
        DualRoadGeom = {object({GetWorld = current_world, m_RightRoadID = 0}), object({GetWorld = current_world, m_RightRoadID = 1})}})[class] or {}
end
function FindFirstOf(class)
    if class == "GameEngine" then
        local viewport = {IsValid = function() return true end, World = world}
        return {IsValid = function() return true end, GameViewport = viewport}
    end
    return ({DSGameInstanceSubsystem = archive, ResourceManage = resources})[class] end
local bindings = {start = function() end, clock_ms = function() return clock end, level_supported = function() return true end,
    take = function() local next_request = request; request = nil; return next_request end,
    job_active = function(id) return id == generation end,
    finish = function(id, json_reply) assert(id == generation and not reply); reply = json.decode(json_reply) end}
package.loadlib = function(_, name) return bindings[name:sub(11)] or function() error("unexpected " .. name) end end
function LoopInGameThreadWithDelay(_, callback) tick = callback end
dofile(scripts .. "/main.lua")
local function run(action, dry)
    mode, reply = action, nil
    generation = generation + 1
    request = json.encode({generation = generation, method = "cross_section.select", params = {backup = "slot", template_key = "B", dry_run = dry}})
    for _ = 1, 30 do
        clock = clock + 100
        tick()
        if reply then return reply end
        if action == "busy after backup" and slot.bValid then params.bSecond_Press = true end
        if action == "edit after backup" and slot.bValid then edit_id = 0 end
        if action == "sync after backup" and slot.bValid then pending_id = 1 end
    end
    error("missing selection reply")
end
assert(run("dry", true).result.ready and saves == 0 and calls == 0)
params.bFirst_Click = true
assert(run("busy", false).error.code == "E_GAME_STATE" and saves == 0 and calls == 0)
params.bFirst_Click = false
slot.bValid = true
assert(run("full", false).error.code == "E_GAME_STATE" and calls == 0)
slot.bValid = false
local busy = run("busy after backup", false).error
assert(busy.code == "E_GAME_STATE" and busy.data.backup == "saved" and calls == 0)
params.bSecond_Press, slot.bValid = false, false
editor_mode = 1
params.bFirst_Click, params.bSecond_Press, params.bSecond_Release, params.bThird_Click = true, true, true, true
assert(run("dry", true).result.ready and calls == 0)
edit_id = 0
assert(run("editing", true).error.code == "E_GAME_STATE")
edit_id, dragging = -1, true
assert(run("dragging", true).error.code == "E_GAME_STATE")
dragging, pending_id = false, 0
assert(run("pending sync", false).error.data.road_id == "0" and not slot.bValid and calls == 0)
pending_id = nil
assert(run("edit after backup", false).error.data.backup == "saved" and calls == 0)
edit_id, slot.bValid = -1, false
local pending = run("sync after backup", false).error
assert(pending.data.road_id == "1" and pending.data.backup == "saved" and calls == 0)
pending_id, slot.bValid = nil, false
local success = run("apply", false).result
assert(calls == 1 and success.previous_key == "A" and success.selected_key == "B" and success.backup == "saved")
assert(#success.game_messages == 0 and params.UsedCrossSectionKey:ToString() == "A")
params.SelectedCrossSectionKey, slot.bValid = text("A"), false
local silent = run("ignore", false).error
assert(calls == 2 and silent.code == "E_NOT_APPLIED" and silent.data.before.selected_key == "A" and silent.data.after.selected_key == "A")
slot.bValid = false
local rejected = run("reject", false).error
assert(calls == 3 and rejected.code == "E_GAME_REJECTED" and rejected.message == "  游戏原文！\n")
assert(rejected.data.source == "show_tip" and rejected.data.type == "warning" and rejected.data.backup == "saved")
assert(#rejected.data.messages == 2 and rejected.data.messages[1].source == "tips_warning")
assert(rejected.data.messages[2].source == "show_tip" and rejected.data.messages[2].message == rejected.message)
slot.bValid = false
local log_only = run("log only", false).error
assert(log_only.code == "E_NOT_APPLIED" and #log_only.data.messages == 0)
