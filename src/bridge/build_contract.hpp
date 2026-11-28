#pragma once

#include "json.hpp"
#include <optional>
#include <string>

struct BuildContract {
    using json = nlohmann::json;
    std::string sha256;
    bool hit = false;
    json levels = json::array();
    json features = json::array();

    static BuildContract lookup(const std::string& checksum);
    bool supports(const std::string& feature) const;
    bool supports_level(const std::string& map_path) const;
    // A missing level is used only for hello, before querying the game thread.
    json capabilities(bool allow_write, std::optional<std::string> level = std::nullopt, bool traffic_abi_ok = true) const;
    json status(bool allow_write, const std::string& level, bool traffic_abi_ok = true) const;
    json write_error(const std::string& feature, bool allow_write) const;
};

const char* write_feature(const std::string& method);
