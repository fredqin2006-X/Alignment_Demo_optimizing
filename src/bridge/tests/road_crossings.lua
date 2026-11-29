local crossings = dofile(assert(arg[1]) .. "/road_crossings.lua")
local function p(x, y, s, t) return {x = x, y = y, s = s, t = t} end
local function road(id, height, kind, points)
    return {id = id, points = points,
        profile = height and {points = {{s_cm = 0}, {s_cm = points[#points].s * 100}},
            curves = {{s_cm = 0, a_cm = height * 100, b = 0, c_per_cm = 0, d_per_cm2 = 0}}},
        structures = kind and {unavailable = {}, segments = {
            {start_m = 0, end_m = points[#points].s, type = kind, side = "left"},
        }}}
end

local reference = crossings.reference_line({p(0, -1, 0, -1), p(10, -1, 10, -1)},
    {p(0, 3, 0, 3), p(4, 3, 4, 3), p(10, 3, 10, 3)})
assert(#reference == 3 and reference[2].x == 4 and reference[2].y == 0)
assert(not crossings.reference_line({p(0, 1, 0, 1), p(10, 1, 10, 1)},
    {p(0, 3, 0, 3), p(10, 3, 10, 3)}))
local center = {p(0, 0, 0, 0), p(10, 0, 10, 0)}
assert(#crossings.reference_line(center, {}) == 2)

local a = road("0", 27, "bridge", {p(-10, 0, 0), p(0, 0, 10), p(10, 0, 20)})
local b = road("1", 13, "subgrade", {p(0, -10, 0), p(0, 0, 10), p(0, 10, 20)})
local c = road("2", nil, nil, {p(5, -10, 0), p(5, 10, 20)})
local miss = {{road_id = "3", reason = "native_reference_line_unavailable"}}
local result = crossings.find({c, a, b}, nil, miss)
assert(#result.crossings == 2 and result.unavailable_roads == miss)
local row = result.crossings[1]
assert(row.point.x == 0 and row.point.y == 0 and row.roads[1].road_id == "0" and row.roads[2].road_id == "1")
assert(row.elevation_difference_m == -14 and row.roads[1].station_m == 10 and row.roads[2].station_m == 10)
assert(row.roads[1].structures[1].type == "bridge" and row.roads[1].structures[1].source == "native")
assert(row.roads[2].reference_z_m == 13 and row.roads[2].elevation_source == "bridge_geometry")
row = result.crossings[2]
assert(row.elevation_difference_m == "unavailable" and row.roads[2].structures == "unavailable")
assert(row.roads[2].elevation_source == "unavailable" and result.footprint_overlap.area_m2 == "unavailable")

local box = {min_x = 4, min_y = -1, max_x = 6, max_y = 1}
assert(#crossings.find({a, b, c}, box, {}).crossings == 1)
assert(#crossings.find({b, c}, nil, {}).crossings == 0)
local endpoint = road("4", nil, nil, {p(10, 0, 0), p(10, 10, 10)})
assert(#crossings.find({a, endpoint}, nil, {}).crossings == 0)
local extension = road("5", nil, nil, {p(5, 0, 0), p(15, 0, 10)})
assert(#crossings.find({a, extension}, nil, {}).crossings == 0)
print("road crossing facts fixture passed")
