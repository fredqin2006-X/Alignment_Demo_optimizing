#pragma once

#include "json.hpp"
#include <map>
#include <string>

namespace bridge {
using nlohmann::json;

struct Operation {
    std::string id;
    std::string method;
    bool include_slots;
    json receipt;
    // For edits after an initially uncertain load: Lua verified this exact
    // reload in the edit's world/editor before observing the changed roads.
    std::string verified_reload_id;
};

inline bool changed_roads(const Operation& op) {
    if (op.method != "road.create" && op.method != "road.diverge" && op.method != "road.merge" &&
        op.method != "road.delete" && op.method != "edit.undo" && op.method != "cross_section.apply" &&
        op.method != "road.profile_set" && op.method != "road.structure_set" && op.method != "road.connect") return false;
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

// The single pipe thread owns this registry for the loaded bridge's session.
class Checkpoints {
    struct Entry {
        json snapshot;
        std::string reload_id;
        bool loaded = false;
        bool retry_allowed = false;
    };
    std::map<std::string, Entry> entries;

public:
    std::string add(const std::string& id, json snapshot) {
        // The same archive / map / slot can be reused after an external deletion.
        // Drop only the old entry for that slot, regardless of receipt eviction.
        std::string replaced;
        for (auto it = entries.begin(); it != entries.end(); ++it) {
            const auto& prior = it->second.snapshot;
            if (prior.at("archive") == snapshot.at("archive") && prior.at("map") == snapshot.at("map") &&
                prior.at("level_id") == snapshot.at("level_id") && prior.at("slot") == snapshot.at("slot")) {
                replaced = it->first;
                entries.erase(it);
                break;
            }
        }
        entries.emplace(id, Entry{std::move(snapshot), {}});
        return replaced;
    }

    void observe_edit(const Operation& op) {
        const auto preview_entered = op.receipt.contains("error") &&
            op.receipt.at("error").value("data", json::object()).value("preview_entered", false);
        if (!changed_roads(op) && !preview_entered) return;
        for (auto& [id, entry] : entries) {
            if (entry.loaded || (!entry.reload_id.empty() && entry.reload_id == op.verified_reload_id))
                entry.retry_allowed = true;
        }
    }

    json recovery_ids() const {
        auto ids = json::array();
        for (const auto& [id, entry] : entries) {
            if (entry.reload_id.empty() || entry.retry_allowed) ids.push_back(id);
        }
        return ids;
    }

    template<class Dispatch, class Readback>
    json reload(const json& params, const std::string& id, Dispatch dispatch, Readback readback) {
        if (!params.is_object() || params.size() != 1 || !params.contains("save_operation_id") ||
            !params.at("save_operation_id").is_string())
            return {{"error", {{"code","E_BAD_PARAMS"},{"message","需要原保存操作 ID"}}}};
        const auto& save_id = params.at("save_operation_id").get_ref<const std::string&>();
        const auto it = entries.find(save_id);
        if (it == entries.end())
            return {{"error", {{"code","E_NOT_FOUND"},{"message","没有可核对的本次游戏会话检查点"}}}};

        auto& entry = it->second;
        // A timed-out receipt may have aged out. Recheck the active editor
        // before rejecting recovery, without resubmitting an unconfirmed load.
        if (!entry.reload_id.empty() && !entry.retry_allowed && !entry.loaded) {
            const auto observed = readback(entry.reload_id);
            if (observed.contains("result")) observe_reload(entry.reload_id, observed.at("result"));
        }
        if (!entry.reload_id.empty() && !entry.retry_allowed)
            return {{"error", {{"code","E_GAME_STATE"},{"message","此检查点已请求重载，请用 operation_get 查询"},
                {"data", {{"reload_operation_id", entry.reload_id}}}}}};

        const auto previous_id = entry.reload_id;
        const auto previous_loaded = entry.loaded;
        const auto previous_retry = entry.retry_allowed;
        entry.reload_id = id;
        entry.loaded = false;
        entry.retry_allowed = false;
        const auto response = dispatch(json{{"checkpoint", entry.snapshot}, {"save_operation_id", save_id}, {"reload_id", id}});
        if (response.contains("result")) {
            const auto& result = response.at("result");
            entry.loaded = result.value("reloaded", false);
            entry.retry_allowed = entry.loaded && result.value("topology", "unverified") != "verified";
            if (entry.loaded) {
                for (auto& [other_id, other] : entries)
                    if (other_id != save_id && other.loaded) other.retry_allowed = true;
            }
        } else if (response.at("error").value("data", json::object()).value("load_attempted", true) == false) {
            entry.reload_id = previous_id;
            entry.loaded = previous_loaded;
            entry.retry_allowed = previous_retry;
        }
        return response;
    }

    void observe_reload(const std::string& id, const json& result) {
        if (!result.value("reloaded", false)) return;
        for (auto& [save_id, entry] : entries) {
            if (entry.reload_id == id && !entry.loaded) {
                entry.loaded = true;
                entry.retry_allowed = result.value("topology", "unverified") != "verified";
                for (auto& [other_id, other] : entries)
                    if (other_id != save_id && other.loaded) other.retry_allowed = true;
                return;
            }
        }
    }
};
}
