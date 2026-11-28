-- Replay the return-to-main ramp attempt with independently mutable native state.
local lib = assert(arg[1])
local edit = dofile(lib .. "/road_edit.lua")
local capture = dofile(lib .. "/game_messages.lua")
local widgets = dofile(lib .. "/../tests/widget_fixture.lua")
local map = "/Game/Maps/Levels/MapLevel05"
local function yes() return true end
local function noop() end
local world = {IsValid = yes, GetAddress = function() return 100 end}
local function str(s) return {ToString = function() return s end} end
local function array(values)
    function values:ForEach(f)
        for i, v in ipairs(self) do f(i, {get = function() return v end}) end
    end
    return values
end
local function obj(id, fields)
    fields.IsValid, fields.GetAddress = yes, function() return id end
    fields.GetWorld = function() return world end
    fields.GetFullName = function() return map .. "." .. id end
    return fields
end

local function trial(mode)
    local creating = mode == "create" or mode == "create_refused"
    local refusal = ({
        create_refused = "  道路“出口”无法连接。\n请重新选择位置！  ",
        diverge_refused = " \t无法创建分流匝道！\r\n  道路“出口”连接失败。  ",
    })[mode]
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
    local level = obj(4, {m_OperationTypeFirst = 8, GetSelectedActor = function() return nil end, GetOuter = function() return world end,
        IsCanSave = yes, GetGameLevel = function() return 5 end})
    local pawn = obj(5, {IsLocallyControlled = yes, BroadcastMouseRightPressed = noop,
        BroadcastMouseRightReleased = function() releases = releases + 1 end,
        Controller = {GetViewportSize = function(_, x, y) x[1], y[1] = 1000, 800 end,
            ProjectWorldLocationToScreen = function(_, _, xy) xy.X, xy.Y = 400, 300; return true end,
            SetMouseLocation = function() moved_at = clock end}})
    local stale = mode:match("^stale_") ~= nil
    local selected, pending_id, saves, activations = -1, nil, 0, 0
    local builder = obj(6, {m_Core = {Map_Road = roads, RampManager = {Map_Ramps = array({})}}, m_CreateParams = {bFirst_Click = stale}, op = 1,
        GetEditRoadId = function() return selected end, GetOperateType = function(b) return b.op end,
        IsDragging = function() return false end,
        GetRoadsNeedSync = function(_, id, out) if id == pending_id then out[1] = {X = id, Y = 1} end end,
        OnCrossSectionKeyChanged = function(b)
            activations, b.op = activations + 1, 2
            b.m_CreateParams.bFirst_Click = mode == "stale_on_activation"
        end,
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
        builder.m_CreateParams.bCreateRamp = not creating
    end
    local template = obj(7, {GetCrossSections = function() return {{TypeCode = str("RAMP"),
        SectionExpr = str("(T3.5)"), RoadClass = 5, DesignSpeed = 70}} end})
    local ui = widgets.widget({m_TipsWidget = widgets.tips()})
    local slot = obj(8, {bValid = false, FilePath = str("path"), ArchiveName = str("slot7")})
    ui.GetGameArchive = function() return slot end
    ui.SaveGameArchive = function() saves, slot.bValid = saves + 1, true; return true end
    function FindFirstOf(name)
        return ({ResourceManage = template, DSGameInstanceSubsystem = ui})[name]
    end
    function StaticFindObject(path)
        assert(path == "/Script/DSGame.Default__RoadBuildingActor")
        return {RoadBuilding = function(_, out) out.Result = 0; return builder end}
    end
    function FindAllOf(name)
        return ({DSGameLevelSubsystem = {level}, RoadBuildingActor = {builder},
            DualRoadGeom = actors, BaseRampObject = ramps})[name] or {}
    end
    local api = {clock = function() return clock end, level_supported = yes, current_pawn = function() return pawn end,
        foreground = function() return foreground end, cm = function(m) return m * 100 end}
    local hooks = {}
    local messages = capture(function(path, pre, post) hooks[path] = post or pre end, api.clock, yes, 4096)
    local method = creating and "road.create" or mode == "merge_silent" and "road.merge" or "road.diverge"
    messages.begin(1, method, not creating and "0" or nil)
    local state = edit.begin({method = method, params = {backup = refusal and "none" or "slot", road_id = "0", side = "Right",
        native_class = 5, ramp_lanes = 1, template_key = creating and "RAMP" or "", design_speed_kmh = 70,
        points = {{x = -30, y = 0, z = 15}, {x = -100, y = -3, z = 15}}}}, pawn, api)
    local ok, err
    for _ = 1, 12 do
        if mode == "stale_pre_backup" and state.phase == "save_ready" then selected = 0 end
        if mode == "stale_post_backup" and state.phase == "editor" then pending_id = 2 end
        clock = clock + 300
        messages.drain()
        ok, err = pcall(edit.advance, state, api)
        if not ok then break end
        assert(err == nil)
        if mode == "lost_focus" and state.phase == "click" then foreground = false end
        if state.phase == "preview_readback" then
            if mode == "tip" and #ui.m_TipsWidget.CanvasPanel.items == 0 then
                ui.m_TipsWidget.CanvasPanel.items[1] = widgets.widget({Text_Info = widgets.label("原文")})
            elseif refusal and #ui.m_TipsWidget.CanvasPanel.items == 0 then
                local warning = hooks["/Script/DSGame.DSTools:Warning"]
                warning(nil, refusal, "类型")
                ui.m_TipsWidget.CanvasPanel.items[1] = widgets.widget({Text_Info = widgets.label(refusal)})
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
    if mode == "stale_pre_backup" or mode == "stale_post_backup" or mode == "stale_on_activation" then
        local d = result.data
        assert(result.code == "E_GAME_STATE" and d.first_click and d.dragging == false and d.modal_visible == false)
        assert(clicks == 0 and releases == 0 and cancels == 0)
        if mode == "stale_pre_backup" then
            assert(d.phase == "pre_backup" and d.edit_road_id == 0 and not d.active_first_click)
            assert(saves == 0 and activations == 0 and d.backup == nil)
        elseif mode == "stale_post_backup" then
            assert(d.phase == "post_backup" and d.pending_sync_road_id == 2 and d.operation_mode == 1)
            assert(saves == 1 and activations == 0 and d.backup == "slot7" and d.submitted == false)
        else
            assert(d.phase == "before_input" and d.active_first_click and d.operation_mode == 2)
            assert(saves == 1 and activations == 1 and d.backup == "slot7" and d.submitted == false)
        end
        return
    end
    assert(saves == (refusal and 0 or 1) and activations == 1)
    assert(result.data.backup == (not refusal and "slot7" or nil) and result.data.submitted == false and cancels == 1)
    assert(not pressed)
    if mode == "lost_focus" then
        assert(clicks == 0 and releases == 0 and result.code == "E_GAME_STATE")
        return
    end
    assert(clicks == (mode == "first_click" and 1 or 2))
    assert(releases == (mode == "first_click" and 0 or 1))
    if mode == "silent" or mode == "first_click" or mode == "tip" or creating or refusal then
        for _, proof in ipairs({result.data.before, result.data.after}) do
            assert(table.concat(proof.road_ids, ",") == "0,1,2")
            if not creating then
                assert(proof.main_road_id == "0" and proof.ramp_connections == "" and proof.lane_sections == 0)
            end
        end
    end
    if refusal then
        assert(result.code == "E_GAME_REJECTED" and result.message == refusal and result.data.type == "类型")
        assert(#result.data.messages == 2 and result.data.messages[1].message == refusal
            and result.data.messages[2].message == refusal and result.data.source == "show_tip")
        assert(#actors == 3 and #roads == 3 and #ramps == 0 and not slot.bValid)
    elseif mode == "silent" or mode == "merge_silent" or mode == "first_click" or mode == "create" or mode == "stale_idle" then
        assert(result.code == "E_NOT_APPLIED" and #result.data.messages == 0)
    else
        assert(result.code == "E_GAME_STATE")
        if mode == "tip" then assert(result.data.messages[1].message == "原文") end
    end
end
for _, mode in ipairs({"silent", "merge_silent", "tip", "connection", "geometry", "cleanup_changed", "first_click", "create", "lost_focus",
    "stale_idle", "stale_pre_backup", "stale_post_backup", "stale_on_activation", "create_refused", "diverge_refused"}) do
    trial(mode)
end
