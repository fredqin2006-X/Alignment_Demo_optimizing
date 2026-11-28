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
        if type(v) == "number" and (v ~= v or math.abs(v) == math.huge) then v = v ~= v and "NaN" or (v > 0 and "+Infinity" or "-Infinity") end
        copy[name] = v
    end
    return copy
end

-- UE4SS 4 exposes reflected TArrays via ForEach. Function return/out arrays
-- may be nested Lua arrays with materialized rows or UnrealParam elements
-- (Snapshot.Evaluation.ProblemCards / WorstIntervals). Copy before another call.
local function array(values, read)
    local out = {}
    if type(values) == "table" and not values.ForEach then
        local length = #values
        for key in pairs(values) do
            assert(math.type(key) == "integer" and key >= 1 and key <= length, "invalid native array key")
        end
        for i = 1, length do
            local entry = assert(values[i], "missing native array element")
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


local function fail(code, message, data)
    error({code = code, message = message, data = data}, 0)
end

local function current_vehicle(world)
    local found, component
    for _, actor in ipairs(FindAllOf("FGearVehicleActor") or {}) do
        if actor:IsValid() then
            local owner = actor:GetWorld()
            if owner and owner:IsValid() and identity(owner) == identity(world) then
                local trial = actor.TrialRunComponent
                if trial and trial:IsValid() then
                    if found then fail("E_GAME_STATE", "当前世界有多个试验车辆") end
                    found, component = actor, trial
                end
            end
        end
    end
    if not found then fail("E_GAME_STATE", "当前世界没有试验车辆") end
    return found, component
end

-- Each issued token identifies one observed native run in this loaded bridge.
-- Only copied identifiers and deadline state survive the game-thread callback.
return function(clock, allocate_token)
    local watching, next_poll
    -- A component can temporarily disappear from the active world. Keep its last identity
    -- and deadline, so switching back cannot mint a fresh observation for an expired run.
    local scopes = {}
    local history, order = {}, {}
    local function retain(result, expired)
        local prior = history[result.run_id]
        if prior and prior.result.evaluation.ok then return end
        if not prior then
            order[#order + 1] = result.run_id
            if #order > 64 then history[table.remove(order, 1)] = nil end
        end
        history[result.run_id] = {result = result, expired = expired}
    end
    local function matches(current, world, vehicle, component, s)
        return current and current.world == world and current.vehicle == vehicle
            and current.component == component and current.native_id == s.RunId
            and current.route_id == s.Spec.RouteId and current.route_version == s.Spec.RouteVersion
    end

    local function read(method, params, world, building)
        local record = method == "vehicle_trial.get" and history[params.run_id]
        if record then
            -- A terminal snapshot is immutable. Keep its observation world/vehicle and
            -- label it explicitly even if another run now has the same numeric RunId.
            local copy = {}
            for key, value in pairs(record.result) do copy[key] = value end
            copy.observation, copy.building_pawn_active = "historical", building
            copy.native_return = nil
            if record.expired then fail("E_TIMEOUT", "试验超时", copy) end
            return copy
        end
        local actor, c = current_vehicle(world)
        local w, v, component = identity(world), identity(actor), identity(c)
        local s = snapshot(c:GetSnapshot())
        local scope = table.concat({w, v, component}, "\0")
        local current = scopes[scope]
        local returned
        local function confirm()
            local ok, observed = pcall(function() return snapshot(c:GetSnapshot()) end)
            if not ok then
                fail("E_GAME_STATE", "无法核对原生试验调用的结果", {native_return = returned, snapshot_error = tostring(observed)})
            end
            return observed
        end
        local now = clock()
        local is_start = method == "vehicle_trial.start"
        local is_abort = method == "vehicle_trial.abort"
        if is_abort and type(params.run_id) ~= "string" then
            fail("E_BAD_PARAMS", "中止试验需要完整运行身份")
        end
        if is_start then
            if active(s) then fail("E_GAME_STATE", "当前车辆已有运行中的试验", {snapshot = s}) end
            if matches(current, w, v, component, s) and not history[current.token] then
                -- Final sample before a new start replaces the component's terminal snapshot.
                pcall(read, "vehicle_trial.get", {run_id = current.token}, world, building)
            end
            local previous = s.RunId
            returned = snapshot(c:StartNearbyOdValidationTrial())
            s = confirm()
            if not returned.bAccepted or not s.bAccepted or returned.RunId == previous or returned.RunId ~= s.RunId
                or returned.Spec.Goal ~= DESIGN_VALIDATION or returned.Spec.RouteId ~= s.Spec.RouteId
                or returned.Spec.RouteVersion ~= s.Spec.RouteVersion then
                fail("E_GAME_STATE", "试验启动未得到新的原生运行回执", {native_return = returned, snapshot = s})
            end
        end
        if s.Spec.Goal ~= DESIGN_VALIDATION or s.RunId <= 0 or not (active(s) or s.RunState == FINISHED or s.RunState == ABORTED) then
            fail("E_GAME_STATE", "当前车辆没有可核对的设计验证运行", {snapshot = s, native_return = returned})
        end
        if params.run_id and (not matches(current, w, v, component, s) or current.token ~= params.run_id) then
            fail("E_NOT_FOUND", "试验身份与当前世界、车辆或原生运行不符")
        end
        if not matches(current, w, v, component, s) or is_start then
            current = {world = w, vehicle = v, component = component, native_id = s.RunId,
                route_id = s.Spec.RouteId, route_version = s.Spec.RouteVersion, token = allocate_token(),
                deadline = now + 120000, expired = false, observed_terminal = false}
            scopes[scope] = current
        end
        if not current.observed_terminal and clock() >= current.deadline then current.expired = true end
        if is_abort then
            if not active(s) then fail("E_GAME_STATE", "试验已结束", {snapshot = s}) end
            returned = snapshot(c:AbortTrial(OPERATOR_ABORT))
            s = confirm()
            if not matches(current, w, v, component, s) or s.RunState ~= ABORTED or s.EndReason ~= OPERATOR_ABORT
                or returned.RunId ~= s.RunId or returned.RunState ~= s.RunState or returned.EndReason ~= s.EndReason then
                fail("E_GAME_STATE", "试验中止未得到匹配的原生回执", {native_return = returned, snapshot = s})
            end
        end
        local read_ok, e = pcall(function() return evaluation(c:GetEvaluation()) end)
        local result = {observation = "live", run_id = current.token, world = w, vehicle = v, component = component,
            snapshot = s, native_return = returned, evaluation = read_ok and {ok = true, value = e}
                or {ok = false, error = tostring(e)}, building_pawn_active = building,
            coverage = {scope = "trial_only", route_id = s.Spec.RouteId, route_version = s.Spec.RouteVersion,
                road_version_known = false}, verdict = "not_evaluated"}
        if s.EndReason == 3 then current.expired = true end
        local expired = current.expired
        if s.RunState == FINISHED or s.RunState == ABORTED then
            current.observed_terminal = true
            if not expired and read_ok and s.bAccepted and s.Evaluation.DesignAcceptance == e.DesignAcceptance then
                if s.RunState == FINISHED and s.EndReason == 1 and e.DesignAcceptance == 1 then
                    result.verdict = "passed"
                elseif s.EndReason ~= OPERATOR_ABORT and e.DesignAcceptance == 2 then
                    result.verdict = "failed"
                end
            end
            retain(result, expired)
            watching = nil
        elseif not expired then
            watching = current
            next_poll = clock() + 500
        end
        if expired and not is_abort then
            watching = nil
            fail("E_TIMEOUT", "试验超时", result)
        end
        return result
    end
    -- Capture a terminal state while the actor still exists. Never start or abort from this sampler.
    local function poll(context)
        if not watching or clock() < next_poll then return end
        local tracked = watching
        next_poll = clock() + 500
        local ok = pcall(function()
            local world, building = context()
            read("vehicle_trial.get", {run_id = tracked.token}, world, building)
        end)
        if not ok and clock() >= tracked.deadline then watching = nil end
    end
    return read, poll
end
