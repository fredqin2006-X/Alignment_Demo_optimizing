#pragma once

#include <optional>
#include <map>
#include <string>
#include <vector>

namespace roadkit {

enum class RoadClass { Expressway, Class1, Class2, Class3, Class4, UrbanExpressway, UrbanArterial };
enum class LaneType { Driving, Auxiliary, Ramp, HardShoulder, SoftShoulder, Median, Curb };
enum class Side { Left, Right };
enum class TaperShape { Linear, SCurve };
enum class ExitForm { Direct, Parallel };
enum class DropSite { InsideSingleLaneEntrance, OutsideInterchange };

struct Vec3 { double x{}, y{}, z{}; };
struct LaneSpec { std::string id; LaneType type{}; double width_m{}; };
struct CrossSection { std::vector<LaneSpec> left, right; };
struct LaneSection { double s_start_m{}, s_end_m{}; CrossSection xs; };

struct WidthPoly {
    double s0_m{}, a{}, b{}, c{}, d{};
    std::string lane_id;
    double at(double station_m) const;
    double slope(double station_m) const;
};
struct LaneLink {
    std::string from_lane, to_lane;
    double station_m{};
    bool to_ramp{};
};
struct LaneDropSpec {
    double s_start_m{};
    std::string dropped_lane_id;
    TaperShape shape = TaperShape::Linear;
    std::optional<double> taper_length_m;
};
struct DivergeSpec {
    double s_nose_m{};
    int n_before{}, n_main_after{}, n_ramp{};
    Side side = Side::Right;
    ExitForm exit_form = ExitForm::Direct;
    double ramp_design_speed_kmh{};
    std::vector<Vec3> ramp_control_points;
    std::string ramp_category;
    std::optional<double> nose_main_offset_m, nose_ramp_widening_m, nose_radius_m;
    std::optional<double> nose_transition_m;
};
struct CrossSectionSpec {
    double s_start_m{};
    std::optional<double> s_end_m;
    CrossSection cross_section;
    TaperShape shape = TaperShape::Linear;
    std::optional<double> taper_length_m;
};
struct Violation {
    std::string rule_id, clause, message;
    std::optional<double> limit, actual;
    bool verified{};
};
struct RoadPlan {
    std::vector<LaneSection> sections, ramp_sections;
    std::vector<WidthPoly> width_polys;
    std::vector<LaneLink> links;
    std::vector<Violation> violations;
    std::vector<std::string> warnings;
    std::vector<Vec3> ramp_control_points;
};
struct RoadContext {
    RoadClass road_class{};
    int design_speed_kmh{};
    double length_m{};
    std::vector<LaneSection> sections;
    std::vector<Vec3> reference_line;
    std::optional<DropSite> drop_site;
    std::optional<double> drop_reference_station_m, stopping_sight_m, exit_sight_m;
    std::optional<double> grade_pct, radius_m, superelevation_pct;
    bool complex_exit{};
    bool drop_markings_verified{};
    bool full_carriageway{};
    std::map<std::string, double, std::less<>> game_limits;
};
struct PlanOptions { bool auto_mark_auxiliary = false; };

bool is_travel_lane(LaneType type);
double polyline_length(const std::vector<Vec3>& points);

} // namespace roadkit
