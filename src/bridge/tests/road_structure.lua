-- Run directly with bridge_test_lua <this file> <bridge Lua directory>.
local structure = dofile(arg[1] .. "/road_structure.lua")
local json = dofile(arg[1] .. "/json.lua")

local function array(rows)
    return {ForEach = function(_, visit)
        for i, row in ipairs(rows) do
            visit(i - 1, {get = function() return row end})
        end
    end}
end

local function preset(key)
    return {ToString = function() return key end}
end

local function actor(left_bridges, right_bridges, left_subgrade, right_subgrade, tunnels)
    return {m_RightRoadID = 0, m_LeftRoadID = -1, GetAddress = function(self) return self end,
        GetFullName = function() return "fixture" end, m_RoadCtrParser = {
        DataRows_Bridge_L = array(left_bridges),
        DataRows_Bridge_R = array(right_bridges),
        DataRows_Subgrade_L = array(left_subgrade),
        DataRows_Subgrade_R = array(right_subgrade),
        DataRows_Tunnel = array(tunnels),
    }}
end

local function segment(row, kind, side, start_m, end_m, native_array)
    assert(row.type == kind and row.side == side and row.native_array == native_array)
    assert(row.start_m == start_m and row.end_m == end_m)
    assert(row.origin == "unavailable")
end

-- WP1 live observations.jsonl lines 49 and 198/209. The report attributes
-- these particular rows to automatic and manual actions using separate evidence.
local auto_actor = actor({}, {{
    Start_K = 0, End_K = 431.27914452223, Center_K = 215.63957226111,
    IsCulvert = false, PresetKey = preset("None"),
}}, {}, {}, {})
local automatic = structure.read(auto_actor)
assert(automatic.station_unit == "m" and automatic.source == "native")
assert(#automatic.unavailable == 0 and #automatic.segments == 1)
segment(automatic.segments[1], "bridge", "right", 0, 431.27914452223, "DataRows_Bridge_R")
assert(automatic.segments[1].preset_key == "None" and automatic.segments[1].center_m == 215.63957226111)
structure.remember_automatic(auto_actor)
assert(structure.read(auto_actor).segments[1].origin == "native_auto")
local _, _, recorded_origins = structure.topology(auto_actor)
assert(recorded_origins[structure.segment_key(automatic.segments[1])] == "native_auto")
local another_actor = actor({}, {}, {}, {}, {})
another_actor.m_RoadCtrParser = auto_actor.m_RoadCtrParser
assert(structure.read(another_actor).segments[1].origin == "unavailable")
structure.clear_provenance()
assert(structure.read(auto_actor).segments[1].origin == "unavailable")

local bridge = {
    Start_K = 95.056561206617, End_K = 308.78356120662, Center_K = 201.92006120662,
    IsCulvert = false, PresetKey = preset("BRG_RAMP_STD"),
}
local subgrade = {{X = 0, Y = bridge.Start_K}, {X = bridge.End_K, Y = 386.81891746041}}
local manual = structure.read(actor({bridge}, {bridge}, subgrade, subgrade, {}))
assert(#manual.unavailable == 0 and #manual.segments == 6)
segment(manual.segments[1], "bridge", "left", bridge.Start_K, bridge.End_K, "DataRows_Bridge_L")
segment(manual.segments[2], "bridge", "right", bridge.Start_K, bridge.End_K, "DataRows_Bridge_R")
assert(manual.segments[1].preset_key == "BRG_RAMP_STD" and manual.segments[1].center_m == bridge.Center_K)
segment(manual.segments[3], "subgrade", "left", 0, bridge.Start_K, "DataRows_Subgrade_L")
segment(manual.segments[4], "subgrade", "left", bridge.End_K, 386.81891746041, "DataRows_Subgrade_L")
segment(manual.segments[5], "subgrade", "right", 0, bridge.Start_K, "DataRows_Subgrade_R")
segment(manual.segments[6], "subgrade", "right", bridge.End_K, 386.81891746041, "DataRows_Subgrade_R")

-- WP1 live observations.jsonl lines 223 and 232. Zero is a native type value.
local tunnel = {Start_K = 78.809806682449, End_K = 159.80980668245, TunnelType = 0, DoorType = 0}
local tunnel_subgrade = {{X = 0, Y = tunnel.Start_K}, {X = tunnel.End_K, Y = 362.81119461899}}
local tunneled = structure.read(actor({}, {}, tunnel_subgrade, tunnel_subgrade, {tunnel}))
assert(#tunneled.unavailable == 0 and #tunneled.segments == 5)
segment(tunneled.segments[5], "tunnel", "whole_road", tunnel.Start_K, tunnel.End_K, "DataRows_Tunnel")
assert(tunneled.segments[5].tunnel_type == 0 and tunneled.segments[5].door_type == 0)

-- Synthetic FBridgeData culvert based on WP1 reflection. The live probe
-- observed only IsCulvert=false and did not read DataRows_Culvert.
local culvert = {Start_K = 12.5, End_K = 13.75, Center_K = 13.125, IsCulvert = true, PresetKey = preset("None")}
local missing_fields = setmetatable({End_K = math.huge}, {
    __index = function() error("fixture field unavailable") end,
})
local mixed = structure.read(actor({culvert, missing_fields}, {}, {}, {},
    {{Start_K = 20, End_K = 25, TunnelType = 0}}))
assert(#mixed.unavailable == 0 and #mixed.segments == 3)
segment(mixed.segments[1], "culvert", "left", 12.5, 13.75, "DataRows_Bridge_L")
assert(mixed.segments[1].preset_key == "None" and mixed.segments[1].center_m == 13.125)
segment(mixed.segments[2], "unavailable", "left", "unavailable", "unavailable", "DataRows_Bridge_L")
assert(mixed.segments[2].preset_key == "unavailable" and mixed.segments[2].center_m == "unavailable")
segment(mixed.segments[3], "tunnel", "whole_road", 20, 25, "DataRows_Tunnel")
assert(mixed.segments[3].tunnel_type == 0 and mixed.segments[3].door_type == "unavailable")
assert(json.encode(mixed):find('"end_m":"unavailable"', 1, true))

local empty = structure.read(actor({}, {}, {}, {}, {}))
assert(json.encode(empty.segments) == "[]" and json.encode(empty.unavailable) == "[]")
local missing_parser = structure.read({})
assert(#missing_parser.segments == 0 and #missing_parser.unavailable == 1)
assert(missing_parser.unavailable[1] == "m_RoadCtrParser")

local incomplete = actor({}, {bridge}, {}, {}, {})
incomplete.m_RoadCtrParser.DataRows_Bridge_L = nil
incomplete.m_RoadCtrParser.DataRows_Subgrade_L = {ForEach = function(_, visit)
    visit(0, {get = function() return {X = 0, Y = 12.5} end})
    visit(1, {get = function() error("fixture array interrupted") end})
end}
local partial = structure.read(incomplete)
assert(#partial.segments == 1 and #partial.unavailable == 2)
assert(partial.unavailable[1] == "DataRows_Bridge_L" and partial.unavailable[2] == "DataRows_Subgrade_L")
segment(partial.segments[1], "bridge", "right", bridge.Start_K, bridge.End_K, "DataRows_Bridge_R")

print("road_structure fixture passed")
