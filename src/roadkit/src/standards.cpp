#include "roadkit/standards.hpp"
#include "json.hpp"

#include <algorithm>
#include <cmath>
#include <fstream>
#include <set>
#include <stdexcept>

namespace roadkit {
namespace {
std::string_view class_name(RoadClass road_class) {
    switch (road_class) {
    case RoadClass::Expressway: return "Expressway";
    case RoadClass::Class1: return "Class1";
    default: return {};
    }
}
}

Standards::Standards(std::vector<Rule> rules) : rules_(std::move(rules)) {
    std::set<std::tuple<std::string, std::string, int>> keys;
    for (const auto& rule : rules_) {
        for (const auto& road_class : rule.road_classes) {
            for (auto speed : rule.speeds) {
                if (!keys.emplace(rule.id, road_class, speed).second)
                    throw std::invalid_argument("Duplicate road standard for class/speed");
            }
        }
        for (const auto& [key, limit] : rule.limits) {
            if (!std::isfinite(limit) || limit < 0)
                throw std::invalid_argument("Invalid numerical standard value: " + key);
        }
        for (const auto& [key, range] : rule.ranges) {
            if (!std::isfinite(range.first) || !std::isfinite(range.second) || range.first <= 0 || range.first > range.second)
                throw std::invalid_argument("Invalid standard speed range: " + key);
        }
    }
}

Standards Standards::load(const std::filesystem::path& path) {
    std::ifstream input(path);
    if (!input) throw std::runtime_error("Cannot open road standards file");
    const auto data = nlohmann::json::parse(input);
    if (data.at("schema_version") != 1 || !data.at("rules").is_array())
        throw std::invalid_argument("Unsupported road standards schema");
    std::set<std::string> sources;
    for (const auto& source : data.at("sources")) sources.insert(source.at("id").get<std::string>());
    std::vector<Rule> rules;
    for (const auto& item : data.at("rules")) {
        Rule rule;
        rule.id = item.at("id");
        rule.source = item.at("source");
        if (!sources.count(rule.source)) throw std::invalid_argument("Unknown rule source");
        rule.clause = item.at("clause");
        rule.unit = item.at("unit");
        rule.strength = item.at("strength");
        rule.verified = item.at("verified");
        rule.road_classes = item.at("applies").at("road_class").get<std::vector<std::string>>();
        rule.speeds = item.at("applies").at("design_speed_kmh").get<std::vector<int>>();
        const auto& value = item.at("value");
        if (!value.is_null() && !value.is_object()) throw std::invalid_argument("Malformed rule value");
        for (const auto& [key, v] : value.items()) {
            if (v.is_number()) rule.limits.emplace(key, v.get<double>());
            if (key == "ranges") {
                for (const auto& [category, range] : v.items()) {
                    if (!range.is_array() || range.size() != 2) throw std::invalid_argument("Invalid range");
                    rule.ranges.emplace(category, std::make_pair(range.at(0).get<double>(), range.at(1).get<double>()));
                }
            }
        }
        rules.push_back(std::move(rule));
    }
    return Standards(std::move(rules));
}

const Rule* Standards::find(std::string_view id, const RoadContext& road) const {
    const auto name = class_name(road.road_class);
    const auto it = std::find_if(rules_.begin(), rules_.end(), [&](const Rule& rule) {
        return rule.id == id &&
            std::find(rule.road_classes.begin(), rule.road_classes.end(), name) != rule.road_classes.end() &&
            std::find(rule.speeds.begin(), rule.speeds.end(), road.design_speed_kmh) != rule.speeds.end();
    });
    return it == rules_.end() ? nullptr : &*it;
}
} // namespace roadkit
