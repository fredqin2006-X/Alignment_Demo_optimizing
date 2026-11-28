#pragma once

#include "json.hpp"
#include <algorithm>
#include <deque>
#include <iterator>
#include <string>

namespace bridge {
using nlohmann::json;

struct Operation {
    std::string id;
    std::string method;
    bool include_slots;
    json receipt;
    json checkpoint;
    std::string reload_id;
    // For edits after an initially uncertain load: Lua verified this exact
    // reload in the edit's world/editor before observing the changed roads.
    std::string verified_reload_id;
};

inline bool changed_roads(const Operation& op) {
    if (op.method != "road.create" && op.method != "road.diverge" && op.method != "road.merge" &&
        op.method != "road.delete" && op.method != "edit.undo" && op.method != "cross_section.apply") return false;
    const auto result = op.receipt.find("result");
    const bool success = result != op.receipt.end();
    if (!success && (!op.receipt.contains("error") || !op.receipt.at("error").contains("data"))) return false;
    const auto& body = success ? *result : op.receipt.at("error").at("data");
    if (!body.is_object() || body.value("dry_run", false)) return false;
    const auto effect = body.value("effect", "");
    if (!(success && effect == "applied") && effect != "partial") return false;
    if (!success && !body.value("submitted", true)) return false;
    if (!success && op.method == "edit.undo" && body.contains("ramp_present") && body.at("ramp_present") == false)
        return true; // removal measured even when post-edit observations failed
    const auto ids = body.find("affected_road_ids");
    return ids != body.end() && ids->is_array() && !ids->empty();
}

inline bool edited_since_reload(const std::deque<Operation>& journal, const Operation& save) {
    auto load = std::find_if(journal.begin(), journal.end(), [&](const auto& op) { return op.id == save.reload_id; });
    if (load == journal.end() || load->method != "game.reload_checkpoint") return false;
    const auto result = load->receipt.find("result");
    const bool verified = result != load->receipt.end() && result->value("reloaded", false);
    return std::any_of(std::next(load), journal.end(), [&](const auto& edit) {
        return (verified || edit.verified_reload_id == load->id) && changed_roads(edit);
    });
}

// Called only by the single pipe thread. Neither the slot nor its identity
// comes from the caller. Keep the reservation on timeout or ambiguous failure.
template<class Dispatch>
json reload_checkpoint(std::deque<Operation>& journal, const json& params, const std::string& id, Dispatch dispatch) {
    if (params.size() != 1 || !params.contains("save_operation_id") || !params.at("save_operation_id").is_string())
        return {{"error", {{"code","E_BAD_PARAMS"},{"message","需要原保存操作 ID"}}}};
    const auto& save_id = params.at("save_operation_id").get_ref<const std::string&>();
    auto it = std::find_if(journal.begin(), journal.end(), [&](const auto& op) { return op.id == save_id; });
    if (it == journal.end() || it->method != "game.save" || !it->receipt.contains("result") || !it->checkpoint.is_object())
        return {{"error", {{"code","E_NOT_FOUND"},{"message","没有可核对的本次游戏会话保存回执"}}}};
    if (!it->reload_id.empty() && !edited_since_reload(journal, *it))
        return {{"error", {{"code","E_BAD_PARAMS"},{"message","此检查点已请求重载，请用 operation_get 查询"},
            {"data", {{"reload_operation_id", it->reload_id}}}}}};
    const auto previous_id = it->reload_id;
    it->reload_id = id;
    auto response = dispatch(json{{"checkpoint", it->checkpoint}, {"save_operation_id", it->id}, {"reload_id", id}});
    // WP3 integration point: 'it' is the exact save journal entry, including
    // its private save-time context. A verified result identifies the new
    // context as result.world + "/" + result.editor.
    if (response.contains("error") && response.at("error").value("data", json::object()).value("load_attempted", true) == false)
        it->reload_id = previous_id;
    return response;
}
}
