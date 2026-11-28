#include "response_frame.hpp"
#include <stdexcept>
#include <iostream>

using nlohmann::json;
using bridge::max_frame;

static void check(bool ok, const char* why) {
    if (!ok) throw std::runtime_error(why);
}

static json transmit(const json& reply) {
    const auto frame = bridge::response_frame(reply);
    check(frame.size() <= max_frame, "frame budget");
    auto result = json::parse(frame);
    check(result.at("id") == reply.at("id"), "request correlation");
    return result;
}

int main() {
    json reply = {{"jsonrpc", "2.0"}, {"id", 12345}, {"error", {
        {"code", "E_GAME_REJECTED"}, {"message", ""}, {"data", {{"source", "tips_warning"},
        {"type", "\t"}, {"backup", "slot-1"}, {"messages", json::array()}}}}}};
    const auto space = max_frame - reply.dump().size();
    reply["error"]["message"] = std::string(space, 'a');
    check(transmit(reply) == reply, "exactly at limit must round-trip");

    std::string fixture = "中😀\"\\\n";
    fixture.push_back('\0');
    std::string huge;
    while (huge.size() < max_frame) huge += fixture;
    reply["error"]["message"] = huge;
    reply["error"]["data"]["messages"].push_back({{"message", huge}, {"source", "tips_warning"}});
    auto error = transmit(reply).at("error");
    const auto prefix = error.at("message").get<std::string>();
    check(prefix.size() > max_frame / 2 && prefix.size() < huge.size() && huge.compare(0, prefix.size(), prefix) == 0,
        "valid UTF-8 prefix, with JSON escaping accounted for");
    check(error.at("code") == "E_GAME_REJECTED" && error["data"]["type"] == "\t"
        && error["data"]["backup"] == "slot-1" && error["data"]["truncated"] == true, "rejection receipt");

    reply["error"]["message"] = fixture;
    auto preserved = transmit(reply).at("error");
    check(preserved.at("message") == fixture, "full primary text takes priority over history");
    reply["error"]["data"]["operation_id"] = "op-1";
    reply["error"]["data"]["after"] = {{"snapshot", huge}};
    const auto large_readback = transmit(reply).at("error");
    check(large_readback.at("code") == "E_GAME_REJECTED" && large_readback.at("message") == fixture &&
        large_readback.at("data").at("operation_id") == "op-1" && large_readback.at("data").at("truncated"), "oversized readback preserves the native rejection");

    json success = {{"jsonrpc", "2.0"}, {"id", 12345}, {"result", {{"road_id", "7"},
        {"game_messages", {{{"source", "tips_warning"}, {"message", huge}, {"type", ""}},
                           {{"source", "message_box"}, {"message", fixture}, {"ok_cancel", false},
                            {"dialog_action", "acknowledged"}}}}}}};
    const auto result = transmit(success).at("result");
    check(result.at("data").at("truncated") && result.at("road_id") == "7", "successful receipt");
    const auto& history = result.at("game_messages");
    check(history.size() == 2 && history.back() == success["result"]["game_messages"].back(), "newest complete entry");
    const auto partial = history.front().at("message").get<std::string>();
    check(!partial.empty() && partial.size() < huge.size() && huge.compare(0, partial.size(), partial) == 0,
        "older entry truncated on character boundary");
    success["result"]["operation_id"] = "op-2";
    success["result"]["road_id"] = huge;
    const auto bounded = json::parse(bridge::response_frame(success, max_frame - 1024));
    check(bounded.dump().size() <= max_frame - 1024 && bounded["error"]["data"]["effect"] == "unknown"
        && bounded["error"]["data"]["operation_id"] == "op-2", "large receipt remains queryable");
    check(transmit(success).at("error").at("data").at("truncated"), "unrepresentable result yields bounded error");
    success["result"]["effect"] = "partial";
    success["result"]["restoration"] = {{"ramp_removed",true},{"geometry",false}};
    const auto recovered = transmit(success).at("error").at("data");
    check(recovered.at("effect") == "partial" && recovered.at("restoration") == success["result"]["restoration"],
        "frame overflow preserves observed partial removal");
    json saved = {{"jsonrpc", "2.0"}, {"id", 12345}, {"result", {{"operation_id", "save-1"}, {"saved", true},
        {"slot", 1}, {"name", "slot-1"}, {"checkpoint", {{"available", false}, {"checkpoint_id", nullptr},
        {"reason", "saved_topology_unverified"}}}, {"topology_differences", {{{"detail", huge}}}}}}};
    const auto save_receipt = transmit(saved).at("error").at("data");
    check(save_receipt.at("saved") == true && save_receipt.at("slot") == 1 &&
        save_receipt.at("checkpoint").at("available") == false, "oversized save keeps native and checkpoint facts");
    const json loaded = {{"jsonrpc", "2.0"}, {"id", 12345}, {"error", {{"code", "E_GAME_STATE"},
        {"message", fixture}, {"data", {{"operation_id", "load-1"}, {"reloaded", true}, {"topology", "unverified"},
        {"topology_differences", {{{"detail", huge}}}}}}}}};
    const auto load_receipt = transmit(loaded).at("error").at("data");
    check(load_receipt.at("reloaded") == true && load_receipt.at("topology") == "unverified",
        "oversized readback keeps native load and topology status");
    std::cout << "4 MiB JSON-RPC boundary and receipt cases passed\n";
}
