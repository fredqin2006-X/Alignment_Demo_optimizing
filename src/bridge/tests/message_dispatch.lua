-- Drive main.lua's normal asynchronous game.save path. All objects, text and
-- native bindings below are test doubles. No named pipe or game process.
local scripts = assert(arg[1])
local json = dofile(scripts .. "/json.lua")
local make = dofile(scripts .. "/../tests/widget_fixture.lua")
local tick, pending, response, generation, mode
local hooks = {}
function RegisterHook(path, fn) hooks[path] = fn end
function LoopInGameThreadWithDelay(_, fn) tick = fn end
local function yes() return true end
local function param(v) return {get = function() return v end} end
local function value(v) return {ToString = function() return v end} end
local world = {IsValid = yes, GetAddress = function() return 100 end}
local next_address = 0
local function object(fields)
    next_address = next_address + 1
    local address = next_address
    fields.GetAddress = function() return address end
    fields.GetWorld = function() return world end
    fields.IsValid = yes
    fields.GetFullName = function() return "/Game/Maps/Levels/MapLevel05.Fixture" end
    return fields
end
local slot = object({FilePath = value("p"), ArchiveName = value("n")})
local raw = " \t\r\n中😀\\\"\0 "
local w = make.box("", raw, false)
local unreadable
local archive = object({GetGameArchive = function() if not unreadable then return slot end end,
    m_MessageBoxWidget = w, m_TipsWidget = make.tips(),
    SaveGameArchive = function()
        if mode == "rejected" or mode == "native_false" or mode == "contradiction" then
            hooks["/Script/DSGame.DSTools:Warning"](nil, param(value(raw)), param(value(" \t ")))
            w.attached = true
            unreadable = mode == "native_false"
            slot.bValid = mode == "contradiction"
            return false
        end
        if mode == "saved" then slot.bValid = true end
        return slot.bValid
    end})
local objects = {DSMessageWidget = {w}, DSGameLevelSubsystem = {object({GetSelectedActor = function() return nil end, GetOuter = function() return world end,
    GetGameLevel = function() return 5 end, IsCanSave = yes})},
    DSPawnGameLevel = {object({IsLocallyControlled = yes})}, RoadBuildingActor = {object({
        GetOperateType = function() return 0 end, IsDragging = function() return false end,
        m_Core = {Map_Road = {ForEach = function() end}},
        m_CreateParams = {bFirst_Click = false}, GetEditRoadId = function() return -1 end})}}
function StaticFindObject(path)
    assert(path == "/Script/DSGame.Default__RoadBuildingActor")
    return {RoadBuilding = function(_, out) out.Result = 0; return objects.RoadBuildingActor[1] end}
end
function FindAllOf(class) return objects[class] or {} end
function FindFirstOf(class)
    if class == "GameEngine" then
        local viewport = {IsValid = function() return true end, World = world}
        return {IsValid = function() return true end, GameViewport = viewport}
    end
    if class == "DSGameInstanceSubsystem" then return archive end end

local bindings = {start = function() end, clock_ms = function() return 1 end, level_supported = yes,
    job_active = function(id) return id == generation end,
    take = function() local request = pending; pending = nil; return request end,
    finish = function(id, s) assert(id == generation and not response); response = json.decode(s) end}
package.loadlib = function(_, name) return bindings[name:sub(11)] or function() error("unexpected " .. name) end end
dofile(scripts .. "/main.lua")
local function run(id, how)
    generation, mode, response = id, how, nil
    unreadable = false
    slot.bValid = false
    pending = json.encode({generation = id, params = {}, method = "game.save"})
    tick()
    assert(not response, "asynchronous save should be pending")
    if mode == "saved" then
        archive.m_TipsWidget.CanvasPanel.items[1] = make.widget({Text_Info = make.label(raw), Time = 1})
    end
    for _ = 1, 3 do tick(); if response then return response end end
    error("missing response")
end

local rejected = run(1, "rejected").error
assert(rejected.code == "E_GAME_REJECTED" and rejected.message == raw and rejected.data.type == " \t ")
assert(#rejected.data.messages == 2 and rejected.data.messages[1].source == "tips_warning")
assert(rejected.data.messages[2].dialog_action == "acknowledged" and rejected.data.messages[2].message == raw)
assert(rejected.data.before.valid == false and rejected.data.after.valid == false)
assert(not w.attached and w.answer)
local saved = run(2, "saved").result
assert(saved.name == "n" and saved.slot == 1 and #saved.game_messages == 1)
assert(saved.game_messages[1].message == raw and saved.game_messages[1].source == "show_tip")
local silent = run(3, "silent").error
assert(silent.code == "E_NOT_APPLIED" and silent.message == "游戏未执行该操作，也没有给出提示")
assert(silent.data.before.slot == 1 and silent.data.after.slot == 1 and #silent.data.messages == 0)
local failed = run(4, "native_false").error
assert(failed.code == "E_GAME_REJECTED" and failed.message == raw and failed.data.native_return.value == false)
assert(run(5, "contradiction").error.code == "E_GAME_STATE")
print("asynchronous dispatcher, no-effect readback and consecutive writes passed")
