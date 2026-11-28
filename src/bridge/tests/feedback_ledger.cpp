#include "../feedback_ledger.hpp"
#include <stdexcept>
using json = nlohmann::json;
static void check_at(bool ok, int line) {
    if (!ok) throw std::runtime_error("feedback ledger contract at line " + std::to_string(line));
}
#define check(...) check_at((__VA_ARGS__), __LINE__)
int main() {
    bridge::FeedbackLedger ledger;
    const auto empty = json::array();
    json rows = {{{"road_id","0"},{"removed",false},{"logs",empty}},{{"road_id","1"},{"removed",false},{"logs",empty}}};
    json result = {{"_observations",{{"context","world"},{"roads",rows}}},{"ramp_road_id","1"},
        {"game_messages",{{{"source","show_tip"},{"message","匝道长度不足"},{"phase","submit"}},
                          {{"source","message_box"},{"message","确认?"},{"ok_cancel",true},{"dialog_action","confirmed"}}}}};
    ledger.record_success(result,"op-1","road.diverge",{});
    check(result.at("effect")=="applied" && result.at("operation_id")=="op-1");
    check(result.at("review_state")=="pending" && result.at("feedback")[0].at("native_severity").is_null());
    auto review = [&](){ return ledger.review("world",json::object(),rows,"read-1"); };
    auto r=review();
    check(r.at("verdict")=="issues" && r.at("issues").size()==1 && r.at("issues")[0].at("message")=="匝道长度不足");
    rows[1]["logs"]={"fresh native log"};
    r=review();
    check(r.at("issues").size()==2 && r.at("issues")[1].at("phase")=="evaluation");
    check(review()==r);
    auto oldid = r["issues"][0]["feedback_id"].get<std::string>();
    ledger.save_checkpoint("saved-warning", "world");
    ledger.save_checkpoint("saved-clean", "empty-world");
    json origin = {{"save_id","saved-warning"},{"reload_id","reload-1"}};
    ledger.restore_checkpoint("new-editor",origin);
    auto restored = [&](){ return ledger.review("new-editor",json::object(),rows,"review-after-load"); };
    check(restored()["verdict"] == "issues");
    check(ledger.acknowledge("new-editor",oldid,"verified acknowledgement").contains("result"));
    ledger.restore_checkpoint("new-editor",origin);
    check(restored()["accepted_by_caller"].size() == 1);
    rows[1]["logs"] = empty;
    ledger.restore_checkpoint("new-editor",{{"save_id","saved-clean"},{"reload_id","reload-2"}});
    check(restored()["issues"].empty() && restored()["accepted_by_caller"].empty());
    check(ledger.acknowledge("world",oldid,"caller choice").contains("result"));
    check(ledger.acknowledge("world",oldid,"caller choice").contains("result"));
    rows[1]["logs"]=empty;
    check(review()["accepted_by_caller"].size()==1 && review()["issues"].size()==1);
    rows[1].erase("logs");
    rows[1]["removed"]=true;
    json change={{"_observations",{{"context","world"},{"roads",rows}}},{"effect","partial"},{"ramp_road_id","1"},
        {"main_road_id","0"},{"restoration",{{"ramp_removed",true},{"geometry",false}}},{"data",{{"truncated",true}}}};
    ledger.record_success(change,"op-2","edit.undo",{});
    check(change["operation_id"]=="op-2" && change["effect"]=="partial" && change["restoration"]["geometry"]==false &&
        change["evaluation"]["coverage"][1]["status"]=="removed" && change["evaluation"]["coverage"][0]["status"]=="read");
    const auto remaining = review();
    check(remaining["coverage"]["truncated"] && remaining["issues"].size()==1 &&
        remaining["issues"][0]["message"]=="匝道长度不足");
    check(remaining["coverage"]["missing_evidence"].back() == json{{"road_id",nullptr},{"kind","truncated_feedback"}});
    check(ledger.acknowledge("world",oldid,"stale").contains("error"));
    rows[1]["removed"]=true;
    json undo={{"_observations",{{"context","world"},{"roads",rows}}}};
    ledger.record(undo,"op-3","edit.undo",{});
    rows.erase(1);
    check(review()["verdict"]=="not_evaluated" && review()["issues"].empty());
    ledger.collect_late({{"context","world"},{"late",{{{"context","world"},{"source","show_tip"},{"message","late"}}}}},"q");
    const auto late = review();
    check(late["verdict"]=="not_evaluated" && late["coverage"]["unattributed"].at(0)["operation_id"].is_null());
    check(late["coverage"]["missing_evidence"].back() == json{{"road_id",nullptr},{"kind","unattributed_feedback"}});
    bridge::FeedbackLedger residual;
    json both={{{"road_id","0"},{"removed",false},{"logs",empty}},{{"road_id","1"},{"removed",false},{"logs",empty}}};
    json branch={{"_observations",{{"context","w"},{"roads",both}}},{"ramp_road_id","1"},
        {"game_messages",{{{"source","show_tip"},{"message","alert"},{"phase","submit"}}}}};
    residual.record(branch,"branch","road.diverge",{});
    both[1]["removed"]=true;
    json partial={{"_observations",{{"context","w"},{"roads",both}}},{"effect","partial"}};
    residual.record(partial,"partial","edit.undo",{});
    check(residual.review("w",json::object(),empty,"p")["verdict"]=="issues");
    json removed={{"_observations",{{"context","w"},{"roads",{{{"road_id","0"},{"removed",true}}}}}}};
    residual.record(removed,"delete","road.delete",{});
    check(residual.review("w",{{"road_ids",{"0","1"}}},empty,"d")["issues"].empty());
    bridge::FeedbackLedger gaps;
    json logrows = {{{"road_id","8"},{"removed",false},{"logs",{"native A"}}}};
    json initial = {{"_observations",{{"context","gap"},{"roads",logrows}}}};
    gaps.record(initial,"op-A","cross_section.apply",{});
    logrows[0].erase("logs");
    json update = {{"_observations",{{"context","gap"},{"roads",logrows}}}};
    gaps.record(update,"op-B","cross_section.apply",{});
    auto gap = gaps.review("gap",json::object(),logrows,"q-fail");
    check(gap["verdict"]=="issues" && gap["issues"][0]["message"]=="native A");
    check(gap["coverage"]["native_reads"][0]["status"]=="unavailable");
    check(gap["coverage"]["native_reads"][0]["road_version"].is_null());
    check(gap["coverage"]["native_reads"][0]["tracked_road_version"]=="op-B");
    check(gap["coverage"]["roads"].empty());
    logrows[0]["logs"]=empty;
    check(gaps.review("gap",json::object(),logrows,"q-read")["issues"].empty());
    json otherRows = {{{"road_id","9"},{"logs",{"outside change scope"}}}};
    check(gaps.review("gap",{{"road_ids",{"9"}}},otherRows,"q-other")["verdict"]=="issues");
    check(gaps.review("gap",json::object(),logrows,"q-default")["issues"].empty());
    bridge::FeedbackLedger clean;
    check(clean.observed_version("clean", "0", "eval-0") == "eval-0");
    check(clean.observed_version("clean", "0", "repeat") == "eval-0");
    check(clean.observed_version("clean", "3", "eval-3") == "eval-3");
    auto sample = clean.review("clean",{{"road_ids",{"3","0","missing","0"}}},rows,"read");
    const auto& coverage = sample.at("coverage");
    check(sample["verdict"]=="not_evaluated" && sample["issues"].empty());
    check(coverage["positive_evidence"]==false && coverage["vehicle_passes"].empty());
    check(coverage["requested_road_ids"]==json({"3","0","missing","0"}) && coverage["native_reads"].size()==4);
    check(coverage["native_reads"][0]==json{{"road_id","3"},{"road_version",nullptr},{"tracked_road_version","eval-3"},
        {"status","not_observed"},{"design_standard_logs",nullptr}});
    check(coverage["native_reads"][1]["status"]=="read" && coverage["native_reads"][1]["road_version"]=="eval-0");
    check(coverage["native_reads"][1]==coverage["native_reads"][3] && coverage["native_reads"][2]["status"]=="not_observed");
    check(coverage["roads"]==json::array({{{"road_id","0"},{"road_version","eval-0"}}}));
    check(coverage["missing_evidence"].size()==5);
    check(coverage["missing_evidence"][2]==json{{"road_id","0"},{"kind","version_bound_native_pass"}});

    auto no_targets = clean.review("clean",json::object(),rows,"empty");
    check(no_targets["coverage"]["native_reads"].empty() && no_targets["verdict"]=="not_evaluated");
    check(no_targets["coverage"]["missing_evidence"]==json::array({{{"road_id",nullptr},{"kind","no_target_roads"}}}));
    clean.save_checkpoint("checkpoint", "clean");
    clean.restore_checkpoint("reloaded",{{"save_id","checkpoint"},{"reload_id","load"}});
    check(clean.observed_version("reloaded", "0", "restored-eval") == "eval-0");
    check(clean.observed_version("other-context", "0", "reused-id") == "reused-id");
    check(clean.review("other-context",{{"road_ids",{"0"}}},rows,"q")["verdict"]=="not_evaluated");
}
