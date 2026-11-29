#include "../build_contract.hpp"
#include "../checkpoint.hpp"

#include <algorithm>
#include <fstream>
#include <iostream>
#include <stdexcept>

using json = nlohmann::json;
namespace {
void check(bool value, const char* message) {
    if (!value) throw std::runtime_error(message);
}
bool contains(const json& list, const std::string& value) {
    return std::find(list.begin(), list.end(), value) != list.end();
}
}

int main(int argc, char** argv) {
    if (argc != 2) return 1;
    std::ifstream input(argv[1]);
    const auto table = json::parse(input);
    const std::string map = "/Game/Maps/Levels/MapLevel05";
    const auto unknown = BuildContract::lookup(std::string(64, '0'));
    const auto base = unknown.capabilities(true, map);
    check(!unknown.hit && unknown.sha256.size() == 64 && !unknown.supports_level(map), "unknown build");
    check(contains(base, "road_get") && contains(base, "view_screenshot") &&
        contains(base, "camera_set") && !contains(base, "traffic_verify"), "baseline capabilities");
    check(unknown.write_error("game_save", true).at("code") == "E_VERSION_MISMATCH", "unknown write");
    check(contains(base, "cross_section_templates") && contains(base, "cross_section_get") &&
        !contains(base, "cross_section_apply") && !contains(base, "cross_section_undo"), "read-only cross sections");
    check(BuildContract::lookup("").status(true, map).at("executable_sha256").is_null(), "failed hash");

    for (const auto& [hash, entry] : table.items()) {
        const auto found = BuildContract::lookup(hash);
        const auto report = found.status(true, map);
        check(found.hit && report.at("executable_sha256") == hash && report.at("contract_hit") == true &&
            report.at("contract_features") == entry.at("features") &&
            report.at("contract_levels") == entry.at("levels"), "embedded contract and source differ");
        if (entry.at("features").empty()) {
            check(report.at("capabilities") == base && report.at("allow_write") == false, "empty contract");
            check(found.write_error("game_save", true).at("code") == "E_GAME_STATE", "known unsupported write");
        }
        std::cout << hash << ' ' << report.dump() << '\n';
    }

    BuildContract candidate;
    candidate.hit = true;
    candidate.levels = {"MapLevel05"};
    check(candidate.supports_level(map) && !candidate.supports_level("") &&
        !candidate.supports_level("/Game/Other/MapLevel05") && !candidate.supports_level(map + "0"), "level identity");
    const char* methods[] = {"game.save", "game.reload_checkpoint", "road.create", "road.diverge", "road.merge",
        "road.delete", "road.profile_set", "road.structure_set", "edit.undo", "cross_section.select",
        "cross_section.apply", "vehicle_trial.start", "vehicle_trial.abort"};
    for (const auto* method : methods) {
        const std::string enabled = write_feature(method);
        candidate.features = {enabled};
        check(candidate.write_error(enabled, false).at("code") == "E_WRITE_DISABLED", "disabled config");
        check(candidate.capabilities(false, map) == base && candidate.capabilities(true, "") == base,
            "config and level gates");
        check(candidate.status(true, map).at("allow_write") == true, "single feature enables writes");
        for (const auto* other : methods) {
            const std::string feature = write_feature(other);
            check(contains(candidate.capabilities(true, map), feature) == (feature == enabled), "advertised write");
            auto denial = candidate.write_error(feature, true);
            if (feature == enabled) check(denial.is_null(), "selected write denied");
            else check(denial.at("code") == "E_GAME_STATE", "other write permitted");
        }
    }
    candidate.features = {"road_evaluate", "vehicle_trial_get", "road_profile_get", "road_structure_get", "road_crossings"};
    for (const auto* feature : {"road_evaluate", "vehicle_trial_get", "road_profile_get", "road_structure_get", "road_crossings"}) {
        check(contains(candidate.capabilities(false, map), feature), "assessment read without writes");
        check(!contains(candidate.capabilities(true, ""), feature), "assessment outside level");
        check(!contains(unknown.capabilities(true, map), feature), "assessment unknown build");
    }
    candidate.features = {"traffic_verify"};
    bridge::Checkpoints checkpoints;
    const json snapshot = {{"slot",0},{"archive","profile"},{"map",map},{"level_id",5}};
    checkpoints.add("save", snapshot);
    int calls = 0;
    auto unreadable = [](const std::string&) { return json{{"result", {{"reloaded",false}}}}; };
    auto timeout = [&](const json& job) {
        check(job.at("checkpoint").at("slot") == 0 && job.at("save_operation_id") == "save", "trusted save identity");
        ++calls;
        return json{{"error", {{"code","E_TIMEOUT"}}}};
    };
    for (const auto* bad : {"missing","road","failed"}) {
        check(checkpoints.reload({{"save_operation_id",bad}}, "a", timeout, unreadable)
            .at("error").at("code") == "E_NOT_FOUND", "reject unrelated receipt");
    }
    check(checkpoints.reload({{"save_operation_id","save"},{"slot",1}}, "a", timeout, unreadable)
        .at("error").at("code") == "E_BAD_PARAMS", "reject slot injection");
    const json target = {{"save_operation_id","save"}};
    auto busy = [](const json&) { return json{{"error", {{"code","E_GAME_STATE"},{"data",{{"load_attempted",false}}}}}}; };
    checkpoints.reload(target, "busy", busy, unreadable);
    check(checkpoints.reload(target, "original", timeout, unreadable).at("error").at("code") == "E_TIMEOUT", "uncertain reload");
    check(checkpoints.reload(target, "retry", timeout, unreadable).at("error").at("data").at("reload_operation_id") == "original"
        && calls == 1, "must recover original reload without replay");

    const json applied = {{"result", {{"effect","applied"},{"affected_road_ids",{"2"}}}}};
    checkpoints.observe_edit({"unverified-edit", "road.create", false, applied, {}});
    check(checkpoints.reload(target, "retry", timeout, unreadable).at("error").at("data").at("reload_operation_id") == "original"
        && calls == 1, "an uncertain reload requires matching editor evidence");
    checkpoints.observe_edit({"verified-edit", "road.create", false, applied, "original"});
    checkpoints.reload(target, "busy-again", busy, unreadable);

    auto verified = [](const json&) { return json{{"result", {{"reloaded",true},{"topology","verified"}}}}; };
    check(checkpoints.reload(target, "restored", verified, unreadable).at("result").at("reloaded") == true,
        "can restore an edited checkpoint without consulting the journal");
    check(checkpoints.reload(target, "retry", timeout, unreadable).at("error").at("data").at("reload_operation_id") == "restored"
        && calls == 1, "latest verified reload requires a fresh edit");
    const json failed_preview = {{"error", {{"code","E_GAME_REJECTED"},{"data",{
        {"effect","unknown"},{"submitted",false},{"preview_entered",true},{"cleanup_verified",false}}}}}};
    checkpoints.observe_edit({"failed-preview", "road.diverge", false, failed_preview, {}});
    check(checkpoints.reload(target, "restored-after-preview", verified, unreadable).contains("result"),
        "a failed native preview permits another checkpoint reload");
    check(checkpoints.reload(target, "duplicate-after-preview", timeout, unreadable).at("error").at("code") == "E_GAME_STATE",
        "a duplicate reload is a state error");
    for (int i = 0; i < 65; ++i) checkpoints.observe_edit({std::to_string(i), "road.create", false, applied, {}});
    auto unverified = [](const json&) { return json{{"result", {{"reloaded",true},{"topology","unverified"}}}}; };
    check(checkpoints.reload(target, "missing-topology", unverified, unreadable).at("result").at("topology") == "unverified",
        "the retained checkpoint remains usable after more than 64 operations");
    check(checkpoints.reload(target, "restored-again", verified, unreadable).at("result").at("topology") == "verified",
        "a completed unverified reload can be retried without an edit");
    checkpoints.observe_edit({"final-edit", "road.create", false, applied, {}});
    check(checkpoints.reload(target, "late", timeout, unreadable).at("error").at("code") == "E_TIMEOUT",
        "later load can time out independently");
    auto completed_late = [](const std::string& id) {
        check(id == "late", "recheck the exact unresolved load");
        return json{{"result", {{"reloaded",true},{"topology","unverified"}}}};
    };
    check(checkpoints.reload(target, "recovered-late", verified, completed_late).at("result").at("topology") == "verified",
        "retry a confirmed but unverified load after the receipt ages out");
    check(checkpoints.add("new-save", snapshot) == "save" &&
        checkpoints.reload(target, "obsolete", timeout, unreadable).at("error").at("code") == "E_NOT_FOUND",
        "subsequent registration of the same slot retires the previous identity");
    check(!contains(candidate.status(true, map, false).at("capabilities"), "traffic_verify"),
        "failed traffic ABI check");
    candidate.levels.clear();
    check(contains(candidate.capabilities(false, ""), "traffic_verify") &&
        candidate.status(true, map).at("allow_write") == false, "traffic read independent");
    std::cout << "unknown, failed hash, menu, single-write and traffic-only fixtures passed\n";
}
