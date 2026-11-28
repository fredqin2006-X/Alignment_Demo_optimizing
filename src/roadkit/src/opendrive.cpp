#include "roadkit/opendrive.hpp"
#include "roadkit/coords.hpp"
#include "tinyxml2.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <optional>
#include <stdexcept>

namespace roadkit {
namespace {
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
void read_reference(OpenDriveRoad& result, const XMLElement& road) {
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
               OpenDriveRoad& result, double from, double to, bool final_section) {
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
            if (next) result.links.push_back({id, std::to_string(lane_id(*next)), to});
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

std::vector<LaneSection> read_side_sections(const XMLElement* road, bool left, OpenDriveRoad& result) {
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

LaneLinkCounts inspect_lane_links(const std::string& xml, bool left) {
    tinyxml2::XMLDocument doc;
    LaneLinkCounts counts;
    inspect_boundaries(travel_lanes(parse(doc, xml), left ? "left" : "right"), counts.checked, counts.gaps);
    return counts;
}

OpenDriveRoad read_opendrive(const std::string& right, const std::string& left) {
    OpenDriveRoad result;
    tinyxml2::XMLDocument right_doc, left_doc;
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
    return result;
}
} // namespace roadkit
