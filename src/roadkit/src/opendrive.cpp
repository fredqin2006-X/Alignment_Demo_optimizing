#include "roadkit/opendrive.hpp"

#include <algorithm>
#include <iomanip>
#include <limits>
#include <locale>
#include <sstream>

namespace roadkit {
namespace {

const char* lane_type(LaneType type) {
    switch (type) {
    case LaneType::Driving: return "driving";
    case LaneType::Auxiliary: return "driving";
    case LaneType::Ramp: return "exit";
    case LaneType::HardShoulder: return "shoulder";
    case LaneType::SoftShoulder: return "border";
    case LaneType::Median: return "median";
    case LaneType::Curb: return "curb";
    }
    return "none";
}
int lane_index(const std::vector<LaneSpec>& lanes, const std::string& id, int sign) {
    const auto it = std::find_if(lanes.begin(), lanes.end(), [&](const auto& lane){ return lane.id == id; });
    return it == lanes.end() ? 0 : sign * static_cast<int>(std::distance(lanes.begin(), it) + 1);
}
int adjacent(const RoadPlan& plan, const std::vector<LaneSpec>& lanes, const LaneSpec& lane,
             int sign, double station, bool successor) {
    for (const auto& link : plan.links) {
        if (!link.to_ramp && link.station_m == station &&
            (successor ? link.from_lane : link.to_lane) == lane.id) {
            return lane_index(lanes, successor ? link.to_lane : link.from_lane, sign);
        }
    }
    return lane_index(lanes, lane.id, sign);
}
void write_side(std::ostringstream& xml, const RoadPlan& plan, std::size_t i, int sign) {
    const auto lanes_at = [&](std::size_t index) -> const std::vector<LaneSpec>& {
        const auto& section = plan.sections[index];
        return sign > 0 ? section.xs.left : section.xs.right;
    };
    const auto& section = plan.sections[i];
    const auto& lanes = lanes_at(i);
    if (lanes.empty()) return;
    const char* side = sign > 0 ? "left" : "right";
    xml << '<' << side << '>';
    for (std::size_t position = 0; position < lanes.size(); ++position) {
        const auto& lane = lanes[position];
        const int prev = i > 0 ? adjacent(plan, lanes_at(i - 1), lane, sign, section.s_start_m, false) : 0;
        const int next = i + 1 < plan.sections.size() ?
            adjacent(plan, lanes_at(i + 1), lane, sign, section.s_end_m, true) : 0;
        xml << "<lane id=\"" << sign * static_cast<int>(position + 1) << "\" type=\""
            << lane_type(lane.type) << "\" level=\"false\">";
        if (prev || next) {
            xml << "<link>";
            if (prev) xml << "<predecessor id=\"" << prev << "\"/>";
            if (next) xml << "<successor id=\"" << next << "\"/>";
            xml << "</link>";
        }
        const auto poly = std::find_if(plan.width_polys.begin(), plan.width_polys.end(), [&](const auto& value){
            return value.lane_id == lane.id && value.s0_m == section.s_start_m;
        });
        if (poly == plan.width_polys.end()) xml << "<width sOffset=\"0\" a=\"" << lane.width_m
            << "\" b=\"0\" c=\"0\" d=\"0\"/>";
        else xml << "<width sOffset=\"0\" a=\"" << poly->a << "\" b=\"" << poly->b
            << "\" c=\"" << poly->c << "\" d=\"" << poly->d << "\"/>";
        xml << "</lane>";
    }
    xml << "</" << side << '>';
}
} // namespace

std::string to_opendrive_lanes(const RoadPlan& plan) {
    std::ostringstream xml;
    xml.imbue(std::locale::classic());
    xml << std::setprecision(std::numeric_limits<double>::max_digits10) << "<lanes>";
    for (std::size_t i = 0; i < plan.sections.size(); ++i) {
        const auto& section = plan.sections[i];
        xml << "<laneSection s=\"" << section.s_start_m << "\">";
        write_side(xml, plan, i, 1);
        xml << "<center><lane id=\"0\" type=\"none\" level=\"false\"/></center>";
        write_side(xml, plan, i, -1);
        xml << "</laneSection>";
    }
    xml << "</lanes>";
    return xml.str();
}
} // namespace roadkit
