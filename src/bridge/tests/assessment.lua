-- Replay the actual WP1 values through the production readers. All UE objects here are doubles.
local scripts = assert(arg[1])
local json = dofile(scripts .. "/json.lua")
local history = scripts .. "/../../../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl"
local events, roads = {}, {}
for line in io.lines(history) do
    local event = json.decode(line)
    if event.event == "evaluation" then roads[event.data.road_id] = event.data end
    if event.event:match("^exercise_") then events[event.event] = event.data end
end
local function obj(name, address)
    return {GetFullName = function() return name end, GetAddress = function() return address end,
        IsValid = function() return true end}
end
local world, engine = obj("MapLevel05", 1), obj("engine", 2)
local car, component = obj("vehicle", 3), obj("component", 4)
car.TrialRunComponent = component
car.GetWorld = function() return world end
FindAllOf = function(name) assert(name == "FGearVehicleActor"); return {car} end
local failed = events.exercise_start_before.GetSnapshot
local running = events.exercise_start_after.GetSnapshot
local aborted = events.exercise_abort_after.GetSnapshot
local state, starts, aborts, now, seq = failed, 0, 0, 1000, 0
component.GetSnapshot = function() return state end
component.GetEvaluation = function() return state.Evaluation end
component.StartNearbyOdValidationTrial = function() starts = starts + 1; state = running; return state end
component.AbortTrial = function(_, reason) assert(reason == 7); aborts = aborts + 1; state = aborted; return state end
local trial, poll = dofile(scripts .. "/vehicle_trial.lua")(function() return now end, function()
    seq = seq + 1
    return "test-" .. seq
end)
local function query(method, token)
    return trial("vehicle_trial." .. method, {run_id = token}, world, false)
end
local function denied(code, method, token)
    local ok, err = pcall(query, method, token)
    assert(not ok and type(err) == "table" and err.code == code, tostring(err))
    return err
end
local first = query("get")
assert(first.verdict == "failed" and first.snapshot.EndReason == 8)
assert(first.evaluation.value.ProblemCards[1].Summary == failed.Evaluation.ProblemCards[1].Summary)
local started = query("start")
assert(starts == 1 and started.snapshot.RunId == 2 and started.coverage.scope == "trial_only")
assert(started.coverage.route_id == "NearbyOd" and started.coverage.route_version == 0)
assert(started.verdict == "not_evaluated" and started.run_id ~= first.run_id)
denied("E_GAME_STATE", "start")
denied("E_NOT_FOUND", "abort", first.run_id)
denied("E_BAD_PARAMS", "abort")
assert(aborts == 0 and starts == 1)
world = obj("MapLevel05", 19)
denied("E_NOT_FOUND", "abort", started.run_id)
local new_world = query("get")
assert(new_world.run_id ~= started.run_id and new_world.snapshot.RunId == 2)
car.GetAddress = function() return 50 end
denied("E_NOT_FOUND", "get", new_world.run_id)
local new_car = query("get")
component.GetAddress = function() return 51 end
denied("E_NOT_FOUND", "abort", new_car.run_id)
local current = query("get")
assert(aborts == 0)
now = now + 120001
local late = denied("E_TIMEOUT", "get", current.run_id)
assert(late.data.run_id == current.run_id and late.data.verdict == "not_evaluated")
-- Even a later native Completed/Passed cannot promote an expired observation.
local passed = json.decode(json.encode(running))
passed.RunState, passed.EndReason, passed.Evaluation.DesignAcceptance, passed.bReachedDestination = 4, 1, 1, true
state = passed
assert(denied("E_TIMEOUT", "get").data.snapshot.Evaluation.DesignAcceptance == 1)
state = running
-- Observing another vehicle must not reset the original scoped token or its deadline.
local original_address = car.GetAddress
car.GetAddress = function() return 85 end
component.GetAddress = function() return 86 end
local other = query("get")
assert(other.run_id ~= current.run_id)
car.GetAddress = original_address
component.GetAddress = function() return 51 end
assert(denied("E_TIMEOUT", "get").data.run_id == current.run_id)
local stop = query("abort", current.run_id)
assert(aborts == 1 and stop.snapshot.EndReason == 7 and stop.verdict == "not_evaluated")
denied("E_GAME_STATE", "abort", current.run_id)
passed.RunId, state = 3, passed
local complete = query("get")
assert(complete.verdict == "passed" and not complete.coverage.road_version_known)
-- Exit driving: a named terminal record keeps its native verdict and coverage.
car.TrialRunComponent = nil
local archive = trial("vehicle_trial.get", {run_id = complete.run_id}, world, true)
assert(archive.observation == "historical" and archive.building_pawn_active and archive.verdict == "passed")
assert(query("get", first.run_id).verdict == "failed")
denied("E_GAME_STATE", "get")
denied("E_GAME_STATE", "abort", complete.run_id)
car.TrialRunComponent = component
component.GetEvaluation = function() error("evaluation unavailable") end
assert(query("get").verdict == "not_evaluated")
assert(not query("get").evaluation.ok)
assert(query("get", complete.run_id).verdict == "passed")
component.GetEvaluation = function() return state.Evaluation end
state = json.decode(json.encode(passed))
state.RunId, state.EndReason = 4, 3
assert(denied("E_TIMEOUT", "get").data.verdict == "not_evaluated")

state.EndReason = 1
assert(denied("E_TIMEOUT", "get").data.snapshot.Evaluation.DesignAcceptance == 1)

-- A native mutation followed by a read failure preserves its returned raw snapshot.
local snapshot_reader, start_native = component.GetSnapshot, component.StartNearbyOdValidationTrial
component.StartNearbyOdValidationTrial = function()
    component.GetSnapshot = function() error("readback failed") end
    return running
end
local lost = denied("E_GAME_STATE", "start")
assert(lost.data.native_return.RunId == running.RunId and lost.data.snapshot_error:find("readback failed", 1, true))
component.GetSnapshot, component.StartNearbyOdValidationTrial = snapshot_reader, start_native

-- Game-thread sampler observes completion between public queries and the return to building.
state = json.decode(json.encode(running))
state.RunId = 12
local pending = query("get")
state.RunState, state.EndReason, state.Evaluation.DesignAcceptance = 4, 1, 1
now = now + 501
poll(function() return world, false end)
car.TrialRunComponent = nil
local sampled = trial("vehicle_trial.get", {run_id = pending.run_id}, world, true)
assert(sampled.observation == "historical" and sampled.verdict == "passed" and sampled.building_pawn_active)

local function ref(v) return {get = function() return v end} end
local function foreach(items)
    return {ForEach = function(_, fn) for i, item in ipairs(items) do fn(i, ref(item)) end end}
end
local function wrap(items)
    local out = {}
    for i, item in ipairs(items) do out[i] = ref(item) end
    return out
end
local actor = obj("registered road", 100)
actor.GetWorld = function() return world end
actor.IsA = function() return true end
local registry = obj("OpenDRIVE_AccessCtrl", 110)
registry.GetOuter = function() return engine end
registry.m_GameRoad = foreach({actor})
FindFirstOf = function(class) assert(class == "OpenDRIVE_AccessCtrl"); return registry end
local lib, quality = obj("CloRoadLib", 120), obj("RoadQualityBPLib", 130)
StaticFindObject = function(path)
    if path:match("Default__CloRoadLib$") then return lib end
    if path:match("Default__RoadQualityBPLib$") then return quality end
    assert(path:match("DualRoadGeom$"))
    return obj("DualRoadGeom", 140)
end
local row = assert(roads["0"])
actor.m_RightRoadID, actor.m_DualID = 0, 17 -- deliberately distinct IDs
lib.GetLog_DesignStandard = function(_, id, out) assert(id == 0); out[1] = ref("  原文  ") end
quality.GetAllRoadQualityItems = function(_, ids) assert(#ids == 1 and ids[1] == 17); return wrap(row.GetAllRoadQualityItems.value) end
local report = row.CalcRoadQuantityReport.value
local raw_report = json.decode(json.encode(report))
report.Earthwork.StationData = wrap(report.Earthwork.StationData)
quality.CalcRoadQuantityReport = function(_, ids) assert(#ids == 1 and ids[1] == 17); return report end
local core = {RoadId = 0, Logs_DesignStandard = foreach({})}
local editor = obj("editor", 150)
editor.m_Core = {Map_Road = {Find = function(_, id) assert(id == 0); return ref(core) end}}
local evaluate = dofile(scripts .. "/road_evaluation.lua")
local function road(id) return evaluate(engine, world, id, function() return editor end) end
local result = road("0")
assert(result.quality_items.ok and #result.quality_items.value == 7 and result.quantity_report.ok)
assert(result.road_id == "0" and result._feedback_context == world:GetAddress() .. "/150")
assert(result.observed_at_utc:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%dZ$"))
for i, item in ipairs(result.quality_items.value) do
    local native = row.GetAllRoadQualityItems.value[i]
    assert(item.Unit == native.Unit and item.Value == native.Value and item.Score == native.Score)
    assert(item.comparison_granularity == "native_read_only")
end
assert(result.quantity_report.value.ProtectionArea == raw_report.ProtectionArea)
assert(#result.quantity_report.value.Earthwork.StationData == #raw_report.Earthwork.StationData)
local quantity_paths = {}
for _, item in ipairs(result.quantity_items) do
    assert(not quantity_paths[item.field_path])
    if item.field_path == "Earthwork.CutVolume" or item.field_path == "Earthwork.FillVolume" then
        assert(item.unit == "m³" and item.unit_source == "same_road_ui")
        assert(item.comparison_granularity == "same_road_ui")
    else
        assert(item.unit == nil and item.unit_source == "not_reported")
        assert(item.comparison_granularity == "native_read_only")
    end
    quantity_paths[item.field_path] = true
end
assert(quantity_paths["ProtectionArea"] and quantity_paths["Earthwork.CutVolume"])
if #raw_report.Earthwork.StationData > 0 then assert(quantity_paths["Earthwork.StationData[].CutArea"]) end
assert(result.coverage.quantity_source == "RoadQualityBPLib.CalcRoadQuantityReport")
assert(result.coverage.quantity_attribution == "unknown")
assert(#result.design_standard_logs.property.value == 0 and result.design_standard_logs.getter.value[1] == "  原文  ")
assert(result.coverage.dual_ids[1] == 17 and result.coverage.verdict == "not_evaluated")
quality.CalcRoadQuantityReport = function() error("native quantity failure") end
core.RoadId = 99
local partial = road("0")
assert(not partial.design_standard_logs.property.ok and not partial.design_standard_logs.getter.ok)
assert(partial.quality_items.ok and partial.quantity_report.error:find("native quantity failure", 1, true))
assert(partial._feedback_context == nil and #partial.quantity_items == 0)
local ok, err = pcall(road, "1")
assert(not ok and err.code == "E_NOT_FOUND")
print("WP1 evaluation, Failed/cards, native abort, scoped ID reuse, completed, timeout and late snapshots verified")
print("WP3 native units, UTC observation, editor binding, quantity provenance and item granularity verified")
