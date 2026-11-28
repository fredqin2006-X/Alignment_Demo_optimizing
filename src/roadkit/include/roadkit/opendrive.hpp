#pragma once
#include "roadkit/model.hpp"

namespace roadkit {

struct OpenDriveRoad {
    RoadContext context;
    std::vector<double> stations;
    std::vector<WidthPoly> widths;
    std::vector<LaneLink> links;
};

OpenDriveRoad read_opendrive(const std::string& right_xml, const std::string& left_xml);

struct LaneLinkCounts { int checked{}, gaps{}; };
LaneLinkCounts inspect_lane_links(const std::string& xml, bool left);

} // namespace roadkit
