#pragma once

#include "json.hpp"
#include <algorithm>
#include <deque>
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
};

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
    if (!it->reload_id.empty())
        return {{"error", {{"code","E_BAD_PARAMS"},{"message","此检查点已请求重载，请用 operation_get 查询"},
            {"data", {{"reload_operation_id", it->reload_id}}}}}};
    it->reload_id = id;
    auto response = dispatch(json{{"checkpoint", it->checkpoint}, {"save_operation_id", it->id}, {"reload_id", id}});
    // WP3 integration point: 'it' is the exact save journal entry, including
    // its private save-time context. A verified result identifies the new
    // context as result.world + "/" + result.editor.
    if (response.contains("error") && response.at("error").value("data", json::object()).value("load_attempted", true) == false)
        it->reload_id.clear();
    return response;
}
}
