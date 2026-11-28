local M = {}
local last_edit

local function fail(code, message, data)
    error({code = code, message = message, data = data}, 0)
end

local function live(object)
    return object and object:IsValid()
end

local function in_world(class, map)
    for _, object in ipairs(FindAllOf(class) or {}) do
        if live(object) and object:GetFullName():find(map .. ".", 1, true) then return object end
    end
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

local function templates()
    local resources = FindFirstOf("ResourceManage")
    if not live(resources) then fail("E_GAME_STATE", "原生道路模板尚未加载") end
    local result = {}
    for _, entry in ipairs(resources:GetCrossSections()) do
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
    fail("E_BAD_PARAMS", "模板的道路等级或设计速度与请求不匹配")
end

local function same_level(actor, level)
    local outer = actor:GetOuter()
    return live(outer) and outer:GetAddress() == level
end

function M.road_actors(map, level)
    local candidates, seen, duplicates = {}, {}, {}
    if not map then return candidates end
    for _, actor in ipairs(FindAllOf("DualRoadGeom") or {}) do
        if live(actor) and actor.m_RightRoadID >= 0 and actor:GetFullName():find(map .. ".", 1, true) and
            (not level or same_level(actor, level)) then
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

local function actor_index(map, reload_level)
    local roads = {}
    for _, actor in ipairs(M.road_actors(map, reload_level)) do
        local id = actor.m_RightRoadID
        if roads[id] then
            if reload_level then return nil, "读档时原生道路编号尚未唯一" end
            fail("E_NATIVE_REJECTED", "原生道路编号重复")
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

local function straight_elevation(road)
    if not road then return end
    local elevations = road.Elevations
    if elevations.bUseHermite or #elevations.ControlPoints ~= 2 or #elevations.Curves ~= 1 or
        elevations.HeadForbiddenZone.bUsed or elevations.TailForbiddenZone.bUsed then return end
    local first, last, curve
    elevations.ControlPoints:ForEach(function(i, entry)
        if i == 1 then first = entry:get() else last = entry:get() end
    end)
    elevations.Curves:ForEach(function(_, entry) curve = entry:get() end)
    if first and last and curve and first.S == 0 and curve.S == 0 and last.S > 0 and curve.C == 0 and curve.D == 0 then
        return first, last, curve
    end
end

local function independent(builder, map, actor, id, permitted_main)
    if not live(actor) then fail("E_NOT_FOUND", "道路不存在") end
    if actor.m_PredecessorRoadIds >= 0 or actor.m_SuccessorRoadIds >= 0 then
        fail("E_NATIVE_REJECTED", "该道路已有前后道路连接")
    end
    for main, ramps in pairs(M.connections(map)) do
        for _, ramp in ipairs(ramps) do
            if main == tostring(id) or
                (ramp.ramp_road_id == tostring(id) and main ~= tostring(permitted_main)) then
                fail("E_NATIVE_REJECTED", "该道路已有匝道连接")
            end
        end
    end
    local junction = false
    builder.m_Core.JunctionManager.Map_RoadPassing:ForEach(function(k, value)
        local road_id = type(k) == "userdata" and k:get() or k
        if road_id == id and #value:get().PassingJunctionIds > 0 then junction = true end
    end)
    if junction then fail("E_NATIVE_REJECTED", "该道路接入现有交叉口") end
    local separated = false
    builder.m_Core.SeparateManager.Map_Separates:ForEach(function(k, value)
        local road_id = type(k) == "userdata" and k:get() or k
        local split = value:get()
        if road_id == id or split.MainRoadId_Head == id or split.MainRoadId_Tail == id then
            separated = true
        end
    end)
    if separated then fail("E_NATIVE_REJECTED", "该道路已有分幅连接") end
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

local wide_expressway, narrow_expressway = "EXPWY_6L_34.5m", "EXPWY_4L_26m"
local wide_oneway, narrow_oneway = "EXPWY_3L_SR_34.5m_120", "EXPWY_2L_SR"

local function taper_template_geometry(profile)
    local xs, edges = {left = {}, right = {}}, {0, 0}
    local left_expr, right_expr = profile.section_expr:match("^%(([^|]*)|([^)]*)%)")
    local left, right = profile.lanes, profile.lanes
    local left_count, right_count = #left / 2, #right / 2
    if left_expr then
        left, right = parse_lanes(left_expr), parse_lanes(right_expr)
        left_count, right_count = #left, #right
    end
    for i = 1, left_count do
        local lane = left[left_count - i + 1]
        xs.left[i] = {id = tostring(i), type = lane.type, width_m = lane.width_m}
        edges[1] = edges[1] + lane.width_m
    end
    for i = 1, right_count do
        local lane = right[left_expr and i or right_count - i + 1]
        xs.right[i] = {id = tostring(-i), type = lane.type, width_m = lane.width_m}
        edges[2] = edges[2] + lane.width_m
    end
    if math.abs(edges[1] + edges[2] - profile.total_width_m) > 0.001 then
        fail("E_NATIVE_REJECTED", "原生渐变模板的边缘宽度无效")
    end
    return {xs = xs, edges = edges}
end

local function taper_stamp(builder, actors, chain)
    local stamps = {}
    for _, id in ipairs(chain) do
        local stamp = road_stamp(builder, actors[id], id)
        if not stamp then return end
        stamps[#stamps+1] = stamp
    end
    return table.concat(stamps, "\n")
end

local function prepare_taper(builder, map, actors, downstream, profile, options, api, restoring)
    local connector = tonumber(options.connector_road_id)
    if not connector or connector < 0 or connector > 2147483647 or math.floor(connector) ~= connector then
        fail("E_BAD_PARAMS", "渐变连接段编号无效")
    end
    local join = actors[connector]
    if not live(join) then fail("E_NOT_FOUND", "渐变连接段不存在") end
    local connection = join.m_RoadConnectionInfo
    local upstream = connection.PredecessorDualId
    if options.upstream ~= nil and options.upstream ~= upstream then
        fail("E_BAD_PARAMS", "指定道路并非该原生连接段的上游")
    end
    downstream = downstream or connection.SuccessorDualId
    local first, last = actors[upstream], actors[downstream]
    if upstream == connector or upstream == downstream or connector == downstream or
        not live(first) or not live(last) or connection.ConnectRoadId ~= connector or
        connection.SuccessorDualId ~= downstream or connection.PredecessorIsHead or not connection.SuccessorIsHead or
        first.m_PredecessorRoadIds >= 0 or first.m_SuccessorRoadIds ~= connector or
        join.m_PredecessorRoadIds ~= upstream or join.m_SuccessorRoadIds ~= downstream or
        last.m_PredecessorRoadIds ~= connector or last.m_SuccessorRoadIds >= 0 then
        fail("E_NATIVE_REJECTED", "需要首尾相接、两端开放的独立原生连接段")
    end
    local chain = {upstream, connector, downstream}
    local related = {[upstream] = true, [connector] = true, [downstream] = true}
    local wide_key, narrow_key = wide_expressway, narrow_expressway
    if options.upstream ~= nil then wide_key, narrow_key = wide_oneway, narrow_oneway end
    local old_key, new_key = wide_key, narrow_key
    if restoring then old_key, new_key = new_key, old_key end
    if profile.key ~= new_key or profile.native_class ~= 0 or profile.design_speed_kmh ~= 120 then
        fail("E_BAD_PARAMS", "目标模板不适用于指定的 120 km/h 原生渐变")
    end
    local lengths = {}
    for _, id in ipairs(chain) do
        local actor, road = actors[id], core_road(builder, id)
        local key = id == downstream and old_key or wide_key
        if not road or #road.Geometries ~= 1 or road.CrossSectionKey:ToString() ~= key or
            actor.m_CrossSectionKey:ToString() ~= key or actor.m_eRoadCustomType ~= 0 or
            actor.m_RSDLElementData.DesignSpeed ~= 120 then
            fail("E_NATIVE_REJECTED", "渐变三段的原生模板或线形不符合支持范围")
        end
        road.Geometries:ForEach(function(_, item) lengths[id] = api.metres(item:get().ES) end)
        if not lengths[id] or lengths[id] <= 0 then fail("E_NATIVE_REJECTED", "渐变三段里程无效") end
    end
    if options.upstream_station_m and math.abs(lengths[upstream] - options.upstream_station_m) > 0.01 then
        fail("E_BAD_PARAMS", "当前原生接缝里程与请求不一致")
    end
    if not core_road(builder, downstream).PrimaryData.bAllowModifyCross then
        fail("E_NATIVE_REJECTED", "目标道路禁止编辑横断面")
    end
    for main, ramps in pairs(M.connections(map)) do
        for _, ramp in ipairs(ramps) do
            if related[tonumber(main)] or related[tonumber(ramp.ramp_road_id)] then
                fail("E_NATIVE_REJECTED", "渐变三段不能连接既有匝道")
            end
        end
    end
    local other_connection = false
    builder.m_Core.SeparateManager.Map_Separates:ForEach(function(k, value)
        local id = type(k) == "userdata" and k:get() or k
        local split = value:get()
        if related[id] or related[split.MainRoadId_Head] or related[split.MainRoadId_Tail] then other_connection = true end
    end)
    builder.m_Core.JunctionManager.Map_Junctions:ForEach(function(_, item)
        local internal, external = false, false
        item:get().Sections:ForEach(function(_, entry)
            local section = entry:get()
            for _, id in ipairs({section.RoadId, section.Overlapping_RoadId}) do
                if related[id] then internal = true elseif id >= 0 then external = true end
            end
        end)
        if internal and external then other_connection = true end
    end)
    if other_connection then fail("E_NATIVE_REJECTED", "渐变将影响既有分幅或外部交叉口") end
    local wide, narrow = template(wide_key, 0, 120), template(narrow_key, 0, 120)
    return {chain = chain, stamp = taper_stamp(builder, actors, chain), length = lengths[connector],
        downstream_length = lengths[downstream], options = options, wide = wide, narrow = narrow,
        wide_geometry = taper_template_geometry(wide), narrow_geometry = taper_template_geometry(narrow)}
end

local function taper_preview(taper)
    local length = taper.length
    local requested = taper.options.taper_length_m
    local output = {violations = {}, width_polys = {}, standard_reference = "demo_game",
        road_id = tostring(taper.chain[3]), connector_road_id = tostring(taper.chain[2]), native_taper_length_m = length,
        warnings = {"渐变长度取现有原生连接段。互通参照里程、停车视距和标线另需核对。"}}
    local minimum = 0
    for _, side in ipairs({taper.wide_geometry.xs.left, taper.wide_geometry.xs.right}) do
        local outer
        for _, lane in ipairs(side) do if lane.type == "Driving" then outer = lane end end
        if outer then
            local width = outer.width_m
            minimum = math.max(minimum, 1.5 * width * taper.options.max_rate_denominator)
            output.width_polys[#output.width_polys+1] = {lane_id = outer.id, s0_m = 0,
                a = width, b = 0, c = -3 * width / (length * length), d = 2 * width / (length * length * length)}
        end
    end
    for _, value in ipairs({requested or length, length}) do
        if value + 1e-6 < minimum then
            output.violations[1] = {rule_id = "LD-TAPER", clause = "10.6.4 第2、3款", message = "S 形渐变长度不足",
                limit = minimum, actual = value, verified = true}
            break
        end
    end
    output.sections = {{s_start_m = 0, s_end_m = taper.downstream_length, xs = taper.narrow_geometry.xs}}
    return output
end

local function scene_outline(map, roads)
    local result = {}
    for id, actor in pairs(roads or actor_index(map)) do
        local first, last
        actor.m_RoadGeomDrawPoints_Right.RoadGeomDrawPoints_R:ForEach(function(_, entry)
            local value = entry:get()
            last = {value.S, value.Point.X, value.Point.Y, value.Point.Z}
            first = first or last
        end)
        if not last then return end
        result[id] = {key = actor.m_CrossSectionKey:ToString(), first = first, last = last,
            predecessor = actor.m_PredecessorRoadIds, successor = actor.m_SuccessorRoadIds}
    end
    return result
end

local function same_outline(before, after)
    if not before or not after then return false, "道路边界未就绪" end
    for id, row in pairs(before) do
        local current = after[id]
        if not current or current.key ~= row.key or current.predecessor ~= row.predecessor or
            current.successor ~= row.successor then return false, "道路 " .. id .. " 的模板或连接不同" end
        for _, field in ipairs({"first", "last"}) do
            for i, value in ipairs(row[field]) do
                local tolerance = i == 1 and 0.001 or 1
                if math.abs(value - current[field][i]) > tolerance then
                    return false, string.format("道路 %d 的端点数据不同 (%.6f / %.6f)", id, value, current[field][i])
                end
            end
        end
    end
    for id in pairs(after) do if not before[id] then return false, "存在额外道路 " .. id end end
    return true
end

local function prepare_split(builder, map, actors, wide, options, api, max_grade)
    local id, station = options.upstream, options.upstream_station_m
    independent(builder, map, actors[id], id)
    local source = core_road(builder, id)
    local geometry = single_straight(source)
    if not geometry or not source.PrimaryData.bAllowModify or not source.PrimaryData.bAllowModifyCross or
        source.CrossSectionKey:ToString() ~= wide.key or geometry.BS ~= 0 then
        fail("E_NATIVE_REJECTED", "自动分段需要允许编辑的单向独立直路")
    end
    local _, last, curve = straight_elevation(source)
    if not curve or math.abs(last.S - geometry.ES) > 0.1 or math.abs(curve.B * 100) > max_grade + 1e-8 then
        fail("E_NATIVE_REJECTED", "自动分段需要符合纵坡上限的单一直线纵断面")
    end
    local length = api.metres(geometry.ES)
    local a = {x = geometry.BP.Pos.X, y = geometry.BP.Pos.Y, z = curve.A}
    local dx = (geometry.EP.Pos.X - a.x) / geometry.ES
    local dy = (geometry.EP.Pos.Y - a.y) / geometry.ES
    local grade = curve.B
    local wide_geometry = taper_template_geometry(wide)
    local narrow_geometry = taper_template_geometry(template(narrow_oneway, 0, 120))
    local minimum = 1.5 * wide_geometry.xs.right[3].width_m * options.max_rate_denominator
    local span = options.taper_length_m or minimum
    if station <= 0 or span <= 0 or station + span >= length then
        fail("E_BAD_PARAMS", "渐变起点和终点必须位于既有直路内部")
    end
    local outline = scene_outline(map)
    if not outline or not outline[id] then fail("E_GAME_STATE", "等待原生道路边界生成") end
    local plan = taper_preview({chain = {id, id, id}, length = span, downstream_length = length - station - span,
        options = options, wide_geometry = wide_geometry, narrow_geometry = narrow_geometry})
    plan.connector_road_id = nil
    plan.native_station_m = station
    plan.sections = {
        {s_start_m = 0, s_end_m = station, xs = wide_geometry.xs},
        {s_start_m = station, s_end_m = station + span, xs = wide_geometry.xs},
        {s_start_m = station + span, s_end_m = length, xs = narrow_geometry.xs},
    }
    for _, width in ipairs(plan.width_polys) do width.s0_m = station end
    plan.warnings = {"分段将生成独立的连接段和下游道路。互通参照里程、停车视距和标线另需核对。"}
    local staging = {}
    local function point(s, shift)
        return {x = api.metres(a.x + dx * s + dy * shift), y = api.metres(a.y + dy * s - dx * shift),
            z = api.metres(a.z + grade * s)}
    end
    local half = math.min(16500, geometry.ES / 2)
    local center = geometry.ES / 2
    for i, offset in ipairs({19500, 34500}) do
        staging[i] = {point(center - half, offset), point(center + half, offset)}
    end
    return {id = id, start = api.cm(station), span = api.cm(span), length = geometry.ES,
        a = a, dx = dx, dy = dy, grade = grade, staging = staging, created = {}, outline = outline, plan = plan,
        stamp = road_stamp(builder, actors[id], id), wide = wide_geometry, narrow = narrow_geometry}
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
        fail("E_NATIVE_REJECTED", "该道路不允许原生删除")
    end
    if dialog_in_view() then fail("E_GAME_STATE", "请先关闭当前游戏对话框") end
    return road
end

local function begin_save(level, min_slots)
    local archive = FindFirstOf("DSGameInstanceSubsystem")
    if not live(archive) or not level:IsCanSave() then fail("E_GAME_STATE", "当前关卡不能原生保存") end
    local level_id = level:GetGameLevel()
    local empty = {}
    for i = 0, 6 do
        local item = archive:GetGameArchive(false, level_id, i)
        if live(item) and not item.bValid then empty[#empty+1] = i end
    end
    if #empty < (min_slots or 1) then fail("E_GAME_STATE", "原生写入所需的空存档槽不足") end
    local slot = empty[1]
    if not archive:SaveGameArchive(false, true, slot, nil) then
        fail("E_NATIVE_REJECTED", "游戏拒绝创建原生存档")
    end
    return {archive = archive, level_id = level_id, slot = slot}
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

local function submit(state, id, parent, expected_template, template_change)
    local builder, before, map = state.builder, state.before, state.map
    if not builder:IsCanPushRoads() then fail("E_NATIVE_REJECTED", "原生编辑器拒绝提交预览") end
    local out = {}
    builder:GetRoadsNeedSync(id, out)
    local flags = {}
    for _, item in ipairs(out) do
        local value = item:get()
        if value.X ~= id and value.X ~= parent then
            fail("E_NATIVE_REJECTED", "提交将影响请求范围外的道路")
        end
        flags[#flags + 1] = {X = value.X, Y = value.Y}
    end
    if #flags == 0 and template_change then flags[1] = {X = id, Y = 1} end
    if #flags == 0 then fail("E_NATIVE_REJECTED", "原生预览没有提交标志") end
    state.did_submit = true
    builder:SubmitDualRoads(flags)
    local current = actor_index(map)
    if not live(current[id]) or current[id].m_CrossSectionKey:ToString() ~= expected_template then
        fail("E_NATIVE_REJECTED", "提交后未读回指定道路和横断面")
    end
    for road_id in pairs(before) do
        if not current[road_id] then fail("E_NATIVE_REJECTED", "提交后道路集合意外改变") end
    end
    return current[id]
end

function M.read_templates()
    return {templates = templates()}
end

function M.begin(job, pawn, api)
    local p, method = job.params, job.method
    local map = pawn:GetFullName():match("/Game/[%w_/%-]+")
    if map ~= "/Game/Maps/Levels/MapLevel05" then
        fail("E_GAME_STATE", "原生写入当前支持已验证的百里坦途自由建造关卡")
    end
    local level = in_world("DSGameLevelSubsystem", map)
    if not level then fail("E_GAME_STATE", "关卡编辑子系统未就绪") end
    if job.method == "game.save" then
        return {phase = "save_ready", method = method, level = level, ready = api.clock() + 3000}
    end
    if not api.foreground() then fail("E_GAME_STATE", "游戏窗口需要保持前台") end
    local builder = in_world("RoadBuildingActor", map)
    if not builder then fail("E_GAME_STATE", "原生道路编辑器未就绪") end
    local before = actor_index(map)
    local undo = method == "edit.undo" and last_edit or nil
    if undo and undo.split_undo then
        if undo.pawn ~= pawn:GetFullName() or not same_outline(undo.split_undo.current, scene_outline(map)) then
            fail("E_GAME_STATE", "分段提交后的道路或当前关卡已经变化")
        end
        if job.params.dry_run then return {phase = "preview", method = method, operation = undo.operation} end
        return {phase = "save_ready", ready = api.clock() + 3000, method = method, level = level, map = map,
            pawn = pawn, builder = builder, undo = undo}
    end
    local native_taper = p.taper or (undo and undo.taper)
    if level.m_OperationTypeFirst ~= 8 or (builder:GetOperateType() == 0 and not native_taper) then
        fail("E_GAME_STATE", "请先在游戏道路面板选择一个模板，初始化原生编辑器")
    end
    if builder.m_CreateParams.bFirst_Click or builder:GetEditRoadId() >= 0 then
        fail("E_GAME_STATE", "已有未完成的道路编辑")
    end
    if method == "edit.undo" then
        if not undo or undo.pawn ~= pawn:GetFullName() or
            road_stamp(builder, before[undo.id], undo.id) ~= undo.stamp then
            fail("E_GAME_STATE", "当前道路状态没有可撤销的桥接操作")
        end
        p = {parent = undo.id}
    end
    local branch = method == "road.diverge"
    local extension = p.extend_road_id ~= nil
    if extension then
        if type(p.extend_road_id) ~= "string" or not p.extend_road_id:match("^%d+$") then
            fail("E_BAD_PARAMS", "既有道路编号无效")
        end
        p.parent = tonumber(p.extend_road_id)
        independent(builder, map, before[p.parent], p.parent)
    end
    local cross_section = method == "road.set_cross_section" or (undo and undo.operation == "road.set_cross_section")
    local deleting = method == "road.delete" or (undo and
        (undo.operation == "road.create" or undo.operation == "road.diverge"))
    local parent_before, parent_sections
    if branch and live(before[p.parent]) and #(M.connections(map)[tostring(p.parent)] or {}) == 0 then
        parent_before = road_stamp(builder, before[p.parent], p.parent, true)
        parent_sections = lane_section_count(before[p.parent])
    end
    local profile, taper, taper_result, split
    if deleting then
        if undo and undo.main and road_stamp(builder, before[undo.main], undo.main, true) ~= undo.parent_after then
            fail("E_GAME_STATE", "匝道主线已经发生变化")
        end
        delete_target(builder, map, before[p.parent], p.parent, undo and undo.main)
    elseif undo then
        if not undo.taper then independent(builder, map, before[p.parent], p.parent) end
        profile = undo.profile
    else
        profile = template(p.template_key, p.native_class, p.design_speed_kmh)
    end
    local taper_options = p.taper or (undo and undo.taper)
    if taper_options and taper_options.split_existing then
        split = prepare_split(builder, map, before, profile, taper_options, api, p.max_grade_pct)
        if job.params.dry_run then return {phase = "preview", result = split.plan} end
        if #split.plan.violations > 0 then fail("E_STANDARD_VIOLATION", "渐变段违反 LD-TAPER", split.plan) end
        p.points = split.staging[1]
    elseif taper_options then
        taper = prepare_taper(builder, map, before, p.parent, profile, taper_options, api, undo ~= nil)
        p.parent = taper.chain[3]
        if undo and taper.stamp ~= undo.taper_stamp then fail("E_GAME_STATE", "渐变三段在上次提交后已变化") end
        if not undo then
            taper_result = taper_preview(taper)
            if #taper_result.violations > 0 then
                if job.params.dry_run then return {phase = "preview", result = taper_result} end
                fail("E_STANDARD_VIOLATION", "渐变段违反 LD-TAPER", taper_result)
            end
            if taper_options.taper_length_m and math.abs(taper.length - taper_options.taper_length_m) > 0.01 then
                fail("E_BAD_PARAMS", "渐变长度须与现有原生连接段长度相符")
            end
            if job.params.dry_run then return {phase = "preview", result = taper_result} end
        end
    end
    if job.params.dry_run then return {phase = "preview", method = method, operation = undo and undo.operation} end
    return {phase = "save_ready", ready = api.clock() + 3000,
        method = method, params = p, pawn = pawn, map = map, level = level, builder = builder,
        before = before, branch = branch, extension = extension, cross_section = cross_section, profile = profile,
        deleting = deleting, undo = undo, parent_before = parent_before, parent_sections = parent_sections,
        taper = taper, taper_result = taper_result, split = split,
        index = 1}
end

local function split_reload(state, receipt, outline, response)
    local item = receipt.archive:GetGameArchive(false, receipt.level_id, receipt.slot)
    if not live(item) or not item.bValid then fail("E_GAME_STATE", "自动分段存档不存在") end
    state.reload_outline, state.reload_response = outline, response
    state.phase = "split_reload"
    state.ready = state.reload_deadline
    state.reload_source_id = state.split and state.split.id or state.undo.id
    if not state.split_failure then
        local level = state.pawn:GetOuter()
        local roads = live(level) and actor_index(state.map, level:GetAddress())
        local source = roads and roads[state.reload_source_id]
        state.reload_source_address = live(source) and source:GetAddress()
    end
    receipt.archive:LoadGameArchive(item)
end

local tapered_edges

local function commit_split(state)
    local b, map, split = state.builder, state.map, state.split
    local actors = actor_index(map)
    if road_stamp(b, actors[split.id], split.id) ~= split.stamp then fail("E_GAME_STATE", "原路在编辑期间已变化") end
    for _, road_id in ipairs({split.id, split.created[1], split.created[2]}) do
        independent(b, map, actors[road_id], road_id)
        local road = core_road(b, road_id)
        if not single_straight(road) or not straight_elevation(road) or road.CrossSectionKey:ToString() ~= wide_oneway then
            fail("E_NATIVE_REJECTED", "创建的原生道路不是独立直线")
        end
    end
    if b:GetEditRoadId() >= 0 or not b:IsCanPushRoads() then fail("E_GAME_STATE", "原生编辑器不能提交分段") end
    local id, downstream, connector = split.id, split.created[1], split.created[2]
    local links = b.m_Core.ConnectRoadManager.Map_ConnectRoads
    local roads = b.m_Core.Map_Road
    if links:Contains(id) or links:Contains(downstream) or links:Contains(connector) then
        fail("E_NATIVE_REJECTED", "分段已有原生连接记录")
    end
    local function road_at(road_id)
        local entry = roads:Find(road_id)
        return type(entry) == "userdata" and entry:get() or entry
    end
    local function set_piece(road_id, start, finish, key)
        local road = road_at(road_id)
        local g = single_straight(road)
        local first, last, curve = straight_elevation(road)
        local z0 = split.a.z + split.grade * start
        local extent = finish - start
        local function place(point, s)
            point.Pos.X = split.a.x + split.dx * s
            point.Pos.Y = split.a.y + split.dy * s
            point.Elevation = z0
        end
        road.RoadId, road.CrossSectionKey = road_id, key
        g.BS, g.ES, g.Length = 0, extent, extent
        place(g.BP, start)
        place(g.MP, (start + finish) / 2)
        place(g.EP, finish)
        first.S, first.Z, last.S, last.Z = 0, z0, extent, split.a.z + split.grade * finish
        curve.S, curve.A, curve.B = 0, z0, split.grade
    end
    b:SetOperateType(1)
    if b:GetOperateType() ~= 1 then fail("E_GAME_STATE", "未进入原生道路线形编辑模式") end
    -- The native submit path updates existing actors. Both new IDs were created by the normal road editor.
    roads:Add(downstream, road_at(id))
    roads:Add(connector, road_at(id))
    set_piece(id, 0, split.start, wide_oneway)
    set_piece(connector, split.start, split.start + split.span, wide_oneway)
    set_piece(downstream, split.start + split.span, split.length, narrow_oneway)
    local connected = {PredecessorDualId = id, PredecessorIsHead = false, SuccessorDualId = downstream,
        SuccessorIsHead = true, ConnectRoadId = connector}
    local empty = {PredecessorDualId = -1, PredecessorIsHead = false, SuccessorDualId = -1,
        SuccessorIsHead = true, ConnectRoadId = -1}
    links:Add(id, {HeadConnect = empty, TailConnect = connected})
    links:Add(downstream, {HeadConnect = connected, TailConnect = empty})
    links:Add(connector, {HeadConnect = connected, TailConnect = connected})
    b:SubmitDualRoads({{X = id, Y = 1}, {X = downstream, Y = 1}, {X = connector, Y = 1}})
    local after = actor_index(map)
    local connection = live(after[connector]) and after[connector].m_RoadConnectionInfo
    if not live(after[downstream]) or after[downstream].m_CrossSectionKey:ToString() ~= narrow_oneway or
        not connection or connection.PredecessorDualId ~= id or connection.SuccessorDualId ~= downstream or
        not tapered_edges(after[connector], split.plan.native_taper_length_m, split.wide.edges, split.narrow.edges) then
        fail("E_NATIVE_REJECTED", "原生分段的路面或连接未通过读回")
    end
    split.result_outline = scene_outline(map)
    if not split.result_outline then fail("E_NATIVE_REJECTED", "无法读回原生分段边界") end
    split.plan.connector_road_id, split.plan.downstream_road_id = tostring(connector), tostring(downstream)
    split.plan.backup = state.backup.name
end

tapered_edges = function(actor, length, start_widths, end_widths)
    local draw = actor.m_RoadGeomDrawPoints_Right
    for side, edge in ipairs({draw.RoadGeomDrawPoints_L, draw.RoadGeomDrawPoints_R}) do
        local first_s, first_t, last_s, last_t, previous
        local correct = true
        edge:ForEach(function(_, entry)
            local point = entry:get()
            local width = math.abs(point.T)
            first_s, first_t = first_s or point.S, first_t or width
            if previous and width > previous + 0.01 then correct = false end
            last_s, last_t, previous = point.S, width, width
        end)
        if not correct or not first_s or math.abs(first_s) > 0.01 or math.abs(last_s - length) > 0.01 or
            math.abs(first_t - start_widths[side]) > 0.01 or math.abs(last_t - end_widths[side]) > 0.01 then return false end
    end
    return true
end

local function submit_taper(state, api)
    local b, id, map = state.builder, state.params.parent, state.map
    local current = actor_index(map)
    local taper = prepare_taper(b, map, current, id, state.profile, state.taper.options, api, state.undo ~= nil)
    if taper.stamp ~= state.taper.stamp then fail("E_GAME_STATE", "渐变三段在原生备份期间发生变化") end
    local flags = {}
    for _, road_id in ipairs(taper.chain) do flags[#flags+1] = {X = road_id, Y = 1} end
    local connector = taper.chain[2]
    local function apply(profile)
        core_road(b, id).CrossSectionKey = profile.key
        b:SubmitDualRoads(flags)
        local after = actor_index(map)
        local target = profile.key == taper.wide.key and taper.wide_geometry or taper.narrow_geometry
        if not live(after[id]) or after[id].m_CrossSectionKey:ToString() ~= profile.key or not live(after[connector]) or
            not tapered_edges(after[connector], taper.length, taper.wide_geometry.edges, target.edges) then
            fail("E_NATIVE_REJECTED", "原生渲染未读回预期渐变边界")
        end
        for road_id in pairs(current) do
            if not live(after[road_id]) then fail("E_NATIVE_REJECTED", "提交后道路集合意外改变") end
        end
        for road_id in pairs(after) do
            if not current[road_id] then fail("E_NATIVE_REJECTED", "提交后新增了范围外道路") end
        end
        return after
    end
    b:SetOperateType(1)
    if b:GetOperateType() ~= 1 or not b:IsCanPushRoads() then fail("E_GAME_STATE", "原生编辑器不能提交渐变") end
    state.did_submit = true
    local ok, after = pcall(apply, state.profile)
    if not ok then
        state.rolled_back = pcall(apply, state.undo and taper.narrow or taper.wide)
        error(after, 0)
    end
    if state.undo then return {operation = state.undo.operation, backup = state.backup.name} end
    state.record = {id = id, stamp = road_stamp(b, after[id], id), profile = taper.wide,
        taper = taper.options, taper_stamp = taper_stamp(b, after, taper.chain)}
    state.taper_result.backup = state.backup.name
    return state.taper_result
end

local function cross_section_edit(state)
        local p, builder, before, map, profile = state.params, state.builder, state.before, state.map, state.profile
        local existing = before[p.parent]
        independent(builder, map, existing, p.parent)
        local target = core_road(builder, p.parent)
        if not target or not target.PrimaryData.bAllowModifyCross then
            fail("E_NATIVE_REJECTED", "原生道路禁止编辑横断面")
        end
        local original = target.CrossSectionKey:ToString()
        local original_profile = template(original, profile.native_class, profile.design_speed_kmh)
        builder:SetOperateType(1)
        if builder:GetOperateType() ~= 1 then fail("E_GAME_STATE", "未进入原生道路线形编辑模式") end
        target.CrossSectionKey = profile.key
        local ok, actor = pcall(submit, state, p.parent, nil, profile.key, true)
        if not ok then
            pcall(function() target.CrossSectionKey = original end)
            error(actor, 0)
        end
        local expected, actual = 0, 0
        for _, lane in ipairs(profile.lanes) do if lane.type == "Driving" then expected = expected + 1 end end
        actor.m_CrossSectionLaneParam:ForEach(function(_, lane)
            if lane:get().LaneType == 1 then actual = actual + 1 end
        end)
        if expected == 0 or actual ~= expected then
            fail("E_NATIVE_REJECTED", "游戏道路对象的行车道数与模板不一致")
        end
        if state.undo then
            return {operation = state.undo.operation, backup = state.backup.name}
        end
        state.record = {id = p.parent, stamp = road_stamp(builder, actor, p.parent), profile = original_profile}
        return {road_id = tostring(p.parent), standard_reference = "demo_game", violations = {}, backup = state.backup.name}
end

local function verify_removal(state, api)
    local b, id, map = state.builder, state.params.parent, state.map
    local after = actor_index(map)
    if b:HasRoad(id) or live(after[id]) then fail("E_NATIVE_REJECTED", "原生道路仍存在") end
    for other in pairs(state.before) do
        if other ~= id and not live(after[other]) then
            fail("E_NATIVE_REJECTED", "删除后缺少未请求的道路")
        end
    end
    local undo = state.undo
    if undo and undo.main then
        if road_stamp(b, after[undo.main], undo.main, true) ~= undo.parent_before then
            fail("E_NATIVE_REJECTED", "撤销后主线状态与写前不一致")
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
    b:SetOperateType(1)
    if b:GetOperateType() ~= 1 then fail("E_GAME_STATE", "未进入原生道路线形编辑模式") end
    while remaining > 0 do
        b.m_Core.EditRoadId = id
        b.m_Core.EditGeoIndex = 0
        state.did_submit = true
        b:RemoveElement()
        local dialog = dialog_in_view()
        if dialog then
            if b:GetEditRoadId() ~= id or not b:HasRoad(id) then
                dialog:OnUserConfirmed(false)
                dialog:OnAnimationCloseFinished()
                fail("E_NATIVE_REJECTED", "删除确认的目标已变化")
            end
            dialog:OnUserConfirmed(true)
            dialog:OnAnimationCloseFinished()
        end
        for other in pairs(state.before) do
            if other >= 0 and other ~= id and not b:HasRoad(other) then
                fail("E_NATIVE_REJECTED", "删除过程中出现意外的道路变动")
            end
        end
        target = core_road(b, id)
        local count = target and #target.Geometries or 0
        if count >= remaining then fail("E_NATIVE_REJECTED", "原生工具未移除目标线形") end
        remaining = count
    end
    if state.undo and state.undo.main then
        local main = state.undo.main
        local actor = actor_index(map)[main]
        if not live(actor) or not b:HasRoad(main) then fail("E_NATIVE_REJECTED", "无法更新匝道主线") end
        local flags = {}
        b:GetRoadsNeedSync(main, flags)
        for _, item in ipairs(flags) do
            if item:get().X ~= main then
                fail("E_NATIVE_REJECTED", "撤销需要更新请求范围外的道路")
            end
        end
        b:SubmitDualRoads({{X = main, Y = 1}})
    end
    return verify_removal(state, api)
end

local function grade_limit(p, api)
    local game = api.game_limits(p.native_class == 0 and "Expressway" or "Class1", p.design_speed_kmh)
    return math.min(p.max_grade_pct, game and game["GRADE-MAX"] or p.max_grade_pct)
end

local function apply_linear_profile(state, id, api)
    local p = state.params
    local road = core_road(state.builder, id)
    if not road then fail("E_NATIVE_REJECTED", "未找到纵断面所需的原生预览") end
    local geometry, elevations = single_straight(road), road.Elevations
    if not geometry or elevations.bUseHermite or
        #elevations.ControlPoints ~= 2 or #elevations.Curves ~= 1 then
        fail("E_NATIVE_REJECTED", "原生预览未形成可设定单一纵坡的独立直线")
    end
    local first, last, curve
    elevations.ControlPoints:ForEach(function(i, entry)
        if i == 1 then first = entry:get() else last = entry:get() end
    end)
    elevations.Curves:ForEach(function(_, entry) curve = entry:get() end)
    if not first or not last or first.S ~= 0 or
        last.S <= first.S or curve.S ~= first.S then
        fail("E_NATIVE_REJECTED", "原生直线的纵断面里程不匹配")
    end
    local start, finish = p.points[1], p.points[2]
    local dx = geometry.EP.Pos.X - geometry.BP.Pos.X
    local dy = geometry.EP.Pos.Y - geometry.BP.Pos.Y
    if dx * (finish.x - start.x) + dy * (finish.y - start.y) <= 0 then
        fail("E_NATIVE_REJECTED", "原生直线方向与控制点顺序不符")
    end
    local a, z_end = api.cm(start.z), api.cm(finish.z)
    local grade = (z_end - a) / (last.S - first.S)
    if math.abs(grade) * 100 > grade_limit(p, api) + 1e-8 then
        fail("E_STANDARD_VIOLATION", "按原生线形长度计算的纵坡超过 GRADE-MAX")
    end
    first.Z, last.Z = a, z_end
    curve.A, curve.B, curve.C, curve.D = a, grade, 0, 0
    return {start = start.z, finish = finish.z, grade = grade}
end

local function linear_profile_applied(actor, profile)
    local xml = actor.m_strOpenDRIVE_Right:ToString()
    -- Newly created roads may have no OpenDRIVE cache until the first save.
    if xml ~= "" then
        local elevation = xml:match("<elevation%s+([^>]+)>")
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

local function within_endpoint(point, native, api)
    local dx, dy = point.x - api.metres(native.X), point.y - api.metres(native.Y)
    return dx * dx + dy * dy <= 25
end

local function position_extension(state, api)
    local p, b = state.params, state.builder
    local actor = actor_index(state.map)[p.parent]
    independent(b, state.map, actor, p.parent)
    local geometry = single_straight(core_road(b, p.parent))
    if not geometry or actor.m_CrossSectionKey:ToString() ~= state.profile.key then
        fail("E_NATIVE_REJECTED", "原生接续要求独立直路和相同横断面模板")
    end
    if not within_endpoint(p.points[1], geometry.EP.Pos, api) then
        fail("E_BAD_PARAMS", "接续起点应在既有道路末端的 5 米以内")
    end
    state.extension_base = geometry.ES
    b:SetOperateType(1)
    b.m_Core.EditRoadId, b.m_Core.EditGeoIndex = p.parent, 0
    state.has_started = true
    if not b:CanOperate(5) then fail("E_NATIVE_REJECTED", "原生编辑器禁止该道路末端接续") end
    b:SetOperateType(5)
    mouse(state.pawn, p.points[2], api)
    state.ready, state.phase = api.clock() + 240, "extend_click"
end

local function verify_extension_grade(road, length, limit)
    local curves = {}
    road.Elevations.Curves:ForEach(function(_, entry)
        local c = entry:get()
        curves[#curves + 1] = {s = c.S, b = c.B, c = c.C, d = c.D}
    end)
    if #curves == 0 then fail("E_NATIVE_REJECTED", "接续线缺少原生纵坡曲线") end
    for index, curve in ipairs(curves) do
        local span = (curves[index + 1] and curves[index + 1].s or length) - curve.s
        local function grade(ds) return math.abs(curve.b + 2 * curve.c * ds + 3 * curve.d * ds * ds) * 100 end
        local max_grade = math.max(grade(0), grade(span))
        if curve.d ~= 0 then
            local inflection = -curve.c / (3 * curve.d)
            if inflection > 0 and inflection < span then max_grade = math.max(max_grade, grade(inflection)) end
        end
        if span < 0 or max_grade > limit + 1e-8 then
            fail("E_STANDARD_VIOLATION", "原生接续线纵坡超过 GRADE-MAX 或区间无效")
        end
    end
end

local function commit_extension(state, api)
    local p, b = state.params, state.builder
    if b:GetEditRoadId() ~= p.parent then fail("E_GAME_STATE", "原生接续目标已变化") end
    state.extension_cursor = b.m_SnapshotCursor
    b:ConsecutiveGeo(true, false, true)
    local road = core_road(b, p.parent)
    local geometry = single_straight(road)
    if not geometry or geometry.ES <= state.extension_base or not within_endpoint(p.points[2], geometry.EP.Pos, api) then
        fail("E_NATIVE_REJECTED", "原生预览未形成到达请求终点的直线接续")
    end
    verify_extension_grade(road, geometry.ES, grade_limit(p, api))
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
                if created ~= nil then fail("E_NATIVE_REJECTED", "出现多个非预期道路预览") end
                created = road.RoadId
            end
        end)
        if created == nil then fail("E_NATIVE_REJECTED", "原生工具未生成道路预览") end
        local grade = p.max_grade_pct and apply_linear_profile(state, created, api)
        local actor = submit(state, created, p.parent, profile.key)
        if state.split then
            local split = state.split
            split.created[#split.created+1] = created
            if #split.created == 1 then
                state.before, state.index = actor_index(map), 1
                p.points = split.staging[2]
                state.phase, state.ready = "split_stage_ready", api.clock() + 500
            else
                state.phase, state.ready = "split_commit_ready", api.clock() + 500
            end
            return
        end
        local info = {violations = {}, standard_reference = "demo_game", backup = state.backup.name}
        if state.branch then
            for _, connection in ipairs(M.connections(map)[tostring(p.parent)] or {}) do
                if connection.ramp_road_id == tostring(created) then
                    info.main_road_id = tostring(p.parent)
                    info.ramp_road_id = connection.ramp_road_id
                    info.native_station_m = connection.native_station_m
                    info.warnings = {"使用游戏原生单车道出口，主线车道数保持原模板。"}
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
            fail("E_NATIVE_REJECTED", "匝道已生成，未确认主线连接。可从写前存档恢复。")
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
    if state.phase == "split_reload" then
        local pawn = api.current_pawn()
        local matches, mismatch = false, "关卡未就绪"
        local level = live(pawn) and pawn:GetOuter()
        if live(level) and pawn:GetFullName():find(state.map .. ".", 1, true) then
            -- The old and reloaded levels may share the same object names.
            local roads, pending = actor_index(state.map, level:GetAddress())
            if roads then
                local source = roads[state.reload_source_id]
                if state.split_failure or
                    (live(source) and source:GetAddress() ~= state.reload_source_address) then
                    matches, mismatch = same_outline(state.reload_outline, scene_outline(state.map, roads))
                else
                    mismatch = "原生道路尚未重载"
                end
            else
                mismatch = pending
            end
        end
        if matches then
            state.pawn = pawn
            if state.split_failure then
                state.rolled_back = true
                error(state.split_failure, 0)
            end
            if state.split then
                state.record = {id = state.split.id, split_undo = {
                    receipt = state.receipt, original = state.split.outline, current = state.reload_outline,
                }}
            end
            return state.reload_response
        end
        if api.clock() >= state.ready then
            if state.split_failure then
                state.rolled_back = false
                state.split_failure.data.restore_difference = mismatch
                error(state.split_failure, 0)
            end
            fail("E_NATIVE_REJECTED", "自动分段档未通过原生重载核对", {difference = mismatch})
        end
        return
    end
    if state.phase == "split_resaved" then
        local receipt = saved(state.split_save)
        if not receipt then
            if api.clock() >= state.ready then fail("E_NATIVE_REJECTED", "未收到分段结果存档回执") end
            return
        end
        state.split.plan.saved_as = receipt.name
        split_reload(state, state.split_save, state.split.result_outline, state.split.plan)
        return
    end
    if state.phase == "split_resave" then
        if not live(state.level) then fail("E_GAME_STATE", "关卡编辑子系统未就绪") end
        if not state.level:IsCanSave() and api.clock() < state.ready then return end
        state.split_save = begin_save(state.level)
        state.phase, state.ready = "split_resaved", api.clock() + 5000
        return
    end
    if state.phase == "extend_readback" then
        local id = state.params.parent
        local actor = actor_index(state.map)[id]
        local length
        if live(actor) then
            actor.m_RoadGeomDrawPoints_Right.RoadGeomDrawPoints_L:ForEach(function(_, point) length = point:get().S end)
        end
        if length and math.abs(length - state.extension_length) < 0.01 then
            return {road_id = tostring(id), standard_reference = "demo_game", violations = {}, backup = state.backup.name}
        end
        if api.clock() >= state.ready then fail("E_NATIVE_REJECTED", "原生道路未读回接续后的长度") end
        return
    end
    if state.phase == "grade_readback" then
        local id = state.grade_id
        local actor = actor_index(state.map)[id]
        if live(actor) and linear_profile_applied(actor, state.grade) then
            state.record = {id = id, stamp = road_stamp(state.builder, actor, id)}
            return state.grade_result
        end
        if api.clock() >= state.ready then fail("E_NATIVE_REJECTED", "原生道路未读回指定纵坡") end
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
            if api.clock() >= state.ready then fail("E_NATIVE_REJECTED", "未收到匝道撤销存档回执") end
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
    if state.phase == "preview" then
        if state.result then return state.result end
        if state.method == "edit.undo" then return {operation = state.operation, dry_run = true} end
        return {ok = true, dry_run = true}
    end
    if state.phase == "save_ready" then
        if not live(state.level) then fail("E_GAME_STATE", "关卡编辑子系统未就绪") end
        if not state.level:IsCanSave() and api.clock() < state.ready then return end
        state.receipt = begin_save(state.level, (state.split or (state.undo and state.undo.main)) and 2 or 1)
        state.phase = "backup"
        state.ready = api.clock() + 5000
        return
    end
    if state.phase == "backup" then
        state.backup = saved(state.receipt)
        if not state.backup then
            if api.clock() >= state.ready then fail("E_NATIVE_REJECTED", "未收到原生存档完成回执") end
            return
        end
        state.receipt.name = state.backup.name
        if state.method == "game.save" then return state.backup end
        if state.undo and state.undo.split_undo then
            local undo = state.undo.split_undo
            if not api.foreground() or not same_outline(undo.current, scene_outline(state.map)) then
                fail("E_GAME_STATE", "分段道路在备份期间已经变化")
            end
            state.did_submit = true
            split_reload(state, undo.receipt, undo.original, {operation = state.undo.operation,
                backup = state.backup.name, restored_from = state.undo.split_undo.receipt.name})
            return
        end
        state.phase = "editor"
        return
    end
    local pawn, builder = state.pawn, state.builder
    if not live(pawn) or not live(builder) or not pawn:IsLocallyControlled() or not api.foreground() then
        fail("E_GAME_STATE", "编辑过程中失去游戏焦点或关卡")
    end
    if state.phase == "split_stage_ready" or state.phase == "split_commit_ready" then
        if api.clock() < state.ready then return end
        if state.phase == "split_stage_ready" then state.phase = "editor"
        else
            commit_split(state)
            state.phase, state.ready = "split_resave", api.clock() + 3000
        end
        return
    end
    if state.phase == "editor" then
        if state.undo and road_stamp(builder, actor_index(state.map)[state.undo.id], state.undo.id) ~= state.undo.stamp then
            fail("E_GAME_STATE", "道路在保存期间发生变化")
        end
        if state.deleting then return remove_road(state, api) end
        if state.taper then return submit_taper(state, api) end
        if state.cross_section then return cross_section_edit(state) end
        if state.extension then return position_extension(state, api) end
        if state.split and #state.split.created == 0 and not same_outline(state.split.outline, scene_outline(state.map)) then
            fail("E_GAME_STATE", "道路在分段备份期间已经变化")
        end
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
    pawn:BroadcastMouseLeftPressed({})
    state.has_started = true
    pawn:BroadcastMouseLeftReleased({})
    if state.index == 1 then
        local hit = builder.m_CreateParams
        if not hit.bFirst_Click or hit.bCreateRamp ~= state.branch then
            fail("E_NATIVE_REJECTED", "原生工具未按请求吸附起点")
        end
    end
    state.index = state.index + 1
    if state.index > #state.params.points then return commit_preview(state, api) end
    state.phase = "position"
end

function M.recover_split(state, details, api)
    if not state.split or not state.did_submit or state.split_failure or not state.backup or not api.foreground() then return end
    local pawn = api.current_pawn()
    if not live(pawn) or not pawn:GetFullName():find(state.map .. ".", 1, true) then return end
    if live(state.builder) and state.builder.m_CreateParams.bFirst_Click then state.builder:CancelOperate() end
    state.split_failure = type(details) == "table" and details or {code = "E_INTERNAL", message = tostring(details)}
    state.split_failure.data = state.split_failure.data or {}
    state.split_failure.data.created_roads = #state.split.created
    split_reload(state, state.receipt, state.split.outline, nil)
    return true
end

function M.complete(state, ok, details)
    if state.did_submit then
        last_edit = nil
        if ok and state.record and (state.record.stamp or state.record.split_undo) then
            last_edit = state.record
            last_edit.pawn = state.pawn:GetFullName()
            last_edit.operation = state.method
        end
    end
    if not ok then
        local restored = state.rolled_back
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
