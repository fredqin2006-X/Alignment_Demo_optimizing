-- Replay the return-to-main ramp attempt with independently mutable native state.
local lib = assert(arg[1])
local edit = dofile(lib .. "/road_edit.lua")
local capture = dofile(lib .. "/game_messages.lua")
local widgets = dofile(lib .. "/../tests/widget_fixture.lua")
local map = "/Game/Maps/Levels/MapLevel05"
local function yes() return true end
local function noop() end
local function str(s) return {ToString = function() return s end} end
local function array(values)
    function values:ForEach(f)
        for i, v in ipairs(self) do f(i, {get = function() return v end}) end
    end
    return values
end
local function obj(id, fields)
    fields.IsValid, fields.GetAddress = yes, function() return id end
    fields.GetFullName = function() return map .. "." .. id end
    return fields
end

local function trial(mode)
    local clock, clicks, releases, cancels = 0, 0, 0, 0
    local moved_at, pressed, foreground = nil, false, true
    local actors, roads, ramps = {}, array({}), {}
    local key = str("EXPWY")
    for id = 0, 2 do
        actors[#actors+1] = obj(id+10, {m_RightRoadID = id, m_LeftRoadID = -1, m_CrossSectionKey = key,
            m_CrossSectionLaneParam = array({}), m_PredecessorRoadIds = -1, m_SuccessorRoadIds = -1,
            m_strOpenDRIVE_Right = str("")})
        roads[#roads+1] = {RoadId = id, CrossSectionKey = key, Geometries = array({}),
            Elevations = {ControlPoints = array({}), Curves = array({})}}
    end
    local level = obj(4, {m_OperationTypeFirst = 8})
    local pawn = obj(5, {IsLocallyControlled = yes, BroadcastMouseRightPressed = noop,
        BroadcastMouseRightReleased = function() releases = releases + 1 end,
        Controller = {GetViewportSize = function(_, x, y) x[1], y[1] = 1000, 800 end,
            ProjectWorldLocationToScreen = function(_, _, xy) xy.X, xy.Y = 400, 300; return true end,
            SetMouseLocation = function() moved_at = clock end}})
    local builder = obj(6, {m_Core = {Map_Road = roads}, m_CreateParams = {bFirst_Click = false}, op = 1,
        GetEditRoadId = function() return -1 end, GetOperateType = function(b) return b.op end,
        OnCrossSectionKeyChanged = function(b) b.op = 2 end,
        CancelOperate = function()
            cancels = cancels + 1
            if mode == "cleanup_changed" then actors[1].m_SuccessorRoadIds = 1 end
        end})
    function pawn:BroadcastMouseLeftPressed()
        assert(foreground and not pressed and moved_at and clock - moved_at >= 240)
        pressed = true
    end
    function pawn:BroadcastMouseLeftReleased()
        assert(pressed)
        pressed, moved_at = false, nil
        clicks = clicks + 1
        builder.m_CreateParams.bFirst_Click = mode ~= "first_click"
        builder.m_CreateParams.bCreateRamp = mode ~= "create"
    end
    local template = obj(7, {GetCrossSections = function() return {{TypeCode = str("RAMP"),
        SectionExpr = str("(T3.5)"), RoadClass = 5, DesignSpeed = 70}} end})
    local ui = widgets.widget({m_TipsWidget = widgets.tips()})
    function FindFirstOf(name)
        return ({ResourceManage = template, DSGameInstanceSubsystem = ui})[name]
    end
    function FindAllOf(name)
        return ({DSGameLevelSubsystem = {level}, RoadBuildingActor = {builder},
            DualRoadGeom = actors, BaseRampObject = ramps})[name] or {}
    end
    local api = {clock = function() return clock end, level_supported = yes,
        foreground = function() return foreground end, cm = function(m) return m * 100 end}
    local messages = capture(noop, api.clock, yes, 4096)
    messages.begin(1)
    local method = mode == "create" and "road.create" or "road.diverge"
    local state = edit.begin({method = method, params = {road_id = "0", side = "Right",
        native_class = 5, ramp_lanes = 1, template_key = mode == "create" and "RAMP" or "", design_speed_kmh = 70,
        points = {{x = -30, y = 0, z = 15}, {x = -100, y = -3, z = 15}}}}, pawn, api)
    state.phase, state.backup = "editor", {name = "slot7"}
    local ok, err
    for _ = 1, 12 do
        clock = clock + 300
        messages.drain()
        ok, err = pcall(edit.advance, state, api)
        if not ok then break end
        assert(err == nil)
        if mode == "lost_focus" and state.phase == "click" then foreground = false end
        if state.phase == "preview_readback" then
            if mode == "tip" and #ui.m_TipsWidget.CanvasPanel.items == 0 then
                ui.m_TipsWidget.CanvasPanel.items[1] = widgets.widget({Text_Info = widgets.label("原文")})
            elseif mode == "connection" then
                ramps[1] = obj(9, {m_ConnetData = {MainRoadId = {RoadId = 0},
                    SubRoadID = {RoadId = 2}, outMainRoadS = 220}})
            elseif mode == "geometry" then
                roads[1].CrossSectionKey = str("changed")
            end
        end
    end
    assert(not ok and type(err) == "table", tostring(err))
    edit.complete(state, ok, err)
    messages.drain()
    local result = assert(messages.finish(1, ok, err).error)
    assert(result.data.backup == "slot7" and result.data.submitted == false and cancels == 1)
    assert(not pressed)
    if mode == "lost_focus" then
        assert(clicks == 0 and releases == 0 and result.code == "E_GAME_STATE")
        return
    end
    assert(clicks == (mode == "first_click" and 1 or 2))
    assert(releases == (mode == "first_click" and 0 or 1))
    if mode == "silent" or mode == "first_click" or mode == "tip" or mode == "create" then
        for _, proof in ipairs({result.data.before, result.data.after}) do
            assert(table.concat(proof.road_ids, ",") == "0,1,2")
            if mode ~= "create" then
                assert(proof.main_road_id == "0" and proof.ramp_connections == "" and proof.lane_sections == 0)
            end
        end
    end
    if mode == "silent" or mode == "first_click" or mode == "create" then
        assert(result.code == "E_NOT_APPLIED" and #result.data.messages == 0)
    else
        assert(result.code == "E_GAME_STATE")
        if mode == "tip" then assert(result.data.messages[1].message == "原文") end
    end
end
for _, mode in ipairs({"silent", "tip", "connection", "geometry", "cleanup_changed", "first_click", "create", "lost_focus"}) do
    trial(mode)
end
