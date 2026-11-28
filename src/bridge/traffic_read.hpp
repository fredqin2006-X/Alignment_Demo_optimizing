#pragma once

#include "json.hpp"

bool valid_lane_routes(const nlohmann::json& routes);
// Called on the game thread after verifying the supported executable hash.
nlohmann::json read_runtime_traffic(const nlohmann::json& routes);
