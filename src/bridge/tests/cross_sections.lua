-- Exercise the bridge readers with reflected rows and two instances of the same map.
local scripts = assert(arg[1])
local bridge = dofile(scripts .. "/road_edit.lua")
local json = dofile(scripts .. "/json.lua")
local function text(value) return {ToString = function() return value end} end
local function object(address, fields)
    fields.GetAddress = function() return address end
    fields.IsValid = function() return true end
    return fields
end

local template = {
    TemplateName = text("隐藏模板"), Standard = text("示例"), RoadClass = 17, AccessType = 0,
    TypeCode = text(""), DesignSpeed = 0, LeftWidth = 1, RightWidth = 2, TotalWidth = 3,
    WideningType = text("a"), SectionExpr = text("opaque * !"), Price = 1.25, Unit = text("元"),
    Description = text(" 原文\n"), IsBridgeSep = false, BridgeConfig = text("x"), LeftGuardrailIndex = -1,
    RightGuardrailIndex = 0, CenterGuardrailIndex = 3, BridgeElementKey = text("B"), IsHideUI = true,
}
local input = {template, template}
local resources = object(1, {GetCrossSections = function() return input end})
local registry
function FindFirstOf(name)
    if name == "ResourceManage" then return resources end
    if name == "OpenDRIVE_AccessCtrl" then return registry end
end
local rows = bridge.read_templates().templates
assert(#rows == 2)
for _, row in ipairs(rows) do
    for name, value in pairs(template) do
        if type(value) == "table" then value = value:ToString() end
        assert(row[name] == value, name)
    end
    assert(row.key == "" and row.section_expr == "opaque * !" and row.lanes == nil)
end
input = {}
assert(json.encode(bridge.read_templates()) == '{"templates":[]}')

local function array(values)
    return {ForEach = function(_, callback)
        for i, v in ipairs(values) do callback(i, {get = function() return v end}) end
    end}
end
local active, stale = object(2, {}), object(3, {})
local pawn = {GetWorld = function() return active end}
local lane = {
    LaneId = 0, LaneType = 0, LaneWidth = 0, LaneHeight = -0.03,
    GuardrailParam = {IsLaneGuardrail = false, Type = 2, Index = -1, Dir = -1, OffsetT = 0.25, SideTag = 1, LRTag = 2},
    LaneMarkParam = {MarkerType = 1, MarkerColor = 2, MarkerWidth = 0.2, MarkerOffset = -0.1,
        MarkerLength = 3, MarkerSpacing = 4, BoundarySideTag = 0, BoundaryLRTag = 1},
    GreenBeltParam = {bIsGreenBelt = true, Key = text("树"), Spacing = 5, FrontClearance = 2, BackClearance = 1, LateralOffset = -2},
}
local function actor(address, world, key, lanes)
    return object(address, {GetWorld = function() return world end, m_RightRoadID = 0,
        m_CrossSectionKey = text(key), m_CrossSectionLaneParam = array(lanes)})
end
local otherLane = setmetatable({LaneId = -2, LaneType = 23}, {__index = lane})
local road = actor(4, active, "A", {otherLane, lane})
local actors = {actor(5, stale, "stale", {}), road}
function FindAllOf(name) assert(name == "DualRoadGeom"); return actors end
local function read() return bridge.read_section(pawn, "0") end
local function expect_error(code, fn)
    local ok, err = pcall(fn)
    assert(not ok and err.code == code, tostring(err))
end
local result = read()
assert(result.road_id == "0" and result.template_key == "A" and #result.lanes == 2)
assert(result.lanes[1].id == -2 and result.lanes[1].type == 23)
local reference = result.lanes[2]
assert(reference.id == 0 and reference.type == 0 and reference.width == 0 and reference.height == -0.03)
for _, name in ipairs({"GuardrailParam", "LaneMarkParam", "GreenBeltParam"}) do
    for field, value in pairs(lane[name]) do
        if type(value) == "table" then value = value:ToString() end
        assert(reference[name][field] == value, field)
    end
end
actors[#actors + 1] = actor(6, active, "", {})
expect_error("E_GAME_STATE", read)
registry = object(7, {m_GameRoad = array({actors[3]})})
assert(read().template_key == "" and #read().lanes == 0)
actors = {actors[1]}
expect_error("E_NOT_FOUND", read)
expect_error("E_GAME_STATE", function() bridge.read_section(nil, "0") end)
expect_error("E_BAD_PARAMS", function() bridge.read_section(pawn, 0) end)
