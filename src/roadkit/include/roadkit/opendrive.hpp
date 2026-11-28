#pragma once
#include "roadkit/model.hpp"

namespace roadkit {
// Emits the <lanes> element of the main road. Cross-road links remain in RoadPlan for junction export.
std::string to_opendrive_lanes(const RoadPlan& plan);
} // namespace roadkit
