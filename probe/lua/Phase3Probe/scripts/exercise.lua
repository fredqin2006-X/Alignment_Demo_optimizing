-- Manual WP1 driver for the isolated MapLevel05 save, build 7ead11e2.
-- main.lua supplies emit(event, data). Only copied Lua values enter its JSONL.
local DESIGN_VALIDATION, OPERATOR_ABORT = 1, 7
local SETTLING, RUNNING, FINISHED, ABORTED = 2, 3, 4, 5

local function active(s)
    return s.RunState == SETTLING or s.RunState == RUNNING
end

local function fields(obj, names)
    local copy = {}
    for name in names:gmatch("%S+") do
        local v = obj[name]
        assert(v ~= nil, "missing native field " .. name)
        if type(v) == "userdata" then v = v:ToString() end -- FName/FString
        if type(v) == "number" and (v ~= v or math.abs(v) == math.huge) then v = tostring(v) end
        copy[name] = v
    end
    return copy
end

-- UE4SS 4 exposes reflected TArrays via ForEach. Function return/out arrays
-- may be nested Lua arrays with materialized rows or UnrealParam elements
-- (Snapshot.Evaluation.ProblemCards / WorstIntervals). Copy before another call.
local function array(values, read)
    local out = {}
    if type(values) == "table" then
        for i, entry in ipairs(values) do
            if type(entry) == "userdata" or type(entry.get) == "function" then entry = entry:get() end
            out[i] = read(entry)
        end
    else
        values:ForEach(function(i, entry) out[i] = read(entry:get()) end)
    end
    return out
end

local function evaluation(e)
    local v = fields(e, "DesignAcceptance Attribution EffectiveTimeSec bEffectiveTimeValid MaxSpeedKmh PeakAbsLateralCm "
        .. "CruiseAttainmentFraction DesignSpeedCoverageFraction EnvelopeCoverageFraction StraightDesignCoverageFraction "
        .. "PeakLonAccelMps2 PeakLonBrakeMps2")
    v.WorstIntervals = array(e.WorstIntervals, function(row)
        return fields(row, "StationStartCm StationEndCm TimeStartSec TimeEndSec PeakAbsLateralCm PeakSpeedKmh")
    end)
    v.ProblemCards = array(e.ProblemCards, function(row)
        local card = fields(row, "Kind StationStartCm StationEndCm PeakAbsLateralCm PeakSpeedKmh Summary")
        card.WorldLocation = fields(row.WorldLocation, "X Y Z")
        return card
    end)
    return v
end

local function snapshot(s)
    local v = fields(s, "RunId RunState EndReason ElapsedSec bReachedDestination SampleCount bAccepted")
    v.Spec = fields(s.Spec, "Goal RouteId RouteVersion DesignSpeedKmh CruiseSpeedKmh SpeedStrategy SettleTimeoutSec RunTimeoutSec TelemetryHz")
    v.Evaluation = evaluation(s.Evaluation)
    return v
end

local function identity(obj)
    assert(obj and obj:IsValid(), "native object unavailable")
    return ("%s@0x%x"):format(obj:GetFullName(), obj:GetAddress())
end

local function current_world()
    local world = FindFirstOf("GameEngine").GameViewport.World
    assert(world:IsValid() and world:GetFullName():find("/MapLevel05.", 1, true), "outside MapLevel05")
    return identity(world)
end

local function in_world(class, world)
    local out = {}
    for _, actor in ipairs(FindAllOf(class) or {}) do
        if actor:IsValid() then
            local owner = actor:GetWorld()
            if owner and owner:IsValid() and identity(owner) == world then out[#out + 1] = actor end
        end
    end
    return out
end

local function map_rows(map, read)
    local out = {}
    map:ForEach(function(key, ref)
        local row = read(ref:get())
        row.id = key:get()
        out[#out + 1] = row
    end)
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function point(p)
    local v = fields(p, "DirRad Curv Elevation")
    v.Pos = fields(p.Pos, "X Y")
    return v
end

local function road(r)
    local v = fields(r, "RoadId CrossSectionKey bSync_od")
    v.Geometries = array(r.Geometries, function(g)
        local geom = fields(g, "Type CloType BS ES Length DK DK2 Ratio")
        geom.BP, geom.MP, geom.EP = point(g.BP), point(g.MP), point(g.EP)
        return geom
    end)
    v.ControlPoints = array(r.Elevations.ControlPoints, function(p)
        local cp = fields(p, "S Z")
        cp.Tangent = fields(p.Tangent, "X Y")
        return cp
    end)
    return v
end

local function ramp(e) return fields(e, "MainRoadId RampRoadId bAsOut") end
local function link(e) return fields(e, "PredecessorDualId PredecessorIsHead SuccessorDualId SuccessorIsHead ConnectRoadId") end
local function sync_flags(b, id)
    local out = {}
    b:GetRoadsNeedSync(id, out)
    return array(out, function(flag) return fields(flag, "X Y") end)
end

local function editor_state(b, id)
    local core = b.m_Core
    local roads = map_rows(core.Map_Road, road)
    local flags
    for _, r in ipairs(roads) do
        r.GetRoadsNeedSync = sync_flags(b, r.id)
        if r.id == id then flags = r.GetRoadsNeedSync end
    end
    return {world = identity(b:GetWorld()), editor = identity(b), preview_id = id, cursor = b.m_SnapshotCursor,
        selected = b:GetEditRoadId(), geo_index = b:GetEditGeoIndex(), operate = b:GetOperateType(),
        can_push = b:IsCanPushRoads(), GetRoadsNeedSync = flags or sync_flags(b, id), roads = roads,
        ramps = map_rows(core.RampManager.Map_Ramps, function(e)
            local v = fields(e, "bOnRightAsOut LaneOffsetAsOut bOnRightAsIn LaneOffsetAsIn")
            v.RampIn, v.RampOut, v.Ramps = ramp(e.RampIn), ramp(e.RampOut), array(e.Ramps, ramp)
            return v
        end),
        connections = map_rows(core.ConnectRoadManager.Map_ConnectRoads, function(e)
            return {HeadConnect = link(e.HeadConnect), TailConnect = link(e.TailConnect)}
        end)}
end

local function cancel(world, emit)
    local editors = in_world("RoadBuildingActor", world)
    assert(#editors == 1, "expected one editor in the viewport world")
    local b = editors[1]
    local id = b:GetEditRoadId()
    assert(math.type(id) == "integer" and id >= 0 and b:IsCanPushRoads(), "no selected pushable road")
    local built = {}
    for _, actor in ipairs(in_world("DualRoadGeom", world)) do
        built[actor.m_RightRoadID], built[actor.m_LeftRoadID] = true, true
    end
    local before = editor_state(b, id)
    local found = false
    for _, r in ipairs(before.roads) do
        assert(r.RoadId == r.id, "core road ID mismatch")
        if not built[r.id] then
            assert(r.id == id, "another uncommitted core road")
            found = true
        end
    end
    assert(found, "selection is absent from core or already built")
    local pending = false
    for _, flag in ipairs(before.GetRoadsNeedSync) do
        if flag.X == id then pending = true end
    end
    assert(pending, "selected preview has no native sync flag")
    emit("exercise_cancel_before", before)
    b:CancelOperate()
    emit("exercise_cancel_after", editor_state(b, id))
end

-- Only four fixed, empty request files in this process's isolated -UserDir.
-- Removing a file claims it once; its contents are never read or executed.
local function request_directory()
    local system = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local cmd = system:GetCommandLine()
    if type(cmd) ~= "string" then cmd = cmd:ToString() end
    cmd = " " .. cmd:lower():gsub("\\", "/")
    local _, count = cmd:gsub('%s%-userdir=', '')
    if count ~= 1 then return end
    local dir = cmd:match('%s%-userdir="([^"]+)"') or cmd:match('%s%-userdir=([^%s"]+)')
    local id = dir and dir:match("^e:/codex%-bulid/alignment_demo_optimizing/build/test%-user%-([%x%-]+)$")
    if id and id:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") then return dir end
end

local function vehicle_component(world)
    local vehicle, component
    for _, actor in ipairs(in_world("FGearVehicleActor", world)) do
        local c = actor.TrialRunComponent
        if c and c:IsValid() then
            assert(not component, "multiple vehicle trial components in viewport world")
            vehicle, component = actor, c
        end
    end
    assert(component, "no vehicle trial component in viewport world")
    return identity(vehicle), component
end

return function(emit)
    if os.getenv("WP1_EXERCISE") ~= "1" then return end
    local attempted, owned
    local ok_dir, dir = pcall(request_directory)
    if not ok_dir or not dir then
        emit("exercise_disabled", {reason = "isolated WP1 test directory unavailable"})
        return
    end

    local function start(world)
        assert(not attempted, "script start already attempted")
        local vehicle, c = vehicle_component(world)
        local component = identity(c)
        local prior = snapshot(c:GetSnapshot())
        assert(prior.Spec.Goal == DESIGN_VALIDATION and prior.RunId > 0
            and (prior.RunState == FINISHED or prior.RunState == ABORTED), "expected a terminal native DesignValidation run")
        emit("exercise_start_before", {world = world, vehicle = vehicle, component = component, GetSnapshot = prior})
        -- Native O is performed by the operator. Its input callbacks need not be reflected.
        -- Consume the attempt before the UFunction, even if a later read fails.
        local marker = assert(io.open(dir .. "/wp1-F7.started", "a+b"))
        local size = marker:seek("end")
        if size ~= 0 then marker:close(); error("script start already marked in this test directory") end
        assert(marker:write(tostring(prior.RunId)))
        assert(marker:close())
        attempted = true
        local started = snapshot(c:StartNearbyOdValidationTrial())
        emit("exercise_start_return", {component = component, ReturnValue = started})
        local s = snapshot(c:GetSnapshot())
        if started.RunId ~= prior.RunId and started.RunId == s.RunId and s.RunId > 0 and active(s)
            and started.Spec.Goal == DESIGN_VALIDATION and s.Spec.Goal == DESIGN_VALIDATION then
            owned = {world = world, vehicle = vehicle, component = component, RunId = s.RunId}
        end
        emit("exercise_start_after", {component = component, GetSnapshot = s, GetEvaluation = evaluation(c:GetEvaluation())})
    end

    local function abort(world)
        local run = owned
        assert(run and run.world == world, "no active script run in viewport world")
        local vehicle, c = vehicle_component(world)
        assert(run.vehicle == vehicle and run.component == identity(c), "trial component changed")
        local s = snapshot(c:GetSnapshot())
        assert(s.RunId == run.RunId and s.Spec.Goal == DESIGN_VALIDATION and active(s), "script run changed or ended")
        emit("exercise_abort_before", {run = run, Reason = OPERATOR_ABORT, GetSnapshot = s})
        owned = nil
        local stopped = snapshot(c:AbortTrial(OPERATOR_ABORT))
        emit("exercise_abort_after", {run = run, ReturnValue = stopped, GetSnapshot = snapshot(c:GetSnapshot())})
    end

    local function inspect(world)
        local vehicle, c = vehicle_component(world)
        emit("exercise_snapshot", {world = world, vehicle = vehicle, component = identity(c), GetSnapshot = snapshot(c:GetSnapshot())})
    end

    local actions = {F6 = cancel, F7 = start, F8 = abort, F9 = inspect}
    local function dispatch(key)
        local ok, err = pcall(function() actions[key](current_world(), emit) end)
        if not ok then emit("exercise_error", {key = key, error = tostring(err)}) end
    end
    -- UE4SS 4 RegisterKeyBind takes a Key integer. All actions run on the game thread.
    local keys = {"F6", "F7", "F8", "F9"}
    local bound = {}
    for _, key in ipairs(keys) do
        local ok, err = pcall(function()
            RegisterKeyBind(Key[key], function() ExecuteInGameThread(function() dispatch(key) end) end)
        end)
        if ok then bound[#bound + 1] = key else emit("exercise_bind_error", {key = key, error = tostring(err)}) end
    end
    LoopInGameThreadWithDelay(250, function()
        for _, key in ipairs(keys) do
            if os.remove(dir .. "/wp1-" .. key .. ".request") then
                dispatch(key)
                break
            end
        end
        return false
    end)
    emit("exercise_ready", {keys = bound, request_directory = dir, file_requests = true})
end
