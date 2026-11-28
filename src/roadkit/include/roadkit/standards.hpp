#pragma once
#include "roadkit/model.hpp"

#include <filesystem>
#include <map>
#include <string_view>
#include <utility>

namespace roadkit {
struct Rule {
    std::string id, source, clause, unit, strength;
    std::vector<std::string> road_classes;
    std::vector<int> speeds;
    std::map<std::string, double, std::less<>> limits;
    std::map<std::string, std::pair<double, double>, std::less<>> ranges;
    bool verified{};
};

class Standards {
public:
    explicit Standards(std::vector<Rule> rules);
    static Standards load(const std::filesystem::path& json_path);
    const Rule* find(std::string_view id, const RoadContext& road) const;
private:
    std::vector<Rule> rules_;
};
} // namespace roadkit
