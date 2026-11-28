#pragma once
#include "roadkit/standards.hpp"

namespace roadkit {
WidthPoly width_transition(std::string lane_id, double start_m, double length_m,
                           double initial_m, double final_m, TaperShape shape);
RoadPlan plan_lane_drop(const RoadContext& road, const LaneDropSpec& spec, const Standards& standards);
RoadPlan plan_diverge(const RoadContext& road, const DivergeSpec& spec, const Standards& standards,
                      PlanOptions options = {});
RoadPlan plan_cross_section(const RoadContext& road, const CrossSectionSpec& spec, const Standards& standards);
std::vector<Violation> validate(const RoadContext& road, const RoadPlan& plan, const Standards& standards);
} // namespace roadkit
