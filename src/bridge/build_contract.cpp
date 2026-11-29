#include "build_contract.hpp"
#include "contract_data.hpp"

#include <algorithm>

namespace {
struct WriteTool { const char* method; const char* feature; };
constexpr WriteTool write_tools[] = {
    {"cross_section.select", "cross_section_select"}, {"cross_section.apply", "cross_section_apply"},
    {"road.create", "road_create"}, {"road.diverge", "road_diverge"}, {"road.merge", "road_merge"},
    {"road.connect", "road_connect"}, {"road.profile_set", "road_profile_set"},
    {"road.structure_set", "road_structure_set"},
    {"road.delete", "road_delete"}, {"edit.undo", "edit_undo"}, {"game.save", "game_save"},
    {"game.reload_checkpoint", "game_reload_checkpoint"},
    {"vehicle_trial.start", "vehicle_trial_start"}, {"vehicle_trial.abort", "vehicle_trial_abort"}
};
}

const char* write_feature(const std::string& method) {
    for (const auto& tool : write_tools)
        if (method == tool.method) return tool.feature;
    return nullptr;
}

BuildContract BuildContract::lookup(const std::string& checksum) {
    static const auto table = json::parse(contract_data);
    BuildContract result;
    result.sha256 = checksum;
    const auto entry = table.find(checksum);
    if (entry != table.end()) {
        result.hit = true;
        result.features = entry->at("features");
        result.levels = entry->at("levels");
    }
    return result;
}

bool BuildContract::supports(const std::string& feature) const {
    return std::find(features.begin(), features.end(), feature) != features.end();
}

bool BuildContract::supports_level(const std::string& map_path) const {
    for (const auto& level : levels) {
        if (map_path == "/Game/Maps/Levels/" + level.get<std::string>()) return true;
    }
    return false;
}

BuildContract::json BuildContract::capabilities(bool allow_write, std::optional<std::string> level, bool traffic_abi_ok) const {
    json result = {"game_status", "operation_get", "camera_get", "camera_set", "camera_move", "camera_orbit", "camera_zoom",
        "camera_focus", "view_screenshot", "road_list", "road_get", "terrain_sample", "cross_section_templates", "cross_section_get"};
    if (!level || supports_level(*level)) {
        for (const auto* feature : {"road_evaluate", "vehicle_trial_get", "road_profile_get", "road_structure_get", "road_crossings"})
            if (supports(feature)) result.push_back(feature);
    }
    for (auto name : {"design_review","feedback_ack"}) if (supports(name)) result.push_back(name);
    if (traffic_abi_ok && supports("traffic_verify")) result.push_back("traffic_verify");
    if (allow_write && !levels.empty() && (!level || supports_level(*level))) {
        for (const auto& tool : write_tools)
            if (supports(tool.feature)) result.push_back(tool.feature);
    }
    return result;
}

BuildContract::json BuildContract::status(bool allow_write, const std::string& level, bool traffic_abi_ok) const {
    const auto available = capabilities(allow_write, level, traffic_abi_ok);
    const bool writable = std::any_of(std::begin(write_tools), std::end(write_tools), [&](const WriteTool& tool) {
        return std::find(available.begin(), available.end(), tool.feature) != available.end();
    });
    return {{"executable_sha256", sha256.empty() ? json(nullptr) : json(sha256)}, {"executable_verified", hit},
        {"contract_hit", hit}, {"contract_features", features}, {"contract_levels", levels},
        {"level_supported", supports_level(level)}, {"allow_write", writable}, {"capabilities", available}};
}

BuildContract::json BuildContract::write_error(const std::string& feature, bool allow_write) const {
    if (!hit) return {{"code", "E_VERSION_MISMATCH"}, {"message", "游戏可执行文件 SHA-256 未命中版本契约"}};
    if (!supports(feature)) return {{"code", "E_GAME_STATE"}, {"message", "桥接未适配此构建的写入操作"}};
    if (!allow_write) return {{"code", "E_WRITE_DISABLED"}, {"message", "道路写入未开启"}};
    return nullptr;
}
