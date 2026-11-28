-- Drive the production save/apply/readback state machine and WP4 widget capture.
local lib = assert(arg[1])
local ui = dofile(lib .. "/../tests/widget_fixture.lua")
local function str(s) return {ToString = function() return s end} end
local function array(rows)
    rows = rows or {}
    function rows:ForEach(fn)
        for i, v in ipairs(self) do if fn(i, {get = function() return v end}) then break end end
    end
    return rows
end
local function trial(case)
    local edit = dofile(lib .. "/road_edit.lua")
    local clock, calls, saves, pushes, confirmations = 0, 0, 0, 0, 0
    local world, map = ui.widget(), "/Game/Maps/Levels/MapLevel05"
    local function obj(fields)
        fields.GetWorld = function() return world end
        fields.GetFullName = function() return map .. ".fixture" end
        return ui.widget(fields)
    end
    local pawn = obj({IsLocallyControlled = function() return true end})
    local level = obj({GetSelectedActor = function() return nil end, GetOuter = function() return world end, IsCanSave = function() return true end,
        GetGameLevel = function() return 5 end})
    local slot = obj({bValid = false, FilePath = str("file"), ArchiveName = str("backup")})
    local archive = obj({m_TipsWidget = ui.tips(), GetGameArchive = function() return slot end,
        SaveGameArchive = function() saves = saves + 1; slot.bValid = true; return true end})
    local function road(id)
        local geometry = {Type = 1, BS = 0, ES = 200, BP = {Pos = {X = 0, Y = 0}}, EP = {Pos = {X = 200, Y = 0}}, DK = 0, DK2 = 0}
        return {RoadId = id, CrossSectionKey = str("A"), Geometries = array({geometry}),
            PrimaryData = {RampOut_RoadId = -1, RampIn_RoadId = -1},
            AlignmentIntent = {ExitDock = {bEnabled = false}, EntryDock = {bEnabled = false}},
            KnotSpans = array(), SelfOverlaps = array(), Elevations = {ControlPoints = array(), Curves = array()}}
    end
    local function actor(id)
        return obj({m_RightRoadID = id, m_LeftRoadID = -1, m_PredecessorRoadIds = -1, m_SuccessorRoadIds = -1,
            m_CrossSectionKey = str("A"), m_eRoadCustomType = 0, m_strOpenDRIVE_Right = str(""), m_strOpenDRIVE_Left = str(""),
            m_CrossSectionLaneParam = array({{LaneId = -1, LaneType = 1, LaneWidth = 3, LaneHeight = 0,
                GuardrailParam = {}, LaneMarkParam = {}, GreenBeltParam = {Key = str("")}}})})
    end
    local target, other = road(0), road(1)
    local a, outside = actor(0), actor(1)
    local core = {EditRoadId = -1, EditGeoIndex = -1, Map_Road = array({target, other})}
    for manager, fields in pairs({
        OverlapManager = {"Map_Overlaps", "Map_Passing"}, JunctionManager = {"Map_Junctions", "Map_RoadPassing",
            "Map_Junction_WaitUpdate", "WaitRemoveJunctions"}, RampManager = {"Map_Ramps", "WaitUpdate"},
        SeparateManager = {"Map_Separates", "WaitUpdate"}, ConnectRoadManager = {"Map_ConnectRoads"},
        ForbidAreaManager = {"Map_Passing", "Map_ForbidArea"},
    }) do
        core[manager] = {}
        for _, field in ipairs(fields) do core[manager][field] = array() end
    end
    if case == "connected" or case == "refused" then target.PrimaryData.RampOut_RoadId = 1 end
    if case == "selected" then core.EditRoadId, core.EditGeoIndex = 0, 0 end
    local solo = case:sub(1, 5) == "solo_"
    if solo then
        core.Map_Road = array({target})
        target.PrimaryData.RampOut_RoadId, target.PrimaryData.RampIn_RoadId = 0, 0
        target.SelfOverlaps = array({{SourceRoadId = 0, Overlapping_RoadId = 0}})
        a.m_PredecessorRoadIds, a.m_SuccessorRoadIds = 0, 0
        local function bucket(value)
            return {ForEach = function(_, visit) visit(0, {get = function() return value end}) end}
        end
        core.JunctionManager.Map_RoadPassing = bucket({PassingJunctionIds = array()})
        local self = {PredecessorDualId = 0, SuccessorDualId = 0, ConnectRoadId = -1}
        core.ConnectRoadManager.Map_ConnectRoads = bucket({HeadConnect = self, TailConnect = self})
        if case == "solo_foreign_manager" then self.ConnectRoadId = 15 end
        if case == "solo_pending" then core.RampManager.WaitUpdate = array({{}}) end
        if case == "solo_reciprocal" then a.m_PredecessorRoadIds, a.m_SuccessorRoadIds = 91, 91 end
        if case == "solo_left" then a.m_LeftRoadID, a.m_SuccessorRoadIds = 91, 91 end
        if case == "solo_foreign" then a.m_SuccessorRoadIds = 15 end
        if case == "solo_baked" then
            a.m_SuccessorRoadIds = 91
            a.m_strOpenDRIVE_Left = str('<OpenDRIVE><road name="side" id="91"></road></OpenDRIVE>')
        end
    end
    local native_history = case == "solo_history"
    if native_history then
        core.NextRoadId, core.RecycledIds = 1, array()
        core.JunctionManager.JunctionIdCount, core.OverlapManager.IdCount = 0, 0
        core.JunctionManager.Map_RoadPassing, core.ConnectRoadManager.Map_ConnectRoads = array(), array()
        a.m_RoadGeomDrawPoints_Right = {RoadGeomDrawPoints_R = array({{Point = {X = 0, Y = 0, Z = 0}}})}
    end
    local pending, box
    local hooks = {}
    local b = obj({m_Core = core, m_CreateParams = {bFirst_Click = true}, GetOperateType = function() return 1 end,
        GetEditRoadId = function() return core.EditRoadId end, GetEditGeoIndex = function() return core.EditGeoIndex end,
        IsDragging = function() return false end, HasRoad = function(_, id) return id == 0 or (not solo and id == 1) end,
        GetCrossSectionKey = function(_, id) return (id == 0 and target or other).CrossSectionKey end,
        GetRoadsNeedSync = function(_, id, out)
            if pending and id == 0 then out[1] = {get = function() return {X = case == "outside_sync" and 1 or 0, Y = 1} end} end
        end,
        IsCanPushRoads = function() return true end,
        SubmitDualRoads = function(builder, flags)
            assert(#flags == 1 and flags[1].X == 0 and core.EditRoadId == 0)
            pushes, pending = pushes + 1, false
            a.m_CrossSectionKey = target.CrossSectionKey
            if native_history then builder.m_SnapshotCursor, builder.m_Snapshots[2] = 1, core end
        end,
        OnCrossSectionKeyChanged = function(_, key)
            assert(slot.bValid and core.EditRoadId == 0 and core.EditGeoIndex == 0 and key == "B")
            calls = calls + 1
            if case == "silent" then return end
            if case == "refused" then
                local msg = "匝道不能单向切换双向"
                archive.m_TipsWidget.CanvasPanel.items = {ui.widget({Text_Info = ui.label(msg)})}
                local h = hooks["/Script/DSGame.DSTools:ShowTip"]
                if h then h(nil, msg, 1) end
                return
            end
            box = ui.box("切换横断面", "是否切换横断面", true)
            box.attached, archive.m_MessageBoxWidget = true, box
            if case == "retarget" then core.EditRoadId = 1 end
            if case == "unknown_prompt" then box.Text_Message = ui.label("another operation") end
            if case == "one_button" then box.SizeBox_Cancel.visible = false end
            box.OnUserConfirmed = function(_, yes)
                if yes then
                    assert(case ~= "retarget" and case ~= "connected" and core.EditRoadId == 0)
                    confirmations = confirmations + 1
                    target.CrossSectionKey = str(key)
                    pending = true
                end
            end
        end})
    if native_history then
        b.m_SnapshotCursor = 0
        b.m_Snapshots = array({setmetatable({Map_Road = array({road(0)})}, {__index = core})})
        b.IsCanUndo = function() return b.m_SnapshotCursor == 1 end
        b.Undo = function()
            assert(b.m_SnapshotCursor == 1)
            b.m_SnapshotCursor = 0
            target.CrossSectionKey, a.m_CrossSectionKey = str("A"), str("A")
        end
    end
    function StaticFindObject(path)
        assert(path == "/Script/DSGame.Default__RoadBuildingActor")
        return {RoadBuilding = function(_, out) out.Result = 0; return b end}
    end
    function FindAllOf(name)
        return ({RoadBuildingActor = {b}, DSGameLevelSubsystem = {level}, DualRoadGeom = solo and {a} or {a, outside},
            DSMessageWidget = box and {box} or {}})[name] or {}
    end
    local resources = obj({GetCrossSections = function() return {{TypeCode = str("B")}} end})
    function FindFirstOf(name) return ({DSGameInstanceSubsystem = archive, ResourceManage = resources})[name] end
    local function now() return clock end
    local messages = dofile(lib .. "/game_messages.lua")(function(path, pre, post) hooks[path] = post or pre end,
        now, function() return true end, 4096)
    local api = {clock = now, current_pawn = function() return pawn end, level_supported = function() return true end,
        scoped_operation = messages.scoped_operation, capture_road = function(rec)
            return {road_id = tostring(rec.m_RightRoadID), template_key = rec.m_CrossSectionKey:ToString()}
        end}
    local job = {method = "cross_section.apply", params = {backup = "slot", road_id = "0", template_key = "B", dry_run = case == "dry"}}
    messages.begin(1, job.method, "0")
    local state = edit.begin(job, pawn, api)
    if case == "dry" then assert(state.ready and calls == 0 and saves == 0 and core.EditRoadId == -1); return end
    local ok, receipt
    for _ = 1, 40 do
        clock = clock + 200
        ok, receipt = pcall(edit.advance, state, api)
        if not ok or receipt then break end
        if case == "backup_busy" and state.phase == "editor" then pending = true end
    end
    edit.complete(state, ok, receipt)
    local reply = messages.finish(1, ok, receipt)
    assert(saves == 1 and outside.m_CrossSectionKey:ToString() == "A" and other.CrossSectionKey:ToString() == "A")
    if case == "retarget" then assert(core.EditRoadId == 1)
    elseif case == "selected" then assert(core.EditRoadId == 0 and core.EditGeoIndex == 0)
    else assert(core.EditRoadId == -1 and core.EditGeoIndex == -1) end
    if case == "ok" or case == "selected" or case == "solo_self" or case == "solo_reciprocal" or case == "solo_left"
        or case == "solo_baked" or native_history then
        local r = assert(reply.result)
        assert(calls == 1 and confirmations == 1 and pushes == 1 and r.backup == "backup" and r.previous_key == "A")
        assert(r.road.road_id == "0" and r.road.template_key == "B" and r.cross_section.template_key == "B")
        assert(r.game_messages[1].dialog_action == "confirmed")
        level.IsCanSave = function() error("undo checked backup before its edit boundary") end
        api.remove_element = function() error("undo reached the engine deletion path") end
        for _, dry_run in ipairs({true, false}) do
            local started, failure = pcall(edit.begin,
                {method = "edit.undo", params = {dry_run = dry_run, backup = "slot"}}, pawn, api)
            assert(not started and failure.code == "E_GAME_STATE" and failure.message:find("检查点", 1, true))
            assert(saves == 1 and pushes == 1 and core.Map_Road[1] == target)
            assert(target.CrossSectionKey:ToString() == "B" and a.m_CrossSectionKey:ToString() == "B")
            if native_history then assert(b.m_SnapshotCursor == 1) end
        end
    else
        local e = assert(reply.error)
        assert(e.data.backup == "backup" and pushes == 0)
        if case == "solo_foreign_manager" or case == "solo_pending" or case == "solo_foreign" then
            assert(confirmations == 0 and e.code == "E_GAME_STATE" and e.data.scope.core_ids[1] == 0)
            local scope = e.data.scope
            if case == "solo_pending" then assert(scope.field == "RampManager.WaitUpdate" and scope.manager_entries == 1)
            elseif case == "solo_foreign_manager" then assert(scope.field:match("ConnectRoadId$") and scope.reference_id == 15)
            else assert(scope.field == "m_SuccessorRoadIds" and scope.reference_id == 15) end
        elseif case == "silent" then assert(e.code == "E_NOT_APPLIED" and e.data.after.template_key == "A")
        elseif case == "backup_busy" then assert(e.code == "E_GAME_STATE" and calls == 0)
        elseif case == "connected" or case == "retarget" or case == "unknown_prompt" or case == "one_button" then
            assert(calls == 1 and confirmations == 0 and e.data.messages[1].dialog_action == "cancelled")
        elseif case == "refused" then
            assert(e.code == "E_GAME_REJECTED" and e.message == "匝道不能单向切换双向")
            assert(e.data.before.template_key == e.data.after.template_key and e.data.messages[1].message == "匝道不能单向切换双向")
        else assert(case == "outside_sync" and e.code == "E_GAME_STATE") end
    end
end

for _, name in ipairs({"dry", "ok", "selected", "connected", "refused", "silent", "retarget", "outside_sync", "backup_busy", "unknown_prompt", "one_button", "solo_self", "solo_reciprocal", "solo_left", "solo_baked",
    "solo_foreign", "solo_foreign_manager", "solo_pending", "solo_history"}) do trial(name) end
print("whole-road selection, backup, scoped confirmation, native rejection, targeted sync and readback passed")
