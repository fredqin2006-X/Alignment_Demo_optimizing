local M = {}
local unavailable = "unavailable"
local provenance = {}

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
local function read_native(actor)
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

function M.segment_key(segment)
    local values = {segment.native_array, segment.side, segment.type}
    if segment.type == unavailable then return nil, segment.native_array .. ".type" end
    for _, key in ipairs({"start_m", "end_m", "center_m", "preset_key", "tunnel_type", "door_type"}) do
        local value = segment[key]
        if value == unavailable then return nil, segment.native_array .. "." .. key end
        if type(value) == "number" then value = string.format("%.12g", value) end
        if value then values[#values + 1] = key .. "=" .. #value .. ":" .. value end
    end
    return table.concat(values, "|")
end

local function stamp(read)
    if #read.unavailable > 0 then return nil, table.concat(read.unavailable, ",") end
    local rows = {}
    for _, segment in ipairs(read.segments) do
        local key, reason = M.segment_key(segment)
        if not key then return nil, reason end
        rows[#rows + 1] = key
    end
    -- Rebuilding a road can reorder rows. Preserve every row while ignoring
    -- the iteration order of geometrically identical structure data.
    table.sort(rows)
    return table.concat(rows, "\n")
end

local function known_origins(actor, read)
    if not actor then return nil end
    local saved = provenance[actor.m_RightRoadID]
    if saved and saved.name == actor:GetFullName() and saved.address == actor:GetAddress() and saved.stamp == stamp(read) then
        return saved.origins
    end
end

function M.read(actor)
    local read = read_native(actor)
    local origins = known_origins(actor, read)
    if origins then
        for _, row in ipairs(read.segments) do row.origin = origins[M.segment_key(row)] or unavailable end
    end
    return read
end

function M.topology(actor)
    local read = read_native(actor)
    local structure_stamp, reason = stamp(read)
    return structure_stamp, reason, structure_stamp and known_origins(actor, read) or nil
end

function M.remember(actor, read, origins)
    local structure_stamp = stamp(read)
    local id = actor.m_RightRoadID
    if structure_stamp and next(origins) then
        provenance[id] = {name = actor:GetFullName(), address = actor:GetAddress(), stamp = structure_stamp, origins = origins}
    else provenance[id] = nil end
end

function M.remember_automatic(actor)
    local read, origins = read_native(actor), {}
    for _, row in ipairs(read.segments) do
        local key = M.segment_key(row)
        if key then origins[key] = "native_auto" end
    end
    M.remember(actor, read, origins)
end

function M.clear_provenance()
    provenance = {}
end

return M
