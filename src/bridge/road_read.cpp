#include "road_read.hpp"
#include "tinyxml2.h"
#include "roadkit/coords.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <map>
#include <set>
#include <stdexcept>

namespace {
using json = nlohmann::json;
using namespace roadkit;
using tinyxml2::XMLElement;
constexpr double epsilon = 1e-5;

const XMLElement& child(const XMLElement& parent, const char* key) {
    const auto* element = parent.FirstChildElement(key);
    if (!element) throw std::runtime_error(std::string("缺少原生 OpenDRIVE 元素 ") + key);
    return *element;
}
double field(const XMLElement& element, const char* key) {
    double value = 0;
    if (element.QueryDoubleAttribute(key, &value) != tinyxml2::XML_SUCCESS || !std::isfinite(value))
        throw std::runtime_error(std::string("无效的原生 OpenDRIVE 数值 ") + key);
    return value;
}
int lane_id(const XMLElement& element) {
    int value = 0;
    if (element.QueryIntAttribute("id", &value) != tinyxml2::XML_SUCCESS || value == 0 ||
        value < -1000 || value > 1000) throw std::runtime_error("原生车道编号无效");
    return value;
}
std::string attribute(const XMLElement& element, const char* key) {
    const char* value = element.Attribute(key);
    if (!value) throw std::runtime_error(std::string("缺少原生 OpenDRIVE 属性 ") + key);
    return value;
}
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
LaneType xml_lane_kind(const std::string& value) {
    if (value == "driving") return LaneType::Driving;
    if (value == "entry" || value == "exit" || value == "connectingRamp" || value == "offRamp" || value == "onRamp")
        return LaneType::Ramp;
    if (value == "stop") return LaneType::HardShoulder;
    if (value == "shoulder") return LaneType::SoftShoulder;
    if (value == "median") return LaneType::Median;
    if (value == "border" || value == "curb" || value == "restricted") return LaneType::Curb;
    throw std::runtime_error("当前读取器未映射原生车道类型 " + value);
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

double elevation(const XMLElement* profile, double station) {
    const XMLElement* current = nullptr;
    for (auto* it = profile ? profile->FirstChildElement("elevation") : nullptr; it; it = it->NextSiblingElement("elevation")) {
        if (field(*it, "s") > station + epsilon) break;
        current = it;
    }
    if (!current) return 0;
    const double ds = station - field(*current, "s");
    return field(*current, "a") + ds * (field(*current, "b") +
        ds * (field(*current, "c") + ds * field(*current, "d")));
}

Vec3 geometry_at(const XMLElement& geometry, const XMLElement* profile, double ds) {
    const double x = field(geometry, "x"), y = field(geometry, "y"), heading = field(geometry, "hdg");
    const double z = elevation(profile, field(geometry, "s") + ds);
    double along = ds, lateral = 0;
    if (const auto* arc = geometry.FirstChildElement("arc")) {
        const double k = field(*arc, "curvature");
        if (std::abs(k) > 1e-12) {
            along = std::sin(k * ds) / k;
            lateral = (1 - std::cos(k * ds)) / k;
        }
    } else if (const auto* spiral = geometry.FirstChildElement("spiral")) {
        const double first = field(*spiral, "curvStart");
        const double rate = (field(*spiral, "curvEnd") - first) / field(geometry, "length");
        const int slices = static_cast<int>(std::clamp(std::ceil(ds / 2), 12.0, 2048.0));
        const double step = ds / slices;
        along = 0;
        for (int i = 0; i < slices; ++i) {
            const auto t = (i + 0.5) * step;
            const auto direction = first * t + rate * t * t / 2;
            along += std::cos(direction) * step;
            lateral += std::sin(direction) * step;
        }
    } else if (const auto* poly = geometry.FirstChildElement("paramPoly3")) {
        const auto parameter = attribute(*poly, "pRange") == "arcLength" ? ds : ds / field(geometry, "length");
        const auto value = [&](const char* a, const char* b, const char* c, const char* d) {
            return field(*poly, a) + parameter * (field(*poly, b) + parameter *
                (field(*poly, c) + parameter * field(*poly, d)));
        };
        along = value("aU", "bU", "cU", "dU");
        lateral = value("aV", "bV", "cV", "dV");
    } else if (!geometry.FirstChildElement("line")) {
        throw std::runtime_error("原生 OpenDRIVE 几何类型尚未映射");
    }
    return coords::opendrive_to_protocol({x + std::cos(heading) * along - std::sin(heading) * lateral,
        y + std::sin(heading) * along + std::cos(heading) * lateral, z});
}
void read_reference(RoadSnapshot& result, const XMLElement& road) {
    const auto& plan = child(road, "planView");
    const auto* profile = road.FirstChildElement("elevationProfile");
    for (auto* geometry = plan.FirstChildElement("geometry"); geometry; geometry = geometry->NextSiblingElement("geometry")) {
        const auto s = field(*geometry, "s"), length = field(*geometry, "length");
        if (length <= 0 || s < 0 || s + length > result.context.length_m + epsilon)
            throw std::runtime_error("原生参考线里程异常");
        const int count = geometry->FirstChildElement("line") ? 1 :
            static_cast<int>(std::clamp(std::ceil(length / 20), 1.0, 1024.0));
        for (int i = 0; i < count; ++i) {
            const double ds = length * i / count;
            result.stations.push_back(s + ds);
            result.context.reference_line.push_back(geometry_at(*geometry, profile, ds));
        }
        if (!geometry->NextSiblingElement("geometry")) {
            result.stations.push_back(s + length);
            result.context.reference_line.push_back(geometry_at(*geometry, profile, length));
        }
        if (result.stations.size() > 4096) throw std::runtime_error("原生参考线采样点过多");
    }
    if (result.stations.size() < 2 || std::abs(result.stations.back() - result.context.length_m) > epsilon)
        throw std::runtime_error("原生参考线不完整");
}

void read_side(const XMLElement& section, const char* name, std::vector<LaneSpec>& target,
               RoadSnapshot& result, double from, double to, bool final_section) {
    const auto* side = section.FirstChildElement(name);
    for (auto* item = side ? side->FirstChildElement("lane") : nullptr; item; item = item->NextSiblingElement("lane")) {
        const auto id = std::to_string(lane_id(*item));
        const auto type = xml_lane_kind(attribute(*item, "type"));
        std::optional<double> first_width;
        for (auto* w = item->FirstChildElement("width"); w; w = w->NextSiblingElement("width")) {
            const auto start = field(*w, "sOffset");
            const auto a = field(*w, "a");
            if (a < 0 || start < 0 || from + start >= to) throw std::runtime_error("原生车道宽度无效");
            const WidthPoly poly{from + start, a, field(*w, "b"), field(*w, "c"), field(*w, "d"), id};
            result.widths.push_back(poly);
            if (!first_width) first_width = a;
        }
        if (!first_width) throw std::runtime_error("原生车道没有可读取的宽度多项式");
        target.push_back({id, type, *first_width});
        if (!final_section) {
            const auto* link = item->FirstChildElement("link");
            const auto* next = link ? link->FirstChildElement("successor") : nullptr;
            if (next) result.links.push_back({id, std::to_string(lane_id(*next)), to, false});
        }
    }
    std::sort(target.begin(), target.end(), [](const auto& a, const auto& b){
        return std::abs(std::stoi(a.id)) < std::abs(std::stoi(b.id));
    });
}
const XMLElement& parse(tinyxml2::XMLDocument& doc, const std::string& text) {
    if (text.empty() || doc.Parse(text.data(), text.size()) != tinyxml2::XML_SUCCESS)
        throw std::runtime_error("无法解析原生 OpenDRIVE");
    const auto* root = doc.FirstChildElement("OpenDRIVE");
    if (!root) throw std::runtime_error("缺少 OpenDRIVE 根元素");
    const auto& road = child(*root, "road");
    if (road.NextSiblingElement("road")) throw std::runtime_error("原生单路快照包含多个 road");
    return road;
}

std::vector<LaneSection> read_side_sections(const XMLElement* road, bool left, RoadSnapshot& result) {
    if (!road) return {};
    std::vector<LaneSection> rows;
    const auto* section = child(*road, "lanes").FirstChildElement("laneSection");
    if (!section || std::abs(field(*section, "s")) > epsilon)
        throw std::runtime_error("原生车道段缺少起始断面");
    while (section) {
        const auto* next = section->NextSiblingElement("laneSection");
        const auto from = field(*section, "s");
        const auto to = next ? field(*next, "s") : result.context.length_m;
        if (from < 0 || to <= from || to > result.context.length_m + epsilon)
            throw std::runtime_error("原生车道段里程无效");
        LaneSection row{from, to, {}};
        read_side(*section, left ? "left" : "right", left ? row.xs.left : row.xs.right,
            result, from, to, !next);
        rows.push_back(std::move(row));
        section = next;
    }
    return rows;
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
    result.context.full_carriageway = !section.left.empty() && !section.right.empty();
    result.widths.clear();
    result.links.clear();
}

struct LaneBoundary {
    std::optional<int> predecessor, successor;
};

using SectionLanes = std::map<int, LaneBoundary>;

std::vector<SectionLanes> travel_lanes(const XMLElement& road, const char* side) {
    std::vector<SectionLanes> sections;
    for (auto* section = child(road, "lanes").FirstChildElement("laneSection"); section;
         section = section->NextSiblingElement("laneSection")) {
        SectionLanes row;
        const auto* carriageway = section->FirstChildElement(side);
        for (auto* lane = carriageway ? carriageway->FirstChildElement("lane") : nullptr;
             lane; lane = lane->NextSiblingElement("lane")) {
            const auto type = attribute(*lane, "type");
            if (type != "driving" && type != "entry" && type != "exit" && type != "connectingRamp" &&
                type != "offRamp" && type != "onRamp") continue;
            LaneBoundary boundary;
            if (const auto* links = lane->FirstChildElement("link")) {
                if (const auto* prev = links->FirstChildElement("predecessor")) boundary.predecessor = lane_id(*prev);
                if (const auto* next = links->FirstChildElement("successor")) boundary.successor = lane_id(*next);
            }
            if (!row.emplace(lane_id(*lane), boundary).second)
                throw std::runtime_error("原生车道段含重复的行车道编号");
        }
        sections.push_back(std::move(row));
    }
    if (sections.empty()) throw std::runtime_error("原生道路没有车道段");
    return sections;
}

void inspect_boundaries(const std::vector<SectionLanes>& sections, int& edges, int& gaps) {
    for (std::size_t i = 1; i < sections.size(); ++i) {
        const auto& before = sections[i - 1];
        const auto& after = sections[i];
        for (const auto& [id, lane] : before) {
            if (!lane.successor) {
                const auto same = after.find(id);
                if (same != after.end() && !same->second.predecessor) ++gaps;
                continue;
            }
            ++edges;
            const auto next = after.find(*lane.successor);
            if (next == after.end() || next->second.predecessor != id) ++gaps;
        }
        for (const auto& [id, lane] : after) {
            if (!lane.predecessor) continue;
            const auto prev = before.find(*lane.predecessor);
            if (prev == before.end() || prev->second.successor != id) ++gaps;
        }
    }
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
        tinyxml2::XMLDocument right_doc, left_doc;
        if (!right.empty()) inspect_boundaries(travel_lanes(parse(right_doc, right), "right"), edges, gaps);
        if (!left.empty()) inspect_boundaries(travel_lanes(parse(left_doc, left), "left"), edges, gaps);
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
    result.context.design_speed_kmh = source.at("design_speed_kmh");
    const auto klass = source.at("road_class").get<std::string>();
    if (klass == "Expressway") result.context.road_class = RoadClass::Expressway;
    else if (klass == "Class1") result.context.road_class = RoadClass::Class1;
    else throw std::runtime_error("道路等级不在当前读取范围");
    tinyxml2::XMLDocument right_doc, left_doc;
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
        return result;
    }
    const XMLElement* r = right.empty() ? nullptr : &parse(right_doc, right);
    const XMLElement* l = left.empty() ? nullptr : &parse(left_doc, left);
    if (!r && !l) throw std::runtime_error("原生道路未提供 OpenDRIVE 快照");
    const auto& reference = r ? *r : *l;
    result.context.length_m = field(reference, "length");
    if (r && l && std::abs(field(*l, "length") - result.context.length_m) > epsilon)
        throw std::runtime_error("两幅原生道路里程不同，需独立读取");
    read_reference(result, reference);
    const auto right_sections = read_side_sections(r ? r : l, false, result);
    const auto left_sections = read_side_sections(l ? l : r, true, result);
    if (native && right_sections.size() == 1 && left_sections.size() == 1 &&
        (!same_driving_widths(native->right, right_sections.front().xs.right) ||
            !same_driving_widths(native->left, left_sections.front().xs.left))) {
        use_native_template(result, *native);
        return result;
    }
    std::size_t ri = 0, li = 0;
    double from = 0;
    while (ri < right_sections.size() && li < left_sections.size()) {
        const auto& right_row = right_sections[ri];
        const auto& left_row = left_sections[li];
        const double to = std::min(right_row.s_end_m, left_row.s_end_m);
        result.context.sections.push_back({from, to, {left_row.xs.left, right_row.xs.right}});
        from = to;
        if (right_row.s_end_m <= to + epsilon) ++ri;
        if (left_row.s_end_m <= to + epsilon) ++li;
    }
    result.context.full_carriageway = !result.context.sections.front().xs.left.empty() &&
        !result.context.sections.front().xs.right.empty();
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
    return {{"road_id", id}, {"road_class", context.road_class == roadkit::RoadClass::Expressway ? "Expressway" : "Class1"},
        {"design_speed_kmh", context.design_speed_kmh}, {"length_m", context.length_m},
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
nlohmann::json plan_payload(const roadkit::RoadPlan& plan) {
    json violations = json::array();
    for (const auto& issue : plan.violations) {
        violations.push_back({{"rule_id", issue.rule_id}, {"clause", issue.clause}, {"message", issue.message},
            {"limit", issue.limit ? json(*issue.limit) : json(nullptr)},
            {"actual", issue.actual ? json(*issue.actual) : json(nullptr)}, {"verified", issue.verified}});
    }
    return {{"violations", violations}, {"sections", sections_json(plan.sections)}, {"ramp_sections", sections_json(plan.ramp_sections)},
        {"links", links_json(plan.links)}, {"width_polys", widths_json(plan.width_polys)}, {"warnings", plan.warnings}};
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
