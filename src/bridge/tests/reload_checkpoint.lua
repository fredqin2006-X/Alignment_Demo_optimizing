local edit = dofile(arg[1] .. "/road_edit.lua")
local map = "/Game/Maps/Levels/MapLevel05"
local function obj(address, t)
    t = t or {}
    t.IsValid = function() return true end
    t.GetAddress = function() return address end
    return t
end
local function str(s) return {ToString = function() return s end} end
local function entries(t)
    function t:ForEach(f)
        for i, v in ipairs(self) do if f(i, {get = function() return v end}) then break end end
    end
    return t
end
local world = obj(100)
local function get_world() return world end
local pawn = obj(3, {GetWorld = get_world, GetFullName = function() return map .. ".Pawn" end})
local level = obj(2, {GetOuter = get_world, GetSelectedActor = function() end, GetGameLevel = function() return 5 end,
    IsCanSave = function() return true end, m_OperationTypeFirst = 8,
    SetOperationTypeFirst = function(self, mode) assert(mode == 8); self.m_OperationTypeFirst = mode end})
local key, pos = str("test"), {X = 12, Y = 44}
local geom = {ES = 120, BP = {Pos = pos}, EP = {Pos = pos}}
local road = {RoadId = 1, CrossSectionKey = key, Geometries = entries({geom})}
local points = entries({{S = 0, T = 0, Point = pos}, {S = 1.2, T = 0, Point = pos}})
local actor = obj(41, {GetWorld = get_world, m_RightRoadID = 1, m_CrossSectionKey = key,
    m_RoadGeomDrawPoints_Right = {RoadGeomDrawPoints_L = points, RoadGeomDrawPoints_R = points}})
local busy, mode = false, 1
local function editor(address)
    return obj(address, {GetWorld = get_world, GetEditRoadId = function() return -1 end, GetEditGeoIndex = function() return -1 end,
        GetOperateType = function() return mode end, SetOperateType = function(_, v) assert(v == 1); mode = v end,
        IsDragging = function() return busy end, GetRoadsNeedSync = function() end,
        m_CreateParams = {SelectedCrossSectionKey = key, UsedCrossSectionKey = key},
        m_Core = {Map_Road = entries({road}), EditRoadId = -1, EditGeoIndex = -1}})
end
local builder = editor(10)
local slot = obj(4, {bValid = false, bAutoSave = false, GameLevel = 5, SlotIndex = 0, GameTime = 321,
    FilePath = str("native/test"), ArchiveName = str("save"), SaveTime = {Ticks = 639300000000000031}})
local archive = obj(6)
local saves, loads = 0, 0
function archive:GetGameArchive(auto, lvl, i)
    assert(auto == false and lvl == 5)
    return i == 0 and slot or obj(7, {bValid = false})
end
function archive:SaveGameArchive(auto, sandbox, i)
    assert(auto == false and sandbox and i == 0 and not slot.bValid)
    saves = saves + 1
    slot.bValid = true
    return true
end
function archive:LoadGameArchive(item)
    assert(item == slot)
    loads = loads + 1
    return true
end
function FindFirstOf(name) assert(name == "DSGameInstanceSubsystem"); return archive end
function FindAllOf(name)
    return ({RoadBuildingActor = {builder}, DSGameLevelSubsystem = {level}, DualRoadGeom = {actor}})[name]
end
function StaticFindObject() return {RoadBuilding = function(_, out) out.Result = 0; return builder end} end
local now = 0
local api = {level_supported = function(s) return s == map end, current_pawn = function() return pawn end,
    clock = function() return now end}
local function begin(method, params) return edit.begin({method = method, params = params}, pawn, api) end
local save = begin("game.save", {capture_checkpoint = true})
assert(not edit.advance(save, api))
local saved = edit.advance(save, api)
edit.complete(save, true, saved)
local cp = assert(saved._checkpoint)
assert(cp.slot == 0 and cp.identity.ticks == "639300000000000031" and #cp.roads == 1 and cp.context == "100/10")
local function reload() return begin("game.reload_checkpoint", {checkpoint = cp, save_operation_id = "save", reload_id = "reload"}) end
local changed = reload()
slot.SaveTime.Ticks = slot.SaveTime.Ticks + 1
local ok, err = pcall(edit.advance, changed, api)
assert(not ok and err.code == "E_GAME_STATE" and loads == 0)
edit.complete(changed, false, err)
assert(err.data.load_attempted == false)
slot.SaveTime.Ticks = slot.SaveTime.Ticks - 1
local state = reload()
busy = true
assert(not pcall(edit.advance, state, api) and loads == 0)
busy = false
assert(not edit.advance(state, api) and loads == 1)
level.m_LoadedGame = {IsValid = function() error("transient loaded object must never be read") end}
now = now + 500
assert(not edit.advance(state, api)) -- old editor in same world
assert(not pcall(begin, "game.save", {dry_run = true})) -- delayed load still owns editor
builder = editor(11)
geom.ES = 121
now = now + 500
assert(not edit.advance(state, api))
local timeout = {code = "E_TIMEOUT"}
edit.complete(state, false, timeout)
assert(timeout.data.load_attempted and timeout.data.last_check)
assert(edit.operation_readback(pawn, false, "reload").reload_status == "unknown")
geom.ES = 120
assert(edit.operation_readback(pawn, false, "reload").reload_status == "verified" and loads == 1)
level.m_OperationTypeFirst, mode = 0, 0
assert(not edit.advance(state, api) and level.m_OperationTypeFirst == 0) -- wait for a scheduled readback
now = now + 500
assert(not edit.advance(state, api) and level.m_OperationTypeFirst == 8)
now = now + 500
assert(not edit.advance(state, api) and mode == 1)
now = now + 500
local done = edit.advance(state, api)
edit.complete(state, true, done)
assert(done.reloaded and done.slot == saved.slot and done.name == saved.name and done.road_ids[1] == "1")
assert(done.editor ~= done.previous_editor and done.world == done.previous_world and saves == 1 and loads == 1)
