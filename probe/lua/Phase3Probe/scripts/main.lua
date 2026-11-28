-- Development observer for the WP1 isolated MapLevel05 runs.
local scripts = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")
local bridge = scripts .. "../../AlignmentBridge/"
local json = assert(loadfile(bridge .. "scripts/json.lua"))()
local clock = assert(package.loadlib(bridge .. "alignment_native.dll", "alignment_clock_ms"))
local log = assert(io.open(scripts .. "../observations.jsonl", "a"))
local function emit(event, data)
    log:write(json.encode({event = event, data = data, tick_ms = clock(),
        utc = os.date("!%Y-%m-%dT%H:%M:%SZ")}), "\n")
    log:flush()
end

local function valid(object)
    return object and object:IsValid()
end

local function address(object)
    if valid(object) then return string.format("0x%x", object:GetAddress()) end
end

local function string_value(param)
    local value = param:get()
    return type(value) == "string" and value or value:ToString()
end

local function hook(path, capture)
    local ok, detail = pcall(RegisterHook, path, function(...)
        local read, data = pcall(capture, ...)
        if read then emit(path, data) else emit("read_error", {path = path, error = tostring(data)}) end
    end)
    emit("hook", {path = path, installed = ok, error = not ok and tostring(detail) or nil})
end

local function road_state(ref)
    local road = ref:get()
    local out = {id = road.RoadId, sync_od = road.bSync_od, geometry = {}, profile = {}}
    road.Geometries:ForEach(function(_, entry)
        local g = entry:get()
        table.insert(out.geometry, {g.Type, g.BS, g.ES, g.BP.Pos.X, g.BP.Pos.Y, g.EP.Pos.X, g.EP.Pos.Y, g.DK, g.DK2})
    end)
    road.Elevations.ControlPoints:ForEach(function(_, entry)
        local e = entry:get()
        table.insert(out.profile, {e.S, e.Z})
    end)
    return out
end

local function ramp_state(core)
    local rows = {}
    local function edge(e) return {e.MainRoadId, e.RampRoadId, e.bAsOut} end
    core.RampManager.Map_Ramps:ForEach(function(key, value)
        local row, ramps = value:get(), {}
        row.Ramps:ForEach(function(_, entry) table.insert(ramps, edge(entry:get())) end)
        rows[#rows + 1] = {id = key:get(), RampIn = edge(row.RampIn), RampOut = edge(row.RampOut), ramps = ramps}
    end)
    table.sort(rows, function(a,b) return a.id < b.id end)
    return rows
end

local function editor_state(pawn)
    local world = pawn:GetWorld()
    local out = {world = address(world), editors = {}, subsystems = {}}
    for _, level in ipairs(FindAllOf("DSGameLevelSubsystem") or {}) do
        if valid(level) and address(level:GetOuter()) == out.world then
            table.insert(out.subsystems, {object = address(level), name = level:GetFullName()})
        end
    end
    for _, builder in ipairs(FindAllOf("RoadBuildingActor") or {}) do
        if valid(builder) and address(builder:GetWorld()) == out.world then
            local roads = {}
            builder.m_Core.Map_Road:ForEach(function(_, ref) table.insert(roads, road_state(ref)) end)
            table.sort(roads, function(a,b) return a.id < b.id end)
            local fail = builder.m_WC_FailInfo
            local widget = valid(fail) and fail:GetUserWidgetObject()
            local label = valid(widget) and widget.Text_Log
            table.insert(out.editors, {object = address(builder), name = builder:GetFullName(),
                cursor = builder.m_SnapshotCursor, selected = builder:GetEditRoadId(), roads = roads,
                geo_index = builder:GetEditGeoIndex(), connections = ramp_state(builder.m_Core),
                lab = builder.bUseAlignmentLabSolver, operate = builder:GetOperateType(),
                fail_visible = valid(fail) and fail:IsVisible(), fail_widget = valid(widget) and widget:GetFullName() or nil,
                fail_text = label and label:ToString() or nil})
        end
    end
    if #out.editors > 0 then
        local cdo = StaticFindObject("/Script/DSGame.Default__RoadBuildingActor")
        local result = {}
        local active = cdo:RoadBuilding(result)
        out.singleton = address(active)
        out.Result = result.Result or result[1]
    end
    return out
end

ExecuteInGameThreadWithDelay(1200, function()
    for _, name in ipairs({"Warning", "Error"}) do
        hook("/Script/DSGame.DSTools:" .. name, function(_, message, kind)
            return {Message = string_value(message), Type = string_value(kind)}
        end)
    end
    for _, class in ipairs({"DSTools", "DSTipsWidget"}) do
        hook("/Script/DSGame." .. class .. ":ShowTip", function(_, message)
            return {Message = string_value(message)}
        end)
    end
    hook("/Script/DSGame.UserWidget_GeoInfo:SetMetricItems", function(context, items)
        local rows = {}
        items:get():ForEach(function(_, ref)
            local row = ref:get()
            rows[#rows + 1] = {MetricId = row.MetricId:ToString(), Value = row.Value:ToString(),
                State = row.State, ColorFlag = row.ColorFlag}
        end)
        return {widget = address(context:get()), items = rows}
    end)
    hook("/Script/DSGame.UserWidget_RoadMetricRow:SetMetricItem", function(context, item)
        local row = item:get()
        return {widget = address(context:get()), MetricId = row.MetricId:ToString(),
            Value = row.Value:ToString(), State = row.State, ColorFlag = row.ColorFlag}
    end)
    for _, path in ipairs({"RoadBuildingActor:SubmitDualRoads", "RoadBuildingActor:CancelOperate",
        "DSGameInstanceSubsystem:SaveGameArchive", "DSGameInstanceSubsystem:LoadGameArchive"}) do
        hook("/Script/DSGame." .. path, function(context) return {object = address(context:get())} end)
    end
    local modules = {"trial", "evaluation"}
    local survey = os.getenv("ALIGNMENT_SURVEY")
    if survey == "1" or survey == "volcano" then
        local ok, err = pcall(function()
            local map = survey == "volcano" and "MapLevel_Kurokami" or "MapLevel05"
            assert(loadfile(scripts .. "wp6_survey.lua"))()(emit, map, json.encode)
        end)
        if not ok then emit("module_error", {module = "wp6_survey", error = tostring(err)}) end
    end
    if os.getenv("WP1_EXERCISE") == "1" then modules[#modules + 1] = "exercise" end
    for _, module in ipairs(modules) do
        local ok, err = pcall(function() assert(loadfile(scripts .. module .. ".lua"))()(emit) end)
        if not ok then emit("module_error", {module = module, error = tostring(err)}) end
    end
    local previous
    local last_widgets = {}
    LoopInGameThreadWithDelay(400, function()
        for _, pawn in ipairs(FindAllOf("DSPawnGameLevel") or {}) do
            if valid(pawn) and pawn:IsLocallyControlled() and pawn:GetFullName():find("/MapLevel05.", 1, true) then
                local ok, data = pcall(editor_state, pawn)
                local key = ok and json.encode(data) or tostring(data)
                if previous ~= key then
                    emit(ok and "editor" or "editor_read_error", data)
                    previous = key
                end
                -- Native code can populate pooled rows without a reflected SetMetricItems call.
                -- Preserve visible text. A text row has no readable native State field.
                local current = {}
                for _, widget in ipairs(FindAllOf("UserWidget_GeoInfo") or {}) do
                    if valid(widget) and widget:IsVisible() then
                        local rows, id = {}, address(widget)
                        widget.MetricRowPool:ForEach(function(_, ref)
                            local row = ref:get()
                            if valid(row) and row:IsVisible() and valid(row.Text_Value) then
                                rows[#rows + 1] = row.Text_Value:GetText():ToString()
                            end
                        end)
                        current[id] = json.encode(rows)
                        if #rows > 0 and last_widgets[id] ~= current[id] then
                            emit("metric_widget_text", {widget = id, rows = rows})
                        end
                    end
                end
                last_widgets = current
                break
            end
        end
        return false
    end)
end)
