-- Development-only reflection probe. Installed only with -Probe.
local function report(text)
    print("[Phase2Probe] " .. text .. "\n")
end
local function value(arg)
    if arg == nil then return "nil" end
    local ok, result = pcall(function() return arg:get() end)
    if not ok then result = arg end
    if type(result) == "userdata" then
        local success, str = pcall(function() return result:ToString() end)
        if success then return str end
        return "<object>"
    end
    return tostring(result)
end
local hooks = {
    RoadBuildingActor = {"OnCrossSectionKeyChanged", "OnCrossSectionTypeChanged", "SubmitDualRoads", "Undo"},
    DSMessageWidget = {"ShowMessageBox"},
    DSTipsWidget = {"Warning"},
    DSGameInstanceSubsystem = {"SaveGameArchive","LoadGameArchive"}
}
ExecuteInGameThreadWithDelay(6000, function()
    for class, names in pairs(hooks) do
        for _, name in ipairs(names) do
            local path = "/Script/DSGame." .. class .. ":" .. name
            local ok, detail = pcall(RegisterHook, path, function(_, ...)
                local args = {}
                for i = 1, select("#", ...) do args[i] = value(select(i, ...)) end
                report(path .. " | " .. table.concat(args, " | "))
            end)
            report("hook " .. path .. " " .. tostring(ok) .. " " .. tostring(detail))
        end
    end
    GenerateSDK()
    DumpAllObjects()
    DumpJMAP()
    report("dumps complete")
end)
