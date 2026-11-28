#pragma once

#include "json.hpp"
#include <string_view>

bool valid_lane_routes(const nlohmann::json& routes);
// Pass the measured, lowercase EXE digest. Availability also checks the mapped
// November image. The WP3 dispatcher must map a failed contract to E_GAME_STATE.
bool traffic_reader_available(std::string_view verified_sha256);
// Game-thread only. A mismatched contract throws before calling any game RVA.
nlohmann::json read_runtime_traffic(const nlohmann::json& routes, std::string_view verified_sha256);
// Compatibility entry for the phase 1 dispatcher, which verifies the legacy hash.
nlohmann::json read_runtime_traffic(const nlohmann::json& routes);
