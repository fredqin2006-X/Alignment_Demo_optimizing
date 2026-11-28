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
    const char* methods[] = {"game.save", "game.reload_checkpoint", "road.create", "road.diverge", "road.merge", "road.delete", "edit.undo", "cross_section.select", "cross_section.apply", "vehicle_trial.start", "vehicle_trial.abort"};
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
    candidate.features = {"road_evaluate", "vehicle_trial_get"};
    for (const auto* feature : {"road_evaluate", "vehicle_trial_get"}) {
        check(contains(candidate.capabilities(false, map), feature), "assessment read without writes");
        check(!contains(candidate.capabilities(true, ""), feature), "assessment outside level");
        check(!contains(unknown.capabilities(true, map), feature), "assessment unknown build");
    }
    candidate.features = {"traffic_verify"};
    std::deque<bridge::Operation> journal = {
        {"save", "game.save", true, {{"result", {{"name","test"}}}}, {{"slot",0}}, {}},
        {"road", "road.create", false, {{"result",json::object()}}, nullptr, {}},
        {"failed", "game.save", true, {{"error",json::object()}}, nullptr, {}}
    };
    int calls = 0;
    auto timeout = [&](const json& job) {
        check(job.at("checkpoint").at("slot") == 0 && job.at("save_operation_id") == "save", "trusted save identity");
        ++calls;
        return json{{"error", {{"code","E_TIMEOUT"}}}};
    };
    for (const auto* bad : {"missing","road","failed"}) {
        check(bridge::reload_checkpoint(journal, {{"save_operation_id",bad}}, "a", timeout)
            .at("error").at("code") == "E_NOT_FOUND", "reject unrelated receipt");
    }
    check(bridge::reload_checkpoint(journal, {{"save_operation_id","save"},{"slot",1}}, "a", timeout)
        .at("error").at("code") == "E_BAD_PARAMS", "reject slot injection");
    const json target = {{"save_operation_id","save"}};
    auto busy = [](const json&) { return json{{"error", {{"code","E_GAME_STATE"},{"data",{{"load_attempted",false}}}}}}; };
    bridge::reload_checkpoint(journal, target, "busy", busy);
    check(journal.front().reload_id.empty(), "preflight did not load");
    check(bridge::reload_checkpoint(journal, target, "original", timeout).at("error").at("code") == "E_TIMEOUT", "uncertain reload");
    check(bridge::reload_checkpoint(journal, target, "retry", timeout).at("error").at("data").at("reload_operation_id") == "original"
        && calls == 1, "must recover original reload without replay");
    journal.push_back({"original", "game.reload_checkpoint", true, {{"error", {{"code","E_TIMEOUT"}}}}, nullptr, {}, {}});
    journal.push_back({"unverified-edit", "road.create", false,
        {{"result", {{"effect","applied"},{"affected_road_ids",{"2"}}}}}, nullptr, {}, {}});
    check(bridge::reload_checkpoint(journal, target, "retry", timeout).at("error").at("data").at("reload_operation_id") == "original"
        && calls == 1, "an uncertain reload requires matching editor evidence");
    journal.push_back({"verified-edit", "road.create", false,
        {{"result", {{"effect","applied"},{"affected_road_ids",{"3"}}}}}, nullptr, {}, "original"});
    bridge::reload_checkpoint(journal, target, "busy-again", busy);
    check(journal.front().reload_id == "original", "preflight failure kept the previous reload");
    auto verified = [](const json&) { return json{{"result", {{"reloaded",true}}}}; };
    const auto restored = bridge::reload_checkpoint(journal, target, "restored", verified);
    check(restored.at("result").at("reloaded") == true, "can restore an edited checkpoint");
    journal.push_back({"restored", "game.reload_checkpoint", true, restored, nullptr, {}, {}});
    check(bridge::reload_checkpoint(journal, target, "retry", timeout).at("error").at("data").at("reload_operation_id") == "restored"
        && calls == 1, "latest reload requires a fresh edit");
    check(!contains(candidate.status(true, map, false).at("capabilities"), "traffic_verify"),
        "failed traffic ABI check");
    candidate.levels.clear();
    check(contains(candidate.capabilities(false, ""), "traffic_verify") &&
        candidate.status(true, map).at("allow_write") == false, "traffic read independent");
    std::cout << "unknown, failed hash, menu, single-write and traffic-only fixtures passed\n";
}
