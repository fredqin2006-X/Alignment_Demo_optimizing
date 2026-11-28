#include "road_read.hpp"
#include <optional>

#include <algorithm>
#include <cmath>
#include <limits>
#include <set>
#include <stdexcept>

namespace {
using json = nlohmann::json;
using namespace roadkit;
constexpr double epsilon = 1e-5;

const char* lane_name(LaneType type) {
    switch (type) {
    case LaneType::Driving: return "Driving";
    case LaneType::Auxiliary: return "Auxiliary";
    case LaneType::Ramp: return "Ramp";
    case LaneType::HardShoulder: return "HardShoulder";
    case LaneType::SoftShoulder: return "SoftShoulder";
    case LaneType::Median: return "Median";
    case LaneType::Curb: return "Curb";
    }
    throw std::invalid_argument("未知车道类型");
}
LaneType lane_kind(const std::string& name) {
    for (const auto type : {LaneType::Driving, LaneType::Auxiliary, LaneType::Ramp, LaneType::HardShoulder,
            LaneType::SoftShoulder, LaneType::Median, LaneType::Curb}) {
        if (name == lane_name(type)) return type;
    }
    throw std::invalid_argument("未知车道类型");
}
json point_json(Vec3 point) { return {{"x", point.x}, {"y", point.y}, {"z", point.z}}; }
json sections_json(const std::vector<LaneSection>& source) {
    const auto side = [](const auto& lanes) {
        json result = json::array();
        for (const auto& lane : lanes) result.push_back({{"id", lane.id}, {"type", lane_name(lane.type)}, {"width_m", lane.width_m}});
        return result;
    };
    json sections = json::array();
    for (const auto& section : source) sections.push_back({
        {"s_start_m", section.s_start_m}, {"s_end_m", section.s_end_m},
        {"xs", {{"left", side(section.xs.left)}, {"right", side(section.xs.right)}}},
    });
    return sections;
}
json widths_json(const std::vector<WidthPoly>& source) {
    json widths = json::array();
    for (const auto& w : source) widths.push_back({{"lane_id", w.lane_id}, {"s0_m", w.s0_m},
        {"a", w.a}, {"b", w.b}, {"c", w.c}, {"d", w.d}});
    return widths;
}
json links_json(const std::vector<LaneLink>& source) {
    json links = json::array();
    for (const auto& link : source) links.push_back({{"from_lane", link.from_lane}, {"to_lane", link.to_lane}});
    return links;
}

std::vector<double> driving_widths(const std::vector<LaneSpec>& lanes) {
    std::vector<double> result;
    for (const auto& lane : lanes) {
        if (lane.type == LaneType::Driving) result.push_back(lane.width_m);
    }
    return result;
}

bool same_driving_widths(const std::vector<LaneSpec>& a, const std::vector<LaneSpec>& b) {
    const auto first = driving_widths(a), second = driving_widths(b);
    return std::equal(first.begin(), first.end(), second.begin(), second.end(),
        [](double w1, double w2) { return std::abs(w1 - w2) < epsilon; });
}

void use_native_template(RoadSnapshot& result, const CrossSection& section) {
    result.link_coverage = "editor_geometry";
    result.context.sections = {{0, result.context.length_m, section}};
    result.widths.clear();
    result.links.clear();
}

} // namespace

nlohmann::json inspect_saved_lane_links(const nlohmann::json& roads, const nlohmann::json& requested) {
    json results = json::array(), missing = json::array();
    std::set<std::string> seen;
    int total_edges = 0, total_gaps = 0;
    for (const auto& road : roads) {
        const auto id = road.at("road_id").get<std::string>();
        seen.insert(id);
        const auto right = road.at("right_xodr").get<std::string>();
        const auto left = road.at("left_xodr").get<std::string>();
        if ((right.empty() && left.empty()) ||
            (road.at("road_class") != "Ramp" && read_road(road).link_coverage == "editor_geometry")) {
            missing.push_back(id);
            continue;
        }
        int edges = 0, gaps = 0;
        if (!right.empty()) {
            const auto counts = inspect_lane_links(right, false);
            edges += counts.checked;
            gaps += counts.gaps;
        }
        if (!left.empty()) {
            const auto counts = inspect_lane_links(left, true);
            edges += counts.checked;
            gaps += counts.gaps;
        }
        results.push_back({{"road_id", id}, {"checked_successors", edges}, {"local_link_gaps", gaps}});
        total_edges += edges;
        total_gaps += gaps;
    }
    for (const auto& id : requested) if (!seen.count(id.get<std::string>())) missing.push_back(id);
    return {{"broken_lanes", nullptr}, {"lane_link_gaps", nullptr}, {"stuck_vehicles", nullptr},
        {"coverage", "native_lane_sections"}, {"checked_successors", total_edges},
        {"local_link_gaps", results.empty() ? json(nullptr) : json(total_gaps)},
        {"roads", std::move(results)}, {"unavailable_road_ids", std::move(missing)}};
}

RoadSnapshot read_road(const nlohmann::json& source) {
    using namespace roadkit;
    RoadSnapshot result;
    result.id = source.at("road_id");
    result.template_key = source.at("template_key");
    if (source.contains("ramp_connections") && source.at("ramp_connections").is_array())
        result.ramp_connections = source.at("ramp_connections");
    result.ramp_core_error = source.value("ramp_core_error", "");
    for (auto& link : result.ramp_connections)
        if (!link.contains("native_station_m")) link["native_station_m"] = nullptr;
    const auto right = source.at("right_xodr").get<std::string>();
    const auto left = source.at("left_xodr").get<std::string>();
    const auto native = source.contains("native_cross_section") ?
        std::optional{read_cross_section(source.at("native_cross_section"))} : std::nullopt;
    if (right.empty() && left.empty() && source.contains("editor_snapshot") && native) {
        const auto& editor = source.at("editor_snapshot");
        result.link_coverage = "editor_geometry";
        result.context.reference_line = read_points(editor.at("points"));
        result.stations = editor.at("stations").get<std::vector<double>>();
        if (result.stations.size() != result.context.reference_line.size() || result.stations.front() != 0 ||
            std::adjacent_find(result.stations.begin(), result.stations.end(), std::greater_equal<double>{}) != result.stations.end() ||
            !std::isfinite(result.stations.back())) throw std::runtime_error("原生编辑器参考线里程无效");
        result.context.length_m = result.stations.back();
        use_native_template(result, *native);
    } else {
        static_cast<OpenDriveRoad&>(result) = read_opendrive(right, left);
        if (native && result.context.sections.size() == 1) {
            const auto& xs = result.context.sections.front().xs;
            if (!same_driving_widths(native->right, xs.right) || !same_driving_widths(native->left, xs.left))
                use_native_template(result, *native);
        }
    }
    result.design_speed_kmh = source.at("design_speed_kmh");
    result.road_class = source.at("road_class").get<std::string>();
    return result;
}

nlohmann::json RoadSnapshot::summary() const {
    int minimum = std::numeric_limits<int>::max(), maximum = 0;
    for (const auto& section : context.sections) {
        const auto travel = [](const auto& lane) { return roadkit::is_travel_lane(lane.type); };
        const int count = static_cast<int>(std::count_if(section.xs.left.begin(), section.xs.left.end(), travel)
            + std::count_if(section.xs.right.begin(), section.xs.right.end(), travel));
        minimum = std::min(minimum, count);
        maximum = std::max(maximum, count);
    }
    return {{"road_id", id}, {"road_class", road_class},
        {"design_speed_kmh", design_speed_kmh}, {"length_m", context.length_m},
        {"min_lane_count", minimum}, {"max_lane_count", maximum}};
}
nlohmann::json RoadSnapshot::detail() const {
    auto result = summary();
    json points = json::array();
    for (auto p : context.reference_line) points.push_back(point_json(p));
    result["control_points"] = std::move(points);
    result["sections"] = sections_json(context.sections);
    result["width_polys"] = widths_json(widths);
    result["links"] = links_json(links);
    result["link_coverage"] = link_coverage;
    result["template_key"] = template_key;
    result["ramp_connections"] = ramp_connections;
    if (!ramp_core_error.empty()) result["ramp_core_error"] = ramp_core_error;
    return result;
}
roadkit::Vec3 RoadSnapshot::location(double station) const {
    if (!std::isfinite(station) || station < 0 || station > context.length_m)
        throw std::invalid_argument("聚焦里程超出道路");
    const auto right = std::lower_bound(stations.begin(), stations.end(), station);
    if (right == stations.begin()) return context.reference_line.front();
    if (right == stations.end()) return context.reference_line.back();
    const auto i = static_cast<std::size_t>(std::distance(stations.begin(), right));
    const double ratio = (station - stations[i - 1]) / (stations[i] - stations[i - 1]);
    const auto a = context.reference_line[i - 1], b = context.reference_line[i];
    return {a.x + ratio * (b.x - a.x), a.y + ratio * (b.y - a.y), a.z + ratio * (b.z - a.z)};
}
roadkit::CrossSection read_cross_section(const nlohmann::json& input) {
    const auto side = [](const auto& list) {
        if (!list.is_array() || list.size() > 32) throw std::invalid_argument("车道列表无效");
        std::vector<roadkit::LaneSpec> out;
        for (const auto& lane : list) out.push_back({lane.at("id"), lane_kind(lane.at("type")), lane.at("width_m")});
        return out;
    };
    return {side(input.at("left")), side(input.at("right"))};
}
std::vector<roadkit::Vec3> read_points(const nlohmann::json& input) {
    if (!input.is_array() || input.size() < 2 || input.size() > 4096)
        throw std::invalid_argument("控制点数量无效");
    std::vector<roadkit::Vec3> result;
    for (const auto& point : input) result.push_back({point.at("x"), point.at("y"), point.at("z")});
    return result;
}
