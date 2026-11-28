#pragma once
#include "json.hpp"
#include "roadkit/opendrive.hpp"

struct RoadSnapshot : roadkit::OpenDriveRoad {
    std::string road_class;
    double design_speed_kmh{};
    std::string id, template_key, link_coverage = "lane_section_successors";
    nlohmann::json ramp_connections = nlohmann::json::array();
    std::string ramp_core_error;
    nlohmann::json summary() const;
    nlohmann::json detail() const;
    roadkit::Vec3 location(double station) const;
};

RoadSnapshot read_road(const nlohmann::json& input);
nlohmann::json inspect_saved_lane_links(const nlohmann::json& roads, const nlohmann::json& requested);
roadkit::CrossSection read_cross_section(const nlohmann::json& input);
std::vector<roadkit::Vec3> read_points(const nlohmann::json& input);
