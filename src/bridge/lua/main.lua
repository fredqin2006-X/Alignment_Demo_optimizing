local scripts = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")
local root = scripts .. ".." .. package.config:sub(1, 1)
local json = assert(loadfile(scripts .. "json.lua"))()
local function bind(name)
    return assert(package.loadlib(root .. "alignment_native.dll", "alignment_" .. name))
end
local start, take, finish = bind("start"), bind("take"), bind("finish")
local to_m, to_cm, view_delta = bind("to_m"), bind("to_cm"), bind("view_delta")
local clock_ms = bind("clock_ms")
local is_foreground = bind("is_foreground")
local traffic_runtime = bind("traffic_runtime")
local road_edit = assert(loadfile(scripts .. "road_edit.lua"))()
local pending_edit
local edit_api = {clock = clock_ms, cm = to_cm, metres = to_m, foreground = is_foreground}
local pending_shot
local pending_camera
local shot_count = 0
local design_data

local function fail(code, message)
    error({code = code, message = message}, 0)
end

local function valid(object)
    return object and object:IsValid()
end

local function current_pawn()
    local pawns = FindAllOf("DSPawnGameLevel") or {}
    for _, pawn in ipairs(pawns) do
        if valid(pawn) and pawn:IsLocallyControlled() then return pawn end
    end
end
edit_api.current_pawn = current_pawn

local function point(value)
    return {x = to_m(value.X), y = to_m(value.Y), z = to_m(value.Z)}
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function number(value, label)
    if not finite(value) then fail("E_BAD_PARAMS", "无效数值 " .. label) end
    return value
end

local function game_limits(road_class, design_speed)
    if not valid(design_data) then
        local name = "/Game/Blueprints/DataTables/DT_RoadDesignStandard.DT_RoadDesignStandard"
        design_data = StaticFindObject(name)
        if not valid(design_data) then design_data = LoadAsset(name) end
    end
    if not valid(design_data) then return nil end
    local key = (road_class == "Expressway" and "JTG_D20_MOTORWAY_" or "JTG_D20_CLASS_A_") .. design_speed
    local row = design_data:FindRow(key)
    if not row then return nil end
    return {
        ["LANE-WIDTH"] = row.LaneWidth, ["GRADE-MAX"] = row.MaxGrade,
        ["RADIUS-MIN"] = row.MinRadiusGeneral, ["SUPERELEVATION-MAX"] = row.MaxSuperelevation,
        ["LD-SIGHT"] = row.MinStoppingSightDistance,
    }
end
edit_api.game_limits = game_limits

local function native_cross_section(actor)
    local xs = {left = {}, right = {}}
    actor.m_CrossSectionLaneParam:ForEach(function(_, entry)
        local lane = entry:get()
        local kind = ({[1] = "Driving", [2] = "HardShoulder", [3] = "SoftShoulder",
            [6] = "Curb", [9] = "Median", [10] = "Curb", [11] = "Ramp"})[lane.LaneType]
        if kind and lane.LaneId ~= 0 and lane.LaneWidth > 0 then
            local side = lane.LaneId > 0 and xs.left or xs.right
            side[#side + 1] = {id = tostring(lane.LaneId), type = kind, width_m = lane.LaneWidth}
        end
    end)
    for _, side in ipairs({xs.left, xs.right}) do
        table.sort(side, function(a, b) return math.abs(tonumber(a.id)) < math.abs(tonumber(b.id)) end)
    end
    return xs
end

local function editor_snapshot(actor)
    local builder = FindFirstOf("RoadBuildingActor")
    if not valid(builder) then return nil end
    local summary
    builder.m_Core.Map_Road:ForEach(function(_, item)
        local road = item:get()
        if road.RoadId ~= actor.m_RightRoadID then return end
        local heights = {}
        road.Elevations.ControlPoints:ForEach(function(_, value)
            local entry = value:get()
            heights[#heights + 1] = {s = entry.S, z = entry.Z}
        end)
        local function height(station, fallback)
            if #heights == 0 then return fallback end
            if station <= heights[1].s then return heights[1].z end
            for i = 2, #heights do
                local a, b = heights[i - 1], heights[i]
                if station <= b.s and b.s > a.s then return a.z + (b.z - a.z) * (station - a.s) / (b.s - a.s) end
            end
            return heights[#heights].z
        end
        local points, stations = {}, {}
        local function append(value, s)
            stations[#stations + 1] = to_m(s)
            points[#points + 1] = {x = to_m(value.Pos.X), y = to_m(value.Pos.Y), z = to_m(height(s, value.Elevation))}
        end
        road.Geometries:ForEach(function(_, value)
            local geometry = value:get()
            if #points == 0 then append(geometry.BP, geometry.BS) end
            if geometry.ES > geometry.BS then append(geometry.EP, geometry.ES) end
        end)
        if #points >= 2 then summary = {points = points, stations = stations} end
    end)
    return summary
end

local function read_camera(pawn)
    local location = pawn:K2_GetActorLocation()
    local arm = pawn:GetSpringArmComponent()
    local camera = pawn:GetCameraComponent()
    if not valid(arm) or not valid(camera) then fail("E_GAME_STATE", "镜头组件未就绪") end
    local rotation = arm:GetTargetRotation()
    return {
        location = point(location), yaw = rotation.Yaw, pitch = rotation.Pitch,
        arm_length_m = to_m(pawn:GetCameraArmLength()), fov = camera.FieldOfView
    }
end

local function target_camera(pawn, patch)
    local pos = patch.location
    local position
    if pos ~= nil then
        if type(pos) ~= "table" then fail("E_BAD_PARAMS", "location 无效") end
        position = {X = to_cm(number(pos.x, "x")), Y = to_cm(number(pos.y, "y")), Z = to_cm(number(pos.z, "z"))}
    end
    local current = read_camera(pawn)
    local target_yaw = patch.yaw and number(patch.yaw, "yaw") or current.yaw
    local target_pitch = patch.pitch and number(patch.pitch, "pitch") or current.pitch
    local target_arm = patch.arm_length_m and number(patch.arm_length_m, "arm_length_m") or current.arm_length_m
    if target_arm <= 0 or target_arm > 100000 then fail("E_BAD_PARAMS", "镜头臂长超出可接受范围") end
    local fov = patch.fov and number(patch.fov, "fov")
    if fov and (fov <= 0 or fov >= 180) then fail("E_BAD_PARAMS", "FOV 必须在 0 和 180 度之间") end

    if position then
        local moved = pawn:K2_SetActorLocation(position, false, {}, true)
        if not moved then fail("E_NATIVE_REJECTED", "游戏未移动镜头支点") end
    end
    if patch.yaw ~= nil or patch.pitch ~= nil or patch.arm_length_m ~= nil then
        pawn:SetGoalRotatorAndArmLength3D({Pitch = target_pitch, Yaw = target_yaw, Roll = 0}, to_cm(target_arm))
    end
    if patch.arm_length_m ~= nil then pawn:SetCameraArmLength(to_cm(target_arm)) end
    if fov then pawn:GetCameraComponent():SetFieldOfView(fov) end
    if patch.yaw ~= nil or patch.pitch ~= nil then
        local goal = pawn.m_GoalRotator
        return read_camera(pawn), {yaw = goal.Yaw, pitch = goal.Pitch}
    end
    return read_camera(pawn)
end

local function screenshot(job, pawn)
    local p = job.params
    local viewport_context = pawn
    if not viewport_context then viewport_context = FindFirstOf("PlayerController") end
    if not valid(viewport_context) then fail("E_GAME_STATE", "视口未就绪") end
    if p.hide_ui == false then fail("E_BAD_PARAMS", "当前截图入口只支持隐藏 UI") end
    local dimensions = ""
    if p.width ~= nil or p.height ~= nil then
        local w, h = number(p.width, "width"), number(p.height, "height")
        if w < 1 or h < 1 or w > 4096 or h > 4096 or w % 1 ~= 0 or h % 1 ~= 0 then
            fail("E_BAD_PARAMS", "自定义尺寸需成对提供，范围 1 至 4096")
        end
        dimensions = string.format(" %dx%d", w, h)
    end
    local kismet = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not valid(kismet) then fail("E_GAME_STATE", "原生截图入口未就绪") end
    shot_count = shot_count + 1
    local path = root .. "screenshots" .. package.config:sub(1, 1) ..
        string.format("img_alignment_%d_%d.png", os.time(), shot_count)
    kismet:ExecuteConsoleCommand(viewport_context, 'HighResShot' .. dimensions .. ' filename="' .. path .. '"', nil)
    pending_shot = {generation = job.generation, path = path, deadline = clock_ms() + 3000}
end

local function dispatch(job)
    local method, p = job.method, job.params
    local pawn = current_pawn()
    if method == "cross_section.templates" then return road_edit.read_templates() end
    if method == "road.create" or method == "road.diverge" or method == "road.lane_drop" or method == "road.set_cross_section" or
        method == "road.delete" or method == "edit.undo" or method == "game.save" then
        if not pawn then fail("E_GAME_STATE", "当前没有自由建造关卡") end
        local started_at = clock_ms()
        local deadline = started_at + (method == "edit.undo" and 46000 or method == "road.lane_drop" and 32000 or 20000)
        local state = road_edit.begin(job, pawn, edit_api)
        state.reload_deadline = deadline - 500
        pending_edit = {
            generation = job.generation,
            deadline = deadline,
            split_recovery_deadline = started_at + 48000,
            state = state
        }
        return nil
    end
    if method == "game.status" then
        if not pawn then return {mode = "menu", level = ""} end
        local name = pawn:GetFullName()
        return {mode = "level", level = name:match("/Game/[%w_/%-]+") or ""}
    end
    if method == "road.capture" then
        if not pawn then fail("E_GAME_STATE", "当前没有建造关卡") end
        local map = pawn:GetFullName():match("/Game/[%w_/%-]+")
        local roads, bytes = {}, 0
        local connections = road_edit.connections(map)
        for _, actor in ipairs(road_edit.road_actors(map)) do
            local id = tostring(actor.m_RightRoadID)
            local class = ({[0] = "Expressway", [1] = "Class1"})[actor.m_eRoadCustomType]
            if actor.m_eRoadCustomType == 5 and p.for_traffic then class = "Ramp" end
            local wanted = not p.road_ids
            for _, requested in ipairs(p.road_ids or {}) do if requested == id then wanted = true end end
            if class and wanted and (not p.road_id or p.road_id == id) then
                local right = actor.m_strOpenDRIVE_Right:ToString()
                local left = actor.m_strOpenDRIVE_Left:ToString()
                bytes = bytes + #right + #left
                if bytes > 1500000 then fail("E_GAME_STATE", "路网快照过大，请按道路编号读取") end
                local speed = actor.m_RSDLElementData.DesignSpeed
                roads[#roads + 1] = {
                    road_id = id, road_class = class, template_key = actor.m_CrossSectionKey:ToString(),
                    design_speed_kmh = speed, game_limits = class ~= "Ramp" and game_limits(class, speed) or nil,
                    right_xodr = right, left_xodr = left,
                    editor_snapshot = right == "" and left == "" and editor_snapshot(actor) or nil,
                    native_cross_section = native_cross_section(actor),
                    ramp_connections = connections[id] or {},
                }
            end
        end
        table.sort(roads, function(a, b) return tonumber(a.road_id) < tonumber(b.road_id) end)
        local runtime = p.for_traffic and traffic_runtime(p.lane_routes and json.encode(p.lane_routes))
        return {roads = roads, runtime = runtime and json.decode(runtime) or nil}
    end
    if method == "view.screenshot" then screenshot(job, pawn); return nil end
    if not pawn then fail("E_GAME_STATE", "当前没有本地建造关卡镜头") end
    if method == "terrain.sample" then
        local terrain
        local map = pawn:GetFullName():match("/Game/[%w_/%-]+")
        for _, actor in ipairs(FindAllOf("DSTerrainActor") or {}) do
            if valid(actor) and map and actor:GetFullName():find(map .. ".", 1, true) then terrain = actor; break end
        end
        if not terrain or terrain:IsTerrainLoading() then fail("E_GAME_STATE", "地形未就绪") end
        if type(p.points) ~= "table" or #p.points < 1 or #p.points > 4096 then fail("E_BAD_PARAMS", "地形采样点数量无效") end
        local points = {}
        local box = terrain.m_Terrain3DBox
        for i, entry in ipairs(p.points) do
            local x, y = to_cm(number(entry.x, "x")), to_cm(number(entry.y, "y"))
            if x < box.Min.X or x > box.Max.X or y < box.Min.Y or y > box.Max.Y then
                fail("E_NOT_FOUND", "采样点超出地形范围")
            end
            local sampled = terrain:XYTerrainHeight({X = x, Y = y, Z = 0}, false)
            points[i] = {x = entry.x, y = entry.y, z = to_m(sampled.Z)}
        end
        return {points = points}
    end
    if method == "camera.get" then return read_camera(pawn) end
    if method == "camera.set" then return target_camera(pawn, p) end
    local current = read_camera(pawn)
    if method == "camera.zoom" then
        return target_camera(pawn, {arm_length_m = p.arm_length_m or (current.arm_length_m * number(p.factor, "factor"))})
    end
    if method == "camera.orbit" then
        return target_camera(pawn, {yaw = current.yaw + number(p.dyaw_deg, "dyaw_deg"),
            pitch = current.pitch + number(p.dpitch_deg, "dpitch_deg")})
    end
    if method == "camera.move" then
        local x, y, z = number(p.dx_m, "dx_m"), number(p.dy_m, "dy_m"), number(p.dz_m, "dz_m")
        if p.frame == "view" then x, y, z = view_delta(x, y, z, current.yaw, current.pitch)
        elseif p.frame ~= "world" then fail("E_BAD_PARAMS", "未知移动坐标系") end
        return target_camera(pawn, {
            location = {x = current.location.x + x, y = current.location.y + y, z = current.location.z + z}
        })
    end
    if method == "camera.focus" then
        if p.road_id then fail("E_GAME_STATE", "道路里程聚焦需要原生参考线读取") end
        if p.point == nil then fail("E_BAD_PARAMS", "缺少聚焦点") end
        return target_camera(pawn, {location = p.point, arm_length_m = p.arm_length_m})
    end
    fail("E_BAD_PARAMS", "未知桥接方法")
end

start()
LoopInGameThreadWithDelay(40, function()
    if pending_edit then
        local edit = pending_edit
        local ok, result
        if clock_ms() >= edit.deadline then
            ok, result = false, {code = "E_TIMEOUT", message = "道路编辑超时，请检查写前存档与路网状态"}
        else
            ok, result = pcall(road_edit.advance, edit.state, edit_api)
            if ok and result == nil then return false end
        end
        if not ok then
            local called, restoring = pcall(road_edit.recover_split, edit.state, result, edit_api)
            if called and restoring then
                -- Same-map loading can take longer after a partially submitted edit.
                -- Leave time to return the measured result before the native pipe times out.
                edit.state.ready = edit.split_recovery_deadline
                edit.deadline = edit.split_recovery_deadline + 500
                return false
            end
        end
        pending_edit = nil
        road_edit.complete(edit.state, ok, result)
        if ok then finish(edit.generation, json.encode({result = result}))
        else
            local details = type(result) == "table" and result or {code = "E_INTERNAL", message = tostring(result)}
            finish(edit.generation, json.encode({error = details}))
        end
        return false
    end
    if pending_shot then
        local shot = pending_shot
        local file = io.open(shot.path, "rb")
        if file then
            local signature = file:read(8)
            file:close()
            if signature == "\137PNG\r\n\26\n" then
                pending_shot = nil
                finish(shot.generation, json.encode({result = {path = shot.path}}))
                return false
            end
        end
        if clock_ms() < shot.deadline then return false end
        pending_shot = nil
        finish(shot.generation, json.encode({error = {code = "E_TIMEOUT", message = "游戏未生成视口 PNG"}}))
        return false
    end
    if pending_camera then
        local event = pending_camera
        local ok, camera = pcall(function()
            local pawn = current_pawn()
            if not pawn or pawn:GetFullName() ~= event.pawn then error("镜头已切换", 0) end
            return read_camera(pawn)
        end)
        if not ok then
            pending_camera = nil
            finish(event.generation, json.encode({error = {code = "E_GAME_STATE", message = tostring(camera)}}))
            return false
        end
        local yaw_error = math.abs((camera.yaw - event.goal.yaw + 180) % 360 - 180)
        if (yaw_error > 0.05 or math.abs(camera.pitch - event.goal.pitch) > 0.05) and clock_ms() < event.deadline then
            return false
        end
        pending_camera = nil
        finish(event.generation, json.encode({result = camera}))
        return false
    end
    local request = take()
    if not request then return false end
    local work_ok, job = pcall(json.decode, request)
    if not work_ok then return false end
    local ok, result, camera_goal = pcall(dispatch, job)
    if not ok then
        local details = type(result) == "table" and result or {code = "E_INTERNAL", message = tostring(result)}
        finish(job.generation, json.encode({error = details}))
    elseif camera_goal then
        pending_camera = {generation = job.generation, goal = camera_goal,
            pawn = current_pawn():GetFullName(), deadline = clock_ms() + 1500}
    elseif result ~= nil then
        local encoded, response = pcall(json.encode, {result = result})
        if not encoded then response = json.encode({error = {code = "E_INTERNAL", message = "原生结果无法编码"}}) end
        finish(job.generation, response)
    end
    return false
end)
