-- WP1, build 7ead11e2. RegisterHook callbacks must fall through without
-- returning a value (even false would override a native return value).
local function scalar(value)
    local kind = type(value)
    if kind == "number" then
        if value ~= value then return "NaN" end
        if value == math.huge then return "+Infinity" end
        if value == -math.huge then return "-Infinity" end
        return value
    end
    if kind == "string" or kind == "boolean" then return value end
    return assert(value:ToString())
end

local function fields(obj, names)
    local result = {}
    for name in names:gmatch("%S+") do result[name] = scalar(obj[name]) end
    return result
end

local function array(values, read)
    local result = {}
    values:ForEach(function(_, ref)
        result[#result + 1] = read(ref:get())
    end)
    return result
end

local function spec(obj)
    return fields(obj, "Goal RouteId RouteVersion DesignSpeedKmh CruiseSpeedKmh SpeedStrategy SettleTimeoutSec RunTimeoutSec TelemetryHz")
end

local function evaluation(obj)
    local result = fields(obj, "EffectiveTimeSec bEffectiveTimeValid MaxSpeedKmh PeakAbsLateralCm CruiseAttainmentFraction "
        .. "DesignSpeedCoverageFraction EnvelopeCoverageFraction StraightDesignCoverageFraction DesignAcceptance Attribution "
        .. "PeakLonAccelMps2 PeakLonBrakeMps2")
    result.WorstIntervals = array(obj.WorstIntervals, function(row)
        return fields(row, "StationStartCm StationEndCm TimeStartSec TimeEndSec PeakAbsLateralCm PeakSpeedKmh")
    end)
    result.ProblemCards = array(obj.ProblemCards, function(row)
        local card = fields(row, "Kind StationStartCm StationEndCm PeakAbsLateralCm PeakSpeedKmh Summary")
        card.WorldLocation = fields(row.WorldLocation, "X Y Z")
        return card
    end)
    return result
end

local function snapshot(obj)
    local result = fields(obj, "RunId RunState EndReason ElapsedSec bReachedDestination SampleCount bAccepted")
    result.Spec = spec(obj.Spec)
    result.Evaluation = evaluation(obj.Evaluation)
    return result
end

local function connection(obj)
    local result = fields(obj, "TrafficRule MainLaneID SubAutoSelect ParallelLen GradientLen GradientInitWid varSpeedLen "
        .. "smallR C1 Z1 C2 Z2 SubStopLaneLenth OnlySingleDriving bSidewalk SidewalkDist outMainRoadS outIsSubHead")
    result.MainRoadId = fields(obj.MainRoadId, "RoadId DualID")
    result.SubRoadID = fields(obj.SubRoadID, "RoadId DualID")
    result.ContinuousRampData = fields(obj.ContinuousRampData, "LoopLaneCount LastDriveLaneID TLaneID")
    return result
end

local function chord(obj)
    local result = fields(obj, "bCtrl bShift bAlt bCmd")
    result.Key = scalar(obj.Key.KeyName)
    return result
end

local function vehicle_state(actor)
    local component = actor.TrialRunComponent
    local result = {DriveModeToggleChord = chord(actor.DriveModeToggleChord), CautiousCruiseChord = chord(actor.CautiousCruiseChord)}
    if component and component:IsValid() then
        result.TrialRunComponent = component:GetFullName()
        result.Snapshot = snapshot(component.Snapshot)
    end
    return result
end

local function ramp_state(actor)
    local result = fields(actor, "m_RoadOut m_SubIsHead m_MainDirect m_RoadSide m_Road_Base_S")
    result.m_ConnetData = connection(actor.m_ConnetData)
    return result
end

local function loaded(path)
    local obj = StaticFindObject(path)
    return obj and obj:IsValid()
end

local function equal(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, value in pairs(a) do
        if not equal(value, b[key]) then return false end
    end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

-- Read classes separately so an unavailable class cannot suppress the other.
-- Keep only copied Lua values between ticks. Never retain a remote parameter.
local function sampler(emit, class, read)
    local previous = {}
    return function()
        local current = {}
        for _, actor in ipairs(FindAllOf(class) or {}) do
            if actor:IsValid() then
                local name = actor:GetFullName()
                if name:find("/MapLevel05.", 1, true) then
                    local address = string.format("0x%x", actor:GetAddress())
                    local ok, data = pcall(read, actor)
                    local record = {object = name, address = address}
                    if ok then record.state = data else record.read_error = tostring(data) end
                    current[address] = record
                    if not equal(previous[address], record) then emit(class, record) end
                end
            end
        end
        for address, record in pairs(previous) do
            if not current[address] then
                emit("object_no_longer_observed", {class = class, object = record.object, address = address})
            end
        end
        previous = current
    end
end

return function(emit)
    local prefix = "/Script/DSGame."
    local trial = "DSVehicleTrialRunComponent:"
    local late = {}

    -- UE4SS 4 native post hooks receive (context, ReturnValue, inputs...).
    -- Blueprint functions take a single post callback. All argument/return
    -- wrappers are unwrapped and copied synchronously inside the observer.
    local function hook(path, names, readers, read_return, accept)
        local blueprint = path:sub(1, 6) == "/Game/"
        local getter = path == trial .. "GetSnapshot" or path == trial .. "GetEvaluation"
        if not blueprint then path = prefix .. path end
        local function callback(phase, read)
            return function(ctx, ...)
                local ok, data = pcall(read, ctx, ...)
                if ok then
                    if data then
                        data.phase = phase
                        emit(path, data)
                    end
                else
                    emit("read_error", {path = path, phase = phase, error = tostring(data)})
                end
            end
        end
        local pre = callback(blueprint and "bp_post" or "pre", function(ctx, ...)
            local name = ctx:get():GetFullName()
            if accept and not accept(name, ...) then return end
            local result = {object = name}
            for i, key in ipairs(names or {}) do
                local param = select(i, ...)
                result[key] = ((readers and readers[key]) or scalar)(param:get())
            end
            return result
        end)
        local post
        if read_return then
            local last_getter = {}
            post = callback("post", function(ctx, value)
                local object = ctx:get()
                local name = object:GetFullName()
                if getter then
                    -- A HUD may call these every frame. Sample each component
                    -- once a second, and immediately at run/state transitions.
                    local s = object.Snapshot
                    local key = table.concat({os.time(), s.RunId, s.RunState, s.EndReason}, "/")
                    if last_getter[name] == key then return end
                    last_getter[name] = key
                end
                return {object = name, ReturnValue = read_return(value:get())}
            end)
            if getter then pre = function() end end
        end
        local function install()
            local ok, detail
            if post then ok, detail = pcall(RegisterHook, path, pre, post)
            else ok, detail = pcall(RegisterHook, path, pre) end
            emit("hook", {path = path, installed = ok, error = not ok and tostring(detail) or nil})
        end
        if blueprint and not loaded(path) then
            late[path] = install
            emit("hook_deferred", {path = path})
        else
            install()
        end
    end

    hook(trial .. "ConfigureTrial", {"InSpec"}, {InSpec = spec}, snapshot)
    hook(trial .. "StartTrial", nil, nil, snapshot)
    hook(trial .. "StartNearbyOdValidationTrial", nil, nil, snapshot)
    hook(trial .. "StartNearbyOdCruiseTrial", {"CruiseSpeedKmh"}, nil, snapshot)
    hook(trial .. "AbortTrial", {"Reason"}, nil, snapshot)
    hook(trial .. "GetSnapshot", nil, nil, snapshot)
    hook(trial .. "GetEvaluation", nil, nil, evaluation)
    hook(trial .. "JumpToProblemCard", {"Index"})
    hook(trial .. "HandleDestinationReached")
    hook(trial .. "HandleVehicleFail", {"NewState", "PreviousState", "Telemetry"}, {Telemetry = function(obj)
        return fields(obj, "SpeedKmh ForwardSpeedMps RightSpeedMps UpDotWorld ContactRatio AverageWheelLoad "
            .. "MaxLongitudinalSlip MaxLateralSlip ImpactG ThrottleInput BrakeInput SteeringInput "
            .. "WheelCount ContactWheelCount bAnyWheelContact bAllWheelsAirborne bHandbrakeInput bOverSteering bUnderSteering")
    end})
    hook("FGearVehicleActor:HandleToggleDriveMode")
    hook("FGearVehicleActor:HandleStartCautiousCruise")
    hook("MissionDirectorActor:ActiveDriveMission", {"InMissionId"})
    hook("MissionDirectorActor:ExitVehicle")
    hook("RoadBuildingActor:CaptureAutoDrive")
    local drive_view = "/Game/Blueprints/Gameplay/Drive/UI_DriveView.UI_DriveView_C:"
    hook(drive_view .. "Construct")
    hook(drive_view .. "Destruct")

    hook("AlignmentLabActor:CreateDockedRampFromActive", {"StationM", "Side", "bIsEntry", "PresetRowName"}, nil, scalar)
    hook("AlignmentLabActor:SlideActiveRampDock", {"DeltaStationM", "bEntryDock"})
    hook("UI_QuickToolBar:DispatchTabToolAction", {"InActionTags"}, {InActionTags = function(tags)
        return array(tags, scalar)
    end})
    hook("RoadBuildingActor:ExecuteTabToolAction", {"InAction"})
    hook("RoadBuildingActor:SetOperateType", {"InType"})
    hook("RoadBuildingActor:OnCrossSectionKeyChanged", {"InKey"})
    hook("RoadBuildingActor:AdjustRampPointDir", {"Value"})
    local function clicked(_, flag) return flag:get() == true end
    hook("RoadBuildingActor:CreateGeo", {"bClicked"}, nil, nil, clicked)
    hook("RoadBuildingActor:DirectConnectRoad", {"bClicked", "bHead"}, nil, nil, clicked)
    hook("RoadBuildingActor:LaneOffsetRoad", {"bClicked", "bHead"}, nil, nil, clicked)
    hook("BaseRampObject:StaticGenerateRamp", {"ConnetData", "IsUpdataAlongLine"}, {ConnetData = connection}, scalar)
    hook("RoadRampObject:UpdataRoadRamp", {"JunctionData", "bCreate", "bUpdateContinuous"}, {JunctionData = connection}, scalar)
    local button = "/Game/Blueprints/UI/Components/Button/WT_Button.WT_Button_C:BndEvt__WT_Button_Button_"
    local function merge_button(name) return name:find("WT_Bt_Merge", 1, true) ~= nil end
    for _, event in ipairs({"K2Node_ComponentBoundEvent_2_OnButtonPressedEvent",
        "K2Node_ComponentBoundEvent_3_OnButtonReleasedEvent", "Operation_K2Node_ComponentBoundEvent_4_OnButtonClickedEvent"}) do
        hook(button .. event .. "__DelegateSignature", nil, nil, nil, merge_button)
    end
    -- main.lua also records native ShowTip / DSTools:Warning and :Error.
    hook("/Game/Blueprints/UI/Popups/Tips/UI_Tips.UI_Tips_C:ShowTip", {"Message", "Time"})

    local samples = {FGearVehicleActor = sampler(emit, "FGearVehicleActor", vehicle_state),
        BaseRampObject = sampler(emit, "BaseRampObject", ramp_state)}
    LoopInGameThreadWithDelay(1000, function()
        for path, install in pairs(late) do
            if loaded(path) then
                install()
                late[path] = nil
            end
        end
        for class, sample in pairs(samples) do
            local ok, err = pcall(sample)
            if not ok then emit("read_error", {class = class, error = tostring(err)}) end
        end
        return false
    end)
end
