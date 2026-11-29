local M = {}
local unavailable = "unavailable"

local function field(object, name)
    local ok, value = pcall(function() return object[name] end)
    if ok then return value end
end

local function number(row, name)
    local value = field(row, name)
    if type(value) == "number" and value == value and math.abs(value) < math.huge then
        return value
    end
    return unavailable
end

local function preset_key(row)
    local ok, key = pcall(function() return row.PresetKey:ToString() end)
    -- Preserve the observed native FName "None" for an unset preset.
    if ok and type(key) == "string" and key ~= "" then return key end
    return unavailable
end

local function bridge(row)
    local is_culvert = field(row, "IsCulvert")
    local kind = unavailable
    if type(is_culvert) == "boolean" then
        kind = is_culvert and "culvert" or "bridge"
    end
    return {
        type = kind, start_m = number(row, "Start_K"), end_m = number(row, "End_K"),
        center_m = number(row, "Center_K"), preset_key = preset_key(row),
    }
end

local function subgrade(row)
    return {type = "subgrade", start_m = number(row, "X"), end_m = number(row, "Y")}
end

local function tunnel(row)
    return {
        type = "tunnel", start_m = number(row, "Start_K"), end_m = number(row, "End_K"),
        tunnel_type = number(row, "TunnelType"), door_type = number(row, "DoorType"),
    }
end

local function read_array(result, parser, name, side, read_row)
    local rows = {}
    local ok = pcall(function()
        parser[name]:ForEach(function(_, ref)
            local native_row = assert(ref:get())
            local row = read_row(native_row)
            row.side = side
            row.native_array = name
            -- WP1 correlates origins with actions. PresetKey and these parser
            -- fields alone cannot identify how any particular row was created.
            row.origin = unavailable
            rows[#rows + 1] = row
        end)
    end)
    if not ok then
        result.unavailable[#result.unavailable + 1] = name
        return
    end
    for _, row in ipairs(rows) do
        result.segments[#result.segments + 1] = row
    end
end

-- The caller supplies a valid ADualRoadGeom on the game thread. WP1 live
-- samples establish that these parser stations are already in metres.
-- An empty native array contributes no rows. Failed parser/array reads are
-- listed in unavailable. Unreadable fields on a readable row use "unavailable".
function M.read(actor)
    local result = {source = "native", station_unit = "m", segments = {}, unavailable = {}}
    local parser = field(actor, "m_RoadCtrParser")
    if not parser then
        result.unavailable[1] = "m_RoadCtrParser"
        return result
    end

    -- Native sides are geometric sides, even on a single carriageway.
    -- WP1 did not establish a station or side mapping for DataRows_Culvert.
    read_array(result, parser, "DataRows_Bridge_L", "left", bridge)
    read_array(result, parser, "DataRows_Bridge_R", "right", bridge)
    read_array(result, parser, "DataRows_Subgrade_L", "left", subgrade)
    read_array(result, parser, "DataRows_Subgrade_R", "right", subgrade)
    read_array(result, parser, "DataRows_Tunnel", "whole_road", tunnel)
    return result
end

return M
