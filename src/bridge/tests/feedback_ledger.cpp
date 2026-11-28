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
    check(ledger.acknowledge("world",oldid,"stale").contains("error"));
    rows[1]["removed"]=true;
    json undo={{"_observations",{{"context","world"},{"roads",rows}}}};
    ledger.record(undo,"op-3","edit.undo",{});
    rows.erase(1);
    check(review()["verdict"]=="not_evaluated" && review()["issues"].empty());
    ledger.collect_late({{"context","world"},{"late",{{{"context","world"},{"source","show_tip"},{"message","late"}}}}},"q");
    check(review()["coverage"]["unattributed"].at(0)["operation_id"].is_null());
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
    logrows[0]["logs"]=empty;
    check(gaps.review("gap",json::object(),logrows,"q-read")["issues"].empty());
    json otherRows = {{{"road_id","9"},{"logs",{"outside change scope"}}}};
    check(gaps.review("gap",{{"road_ids",{"9"}}},otherRows,"q-other")["verdict"]=="issues");
    check(gaps.review("gap",json::object(),logrows,"q-default")["issues"].empty());
    bridge::FeedbackLedger clean;
    auto sample=clean.review("clean",{{"road_ids",{"0"}}},rows,"read");
    check(!sample["coverage"]["positive_evidence"].get<bool>());
    std::vector<bridge::FeedbackLedger::BoundVehiclePass> trial={{"clean","0","old","run","route","1"}};
    check(clean.review("clean",{{"road_ids",{"0"}}},rows,"q",trial)["verdict"]=="not_evaluated");
    trial[0].road_version="read";
    check(clean.review("clean",{{"road_ids",{"0"}}},rows,"q",trial)["verdict"]=="passed");
}
