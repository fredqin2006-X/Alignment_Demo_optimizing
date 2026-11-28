local function report(message)
    print("[AlignmentProbe] " .. message .. "\n")
end

report("Lua mod loaded")

local classes = {
    "DSPawnGameLevel", "RoadBuildingActor", "CloRoad", "RoadRampObject", "CloRoadLib",
    "CloRoadActor", "CloRoad_SeparateManager", "JunctionTopologyBlueprintLibrary", "BaseRampObject",
    "DSPlayerControllerGameLevel", "DSGameModeGameLevel", "RoadBuilding_CreateParams"
}
local hooks = {
    ["RoadBuildingActor"] = {
        "CreateGeo", "ConsecutiveGeo", "DirectConnectRoad", "Undo", "ExecuteTabToolAction",
        "OnCrossSectionKeyChanged", "SetOperateType", "RoadBuilding", "SeparateRoad",
        "SubmitDualRoads", "TryValidHit", "GenerateRoad"
    },
    ["RoadRampObject"] = {"UpdataRoadRamp"},
    ["BaseRampObject"] = {"StaticGenerateRamp"},
    ["JunctionTopologyBlueprintLibrary"] = {"CommitJunctionPlan", "AddJunctionManualIntent"},
    ["DSGameLevelSubsystem"] = {"SaveGameDelegateBP", "SaveGameFinishDelegateBP", "OpenSave"},
    ["DSGameInstanceSubsystem"] = {"SaveGameArchive", "SaveFreeArchive"},
}
ExecuteInGameThread(function()
    report("game thread callback ran")
    for _, name in ipairs(classes) do
        local ptr = StaticFindObject("/Script/DSGame." .. name)
        if ptr and ptr:IsValid() then
            report("class " .. ptr:GetFullName())
            ptr:ForEachFunction(function(fn)
                report("function " .. fn:GetFullName())
            end)
        end
    end
    for class, names in pairs(hooks) do
        for _, name in ipairs(names) do
            local path = "/Script/DSGame." .. class .. ":" .. name
            local fn = StaticFindObject(path)
            if fn and fn:IsValid() then
                local ok, reason = pcall(RegisterHook, path, function()
                    report("trace " .. path)
                end)
                if not ok then report("hook failed " .. path .. " " .. tostring(reason)) end
            end
        end
    end
end)

local tested = false
local function csv_value(value)
    if type(value) == "userdata" then value = value:ToString() end
    return '"' .. tostring(value):gsub('"', '""') .. '"'
end

local function save_table(table_object, filename, fields)
    local scripts = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")
    local path = scripts .. filename .. ".csv"
    local file = assert(io.open(path, "wb"))
    file:write("RowName,", table.concat(fields, ","), "\n")
    local names = table_object:GetRowNames()
    local count = 0
    for _, name in ipairs(names) do
        local key = type(name) == "string" and name or name:ToString()
        local row = table_object:FindRow(key)
        if row then
            local values = {csv_value(key)}
            for _, field in ipairs(fields) do values[#values + 1] = csv_value(row[field]) end
            file:write(table.concat(values, ","), "\n")
            count = count + 1
        end
    end
    file:close()
    report("CSV " .. filename .. " rows=" .. count .. " " .. path)
end

local function sample()
    local pawn = FindFirstOf("DSPawnGameLevel")
    if not pawn or not pawn:IsValid() then return end
    local before = pawn:GetCameraArmLength()
    local target = before + 100
    local ok, reason = pcall(function()
        pawn:SetCameraArmLength(target)
        report(pawn:GetFullName() .. " GetCameraArmLength before=" .. before ..
            " target=" .. target .. " after=" .. pawn:GetCameraArmLength())
    end)
    pawn:SetCameraArmLength(before)
    if not ok then report("camera probe failed " .. tostring(reason)) end
    tested = true
end
LoopInGameThreadWithDelay(1500, function()
    if not tested then
        local ok, reason = pcall(sample)
        if not ok then
            report("level probe error " .. tostring(reason))
            tested = true
        end
    end
    return tested
end)
RegisterKeyBind(Key.F6, function() ExecuteInGameThread(sample) end)
RegisterKeyBind(Key.F8, function()
    ExecuteInGameThread(function()
        local ok, reason = pcall(function()
            local path = "/Game/Blueprints/DataTables/DT_RoadDesignStandard.DT_RoadDesignStandard"
            local obj = StaticFindObject(path)
            if not obj or not obj:IsValid() then obj = LoadAsset(path) end
            if not obj or not obj:IsValid() then report("DT_RoadDesignStandard not loaded"); return end
            save_table(obj, "DT_RoadDesignStandard", {
                "StandardKey", "Standard", "Country", "RoadClass", "DesignSpeed",
                "MinRadiusGeneral", "MinRadiusExtreme", "MaxGrade", "LaneWidth",
                "MaxSuperelevation", "DefaultCrossSlopePct", "MinStoppingSightDistance",
                "MinClearanceGeneral", "MinClearanceExtreme", "SourceNote"
            })
            for _, dt in ipairs(FindAllOf("DataTable") or {}) do
                if dt:IsValid() then
                    local row_struct = dt:GetRowStruct()
                    if row_struct and row_struct:IsValid() and row_struct:GetFullName():find("RouteConstraintProfileRow") then
                        save_table(dt, "RouteConstraintProfileRow", {
                            "ProfileName", "DesignSpeed", "WarnMinRadius", "SevereWarnMinRadius",
                            "BlockMinRadius", "WarnMaxGradePct", "BlockMaxGradePct",
                            "WidthTransitionFactor", "WarnStoppingSightDistance"
                        })
                    end
                end
            end
        end)
        if not ok then report("table probe error " .. tostring(reason)) end
    end)
end)
RegisterKeyBindAsync(Key.F7, function()
    if type(DumpJMAP) == "function" then DumpJMAP(false, true) else report("DumpJMAP unavailable") end
    if type(GenerateSDK) == "function" then GenerateSDK() else report("GenerateSDK unavailable") end
end)
RegisterKeyBind(Key.F9, function()
    ExecuteInGameThread(function()
        local ok, reason = pcall(function()
            local scripts = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")
            local roads = FindAllOf("DualRoadGeom") or {}
            report("dual actors " .. #roads)
            for i, road in ipairs(roads) do
                if road:IsValid() then
                    local suffix = tostring(i)
                    report("road " .. suffix .. " " .. road:GetFullName() .. " key=" ..
                        road.m_CrossSectionKey:ToString() .. " speed=" .. road.m_RSDLElementData.DesignSpeed)
                    local lanes = road.m_CrossSectionLaneParam
                    lanes:ForEach(function(_, entry)
                        local row = entry:get()
                        report("lane " .. row.LaneId .. " type=" .. row.LaneType .. " width=" .. row.LaneWidth)
                    end)
                    for _, side in ipairs({"Left", "Right"}) do
                        local xml = road["m_strOpenDRIVE_" .. side]:ToString()
                        report("road " .. suffix .. " OpenDRIVE " .. side .. " bytes=" .. #xml)
                        if #xml > 0 then
                            local file = assert(io.open(scripts .. "road-" .. suffix .. "-" .. side .. ".xodr", "wb"))
                            file:write(xml)
                            file:close()
                        end
                    end
                end
            end
            local pawn = FindFirstOf("DSPawnGameLevel")
            local system = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
            if pawn and pawn:IsValid() and system and system:IsValid() then
                for _, command in ipairs({"Traffic.DumpRoadLanes", "Traffic.DumpJunctionTopology",
                    "Traffic.DumpXodrNetwork", "Traffic.DumpStuck"}) do
                    system:ExecuteConsoleCommand(pawn, command, nil)
                    report("dispatched " .. command)
                end
            end
        end)
        if not ok then report("road probe error " .. tostring(reason)) end
    end)
end)
RegisterKeyBind(Key.F10, function()
    ExecuteInGameThread(function()
        local scripts = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])")
        local path = scripts .. "p0-import.xodr"
        local file = io.open(path, "rb")
        if not file then return end
        file:close()
        local pawn = FindFirstOf("DSPawnGameLevel")
        local importer = FindFirstOf("OpenDRIVE_AccessCtrl")
        if not pawn or not pawn:IsValid() or not importer or not importer:IsValid() then
            report("OpenDRIVE import trial requires a level and a live importer")
            return
        end
        local ok, reason = pcall(function()
            report("OpenDRIVE trial road count before=" .. importer:GetRoadCount())
            importer:LoadXodrFile(path)
            report("OpenDRIVE trial call returned")
            ExecuteInGameThreadWithDelay(1000, function()
                local live = FindFirstOf("OpenDRIVE_AccessCtrl")
                if live and live:IsValid() then report("OpenDRIVE trial road count after=" .. live:GetRoadCount()) end
            end)
        end)
        if not ok then report("OpenDRIVE import probe error " .. tostring(reason)) end
    end)
end)

