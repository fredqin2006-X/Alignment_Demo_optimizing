local M = {}
local last_edit

local function fail(code, message, data)
    error({code = code, message = message, data = data}, 0)
end

local function not_applied(before, after)
    fail("E_NOT_APPLIED", "游戏未执行该操作，也没有给出提示", {before = before, after = after})
end

local function live(object)
    return object and object:IsValid()
end

local function in_world(class, map, world)
    local match
    for _, object in ipairs(FindAllOf(class) or {}) do
        if live(object) and object:GetFullName():find(map .. ".", 1, true) then
            if not world then return object end
            local owner
            if class == "DSGameLevelSubsystem" then owner = object:GetOuter() else owner = object:GetWorld() end
            if live(owner) and owner:GetAddress() == world:GetAddress() then
                if match then fail("E_GAME_STATE", "当前世界的原生编辑对象有歧义") end
                match = object
            end
        end
    end
    return match
end

local function parse_lanes(section)
    local lanes = {}
    for token in section:gmatch("%S+") do
        local kind, width = token:match("^([A-Za-z]+)(%d+%.?%d*)")
        local count = tonumber(token:match("%*(%d+)")) or 1
        local lane_type = ({T = "Driving", H = "HardShoulder", E = "SoftShoulder",
            ES = "Curb", ESi = "Curb", M = "Median"})[kind]
        if lane_type and tonumber(width) > 0 and count <= 32 then
            for _ = 1, count do
                lanes[#lanes + 1] = {id = tostring(#lanes + 1), type = lane_type, width_m = tonumber(width)}
            end
        end
    end
    return lanes
end

local function native_templates()
    local resources = FindFirstOf("ResourceManage")
    if not live(resources) then fail("E_GAME_STATE", "原生道路模板尚未加载") end
    return resources:GetCrossSections()
end

-- Existing construction operations use a lane preview to select a ramp.
local function templates()
    local result = {}
    for _, entry in ipairs(native_templates()) do
        local row = type(entry) == "userdata" and entry:get() or entry
        local expr = row.SectionExpr:ToString()
        local key = row.TypeCode:ToString()
        local section = expr:match("^%((.-)%)") or ""
        local lanes = parse_lanes(section)
        if expr:match("C%s*<%d+>%s*$") then
            local count = #lanes
            for i = count, 1, -1 do
                local lane = lanes[i]
                lanes[#lanes + 1] = {id = tostring(#lanes + 1), type = lane.type, width_m = lane.width_m}
            end
        end
        if key ~= "" then
            result[#result + 1] = {key = key, lanes = lanes, total_width_m = row.TotalWidth,
                native_class = row.RoadClass, design_speed_kmh = row.DesignSpeed, section_expr = expr}
        end
    end
    return result
end

local function template(key, class, speed)
    for _, item in ipairs(templates()) do
        if item.key == key and item.native_class == class and item.design_speed_kmh == speed then return item end
        if key == "" and class == 5 and item.native_class == 5 and item.design_speed_kmh == speed then
            local count = 0
            for _, lane in ipairs(item.lanes) do if lane.type == "Driving" then count = count + 1 end end
            if count == 1 then return item end
        end
    end
    fail("E_NOT_FOUND", "未找到请求的原生模板、等级和速度组合")
end

local function matches_scope(actor, map, world)
    if world then
        local owner = actor:GetWorld()
        return live(owner) and owner:GetAddress() == world:GetAddress()
    end
    return actor:GetFullName():find(map .. ".", 1, true)
end

function M.road_actors(map, world)
    local candidates, seen, duplicates = {}, {}, {}
    if not map and not world then return candidates end
    for _, actor in ipairs(FindAllOf("DualRoadGeom") or {}) do
        if live(actor) and actor.m_RightRoadID >= 0 and matches_scope(actor, map, world) then
            local id = actor.m_RightRoadID
            if seen[id] then duplicates[id] = true end
            seen[id] = true
            candidates[#candidates + 1] = actor
        end
    end
    if not next(duplicates) then return candidates end
    -- A same-map reload can leave a valid old actor alongside the registered one.
    local registered = {}
    local subsystem = FindFirstOf("OpenDRIVE_AccessCtrl")
    if live(subsystem) then
        subsystem.m_GameRoad:ForEach(function(_, entry)
            local actor = entry:get()
            if live(actor) then registered[actor:GetAddress()] = true end
        end)
    end
    local resolved, result = {}, {}
    for _, actor in ipairs(candidates) do
        if registered[actor:GetAddress()] then resolved[actor.m_RightRoadID] = true end
    end
    for _, actor in ipairs(candidates) do
        if not resolved[actor.m_RightRoadID] or registered[actor:GetAddress()] then
            result[#result + 1] = actor
        end
    end
    return result
end

local function actor_index(map)
    local roads = {}
    for _, actor in ipairs(M.road_actors(map)) do
        local id = actor.m_RightRoadID
        if roads[id] then
            fail("E_GAME_STATE", "原生道路编号重复")
        end
        roads[id] = actor
    end
    return roads
end

function M.connections(map)
    local result = {}
    for _, object in ipairs(FindAllOf("BaseRampObject") or {}) do
        if live(object) and object:GetFullName():find(map .. ".", 1, true) then
            local c = object.m_ConnetData
            if c.MainRoadId.RoadId >= 0 and c.SubRoadID.RoadId >= 0 then
                local id = tostring(c.MainRoadId.RoadId)
                result[id] = result[id] or {}
                local list = result[id]
                list[#list + 1] = {ramp_road_id = tostring(c.SubRoadID.RoadId), native_station_m = c.outMainRoadS}
            end
        end
    end
    return result
end

local function core_road(builder, id)
    local result
    builder.m_Core.Map_Road:ForEach(function(_, value)
        local road = value:get()
        if road.RoadId == id then result = road end
    end)
    return result
end

local function single_straight(road)
    if not road or #road.Geometries ~= 1 then return end
    local geometry
    road.Geometries:ForEach(function(_, entry) geometry = entry:get() end)
    if geometry and geometry.Type == 1 then return geometry end
end

local function independent(builder, map, actor, id, permitted_main)
    if not live(actor) then fail("E_NOT_FOUND", "道路不存在") end
    if actor.m_PredecessorRoadIds >= 0 or actor.m_SuccessorRoadIds >= 0 then
        fail("E_GAME_STATE", "该道路已有前后道路连接")
    end
    for main, ramps in pairs(M.connections(map)) do
        for _, ramp in ipairs(ramps) do
            if main == tostring(id) or
                (ramp.ramp_road_id == tostring(id) and main ~= tostring(permitted_main)) then
                fail("E_GAME_STATE", "该道路已有匝道连接")
            end
        end
    end
    local junction = false
    builder.m_Core.JunctionManager.Map_RoadPassing:ForEach(function(k, value)
        local road_id = type(k) == "userdata" and k:get() or k
        if road_id == id and #value:get().PassingJunctionIds > 0 then junction = true end
    end)
    if junction then fail("E_GAME_STATE", "该道路接入现有交叉口") end
    local separated = false
    builder.m_Core.SeparateManager.Map_Separates:ForEach(function(k, value)
        local road_id = type(k) == "userdata" and k:get() or k
        local split = value:get()
        if road_id == id or split.MainRoadId_Head == id or split.MainRoadId_Tail == id then
            separated = true
        end
    end)
    if separated then fail("E_GAME_STATE", "该道路已有分幅连接") end
end

local function road_stamp(builder, actor, id, geometry_only)
    local road = core_road(builder, id)
    if not road or not live(actor) then return nil end
    local data = {road.CrossSectionKey:ToString()}
    if not geometry_only then data[#data+1] = actor:GetFullName() end
    road.Geometries:ForEach(function(_, entry)
        local g = entry:get()
        data[#data+1] = string.format("%d,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f",
            g.Type, g.BS, g.ES, g.BP.Pos.X, g.BP.Pos.Y, g.EP.Pos.X, g.EP.Pos.Y, g.DK, g.DK2)
    end)
    road.Elevations.ControlPoints:ForEach(function(_, entry)
        local e = entry:get()
        data[#data+1] = string.format("%.6f,%.6f", e.S, e.Z)
    end)
    return table.concat(data, "|")
end

local function lane_section_count(actor)
    local _, count = actor.m_strOpenDRIVE_Right:ToString():gsub("<laneSection[%s>]", "")
    return count
end

local function dialog_in_view()
    local found
    for _, widget in ipairs(FindAllOf("DSMessageWidget") or {}) do
        if live(widget) and widget:IsInViewport() then
            if found then fail("E_GAME_STATE", "关卡出现多个确认对话框") end
            found = widget
        end
    end
    return found
end

local function delete_target(builder, map, actor, id, permitted_main)
    independent(builder, map, actor, id, permitted_main)
    local road = core_road(builder, id)
    if not road or not road.PrimaryData.bAllowRemoveRoad or #road.Geometries < 1 then
        fail("E_GAME_STATE", "该道路不允许原生删除")
    end
    if dialog_in_view() then fail("E_GAME_STATE", "请先关闭当前游戏对话框") end
    return road
end

local function available_save(level, min_slots)
    local archive = FindFirstOf("DSGameInstanceSubsystem")
    if not live(archive) or not level:IsCanSave() then fail("E_GAME_STATE", "当前关卡不能原生保存") end
    local level_id = level:GetGameLevel()
    local empty = {}
    for i = 0, 6 do
        local item = archive:GetGameArchive(false, level_id, i)
        if live(item) and not item.bValid then empty[#empty+1] = i end
    end
    if #empty < (min_slots or 1) then fail("E_GAME_STATE", "原生写入所需的空存档槽不足") end
    return {archive = archive, level_id = level_id, slot = empty[1]}
end

local function begin_save(level, min_slots)
    local receipt = available_save(level, min_slots)
    if not receipt.archive:SaveGameArchive(false, true, receipt.slot, nil) then
        local item = receipt.archive:GetGameArchive(false, receipt.level_id, receipt.slot)
        if live(item) and item.bValid == false then
            not_applied({slot = receipt.slot + 1, valid = false}, {slot = receipt.slot + 1, valid = item.bValid})
        end
        fail("E_GAME_STATE", "原生保存调用返回 false，存档槽读回状态不一致")
    end
    return receipt
end

local function saved(receipt)
    local item = receipt.archive:GetGameArchive(false, receipt.level_id, receipt.slot)
    if live(item) and item.bValid and item.FilePath:ToString() ~= "" then
        return {name = item.ArchiveName:ToString(), slot = receipt.slot + 1}
    end
end

local function mouse(pawn, point, api)
    if not api.foreground() then fail("E_GAME_STATE", "游戏窗口需要保持前台") end
    local controller = pawn.Controller
    local viewport = {X = 0, Y = 0}
    local sizeX, sizeY = {}, {}
    controller:GetViewportSize(sizeX, sizeY)
    local width = sizeX.SizeX or sizeX[1]
    local height = sizeY.SizeY or sizeY[1]
    local world = {X = api.cm(point.x), Y = api.cm(point.y), Z = api.cm(point.z)}
    if not controller:ProjectWorldLocationToScreen(world, viewport, false)
        or not width or not height or viewport.X < 64 or viewport.X > width - 64
        or viewport.Y < 64 or viewport.Y > height * 0.70 then
        fail("E_GAME_STATE", "控制点需要位于当前建造视口的可用区域")
    end
    controller:SetMouseLocation(math.floor(viewport.X + 0.5), math.floor(viewport.Y + 0.5))
end

local function submit(state, id, parent, expected_template)
    local builder, before, map = state.builder, state.before, state.map
    if not builder:IsCanPushRoads() then fail("E_GAME_STATE", "原生编辑器拒绝提交预览") end
    local out = {}
    builder:GetRoadsNeedSync(id, out)
    local flags = {}
    for _, item in ipairs(out) do
        local value = item:get()
        if value.X ~= id and value.X ~= parent then
            fail("E_GAME_STATE", "提交将影响请求范围外的道路")
        end
        flags[#flags + 1] = {X = value.X, Y = value.Y}
    end
    if #flags == 0 then fail("E_GAME_STATE", "原生预览没有提交标志") end
    state.did_submit = true
    builder:SubmitDualRoads(flags)
    local current = actor_index(map)
    if not live(current[id]) or current[id].m_CrossSectionKey:ToString() ~= expected_template then
        fail("E_GAME_STATE", "提交后未读回指定道路和横断面")
    end
    for road_id in pairs(before) do
        if not current[road_id] then fail("E_GAME_STATE", "提交后道路集合意外改变") end
    end
    return current[id]
end

function M.read_templates()
    local rows = {}
    for _, entry in ipairs(native_templates()) do
        local row = type(entry) == "userdata" and entry:get() or entry
        local key, expr = row.TypeCode:ToString(), row.SectionExpr:ToString()
        rows[#rows + 1] = {
            key = key, native_class = row.RoadClass, total_width_m = row.TotalWidth,
            design_speed_kmh = row.DesignSpeed, section_expr = expr,
            TemplateName = row.TemplateName:ToString(), Standard = row.Standard:ToString(),
            RoadClass = row.RoadClass, AccessType = row.AccessType, TypeCode = key, DesignSpeed = row.DesignSpeed,
            LeftWidth = row.LeftWidth, RightWidth = row.RightWidth, TotalWidth = row.TotalWidth,
            WideningType = row.WideningType:ToString(), SectionExpr = expr, Price = row.Price,
            Unit = row.Unit:ToString(), Description = row.Description:ToString(), IsBridgeSep = row.IsBridgeSep,
            BridgeConfig = row.BridgeConfig:ToString(), LeftGuardrailIndex = row.LeftGuardrailIndex,
            RightGuardrailIndex = row.RightGuardrailIndex, CenterGuardrailIndex = row.CenterGuardrailIndex,
            BridgeElementKey = row.BridgeElementKey:ToString(), IsHideUI = row.IsHideUI,
        }
    end
    return {templates = rows}
end

function M.read_section(pawn, id)
    if type(id) ~= "string" or id == "" then fail("E_BAD_PARAMS", "需要道路编号") end
    local world = pawn and pawn:GetWorld()
    if not live(world) then fail("E_GAME_STATE", "当前没有建造关卡") end
    local road
    for _, actor in ipairs(M.road_actors(nil, world)) do
        if tostring(actor.m_RightRoadID) == id then
            if road then fail("E_GAME_STATE", "当前世界中存在多个同编号道路对象") end
            road = actor
        end
    end
    if not road then fail("E_NOT_FOUND", "当前世界中没有此道路") end
    local lanes = {}
    road.m_CrossSectionLaneParam:ForEach(function(_, entry)
        local lane = entry:get()
        local rail, mark, belt = lane.GuardrailParam, lane.LaneMarkParam, lane.GreenBeltParam
        lanes[#lanes + 1] = {
            id = lane.LaneId, type = lane.LaneType, width = lane.LaneWidth, height = lane.LaneHeight,
            GuardrailParam = {IsLaneGuardrail = rail.IsLaneGuardrail, Type = rail.Type, Index = rail.Index,
                Dir = rail.Dir, OffsetT = rail.OffsetT, SideTag = rail.SideTag, LRTag = rail.LRTag},
            LaneMarkParam = {MarkerType = mark.MarkerType, MarkerColor = mark.MarkerColor,
                MarkerWidth = mark.MarkerWidth, MarkerOffset = mark.MarkerOffset, MarkerLength = mark.MarkerLength,
                MarkerSpacing = mark.MarkerSpacing, BoundarySideTag = mark.BoundarySideTag, BoundaryLRTag = mark.BoundaryLRTag},
            GreenBeltParam = {bIsGreenBelt = belt.bIsGreenBelt, Key = belt.Key:ToString(), Spacing = belt.Spacing,
                FrontClearance = belt.FrontClearance, BackClearance = belt.BackClearance, LateralOffset = belt.LateralOffset},
        }
    end)
    return {road_id = id, template_key = road.m_CrossSectionKey:ToString(), lanes = lanes}
end

local function within_endpoint(point, native, api)
    local dx, dy = point.x - api.metres(native.X), point.y - api.metres(native.Y)
    return dx * dx + dy * dy <= 25
end

local function extension_base(b, map, actor, p, profile, api)
    independent(b, map, actor, p.parent)
    local geometry = single_straight(core_road(b, p.parent))
    if not geometry or actor.m_CrossSectionKey:ToString() ~= profile.key then
        fail("E_GAME_STATE", "桥接未适配该接续线形或横断面模板")
    end
    if not within_endpoint(p.points[1], geometry.EP.Pos, api) then
        fail("E_GAME_STATE", "无法将接续起点定位到既有道路末端")
    end
    return geometry.ES
end

local function selection_idle(builder)
    local params, mode = builder.m_CreateParams, builder:GetOperateType()
    if (mode ~= 0 and mode ~= 2) or builder:GetEditRoadId() >= 0 or params.bFirst_Click or
        params.bSecond_Press or params.bSecond_Release or params.bThird_Click or dialog_in_view() then
        fail("E_GAME_STATE", "请先完成当前编辑并关闭游戏对话框")
    end
end

local function selected_keys(builder)
    local params = builder.m_CreateParams
    return {selected_key = params.SelectedCrossSectionKey:ToString(), used_key = params.UsedCrossSectionKey:ToString()}
end

function M.begin(job, pawn, api)
    local p, method = job.params, job.method
    local map = pawn:GetFullName():match("/Game/[%w_/%-]+")
    if not api.level_supported(map) then
        fail("E_GAME_STATE", "桥接未适配当前关卡的写入操作")
    end
    local selecting = method == "cross_section.select"
    local world
    if selecting then
        world = pawn:GetWorld()
        if not live(world) then fail("E_GAME_STATE", "当前没有建造关卡") end
    end
    local level = in_world("DSGameLevelSubsystem", map, world)
    if not level then fail("E_GAME_STATE", "关卡编辑子系统未就绪") end
    local builder = in_world("RoadBuildingActor", map, world)
    if not builder then fail("E_GAME_STATE", "原生道路编辑器未就绪") end
    if selecting then
        selection_idle(builder)
        local found = false
        for _, entry in ipairs(native_templates()) do
            local row = type(entry) == "userdata" and entry:get() or entry
            if row.TypeCode:ToString() == p.template_key then found = true; break end
        end
        if not found then fail("E_NOT_FOUND", "未找到请求的原生横断面模板") end
        available_save(level)
        if p.dry_run then return {dry_run = true, ready = true} end
        return {phase = "save_ready", method = method, level = level, builder = builder, world = world,
            key = p.template_key, before = selected_keys(builder), ready = api.clock() + 3000}
    end
    if dialog_in_view() or builder.m_CreateParams.bFirst_Click or builder:GetEditRoadId() >= 0 then
        fail("E_GAME_STATE", "请先完成当前编辑并关闭游戏对话框")
    end
    if method == "game.save" then
        if p.dry_run then
            available_save(level)
            return {dry_run = true, ready = true}
        end
        return {phase = "save_ready", method = method, level = level, ready = api.clock() + 3000}
    end
    if not api.foreground() then fail("E_GAME_STATE", "游戏窗口需要保持前台") end
    local before = actor_index(map)
    local undo = method == "edit.undo" and last_edit or nil
    if level.m_OperationTypeFirst ~= 8 or builder:GetOperateType() == 0 then
        fail("E_GAME_STATE", "请先在游戏道路面板选择一个模板，初始化原生编辑器")
    end
    if method == "edit.undo" then
        if not undo then fail("E_NOT_FOUND", "没有可撤销的桥接操作") end
        if undo.pawn ~= pawn:GetFullName() or
            road_stamp(builder, before[undo.id], undo.id) ~= undo.stamp then
            fail("E_GAME_STATE", "当前道路状态没有可撤销的桥接操作")
        end
        p = {parent = undo.id}
    end
    local branch = method == "road.diverge"
    local extension = p.extend_road_id ~= nil
    if extension or branch or method == "road.delete" then
        local id = extension and p.extend_road_id or p.road_id
        if type(id) ~= "string" then fail("E_BAD_PARAMS", "道路编号无效") end
        p.parent = tonumber(id)
        if not p.parent or tostring(p.parent) ~= id or not live(before[p.parent]) then
            fail("E_NOT_FOUND", "道路不存在")
        end
    end
    local deleting = method == "road.delete" or (undo and
        (undo.operation == "road.create" or undo.operation == "road.diverge"))
    if job.params.dry_run then
        -- A template key references a game object. Other design parameters are
        -- interpreted only when performing the edit.
        if method == "road.create" and type(p.cross_section) == "string" then
            local found = false
            for _, item in ipairs(templates()) do
                if item.key == p.cross_section then found = true; break end
            end
            if not found then fail("E_NOT_FOUND", "未找到请求的原生横断面模板") end
        end
        available_save(level, (undo and undo.main) and 2 or 1)
        return {dry_run = true, ready = true}
    end
    local parent_before, parent_sections
    if branch and #(M.connections(map)[tostring(p.parent)] or {}) == 0 then
        parent_before = road_stamp(builder, before[p.parent], p.parent, true)
        parent_sections = lane_section_count(before[p.parent])
    end
    local profile
    if deleting then
        if undo and undo.main and road_stamp(builder, before[undo.main], undo.main, true) ~= undo.parent_after then
            fail("E_GAME_STATE", "匝道主线已经发生变化")
        end
        delete_target(builder, map, before[p.parent], p.parent, undo and undo.main)
    else
        profile = template(p.template_key, p.native_class, p.design_speed_kmh)
        if extension then extension_base(builder, map, before[p.parent], p, profile, api) end
    end
    return {phase = "save_ready", ready = api.clock() + 3000,
        method = method, params = p, pawn = pawn, map = map, level = level, builder = builder,
        before = before, branch = branch, extension = extension, profile = profile,
        deleting = deleting, undo = undo, parent_before = parent_before, parent_sections = parent_sections,
        index = 1}
end

local function verify_removal(state, api)
    local b, id, map = state.builder, state.params.parent, state.map
    local after = actor_index(map)
    if b:HasRoad(id) or live(after[id]) then
        fail("E_GAME_STATE", "删除后仍能读到原生道路", {road_id = tostring(id), present_after = true})
    end
    for other in pairs(state.before) do
        if other ~= id and not live(after[other]) then
            fail("E_GAME_STATE", "删除后缺少未请求的道路")
        end
    end
    local undo = state.undo
    if undo and undo.main then
        if road_stamp(b, after[undo.main], undo.main, true) ~= undo.parent_before then
            fail("E_GAME_STATE", "撤销后主线状态与写前不一致")
        end
        state.expected_keys = {}
        for road_id, actor in pairs(after) do
            state.expected_keys[road_id] = actor.m_CrossSectionKey:ToString()
        end
        state.phase = "ramp_resave"
        state.ready = api.clock() + 3000
        return
    end
    if undo then return {operation = undo.operation, backup = state.backup.name} end
    return {ok = true, backup = state.backup.name}
end

local function remove_road(state, api)
    local b, id, map = state.builder, state.params.parent, state.map
    local target = delete_target(b, map, actor_index(map)[id], id, state.undo and state.undo.main)
    local remaining = #target.Geometries
    local initial_count = remaining
    b:SetOperateType(1)
    if b:GetOperateType() ~= 1 then fail("E_GAME_STATE", "未进入原生道路线形编辑模式") end
    while remaining > 0 do
        b.m_Core.EditRoadId = id
        b.m_Core.EditGeoIndex = 0
        state.did_submit = true
        api.remove_element(b, id, dialog_in_view)
        for other in pairs(state.before) do
            if other >= 0 and other ~= id and not b:HasRoad(other) then
                fail("E_GAME_STATE", "删除过程中出现意外的道路变动")
            end
        end
        target = core_road(b, id)
        local count = target and #target.Geometries or 0
        if count == initial_count and remaining == initial_count then
            not_applied({road_id = tostring(id), geometries = initial_count}, {road_id = tostring(id), geometries = count})
        end
        if count >= remaining then fail("E_GAME_STATE", "原生工具未移除目标线形") end
        remaining = count
    end
    if state.undo and state.undo.main then
        local main = state.undo.main
        local actor = actor_index(map)[main]
        if not live(actor) or not b:HasRoad(main) then fail("E_GAME_STATE", "无法更新匝道主线") end
        local flags = {}
        b:GetRoadsNeedSync(main, flags)
        for _, item in ipairs(flags) do
            if item:get().X ~= main then
                fail("E_GAME_STATE", "撤销需要更新请求范围外的道路")
            end
        end
        b:SubmitDualRoads({{X = main, Y = 1}})
    end
    return verify_removal(state, api)
end

local function apply_linear_profile(state, id, api)
    local p = state.params
    local road = core_road(state.builder, id)
    if not road then fail("E_GAME_STATE", "未找到纵断面所需的原生预览") end
    local geometry, elevations = single_straight(road), road.Elevations
    if not geometry or elevations.bUseHermite or
        #elevations.ControlPoints ~= 2 or #elevations.Curves ~= 1 then
        fail("E_GAME_STATE", "原生预览未形成可设定单一纵坡的独立直线")
    end
    local first, last, curve
    elevations.ControlPoints:ForEach(function(i, entry)
        if i == 1 then first = entry:get() else last = entry:get() end
    end)
    elevations.Curves:ForEach(function(_, entry) curve = entry:get() end)
    if not first or not last or first.S ~= 0 or
        last.S <= first.S or curve.S ~= first.S then
        fail("E_GAME_STATE", "原生直线的纵断面里程不匹配")
    end
    local start, finish = p.points[1], p.points[2]
    local dx = geometry.EP.Pos.X - geometry.BP.Pos.X
    local dy = geometry.EP.Pos.Y - geometry.BP.Pos.Y
    if dx * (finish.x - start.x) + dy * (finish.y - start.y) <= 0 then
        fail("E_GAME_STATE", "原生直线方向与控制点顺序不符")
    end
    local a, z_end = api.cm(start.z), api.cm(finish.z)
    local grade = (z_end - a) / (last.S - first.S)
    first.Z, last.Z = a, z_end
    curve.A, curve.B, curve.C, curve.D = a, grade, 0, 0
    return {start = start.z, finish = finish.z, grade = grade}
end

local function linear_profile_applied(actor, profile)
    local xml = actor.m_strOpenDRIVE_Right:ToString()
    -- Newly created roads may have no OpenDRIVE cache until the first save.
    if xml ~= "" then
        local elevation = xml:match("<elevation(%s+[^>]+)>")
        if not elevation then return false end
        local function coefficient(key) return tonumber(elevation:match('%s' .. key .. '="([^"]+)"')) end
        local a, b = coefficient("a"), coefficient("b")
        if not a or not b or math.abs(a - profile.start) > 0.001 or
            math.abs(b - profile.grade) > 1e-8 or coefficient("c") ~= 0 or coefficient("d") ~= 0 then
            return false
        end
    end
    local start_z, finish_z
    actor.m_RoadGeomDrawPoints_Right.RoadGeomDrawPoints_R:ForEach(function(_, entry)
        local z = entry:get().Point.Z
        start_z = start_z or z
        finish_z = z
    end)
    return start_z and finish_z and math.abs(start_z - profile.start * 100) <= 1 and
        math.abs(finish_z - profile.finish * 100) <= 1
end

local function position_extension(state, api)
    local p, b = state.params, state.builder
    local actor = actor_index(state.map)[p.parent]
    state.extension_base = extension_base(b, state.map, actor, p, state.profile, api)
    b:SetOperateType(1)
    b.m_Core.EditRoadId, b.m_Core.EditGeoIndex = p.parent, 0
    state.has_started = true
    if not b:CanOperate(5) then fail("E_GAME_STATE", "原生编辑器禁止该道路末端接续") end
    b:SetOperateType(5)
    mouse(state.pawn, p.points[2], api)
    state.ready, state.phase = api.clock() + 240, "extend_click"
end

local function commit_extension(state, api)
    local p, b = state.params, state.builder
    if b:GetEditRoadId() ~= p.parent then fail("E_GAME_STATE", "原生接续目标已变化") end
    state.extension_cursor = b.m_SnapshotCursor
    b:ConsecutiveGeo(true, false, true)
    local road = core_road(b, p.parent)
    local geometry = single_straight(road)
    if geometry and geometry.ES == state.extension_base then
        not_applied({road_id = tostring(p.parent), end_cm = state.extension_base},
            {road_id = tostring(p.parent), end_cm = geometry.ES})
    end
    if not geometry or geometry.ES <= state.extension_base or not within_endpoint(p.points[2], geometry.EP.Pos, api) then
        fail("E_GAME_STATE", "原生预览未形成到达请求终点的直线接续")
    end
    local expected = api.metres(geometry.ES)
    state.pawn:BroadcastMouseRightPressed({})
    state.pawn:BroadcastMouseRightReleased({})
    submit(state, p.parent, nil, state.profile.key)
    state.extension_length, state.ready, state.phase = expected, api.clock() + 5500, "extend_readback"
end

local function commit_preview(state, api)
        local p, pawn, builder = state.params, state.pawn, state.builder
        local before, map, profile = state.before, state.map, state.profile
        pawn:BroadcastMouseRightPressed({})
        pawn:BroadcastMouseRightReleased({})
        local created
        builder.m_Core.Map_Road:ForEach(function(_, value)
            local road = value:get()
            if not before[road.RoadId] and road.CrossSectionKey:ToString() == profile.key then
                if created ~= nil then fail("E_GAME_STATE", "出现多个非预期道路预览") end
                created = road.RoadId
            end
        end)
        if created == nil then fail("E_GAME_STATE", "原生工具未生成道路预览") end
        local grade = p.elevation_mode == "LinearProfile" and apply_linear_profile(state, created, api)
        local actor = submit(state, created, p.parent, profile.key)
        local info = {backup = state.backup.name}
        if state.branch then
            for _, connection in ipairs(M.connections(map)[tostring(p.parent)] or {}) do
                if connection.ramp_road_id == tostring(created) then
                    info.main_road_id = tostring(p.parent)
                    info.ramp_road_id = connection.ramp_road_id
                    info.native_station_m = connection.native_station_m
                    if state.parent_before and state.parent_sections > 0 then
                        local main = actor_index(map)[p.parent]
                        state.record = {id = created, stamp = road_stamp(builder, actor, created),
                            main = p.parent, parent_before = state.parent_before,
                            parent_after = road_stamp(builder, main, p.parent, true),
                            parent_sections = state.parent_sections}
                    end
                    return info
                end
            end
            fail("E_GAME_STATE", "匝道已生成，未确认主线连接。可从写前存档恢复。")
        end
        info.road_id = tostring(created)
        if grade then
            state.phase = "grade_readback"
            state.ready = api.clock() + 5500
            state.grade, state.grade_id, state.grade_result = grade, created, info
            return
        end
        state.record = {id = created, stamp = road_stamp(builder, actor, created)}
        return info
end

function M.advance(state, api)
    if state.method == "cross_section.select" then
        local pawn = api.current_pawn()
        local world = live(pawn) and pawn:GetWorld()
        if not live(state.world) or not live(world) or world:GetAddress() ~= state.world:GetAddress() or
            not live(state.builder) then fail("E_GAME_STATE", "模板选择期间关卡或道路编辑器已切换") end
        if state.phase == "select_readback" then
            local after = selected_keys(state.builder)
            if after.selected_key == state.key then
                return {selected_key = after.selected_key, previous_key = state.before.selected_key, backup = state.backup.name}
            end
            if api.clock() >= state.ready then
                fail("E_NOT_APPLIED", "游戏未执行该操作，也没有给出提示", {before = state.before, after = after})
            end
            return
        end
        if state.phase ~= "backup" then
            selection_idle(state.builder)
            if selected_keys(state.builder).selected_key ~= state.before.selected_key then
                fail("E_GAME_STATE", "备份期间活动模板已改变")
            end
        end
        if state.phase == "editor" then
            state.phase, state.ready = "select_readback", api.clock() + 1000
            state.builder:OnCrossSectionKeyChanged(state.key)
            return
        end
    end
    if state.phase == "extend_readback" then
        local id = state.params.parent
        local actor = actor_index(state.map)[id]
        local length
        if live(actor) then
            actor.m_RoadGeomDrawPoints_Right.RoadGeomDrawPoints_L:ForEach(function(_, point) length = point:get().S end)
        end
        if length and math.abs(length - state.extension_length) < 0.01 then
            return {road_id = tostring(id), backup = state.backup.name}
        end
        if api.clock() >= state.ready then fail("E_TIMEOUT", "原生道路未读回接续后的长度") end
        return
    end
    if state.phase == "grade_readback" then
        local id = state.grade_id
        local actor = actor_index(state.map)[id]
        if live(actor) and linear_profile_applied(actor, state.grade) then
            state.record = {id = id, stamp = road_stamp(state.builder, actor, id)}
            return state.grade_result
        end
        if api.clock() >= state.ready then fail("E_TIMEOUT", "原生道路未读回指定纵坡") end
        return
    end
    if state.phase == "ramp_reload" then
        local pawn = api.current_pawn()
        if not live(pawn) or not pawn:GetFullName():find(state.map .. ".", 1, true) then return end
        local actors = actor_index(state.map)
        for road_id, key in pairs(state.expected_keys) do
            if not live(actors[road_id]) or actors[road_id].m_CrossSectionKey:ToString() ~= key then return end
        end
        for road_id in pairs(actors) do
            if not state.expected_keys[road_id] then return end
        end
        local main = actors[state.undo.main]
        if lane_section_count(main) ~= state.undo.parent_sections or
            #(M.connections(state.map)[tostring(state.undo.main)] or {}) > 0 then return end
        return {operation = state.undo.operation, backup = state.backup.name, restored_from = state.restored.name}
    end
    if state.phase == "ramp_saved" then
        state.restored = saved(state.ramp_save)
        if not state.restored then
            if api.clock() >= state.ready then fail("E_TIMEOUT", "未收到匝道撤销存档回执") end
            return
        end
        local r = state.ramp_save
        local item = r.archive:GetGameArchive(false, r.level_id, r.slot)
        if not live(state.pawn) or not api.foreground() then fail("E_GAME_STATE", "重载前游戏失去焦点或关卡") end
        state.phase = "ramp_reload"
        r.archive:LoadGameArchive(item)
        return
    end
    if state.phase == "ramp_resave" then
        if not live(state.level) then fail("E_GAME_STATE", "关卡编辑子系统未就绪") end
        if not state.level:IsCanSave() and api.clock() < state.ready then return end
        state.ramp_save = begin_save(state.level)
        state.phase = "ramp_saved"
        state.ready = api.clock() + 5000
        return
    end
    if state.phase == "save_ready" then
        if not live(state.level) then fail("E_GAME_STATE", "关卡编辑子系统未就绪") end
        if not state.level:IsCanSave() and api.clock() < state.ready then return end
        state.receipt = begin_save(state.level, (state.undo and state.undo.main) and 2 or 1)
        state.phase = "backup"
        state.ready = api.clock() + 5000
        return
    end
    if state.phase == "backup" then
        state.backup = saved(state.receipt)
        if not state.backup then
            if api.clock() >= state.ready then fail("E_TIMEOUT", "未收到原生存档完成回执") end
            return
        end
        state.receipt.name = state.backup.name
        if state.method == "game.save" then return state.backup end
        state.phase = "editor"
        return
    end
    local pawn, builder = state.pawn, state.builder
    if not live(pawn) or not live(builder) or not pawn:IsLocallyControlled() or not api.foreground() then
        fail("E_GAME_STATE", "编辑过程中失去游戏焦点或关卡")
    end
    if state.phase == "editor" then
        if state.undo and road_stamp(builder, actor_index(state.map)[state.undo.id], state.undo.id) ~= state.undo.stamp then
            fail("E_GAME_STATE", "道路在保存期间发生变化")
        end
        if state.deleting then return remove_road(state, api) end
        if state.extension then return position_extension(state, api) end
        builder:OnCrossSectionKeyChanged(state.profile.key)
        if builder:GetOperateType() ~= 2 then fail("E_GAME_STATE", "原生建路模式未激活") end
        state.phase = "position"
    end
    if state.phase == "position" then
        mouse(pawn, state.params.points[state.index], api)
        state.ready = api.clock() + 240
        state.phase = "click"
        return
    end
    if api.clock() < state.ready then return end
    if state.phase == "extend_click" then return commit_extension(state, api) end
    local first_before
    if state.index == 1 then first_before = builder.m_CreateParams.bFirst_Click end
    pawn:BroadcastMouseLeftPressed({})
    state.has_started = true
    pawn:BroadcastMouseLeftReleased({})
    if state.index == 1 then
        local hit = builder.m_CreateParams
        if first_before == false and hit.bFirst_Click == false then
            not_applied({first_click = first_before}, {first_click = hit.bFirst_Click})
        end
        if not hit.bFirst_Click or hit.bCreateRamp ~= state.branch then
            fail("E_GAME_STATE", "原生工具未按请求吸附起点")
        end
    end
    state.index = state.index + 1
    if state.index > #state.params.points then return commit_preview(state, api) end
    state.phase = "position"
end

function M.complete(state, ok, details)
    if state.did_submit then
        last_edit = nil
        if ok and state.record and state.record.stamp then
            last_edit = state.record
            last_edit.pawn = state.pawn:GetFullName()
            last_edit.operation = state.method
        end
    end
    if not ok then
        local restored
        if state.has_started and not state.did_submit and live(state.builder) then
            local b = state.builder
            local rollback_ok, result = pcall(function()
                b:CancelOperate()
                if not state.extension_cursor then return end
                if b.m_SnapshotCursor == state.extension_cursor + 1 and b:IsCanUndo() then b:Undo() end
                local geometry = single_straight(core_road(b, state.params.parent))
                return geometry ~= nil and geometry.ES == state.extension_base
            end)
            if state.extension_cursor then restored = rollback_ok and result == true end
        end
        if type(details) == "table" and state.backup then
            details.data = details.data or {}
            details.data.backup, details.data.submitted, details.data.rolled_back = state.backup.name, state.did_submit == true, restored
        end
    end
end

return M
