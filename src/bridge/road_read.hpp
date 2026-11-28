#pragma once
#include "json.hpp"
#include "roadkit/plan.hpp"

struct RoadSnapshot {
    std::string id, template_key, link_coverage = "lane_section_successors";
    roadkit::RoadContext context;
    std::vector<roadkit::WidthPoly> widths;
    std::vector<roadkit::LaneLink> links;
    std::vector<double> stations;
    nlohmann::json ramp_connections = nlohmann::json::array();
    nlohmann::json summary() const;
    nlohmann::json detail() const;
    roadkit::Vec3 location(double station) const;
};

RoadSnapshot read_road(const nlohmann::json& input);
nlohmann::json inspect_saved_lane_links(const nlohmann::json& roads, const nlohmann::json& requested);
nlohmann::json plan_payload(const roadkit::RoadPlan& plan);
roadkit::CrossSection read_cross_section(const nlohmann::json& input);
std::vector<roadkit::Vec3> read_points(const nlohmann::json& input);
