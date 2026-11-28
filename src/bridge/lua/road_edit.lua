local M = {}
local last_edit
local last_reload

local function fail(code, message, data)
    error({code = code, message = message, data = data}, 0)
end

local function not_applied(before, after)
    fail("E_NOT_APPLIED", "游戏未执行该操作，也没有给出提示", {before = before, after = after})
end

local function live(object)
    return object and object:IsValid()
end

local function same_object(a, b)
    return live(a) and live(b) and a:GetAddress() == b:GetAddress()
end

function M.editor_in_world(world)
    local result = {}
    local cdo = StaticFindObject("/Script/DSGame.Default__RoadBuildingActor")
    local ok, editor = pcall(function() return cdo:RoadBuilding(result) end)
    if not ok or result.Result ~= 0 or not live(editor) or not same_object(editor:GetWorld(), world) then
        fail("E_GAME_STATE", "静态道路编辑器读回失败或属于其他世界")
    end
    local found, count = false, 0
    for _, candidate in ipairs(FindAllOf("RoadBuildingActor") or {}) do
        if live(candidate) and same_object(candidate:GetWorld(), world) then
            count = count + 1
            found = found or same_object(candidate, editor)
        end
    end
    if not found then fail("E_GAME_STATE", "活动世界中找不到静态入口返回的编辑器") end
    return editor, count
end

local function world_level(world)
    local level
    for _, candidate in ipairs(FindAllOf("DSGameLevelSubsystem") or {}) do
        if live(candidate) and same_object(candidate:GetOuter(), world) then
            if level then fail("E_GAME_STATE", "当前世界的关卡子系统有歧义") end
            level = candidate
        end
    end
    if not level then fail("E_GAME_STATE", "关卡编辑子系统未就绪") end
    return level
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

local road_classes = {[0] = "Expressway", "Class1", "Class2", "Class3", "Class4", "Ramp",
    "ROADTYPE_RURAL", "ROADTYPE_XODR", "ROADTYPE_TOWN_MAIN", "ROADTYPE_TOWN_SUB", "ROADTYPE_TOWN_BRANCH"}

function M.class_name(native_class)
    return road_classes[native_class]
end

local function template(key, class, speed, ramp_lanes)
    for _, item in ipairs(templates()) do
        if item.key == key then
            if M.class_name(item.native_class) ~= class or item.design_speed_kmh ~= speed then
                fail("E_GAME_STATE", "桥接未适配独立于原生模板的等级或设计速度覆盖")
            end
            return item
        end
        if key == "" and class == "Ramp" and item.native_class == 5 and item.design_speed_kmh == speed then
            local count = 0
            for _, lane in ipairs(item.lanes) do if lane.type == "Driving" then count = count + 1 end end
            if count == ramp_lanes then return item end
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

local function actor_index(map, world)
    local roads = {}
    for _, actor in ipairs(M.road_actors(map, world)) do
        local id = actor.m_RightRoadID
        if roads[id] then
            fail("E_GAME_STATE", "原生道路编号重复")
        end
        roads[id] = actor
    end
    return roads
end

local function verify_selection(level, builder, world)
    local ok, selected = pcall(function() return level:GetSelectedActor() end)
    if not ok then fail("E_GAME_STATE", "关卡选区无法读回") end
    if live(selected) then
        local id = builder:GetEditRoadId()
        local owner = selected:GetWorld()
        if same_object(owner, world) then
            if same_object(actor_index(nil, world)[id], selected) then return end
            -- The selected BP_CloRoad is the editor's anchor, including while a
            -- new road exists only as a preview and has no DualRoadGeom actor.
            if id >= 0 and builder.m_Core.EditRoadId == id and same_object(builder:GetCloRoadAnchor(id), selected) then return end
        end
        fail("E_GAME_STATE", "关卡选区与活动编辑器不一致", {edit_road_id = id,
            selected = selected:GetFullName(), editor = builder:GetFullName(),
            selected_world = live(owner) and tostring(owner:GetAddress()) or nil, world = tostring(world:GetAddress())})
    end
end

-- The active editor can restore ID pairs without respawning the physical ramp
-- object. FCloRoadRampInfo has no station. Require reciprocal native records
-- before treating its bAsOut as evidence of the connection's direction.
local function include_core_connections(result, canonical, builder)
    local pairs_by_main = {}
    local function collect(owner, field, edge)
        local main, sub = edge.MainRoadId, edge.RampRoadId
        if not canonical[main] or not canonical[sub] or main == sub then return end
        local list = pairs_by_main[main] or {}
        pairs_by_main[main] = list
        local evidence = list[sub] or {}
        list[sub] = evidence
        evidence[#evidence+1] = {owner_road_id = owner, field = field, bAsOut = edge.bAsOut}
    end
    builder.m_Core.RampManager.Map_Ramps:ForEach(function(key, value)
        local owner = type(key) == "number" and key or key:get()
        local row = value:get()
        row.Ramps:ForEach(function(_, item) collect(owner, "Ramps", item:get()) end)
        collect(owner, "RampIn", row.RampIn)
        collect(owner, "RampOut", row.RampOut)
    end)
    for main, edges in pairs(pairs_by_main) do
        local id = tostring(canonical[main].id)
        result[id] = result[id] or {}
        for sub, evidence in pairs(edges) do
            local listed, reciprocal
            for _, item in ipairs(evidence) do
                if item.field == "Ramps" and item.owner_road_id == main then listed = item.bAsOut
                elseif item.owner_road_id == sub and item.field == (item.bAsOut and "RampOut" or "RampIn") then
                    reciprocal = item.bAsOut
                end
            end
            local direction = "unknown"
            if #evidence == 2 and type(listed) == "boolean" and listed == reciprocal then
                direction = listed and "exit" or "entry"
            end
            local sub_id = tostring(canonical[sub].id)
            local found, alias, alias_count = false, nil, 0
            for _, link in ipairs(result[id]) do
                if link.native_main_id == main and link.native_ramp_id == sub then
                    link.core_evidence, link.core_direction = evidence, direction
                    if link.direction ~= direction then link.direction = "unknown" end
                    found = true
                elseif link.native_ramp_id == sub and direction ~= "unknown" and link.direction == direction then
                    local physical_main = canonical[link.native_main_id]
                    if physical_main and physical_main.id == canonical[main].id then
                        alias, alias_count = link, alias_count + 1
                    end
                end
            end
            -- Left-side connection objects use the main road's left native ID.
            -- The editor's reciprocal index can name that same road by its right ID.
            if not found and alias_count == 1 then
                alias.core_evidence, alias.core_direction = evidence, direction
                found = true
            end
            if not found then
                table.insert(result[id], {ramp_road_id = sub_id, native_main_id = main, native_ramp_id = sub,
                    source = "Map_Ramps", station_source = "unavailable", direction = direction,
                    core_evidence = evidence, core_direction = direction})
            end
        end
    end
end

function M.connections(map, with_side, world, builder)
    local result, canonical = {}, {}
    for _, actor in ipairs(M.road_actors(map, world)) do
        local right, left = actor.m_RightRoadID, actor.m_LeftRoadID
        canonical[right] = {id = right, side = "Right"}
        if left and left >= 0 and left ~= right then canonical[left] = {id = right, side = "Left"} end
    end
    for _, object in ipairs(FindAllOf("BaseRampObject") or {}) do
        if live(object) and matches_scope(object, map, world) then
            local c = object.m_ConnetData
            if c.MainRoadId.RoadId >= 0 and c.SubRoadID.RoadId >= 0 then
                local main, sub = canonical[c.MainRoadId.RoadId], canonical[c.SubRoadID.RoadId]
                local id = tostring(main and main.id or c.MainRoadId.RoadId)
                result[id] = result[id] or {}
                local list = result[id]
                local out, head, station = object.m_RoadOut, c.outIsSubHead, c.outMainRoadS
                if type(station) ~= "number" or station ~= station or math.abs(station) == math.huge then station = nil end
                local direction = "unknown"
                if type(out) == "boolean" and out == head then direction = out and "exit" or "entry" end
                list[#list + 1] = {ramp_road_id = tostring(sub and sub.id or c.SubRoadID.RoadId),
                    source = "BaseRampObject", station_source = station and "outMainRoadS" or "unavailable",
                    native_main_id = c.MainRoadId.RoadId, native_ramp_id = c.SubRoadID.RoadId,
                    direction = direction, m_RoadOut = out, outIsSubHead = head,
                    native_station_m = station, side = with_side and main and main.side or nil}
            end
        end
    end
    if builder then include_core_connections(result, canonical, builder) end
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
        fail("E_GAME_STATE", "操作会涉及请求范围外的前后道路")
    end
    for main, ramps in pairs(M.connections(map, false, builder:GetWorld(), builder)) do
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

local function geometry_stamp(road)
    local data = {road.CrossSectionKey:ToString()}
    road.Geometries:ForEach(function(_, entry)
        local g = entry:get()
        data[#data+1] = string.format("%d,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f",
            g.Type, g.BS, g.ES, g.BP.Pos.X, g.BP.Pos.Y, g.EP.Pos.X, g.EP.Pos.Y, g.DK, g.DK2)
    end)
    road.Elevations.ControlPoints:ForEach(function(_, entry)
        local e = entry:get()
        data[#data+1] = string.format("%.6f,%.6f", e.S, e.Z)
    end)
    road.Elevations.Curves:ForEach(function(_, entry)
        local c = entry:get()
        data[#data+1] = string.format("%.12g,%.12g,%.12g,%.12g,%.12g", c.S, c.A, c.B, c.C, c.D)
    end)
    return table.concat(data, "|")
end

local function section_stamp(actor)
    local lanes = {actor.m_CrossSectionKey:ToString()}
    actor.m_CrossSectionLaneParam:ForEach(function(_, entry)
        local lane = entry:get()
        lanes[#lanes+1] = string.format("%d:%d:%.9g:%.9g", lane.LaneId, lane.LaneType, lane.LaneWidth, lane.LaneHeight)
    end)
    return table.concat(lanes, "|")
end

local function actor_stamp(road, actor, geometry_only)
    if not road or not live(actor) then return nil end
    local geometry = geometry_stamp(road)
    if geometry_only then return geometry end
    return table.concat({tostring(actor:GetAddress()), section_stamp(actor), geometry,
        tostring(actor.m_PredecessorRoadIds), tostring(actor.m_SuccessorRoadIds)}, "|")
end

local function road_stamp(builder, actor, id, geometry_only)
    return actor_stamp(core_road(builder, id), actor, geometry_only)
end

local function capture_stamps(builder, actors, target, main)
    local result = {}
    builder.m_Core.Map_Road:ForEach(function(_, entry)
        local road = entry:get()
        local id = road.RoadId
        if id ~= target and id ~= main then
            result[id] = actor_stamp(road, actors[id])
            if not result[id] then fail("E_GAME_STATE", "原生道路集合与编辑器核心不同步") end
        end
    end)
    for id in pairs(actors) do
        if id ~= target and id ~= main and not result[id] then fail("E_GAME_STATE", "原生道路缺少核心线形") end
    end
    return result
end

local function check_scope(state, actors, target, main)
    local after = capture_stamps(state.builder, actors, target, main)
    for id, expected in pairs(state.stamps) do
        if id ~= target and id ~= main and after[id] ~= expected then
            fail("E_GAME_STATE", "请求范围外的道路已变化", {road_id = tostring(id)})
        end
    end
    for id in pairs(after) do
        if not state.stamps[id] then fail("E_GAME_STATE", "出现请求范围外的道路", {road_id = tostring(id)}) end
    end
    return after
end

-- Undo restores the relationship and pending-update managers with the roads.
-- Without a scoped inverse for these collections, accept only empty managers.
local manager_fields = {
    OverlapManager = {"Map_Overlaps", "Map_Passing"},
    JunctionManager = {"Map_Junctions", "Map_RoadPassing", "Map_Junction_WaitUpdate", "WaitRemoveJunctions"},
    RampManager = {"Map_Ramps", "WaitUpdate"},
    SeparateManager = {"Map_Separates", "WaitUpdate"},
    ConnectRoadManager = {"Map_ConnectRoads"},
    ForbidAreaManager = {"Map_Passing", "Map_ForbidArea"},
}

local function empty_managers(core)
    for manager, fields in pairs(manager_fields) do
        for _, field in ipairs(fields) do
            local empty = true
            core[manager][field]:ForEach(function() empty = false; return true end)
            if not empty then return false end
        end
    end
    return true
end

local function solo_core(core, id)
    if not empty_managers(core) then return false end
    local stamp = "absent"
    core.Map_Road:ForEach(function(_, entry)
        local road = entry:get()
        if road.RoadId ~= id or stamp ~= "absent" then stamp = false
        else stamp = geometry_stamp(road) end
    end)
    if not stamp then return false end
    local parts = {stamp, core.NextRoadId, core.JunctionManager.JunctionIdCount, core.OverlapManager.IdCount}
    core.RecycledIds:ForEach(function(_, value) parts[#parts+1] = value:get() end)
    return table.concat(parts, "|"), stamp == "absent"
end

local function solo_actor(map, id, world)
    local roads = actor_index(map, world)
    for other in pairs(roads) do if other ~= id then return false end end
    local actor = roads[id]
    if not actor then return "absent" end
    local values = {section_stamp(actor)}
    actor.m_RoadGeomDrawPoints_Right.RoadGeomDrawPoints_R:ForEach(function(_, entry)
        local p = entry:get().Point
        values[#values+1] = string.format("%.9g,%.9g,%.9g", p.X, p.Y, p.Z)
    end)
    if #values < 2 then return false end
    return table.concat(values, "|")
end

local function history_start(builder, map, id)
    local cursor = builder.m_SnapshotCursor
    if type(cursor) ~= "number" or cursor < 0 or #builder.m_Snapshots ~= cursor + 1 then return end
    local core, absent = solo_core(builder.m_Core, id)
    local actor = core and solo_actor(map, id, builder:GetWorld())
    if core and actor and (absent == (actor == "absent")) then
        return {cursor = cursor, before = core, visible_before = actor}
    end
end

local function owns_step(builder, map, id, h)
    if not h or not builder:IsCanUndo() or builder.m_SnapshotCursor ~= h.cursor + 1 or
        #builder.m_Snapshots ~= h.cursor + 2 then return false end
    local previous, top
    builder.m_Snapshots:ForEach(function(i, entry)
        if i == h.cursor + 1 then previous = solo_core(entry:get(), id)
        elseif i == h.cursor + 2 then top = solo_core(entry:get(), id) end
    end)
    return previous == h.before and top == h.after and h.before ~= h.after and
        solo_core(builder.m_Core, id) == h.after and solo_actor(map, id, builder:GetWorld()) == h.visible_after
end

local function finish_step(state, id)
    local h = state.history
    if not h then return end
    h.after = solo_core(state.builder.m_Core, id)
    h.visible_after = h.after and solo_actor(state.map, id, state.world)
    if h.visible_after and h.visible_before ~= h.visible_after and owns_step(state.builder, state.map, id, h) then return h end
end

local function connection_stamp(map, id, world, builder)
    local entries = {}
    for _, connection in ipairs(M.connections(map, true, world, builder)[tostring(id)] or {}) do
        entries[#entries+1] = table.concat({connection.ramp_road_id, connection.side or "?",
            connection.native_station_m and string.format("%.9g", connection.native_station_m) or "?",
            connection.direction, tostring(connection.m_RoadOut), tostring(connection.outIsSubHead)}, ":")
    end
    table.sort(entries)
    return table.concat(entries, "|")
end

local function check_ramp_parent(undo, builder, map, actors)
    if undo and undo.main and (road_stamp(builder, actors[undo.main], undo.main) ~= undo.parent_after or
        connection_stamp(map, undo.main, builder:GetWorld(), builder) ~= undo.connections_after) then
        fail("E_GAME_STATE", "匝道主线已经发生变化")
    end
end

local function lane_section_count(actor)
    local _, count = actor.m_strOpenDRIVE_Right:ToString():gsub("<laneSection[%s>]", "")
    return count
end

local function visible_dialogs()
    local found, count = nil, 0
    for _, widget in ipairs(FindAllOf("DSMessageWidget") or {}) do
        if live(widget) and widget:IsInViewport() then
            found, count = widget, count + 1
        end
    end
    return found, count
end

local function dialog_in_view()
    local found, count = visible_dialogs()
    if count > 1 then fail("E_GAME_STATE", "关卡出现多个确认对话框") end
    return found
end

local function delete_target(builder, map, actor, id, permitted_main)
    independent(builder, map, actor, id, permitted_main)
    local road = core_road(builder, id)
    if not road or #road.Geometries < 1 then
        fail("E_GAME_STATE", "未读到可定位的原生道路线形")
    end
    if dialog_in_view() then fail("E_GAME_STATE", "请先关闭当前游戏对话框") end
    return road
end

local function available_save(level)
    local archive = FindFirstOf("DSGameInstanceSubsystem")
    if not live(archive) or not level:IsCanSave() then fail("E_GAME_STATE", "当前关卡不能原生保存") end
    local level_id = level:GetGameLevel()
    local empty = {}
    for i = 0, 6 do
        local item = archive:GetGameArchive(false, level_id, i)
        if live(item) and not item.bValid then empty[#empty+1] = i end
    end
    if #empty == 0 then fail("E_GAME_STATE", "原生写入所需的空存档槽不足") end
    return {archive = archive, level_id = level_id, slot = empty[1]}
end

local function begin_save(level)
    local receipt = available_save(level)
    local saved = receipt.archive:SaveGameArchive(false, true, receipt.slot, nil)
    if not saved then
        local item = receipt.archive:GetGameArchive(false, receipt.level_id, receipt.slot)
        if live(item) and item.bValid == false then
            not_applied({slot = receipt.slot + 1, valid = false}, {slot = receipt.slot + 1, valid = item.bValid})
        end
        if saved == false and not live(item) then
            fail("E_GAME_STATE", "原生保存调用返回 false，存档槽无法读回",
                {native_return = {method = "SaveGameArchive", value = saved}, slot = receipt.slot + 1})
        end
        fail("E_GAME_STATE", "原生保存结果与存档槽读回状态不一致")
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

local function submit(state, id, parent)
    local builder, map = state.builder, state.map
    if not builder:IsCanPushRoads() then
        fail("E_GAME_STATE", "原生编辑器尚不能提交预览", {road_id = tostring(id), can_push = false})
    end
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
    check_scope(state, actor_index(map, state.world), id, parent)
    verify_selection(state.level, builder, state.world)
    state.did_submit = true
    builder:SubmitDualRoads(flags)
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

local busy_message = {pre_backup = "存档前编辑器状态已变化", post_backup = "保存期间编辑器状态已变化"}

local function require_editor_idle(builder, phase, world, allowed_id, scoped_dialog)
    local params, mode = builder.m_CreateParams, builder:GetOperateType()
    local id = builder:GetEditRoadId()
    local ok, dragging = pcall(function() return builder:IsDragging() end)
    local _, modals = visible_dialogs()
    local data = {phase = phase, edit_road_id = id, operation_mode = mode,
        first_click = params.bFirst_Click == true,
        second_press = params.bSecond_Press == true, second_release = params.bSecond_Release == true,
        third_click = params.bThird_Click == true, dragging_supported = ok and type(dragging) == "boolean",
        modal_visible = modals > 0, modal_count = modals}
    if data.dragging_supported then data.dragging = dragging end
    data.active_first_click = mode == 2 and data.first_click
    local creating = data.active_first_click or mode == 2 and (data.second_press or data.second_release or data.third_click)
    if (mode ~= 0 and mode ~= 1 and mode ~= 2) or creating or (id ~= -1 and id ~= allowed_id)
        or data.dragging ~= false or modals > (scoped_dialog and 1 or 0) then
        fail("E_GAME_STATE", busy_message[phase] or "请先完成当前编辑并关闭游戏对话框", data)
    end
    -- None/EditGeo can retain a completed Create gesture across submission or reload.
    -- WP6 can disregard that bit only for committed roads in the active editor's world.
    local committed = world and data.first_click and actor_index(nil, world)
    builder.m_Core.Map_Road:ForEach(function(_, entry)
        local road_id = entry:get().RoadId
        local flags = {}
        builder:GetRoadsNeedSync(road_id, flags)
        if #flags > 0 then data.pending_sync_road_id = road_id
        elseif committed and not committed[road_id] then data.preview_road_id = road_id
        else
            if committed then committed[road_id] = nil end
            return
        end
        data.road_id = tostring(road_id)
        return true
    end)
    if data.road_id then fail("E_GAME_STATE", "道路仍有待同步的编辑", data) end
    if committed then data.unmatched_actor_road_id = next(committed) end
    if data.unmatched_actor_road_id then
        fail("E_GAME_STATE", "可见道路与原生编辑器不同步", data)
    end
    return data
end

local function selected_keys(builder)
    local params = builder.m_CreateParams
    return {selected_key = params.SelectedCrossSectionKey:ToString(), used_key = params.UsedCrossSectionKey:ToString()}
end

local function native_key(builder, id)
    local key = builder:GetCrossSectionKey(id)
    return type(key) == "string" and key or key:ToString()
end

-- Draw points carry their signed lateral offsets. Interpolate the two observed
-- edge positions at T=0 to compare the native reference point in world cm.
local function matches_reference(pos, left, right)
    if not left or not right or left.S ~= right.S then return false end
    local t = left.T
    if t ~= 0 and t == right.T then return false end
    local fraction = t == 0 and 0 or t / (t - right.T)
    local x = left.Point.X + fraction * (right.Point.X - left.Point.X)
    local y = left.Point.Y + fraction * (right.Point.Y - left.Point.Y)
    return math.abs(x - pos.X) < 1 and math.abs(y - pos.Y) < 1
end

local function draw_ends(points)
    local first, last
    points:ForEach(function(_, entry)
        last = entry:get()
        first = first or last
    end)
    return first, last
end

-- The visible actor's station is in metres; the editor's station is in cm.
-- Only compare committed geometry before an edit, never during a native preview.
local function compare_reloaded_core(builder, actors)
    local core = builder.m_Core
    if builder:GetEditRoadId() ~= core.EditRoadId or builder:GetEditGeoIndex() ~= core.EditGeoIndex then
        fail("E_GAME_STATE", "重载后选区与道路核心不一致")
    end
    local matched, mismatch = {}, nil
    core.Map_Road:ForEach(function(key, entry)
        local road = entry:get()
        local id = road.RoadId
        local actor = actors[id]
        local native_id = type(key) == "number" and key or key:get()
        if native_id ~= id or not actor or matched[id] or #road.Geometries == 0 then
            mismatch = {field = "road_id", road_id = id, map_id = native_id}
            return true
        end
        local first, last
        road.Geometries:ForEach(function(_, g)
            last = g:get()
            first = first or last
        end)
        local drawn = actor.m_RoadGeomDrawPoints_Right
        local left_start, left_end = draw_ends(drawn.RoadGeomDrawPoints_L)
        local right_start, right_end = draw_ends(drawn.RoadGeomDrawPoints_R)
        if not matches_reference(first.BP.Pos, left_start, right_start)
            or not matches_reference(last.EP.Pos, left_end, right_end)
            or not (math.abs(last.ES * 0.01 - left_end.S) < 0.01)
            or road.CrossSectionKey:ToString() ~= actor.m_CrossSectionKey:ToString() then
            local function sample(p)
                return p and {s = p.S, t = p.T, x = p.Point.X, y = p.Point.Y} or nil
            end
            mismatch = {field = "geometry_or_template", road_id = tostring(id),
                start_cm = {x = first.BP.Pos.X, y = first.BP.Pos.Y}, end_cm = {x = last.EP.Pos.X, y = last.EP.Pos.Y},
                es_cm = last.ES, left_start = sample(left_start), left_end = sample(left_end),
                right_start = sample(right_start), right_end = sample(right_end),
                core_key = road.CrossSectionKey:ToString(), actor_key = actor.m_CrossSectionKey:ToString()}
            return true
        end
        matched[id] = true
    end)
    if mismatch then fail("E_GAME_STATE", "重载后道路编号、几何或模板读回不一致", mismatch) end
    for id in pairs(actors) do
        if not matched[id] then fail("E_GAME_STATE", "重载后可见道路缺少核心线形") end
    end
end

local function verify_reloaded_core(builder, actors)
    local ok, err = pcall(compare_reloaded_core, builder, actors)
    if ok then return end
    if type(err) == "table" then error(err, 0) end
    fail("E_GAME_STATE", "无法交叉读回重载后的道路核心或几何")
end

function M.operation_readback(pawn, include_slots, reload_id)
    local world = pawn:GetWorld()
    local editor = M.editor_in_world(world)
    local actors = actor_index(nil, world)
    local rows, incomplete = {}, nil
    editor.m_Core.Map_Road:ForEach(function(_, entry)
        local road = entry:get()
        local id = road.RoadId
        local actor = actors[id]
        if not actor or road.CrossSectionKey:ToString() ~= actor.m_CrossSectionKey:ToString() then
            incomplete = {road_id = tostring(id), actor_present = actor ~= nil}
            return true
        end
        local first, last
        road.Geometries:ForEach(function(_, geometry)
            local g = geometry:get()
            first = first or {x = g.BP.Pos.X * 0.01, y = g.BP.Pos.Y * 0.01}
            last = {x = g.EP.Pos.X * 0.01, y = g.EP.Pos.Y * 0.01, station = g.ES * 0.01}
        end)
        if not last then incomplete = {road_id = tostring(id), geometry_count = 0}; return true end
        rows[#rows + 1] = {road_id = tostring(id), template_key = actor.m_CrossSectionKey:ToString(),
            length_m = last.station, start_m = first, end_m = {x = last.x, y = last.y}}
        actors[id] = nil
    end)
    if incomplete then fail("E_GAME_STATE", "道路核心与可见道路尚未同步", incomplete) end
    if next(actors) then fail("E_GAME_STATE", "可见道路缺少核心读回") end
    table.sort(rows, function(a, b) return tonumber(a.road_id) < tonumber(b.road_id) end)
    local result = {level = pawn:GetFullName():match("/Game/[%w_/%-]+"), world = tostring(world:GetAddress()),
        roads = rows, selected_key = selected_keys(editor).selected_key, edit_road_id = editor:GetEditRoadId()}
    if include_slots then
        local archive = FindFirstOf("DSGameInstanceSubsystem")
        local level_id = world_level(world):GetGameLevel()
        result.slots = {}
        for slot = 0, 6 do
            local item = archive:GetGameArchive(false, level_id, slot)
            if not live(item) then fail("E_GAME_STATE", "无法读回手动存档槽") end
            if item.bValid then
                result.slots[#result.slots + 1] = {slot = slot + 1, name = item.ArchiveName:ToString()}
            end
        end
    end
    if reload_id then
        result.reload_status = "unknown"
        if last_reload and last_reload.id == reload_id then
            local verified = pcall(M.verify_reload, last_reload, pawn, result)
            if verified then result.reload_status = "verified" end
        end
    end
    return result
end

local function active_editor(state, verify)
    local pawn = state.current_pawn()
    if not same_object(pawn, state.pawn) or not same_object(pawn:GetWorld(), state.world) then return false end
    local editor, count = M.editor_in_world(state.world)
    if not same_object(editor, state.builder) or not same_object(world_level(state.world), state.level) then return false end
    verify_selection(state.level, editor, state.world)
    if verify and count > 1 then verify_reloaded_core(editor, actor_index(state.map, state.world)) end
    return true
end

-- FDateTime has 100 ns ticks. Keep the native int64 as decimal text across
-- the Lua JSON encoder (which otherwise formats numbers with 14 digits).
local function slot_identity(archive, level_id, slot)
    local item = archive:GetGameArchive(false, level_id, slot)
    if not live(item) or item.bValid ~= true or item.bAutoSave ~= false or item.GameLevel ~= level_id
        or item.SlotIndex ~= slot or math.type(item.SaveTime.Ticks) ~= "integer" or item.SaveTime.Ticks <= 0 then
        fail("E_GAME_STATE", "手动存档槽身份无法验证")
    end
    local name, path = item.ArchiveName:ToString(), item.FilePath:ToString()
    if name == "" or path == "" then fail("E_GAME_STATE", "手动存档信息不完整") end
    if math.type(item.GameTime) ~= "integer" then fail("E_GAME_STATE", "存档游戏时间不可读") end
    return {name = name, path = path, ticks = tostring(item.SaveTime.Ticks), game_time = tostring(item.GameTime)}, item
end

local function match_slot(cp, level)
    if level:GetGameLevel() ~= cp.level_id then fail("E_GAME_STATE", "检查点关卡已变化") end
    local archive = FindFirstOf("DSGameInstanceSubsystem")
    if not live(archive) or tostring(archive:GetAddress()) ~= cp.archive then fail("E_GAME_STATE", "存档子系统已变化") end
    local current, item = slot_identity(archive, cp.level_id, cp.slot)
    for k, v in pairs(cp.identity) do
        if current[k] ~= v then fail("E_GAME_STATE", "原保存槽已变化") end
    end
    return archive, item
end

function M.verify_reload(state, pawn, readback)
    local cp = state.checkpoint
    local world = pawn:GetWorld()
    if readback.level ~= cp.map then fail("E_GAME_STATE", "检查点地图不匹配") end
    local level = world_level(world)
    match_slot(cp, level)
    local editor = M.editor_in_world(world)
    if tostring(editor:GetAddress()) == state.old_editor then fail("E_GAME_STATE", "尚未观察到活动编辑器重建") end
    -- The native loader owns m_LoadedGame and can retire it before the new
    -- editor has settled. Verify the trusted slot and the rebuilt editor's
    -- committed state without dereferencing that transient object.
    if #readback.roads ~= #cp.roads then fail("E_GAME_STATE", "重载后道路集合未匹配") end
    for i, r in ipairs(readback.roads) do
        local s = cp.roads[i]
        if r.road_id ~= s.road_id or r.template_key ~= s.template_key or math.abs(r.length_m - s.length_m) > 0.001
            or math.abs(r.start_m.x - s.start_m.x) > 0.001 or math.abs(r.start_m.y - s.start_m.y) > 0.001
            or math.abs(r.end_m.x - s.end_m.x) > 0.001 or math.abs(r.end_m.y - s.end_m.y) > 0.001 then
            fail("E_GAME_STATE", "重载后道路几何或模板未匹配")
        end
    end
    verify_selection(level, editor, world)
    verify_reloaded_core(editor, actor_index(cp.map, world))
    require_editor_idle(editor, "reload", world)
    if last_reload and last_reload.id == state.id then
        last_reload.verified_context = tostring(world:GetAddress()) .. "/" .. tostring(editor:GetAddress())
    end
    return level, editor
end

function M.checkpoint_origin(context)
    if last_reload and last_reload.verified_context == context then
        return {save_id = last_reload.save_id, reload_id = last_reload.id}
    end
end

local function advance_reload(state, api)
    if state.phase == "load" then
        if not active_editor(state, true) then fail("E_GAME_STATE", "读档前活动编辑器已变化") end
        require_editor_idle(state.builder, "reload", state.world)
        local archive, item = match_slot(state.checkpoint, state.level)
        state.phase = "verify_load"
        state.load_attempted = true
        last_edit = nil
        last_reload = {id = state.id, save_id = state.save_id, checkpoint = state.checkpoint, old_editor = state.old_editor, pending = true}
        local accepted = archive:LoadGameArchive(item)
        if accepted ~= true then
            if accepted == false then last_reload = nil end
            fail("E_GAME_STATE", "原生读档未确认接受请求")
        end
        state.next_verify = api.clock() + 500
        return
    end
    -- Map/pawn/editor can disappear or coexist briefly during the native load.
    -- Only readbacks are polled. A timeout never re-enters the load phase.
    local now = api.clock()
    if now < state.next_verify then return end
    state.next_verify = now + 500
    local ok, level, editor, readback = pcall(function()
        local pawn = api.current_pawn()
        if not live(pawn) then fail("E_GAME_STATE", "尚未观察到活动建造角色") end
        local read = M.operation_readback(pawn, false)
        local l, e = M.verify_reload(state, pawn, read)
        return l, e, read
    end)
    if not ok then state.last_check = type(level) == "table" and level.message or tostring(level); return end
    if level.m_OperationTypeFirst ~= 8 then
        if not state.open_requested then
            state.open_requested = true
            level:SetOperationTypeFirst(8) -- RoadNetWork_03, the design toolbar
        end
        return
    end
    if editor:GetOperateType() == 0 then
        if not state.edit_requested then
            state.edit_requested = true
            editor:SetOperateType(1) -- EditGeo
        end
        return
    end
    last_reload.pending = false
    local ids = {}
    for _, r in ipairs(readback.roads) do ids[#ids + 1] = r.road_id end
    return {reloaded = true, save_operation_id = state.save_id, level = readback.level, world = readback.world,
        previous_world = state.old_world, previous_editor = state.old_editor, editor = tostring(editor:GetAddress()),
        slot = state.checkpoint.slot + 1, name = state.checkpoint.identity.name, road_ids = ids}
end

local function apply_roads(state)
    if not active_editor(state) then fail("E_GAME_STATE", "横断面操作期间关卡或编辑器已切换") end
    local actors = actor_index(state.map, state.world)
    local actor, road = actors[state.id], core_road(state.builder, state.id)
    if not actor or not road or not state.builder:HasRoad(state.id) or #road.Geometries == 0 then
        fail("E_NOT_FOUND", "未找到已提交的整条目标道路")
    end
    if state.stamps then check_scope(state, actors, state.id) end
    return actors, actor, road
end

-- The native confirmation callback may also update related IDs. Unknown
-- relationships permit validation only: the scoped prompt must take Cancel.
local function isolation_blocker(state, actors, target)
    local id, core = state.id, state.builder.m_Core
    local scope = {road_id = id, actor_ids = {}, core_ids = {}, left_id = target.m_LeftRoadID,
        predecessor_id = target.m_PredecessorRoadIds, successor_id = target.m_SuccessorRoadIds}
    local committed = {}
    for n in pairs(actors) do scope.actor_ids[#scope.actor_ids + 1] = n end
    core.Map_Road:ForEach(function(_, v)
        local n = v:get().RoadId
        scope.core_ids[#scope.core_ids + 1] = n
        committed[n] = true
    end)
    table.sort(scope.actor_ids)
    table.sort(scope.core_ids)
    local solo = #scope.core_ids == 1 and scope.core_ids[1] == id and #scope.actor_ids == 1 and scope.actor_ids[1] == id
    local left = scope.left_id
    local function own(ref) return type(ref) == "number" and ref >= 0 and (ref == id or ref == left) end
    local function block(field, owner, ref, count)
        scope.field, scope.owner_id, scope.reference_id, scope.count = field, owner, ref, count
        return scope
    end
    if left >= 0 and left ~= id and committed[left] then return block("m_LeftRoadID", id, left) end
    -- Actor links can refer to the other baked carriageway even when its actor
    -- ID is -1. Accept only a side ID found on this same actor's OpenDRIVE road.
    local sides = {}
    if solo then
        -- In an unbaked actor a reciprocal pair can refer to the same synthetic
        -- carriageway. A real core road, a second actor, or a manager reference
        -- to that ID prevents taking this exemption.
        local reciprocal = scope.predecessor_id
        if reciprocal >= 0 and reciprocal == scope.successor_id and not committed[reciprocal]
            and not state.builder:HasRoad(reciprocal) then sides[reciprocal] = true end
        for _, xml in ipairs({target.m_strOpenDRIVE_Right, target.m_strOpenDRIVE_Left}) do
            local raw = xml:ToString()
            local row = raw:match("<road%s+([^>]+)>")
            local side = row and tonumber((" " .. row):match([=[%s+id%s*=%s*["'](%d+)["']]=]))
            if side and not raw:match("<road%s+[^>]+>.-<road%s+") and not committed[side]
                and not state.builder:HasRoad(side) then sides[side] = true end
        end
    end
    for n, actor in pairs(actors) do
        if n ~= id and own(actor.m_LeftRoadID) then return block("m_LeftRoadID", n, actor.m_LeftRoadID) end
        for _, field in ipairs({"m_PredecessorRoadIds", "m_SuccessorRoadIds"}) do
            local ref = actor[field]
            if ref >= 0 and ((n == id and not own(ref) and not sides[ref]) or (n ~= id and own(ref))) then
                return block(field, n, ref)
            end
        end
    end
    local denied
    local function check_ref(field, owner, ref)
        if ref >= 0 and ((own(owner) and not own(ref)) or (not own(owner) and own(ref))) then
            denied = denied or block(field, owner, ref)
        end
    end
    core.Map_Road:ForEach(function(_, entry)
        local road = entry:get()
        for _, name in ipairs({"RampOut_RoadId", "RampIn_RoadId"}) do
            check_ref("PrimaryData." .. name, road.RoadId, road.PrimaryData[name])
        end
        for _, name in ipairs({"ExitDock", "EntryDock"}) do
            local dock = road.AlignmentIntent[name]
            if dock.bEnabled then check_ref("AlignmentIntent." .. name .. ".HostRoadId", road.RoadId, dock.HostRoadId) end
        end
        for _, name in ipairs({"KnotSpans", "SelfOverlaps"}) do
            road[name]:ForEach(function(_, value)
                local span = value:get()
                check_ref(name .. ".SourceRoadId", road.RoadId, span.SourceRoadId)
                check_ref(name .. ".Overlapping_RoadId", road.RoadId, span.Overlapping_RoadId)
            end)
        end
    end)
    if denied then return denied end
    for main, ramps in pairs(M.connections(state.map, false, state.world, state.builder)) do
        for _, ramp in ipairs(ramps) do
            if main == tostring(id) or ramp.ramp_road_id == tostring(id) then
                return block("BaseRampObject.m_ConnetData", tonumber(main), tonumber(ramp.ramp_road_id), #ramps)
            end
        end
    end

    -- A map entry is not necessarily a relationship. A single committed road
    -- can have empty per-road buckets and default endpoints pointing to itself.
    local lists = { ["OverlapManager.Map_Passing"] = "OverlapIds",
        ["JunctionManager.Map_RoadPassing"] = "PassingJunctionIds",
        ["ForbidAreaManager.Map_Passing"] = "AreaGuids", ["ForbidAreaManager.Map_ForbidArea"] = "RoadIds" }
    for manager, fields in pairs(manager_fields) do
        for _, name in ipairs(fields) do
            local field, count = manager .. "." .. name, 0
            core[manager][name]:ForEach(function(k, v)
                count = count + 1
                if denied then return end
                local raw_key = type(k) == "userdata" and k:get() or k
                local owner = type(raw_key) == "number" and raw_key or nil
                if (name == "Map_ConnectRoads" or name == "Map_Ramps" or name == "Map_Separates") and not owner then
                    denied = block(field .. ".key")
                    return
                end
                if not solo or (name:sub(1,4) == "Map_" and owner and not own(owner)
                    and (lists[field] or name == "Map_ConnectRoads" or name == "Map_Ramps" or name == "Map_Separates")) then
                    denied = block(field, owner)
                    return
                end
                local list = lists[field]
                if list then
                    local n = #v:get()[list]
                    if n > 0 then denied = block(field .. "." .. list, owner, nil, n) end
                elseif name == "Map_ConnectRoads" then
                    for _, edge in ipairs({"HeadConnect", "TailConnect"}) do
                        local link = v:get()[edge]
                        for _, key in ipairs({"PredecessorDualId", "SuccessorDualId", "ConnectRoadId"}) do
                            check_ref(field .. "." .. edge .. "." .. key, owner, link[key])
                        end
                    end
                elseif name == "Map_Ramps" then
                    local row = v:get()
                    if #row.Ramps > 0 then denied = block(field .. ".Ramps", owner, nil, #row.Ramps); return end
                    for _, edge in ipairs({"RampOut", "RampIn"}) do
                        for _, key in ipairs({"MainRoadId", "RampRoadId"}) do
                            check_ref(field .. "." .. edge .. "." .. key, owner, row[edge][key])
                        end
                    end
                elseif name == "Map_Separates" then
                    local row = v:get()
                    if #row.Head + #row.Tail > 0 then denied = block(field, owner, nil, #row.Head + #row.Tail); return end
                    check_ref(field .. ".MainRoadId_Head", owner, row.MainRoadId_Head)
                    check_ref(field .. ".MainRoadId_Tail", owner, row.MainRoadId_Tail)
                else
                    -- Includes all pending manager queues, junctions and overlaps.
                    denied = block(field, owner)
                end
            end)
            if denied then denied.manager_entries = count; return denied end
        end
    end
end

local function apply_baseline(state, prepared, dialog)
    local b, id = state.builder, state.id
    local actors, actor, road = apply_roads(state)
    require_editor_idle(b, state.phase, state.world, id, dialog)
    local expected_id = prepared and id or state.original_id
    local expected_geo = prepared and state.geo or state.original_geo
    if b:GetOperateType() ~= state.mode or b:GetEditRoadId() ~= expected_id or b:GetEditGeoIndex() ~= expected_geo
        or road_stamp(b, actor, id) ~= state.original_stamp or native_key(b, id) ~= state.before.template_key then
        fail("E_GAME_STATE", "横断面操作的原生选区或目标已改变")
    end
    return actors, actor, road
end

local function begin_apply(p, pawn, map, world, level, builder, api)
    if type(p.template_key) ~= "string" or p.template_key == "" then fail("E_BAD_PARAMS", "需要有效模板键") end
    local id = tonumber(p.road_id)
    if not id or id < 0 or tostring(id) ~= p.road_id then fail("E_NOT_FOUND", "道路编号不存在") end
    if not api.scoped_operation then fail("E_GAME_STATE", "当前桥接未提供横断面确认回调") end
    require_editor_idle(builder, "preflight", world, id)
    local state = {phase = p.backup == "slot" and "save_ready" or "editor", method = "cross_section.apply", id = id, key = p.template_key,
        pawn = pawn, map = map, world = world, builder = builder, level = level, current_pawn = api.current_pawn,
        original_id = builder:GetEditRoadId(), original_geo = builder:GetEditGeoIndex(), mode = builder:GetOperateType(),
        ready = api.clock() + 3000}
    local actors, actor, road = apply_roads(state)
    state.geo = state.original_id == id and state.original_geo or 0
    if state.original_id ~= -1 and (state.original_id ~= id or state.mode ~= 1 or state.geo < 0 or state.geo >= #road.Geometries) then
        fail("E_GAME_STATE", "已选中的原生编辑目标无法用于整路操作")
    end
    state.before = M.read_section(pawn, p.road_id)
    if native_key(builder, id) ~= state.before.template_key or road.CrossSectionKey:ToString() ~= state.before.template_key then
        fail("E_GAME_STATE", "原生核心与道路对象模板不同步")
    end
    state.original_stamp = road_stamp(builder, actor, id)
    state.stamps = capture_stamps(builder, actors, id)
    if p.dry_run then return {dry_run = true, ready = true} end
    return state
end

local function apply_readback(state, api)
    local b, id = state.builder, state.id
    local actors, actor, road = apply_roads(state)
    local section = M.read_section(state.pawn, tostring(id))
    local key = native_key(b, id)
    local flags = {}
    b:GetRoadsNeedSync(id, flags)
    if state.confirmed and key == state.key and road.CrossSectionKey:ToString() == key and #flags > 0 and not state.pushed then
        if b:GetEditRoadId() ~= id or b:GetEditGeoIndex() ~= state.geo or b:IsDragging() or dialog_in_view()
            then fail("E_GAME_STATE", "横断面提交选区已变化") end
        local blocker = isolation_blocker(state, actors, actor)
        if blocker then fail("E_GAME_STATE", "横断面提交范围已变化", {scope = blocker}) end
        local sync = {}
        for _, item in ipairs(flags) do
            local flag = item:get()
            if flag.X ~= id then fail("E_GAME_STATE", "横断面同步涉及其他道路") end
            sync[#sync+1] = {X = flag.X, Y = flag.Y}
        end
        if not b:IsCanPushRoads() and api.clock() >= state.ready then
            fail("E_GAME_STATE", "原生编辑器尚不能提交此道路的横断面")
        end
        if b:IsCanPushRoads() then
            state.pushed = true
            b:SubmitDualRoads(sync)
        end
        return
    end
    if #flags == 0 and key == state.key and road.CrossSectionKey:ToString() == key and section.template_key == key
        and #section.lanes > 0 and (state.confirmed or state.before.template_key == key) then
        local record = api.capture_road(actor, M.class_name(actor.m_eRoadCustomType),
            M.connections(state.map, false, state.world, b)[tostring(id)], b)
        if state.history and state.confirmed then state.record = {id = id, stamp = road_stamp(b, actor, id)} end
        return {road_id = tostring(id), template_key = key, previous_key = state.before.template_key,
            road = record, cross_section = section, backup = state.backup_name}
    end
    if state.denied then fail("E_GAME_STATE", "确认已取消，无法证明变更仅影响目标道路", {scope = state.denied}) end
    if api.clock() >= state.ready then
        if #flags == 0 and road_stamp(b, actor, id) == state.original_stamp and key == state.before.template_key then
            not_applied(state.before, section)
        end
        fail("E_GAME_STATE", "目标道路的原生核心和道路对象未完成横断面读回",
            {before = state.before, after = section, native_key = key, pending_sync = #flags})
    end
end

local function advance_apply(state, api)
    if state.phase == "apply_readback" then return apply_readback(state, api) end
    if state.phase == "backup" then return end
    apply_baseline(state, false)
    if state.phase ~= "editor" then return end
    state.phase, state.ready = "apply_readback", api.clock() + 5000
    if state.before.template_key == state.key then return apply_readback(state, api) end
    local b = state.builder
    state.history = history_start(b, state.map, state.id)
    if state.original_id == -1 then
        state.prepared = true
        b.m_Core.EditGeoIndex = state.geo
        b.m_Core.EditRoadId = state.id
    end
    api.scoped_operation(state.id, function(record)
        local box = dialog_in_view()
        if box then
            -- WP4 cancels even if a reflected read throws. Preserve the precise
            -- reason for the caller before returning the confirmation decision.
            local ok, blocker = pcall(function()
                local actors, actor = apply_baseline(state, true, box)
                if not record or record.ok_cancel ~= true or (record.message and record.message ~= "是否切换横断面")
                    or (record.title and record.title ~= "切换横断面") then
                    return {field = "confirmation", road_id = state.id}
                end
                return isolation_blocker(state, actors, actor)
            end)
            if not ok then blocker = {road_id = state.id, field = "confirmation_readback",
                detail = type(blocker) == "table" and blocker.message or tostring(blocker)} end
            state.denied = blocker
            state.confirmed = blocker == nil
            state.did_submit = state.confirmed
            return state.confirmed
        end
        apply_baseline(state, true)
        return true
    end, dialog_in_view, function()
        b:OnCrossSectionKeyChanged(state.key)
    end)
end

function M.begin(job, pawn, api)
    local p, method = job.params, job.method
    local map = pawn:GetFullName():match("/Game/[%w_/%-]+")
    if not api.level_supported(map) then
        fail("E_GAME_STATE", "桥接未适配当前关卡的写入操作")
    end
    local selecting = method == "cross_section.select" or method == "cross_section.apply"
    local world = pawn:GetWorld()
    if not live(world) then fail("E_GAME_STATE", "当前没有建造关卡") end
    local level = world_level(world)
    local builder, count = M.editor_in_world(world)
    verify_selection(level, builder, world)
    if count > 1 then verify_reloaded_core(builder, actor_index(map, world)) end
    if last_reload and last_reload.pending then
        -- A timed-out native load may outlive the pipe job. Wait for a stable
        -- new editor before any further write, even if the player has since
        -- changed a road and the original checkpoint no longer matches.
        if tostring(builder:GetAddress()) == last_reload.old_editor then
            fail("E_GAME_STATE", "上一读档请求尚未观察到新的活动编辑器")
        end
        verify_reloaded_core(builder, actor_index(map, world))
        require_editor_idle(builder, "reload", world)
        if not last_reload.verified_context then
            M.operation_readback(pawn, false, last_reload.id)
        end
        last_reload.pending = false
    end
    local needs_slot = method == "game.save" or p.backup == "slot"
    if p.backup ~= nil and p.backup ~= "slot" and p.backup ~= "none" then
        fail("E_BAD_PARAMS", "未知备份方式")
    end
    if needs_slot and p.dry_run then available_save(level) end
    local phase = needs_slot and "save_ready" or "editor"
    if selecting then
        local found = false
        for _, entry in ipairs(native_templates()) do
            local row = type(entry) == "userdata" and entry:get() or entry
            if row.TypeCode:ToString() == p.template_key then found = true; break end
        end
        if not found then fail("E_NOT_FOUND", "未找到请求的原生横断面模板") end
        if method == "cross_section.apply" then return begin_apply(p, pawn, map, world, level, builder, api) end
        require_editor_idle(builder, "preflight", world)
        if p.dry_run then return {dry_run = true, ready = true} end
        return {phase = phase, method = method, level = level, builder = builder, world = world,
            pawn = pawn, map = map, current_pawn = api.current_pawn,
            key = p.template_key, before = selected_keys(builder), ready = api.clock() + 3000}
    end
    local editor = require_editor_idle(builder, "preflight", world)
    if method == "game.reload_checkpoint" then
        if p.checkpoint.map ~= map then fail("E_GAME_STATE", "检查点属于其他地图") end
        return {method = method, phase = "load", checkpoint = p.checkpoint, save_id = p.save_operation_id,
            id = p.reload_id, builder = builder, world = world, level = level, map = map, pawn = pawn,
            old_editor = tostring(builder:GetAddress()), old_world = tostring(world:GetAddress()), current_pawn = api.current_pawn}
    end
    if method == "game.save" then
        if p.dry_run then
            return {dry_run = true, ready = true}
        end
        return {phase = "save_ready", method = method, level = level, pawn = pawn, builder = builder,
            world = world, map = map, capture_checkpoint = p.capture_checkpoint, current_pawn = api.current_pawn, ready = api.clock() + 3000}
    end
    local branch = method == "road.diverge" or method == "road.merge"
    local uses_pointer = method == "road.create" or branch
    if uses_pointer and not api.foreground() then fail("E_GAME_STATE", "游戏窗口需要保持前台") end
    local before = actor_index(map, world)
    local undo = method == "edit.undo" and last_edit or nil
    if uses_pointer and (level.m_OperationTypeFirst ~= 8 or editor.operation_mode == 0) then
        editor.level_operation_type = level.m_OperationTypeFirst
        fail("E_GAME_STATE", "请先在游戏道路面板选择一个模板，初始化原生编辑器", editor)
    end
    if method == "edit.undo" then
        if not undo then fail("E_NOT_FOUND", "没有可撤销的桥接操作") end
        if not live(undo.builder) or undo.builder:GetAddress() ~= builder:GetAddress() or
            undo.pawn ~= pawn:GetFullName() or
            road_stamp(builder, before[undo.id], undo.id) ~= undo.stamp then
            fail("E_GAME_STATE", "当前道路状态没有可撤销的桥接操作")
        end
        p = {parent = undo.id}
    end
    local extension = p.extend_road_id ~= nil
    if extension or branch or method == "road.delete" then
        local id = extension and p.extend_road_id or p.road_id
        if type(id) ~= "string" then fail("E_BAD_PARAMS", "道路编号无效") end
        p.parent = tonumber(id)
        if not p.parent or tostring(p.parent) ~= id or not live(before[p.parent]) then
            fail("E_NOT_FOUND", "道路不存在")
        end
    end
    local use_native = undo and owns_step(builder, map, undo.id, undo.history)
    if undo and not use_native and not undo.can_remove then
        fail("E_GAME_STATE", "原生撤销栈未覆盖该操作")
    end
    local deleting = method == "road.delete" or (undo and not use_native)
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
        return {dry_run = true, ready = true}
    end
    local parent_before
    if branch then
        local main = before[p.parent]
        parent_before = {geometry = road_stamp(builder, main, p.parent, true), lanes = section_stamp(main),
            connections = connection_stamp(map, p.parent, world, builder), sections = lane_section_count(main)}
    end
    local profile
    if deleting then
        if not api.remove_element then fail("E_GAME_STATE", "桥接未适配当前删除确认回调") end
        check_ramp_parent(undo, builder, map, before)
        delete_target(builder, map, before[p.parent], p.parent, undo and undo.main)
    elseif not undo then
        profile = template(p.template_key, p.road_class or M.class_name(p.native_class), p.design_speed_kmh, p.ramp_lanes)
        if extension then extension_base(builder, map, before[p.parent], p, profile, api) end
    end
    return {phase = phase, ready = api.clock() + 3000,
        method = method, params = p, pawn = pawn, map = map, level = level, builder = builder,
        world = world, current_pawn = api.current_pawn,
        before = before, stamps = capture_stamps(builder, before), uses_pointer = uses_pointer, branch = branch, extension = extension, profile = profile,
        deleting = deleting, undo = undo, native_undo = use_native, parent_before = parent_before,
        index = 1}
end

local function ramp_removal_observed(state, actors)
    local undo = state.undo
    if not undo or not undo.main then return end
    if live(actors[undo.id]) or state.builder:HasRoad(undo.id) then
        state.ramp_receipt = nil
    elseif not state.ramp_receipt then
        state.ramp_receipt = {effect = "partial", operation = undo.operation, backup = state.backup_name,
            main_road_id = tostring(undo.main), ramp_road_id = tostring(undo.id), restoration = {ramp_removed = true}}
    end
    return state.ramp_receipt ~= nil
end

local function verify_removal(state, api)
    local b, id, map = state.builder, state.params.parent, state.map
    local after = actor_index(map, state.world)
    local undo = state.undo
    ramp_removal_observed(state, after)
    check_scope(state, after, id, undo and undo.main)
    if b:HasRoad(id) or live(after[id]) then
        if api.clock() < state.ready then return end
        fail("E_GAME_STATE", "删除后仍能读到原生道路", {road_id = tostring(id), present_after = true})
    end
    for other in pairs(state.before) do
        if other ~= id and not live(after[other]) then
            fail("E_GAME_STATE", "删除后缺少未请求的道路")
        end
    end
    if undo and undo.main then
        state.phase = "ramp_readback"
        state.ready = api.clock() + 5500
        return
    end
    if undo then return {operation = undo.operation, backup = state.backup_name} end
    if state.history then state.record = {id = id} end
    return {ok = true, backup = state.backup_name}
end

local function clear_delete_selection(state)
    local b = state.builder
    if live(b) and live(state.pawn) and state.pawn:IsLocallyControlled() and
        b:GetEditRoadId() == state.params.parent and not b.m_CreateParams.bFirst_Click and not dialog_in_view() then
        b:CancelOperate()
    end
end

local function remove_road(state, api)
    local b, id, map = state.builder, state.params.parent, state.map
    local target = delete_target(b, map, actor_index(map, state.world)[id], id, state.undo and state.undo.main)
    local remaining = #target.Geometries
    local initial_count = remaining
    b:SetOperateType(1)
    if b:GetOperateType() ~= 1 then fail("E_GAME_STATE", "未进入原生道路线形编辑模式") end
    while remaining > 0 do
        b.m_Core.EditRoadId = id
        b.m_Core.EditGeoIndex = 0
        if b:GetEditRoadId() ~= id or b:GetEditGeoIndex() ~= 0 or not b:HasRoad(id) then
            fail("E_GAME_STATE", "原生删除选区与请求目标不符")
        end
        state.did_submit = true
        api.remove_element(b, id, dialog_in_view)
        local actors = actor_index(map, state.world)
        ramp_removal_observed(state, actors)
        check_scope(state, actors, id, state.undo and state.undo.main)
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
        local actor = actor_index(map, state.world)[main]
        if not live(actor) or not b:HasRoad(main) then fail("E_GAME_STATE", "无法更新匝道主线") end
        local flags = {}
        b:GetRoadsNeedSync(main, flags)
        local sync = {}
        for _, item in ipairs(flags) do
            local value = item:get()
            if value.X ~= main then fail("E_GAME_STATE", "撤销需要更新请求范围外的道路") end
            sync[#sync+1] = {X = value.X, Y = value.Y}
        end
        if #sync > 0 then b:SubmitDualRoads(sync) end
    end
    clear_delete_selection(state)
    state.phase, state.ready = "delete_readback", api.clock() + 5500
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
    local actor = actor_index(state.map, state.world)[p.parent]
    state.extension_base = extension_base(b, state.map, actor, p, state.profile, api)
    state.has_started = true
    b:SetOperateType(1)
    b.m_Core.EditRoadId, b.m_Core.EditGeoIndex = p.parent, 0
    if not b:CanOperate(5) then fail("E_GAME_STATE", "原生编辑器禁止该道路末端接续") end
    b:SetOperateType(5)
    mouse(state.pawn, p.points[2], api)
    state.ready, state.phase = api.clock() + 240, "extend_click"
end

local function commit_extension(state, api)
    local p, b = state.params, state.builder
    if b:GetEditRoadId() ~= p.parent then fail("E_GAME_STATE", "原生接续目标已变化") end
    local preview = history_start(b, state.map, p.parent)
    b:ConsecutiveGeo(true, false, true)
    if preview then
        preview.after, preview.visible_after = solo_core(b.m_Core, p.parent), solo_actor(state.map, p.parent, state.world)
        if preview.after and preview.visible_after and owns_step(b, state.map, p.parent, preview) then
            state.preview_history = preview
        end
    end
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
    submit(state, p.parent)
    state.extension_length, state.ready, state.phase = expected, api.clock() + 5500, "extend_readback"
end

local function ramp_readback(state, current, actor, api)
    local receipt = state.ramp_receipt
    local parent, id = state.params.parent, state.preview_id
    local matches = {}
    for main, ramps in pairs(M.connections(state.map, true, state.world, state.builder)) do
        for _, connection in ipairs(ramps) do
            if connection.ramp_road_id == receipt.ramp_road_id then
                connection.main_road_id = main
                matches[#matches + 1] = connection
            end
        end
    end
    receipt.observed_connections = matches
    local link = #matches == 1 and matches[1]
    receipt.main_road_id = link and link.main_road_id or nil
    receipt.native_station_m = link and link.native_station_m or nil
    if #matches == 0 then receipt.connection_status = "missing"
    elseif #matches > 1 then receipt.connection_status = "ambiguous"
    elseif link.main_road_id ~= tostring(parent) then receipt.connection_status = "different_parent"
    elseif link.direction == "unknown" then receipt.connection_status = "direction_unverified"
    elseif link.direction ~= receipt.requested_direction then receipt.connection_status = "opposite_direction"
    elseif link.native_station_m == nil then receipt.connection_status = "station_unverified"
    elseif link.side ~= state.params.side then receipt.connection_status = "side_unverified"
    else receipt.connection_status = "verified" end

    local affected, seen = {receipt.ramp_road_id}, {[receipt.ramp_road_id] = true}
    for _, observed in ipairs(matches) do
        if current[tonumber(observed.main_road_id)] and not seen[observed.main_road_id] then
            affected[#affected + 1] = observed.main_road_id
            seen[observed.main_road_id] = true
        end
    end
    receipt.affected_road_ids = affected
    if receipt.connection_status ~= "verified" and api.clock() < state.ready then return end
    if link and link.main_road_id == tostring(parent) then
        state.record = {id = id, stamp = road_stamp(state.builder, actor, id),
            main = parent, parent_before = state.parent_before,
            parent_after = road_stamp(state.builder, current[parent], parent),
            connections_after = connection_stamp(state.map, parent, state.world, state.builder)}
    end
    if receipt.connection_status == "verified" then receipt.effect = "applied" end
    return receipt
end

local function created_readback(state, api)
    local map, p, builder, created = state.map, state.params, state.builder, state.preview_id
    local current = actor_index(map, state.world)
    local actor = current[created]
    if state.branch and live(actor) and not state.before[created] then
        -- Positive evidence of a write survives a later scope, connection or cleanup failure.
        state.ramp_receipt = {effect = "partial", backup = state.backup_name, ramp_road_id = tostring(created),
            requested_main_road_id = tostring(p.parent), requested_direction = state.method == "road.merge" and "entry" or "exit",
            affected_road_ids = {tostring(created)}, connection_status = "unverified",
            connection_coverage = "live_native_objects"}
    end
    check_scope(state, current, created, p.parent)
    if not live(actor) or actor.m_CrossSectionKey:ToString() ~= state.profile.key or
        (p.parent and not live(current[p.parent])) then
        if api.clock() >= state.ready then
            fail("E_GAME_STATE", "提交后未读回目标道路、主线或模板", {road_id = tostring(created), present = live(actor) == true})
        end
        return
    end
    local info = {backup = state.backup_name}
    if state.branch then
        return ramp_readback(state, current, actor, api)
    end
    info.road_id = tostring(created)
    if state.grade then
        state.phase = "grade_readback"
        state.ready = api.clock() + 5500
        state.grade_id, state.grade_result = created, info
        return
    end
    state.record = {id = created, stamp = road_stamp(builder, actor, created)}
    return info
end

local function road_ids(stamps)
    local ids = {}
    for id in pairs(stamps) do ids[#ids+1] = tostring(id) end
    table.sort(ids)
    return ids
end

local function unchanged_preview(state)
    -- check_scope independently reads the core and live actors, including the parent.
    local actors = actor_index(state.map, state.world)
    local after_stamps = check_scope(state, actors)
    local before, after = {road_ids = road_ids(state.stamps)}, {road_ids = road_ids(after_stamps)}
    if state.branch then
        local id = state.params.parent
        before.main_road_id, after.main_road_id = tostring(id), tostring(id)
        before.ramp_connections = state.parent_before.connections
        after.ramp_connections = connection_stamp(state.map, id, state.world, state.builder)
        before.lane_sections = state.parent_before.sections
        after.lane_sections = lane_section_count(actors[id])
        if before.ramp_connections ~= after.ramp_connections or before.lane_sections ~= after.lane_sections then
            fail("E_GAME_STATE", "未生成道路预览，但主线连接或车道段已变化", {before = before, after = after})
        end
    end
    return before, after
end

local function preview_readback(state, api)
    local p, builder = state.params, state.builder
    local before, profile = state.before, state.profile
    local created
    builder.m_Core.Map_Road:ForEach(function(_, value)
        local road = value:get()
        if not before[road.RoadId] then
            if road.CrossSectionKey:ToString() ~= profile.key then
                fail("E_GAME_STATE", "出现请求模板以外的道路预览", {road_id = tostring(road.RoadId)})
            end
            if created ~= nil then fail("E_GAME_STATE", "出现多个非预期道路预览") end
            created = road.RoadId
        end
    end)
    if created == nil then
        if api.clock() < state.ready then return end
        local pre, post = unchanged_preview(state)
        state.verify_missing_preview = true
        not_applied(pre, post)
    end
    state.preview_id = created
    state.grade = p.elevation_mode == "LinearProfile" and apply_linear_profile(state, created, api)
    submit(state, created, p.parent)
    state.phase, state.ready = "created_readback", api.clock() + 5500
    return created_readback(state, api)
end

function M.advance(state, api)
    if state.method == "game.reload_checkpoint" then return advance_reload(state, api) end
    local before_edit = state.phase == "editor" or state.phase == "save_ready"
    if not active_editor(state, before_edit) then fail("E_GAME_STATE", "操作期间活动关卡或编辑器已切换") end
    if state.method == "cross_section.apply" then
        local phase = state.phase
        local result = advance_apply(state, api)
        if phase ~= "save_ready" and phase ~= "backup" then return result end
    end
    if state.method == "cross_section.select" then
        if state.phase == "select_readback" then
            local after = selected_keys(state.builder)
            if after.selected_key == state.key then
                return {selected_key = after.selected_key, previous_key = state.before.selected_key, backup = state.backup_name}
            end
            if api.clock() >= state.ready then
                fail("E_NOT_APPLIED", "游戏未执行该操作，也没有给出提示", {before = state.before, after = after})
            end
            return
        end
        if state.phase ~= "backup" then
            require_editor_idle(state.builder, state.phase, state.world)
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
    if state.phase == "created_readback" then return created_readback(state, api) end
    if state.phase == "delete_readback" then return verify_removal(state, api) end
    if state.phase == "undo_readback" then
        local h, id = state.undo.history, state.undo.id
        local b = state.builder
        if not live(b) then fail("E_GAME_STATE", "原生撤销期间编辑器已切换") end
        local core, actor = solo_core(b.m_Core, id), solo_actor(state.map, id, state.world)
        if b.m_SnapshotCursor == h.cursor and core == h.before and actor == h.visible_before then
            return {operation = state.undo.operation, backup = state.backup_name}
        end
        if api.clock() >= state.ready then
            local readback = {road_id = tostring(id), cursor = b.m_SnapshotCursor,
                core_restored = core == h.before, actor_restored = actor == h.visible_before}
            if b.m_SnapshotCursor == h.cursor + 1 and core == h.after and actor == h.visible_after then
                not_applied({road_id = tostring(id), cursor = h.cursor + 1}, readback)
            end
            fail("E_GAME_STATE", "原生撤销后的核心或道路对象未恢复", readback)
        end
        return
    end
    if state.phase == "extend_readback" then
        local id = state.params.parent
        local actors = actor_index(state.map, state.world)
        local actor, length = actors[id], nil
        check_scope(state, actors, id)
        if live(actor) and actor.m_CrossSectionKey:ToString() == state.profile.key then
            actor.m_RoadGeomDrawPoints_Right.RoadGeomDrawPoints_L:ForEach(function(_, point) length = point:get().S end)
        end
        if length and math.abs(length - state.extension_length) < 0.01 then
            state.record = {id = id, stamp = road_stamp(state.builder, actor, id)}
            return {road_id = tostring(id), backup = state.backup_name}
        end
        if api.clock() >= state.ready then fail("E_TIMEOUT", "原生道路未读回接续后的长度") end
        return
    end
    if state.phase == "grade_readback" then
        local id = state.grade_id
        local actors = actor_index(state.map, state.world)
        check_scope(state, actors, id)
        local actor = actors[id]
        if live(actor) and linear_profile_applied(actor, state.grade) then
            state.record = {id = id, stamp = road_stamp(state.builder, actor, id)}
            return state.grade_result
        end
        if api.clock() >= state.ready then fail("E_TIMEOUT", "原生道路未读回指定纵坡") end
        return
    end
    if state.phase == "ramp_readback" then
        local actors = actor_index(state.map, state.world)
        local main = actors[state.undo.main]
        local baseline = state.undo.parent_before
        local absent = ramp_removal_observed(state, actors)
        check_scope(state, actors, state.undo.id, state.undo.main)
        local restoration = {
            ramp_removed = absent, lanes = live(main) == true and section_stamp(main) == baseline.lanes,
            sections = live(main) == true and baseline.sections > 0 and lane_section_count(main) == baseline.sections,
            geometry = live(main) == true and baseline.geometry ~= nil and
                road_stamp(state.builder, main, state.undo.main, true) == baseline.geometry,
            connections = live(main) == true and connection_stamp(state.map, state.undo.main, state.world, state.builder) == baseline.connections,
        }
        if absent and state.ramp_receipt then state.ramp_receipt.restoration = restoration end
        if absent and restoration.lanes and restoration.sections and restoration.geometry and restoration.connections then
            state.ramp_receipt.effect = "applied"
            return state.ramp_receipt
        end
        if api.clock() >= state.ready then
            if absent then
                return state.ramp_receipt
            end
            fail("E_GAME_STATE", "再次读到匝道，无法核对撤销结果", {ramp_present = true,
                actor_present = live(actors[state.undo.id]) == true, core_present = state.builder:HasRoad(state.undo.id)})
        end
        return
    end
    if state.phase == "save_ready" then
        if not live(state.level) then fail("E_GAME_STATE", "关卡编辑子系统未就绪") end
        if not state.level:IsCanSave() and api.clock() < state.ready then return end
        -- Selection has already checked its mode, active edit and sync queue above.
        if state.method ~= "cross_section.select" and state.method ~= "cross_section.apply" then
            require_editor_idle(state.builder, "pre_backup", state.world)
        end
        if state.method == "game.save" and state.capture_checkpoint then
            local ok, read = pcall(M.operation_readback, state.pawn, false)
            if ok then state.saved_roads = read.roads end
        end
        state.receipt = begin_save(state.level)
        state.phase = "backup"
        state.ready = api.clock() + 5000
        return
    end
    if state.phase == "backup" then
        local backup = saved(state.receipt)
        if not backup then
            if api.clock() >= state.ready then fail("E_TIMEOUT", "未收到原生存档完成回执") end
            return
        end
        if state.method == "game.save" then
            if state.saved_roads then
                local r = state.receipt
                local ok, identity = pcall(slot_identity, r.archive, r.level_id, r.slot)
                if ok and identity.name == backup.name then
                    backup._checkpoint = {map = state.map, context = tostring(state.world:GetAddress()) .. "/" .. tostring(state.builder:GetAddress()),
                        archive = tostring(r.archive:GetAddress()), level_id = r.level_id,
                        slot = r.slot, identity = identity, roads = state.saved_roads}
                end
            end
            return backup
        end
        state.backup_name = backup.name
        state.phase = "editor"
        return
    end
    local builder = state.builder
    if state.uses_pointer and not api.foreground() then
        fail("E_GAME_STATE", "编辑过程中失去游戏焦点或关卡")
    end
    if state.phase == "preview_readback" then return preview_readback(state, api) end
    if state.phase == "editor" then
        local editor = require_editor_idle(builder, "post_backup", state.world)
        local actors = actor_index(state.map, state.world)
        check_scope(state, actors)
        check_ramp_parent(state.undo, builder, state.map, actors)
        if state.undo and road_stamp(builder, actors[state.undo.id], state.undo.id) ~= state.undo.stamp then
            fail("E_GAME_STATE", "道路在保存期间发生变化")
        end
        if state.native_undo then
            if not owns_step(builder, state.map, state.undo.id, state.undo.history) then
                fail("E_GAME_STATE", "保存期间原生撤销栈已变化")
            end
            state.did_submit = true
            builder:Undo()
            state.phase, state.ready = "undo_readback", api.clock() + 5500
            return
        end
        if not state.undo and not state.branch then
            state.history = history_start(builder, state.map, state.params.parent)
        end
        if state.deleting then return remove_road(state, api) end
        if state.extension then return position_extension(state, api) end
        builder:OnCrossSectionKeyChanged(state.profile.key)
        if builder:GetOperateType() ~= 2 then fail("E_GAME_STATE", "原生建路模式未激活") end
        if editor.first_click then require_editor_idle(builder, "before_input", state.world) end
        state.has_started = true
        state.phase = "position"
    end
    if state.phase == "position" then
        mouse(state.pawn, state.params.points[state.index], api)
        state.ready = api.clock() + 240
        state.phase = "click"
        return
    end
    if api.clock() < state.ready then return end
    if state.phase == "extend_click" then return commit_extension(state, api) end
    local first_before = builder.m_CreateParams.bFirst_Click
    state.has_started = true
    -- Steam's creation gesture runs through the pawn's press and release handlers.
    state.pawn:BroadcastMouseLeftPressed({})
    state.pawn:BroadcastMouseLeftReleased({})
    if state.index == 1 then
        local hit = builder.m_CreateParams
        if first_before == false and hit.bFirst_Click == false then
            local pre, post = unchanged_preview(state)
            pre.first_click, post.first_click = first_before, hit.bFirst_Click
            state.verify_missing_preview = true
            not_applied(pre, post)
        end
        if not hit.bFirst_Click or hit.bCreateRamp ~= state.branch then
            fail("E_GAME_STATE", "原生工具未按请求吸附起点")
        end
    end
    local edited = builder:GetEditRoadId()
    if edited >= 0 then
        if state.before[edited] and edited ~= state.params.parent then
            fail("E_GAME_STATE", "命中请求范围外的既有道路")
        end
        state.preview_id = edited
    end
    state.index = state.index + 1
    if state.index > #state.params.points then
        state.pawn:BroadcastMouseRightPressed({})
        state.pawn:BroadcastMouseRightReleased({})
        state.phase, state.ready = "preview_readback", api.clock() + 1000
        return preview_readback(state, api)
    end
    state.phase = "position"
end

-- The game has already finished the edit. A metadata getter may throw after
-- that point; the caller still needs an identified receipt, without a retry.
function M.finish_observations(state, ok, result, observe)
    if state.method == "game.save" or state.method == "game.reload_checkpoint" then return ok, result end
    local removed = not ok and type(result) == "table" and result.data and result.data.ramp_present == false and state.undo
    if not ok and not removed then return ok, result end
    state.applied = ok
    local read, observations = pcall(observe, state, ok and result or {}, ok and result.readback_error ~= nil)
    if not ok then
        result.data.effect = "partial"
        if read then result.data._observations = observations else result.data.observation_unavailable = true end
        result.data.recovery = "operation_get"
        return false, result
    end
    if read then
        result._observations = observations
        return true, result
    end
    local confirmed = {}
    for _, key in ipairs({"road_id", "main_road_id", "ramp_road_id", "native_station_m", "operation",
            "selected_key", "template_key", "ok", "backup"}) do confirmed[key] = result[key] end
    return false, {code = "E_GAME_STATE", message = "操作已有原生回执，写后观察无法完成",
        data = {effect = "unknown", confirmed = confirmed, submitted = state.did_submit == true,
            observation_unavailable = true, recovery = "operation_get"}}
end

function M.complete(state, ok, details)
    if state.method == "game.reload_checkpoint" then
        if not ok and type(details) == "table" then
            details.data = {load_attempted = state.load_attempted == true, last_check = state.last_check}
        end
        return
    end
    local verified, active = pcall(active_editor, state)
    if ok and (not verified or not active) then
        last_edit = nil
        fail("E_GAME_STATE", "写后活动编辑对象无法核对", {backup = state.backup_name})
    end
    if state.prepared and verified and active then
        local b = state.builder
        if b:GetEditRoadId() == state.id and b:GetEditGeoIndex() == state.geo and not b:IsDragging() and not dialog_in_view() then
            b.m_Core.EditRoadId = state.original_id
            b.m_Core.EditGeoIndex = state.original_geo
            if b:GetEditRoadId() ~= state.original_id or b:GetEditGeoIndex() ~= state.original_geo then
                fail("E_GAME_STATE", "原生临时选区未恢复", {backup = state.backup_name})
            end
        end
    end
    if state.did_submit then
        last_edit = nil
        if ok and state.record then
            state.record.history = finish_step(state, state.record.id)
            state.record.can_remove = state.record.stamp and
                (state.branch or (state.method == "road.create" and not state.extension))
            if not state.record.history and not state.record.can_remove then return end
            last_edit = state.record
            last_edit.builder = state.builder
            last_edit.pawn = state.pawn:GetFullName()
            last_edit.operation = state.method
        end
    end
    if not ok then
        if verified and active and state.deleting and state.did_submit then pcall(clear_delete_selection, state) end
        local restored, cleaned
        if verified and active and state.has_started and not state.did_submit then
            local b = state.builder
            local rollback_ok, result = pcall(function()
                local id = state.params.parent
                if not live(state.pawn) or not state.pawn:IsLocallyControlled() then return false end
                local selected = b:GetEditRoadId()
                if selected >= 0 and selected ~= id and selected ~= state.preview_id then return false end
                local preview = state.preview_history
                if preview and owns_step(b, state.map, id, preview) then b:Undo() end
                b:CancelOperate()
                if not state.extension then return true end
                local geometry = single_straight(core_road(b, id))
                return geometry ~= nil and geometry.ES == state.extension_base
            end)
            cleaned = rollback_ok and result == true
            if state.extension then restored = cleaned end
        end
        if state.verify_missing_preview and type(details) == "table" then
            if cleaned then
                local verified, err = pcall(unchanged_preview, state)
                if not verified then
                    details.code = "E_GAME_STATE"
                    details.message = type(err) == "table" and err.message or "无法读回清理后的道路状态"
                    details.data = type(err) == "table" and err.data or nil
                end
            else
                details.code, details.message = "E_GAME_STATE", "无法确认预览清理后的道路状态"
            end
        end
        if type(details) == "table" then
            details.data = details.data or {}
            details.data.backup, details.data.submitted, details.data.rolled_back = state.backup_name, state.did_submit == true, restored
        end
    end
end

return M
