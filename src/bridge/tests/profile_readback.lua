-- Start at the last input event of a simulated create request and verify the
-- native profile write and its independent, delayed actor readback.
local edit = dofile(arg[1] .. "/road_edit.lua")
local function array(items)
    function items:ForEach(callback)
        for i, value in ipairs(self) do callback(i, {get = function() return value end}) end
    end
    return items
end
local function nop() end
local function yes() return true end
local function key() return "template" end
local map = "/Game/Maps/Levels/MapLevel05"
local function name() return map .. ".Object" end
local curve = {S = 0}
local road = {
    RoadId = 7, CrossSectionKey = {ToString = key},
    Geometries = array({{Type = 1, BS = 0, ES = 1000, DK = 0, DK2 = 0,
        BP = {Pos = {X = 0, Y = 0}}, EP = {Pos = {X = 1000, Y = 0}}}}),
    Elevations = {ControlPoints = array({{S = 0}, {S = 1000}}), Curves = array({curve})},
}
local end_point = {Point = {Z = 0}}
local actor = {IsValid = yes, GetAddress = function() return 7 end, GetFullName = name, m_RightRoadID = 7, m_CrossSectionLaneParam = array({}), m_CrossSectionKey = road.CrossSectionKey,
    m_strOpenDRIVE_Right = {ToString = function() return '<elevation a="0" b=".5" c="0" d="0" s="0"/>' end},
    m_RoadGeomDrawPoints_Right = {RoadGeomDrawPoints_R = array({{Point = {Z = 0}}, end_point})}}
local submitted = false
local builder = {
    GetEditRoadId = function() return -1 end, m_CreateParams = {}, CreateGeo = nop, IsValid = yes, IsCanPushRoads = yes, m_Core = {Map_Road = array({road})},
    GetRoadsNeedSync = function(_, id, out) out[1] = {get = function() return {X = id, Y = 1} end} end,
    SubmitDualRoads = function() submitted = true end,
}
local pawn = {IsValid = yes, IsLocallyControlled = yes, GetFullName = name,
    BroadcastMouseLeftPressed = nop, BroadcastMouseLeftReleased = nop,
    BroadcastMouseRightPressed = nop, BroadcastMouseRightReleased = nop}
function FindAllOf(class)
    if class == "DualRoadGeom" and submitted then return {actor} end
    return {}
end
local api = {foreground = yes, cm = function(m) return 100 * m end, clock = function() return 1 end}
local state = {method = "road.create", phase = "click", index = 2, ready = 0, profile = {key = key()},
    pawn = pawn, builder = builder, before = {}, stamps = {}, map = map, backup = {name = "backup"},
    params = {elevation_mode = "LinearProfile", points = {{x = 0, y = 0, z = 0}, {x = 10, y = 0, z = 5}}}}
assert(edit.advance(state, api) == nil)
assert(submitted and state.phase == "grade_readback")
assert(road.Elevations.ControlPoints[2].Z == 500 and curve.B == 0.5)
assert(edit.advance(state, api) == nil, "stale actor draw points must not acknowledge a write")
end_point.Point.Z = 500
local receipt = assert(edit.advance(state, api))
assert(receipt.road_id == "7" and receipt.backup == "backup")
