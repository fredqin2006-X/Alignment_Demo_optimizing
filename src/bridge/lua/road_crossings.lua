local M = {}
local unavailable = "unavailable"
local epsilon = 1e-8

local function interpolate(side, index, s)
    while side[index + 1] and side[index + 1].s < s do index = index + 1 end
    local a, b = side[index], side[index + 1]
    if s == a.s then return a, index end
    if not b or s < a.s or s > b.s then return nil, index end
    local t = (s - a.s) / (b.s - a.s)
    return {x = a.x + t * (b.x - a.x), y = a.y + t * (b.y - a.y), t = a.t + t * (b.t - a.t)}, index
end

function M.reference_line(left, right)
    if #left < 2 then return nil end
    local centre = {}
    for _, p in ipairs(left) do
        if p.t ~= 0 then break end
        centre[#centre + 1] = p
    end
    if #centre == #left then return centre end
    if #right < 2 then return nil end
    local keys, stations = {}, {}
    for _, side in ipairs({left, right}) do
        for _, p in ipairs(side) do
            if not keys[p.s] then
                keys[p.s] = true
                stations[#stations + 1] = p.s
            end
        end
    end
    table.sort(stations)
    local li, ri, result = 1, 1, {}
    for _, s in ipairs(stations) do
        local a, b
        a, li = interpolate(left, li, s)
        b, ri = interpolate(right, ri, s)
        if a and b and a.t ~= b.t and a.t * b.t <= 0 then
            local t = a.t / (a.t - b.t)
            result[#result + 1] = {s = s, x = a.x + t * (b.x - a.x), y = a.y + t * (b.y - a.y)}
        elseif a and a.t == 0 then
            result[#result + 1] = a
        elseif b and b.t == 0 then
            result[#result + 1] = b
        else return nil end
    end
    return #result >= 2 and result or nil
end

local function in_box(x, y, box)
    return not box or (x >= box.min_x and x <= box.max_x and y >= box.min_y and y <= box.max_y)
end

local function segments(roads, box)
    local result = {}
    for _, road in ipairs(roads) do
        local points = road.points
        for i = 1, #points - 1 do
            local a, b = points[i], points[i + 1]
            local min_x, max_x = math.min(a.x, b.x), math.max(a.x, b.x)
            local min_y, max_y = math.min(a.y, b.y), math.max(a.y, b.y)
            if not box or (max_x >= box.min_x and min_x <= box.max_x and max_y >= box.min_y and min_y <= box.max_y) then
                result[#result + 1] = {road = road, a = a, b = b, min_x = min_x, max_x = max_x,
                    min_y = min_y, max_y = max_y}
            end
        end
    end
    table.sort(result, function(a, b) return a.min_x < b.min_x end)
    return result
end

local function cross(ax, ay, bx, by) return ax * by - ay * bx end

local function intersect(a, b)
    local ax, ay = a.b.x - a.a.x, a.b.y - a.a.y
    local bx, by = b.b.x - b.a.x, b.b.y - b.a.y
    local px, py = b.a.x - a.a.x, b.a.y - a.a.y
    local area = cross(ax, ay, bx, by)
    if area == 0 then return nil end
    local t, u = cross(px, py, bx, by) / area, cross(px, py, ax, ay) / area
    if t < -epsilon or t > 1 + epsilon or u < -epsilon or u > 1 + epsilon then return nil end
    return math.max(0, math.min(1, t)), math.max(0, math.min(1, u))
end

local function station(line, along)
    return line.a.s + along * (line.b.s - line.a.s)
end

local function interior(line, s)
    local points = line.road.points
    return s > points[1].s + epsilon and s < points[#points].s - epsilon
end

local function elevation(profile, s)
    if not profile then return unavailable end
    local cm = s * 100
    if cm < profile.points[1].s_cm - epsilon or cm > profile.points[#profile.points].s_cm + epsilon then return unavailable end
    for i = #profile.curves, 1, -1 do
        local c = profile.curves[i]
        if cm >= c.s_cm then
            local d = cm - c.s_cm
            return (c.a_cm + d * (c.b + d * (c.c_per_cm + d * c.d_per_cm2))) / 100
        end
    end
    return unavailable
end

local function structures_at(structure, s)
    if not structure or #structure.unavailable > 0 then return unavailable end
    local kinds, emitted = {}, {}
    for _, row in ipairs(structure.segments) do
        if type(row.start_m) ~= "number" or type(row.end_m) ~= "number" then return unavailable end
        if s >= row.start_m - epsilon and s <= row.end_m + epsilon then
            if row.type == unavailable then return unavailable end
            local key = row.side .. "/" .. row.type
            if not emitted[key] then
                kinds[#kinds + 1] = {side = row.side, type = row.type, source = "native"}
                emitted[key] = true
            end
        end
    end
    return #kinds > 0 and kinds or unavailable
end

local function reading(road, s)
    local z = elevation(road.profile, s)
    local structures = structures_at(road.structures, s)
    return {road_id = road.id, station_m = s, reference_z_m = z, structures = structures,
        station_source = "bridge_geometry", elevation_source = z ~= unavailable and "bridge_geometry" or unavailable,
        elevation_unavailable_reason = z == unavailable and "native_profile_at_station_unavailable" or nil,
        structures_unavailable_reason = structures == unavailable and "native_structure_at_station_unavailable" or nil}
end

function M.find(roads, box, unavailable_roads)
    local edges = segments(roads, box)
    local result, seen = {}, {}
    for i, a in ipairs(edges) do
        for j = i + 1, #edges do
            local b = edges[j]
            if b.min_x > a.max_x then break end
            if a.road ~= b.road and b.min_y <= a.max_y and a.min_y <= b.max_y then
                local t, u = intersect(a, b)
                if t then
                    local sa, sb = station(a, t), station(b, u)
                    local x, y = a.a.x + t * (a.b.x - a.a.x), a.a.y + t * (a.b.y - a.a.y)
                    if in_box(x, y, box) and interior(a, sa) and interior(b, sb) then
                        local first, second, s1, s2 = a.road, b.road, sa, sb
                        if first.id > second.id then first, second, s1, s2 = second, first, s2, s1 end
                        local key = table.concat({first.id, second.id, string.format("%.7f", s1), string.format("%.7f", s2)}, "/")
                        if not seen[key] then
                            local r1, r2 = reading(first, s1), reading(second, s2)
                            local dz = r1.reference_z_m ~= unavailable and r2.reference_z_m ~= unavailable and
                                r2.reference_z_m - r1.reference_z_m or unavailable
                            result[#result + 1] = {point = {x = x, y = y}, source = "bridge_geometry", roads = {r1, r2},
                                elevation_difference_m = dz,
                                elevation_difference_source = dz ~= unavailable and "bridge_geometry" or unavailable}
                            seen[key] = true
                        end
                    end
                end
            end
        end
    end
    table.sort(result, function(a, b)
        for i = 1, 2 do
            if a.roads[i].road_id ~= b.roads[i].road_id then return a.roads[i].road_id < b.roads[i].road_id end
            if a.roads[i].station_m ~= b.roads[i].station_m then return a.roads[i].station_m < b.roads[i].station_m end
        end
        return false
    end)
    return {crossings = result, unavailable_roads = unavailable_roads,
        footprint_overlap = {polygons = unavailable, area_m2 = unavailable,
            reason = "native_road_footprint_and_attribution_unavailable"}}
end

return M
