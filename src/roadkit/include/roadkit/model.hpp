#pragma once

#include <string>
#include <vector>

namespace roadkit {

enum class RoadClass { Expressway, Class1, Class2, Class3, Class4, UrbanExpressway, UrbanArterial };
enum class LaneType { Driving, Auxiliary, Ramp, HardShoulder, SoftShoulder, Median, Curb };
struct Vec3 { double x{}, y{}, z{}; };
struct LaneSpec { std::string id; LaneType type{}; double width_m{}; };
struct CrossSection { std::vector<LaneSpec> left, right; };
struct LaneSection { double s_start_m{}, s_end_m{}; CrossSection xs; };

struct WidthPoly {
    double s0_m{}, a{}, b{}, c{}, d{};
    std::string lane_id;
};
struct LaneLink {
    std::string from_lane, to_lane;
    double station_m{};
};
struct RoadContext {
    double length_m{};
    std::vector<LaneSection> sections;
    std::vector<Vec3> reference_line;
};

inline bool is_travel_lane(LaneType type) {
    return type == LaneType::Driving || type == LaneType::Auxiliary || type == LaneType::Ramp;
}

} // namespace roadkit
