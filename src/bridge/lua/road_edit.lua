local M = {}
local scripts = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")
local road_structure = assert(loadfile(scripts .. "road_structure.lua"))()
local road_crossings = assert(loadfile(scripts .. "road_crossings.lua"))()
local last_edit
local last_reload
local recovery_required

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

local function visible_road_actors(map, world)
    local candidates, seen, duplicates = {}, {}, false
    if not map and not world then return candidates, duplicates end
    for _, actor in ipairs(FindAllOf("DualRoadGeom") or {}) do
        if live(actor) and actor.m_RightRoadID >= 0 and matches_scope(actor, map, world) then
            local id = actor.m_RightRoadID
            duplicates = duplicates or seen[id] == true
            seen[id] = true
            candidates[#candidates + 1] = actor
        end
    end
    return candidates, duplicates
end

local function actor_scope_error(reason, id)
    local suffix = id and ("（道路 " .. tostring(id) .. "）") or ""
    fail("E_GAME_STATE", "活动道路核心、OpenDRIVE 注册表或可见道路未同步" .. suffix .. "：" .. reason,
        {field = "actor_scope", road_id = id and tostring(id), reason = reason})
end

local function core_road_ids(editor)
    local ids = {}
    editor.m_Core.Map_Road:ForEach(function(key, entry)
        local id = entry:get().RoadId
        local map_id = type(key) == "number" and key or key:get()
        if id ~= map_id or ids[id] then actor_scope_error("core_id_conflict", id) end
        ids[id] = true
    end)
    return ids
end

local function active_road_registry(world)
    local engine = FindFirstOf("GameEngine")
    local registry = FindFirstOf("OpenDRIVE_AccessCtrl")
    local class = StaticFindObject("/Script/DSGame.DualRoadGeom")
    if not live(engine) or not live(registry) or not live(class) or not same_object(registry:GetOuter(), engine) then
        actor_scope_error("registry_owner_unavailable")
    end
    local by_address, by_id = {}, {}
    registry.m_GameRoad:ForEach(function(_, entry)
        local actor = entry:get()
        if live(actor) and actor:IsA(class) and matches_scope(actor, nil, world) then
            local id, address = actor.m_RightRoadID, actor:GetAddress()
            if math.type(id) ~= "integer" or id < 0 then actor_scope_error("registered_id_unavailable") end
            if by_id[id] and by_id[id] ~= address then actor_scope_error("registered_id_conflict", id) end
            by_address[address], by_id[id] = true, address
        end
    end)
    return by_address, by_id
end

local function same_world_reload_scope(world, editor)
    local scope = last_reload and last_reload.actor_scope
    if not scope or not world or tostring(world:GetAddress()) ~= last_reload.old_world then return end
    editor = editor or M.editor_in_world(world)
    local address = tostring(editor:GetAddress())
    if address == last_reload.old_editor or (scope.editor and scope.editor ~= address) then return end
    return scope, editor
end

local function scoped_road_actors(candidates, world, scope, editor, committed)
    local ok, core, registered, by_id = pcall(function()
        local addresses, roads = active_road_registry(world)
        return core_road_ids(editor), addresses, roads
    end)
    if not ok then
        if type(core) == "table" then error(core, 0) end
        actor_scope_error("scope_source_unavailable")
    end
    local visible, result, absent, retire_roads = {}, {}, {}, {}
    for _, actor in ipairs(candidates) do
        local id, address = actor.m_RightRoadID, actor:GetAddress()
        local before = scope.roads[address]
        local known = before and before.id == id and before.name == actor:GetFullName()
        if registered[address] and core[id] and known then before.retired = nil end
        local replaced = by_id[id] and by_id[id] ~= address
        -- A draft may claim a recycled core ID before it is registered.
        -- A previously proved retirement applies to the old object only.
        if known and not registered[address] and (before.retired or not core[id] or replaced) then
            if committed then retire_roads[address] = before end
        else
            result[#result + 1] = actor
            visible[address] = true
            if committed and (not core[id] or not registered[address]) then
                actor_scope_error(registered[address] and "registered_actor_missing_core"
                    or "visible_actor_unregistered", id)
            end
        end
    end
    if committed then
        for id, address in pairs(by_id) do
            if not visible[address] then actor_scope_error("registered_actor_not_visible", id) end
        end
        for id in pairs(core) do
            if not by_id[id] then actor_scope_error("core_road_unregistered", id) end
        end
    end
    for address, before in pairs(scope.roads) do
        if not core[before.id] and not by_id[before.id] then
            absent[before.id] = true
            if before.left then absent[before.left] = true end
            if committed and not registered[address] then retire_roads[address] = before end
        end
    end
    return result, {absent = absent, ramps = scope.ramps, retire_roads = retire_roads, editor = editor}
end

function M.road_actors(map, world, committed)
    local candidates, duplicates = visible_road_actors(map, world)
    local scope, editor = same_world_reload_scope(world)
    if scope then return scoped_road_actors(candidates, world, scope, editor, committed ~= false) end
    if not duplicates then return candidates end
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

local function actor_index(map, world, committed)
    local roads = {}
    for _, actor in ipairs(M.road_actors(map, world, committed == true)) do
        local id = actor.m_RightRoadID
        if roads[id] then
            fail("E_GAME_STATE", "原生道路编号重复")
        end
        roads[id] = actor
    end
    return roads
end

local function matches_ramp_identity(before, object, connection)
    return before and before.name == object:GetFullName()
        and before.main == connection.MainRoadId.RoadId and before.ramp == connection.SubRoadID.RoadId
        and before.out == object.m_RoadOut and before.head == connection.outIsSubHead
        and before.station == connection.outMainRoadS
end

local function preload_actor_scope(state)
    local roads, ramps, native_ids = {}, {}, {}
    local core = core_road_ids(state.builder)
    local previous = same_world_reload_scope(state.world, state.builder)
    if previous then
        for _, actor in ipairs(visible_road_actors(state.map, state.world)) do
            local address = actor:GetAddress()
            local before = previous.roads[address]
            if before and before.id == actor.m_RightRoadID and before.name == actor:GetFullName() then
                roads[address] = before
            end
        end
    end
    for id, actor in pairs(actor_index(state.map, state.world, true)) do
        if core[id] then
            local left = actor.m_LeftRoadID
            if type(left) ~= "number" or left < 0 then left = nil end
            roads[actor:GetAddress()] = {id = id, left = left, name = actor:GetFullName()}
            native_ids[id] = true
            if left then native_ids[left] = true end
        end
    end
    local retained_endpoints = {}
    for _, object in ipairs(FindAllOf("BaseRampObject") or {}) do
        if live(object) and matches_scope(object, state.map, state.world) then
            local connection = object.m_ConnetData
            local main, ramp = connection.MainRoadId.RoadId, connection.SubRoadID.RoadId
            local address = object:GetAddress()
            local before = previous and previous.ramps[address]
            if matches_ramp_identity(before, object, connection) then
                ramps[address] = before
                retained_endpoints[main], retained_endpoints[ramp] = true, true
            elseif native_ids[main] and native_ids[ramp] then
                ramps[address] = {main = main, ramp = ramp, name = object:GetFullName(),
                    out = object.m_RoadOut, head = connection.outIsSubHead, station = connection.outMainRoadS}
            end
        end
    end
    if previous then
        for address, before in pairs(previous.roads) do
            if not roads[address] and (retained_endpoints[before.id] or retained_endpoints[before.left]) then
                roads[address] = before
            end
        end
    end
    return {roads = roads, ramps = ramps}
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

local function reciprocal_direction(main, sub, evidence)
    local listed, reciprocal
    for _, item in ipairs(evidence) do
        if item.field == "Ramps" and item.owner_road_id == main then listed = item.bAsOut
        elseif item.owner_road_id == sub and item.field == (item.bAsOut and "RampOut" or "RampIn") then
            reciprocal = item.bAsOut
        end
    end
    if #evidence == 2 and type(listed) == "boolean" and listed == reciprocal then
        return listed and "exit" or "entry"
    end
    return "unknown"
end

local function same_ramp_fields(a, b)
    for field, value in pairs(a) do if b[field] ~= value then return false end end
    for field in pairs(b) do if a[field] == nil then return false end end
    return true
end

local function collapse_ramp_observations(result, canonical, pairs_by_main, native_fields)
    local core_pairs = {}
    for main, edges in pairs(pairs_by_main) do
        for sub, evidence in pairs(edges) do
            local key = canonical[main].id .. "/" .. canonical[sub].id
            -- Multiple native indices for the same logical pair are ambiguous.
            if core_pairs[key] ~= nil then core_pairs[key] = false
            else core_pairs[key] = {main = main, sub = sub, direction = reciprocal_direction(main, sub, evidence)} end
        end
    end
    for main, links in pairs(result) do
        local first, consistent = {}, {}
        for _, link in ipairs(links) do
            local id = link.ramp_road_id
            local earlier = first[id]
            if not earlier then
                first[id] = link
                local core = core_pairs[main .. "/" .. id]
                local physical_main, physical_sub = canonical[link.native_main_id], canonical[link.native_ramp_id]
                -- Use the same left-main alias as the core readback. The
                -- physical pair itself must stay identical across all rows.
                consistent[id] = core and physical_main and physical_sub and core.sub == link.native_ramp_id
                    and (core.main == link.native_main_id or canonical[core.main].id == physical_main.id)
                    and link.direction ~= "unknown" and core.direction == link.direction
                    and link.native_station_m ~= nil and native_fields[link] ~= nil
            elseif consistent[id] then
                consistent[id] = same_ramp_fields(earlier, link) and native_fields[link] ~= nil
                    and same_ramp_fields(native_fields[earlier], native_fields[link])
            end
        end
        local retained = {}
        for _, link in ipairs(links) do
            local id = link.ramp_road_id
            if not consistent[id] or first[id] == link then retained[#retained + 1] = link end
        end
        result[main] = retained
    end
end

-- The active editor can restore ID pairs without respawning the physical ramp
-- object. FCloRoadRampInfo has no station. Require reciprocal native records
-- before treating its bAsOut as evidence of the connection's direction.
local function include_core_connections(result, canonical, builder, native_fields)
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
    if native_fields then collapse_ramp_observations(result, canonical, pairs_by_main, native_fields) end
    for main, edges in pairs(pairs_by_main) do
        local id = tostring(canonical[main].id)
        result[id] = result[id] or {}
        for sub, evidence in pairs(edges) do
            local direction = reciprocal_direction(main, sub, evidence)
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

function M.connections(map, with_side, world, builder, committed)
    local result, canonical = {}, {}
    local actors, scope = M.road_actors(map, world, committed == true)
    local proof = committed and scope and {roads = scope.retire_roads, ramps = {}}
    local native_fields = scope and same_object(builder, scope.editor) and {} or nil
    for _, actor in ipairs(actors) do
        local right, left = actor.m_RightRoadID, actor.m_LeftRoadID
        canonical[right] = {id = right, side = "Right"}
        if left and left >= 0 and left ~= right then canonical[left] = {id = right, side = "Left"} end
    end
    for _, object in ipairs(FindAllOf("BaseRampObject") or {}) do
        if live(object) and matches_scope(object, map, world) then
            local c = object.m_ConnetData
            local main_id, ramp_id = c.MainRoadId.RoadId, c.SubRoadID.RoadId
            local address = scope and object:GetAddress()
            local before = address and scope.ramps[address]
            local retired = false
            if matches_ramp_identity(before, object, c) then
                local endpoint_absent = (scope.absent[main_id] and not canonical[main_id])
                    or (scope.absent[ramp_id] and not canonical[ramp_id])
                retired = before.retired or endpoint_absent
                if proof and endpoint_absent then proof.ramps[address] = before end
            end
            if main_id >= 0 and ramp_id >= 0 and not retired then
                local main, sub = canonical[c.MainRoadId.RoadId], canonical[c.SubRoadID.RoadId]
                local id = tostring(main and main.id or c.MainRoadId.RoadId)
                result[id] = result[id] or {}
                local list = result[id]
                local out, head, station = object.m_RoadOut, c.outIsSubHead, c.outMainRoadS
                if type(station) ~= "number" or station ~= station or math.abs(station) == math.huge then station = nil end
                local direction = "unknown"
                if type(out) == "boolean" and out == head then direction = out and "exit" or "entry" end
                local link = {ramp_road_id = tostring(sub and sub.id or c.SubRoadID.RoadId),
                    source = "BaseRampObject", station_source = station and "outMainRoadS" or "unavailable",
                    native_main_id = c.MainRoadId.RoadId, native_ramp_id = c.SubRoadID.RoadId,
                    direction = direction, m_RoadOut = out, outIsSubHead = head,
                    native_station_m = station, side = with_side and main and main.side or nil}
                list[#list + 1] = link
                if native_fields then
                    native_fields[link] = {main_dual_id = c.MainRoadId.DualID, ramp_dual_id = c.SubRoadID.DualID,
                        main_lane_id = c.MainLaneID, side = object.m_RoadSide, sub_is_head = object.m_SubIsHead,
                        main_direct = object.m_MainDirect, base_station = object.m_Road_Base_S}
                end
            end
        end
    end
    if builder then include_core_connections(result, canonical, builder, native_fields) end
    return result, proof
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

local function geometry_stamp(road, horizontal_only)
    local data = {road.CrossSectionKey:ToString()}
    road.Geometries:ForEach(function(_, entry)
        local g = entry:get()
        data[#data+1] = string.format("%d,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f",
            g.Type, g.BS, g.ES, g.BP.Pos.X, g.BP.Pos.Y, g.EP.Pos.X, g.EP.Pos.Y, g.DK, g.DK2)
    end)
    if not horizontal_only then
        road.Elevations.ControlPoints:ForEach(function(_, entry)
            local e = entry:get()
            data[#data+1] = string.format("%.6f,%.6f", e.S, e.Z)
        end)
        road.Elevations.Curves:ForEach(function(_, entry)
            local c = entry:get()
            data[#data+1] = string.format("%.12g,%.12g,%.12g,%.12g,%.12g", c.S, c.A, c.B, c.C, c.D)
        end)
    end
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

local function capture_stamps(builder, actors, target, main, destination)
    local result = {}
    builder.m_Core.Map_Road:ForEach(function(_, entry)
        local road = entry:get()
        local id = road.RoadId
        if id ~= target and id ~= main and id ~= destination then
            result[id] = actor_stamp(road, actors[id])
            if not result[id] then fail("E_GAME_STATE", "原生道路集合与编辑器核心不同步") end
        end
    end)
    for id in pairs(actors) do
        if id ~= target and id ~= main and id ~= destination and not result[id] then
            fail("E_GAME_STATE", "原生道路缺少核心线形")
        end
    end
    return result
end

local function check_scope(state, actors, target, main, destination)
    local after = capture_stamps(state.builder, actors, target, main, destination)
    for id, expected in pairs(state.stamps) do
        if id ~= target and id ~= main and id ~= destination and after[id] ~= expected then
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

local function manual_slots(level)
    local archive = FindFirstOf("DSGameInstanceSubsystem")
    if not live(archive) then fail("E_GAME_STATE", "存档子系统未就绪") end
    local level_id = level:GetGameLevel()
    local empty, occupied = {}, {}
    for i = 0, 6 do
        local item = archive:GetGameArchive(false, level_id, i)
        if not live(item) or type(item.bValid) ~= "boolean" then fail("E_GAME_STATE", "无法读回手动存档槽") end
        if item.bValid then
            occupied[#occupied+1] = {slot = i + 1, item = item}
        else
            empty[#empty+1] = i
        end
    end
    return archive, level_id, empty, occupied
end

local function available_save(level)
    if not level:IsCanSave() then fail("E_GAME_STATE", "当前关卡不能原生保存") end
    local archive, level_id, empty = manual_slots(level)
    if #empty == 0 then
        fail("E_GAME_STATE", "原生写入所需的空存档槽不足",
            {saved = false, checkpoint = {available = false, reason = "no_empty_slots"}})
    end
    return {archive = archive, level_id = level_id, slot = empty[1]}
end

local function begin_save(receipt)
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

local function pointer_position(pawn, points, index, api, phase)
    local point = points[index]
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
        local data = {phase = phase, point_index = index, submitted = false}
        if phase == "viewport_preflight" or phase == "before_first_click" then data.first_click_sent = false end
        fail("E_GAME_STATE", "控制点需要位于当前建造视口的可用区域", data)
    end
    return viewport
end

local function validate_pointer_points(pawn, points, extension, api, phase)
    -- An extension checks its existing anchor separately; only its endpoint
    -- becomes a pointer target. Branch points already include the native nose.
    for index = extension and 2 or 1, #points do
        pointer_position(pawn, points, index, api, phase)
    end
end

local function mouse(pawn, points, index, api)
    if not api.foreground() then fail("E_GAME_STATE", "游戏窗口需要保持前台") end
    local viewport = pointer_position(pawn, points, index, api, "position")
    pawn.Controller:SetMouseLocation(math.floor(viewport.X + 0.5), math.floor(viewport.Y + 0.5))
end

local function submit(state, id, parent, destination)
    local builder, map = state.builder, state.map
    destination = destination or state.params.destination_id
    if not builder:IsCanPushRoads() then
        fail("E_GAME_STATE", "原生编辑器尚不能提交预览", {road_id = tostring(id), can_push = false})
    end
    local out = {}
    builder:GetRoadsNeedSync(id, out)
    local flags = {}
    for _, item in ipairs(out) do
        local value = item:get()
        if value.X ~= id and value.X ~= parent and value.X ~= destination then
            fail("E_GAME_STATE", "提交将影响请求范围外的道路")
        end
        flags[#flags + 1] = {X = value.X, Y = value.Y}
    end
    if #flags == 0 then fail("E_GAME_STATE", "原生预览没有提交标志") end
    check_scope(state, actor_index(map, state.world), id, parent, destination)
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

local function require_editor_idle(builder, phase, world, allowed_id, scoped_dialog, replacing_world)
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
    -- A checkpoint replaces the dirty editor, including its pending road sync.
    if replacing_world then return data end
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

local function read_roads(pawn)
    local world = pawn:GetWorld()
    local editor = M.editor_in_world(world)
    local actors = actor_index(nil, world, true)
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
    return result
end

local function active_editor(state, verify)
    local pawn = state.current_pawn()
    if not same_object(pawn, state.pawn) or not same_object(pawn:GetWorld(), state.world) then return false end
    local editor, count = M.editor_in_world(state.world)
    if not same_object(editor, state.builder) or not same_object(world_level(state.world), state.level) then return false end
    if state.method ~= "road.structure_set" then verify_selection(state.level, editor, state.world) end
    if verify and (count > 1 or same_world_reload_scope(state.world, editor)) then
        verify_reloaded_core(editor, actor_index(state.map, state.world, true))
    end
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

-- FilePath and the native archive instance bind a checkpoint to the running
-- save profile. Slot number or archive display name alone are never sufficient.
local function match_slot(cp, level)
    if level:GetGameLevel() ~= cp.level_id then fail("E_GAME_STATE", "检查点关卡已变化") end
    local archive = FindFirstOf("DSGameInstanceSubsystem")
    if not live(archive) or tostring(archive:GetAddress()) ~= cp.archive then fail("E_GAME_STATE", "存档子系统已变化") end
    local ok, current, item = pcall(slot_identity, archive, cp.level_id, cp.slot)
    if not ok then fail("E_GAME_STATE", "手动存档槽身份无法验证") end
    for k, v in pairs(cp.identity) do
        if current[k] ~= v then fail("E_GAME_STATE", "原保存槽已变化") end
    end
    return archive, item
end

local function error_text(err)
    return type(err) == "table" and (err.message or err.code) or tostring(err)
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function profile_number(value)
    assert(finite(value), "invalid_elevation_value")
    return value
end

local function native_profile(road)
    local elevation = road.Elevations
    assert(type(elevation.bUseHermite) == "boolean", "missing_elevation_mode")
    local points, curves = {}, {}
    elevation.ControlPoints:ForEach(function(_, entry)
        local point = entry:get()
        points[#points + 1] = {s_cm = profile_number(point.S), z_cm = profile_number(point.Z),
            tangent_x_cm = profile_number(point.Tangent.X), tangent_y_cm = profile_number(point.Tangent.Y)}
    end)
    elevation.Curves:ForEach(function(_, entry)
        local curve = entry:get()
        curves[#curves + 1] = {s_cm = profile_number(curve.S), a_cm = profile_number(curve.A),
            b = profile_number(curve.B), c_per_cm = profile_number(curve.C), d_per_cm2 = profile_number(curve.D)}
    end)
    assert(#points >= 2 and #curves >= 1, "missing_elevation_rows")
    return {status = "available", use_hermite = elevation.bUseHermite, points = points, curves = curves}
end

local function profile_radius(builder, road_id, index)
    local output, range = {}, {}
    builder:GetElevationPoint_R(road_id, index, output, range)
    assert(finite(output.OutR), "native_radius_unavailable")
    return {point_index = index, status = "available", radius_cm = output.OutR,
        min_cm = finite(range.X) and range.X or nil, max_cm = finite(range.Y) and range.Y or nil}
end

local function profile_radii(builder, road_id, points)
    if #points <= 2 then return {status = "unavailable", reason = "no_interior_elevation_points"} end
    local rows = {}
    for index = 1, #points - 2 do
        local ok, read = pcall(profile_radius, builder, road_id, index)
        rows[#rows + 1] = ok and read or {point_index = index, status = "unavailable", reason = "native_radius_unavailable"}
    end
    return {status = "available", points = rows}
end

function M.read_profile(pawn, id)
    local world = pawn and pawn:GetWorld()
    if not live(world) then fail("E_GAME_STATE", "当前没有建造关卡") end
    local native_id = tonumber(id)
    local actor = actor_index(nil, world, true)[native_id]
    if not actor or tostring(actor.m_RightRoadID) ~= id then
        fail("E_NOT_FOUND", "当前世界中没有此道路")
    end
    local builder = M.editor_in_world(world)
    require_editor_idle(builder, "profile_read", world)
    local ok, profile = pcall(function()
        local road = core_road(builder, native_id)
        assert(road, "missing_core_road")
        local profile = native_profile(road)
        profile.radius = profile_radii(builder, native_id, profile.points)
        return profile
    end)
    return {road_id = id, observed_at_utc = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        _feedback_context = tostring(world:GetAddress()) .. "/" .. tostring(builder:GetAddress()),
        source = "FCloRoad.Elevations",
        profile = ok and profile or {status = "unavailable", reason = error_text(profile)}}
end

function M.read_structure(pawn, id)
    local world = pawn and pawn:GetWorld()
    if not live(world) then fail("E_GAME_STATE", "当前没有建造关卡") end
    local actor = actor_index(nil, world, true)[tonumber(id)]
    if not actor or tostring(actor.m_RightRoadID) ~= id then fail("E_NOT_FOUND", "当前世界中没有此道路") end
    local result = road_structure.read(actor)
    result.road_id = id
    return result
end

local function profile_stamp(road)
    local profile = native_profile(road)
    local data = {tostring(profile.use_hermite)}
    for _, point in ipairs(profile.points) do
        data[#data + 1] = string.format("%.6f,%.6f,%.6f,%.6f",
            point.s_cm, point.z_cm, point.tangent_x_cm, point.tangent_y_cm)
    end
    data[#data + 1] = "curves"
    for _, curve in ipairs(profile.curves) do
        data[#data + 1] = string.format("%.12g,%.12g,%.12g,%.12g,%.12g",
            curve.s_cm, curve.a_cm, curve.b, curve.c_per_cm, curve.d_per_cm2)
    end
    return table.concat(data, "|")
end

local function draw_sample(points, station)
    local low, high
    points:ForEach(function(_, ref)
        local p = ref:get()
        local s = p.S
        if (s <= station and (not low or s > low.s)) or (s >= station and (not high or s < high.s)) then
            local entry = {s = s, t = p.T, x = p.Point.X, y = p.Point.Y, z = p.Point.Z}
            if s <= station and (not low or s > low.s) then low = entry end
            if s >= station and (not high or s < high.s) then high = entry end
        end
    end)
    if not low or not high then return end
    if low.s == high.s then return low end
    local fraction = (station - low.s) / (high.s - low.s)
    local result = {}
    for _, key in ipairs({"t", "x", "y", "z"}) do
        result[key] = low[key] + (high[key] - low[key]) * fraction
    end
    return result
end

local function profile_position(actor, station, api)
    local drawn = actor.m_RoadGeomDrawPoints_Right
    local left = draw_sample(drawn.RoadGeomDrawPoints_L, station)
    local right = draw_sample(drawn.RoadGeomDrawPoints_R, station)
    if not left or not right or (left.t ~= 0 and left.t == right.t) then
        fail("E_GAME_STATE", "该里程的原生参考线位置不可读")
    end
    local offset = left.t == 0 and 0 or left.t / (left.t - right.t)
    local point = {}
    for _, axis in ipairs({"x", "y", "z"}) do
        point[axis] = api.metres(left[axis] + offset * (right[axis] - left[axis]))
    end
    return point
end

local function crossing_edge(points, api)
    local by_station, edge = {}, {}
    points:ForEach(function(_, ref)
        local p = ref:get()
        assert(finite(p.S) and finite(p.T) and finite(p.Point.X) and finite(p.Point.Y))
        local current = by_station[p.S]
        if current then
            assert(current.x == api.metres(p.Point.X) and current.y == api.metres(p.Point.Y) and current.t == p.T)
            return
        end
        local point = {s = p.S, t = p.T, x = api.metres(p.Point.X), y = api.metres(p.Point.Y)}
        by_station[p.S] = point
        edge[#edge + 1] = point
    end)
    table.sort(edge, function(a, b) return a.s < b.s end)
    return edge
end

function M.read_crossings(pawn, params, api)
    local world = pawn and pawn:GetWorld()
    if not live(world) then fail("E_GAME_STATE", "当前没有建造关卡") end
    local builder = M.editor_in_world(world)
    require_editor_idle(builder, "crossings_read", world)
    local actors = actor_index(nil, world, true)
    local ids = params.road_ids or {}
    if not params.road_ids then
        for id in pairs(actors) do ids[#ids + 1] = tostring(id) end
        table.sort(ids)
    end
    local roads, missing, seen = {}, {}, {}
    for _, id in ipairs(ids) do
        if not seen[id] then
            seen[id] = true
            local native_id = tonumber(id)
            local actor = actors[native_id]
            if not actor or tostring(actor.m_RightRoadID) ~= id then
                missing[#missing + 1] = {road_id = id, reason = "road_not_found"}
            else
                local ok, points = pcall(function()
                    local draw = actor.m_RoadGeomDrawPoints_Right
                    return road_crossings.reference_line(crossing_edge(draw.RoadGeomDrawPoints_L, api),
                        crossing_edge(draw.RoadGeomDrawPoints_R, api))
                end)
                if ok and points then
                    local profile_ok, profile = pcall(function() return native_profile(core_road(builder, native_id)) end)
                    roads[#roads + 1] = {id = id, points = points, profile = profile_ok and profile or nil,
                        structures = road_structure.read(actor)}
                else missing[#missing + 1] = {road_id = id, reason = "native_reference_line_unavailable"} end
            end
        end
    end
    return road_crossings.find(roads, params.bbox, missing)
end

local function begin_profile_edit(p, builder, pawn, world, map, level, idle, api)
    if not api.foreground() then fail("E_GAME_STATE", "游戏窗口需要保持前台") end
    if level.m_OperationTypeFirst ~= 8 or idle.operation_mode == 0 then
        fail("E_GAME_STATE", "请先在游戏道路面板选择一个模板，初始化原生编辑器")
    end
    local actors = actor_index(map, world)
    local id = tonumber(p.road_id)
    if not id or tostring(id) ~= p.road_id or not live(actors[id]) then fail("E_NOT_FOUND", "道路不存在") end
    local road = core_road(builder, id)
    if not road then fail("E_GAME_STATE", "道路纵断面不可读") end
    local initial = native_profile(road)
    local action = p.action
    local native_point, station
    if action == "add" then
        station = p.station_m
        if not finite(station) or api.cm(station) <= initial.points[1].s_cm or
            api.cm(station) >= initial.points[#initial.points].s_cm then
            fail("E_BAD_PARAMS", "变坡点里程须在道路起终点之间")
        end
    elseif action == "move" or action == "remove" or action == "set_radius" then
        local index = p.point_index
        if math.type(index) ~= "integer" or index < 1 or index >= #initial.points - 1 then
            fail("E_BAD_PARAMS", "需要已读回的中间变坡点索引")
        end
        native_point = initial.points[index + 1]
        station = api.metres(native_point.s_cm)
        if action == "move" and not finite(p.elevation_m) then fail("E_BAD_PARAMS", "需要目标标高") end
        if action == "set_radius" and (not finite(p.radius_m) or p.radius_m < 0) then
            fail("E_BAD_PARAMS", "需要非负竖曲线半径")
        end
    else fail("E_BAD_PARAMS", "未知纵断面编辑动作") end
    local aim = profile_position(actors[id], station, api)
    if native_point then aim.z = api.metres(native_point.z_cm) end
    pointer_position(pawn, {aim}, 1, api, "viewport_preflight")
    if action == "move" then
        pointer_position(pawn, {{x = aim.x, y = aim.y, z = p.elevation_m}}, 1, api, "viewport_preflight")
    end
    if p.dry_run then return {dry_run = true, ready = true} end
    return {method = "road.profile_set", phase = "profile_select", params = p,
        pawn = pawn, builder = builder, world = world, map = map, level = level, current_pawn = api.current_pawn,
        id = id, before = actors, stamps = capture_stamps(builder, actors), initial = initial, aim = aim,
        initial_stamp = profile_stamp(road),
        original_mode = idle.operation_mode, mode = action == "add" and 14 or action == "remove" and 15 or 13}
end

local function profile_widget(state, point, api)
    local selected, count = nil, 0
    state.builder.m_ElevationEdit.m_WCs_Elevation:ForEach(function(_, ref)
        count = count + 1
        if count == state.params.point_index + 1 then selected = ref:get() end
    end)
    if count ~= #state.initial.points or not live(selected) then
        fail("E_GAME_STATE", "原生变坡点控件未与点列对齐")
    end
    local loc = selected:K2_GetComponentLocation()
    -- Position is a second identity witness for the ordinal in the editor's
    -- native widget array. On the calibrated build the widget index can be -1.
    if math.abs(loc.Z - point.z_cm) > 0.01 or math.abs(loc.X - api.cm(state.aim.x)) > 50 or
        math.abs(loc.Y - api.cm(state.aim.y)) > 50 then
        fail("E_GAME_STATE", "变坡点控件不在目标里程与标高")
    end
    return selected, {x = api.metres(loc.X), y = api.metres(loc.Y), z = api.metres(loc.Z)}
end

local function profile_after(state)
    local result = native_profile(core_road(state.builder, state.id))
    result.radius = profile_radii(state.builder, state.id, result.points)
    return result
end

local function advance_profile(state, api)
    local b, p, id = state.builder, state.params, state.id
    if state.phase == "profile_readback" then
        if b:GetEditRoadId() ~= -1 or not b:IsCanPushRoads() then
            if api.clock() < state.ready then return end
            fail("E_GAME_STATE", "原生纵断面提交后尚未退出选区", {submitted = true})
        end
        b:SetOperateType(state.original_mode)
        require_editor_idle(b, "profile_readback", state.world)
        check_scope(state, actor_index(state.map, state.world), id)
        local after = profile_after(state)
        local effect = profile_stamp(core_road(b, id)) == state.expected and state.request_matched and "applied" or "partial"
        return {effect = effect, road_id = tostring(id), action = p.action, profile = after,
            affected_road_ids = {tostring(id)}, readback_error = effect == "partial" and
                {message = "原生读回与请求的点位或半径不完全一致"} or nil}
    end
    if not api.foreground() then fail("E_GAME_STATE", "游戏窗口需要保持前台") end
    if api.clock() < (state.ready or 0) then return end
    if state.phase == "profile_select" then
        require_editor_idle(b, "profile_select", state.world)
        check_scope(state, actor_index(state.map, state.world))
        state.selected = true
        b.m_Core.EditRoadId, b.m_Core.EditGeoIndex = id, 0
        b:SetOperateType(13)
        if state.mode ~= 13 then b:SetOperateType(state.mode) end
        state.phase, state.ready = "profile_position", api.clock() + 200
        return
    end
    if b:GetEditRoadId() ~= id or b:GetOperateType() ~= state.mode then
        fail("E_GAME_STATE", "原生纵断面选中的道路或编辑模式已变化")
    end
    if state.phase == "profile_position" then
        local start = state.aim
        if p.action ~= "add" then state.widget, start = profile_widget(state, state.initial.points[p.point_index + 1], api) end
        mouse(state.pawn, {start}, 1, api)
        state.start = start
        state.phase, state.ready = "profile_preview", api.clock() + 180
        return
    end
    if state.phase == "profile_preview" then
        state.has_started = true
        if p.action == "add" then b:AddElevationPoint(false)
        elseif p.action == "remove" then
            b:EditElevation_Started(state.widget)
            state.dragging = b:IsDragging()
        else
            if state.widget:GetUserWidgetObject():IsEditStake() ~= false then
                fail("E_GAME_STATE", "原生控件当前选中里程轴，标高编辑未开始")
            end
            b:EditElevation_Started(state.widget)
            if not b:IsDragging() then fail("E_GAME_STATE", "原生纵断面控件未进入拖动状态") end
            state.dragging = true
            if p.action == "move" then
                state.target_z, state.adjustments = p.elevation_m, 0
                mouse(state.pawn, {{x = state.start.x, y = state.start.y, z = state.target_z}}, 1, api)
            end
        end
        state.phase, state.ready = "profile_apply", api.clock() + 180
        return
    end
    if p.action == "add" then b:AddElevationPoint(true)
    elseif p.action == "remove" then
        if live(state.widget) then b:EditElevation_Completed(state.widget) end
        state.dragging = false
    else
        if p.action == "move" then
            b:EditElevation_Triggered()
            local draft = native_profile(core_road(b, id))
            local point = draft.points[p.point_index + 1]
            local original = state.initial.points[p.point_index + 1]
            if point and #draft.points == #state.initial.points and point.s_cm == original.s_cm then
                local difference_m = p.elevation_m - api.metres(point.z_cm)
                if math.abs(difference_m) > 0.25 and state.adjustments < 3 and
                    point.z_cm ~= state.last_z_cm then
                    state.adjustments = state.adjustments + 1
                    state.last_z_cm = point.z_cm
                    state.target_z = state.target_z + difference_m
                    mouse(state.pawn, {{x = state.start.x, y = state.start.y, z = state.target_z}}, 1, api)
                    state.ready = api.clock() + 130
                    return
                end
            end
        else b:SetElevationPoint_R(id, api.cm(p.radius_m), true) end
        b:EditElevation_Completed(state.widget)
        state.dragging = false
    end
    local after = profile_after(state)
    local before = state.initial
    local expected_count = #before.points + (p.action == "add" and 1 or p.action == "remove" and -1 or 0)
    local expected_point = p.point_index and before.points[p.point_index + 1]
    local updated_point = p.point_index and after.points[p.point_index + 1]
    local function same_point(a, b) return a and b and a.s_cm == b.s_cm and a.z_cm == b.z_cm end
    local matched = false
    -- The native pointer works in whole viewport pixels.
    local position_tolerance_cm = 25
    if p.action == "add" then
        local extra = 0
        for index, point in ipairs(after.points) do
            if same_point(before.points[index - extra], point) then
                -- Original points keep their station and elevation.
            elseif extra == 0 then
                extra = 1
                matched = math.abs(point.s_cm - api.cm(p.station_m)) <= position_tolerance_cm
            else matched = false; break end
        end
    elseif p.action == "remove" then
        matched = true
        for i, point in ipairs(after.points) do
            if not same_point(before.points[i + (i > p.point_index and 1 or 0)], point) then matched = false; break end
        end
    elseif p.action == "move" then
        matched = updated_point and math.abs(updated_point.z_cm - api.cm(p.elevation_m)) <= position_tolerance_cm and
            math.abs(updated_point.s_cm - expected_point.s_cm) <= 0.01
    else
        local radius = after.radius.points and after.radius.points[p.point_index]
        matched = radius and radius.status == "available" and math.abs(radius.radius_cm - api.cm(p.radius_m)) <= 0.01
    end
    if p.action == "move" or p.action == "set_radius" then
        for index, point in ipairs(after.points) do
            if (p.action == "set_radius" or index ~= p.point_index + 1) and not same_point(before.points[index], point) then
                matched = false
            end
        end
    end
    if #after.points ~= expected_count then not_applied(before, after) end
    if p.action == "move" and same_point(expected_point, updated_point) then not_applied(before, after) end
    local flags = {}
    b:GetRoadsNeedSync(id, flags)
    if #flags == 0 then not_applied(before, after) end
    state.request_matched = matched
    state.expected = profile_stamp(core_road(b, id))
    submit(state, id)
    state.phase, state.ready = "profile_readback", api.clock() + 5000
end

local function structure_stamps(actors)
    local result = {}
    for id, actor in pairs(actors) do
        local stamp, why = road_structure.topology(actor)
        if not stamp then fail("E_GAME_STATE", "道路结构物区段读取不完整", {road_id = tostring(id), source = why}) end
        result[id] = stamp
    end
    return result
end

local function structure_scope(state, allow_target)
    local actors = actor_index(state.map, state.world, true)
    check_scope(state, actors, allow_target and state.id or nil)
    local stamps = structure_stamps(actors)
    for id, stamp in pairs(state.structures) do
        if (not allow_target or id ~= state.id) and stamps[id] ~= stamp then
            fail("E_GAME_STATE", "请求范围外的原生结构物区段变化", {road_id = tostring(id)})
        end
    end
    return actors
end

local function begin_structure_edit(p, builder, pawn, world, map, level, idle, api)
    if not api.foreground() then fail("E_GAME_STATE", "游戏窗口需要保持前台") end
    if level.m_OperationTypeFirst ~= 8 or idle.operation_mode == 0 then
        fail("E_GAME_STATE", "请先在游戏道路面板选择一个模板，初始化原生编辑器")
    end
    local actors = actor_index(map, world, true)
    local id = tonumber(p.road_id)
    local target = id and tostring(id) == p.road_id and actors[id]
    if not live(target) then fail("E_NOT_FOUND", "道路不存在") end
    if not finite(p.start_m) or not finite(p.end_m) or p.start_m < 0 or p.start_m >= p.end_m then
        fail("E_BAD_PARAMS", "需要有效的结构物起终里程")
    end
    if p.kind ~= "bridge" and p.kind ~= "tunnel" then fail("E_BAD_PARAMS", "未知结构物类型") end
    if p.kind == "bridge" and (type(p.preset_key) ~= "string" or p.preset_key == "") then
        fail("E_BAD_PARAMS", "需要原生桥梁预设键")
    end
    local points = {profile_position(target, p.start_m, api), profile_position(target, p.end_m, api)}
    validate_pointer_points(pawn, points, false, api, "viewport_preflight")
    local structures = structure_stamps(actors)
    local manager
    for _, actor in ipairs(FindAllOf("BriderTunnelManagerActor") or {}) do
        if live(actor) and same_object(actor:GetWorld(), world) then
            if manager then fail("E_GAME_STATE", "当前世界有多个桥隧管理器") end
            manager = actor
        end
    end
    if not manager then fail("E_GAME_STATE", "原生桥隧管理器未就绪") end
    if p.dry_run then return {dry_run = true, ready = true} end
    return {method = "road.structure_set", phase = "structure_open", params = p,
        pawn = pawn, builder = builder, world = world, map = map, level = level, current_pawn = api.current_pawn,
        manager = manager, id = id, points = points, stamps = capture_stamps(builder, actors),
        structures = structures, initial = road_structure.read(target), original_mode = idle.operation_mode,
        original_tab = level.m_OperationTypeSecond:ToString(), tab = p.kind == "bridge" and "Bridge" or "Tunnel",
        game_pointer = api.game_pointer}
end

local function change_structure_page(state, enable)
    if state.params.kind == "bridge" then
        state.page:ApplyNewBridge(enable, FName(state.params.preset_key))
    else state.page:ApplyNewTunnel(enable) end
end

local function structure_ghosts(state)
    local output = {}
    local source = state.params.kind == "bridge" and state.manager.m_OpBridge or state.manager.m_OpTunnel
    source:ForEach(function(_, ref)
        local actor = ref:get()
        if live(actor) then output[actor:GetAddress()] = actor end
    end)
    return output
end

local function structure_pointer(state, event)
    local viewport = state.viewport
    return state.game_pointer(event, viewport.x, viewport.y, viewport.width, viewport.height, state.pressed_window)
end

local function close_structure_editor(state)
    if state.pressed_window then
        structure_pointer(state, 2)
        state.pressed_window = nil
    end
    if state.armed and live(state.page) and state.level.m_OperationTypeFirst == 10 and
        state.level.m_OperationTypeSecond:ToString() == state.tab then change_structure_page(state, false) end
    if state.level.m_OperationTypeFirst == 10 then
        state.level:SetOperationTypeFirst(8)
        state.level:SetOperationTypeSecond(FName(state.original_tab))
        state.builder:SetOperateType(state.original_mode)
    end
    state.closed = true
end

local function tunnel_start_matches(state, api)
    -- During placement the native preview builds a strip across the road.
    -- The first pair of vertices spans the road at its selected start station.
    local edge = {}
    state.ghost.m_DefaultDrawInfo.Vertices:ForEach(function(_, ref)
        if #edge < 2 then
            local p = ref:get()
            edge[#edge + 1] = {x = api.metres(p.X), y = api.metres(p.Y), z = api.metres(p.Z)}
        end
    end)
    if #edge ~= 2 then return false end
    local a, b, aim = edge[1], edge[2], state.points[1]
    local dx, dy = b.x - a.x, b.y - a.y
    local length_squared = dx * dx + dy * dy
    if length_squared == 0 then return false end
    local t = math.max(0, math.min(1, ((aim.x - a.x) * dx + (aim.y - a.y) * dy) / length_squared))
    return math.abs(a.x + t * dx - aim.x) <= 2 and math.abs(a.y + t * dy - aim.y) <= 2 and
        math.abs(a.z + t * (b.z - a.z) - aim.z) <= 2
end

local function advance_structure(state, api)
    local p, level = state.params, state.level
    if api.clock() < (state.ready or 0) then return end
    if state.phase == "structure_open" then
        require_editor_idle(state.builder, "structure_open", state.world)
        structure_scope(state, false)
        state.selected = true
        level:SetOperationTypeFirst(10)
        level:SetOperationTypeSecond(FName(state.tab))
        state.phase, state.ready = "structure_arm", api.clock() + 300
        return
    end
    if level.m_OperationTypeFirst ~= 10 or level.m_OperationTypeSecond:ToString() ~= state.tab or not live(state.manager) then
        fail("E_GAME_STATE", "原生桥隧面板或活动管理器已变化")
    end
    if state.phase == "structure_arm" then
        for _, widget in ipairs(FindAllOf(state.tab .. "PageWidget") or {}) do
            if live(widget) and widget:IsVisible() then
                if state.page then fail("E_GAME_STATE", "当前有多个桥隧面板") end
                state.page = widget
            end
        end
        if not live(state.page) then fail("E_GAME_STATE", "原生桥隧面板未就绪") end
        state.ghosts = structure_ghosts(state)
        state.armed = true
        change_structure_page(state, true)
        state.phase, state.ready, state.index = "structure_position", api.clock() + 280, 1
        return
    end
    if state.phase == "structure_position" then
        structure_scope(state, false)
        local ghost
        for address, actor in pairs(structure_ghosts(state)) do
            if not state.ghosts[address] then
                if ghost then fail("E_GAME_STATE", "原生桥隧预览存在多个候选") end
                ghost = actor
            end
        end
        if not live(ghost) or (state.ghost and not same_object(ghost, state.ghost)) then
            fail("E_GAME_STATE", "原生桥隧预览对象无法确认")
        end
        state.ghost = ghost
        local position = pointer_position(state.pawn, state.points, state.index, api, "structure_position")
        local sx, sy = {}, {}
        state.pawn.Controller:GetViewportSize(sx, sy)
        state.viewport = {x = math.floor(position.X + .5), y = math.floor(position.Y + .5),
            width = sx.SizeX or sx[1], height = sy.SizeY or sy[1]}
        if not structure_pointer(state, 0) then fail("E_GAME_STATE", "游戏主窗口无法接收结构物布点") end
        state.phase, state.ready = "structure_down", api.clock() + 150
        return
    end
    if state.phase == "structure_down" then
        if state.index == 2 then
            local actor = structure_scope(state, false)[state.id]
            if p.kind == "bridge" then
                local stake = state.ghost.m_CreationStartStakeNumberComponent
                if not live(stake) then not_applied(state.initial, road_structure.read(actor)) end
                local loc, aim = stake:K2_GetComponentLocation(), state.points[1]
                if math.abs(api.metres(loc.X) - aim.x) > 2 or math.abs(api.metres(loc.Y) - aim.y) > 2 or
                    math.abs(api.metres(loc.Z) - aim.z - 3.5) > 2 then
                    not_applied(state.initial, road_structure.read(actor))
                end
            elseif not tunnel_start_matches(state, api) then not_applied(state.initial, road_structure.read(actor)) end
        end
        state.has_started = true
        state.pressed_window = structure_pointer(state, 1)
        if not state.pressed_window then fail("E_GAME_STATE", "游戏窗口未接收结构物布点") end
        if state.index == 2 then state.did_submit = true end
        state.phase, state.ready = "structure_up", api.clock() + 120
        return
    end
    if state.phase == "structure_up" then
        if not structure_pointer(state, 2) then fail("E_GAME_STATE", "游戏窗口未结束结构物布点") end
        state.pressed_window = nil
        if state.index == 1 then
            state.phase, state.ready, state.index = "structure_position", api.clock() + 400, 2
        else
            state.phase, state.ready = "structure_readback", api.clock() + 550
        end
        return
    end
    local actors = structure_scope(state, true)
    local target = actors[state.id]
    if not live(target) then fail("E_GAME_STATE", "未读回目标道路", {road_id = tostring(state.id)}) end
    local after = road_structure.read(target)
    after.road_id = tostring(state.id)
    if road_structure.topology(target) == state.structures[state.id] then not_applied(state.initial, after) end
    local before, added, origins = {}, {}, {}
    for _, row in ipairs(state.initial.segments) do
        local key = road_structure.segment_key(row)
        if key then before[key] = row.origin end
    end
    for _, row in ipairs(after.segments) do
        local key = road_structure.segment_key(row)
        if key then
            if row.type == p.kind and not before[key] then
                row.origin = "native_manual"
                added[#added + 1] = row
            else row.origin = before[key] or "unavailable" end
            if row.origin ~= "unavailable" then origins[key] = row.origin end
        end
    end
    road_structure.remember(target, after, origins)
    close_structure_editor(state)
    local matched = #added > 0
    for _, row in ipairs(added) do
        matched = matched and finite(row.start_m) and finite(row.end_m) and
            math.abs(row.start_m - p.start_m) <= 1 and math.abs(row.end_m - p.end_m) <= 1 and
            (p.kind ~= "bridge" or row.preset_key == p.preset_key)
    end
    return {effect = matched and "applied" or "partial", road_id = tostring(state.id),
        affected_road_ids = {tostring(state.id)}, structure = after, added = added,
        readback_error = not matched and {message = "原生结构物区段位置与请求存在差异"} or nil}
end

local function difference(rows, kind, field, road, detail, ramp, expected, observed)
    rows[#rows+1] = {kind = kind, field = field, road_id = road,
        ramp_road_id = ramp, detail = detail, expected = expected, observed = observed}
end

local function xml_attributes(header)
    local fields = {}
    for key, _, value in header:gmatch([[([%w_:.-]+)%s*=%s*(["'])(.-)%2]]) do
        fields[key] = value
    end
    return fields
end

local function canonical_tag(tag, fields)
    local values, attributes = {tag}, xml_attributes(fields)
    for key, value in pairs(attributes) do
        local n = tonumber(value)
        values[#values+1] = key .. "=" .. (finite(n) and string.format("%.12g", n) or value)
    end
    table.sort(values)
    return table.concat(values, " ")
end

-- Compare the geometry of the baked cross section and the graph separately,
-- using native lane IDs and stations rather than formatting or export headers.
local function xodr_topology(xml)
    if not xml:find("</OpenDRIVE>", 1, true) then error("OpenDRIVE unavailable") end
    local sections, successors = {}, {}
    for header, section in xml:gmatch("<laneSection(%s[^>]*)>(.-)</laneSection>") do
        local station = tonumber(xml_attributes(header).s)
        if not finite(station) then error("OpenDRIVE lane section station unavailable") end
        local lanes, index = {}, #sections + 1
        for lane_header, lane in section:gsub("<lane%s[^>]*/>", ""):gmatch("<lane(%s[^>]*)>(.-)</lane>") do
            local attributes = xml_attributes(lane_header)
            local id = attributes.id
            if not id or not id:match("^%-?%d+$") or not attributes.type then error("OpenDRIVE lane ID or type unavailable") end
            local geometry = {canonical_tag("lane", lane_header)}
            for tag, fields in lane:gmatch("<([%w]+)(%s[^>]*)>") do
                if tag == "width" or tag == "border" or tag == "height" then
                    geometry[#geometry+1] = canonical_tag(tag, fields)
                end
            end
            table.sort(geometry)
            lanes[#lanes+1] = table.concat(geometry, "|")
            local links = lane:match("<link%s*>(.-)</link>")
            if links then
                for target in links:gmatch("<successor(%s[^>]*)>") do
                    local successor = xml_attributes(target).id
                    if not successor or not successor:match("^%-?%d+$") then error("OpenDRIVE successor ID unavailable") end
                    successors[#successors+1] = table.concat({index, id, successor}, ":")
                end
            end
        end
        -- A self-closed lane has no successor, but still forms part of the section.
        for lane_header in section:gmatch("<lane(%s[^>]*)/>") do
            local attributes = xml_attributes(lane_header)
            if not attributes.id or not attributes.type then error("OpenDRIVE lane ID or type unavailable") end
            lanes[#lanes+1] = canonical_tag("lane", lane_header)
        end
        if #lanes == 0 then error("OpenDRIVE lane section unavailable") end
        table.sort(lanes)
        sections[#sections+1] = string.format("%.12g", station) .. ":" .. table.concat(lanes, ";")
    end
    local _, count = xml:gsub("<laneSection[%s>]", "")
    if count == 0 or count ~= #sections then error("OpenDRIVE lane sections unavailable") end
    for road_header, road in xml:gmatch("<road(%s[^>]*)>(.-)</road>") do
        local link = road:match("^%s*<link%s*>(.-)</link>")
        if link then
            local id = xml_attributes(road_header).id
            if not id then error("OpenDRIVE road ID unavailable") end
            for target in link:gmatch("<successor(%s[^>]*)>") do
                successors[#successors+1] = id .. ":" .. canonical_tag("road_successor", target)
            end
        end
    end
    for junction in xml:gmatch("<junction%s[^>]*>(.-)</junction>") do
        for connection_header, connection in junction:gmatch("<connection(%s[^>]*)>(.-)</connection>") do
            local attrs = xml_attributes(connection_header)
            if not attrs.incomingRoad or not attrs.connectingRoad then error("OpenDRIVE junction roads unavailable") end
            for link in connection:gmatch("<laneLink(%s[^>]*)>") do
                local prefix = table.concat({attrs.incomingRoad, attrs.connectingRoad, attrs.contactPoint or ""}, ":")
                successors[#successors+1] = prefix .. ":" .. canonical_tag("junction_lane_link", link)
            end
        end
    end
    table.sort(successors)
    return {sections = table.concat(sections, ";"), successors = table.concat(successors, "|")}
end

local function topology_snapshot(read, world, editor, include_lanes)
    local snapshot = {roads = {}, connections = {}, missing = {}}
    local core = {}
    editor.m_Core.Map_Road:ForEach(function(_, item)
        local road = item:get()
        core[road.RoadId] = road
    end)
    local actors = actor_index(read.level, world, true)
    for _, row in ipairs(read.roads) do
        local id = row.road_id
        local actor = actors[tonumber(id)]
        local road = core[tonumber(id)]
        local data = {template_key = row.template_key, geometry = geometry_stamp(road, true), sides = {}}
        local profile_ok, profile = pcall(profile_stamp, road)
        if profile_ok then data.longitudinal_profile = profile
        else difference(snapshot.missing, "unavailable", "longitudinal_profile", id, error_text(profile)) end
        local structures, unavailable, origins = road_structure.topology(actor)
        if structures then data.structures = structures
        else difference(snapshot.missing, "unavailable", "structures", id, unavailable) end
        data.structure_origins = origins
        snapshot.roads[id] = data
        for _, side in ipairs(include_lanes and {"Right", "Left"} or {}) do
            local ok, value = pcall(function()
                if side == "Left" and actor.m_LeftRoadID == actor.m_RightRoadID then return false end
                local source = actor["m_strOpenDRIVE_" .. side]
                if side == "Left" and actor.m_LeftRoadID and actor.m_LeftRoadID < 0 and
                    (not source or source:ToString() == "") then return false end
                return xodr_topology(source:ToString())
            end)
            if ok then data.sides[side] = value else
                difference(snapshot.missing, "unavailable", "opendrive", id, side .. ": " .. error_text(value))
            end
        end
    end

    local physical, links = pcall(M.connections, read.level, true, world)
    local merged, indexed, proof = pcall(M.connections, read.level, true, world, editor, true)
    if not physical then difference(snapshot.missing, "unavailable", "physical_connections", nil, "BaseRampObject") end
    if not merged then difference(snapshot.missing, "unavailable", "reciprocal_connections", nil, "RampManager.Map_Ramps") end
    if not merged and not physical then return snapshot end
    for main, edges in pairs(merged and indexed or links) do
        for _, edge in ipairs(edges) do
            local ramp = edge.ramp_road_id
            local key = main .. "/" .. ramp
            if snapshot.connections[key] then
                difference(snapshot.missing, "unavailable", "ramp_relationship", main, "ambiguous", ramp)
                snapshot.connections[key].ambiguous = true
            else
                local references_known = snapshot.roads[main] ~= nil and snapshot.roads[ramp] ~= nil
                local direction = edge.direction ~= "unknown" and edge.direction or nil
                local station = edge.native_station_m
                snapshot.connections[key] = {main = main, ramp = ramp, station = station,
                    direction = direction, side = edge.side}
                if not references_known then difference(snapshot.missing, "unavailable", "ramp_relationship", main, "road_missing", ramp) end
                if not direction then difference(snapshot.missing, "unavailable", "ramp_direction", main, "native_flags_missing_or_conflicting", ramp) end
                if not finite(station) then difference(snapshot.missing, "unavailable", "ramp_station_m", main, "outMainRoadS", ramp) end
                if not edge.side then difference(snapshot.missing, "unavailable", "ramp_side", main, "physical_connection_missing", ramp) end
                if merged and not edge.core_direction then
                    difference(snapshot.missing, "unavailable", "reciprocal_connections", main, "native_pair_missing", ramp)
                end
            end
        end
    end
    return snapshot, proof
end

local function checkpoints_topology(expected, current)
    local differences, status = {}, "verified"
    local function add(kind, field, road, detail, ramp, before, after)
        difference(differences, kind, field, road, detail, ramp, before, after)
        if kind == "mismatch" then status = "mismatch"
        elseif status == "verified" then status = "unverified" end
    end
    for _, item in ipairs(expected.missing) do
        add(item.kind, item.field, item.road_id, "save: " .. item.detail, item.ramp_road_id)
    end
    for _, item in ipairs(current.missing) do
        add(item.kind, item.field, item.road_id, "reload: " .. item.detail, item.ramp_road_id)
    end
    for id, road in pairs(expected.roads) do
        local after = current.roads[id]
        if not after then
            add("mismatch", "road_id", id, "missing_road")
        else
            for _, field in ipairs({"template_key", "geometry"}) do
                if road[field] ~= after[field] then add("mismatch", field, id, "changed") end
            end
            if road.longitudinal_profile and after.longitudinal_profile and
                road.longitudinal_profile ~= after.longitudinal_profile then
                add("mismatch", "longitudinal_profile", id, "changed")
            end
            if road.structures and after.structures and road.structures ~= after.structures then
                add("mismatch", "structures", id, "changed")
            end
            for _, side in ipairs({"Right", "Left"}) do
                local a, b = road.sides[side], after.sides[side]
                if a ~= nil and b ~= nil then
                    if a == false or b == false then
                        if a ~= b then add("mismatch", "section_side", id, side) end
                    else
                        if a.sections ~= b.sections then add("mismatch", "cross_section_segments", id, side) end
                        if a.successors ~= b.successors then add("mismatch", "lane_successors", id, side) end
                    end
                end
            end
        end
    end
    for id in pairs(current.roads) do
        if not expected.roads[id] then add("mismatch", "road_id", id, "extra_road") end
    end
    local function has_ramp(connections, ramp)
        for _, edge in pairs(connections) do if edge.ramp == ramp and not edge.ambiguous then return true end end
        return false
    end
    for key, edge in pairs(expected.connections) do
        local after = current.connections[key]
        if not after then
            local observed = has_ramp(current.connections, edge.ramp)
            add(observed and "mismatch" or "unavailable", "ramp_relationship", edge.main,
                observed and "observed_other_parent" or "connection_not_observed", edge.ramp)
        elseif not edge.ambiguous and not after.ambiguous then
            for _, field in ipairs({"direction", "side", "station"}) do
                local a, b = edge[field], after[field]
                if a ~= nil and b ~= nil and a ~= b and (field ~= "station" or math.abs(a - b) > 0.001) then
                    add("mismatch", field == "station" and "ramp_station_m" or "ramp_" .. field,
                        edge.main, "changed", edge.ramp, a, b)
                end
            end
        end
    end
    for key, edge in pairs(current.connections) do
        if not expected.connections[key] then
            -- A newly visible physical object may have been missing in the save
            -- read. Only two observed, incompatible parent bindings prove a difference.
            local observed = has_ramp(expected.connections, edge.ramp)
            add(observed and "mismatch" or "unavailable", "ramp_relationship", edge.main,
                observed and "observed_other_parent" or "connection_not_observed_at_save", edge.ramp)
        end
    end
    table.sort(differences, function(a, b)
        local function key(d) return table.concat({d.road_id or "", d.ramp_road_id or "", d.field, d.kind, d.detail}, "/") end
        return key(a) < key(b)
    end)
    return status, differences
end

local function snapshot_checkpoint(state, include_lanes)
    local read = read_roads(state.pawn)
    if read.level ~= state.map then fail("E_GAME_STATE", "存盘前地图已变化") end
    local snapshot = topology_snapshot(read, state.world, state.builder, include_lanes)
    -- The short-ramp observation showed a committed connection could disappear
    -- from readback before a save. Preserve that gap when we observed the edit.
    if last_edit and last_edit.main and same_object(last_edit.builder, state.builder) then
        local main, ramp = tostring(last_edit.main), tostring(last_edit.id)
        if snapshot.roads[ramp] and not snapshot.connections[main .. "/" .. ramp] then
            difference(snapshot.missing, "unavailable", "ramp_relationship", main, "recent_connection_not_observed", ramp)
        end
    end
    return snapshot
end

local function reload_observation(state, pawn, read)
    local cp, world = state.checkpoint, pawn:GetWorld()
    local map = pawn:GetFullName():match("/Game/[%w_/%-]+")
    if map ~= cp.map then fail("E_GAME_STATE", "检查点地图不匹配") end
    local level, editor = world_level(world), M.editor_in_world(world)
    if tostring(editor:GetAddress()) == state.old_editor and tostring(world:GetAddress()) == state.old_world then
        fail("E_GAME_STATE", "尚未观察到活动编辑器重建")
    end
    verify_selection(level, editor, world)
    require_editor_idle(editor, "reload", world)

    local topology, differences = "unverified", {}
    local ok, snapshot, proof = pcall(function()
        match_slot(cp, level)
        verify_reloaded_core(editor, actor_index(cp.map, world, true))
        return topology_snapshot(read or read_roads(pawn), world, editor, true)
    end)
    if ok then topology, differences = checkpoints_topology(cp.topology, snapshot)
    else
        local data = type(snapshot) == "table" and snapshot.data
        difference(differences, "unavailable", data and data.field == "actor_scope" and "actor_scope" or "checkpoint_readback",
            data and data.road_id and tostring(data.road_id), error_text(snapshot))
    end
    return level, editor, topology, differences, proof
end

local function verify_context(state, pawn, editor, proof)
    local first_verified = not state.verified_context
    local world, address = tostring(pawn:GetWorld():GetAddress()), tostring(editor:GetAddress())
    state.verified_context = world .. "/" .. address
    if state.actor_scope and world == state.old_world then
        state.actor_scope.editor = address
        -- Persist only identities witnessed by the committed, verified read.
        if proof then
            for _, before in pairs(proof.roads) do before.retired = true end
            for _, before in pairs(proof.ramps) do before.retired = true end
        end
    end
    state.pending = false
    if recovery_required and recovery_required.reload_id ~= state.id then recovery_required = nil end
    if first_verified then
        local has_origins = false
        for _, road in pairs(state.checkpoint.topology.roads) do has_origins = has_origins or road.structure_origins ~= nil end
        if has_origins then
            local actors = actor_index(nil, pawn:GetWorld(), true)
            for id, road in pairs(state.checkpoint.topology.roads) do
                local actor = actors[tonumber(id)]
                if actor and road.structure_origins and road.structures == road_structure.topology(actor) then
                    road_structure.remember(actor, road_structure.read(actor), road.structure_origins)
                end
            end
        end
    end
end

function M.operation_readback(pawn, include_slots, reload_id)
    local result
    if include_slots == "only" then
        local _, _, empty = manual_slots(world_level(pawn:GetWorld()))
        return {level = pawn:GetFullName():match("/Game/[%w_/%-]+"), available_save_slots = #empty}
    end
    if reload_id then
        local ok, read = pcall(read_roads, pawn)
        if ok then result = read
        else
            -- Keep the original operation receipt available even when the current
            -- actor/core source is incomplete. Omit the unavailable road list.
            result = {level = pawn:GetFullName():match("/Game/[%w_/%-]+"), world = tostring(pawn:GetWorld():GetAddress()),
                readback_error = {message = error_text(read)}}
        end
    else result = read_roads(pawn) end
    if include_slots then
        local ok, slots = pcall(function()
            local _, _, _, occupied = manual_slots(world_level(pawn:GetWorld()))
            local rows = {}
            for _, row in ipairs(occupied) do
                rows[#rows+1] = {slot = row.slot, name = row.item.ArchiveName:ToString()}
            end
            return rows
        end)
        if ok then result.slots = slots end
    end
    if reload_id then
        result.reloaded, result.topology, result.reload_status, result.topology_differences = false, "unverified", "unknown", {}
        if last_reload and last_reload.id == reload_id then
            local ok, level, editor, topology, differences, proof = pcall(reload_observation, last_reload, pawn, result.roads and result)
            if ok then
                last_reload.reloaded = true
                result.reloaded, result.topology, result.topology_differences = true, topology, differences
                if topology == "verified" and level.m_OperationTypeFirst == 8 and editor:GetOperateType() ~= 0 then
                    verify_context(last_reload, pawn, editor, proof)
                    result.reload_status = "verified"
                    result._checkpoint_origin = {context = last_reload.verified_context,
                        save_id = last_reload.save_id, reload_id = last_reload.id}
                end
            else
                result.reloaded = last_reload.reloaded == true
                difference(result.topology_differences, "unavailable", "reload_completion", nil, error_text(level))
            end
        else
            difference(result.topology_differences, "unavailable", "reload_context", nil, "reload_not_current")
        end
    end
    return result
end

function M.checkpoint_origin(context)
    if last_reload and last_reload.verified_context == context then
        return {save_id = last_reload.save_id, reload_id = last_reload.id}
    end
end

local function advance_reload(state, api)
    if state.phase == "load" then
        local ok, archive, item, actor_scope = pcall(function()
            if not active_editor(state) then fail("E_GAME_STATE", "读档前活动编辑器已变化") end
            require_editor_idle(state.builder, "reload", state.world, nil, nil, true)
            local archive, item = match_slot(state.checkpoint, state.level)
            return archive, item, preload_actor_scope(state)
        end)
        if not ok then
            if type(archive) == "table" then error(archive, 0) end
            fail("E_GAME_STATE", "读档前检查无法完成", {detail = error_text(archive)})
        end
        state.phase = "verify_load"
        state.load_attempted = true
        local previous = last_reload
        last_reload = {id = state.id, save_id = state.save_id, checkpoint = state.checkpoint,
            old_editor = state.old_editor, old_world = state.old_world, actor_scope = actor_scope, pending = true}
        local accepted, value = pcall(function() return archive:LoadGameArchive(item) end)
        if not accepted or value ~= true then
            if accepted and value == false then
                last_reload = previous
                state.load_attempted = false
            end
            fail("E_GAME_STATE", "原生读档未确认接受请求")
        end
        last_edit = nil
        road_structure.clear_provenance()
        state.next_verify, state.settle_until = api.clock() + 500, api.clock() + 4000
        return
    end
    -- An accepted native request may complete after the caller timed out.
    -- Poll the new editor, never resubmit the native load in this phase.
    local now = api.clock()
    if now < state.next_verify then return end
    state.next_verify = now + 500
    local pawn
    local ok, level, editor, topology, differences, proof = pcall(function()
        pawn = api.current_pawn()
        if not live(pawn) then fail("E_GAME_STATE", "尚未观察到活动建造角色") end
        return reload_observation(state, pawn)
    end)
    if not ok then state.last_check = error_text(level); return end
    last_reload.reloaded = true
    if level.m_OperationTypeFirst ~= 8 then
        if not state.open_requested then
            state.open_requested = true
            local opened = pcall(function() level:SetOperationTypeFirst(8) end) -- RoadNetWork_03
            if not opened then fail("E_GAME_STATE", "重载后无法打开道路设计工具栏") end
        end
        return
    end
    if editor:GetOperateType() == 0 then
        if not state.edit_requested then
            state.edit_requested = true
            local selected = pcall(function() editor:SetOperateType(1) end) -- EditGeo
            if not selected then fail("E_GAME_STATE", "重载后无法进入道路编辑模式") end
        end
        return
    end
    if topology ~= "verified" and now < state.settle_until then return end
    if topology == "verified" then verify_context(last_reload, pawn, editor, proof) end
    local ok_read, read = pcall(read_roads, pawn)
    local ids = {}
    if ok_read then for _, row in ipairs(read.roads) do ids[#ids + 1] = row.road_id end end
    return {reloaded = true, topology = topology, topology_differences = differences,
        checkpoint_id = state.save_id, save_operation_id = state.save_id, level = state.checkpoint.map,
        world = tostring(pawn:GetWorld():GetAddress()), previous_world = state.old_world, previous_editor = state.old_editor,
        editor = tostring(editor:GetAddress()), slot = state.checkpoint.slot + 1, name = state.checkpoint.identity.name, road_ids = ids}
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

local function connect_endpoint(value)
    if value ~= "head" and value ~= "tail" then fail("E_BAD_PARAMS", "道路端点无效") end
    return value == "head"
end

local function connect_road_id(value, actors)
    local id = type(value) == "string" and tonumber(value)
    if not id or tostring(id) ~= value or not live(actors[id]) then fail("E_NOT_FOUND", "未找到请求连接的道路") end
    return id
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
    if method ~= "game.reload_checkpoint" and recovery_required then
        fail("E_GAME_STATE", "预览清理未能核实，请载入检查点恢复",
            {recovery_required = true, inconsistent_road_ids = recovery_required.ids})
    end
    verify_selection(level, builder, world)
    if method ~= "game.reload_checkpoint" and (count > 1 or same_world_reload_scope(world, builder)) then
        verify_reloaded_core(builder, actor_index(map, world, true))
    end
    if last_reload and last_reload.pending then
        -- Only an explicit recovery read or another confirmed load can clear
        -- the gate. An unrelated write must not authorize its own recovery.
        if method ~= "game.reload_checkpoint" or (not last_reload.reloaded and
            not pcall(reload_observation, last_reload, pawn)) then
            fail("E_GAME_STATE", "上一检查点重载的拓扑尚未核实，请查询原重载操作或再次载入检查点",
                {reload_operation_id = last_reload.id})
        end
    end
    local needs_slot = method == "game.save" or p.backup == "slot"
    if p.backup ~= nil and p.backup ~= "slot" and p.backup ~= "none" then
        fail("E_BAD_PARAMS", "未知备份方式")
    end
    local undo = method == "edit.undo" and last_edit or nil
    if undo and undo.blocked then
        if not same_object(undo.builder, builder) or undo.pawn ~= pawn:GetFullName() then
            fail("E_GAME_STATE", "当前道路状态没有可撤销的桥接操作")
        end
        fail("E_GAME_STATE", "最近的道路编辑无法完整撤销，请载入编辑前的检查点")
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
        if method == "cross_section.apply" then
            local state = begin_apply(p, pawn, map, world, level, builder, api)
            state.capture_checkpoint = p.capture_checkpoint
            return state
        end
        require_editor_idle(builder, "preflight", world)
        if p.dry_run then return {dry_run = true, ready = true} end
        return {phase = phase, method = method, level = level, builder = builder, world = world,
            pawn = pawn, map = map, current_pawn = api.current_pawn, capture_checkpoint = p.capture_checkpoint,
            key = p.template_key, before = selected_keys(builder), ready = api.clock() + 3000}
    end
    local editor = require_editor_idle(builder, "preflight", world, nil, nil, method == "game.reload_checkpoint")
    if method == "road.profile_set" then return begin_profile_edit(p, builder, pawn, world, map, level, editor, api) end
    if method == "road.structure_set" then return begin_structure_edit(p, builder, pawn, world, map, level, editor, api) end
    if method == "road.connect" then
        if not api.foreground() then fail("E_GAME_STATE", "游戏窗口需要保持前台") end
        local actors = actor_index(map, world)
        local source, target = connect_road_id(p.from_road_id, actors), connect_road_id(p.to_road_id, actors)
        local source_head, target_head = connect_endpoint(p.from_end), connect_endpoint(p.to_end)
        if source == target then fail("E_BAD_PARAMS", "连接需要两条道路") end
        if p.dry_run then return {dry_run = true, ready = true} end
        return {method = method, phase = "connect_prepare", builder = builder, world = world, level = level,
            map = map, pawn = pawn, current_pawn = api.current_pawn, params = p,
            before = actors, stamps = capture_stamps(builder, actors),
            source = source, target = target, source_head = source_head, target_head = target_head,
            original_id = builder:GetEditRoadId(), original_geo = builder:GetEditGeoIndex(),
            mode = source_head and 9 or 10}
    end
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
    if method == "road.diverge" and p.destination ~= nil then
        local target = p.destination
        if type(target) ~= "table" or type(target.road_id) ~= "string" or
            (target.side ~= "Right" and target.side ~= "Left") then
            fail("E_BAD_PARAMS", "匝道目的道路参数无效")
        end
        p.destination_id = tonumber(target.road_id)
        if p.destination_id == p.parent then fail("E_BAD_PARAMS", "匝道目的道路必须与出发道路不同") end
        if not p.destination_id or tostring(p.destination_id) ~= target.road_id or not live(before[p.destination_id]) then
            fail("E_NOT_FOUND", "当前关卡未找到目的道路")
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
    local destination_connections = p.destination_id and connection_stamp(map, p.destination_id, world, builder)
    local profile
    if deleting then
        if not api.remove_element then fail("E_GAME_STATE", "桥接未适配当前删除确认回调") end
        check_ramp_parent(undo, builder, map, before)
        delete_target(builder, map, before[p.parent], p.parent, undo and undo.main)
    elseif not undo then
        profile = template(p.template_key, p.road_class or M.class_name(p.native_class), p.design_speed_kmh, p.ramp_lanes)
        if extension then extension_base(builder, map, before[p.parent], p, profile, api) end
    end
    if uses_pointer then validate_pointer_points(pawn, p.points, extension, api, "viewport_preflight") end
    return {phase = phase, ready = api.clock() + 3000, capture_checkpoint = p.capture_checkpoint,
        method = method, params = p, pawn = pawn, map = map, level = level, builder = builder,
        world = world, current_pawn = api.current_pawn,
        before = before, stamps = capture_stamps(builder, before), uses_pointer = uses_pointer, branch = branch, extension = extension, profile = profile,
        deleting = deleting, undo = undo, native_undo = use_native, parent_before = parent_before,
        destination_connections = destination_connections,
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
    mouse(state.pawn, p.points, 2, api)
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

local function ramp_status(link, main, direction, side)
    if not link then return "missing" end
    if link.main_road_id ~= tostring(main) then return "different_parent" end
    if link.direction == "unknown" then return "direction_unverified" end
    if link.direction ~= direction then return "opposite_direction" end
    if link.native_station_m == nil then return "station_unverified" end
    if link.side ~= side then return "side_unverified" end
    return "verified"
end

local function ramp_readback(state, current, actor, api)
    local receipt = state.ramp_receipt
    local p, id = state.params, state.preview_id
    local parent = p.parent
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
    local link, status
    if p.destination_id then
        local finish, duplicate
        for _, observed in ipairs(matches) do
            if observed.main_road_id == tostring(parent) then
                duplicate = duplicate or link ~= nil
                link = observed
            elseif observed.main_road_id == tostring(p.destination_id) then
                duplicate = duplicate or finish ~= nil
                finish = observed
            end
        end
        if duplicate or #matches > 2 then status = "ambiguous"
        elseif #matches > (link and 1 or 0) + (finish and 1 or 0) then status = "different_parent"
        else
            status = ramp_status(link, parent, receipt.requested_direction, p.side)
            if status == "verified" then status = ramp_status(finish, p.destination_id, "entry", p.destination.side) end
            if status == "verified" and (link.core_direction ~= "exit" or finish.core_direction ~= "entry") then
                status = "direction_unverified"
            end
        end
        if finish then receipt.native_destination_station_m = finish.native_station_m end
    elseif #matches > 1 then status = "ambiguous"
    else
        link = matches[1]
        status = ramp_status(link, parent, receipt.requested_direction, p.side)
    end
    receipt.main_road_id = link and link.main_road_id or nil
    receipt.native_station_m = link and link.native_station_m or nil
    receipt.connection_status = status

    local affected, seen = {receipt.ramp_road_id}, {[receipt.ramp_road_id] = true}
    for _, observed in ipairs(matches) do
        if current[tonumber(observed.main_road_id)] and not seen[observed.main_road_id] then
            affected[#affected + 1] = observed.main_road_id
            seen[observed.main_road_id] = true
        end
    end
    receipt.affected_road_ids = affected
    if receipt.connection_status ~= "verified" and api.clock() < state.ready then return end
    road_structure.remember_automatic(actor)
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
            requested_destination_road_id = p.destination_id and tostring(p.destination_id) or nil,
            affected_road_ids = {tostring(created)}, connection_status = "unverified",
            connection_coverage = "live_native_objects"}
    end
    check_scope(state, current, created, p.parent, p.destination_id)
    if not live(actor) or actor.m_CrossSectionKey:ToString() ~= state.profile.key or
        (p.parent and not live(current[p.parent])) or (p.destination_id and not live(current[p.destination_id])) then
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
    road_structure.remember_automatic(actor)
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

local function destination_preview_failure(state)
    local p = state.params
    local actors = actor_index(state.map, state.world)
    check_scope(state, actors, state.preview_id, p.parent, p.destination_id)
    state.verify_missing_preview = true
    fail("E_NOT_APPLIED", "游戏未执行该操作，也没有给出提示",
        {destination_preview_failed = true, before = {road_ids = road_ids(state.stamps)}, after = {road_ids = road_ids(actors)}})
end

local function verify_destination_cleanup(state)
    local p = state.params
    local actors = actor_index(state.map, state.world)
    local ids = {}
    for _, id in ipairs({p.parent, p.destination_id, state.preview_id}) do
        local ok, stamp = pcall(road_stamp, state.builder, actors[id], id)
        local matches = ok and stamp == state.stamps[id]
        if id == state.preview_id and not state.stamps[id] then
            matches = not actors[id] and not core_road(state.builder, id)
        elseif matches then
            local before = id == p.parent and state.parent_before.connections or state.destination_connections
            local read, connections = pcall(connection_stamp, state.map, id, state.world, state.builder)
            matches = read and connections == before
        end
        if not matches then ids[#ids + 1] = tostring(id) end
    end
    return ids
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
        if p.destination_id then destination_preview_failure(state) end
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

local function slot_name(receipt)
    local item = receipt.archive:GetGameArchive(false, receipt.level_id, receipt.slot)
    if live(item) and item.bValid == true and item.FilePath:ToString() ~= "" then
        local name = item.ArchiveName:ToString()
        if name ~= "" then return name end
    end
end

local function advance_save(state, api)
    if state.phase == "save_ready" then
        if not active_editor(state) then fail("E_GAME_STATE", "存档前关卡或编辑器已变化") end
        if not state.level:IsCanSave() and api.clock() < state.ready then return end
        if state.method ~= "cross_section.select" and state.method ~= "cross_section.apply" then
            require_editor_idle(state.builder, "pre_backup", state.world)
        end
        local receipt = available_save(state.level)
        if state.capture_checkpoint then
            local ok, snapshot = pcall(snapshot_checkpoint, state)
            if not ok then
                fail("E_GAME_STATE", "存盘前无法读取检查点快照",
                    {saved = false, checkpoint = {available = false, reason = "snapshot_unavailable"}, detail = error_text(snapshot)})
            end
            if #snapshot.missing > 0 then
                fail("E_GAME_STATE", "无法取得完整的存盘前快照",
                    {saved = false, checkpoint = {available = false, reason = "snapshot_incomplete"},
                        topology_differences = snapshot.missing})
            end
            state.saved_snapshot = {map = state.map, context = tostring(state.world:GetAddress()) .. "/" .. tostring(state.builder:GetAddress()),
                archive = tostring(receipt.archive:GetAddress()), level_id = receipt.level_id, slot = receipt.slot, topology = snapshot}
        end
        state.save_attempted = true
        state.receipt = begin_save(receipt)
        state.phase, state.ready = "backup", api.clock() + 5000
        return
    end

    local receipt = state.receipt
    local ok, name = pcall(slot_name, receipt)
    name = ok and name or nil
    local checkpoint, differences = state.saved_snapshot, nil
    local reason = name and "reload_not_supported" or "slot_readback_unavailable"
    if checkpoint then
        local verified, identity = pcall(slot_identity, receipt.archive, receipt.level_id, receipt.slot)
        reason = "slot_identity_unverified"
        if verified and name == identity.name then
            -- Save can bake OpenDRIVE for the first time. Capture the baked
            -- lanes only after proving the editor still holds the pre-save roads
            -- and ramp relationships. Pre-bake lane data is not comparable.
            local read, after = pcall(function()
                if not active_editor(state) then fail("E_GAME_STATE", "存盘期间编辑器已变化") end
                require_editor_idle(state.builder, "post_backup", state.world,
                    state.method == "cross_section.apply" and state.id or nil)
                return snapshot_checkpoint(state, true)
            end)
            if read then
                local topology
                topology, differences = checkpoints_topology(checkpoint.topology, after)
                if topology == "verified" then
                    checkpoint.identity, checkpoint.topology = identity, after
                    state.backup_checkpoint = checkpoint
                else reason = "saved_topology_" .. topology end
            else
                reason = "saved_topology_unverified"
                differences = {{kind = "unavailable", field = "checkpoint_readback", detail = error_text(after)}}
            end
        end
    end
    if (not name or (checkpoint and not checkpoint.identity)) and api.clock() < state.ready then return end

    local result = {saved = true, slot = receipt.slot + 1, name = name,
        topology_differences = not state.backup_checkpoint and differences or nil,
        checkpoint = {available = state.backup_checkpoint ~= nil, reason = not state.backup_checkpoint and reason or nil},
        _checkpoint = state.backup_checkpoint}
    if state.method == "game.save" then return result end
    state.backup_name = name
    if not name or (checkpoint and not checkpoint.identity) then
        fail("E_GAME_STATE", "原生已存盘，无法登记可恢复备份", result)
    end
    state.phase = "editor"
end

local function connection_record_matches(info, state, connector)
    return info.ConnectRoadId == connector and info.PredecessorDualId == state.source
        and info.SuccessorDualId == state.target and info.PredecessorIsHead == state.source_head
        and info.SuccessorIsHead == state.target_head
end

local function has_connector_records(state, id, manager)
    local from, to, head, tail, evidence = nil, nil, nil, nil, {}
    local function observe(owner, side, info)
        evidence[#evidence + 1] = {road_id = tostring(owner), side = side, connector = info.ConnectRoadId,
            predecessor = info.PredecessorDualId, predecessor_head = info.PredecessorIsHead,
            successor = info.SuccessorDualId, successor_head = info.SuccessorIsHead}
        return connection_record_matches(info, state, id)
    end
    manager.Map_ConnectRoads:ForEach(function(key, entry)
        local row = entry:get()
        if key == state.source then
            from = observe(key, state.source_head and "head" or "tail", state.source_head and row.HeadConnect or row.TailConnect)
        elseif key == state.target then
            to = observe(key, state.target_head and "head" or "tail", state.target_head and row.HeadConnect or row.TailConnect)
        elseif key == id then
            head = observe(key, "head", row.HeadConnect)
            tail = observe(key, "tail", row.TailConnect)
        end
    end)
    return from and to and head and tail, evidence
end

local function connector_paths(state, connector, api)
    -- The alternative readback is confined to the tested single-lane ramp
    -- flow. The native candidate already proved the two physical end labels.
    if state.source_head or not state.target_head then return end
    local lane = function(id) return {road_id = tostring(id), od_lane_id = -1} end
    local result = api.connector_paths({{from = lane(state.source), to = lane(connector)},
        {from = lane(connector), to = lane(state.target)}})
    local paths = result and result.lane_routes
    if not paths or #paths ~= 2 then return nil, paths end
    for _, route in ipairs(paths) do
        if route.reachable ~= true or not route.graph_path or #route.graph_path ~= 2 or
            route.graph_path[1] ~= route.from_graph_lane or route.graph_path[2] ~= route.to_graph_lane or
            route.from_graph_lane == route.to_graph_lane then return nil, paths end
    end
    return paths[1].to_graph_lane == paths[2].from_graph_lane, paths
end

local function preview_connector(state)
    local id
    state.builder.m_Core.Map_Road:ForEach(function(_, entry)
        local candidate = entry:get().RoadId
        if not state.before[candidate] then
            if id then fail("E_GAME_STATE", "原生端点连接出现多条新路") end
            id = candidate
        end
    end)
    return id
end

local function cancel_unsubmitted_connect(state)
    local b = state.builder
    if not live(state.pawn) or not state.pawn:IsLocallyControlled() or b:IsDragging() or dialog_in_view() then
        return false
    end
    local function owns_selection(id)
        return id == state.original_id or id == state.source or id == state.preview_id
    end
    if not owns_selection(b:GetEditRoadId()) then return false end
    local selected_before = state.level:GetSelectedActor()
    b:CancelOperate()
    if not owns_selection(b:GetEditRoadId()) then return false end
    local selected_after = state.level:GetSelectedActor()
    if live(selected_after) then
        if not same_object(selected_before, selected_after) then return false end
        state.level:ClearSelectedActor()
        if live(state.level:GetSelectedActor()) then return false end
    end
    -- CancelOperate may return to EditGeo and retain the source selection.
    b.m_Core.EditRoadId = state.original_id
    b.m_Core.EditGeoIndex = state.original_geo
    if b:GetEditRoadId() ~= state.original_id or b:GetEditGeoIndex() ~= state.original_geo then return false end
    verify_selection(state.level, b, state.world)
    require_editor_idle(b, "connect_cleanup", state.world)
    check_scope(state, actor_index(state.map, state.world))
    return preview_connector(state) == nil
end

local function direct_connect_widget(state, api)
    local component = state.builder.m_GeoEdit
    local geo_class = StaticFindObject("/Script/DSGame.RoadGeoEditComponent")
    local widget_class = StaticFindObject("/Script/DSGame.ScreenPointWidgetComponent")
    if not live(component) or not live(geo_class) or not live(widget_class) then
        fail("E_GAME_STATE", "无法读回原生端点连接组件")
    end
    local address = api.direct_connect_candidate(component:GetAddress(), geo_class:GetAddress(), widget_class:GetAddress(),
        state.source, state.source_head, state.target, state.target_head)
    if not address then return end
    for _, widget in ipairs(FindAllOf("ScreenPointWidgetComponent") or {}) do
        if live(widget) and widget:GetAddress() == address then return component, widget end
    end
end

local function advance_connect(state, api)
    local b = state.builder
    if state.phase == "connect_prepare" then
        require_editor_idle(b, "preflight", state.world)
        check_scope(state, actor_index(state.map, state.world))
        local road = core_road(b, state.source)
        if not road or #road.Geometries < 1 then fail("E_GAME_STATE", "未读到可连接的原生道路线形") end
        state.selected = true
        b.m_Core.EditRoadId = state.source
        b.m_Core.EditGeoIndex = state.source_head and 0 or (#road.Geometries - 1)
        if not b:CanOperate(state.mode) then fail("E_GAME_STATE", "原生编辑器禁止当前端点连接") end
        b:SetOperateType(state.mode)
        if b:GetOperateType() ~= state.mode or b:GetEditRoadId() ~= state.source then
            fail("E_GAME_STATE", "原生端点连接选区未就绪")
        end
        b:DirectConnectRoad(false, state.source_head)
        state.phase, state.ready = "connect_candidate", api.clock() + 1500
        return
    end
    if state.phase == "connect_candidate" then
        check_scope(state, actor_index(state.map, state.world))
        local component, widget = direct_connect_widget(state, api)
        if not widget then
            if api.clock() < state.ready then return end
            fail("E_GAME_STATE", "原生编辑器没有生成与这两个端点匹配的连接候选")
        end
        component:OnDirectConnectPointReleased(widget)
        state.phase, state.ready = "connect_preview", api.clock() + 1500
        return
    end
    if state.phase == "connect_preview" then
        local connector = preview_connector(state)
        if connector then state.preview_id = connector end
        -- The exact widget selects the two endpoints. Core reciprocal records
        -- are a committed readback, even when native sync flags are already ready.
        if connector and b:GetEditRoadId() == connector and b:IsCanPushRoads() then
            submit(state, connector, state.source, state.target)
            state.phase, state.ready = "connect_readback", api.clock() + 5500
            return
        end
        if api.clock() < state.ready then return end
        fail("E_GAME_STATE", "原生端点连接预览未准备好提交", {preview_road_id = connector and tostring(connector),
            edit_road_id = b:GetEditRoadId(), can_push = b:IsCanPushRoads()})
    end
    local actors = actor_index(state.map, state.world)
    local connector = state.preview_id
    local verified, evidence = has_connector_records(state, connector, b.m_Core.ConnectRoadManager)
    local live_verified, live_evidence = has_connector_records(state, connector, b.m_ConnectRoadManager)
    local method, paths
    if verified or live_verified then method = "native_records" end
    if not method and live(actors[connector]) and M.class_name(actors[state.source].m_eRoadCustomType) == "Ramp"
        and M.class_name(actors[state.target].m_eRoadCustomType) == "Ramp"
        and M.class_name(actors[connector].m_eRoadCustomType) == "Ramp" then
        local reachable
        reachable, paths = connector_paths(state, connector, api)
        if reachable then method = "native_lane_paths" end
    end
    if live(actors[connector]) and method then
        check_scope(state, actors, connector, state.source, state.target)
        return {road_id = tostring(connector), from_road_id = tostring(state.source), to_road_id = tostring(state.target),
            affected_road_ids = {tostring(state.source), tostring(state.target), tostring(connector)}, verification = method}
    end
    if api.clock() >= state.ready then
        if live(actors[connector]) then
            check_scope(state, actors, connector, state.source, state.target)
            return {effect = "partial", road_id = tostring(connector), from_road_id = tostring(state.source),
                to_road_id = tostring(state.target), verification = "native_road_visible",
                affected_road_ids = {tostring(state.source), tostring(state.target), tostring(connector)}}
        end
        fail("E_GAME_STATE", "未读到原生端点连接的双向记录", {submitted = true, connector_road_id = tostring(connector),
            road_visible = false, observed_connections = evidence, observed_live_connections = live_evidence, observed_lane_paths = paths})
    end
end

function M.advance(state, api)
    if state.method == "game.reload_checkpoint" then return advance_reload(state, api) end
    if state.phase == "editor" and state.backup_checkpoint then match_slot(state.backup_checkpoint, state.level) end
    local before_edit = state.phase == "editor" or state.phase == "save_ready"
    if not active_editor(state, before_edit) then fail("E_GAME_STATE", "操作期间活动关卡或编辑器已切换") end
    if state.method == "road.profile_set" then return advance_profile(state, api) end
    if state.method == "road.structure_set" then return advance_structure(state, api) end
    if state.method == "road.connect" then return advance_connect(state, api) end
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
            road_structure.remember_automatic(actor)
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
    if state.phase == "save_ready" or state.phase == "backup" then return advance_save(state, api) end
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
        if state.uses_pointer then
            validate_pointer_points(state.pawn, state.params.points, state.extension, api, "viewport_preflight")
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
        mouse(state.pawn, state.params.points, state.index, api)
        state.ready = api.clock() + 240
        state.phase = "click"
        return
    end
    if api.clock() < state.ready then return end
    if state.phase == "extend_click" then
        validate_pointer_points(state.pawn, state.params.points, true, api, "before_first_click")
        return commit_extension(state, api)
    end
    if state.index == 1 then
        validate_pointer_points(state.pawn, state.params.points, false, api, "before_first_click")
    else
        pointer_position(state.pawn, state.params.points, state.index, api, "before_click")
    end
    local first_before = builder.m_CreateParams.bFirst_Click
    state.has_started = true
    state.preview_entered = true
    -- Steam's creation gesture runs through the pawn's press and release handlers.
    state.pawn:BroadcastMouseLeftPressed({})
    state.pawn:BroadcastMouseLeftReleased({})
    if state.index == 1 then
        local hit = builder.m_CreateParams
        if first_before == false and hit.bFirst_Click == false then
            if state.params.destination_id then destination_preview_failure(state) end
            local pre, post = unchanged_preview(state)
            pre.first_click, post.first_click = first_before, hit.bFirst_Click
            state.verify_missing_preview = true
            not_applied(pre, post)
        end
        if not hit.bFirst_Click or hit.bCreateRamp ~= state.branch then
            fail("E_GAME_STATE", "原生工具未按请求吸附起点", {
                first_click = hit.bFirst_Click == true, create_ramp = hit.bCreateRamp == true,
                expected_ramp = state.branch, edit_road_id = builder:GetEditRoadId(),
                operation_mode = builder:GetOperateType()})
        end
    end
    local edited = builder:GetEditRoadId()
    if edited >= 0 then
        if state.before[edited] and edited ~= state.params.parent and edited ~= state.params.destination_id then
            fail("E_GAME_STATE", "命中请求范围外的既有道路")
        end
        if not state.before[edited] then state.preview_id = edited end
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
    if state.backup_checkpoint and type(result) == "table" then
        if ok then result._checkpoint = state.backup_checkpoint
        else
            result.data = result.data or {}
            result.data._checkpoint, result.data.saved = state.backup_checkpoint, true
        end
    end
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
            preview_entered = state.preview_entered == true or state.did_submit == true,
            observation_unavailable = true, recovery = "operation_get",
            saved = state.backup_checkpoint and true or nil, _checkpoint = state.backup_checkpoint}}
end

function M.complete(state, ok, details)
    if state.method == "game.reload_checkpoint" then
        if not ok and type(details) == "table" then
            details.data = details.data or {}
            details.data.load_attempted, details.data.last_check = state.load_attempted == true, state.last_check
            if last_reload and last_reload.id == state.id and last_reload.reloaded then
                details.data.reloaded, details.data.topology = true, "unverified"
                details.data.topology_differences = {{kind = "unavailable", field = "reload_completion", detail = "readback_interrupted"}}
            end
        end
        return
    end
    if state.method == "game.save" then
        if not ok and type(details) == "table" then
            details.data = details.data or {}
            if state.receipt then
                details.data.saved, details.data.slot = true, state.receipt.slot + 1
                details.data.checkpoint = {available = false, reason = "save_readback_interrupted"}
            elseif not state.save_attempted then details.data.saved = false end
        end
        return
    end
    local entered = state.preview_entered or state.selected or state.did_submit or state.prepared or state.extension and state.has_started
    if not ok and type(details) == "table" and entered then
        details.data = details.data or {}
        details.data.preview_entered = true
    end
    local verified, active = pcall(active_editor, state)
    if state.method == "road.structure_set" then
        if state.pressed_window then
            structure_pointer(state, 2)
            state.pressed_window = nil
        end
        if state.selected and verified and active and not state.closed then pcall(close_structure_editor, state) end
        if state.did_submit then
            last_edit = {blocked = true, builder = state.builder, pawn = state.pawn:GetFullName(), operation = state.method}
        end
        if not ok and type(details) == "table" then
            details.data = details.data or {}
            details.data.submitted = state.did_submit == true
        end
        return
    end
    if state.method == "road.profile_set" then
        local cleanup_verified = false
        if state.selected and verified and active and not ok then
            local b = state.builder
            local cleaned, unchanged = pcall(function()
                if state.dragging and live(state.widget) and b:IsDragging() and b:GetEditRoadId() == state.id then
                    b:EditElevation_Completed(state.widget)
                end
                if b:GetEditRoadId() == state.id then b:CancelOperate() end
                if b:GetEditRoadId() == -1 then b:SetOperateType(state.original_mode) end
                require_editor_idle(b, "profile_cleanup", state.world)
                check_scope(state, actor_index(state.map, state.world), state.id)
                return profile_stamp(core_road(b, state.id)) == state.initial_stamp
            end)
            cleanup_verified = cleaned and unchanged
        end
        if state.did_submit or (state.selected and not cleanup_verified) then
            last_edit = {blocked = true, builder = state.builder, pawn = state.pawn:GetFullName(), operation = state.method}
        end
        if not ok and type(details) == "table" then
            details.data = details.data or {}
            details.data.submitted = state.did_submit == true
            if state.selected and not state.did_submit then details.data.cleanup_verified = cleanup_verified end
        end
        return
    end
    if state.method == "road.connect" then
        local cleanup_verified
        if verified and active and state.selected then
            if not state.did_submit then
                local cleaned, result = pcall(cancel_unsubmitted_connect, state)
                cleanup_verified = cleaned and result == true
            else
                local b = state.builder
                local id = b:GetEditRoadId()
                if id == state.source or id == state.preview_id then pcall(function() b:CancelOperate() end) end
            end
        end
        if state.did_submit then
            last_edit = {blocked = true, builder = state.builder, pawn = state.pawn:GetFullName(), operation = state.method}
        end
        if not ok and type(details) == "table" then
            details.data = details.data or {}
            details.data.submitted = state.did_submit == true
            if state.selected and not state.did_submit then details.data.cleanup_verified = cleanup_verified == true end
        end
        return
    end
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
        local blocked = (state.branch and (ok or state.ramp_receipt ~= nil)) or
            (ok and state.method == "cross_section.apply" and state.confirmed)
        if blocked or (ok and state.record) then
            local record = state.record or {}
            if blocked then
                record.blocked = true
            else
                record.history = finish_step(state, record.id)
                record.can_remove = record.stamp and state.method == "road.create" and not state.extension
                if not record.history and not record.can_remove then return end
            end
            record.builder = state.builder
            record.pawn = state.pawn:GetFullName()
            record.operation = state.method
            last_edit = record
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
                if selected >= 0 and selected ~= id and selected ~= state.params.destination_id and selected ~= state.preview_id then
                    return false
                end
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
        if state.params and state.params.destination_id and state.has_started and not state.did_submit and type(details) == "table" then
            details.data = details.data or {}
            local checked, ids = pcall(verify_destination_cleanup, state)
            local all_ids = {tostring(state.params.parent), tostring(state.params.destination_id)}
            if state.preview_id then all_ids[#all_ids + 1] = tostring(state.preview_id) end
            ids = checked and ids or all_ids
            local scope_ok, scope_error = pcall(function()
                check_scope(state, actor_index(state.map, state.world), state.preview_id, state.params.parent, state.params.destination_id)
            end)
            if not scope_ok and type(scope_error) == "table" and scope_error.data and scope_error.data.road_id then
                details.code, details.message = scope_error.code, scope_error.message
                details.data.road_id = scope_error.data.road_id
            end
            local idle = cleaned and pcall(require_editor_idle, state.builder, "preview_cleanup", state.world)
            details.data.cleanup_verified = idle == true and checked and #ids == 0 and scope_ok
            if not details.data.cleanup_verified then
                details.data.inconsistent_road_ids = ids
                details.data.recovery_required = true
                details.data.effect = "unknown"
                recovery_required = {ids = ids, reload_id = last_reload and last_reload.id}
                last_edit = nil
            end
        elseif state.verify_missing_preview and type(details) == "table" then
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
            if entered then details.data.preview_entered = true end
        end
    end
end

return M
