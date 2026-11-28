#pragma once
#include "json.hpp"
#include <algorithm>
#include <map>
#include <set>
#include <string>
#include <vector>

namespace bridge {
// Owned by the pipe server (one writer). Road versions are bridge revision IDs,
// never a vehicle RouteVersion or a game judgement.
class FeedbackLedger {
    using json = nlohmann::json;
    struct Issue {
        json feedback, scope;
        std::string owner, reason;
    };
    struct World {
        std::map<std::string, std::string> versions;
        std::vector<Issue> issues;
        std::set<std::string> changed;
        bool truncated = false;
        std::string restored_by;
    };
    std::map<std::string, World> worlds;
    std::map<std::string, World> checkpoints;

    static const std::string& observe(World& world, const std::string& id, const std::string& query_id) {
        return world.versions.try_emplace(id, query_id).first->second;
    }
public:
    void save_checkpoint(const std::string& save_id, const std::string& context) {
        checkpoints[save_id] = worlds[context];
    }

    void forget_checkpoint(const std::string& save_id) {
        checkpoints.erase(save_id);
    }

    // A verified load recreates the editor even when it restores the same roads.
    // Repeated queries on this editor must retain any feedback collected since loading.
    void restore_checkpoint(const std::string& context, const json& origin) {
        if (origin.is_null()) return;
        auto& current = worlds[context];
        const auto reload_id = origin.at("reload_id").get<std::string>();
        if (current.restored_by == reload_id) return;
        const auto saved = checkpoints.find(origin.at("save_id").get<std::string>());
        if (saved != checkpoints.end()) current = saved->second;
        else current.truncated = true;
        current.restored_by = reload_id;
    }

    void record_success(json& result, const std::string& op, const std::string& method, const json& params) {
        result["operation_id"] = op;
        if (!result.contains("effect")) result["effect"] = "applied";
        if (method != "game.save" && method != "game.reload_checkpoint" && method.rfind("vehicle_trial.", 0) != 0) {
            record(result,op,method,params);
            if (!result.contains("backup")) result["backup"] = nullptr;
        }
    }

    void record(json& result, const std::string& op, const std::string& method, const json& params) {
        const auto observation = result.at("_observations");
        result.erase("_observations");
        restore_checkpoint(observation.at("context"), observation.value("checkpoint_origin",json(nullptr)));
        auto& world = worlds[observation.at("context").get<std::string>()];
        world.truncated |= result.value("data",json::object()).value("truncated",false);
        auto ids = json::array(), reports = json::array(), logs = json::object(), scope = json::object();
        auto feedback = json::array();
        bool pending = false;
        std::set<std::string> sampled_logs;
        const bool partial = result.value("effect", "") == "partial";
        const std::string created = method == "road.merge" || method == "road.diverge" ? result.value("ramp_road_id","") :
            method == "road.create" && !params.contains("extend_road_id") ? result.value("road_id", "") : "";
        for (const auto& row : observation.at("roads")) {
            const auto id = row.at("road_id").get<std::string>();
            const bool removed = row.at("removed");
            ids.push_back(id);
            if (!partial && (removed || id == created)) {
                // A confirmed removal or new incarnation retires issues tied to that object.
                world.issues.erase(std::remove_if(world.issues.begin(), world.issues.end(),
                    [&](const Issue& i) { return i.owner == id; }), world.issues.end());
            }
            scope[id] = op;
            if (removed) {world.versions.erase(id); world.changed.erase(id);}
            else {world.versions[id] = op; world.changed.insert(id);}
            if (row.contains("logs")) {logs[id] = row.at("logs"); sampled_logs.insert(id);}
            reports.push_back({{"road_id",id},{"road_version",op},{"phase","evaluation"},
                {"evaluator","FCloRoad.Logs_DesignStandard"},{"status",removed ? "removed" :
                row.contains("logs") ? "read" : "unavailable"}});
        }
        // A partial ramp undo can leave the parent changed. Once a completed
        // removal retires the last member of that operation's scope, the issue
        // no longer applies, including in an explicit review of the old IDs.
        if (!partial && std::any_of(observation.at("roads").begin(), observation.at("roads").end(),
                [](const json& row) { return row.at("removed") == true; })) {
            world.issues.erase(std::remove_if(world.issues.begin(), world.issues.end(), [&](const Issue& i) {
                if (i.scope.empty()) return false;
                for (auto entry = i.scope.begin(); entry != i.scope.end(); ++entry)
                    if (world.versions.count(entry.key())) return false;
                return true;
            }), world.issues.end());
        }
        // Keep unresolved UI feedback on a modified road. Acknowledgement only covers its original version.
        unsigned carry = 0;
        for (auto it = world.issues.begin(); it != world.issues.end();) {
            bool changed = false;
            for (const auto& id : ids) if (it->scope.contains(id.get<std::string>())) {
                it->scope[id.get<std::string>()] = op;
                changed = true;
            }
            if (changed && it->feedback.at("source") == "design_standard_log" && sampled_logs.count(it->owner) && !partial) {
                // This source is automatically sampled again on the confirmed new version.
                it = world.issues.erase(it);
                continue;
            }
            if (changed) {
                it->reason.clear();
                it->feedback["feedback_id"] = op + "/carry/" + std::to_string(++carry);
            }
            ++it;
        }
        auto add = [&](const json& raw, const json& road, const std::string& attribution, bool actionable) {
            auto source = raw.at("source").get<std::string>();
            if (source == "tips_warning") source = "tools_warning";
            const auto fid = op + "/" + std::to_string(feedback.size()+1);
            json severity = nullptr;
            if (source == "geo_metric" && raw.contains("state")) {
                const auto state = raw.at("state");
                if (state == 0) severity = "Normal";
                if (state == 1) severity = "Warning";
                if (state == 2) severity = "Error";
            }
            auto binding = road.is_string() ? json{{road.get<std::string>(),op}} : scope;
            json item = {{"feedback_id",fid},{"operation_id",op},{"source",source},
                {"phase",raw.value("phase",json(nullptr))},{"message",raw.at("message")},
                {"native_severity",severity},{"native_type",raw.value("type",json(nullptr))},
                {"road_id",road},{"attribution",attribution},{"road_versions",binding},
                {"station_start_m",nullptr},{"station_end_m",nullptr},
                {"value",source == "geo_metric" ? raw.at("message") : json(nullptr)},{"raw",raw},
                {"actionable",actionable}};
            feedback.push_back(item);
            if (actionable || attribution == "unattributed") {
                std::string owner = road.is_string() ? road.get<std::string>() :
                    !created.empty() ? created : ids.size() == 1 ? ids[0].get<std::string>() : "";
                world.issues.push_back({item,binding,owner,{}});
                pending = pending || actionable;
            }
        };
        for (const auto& raw : result.value("game_messages",json::array())) {
            const auto source = raw.at("source");
            const bool menu = source == "message_box" && raw.value("dialog_action","") == "confirmed";
            const bool metric = source == "geo_metric";
            const bool unbound = metric || ((source == "tips_warning" || source == "tools_error") &&
                !raw.contains("matched_ui_time") && !raw.contains("phase"));
            add(raw,nullptr,unbound ? "unattributed" : "operation",!menu && !unbound && !raw.at("message").get_ref<const std::string&>().empty());
        }
        for (const auto& [id,lines] : logs.items()) for (const auto& line : lines)
            add({{"source","design_standard_log"},{"message",line},{"phase","evaluation"}},id,"road",line != "");
        result["affected_road_ids"] = ids;
        result["feedback"] = std::move(feedback);
        result["review_state"] = pending ? "pending" : "not_evaluated";
        result["evaluation"] = {{"design_standard_logs",logs},{"coverage",reports}};
    }

    void collect_late(const json& observation, const std::string& query_id) {
        auto& current = worlds[observation.at("context").get<std::string>()];
        current.truncated |= observation.value("truncated",false);
        unsigned index = 0;
        for (const auto& row : observation.at("late")) {
            auto& w = worlds[row.at("context").get<std::string>()];
            json item = {{"feedback_id",query_id + "/late/" + std::to_string(++index)},{"operation_id",nullptr},
                {"source",row.at("source")},{"phase",nullptr},{"message",row.at("message")},{"native_severity",nullptr},
                {"native_type",row.value("type",json(nullptr))},{"road_id",nullptr},{"attribution","unattributed"},
                {"road_versions",json::object()},{"station_start_m",nullptr},{"station_end_m",nullptr},{"value",nullptr},
                {"raw",row},{"actionable",false}};
            w.issues.push_back({item,json::object(),"",""});
        }
    }
    json targets(const std::string& context, const json& params) const {
        if (params.contains("road_ids")) return params.at("road_ids");
        auto found = worlds.find(context);
        return found == worlds.end() ? json::array() : json(found->second.changed);
    }

    std::string observed_version(const std::string& context, const std::string& id, const std::string& query_id) {
        return observe(worlds[context], id, query_id);
    }

    json review(const std::string& context, const json& params, const json& sampled, const std::string& query_id) {
        const auto filter = targets(context, params);
        auto& w = worlds[context];
        std::map<std::string, const json*> samples;
        for (const auto& row : sampled) samples.try_emplace(row.at("road_id").get<std::string>(), &row);
        auto readings = json::array(), roads = json::array(), missing = json::array();
        std::set<std::string> processed_ids;
        const auto gap = [&](const json& id, const char* kind) {
            missing.push_back({{"road_id",id},{"kind",kind}});
        };
        if (filter.empty()) gap(nullptr, "no_target_roads");
        unsigned sequence = 0;
        for (const auto& target : filter) {
            const auto& id = target.get_ref<const std::string&>();
            const auto found = samples.find(id);
            const bool sampled_road = found != samples.end();
            const bool read = sampled_road && found->second->contains("logs");
            const json version = read ? json(observe(w,id,query_id)) : json(nullptr);
            const auto tracked = w.versions.find(id);
            const json logs = read ? found->second->at("logs") : json(nullptr);
            readings.push_back({{"road_id",id},{"road_version",version},
                {"tracked_road_version",tracked != w.versions.end() ? json(tracked->second) : json(nullptr)},
                {"status",read ? "read" : sampled_road ? "unavailable" : "not_observed"},
                {"design_standard_logs",logs}});
            if (!processed_ids.insert(id).second) continue;
            gap(id, "version_bound_native_pass");
            if (!read) {
                gap(id, "design_standard_log_read");
                continue;
            }
            roads.push_back({{"road_id",id},{"road_version",version}});
            // A read failure during the edit can leave an older native-log issue
            // applicable until this exact source is successfully read on the new version.
            w.issues.erase(std::remove_if(w.issues.begin(), w.issues.end(), [&](const Issue& issue) {
                return issue.owner == id && issue.feedback.at("source") == "design_standard_log" &&
                    issue.feedback.at("road_versions").at(id) != version;
            }), w.issues.end());
            std::map<std::string,unsigned> occurrences;
            for (const auto& line : logs) {
                const auto message = line.get<std::string>();
                if (message.empty()) continue;
                auto count = ++occurrences[message];
                const auto seen = std::count_if(w.issues.begin(),w.issues.end(),[&](const Issue& issue) {
                    return issue.owner == id && issue.feedback.at("source") == "design_standard_log" &&
                        issue.feedback.at("message") == line && issue.feedback.at("road_versions").at(id) == version;
                });
                if (seen >= count) continue;
                json scope = {{id,version}};
                json item = {{"feedback_id",query_id+"/log/"+std::to_string(++sequence)},{"operation_id",nullptr},
                    {"source","design_standard_log"},{"phase","evaluation"},{"message",line},{"native_type",nullptr},
                    {"native_severity",nullptr},{"road_id",id},{"road_versions",scope},{"attribution","road"},
                    {"station_start_m",nullptr},{"station_end_m",nullptr},{"value",nullptr},{"raw",{{"message",line}}},
                    {"actionable",true}};
                w.issues.push_back({item,scope,id,{}});
            }
        }
        auto issues = json::array(), accepted = json::array(), unbound = json::array();
        for (const auto& item : w.issues) {
            const bool relevant = item.scope.empty() || std::any_of(filter.begin(), filter.end(),
                [&](const json& id) { return item.scope.contains(id.get_ref<const std::string&>()); });
            if (!relevant) continue;
            auto row = item.feedback;
            row["current_road_versions"] = item.scope;
            if (row.at("attribution") == "unattributed") unbound.push_back(row);
            else if (item.reason.empty()) issues.push_back(row);
            else { row["reason"] = item.reason; accepted.push_back(row); }
        }
        if (w.truncated) gap(nullptr, "truncated_feedback");
        if (!unbound.empty()) gap(nullptr, "unattributed_feedback");
        // G1/U7: the current native sources provide no verdict bound to a road revision.
        return {{"verdict",issues.empty() ? "not_evaluated" : "issues"},{"issues",issues},
            {"accepted_by_caller",accepted},{"coverage",{{"context",context},{"roads",roads},{"requested_road_ids",filter},
            {"evaluator","FCloRoad.Logs_DesignStandard"},{"phase","evaluation"},{"positive_evidence",false},
            {"native_reads",readings},{"vehicle_passes",json::array()},
            {"missing_evidence",missing},{"truncated",w.truncated},{"unattributed",unbound}}}};
    }
    json acknowledge(const std::string& context, const std::string& id, const std::string& reason) {
        auto found = worlds.find(context);
        if (found != worlds.end()) for (auto& entry : found->second.issues)
            if (entry.feedback.at("feedback_id") == id && entry.feedback.at("actionable") == true) {
                if (!entry.reason.empty() && entry.reason != reason)
                    return {{"error",{{"code","E_BAD_PARAMS"},{"message","该反馈已有不同的确认理由"}}}};
                entry.reason = reason;
                return {{"result",{{"feedback_id",id},{"reason",reason},{"road_versions",entry.scope}}}};
            }
        return {{"error",{{"code","E_NOT_FOUND"},{"message","当前版本没有该待处理反馈"}}}};
    }
};
} // namespace bridge
