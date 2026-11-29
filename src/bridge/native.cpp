#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <sddl.h>
#include <objbase.h>
#include <deque>
#include <wincrypt.h>
#include "lua.hpp"
#include "json.hpp"
#include "response_frame.hpp"
#include "feedback_ledger.hpp"
#include "roadkit/coords.hpp"
#include "road_read.hpp"
#include "traffic_read.hpp"
#include "build_contract.hpp"
#include "checkpoint.hpp"
#include "direct_connect_read.hpp"

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

namespace {
using json = nlohmann::json;
using namespace std::chrono_literals;
using bridge::max_frame;
constexpr auto pipe_name = LR"(\\.\pipe\alignment-bridge-v1)";
HMODULE module_handle;
std::atomic<bool> started{false};
std::filesystem::path directory;
std::string build;
bool allow_write = false;
bridge::FeedbackLedger ledger;
struct Job {
    int generation = 0;
    bool claimed = false;
    std::string request, response;
};
std::mutex job_mutex;
std::condition_variable completed;
Job job;

class Handle {
public:
    explicit Handle(HANDLE value = nullptr) : value_(value) {}
    ~Handle() { if (valid()) CloseHandle(value_); }
    Handle(const Handle&) = delete;
    Handle& operator=(const Handle&) = delete;
    HANDLE get() const { return value_; }
    bool valid() const { return value_ != nullptr && value_ != INVALID_HANDLE_VALUE; }
private:
    HANDLE value_;
};

void log(const std::string& message) {
    try {
        const auto path = directory / L"bridge.log";
        std::error_code ec;
        if (std::filesystem::file_size(path, ec) >= 1024 * 1024 && !ec) {
            const auto old = directory / L"bridge.log.1";
            std::filesystem::remove(old, ec);
            std::filesystem::rename(path, old, ec);
        }
        std::ofstream output(path, std::ios::app | std::ios::binary);
        output << message << '\n';
    } catch (...) {
        // Pipe errors must never unwind across the loader boundary.
    }
}

std::filesystem::path module_path(HMODULE module) {
    wchar_t path[32768]{};
    const auto count = GetModuleFileNameW(module, path, 32768);
    if (count == 0 || count >= 32768) throw std::runtime_error("Cannot resolve module path");
    return std::filesystem::path(path);
}

std::string executable_sha256() {
    std::ifstream file(module_path(nullptr), std::ios::binary);
    if (!file) return {};
    HCRYPTPROV provider{};
    if (!CryptAcquireContextW(&provider, nullptr, MS_ENH_RSA_AES_PROV_W, PROV_RSA_AES, CRYPT_VERIFYCONTEXT))
        return {};
    HCRYPTHASH hash{};
    bool ok = CryptCreateHash(provider, CALG_SHA_256, 0, 0, &hash);
    std::array<BYTE, 64 * 1024> buffer{};
    while (ok && file) {
        file.read(reinterpret_cast<char*>(buffer.data()), buffer.size());
        const auto size = static_cast<DWORD>(file.gcount());
        if (size) ok = CryptHashData(hash, buffer.data(), size, 0);
    }
    std::array<BYTE, 32> digest{};
    DWORD size = static_cast<DWORD>(digest.size());
    ok = ok && file.eof() && !file.bad() && CryptGetHashParam(hash, HP_HASHVAL, digest.data(), &size, 0)
        && size == digest.size();
    if (hash) CryptDestroyHash(hash);
    CryptReleaseContext(provider, 0);
    if (!ok) return {};
    constexpr auto hex = "0123456789abcdef";
    std::string checksum;
    for (const auto byte : digest) {
        checksum.push_back(hex[byte >> 4]);
        checksum.push_back(hex[byte & 15]);
    }
    return checksum;
}

const BuildContract& contract() {
    static const auto selected = BuildContract::lookup(executable_sha256());
    return selected;
}

bool traffic_available() {
    static const bool available = contract().supports("traffic_verify") && traffic_reader_available(contract().sha256);
    return available;
}

std::string read_build() {
    const auto path = module_path(nullptr);
    DWORD ignored;
    const auto size = GetFileVersionInfoSizeW(path.c_str(), &ignored);
    if (!size) return "unknown";
    std::vector<unsigned char> data(size);
    if (!GetFileVersionInfoW(path.c_str(), 0, size, data.data())) return "unknown";
    struct Translation { WORD language, page; };
    Translation* locale = nullptr;
    UINT len = 0;
    if (!VerQueryValueW(data.data(), L"\\VarFileInfo\\Translation", reinterpret_cast<void**>(&locale), &len) || len < sizeof(Translation))
        return "unknown";
    wchar_t query[64]{};
    swprintf(query, 64, L"\\StringFileInfo\\%04x%04x\\FileVersion", locale->language, locale->page);
    wchar_t* version = nullptr;
    if (!VerQueryValueW(data.data(), query, reinterpret_cast<void**>(&version), &len) || !len)
        return "unknown";
    VS_FIXEDFILEINFO* fixed = nullptr;
    if (!VerQueryValueW(data.data(), L"\\", reinterpret_cast<void**>(&fixed), &len) ||
        len < sizeof(VS_FIXEDFILEINFO) || fixed->dwSignature != VS_FFI_SIGNATURE)
        return "unknown";
    const std::wstring description(version);
    const auto cl = description.rfind(L"CL-");
    if (cl == std::wstring::npos) return "unknown";
    auto last = cl + 3;
    while (last < description.size() && description[last] >= L'0' && description[last] <= L'9') ++last;
    const auto id = description.substr(cl + 3, last - cl - 3);
    if (id.empty()) return "unknown";
    return std::to_string(HIWORD(fixed->dwFileVersionMS)) + "." +
           std::to_string(LOWORD(fixed->dwFileVersionMS)) + "." +
           std::to_string(HIWORD(fixed->dwFileVersionLS)) + "-" + std::string(id.begin(), id.end());
}

PSECURITY_DESCRIPTOR current_user_descriptor() {
    HANDLE token_value = nullptr;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token_value)) return nullptr;
    Handle token(token_value);
    DWORD count = 0;
    GetTokenInformation(token.get(), TokenUser, nullptr, 0, &count);
    if (!count) return nullptr;
    std::vector<unsigned char> buffer(count);
    if (!GetTokenInformation(token.get(), TokenUser, buffer.data(), count, &count)) return nullptr;
    LPWSTR sid = nullptr;
    if (!ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(buffer.data())->User.Sid, &sid)) return nullptr;
    std::wstring sddl = L"D:P(A;;GA;;;" + std::wstring(sid) + L")";
    LocalFree(sid);
    PSECURITY_DESCRIPTOR descriptor = nullptr;
    if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(sddl.c_str(), SDDL_REVISION_1, &descriptor, nullptr))
        return nullptr;
    return descriptor;
}

json error(std::string code, std::string message) {
    return {{"code", std::move(code)}, {"message", std::move(message)}};
}

json game_request(const std::string& method, const json& params, bool edit = false) {
    int generation;
    {
        std::lock_guard<std::mutex> lock(job_mutex);
        if (job.generation >= 0x7ffffffe) job.generation = 0;
        generation = ++job.generation;
        job.claimed = false;
        job.response.clear();
        auto game_params = params;
        if (edit && params.value("backup", json(nullptr)) == "slot")
            game_params["capture_checkpoint"] = contract().supports("game_reload_checkpoint");
        job.request = json{{"generation", generation}, {"method", method}, {"params", std::move(game_params)}, {"build", build}}.dump();
    }
    std::unique_lock<std::mutex> lock(job_mutex);
    const bool long_job = method == "edit.undo" || method == "game.reload_checkpoint";
    const auto timeout = !edit ? 4500ms : long_job ? 50000ms : 24000ms;
    if (!completed.wait_for(lock, timeout, [&]{ return !job.response.empty(); })) {
        job.request.clear();
        return {{"error", error("E_TIMEOUT", "游戏线程未在时限内响应")}};
    }
    auto response = std::move(job.response);
    job.request.clear();
    return json::parse(response);
}

json point_payload(roadkit::Vec3 p) { return {{"x", p.x}, {"y", p.y}, {"z", p.z}}; }

struct RampPoint {
    roadkit::Vec3 point;
    int lanes;
    const char* error_message;
};

RampPoint ramp_point(const RoadSnapshot& road, double s, bool left) {
    auto point = road.location(s);
    const auto a = road.location(std::max(0.0, s - 1));
    const auto b = road.location(std::min(road.context.length_m, s + 1));
    const auto section = std::find_if(road.context.sections.begin(), road.context.sections.end(), [&](const auto& row) {
        return row.s_start_m <= s && (s < row.s_end_m || row.s_end_m == road.context.length_m);
    });
    if (section == road.context.sections.end()) return {{}, 0, "无法读回鼻端里程的横断面"};
    double offset = 0, lane_center = 0;
    int lanes = 0;
    for (const auto& lane : (left ? section->xs.left : section->xs.right)) {
        double width = lane.width_m;
        const roadkit::WidthPoly* active = nullptr;
        for (const auto& curve : road.widths) {
            if (curve.lane_id == lane.id && curve.s0_m <= s && (!active || active->s0_m < curve.s0_m))
                active = &curve;
        }
        if (active) {
            const double ds = s - active->s0_m;
            width = active->a + ds * (active->b + ds * (active->c + ds * active->d));
        }
        if (roadkit::is_travel_lane(lane.type)) {
            ++lanes;
            lane_center = offset + width / 2;
        }
        offset += width;
    }
    const double length = std::hypot(b.x - a.x, b.y - a.y);
    if (length <= 0 || lane_center <= 0) return {{}, 0, "无法定位原生匝道起点"};
    if (left) lane_center = -lane_center;
    point.x -= lane_center * (b.y - a.y) / length;
    point.y += lane_center * (b.x - a.x) / length;
    return {point, lanes, nullptr};
}

json native_edit(const std::string& method, const json& params) {
    if (method == "road.structure_set") {
        const auto kind = params.value("kind", "");
        const bool bridge = kind == "bridge";
        if ((!bridge && kind != "tunnel") || !params.contains("road_id") || !params.at("road_id").is_string() ||
            params.at("road_id").get_ref<const std::string&>().empty() ||
            !params.contains("start_m") || !params.at("start_m").is_number() ||
            !params.contains("end_m") || !params.at("end_m").is_number() ||
            (bridge && (!params.contains("preset_key") || !params.at("preset_key").is_string() ||
                params.at("preset_key").get_ref<const std::string&>().empty())) ||
            (params.contains("dry_run") && !params.at("dry_run").is_boolean()) ||
            params.size() != 4 + (bridge ? 1 : 0) + params.count("dry_run"))
            return {{"error", error("E_BAD_PARAMS", "结构物编辑参数无效")}};
        return game_request(method, params, !params.value("dry_run", false));
    }
    if (method == "road.profile_set") {
        const auto action = params.value("action", "");
        const bool indexed = action == "move" || action == "remove" || action == "set_radius";
        const char* scalar = action == "add" ? "station_m" : action == "move" ? "elevation_m" :
            action == "set_radius" ? "radius_m" : nullptr;
        if ((!indexed && action != "add") || !params.contains("road_id") || !params.at("road_id").is_string() ||
            params.at("road_id").get_ref<const std::string&>().empty() ||
            params.size() != 2 + (indexed ? 1 : 0) + (scalar ? 1 : 0) + params.count("dry_run") ||
            (params.contains("dry_run") && !params.at("dry_run").is_boolean()) ||
            (indexed && (!params.contains("point_index") || !params.at("point_index").is_number_integer())) ||
            (scalar && (!params.contains(scalar) || !params.at(scalar).is_number())))
            return {{"error", error("E_BAD_PARAMS", "纵断面编辑参数无效")}};
        return game_request(method, params, !params.value("dry_run", false));
    }
    if (method == "vehicle_trial.start" || method == "vehicle_trial.abort") {
        const bool abort = method == "vehicle_trial.abort";
        if (params.size() != (abort ? 1u : 0u) || (abort && (!params.contains("run_id") ||
                !params.at("run_id").is_string() || params.at("run_id").get_ref<const std::string&>().empty())))
            return {{"error", error("E_BAD_PARAMS", "试验参数无效")}};
        return game_request(method, params, true);
    }
    if (method == "cross_section.apply") {
        if (!params.contains("road_id") || !params.at("road_id").is_string() ||
            !params.contains("template_key") || !params.at("template_key").is_string() ||
            (params.contains("dry_run") && !params.at("dry_run").is_boolean()) ||
            params.size() != 2 + params.count("dry_run") + params.count("backup"))
            return {{"error", error("E_BAD_PARAMS", "需要道路编号、模板键及可选的 dry_run")}};
        const bool dry = params.value("dry_run", false);
        auto reply = game_request(method, params, !dry);
        if (dry || reply.contains("error")) return reply;
        auto& receipt = reply.at("result");
        try {
            auto detail = read_road(receipt.at("road")).detail();
            for (const auto* view : {&detail, &receipt.at("cross_section")}) {
                if (view->at("road_id") != params.at("road_id") || view->at("template_key") != params.at("template_key"))
                    throw std::runtime_error("横断面读回与请求目标不符");
            }
            receipt["road"] = std::move(detail);
        } catch (const std::exception& ex) {
            json data = receipt.value("data", json::object());
            data["_observations"] = receipt.at("_observations");
            data["effect"] = "partial";
            data.update({{"road_id", params.at("road_id")}, {"backup", receipt.value("backup", json(nullptr))},
                {"messages", receipt.at("game_messages")}, {"cross_section", receipt.at("cross_section")}});
            return {{"error", {{"code", "E_GAME_STATE"}, {"message", ex.what()}, {"data", std::move(data)}}}};
        }
        return reply;
    }
    if (method == "cross_section.select") {
        if (!params.contains("template_key") || !params.at("template_key").is_string() ||
            (params.contains("dry_run") && !params.at("dry_run").is_boolean()) ||
            params.size() != 1 + params.count("dry_run") + params.count("backup"))
            return {{"error", error("E_BAD_PARAMS", "需要模板键及可选的 dry_run")}};
        return game_request(method, params, !params.value("dry_run", false));
    }
    const bool dry_run = params.value("dry_run", false);
    // Preflight reads only the named targets and editor state on the game thread.
    if (dry_run || method == "game.save" || method == "edit.undo" || method == "road.delete" || method == "road.connect")
        return game_request(method, params, !dry_run);

    if (method == "road.create") {
        const auto& points = params.at("control_points");
        read_points(points);
        const auto mode = params.value("elevation_mode", "Terrain");
        if (mode != "Terrain" && mode != "LinearProfile")
            return {{"error", error("E_BAD_PARAMS", "未知高程模式")}};
        if (!params.at("cross_section").is_string())
            return {{"error", error("E_GAME_STATE", "桥接未适配自定义横断面参数建路")}};
        if ((mode == "LinearProfile" && points.size() != 2) ||
            (params.contains("extend_road_id") && (points.size() != 2 || mode != "Terrain")))
            return {{"error", error("E_GAME_STATE", "桥接未适配该控制点数量或接续高程模式")}};

        json native_params = {{"backup", params.value("backup", "none")}, {"template_key", params.at("cross_section")}, {"road_class", params.at("road_class")},
            {"design_speed_kmh", params.at("design_speed_kmh")}, {"points", points}, {"elevation_mode", mode}};
        if (params.contains("extend_road_id")) native_params["extend_road_id"] = params.at("extend_road_id");
        return game_request(method, native_params, true);
    }

    const auto capture = game_request("road.capture", {{"road_id", params.at("road_id")}});
    if (capture.contains("error")) return capture;
    const auto& roads = capture.at("result").at("roads");
    if (roads.empty()) return {{"error", error("E_NOT_FOUND", "当前关卡未找到主线道路")}};
    if (roads.size() != 1) return {{"error", error("E_GAME_STATE", "原生道路编号重复")}};
    const auto road = read_road(roads.at(0));
    if (params.value("exit_form", "Direct") != "Direct")
        return {{"error", error("E_GAME_STATE", "桥接未适配平行式匝道的原生布局参数")}};

    const bool left = params.value("side", "Right") == "Left";
    const auto start = ramp_point(road, params.at("s_nose_m"), left);
    if (start.error_message) return {{"error", error("E_GAME_STATE", start.error_message)}};
    if (params.at("n_main_after") != start.lanes)
        return {{"error", error("E_GAME_STATE", "桥接未适配匝道连接处主线车道数变更")}};
    auto points = params.at("ramp_control_points");
    read_points(points);
    points.front() = point_payload(start.point);
    json native_params = {{"backup", params.value("backup", "none")}, {"road_id", road.id}, {"native_class", 5},
        {"ramp_lanes", params.at("n_ramp")}, {"side", left ? "Left" : "Right"}, {"design_speed_kmh", params.at("ramp_design_speed_kmh")}, {"template_key", ""}};
    if (method == "road.diverge" && params.contains("destination")) {
        const auto& destination = params.at("destination");
        if (destination.at("road_id") == road.id)
            return {{"error", error("E_BAD_PARAMS", "匝道目的道路必须与出发道路不同")}};
        const auto destination_capture = game_request("road.capture", {{"road_id", destination.at("road_id")}});
        if (destination_capture.contains("error")) return destination_capture;
        const auto& candidates = destination_capture.at("result").at("roads");
        if (candidates.empty()) return {{"error", error("E_NOT_FOUND", "当前关卡未找到目的道路")}};
        if (candidates.size() != 1) return {{"error", error("E_GAME_STATE", "原生道路编号重复")}};
        const auto finish = ramp_point(read_road(candidates.front()), destination.at("s_nose_m"), destination.at("side") == "Left");
        if (finish.error_message) return {{"error", error("E_GAME_STATE", "无法定位原生匝道终点")}};
        points.back() = point_payload(finish.point);
        native_params["destination"] = destination;
    }
    native_params["points"] = std::move(points);
    return game_request(method, native_params, true);
}

json with_roads(const std::string& method, const json& params) {
    const auto capture = game_request("road.capture", params.contains("road_id") ?
        json{{"road_id", params.at("road_id")}} : json::object());
    if (capture.contains("error")) return capture;
    const auto& roads = capture.at("result").at("roads");
    if (method == "road.list") {
        auto result = json::array();
        const int limit = params.value("limit", 100);
        if (limit < 1 || limit > 1000) return {{"error", error("E_BAD_PARAMS", "道路数量限制无效")}};
        for (const auto& record : roads) {
            const auto road = read_road(record);
            if (params.contains("bbox")) {
                const auto& box = params.at("bbox");
                double xmin = INFINITY, ymin = INFINITY, xmax = -INFINITY, ymax = -INFINITY;
                for (const auto& p : road.context.reference_line) {
                    xmin = std::min(xmin, p.x); ymin = std::min(ymin, p.y);
                    xmax = std::max(xmax, p.x); ymax = std::max(ymax, p.y);
                }
                if (xmin > box.at("max_x").get<double>() || xmax < box.at("min_x").get<double>() ||
                    ymin > box.at("max_y").get<double>() || ymax < box.at("min_y").get<double>()) continue;
            }
            result.push_back(road.summary());
            if (static_cast<int>(result.size()) == limit) break;
        }
        return {{"result", {{"roads", result}}}};
    }
    if (roads.empty()) return {{"error", error("E_NOT_FOUND", "当前关卡未找到道路")}};
    if (roads.size() != 1) return {{"error", error("E_GAME_STATE", "原生道路编号重复")}};
    const auto road = read_road(roads.at(0));
    if (method == "road.get") return {{"result", road.detail()}};
    const auto point = road.location(params.at("station_m"));
    json focus = {{"point", point_payload(point)}};
    if (params.contains("arm_length_m")) focus["arm_length_m"] = params.at("arm_length_m");
    return game_request(method, focus);
}

// One pipe thread owns the journal for the lifetime of the loaded bridge.
std::deque<bridge::Operation> operations;
bridge::Checkpoints checkpoints;

json read_checkpoint_reload(const std::string& id, bool include_slots) {
    auto readback = game_request("operation.readback", {{"include_slots", include_slots}, {"reload_id", id}});
    if (readback.contains("result")) {
        auto& result = readback.at("result");
        if (result.contains("_checkpoint_origin")) {
            const auto& origin = result.at("_checkpoint_origin");
            ledger.restore_checkpoint(origin.at("context"), origin);
            result.erase("_checkpoint_origin");
        }
    }
    return readback;
}

std::string new_operation_prefix() {
    GUID guid;
    wchar_t buffer[40];
    if (FAILED(CoCreateGuid(&guid)) || !StringFromGUID2(guid, buffer, 40))
        throw std::runtime_error("Cannot allocate operation prefix");
    std::wstring text(buffer);
    return "op-" + std::string(text.begin() + 1, text.end() - 1) + "-";
}

json route(const json& request, bool& hello, const std::string& prefix, int64_t& last_write) {
    const auto id = request.value("id", json(nullptr));
    json reply = {{"jsonrpc", "2.0"}, {"id", id}};
    const auto method = request.value("method", std::string{});
    const auto params = request.value("params", json::object());
    if (request.value("jsonrpc", "") != "2.0" || !id.is_number_integer() || !params.is_object()) {
        reply["error"] = error("E_BAD_PARAMS", "请求格式无效");
    } else if (method == "bridge.hello" && !hello && params.value("protocol_version", 0) == 1) {
        hello = true;
        reply["result"] = {{"protocol_version", 1}, {"operation_prefix", prefix}, {"bridge_version", ALIGNMENT_PRODUCT_VERSION},
            {"product_version", ALIGNMENT_PRODUCT_VERSION}, {"game_build", build},
            {"capabilities", contract().capabilities(allow_write, std::nullopt, traffic_available())}};
    } else if (!hello || method == "bridge.hello") {
        reply["error"] = error("E_BAD_PARAMS", "握手无效");
    } else if (method == "design.review" || method == "feedback.ack") {
        const bool ack = method == "feedback.ack";
        if (!contract().supports(ack ? "feedback_ack" : "design_review")) {
            reply["error"] = error("E_GAME_STATE","当前构建未验证反馈台账");
            return reply;
        }
        const auto ids = params.value("road_ids",json::array());
        if ((!ack && (params.size() != params.count("road_ids") || !ids.is_array() || ids.size() > 1000 ||
                !std::all_of(ids.begin(),ids.end(),[](const json& v){return v.is_string() && !v.get_ref<const std::string&>().empty();}))) ||
            (ack && (params.size() != 2 || !params.value("feedback_id",json(nullptr)).is_string() ||
                !params.value("reason",json(nullptr)).is_string() || params.at("reason").get<std::string>().find_first_not_of(" \t\r\n") == std::string::npos))) {
            reply["error"] = error("E_BAD_PARAMS","反馈审查参数无效");
            return reply;
        }
        auto context = game_request("feedback.context",json::object());
        if (context.contains("error")) {reply.update(context); return reply;}
        const auto key = context.at("result").at("context").get<std::string>();
        const auto query_id = prefix + std::to_string(id.get<int64_t>());
        ledger.restore_checkpoint(key, context.at("result").value("checkpoint_origin",json(nullptr)));
        ledger.collect_late(context.at("result"),query_id);
        if (ack) reply.update(ledger.acknowledge(key,params.at("feedback_id"),params.at("reason")));
        else {
            const auto targets = ledger.targets(key,params);
            auto sample = game_request("feedback.evaluate",{{"context",key},{"road_ids",targets}});
            const bool sample_failed = sample.contains("error");
            auto review = ledger.review(key,params,sample_failed ? json::array() : sample.at("result").at("roads"),query_id);
            if (contract().supports("road_crossings"))
                review.at("coverage")["geometry_facts"] = "交叉几何事实不属于原生评估，请另行调用 road_crossings";
            if (sample_failed) {
                reply.update(sample);
                reply["error"]["data"]["coverage"] = std::move(review.at("coverage"));
                return reply;
            }
            if (!review.at("issues").empty())
                reply["error"] = {{"code","E_DESIGN_REVIEW_PENDING"},{"message","仍有待处理的游戏反馈"},{"data",review}};
            else reply["result"] = std::move(review);
        }
    } else if (method == "operation.get") {
        const auto operation_id = params.at("operation_id").get<std::string>();
        auto it = std::find_if(operations.begin(), operations.end(), [&](const auto& op) {
            return op.id == operation_id;
        });
        if (it == operations.end()) reply["error"] = error("E_NOT_FOUND", "本次游戏会话中没有此操作回执");
        else {
            const bool reload = it->method == "game.reload_checkpoint";
            auto readback = reload ? read_checkpoint_reload(it->id, it->include_slots)
                : game_request("operation.readback", {{"include_slots", it->include_slots}});
            if (reload && readback.contains("result")) {
                auto& observed = readback.at("result");
                checkpoints.observe_reload(it->id, observed);
                if (it->receipt.contains("result") && it->receipt.at("result").value("reloaded", false))
                    observed["reloaded"] = true;
            }
            auto& result = reply["result"];
            result = {{"operation_id", it->id}, {"method", it->method}, {"receipt", it->receipt}, {"current_readback", std::move(readback)}};
            if (reply.dump().size() > max_frame) {
                result["current_readback"] = {{"error", error("E_GAME_STATE", "当前读回与原操作回执合计超过帧长限制")}};
            }
        }
    } else if (method == "road.crossings") {
        if (!contract().supports("road_crossings")) {
            reply["error"] = error("E_GAME_STATE", "当前构建未开放交叉几何读取");
        } else if (params.size() == 1 && params.contains("road_ids")) {
            const auto& ids = params.at("road_ids");
            if (!ids.is_array() || ids.size() < 2 || ids.size() > 1000 ||
                !std::all_of(ids.begin(), ids.end(), [](const json& v){return v.is_string() && !v.get_ref<const std::string&>().empty();}))
                reply["error"] = error("E_BAD_PARAMS", "需要至少两条道路编号");
            else reply.update(game_request(method, params));
        } else if (params.size() == 1 && params.contains("bbox")) {
            const auto& box = params.at("bbox");
            const auto has_coordinate = [&](const char* key){return box.contains(key) && box.at(key).is_number();};
            if (!box.is_object() || box.size() != 4 || !has_coordinate("min_x") || !has_coordinate("min_y") ||
                !has_coordinate("max_x") || !has_coordinate("max_y") ||
                box.at("min_x") > box.at("max_x") || box.at("min_y") > box.at("max_y"))
                reply["error"] = error("E_BAD_PARAMS", "交叉几何范围框无效");
            else reply.update(game_request(method, params));
        } else reply["error"] = error("E_BAD_PARAMS", "请选择道路编号或范围框");
    } else if (method == "road.structure_get") {
        if (!contract().supports("road_structure_get"))
            reply["error"] = error("E_GAME_STATE", "当前构建未开放结构物读取");
        else if (params.size() != 1 || !params.contains("road_id") || !params.at("road_id").is_string() ||
                params.at("road_id").get_ref<const std::string&>().empty())
            reply["error"] = error("E_BAD_PARAMS", "结构物读取参数无效");
        else reply.update(game_request(method, params));
    } else if (method == "road.evaluate" || method == "road.profile_get" || method == "vehicle_trial.get") {
        const bool profile = method == "road.profile_get";
        const bool road = profile || method == "road.evaluate";
        const char* key = road ? "road_id" : "run_id";
        if (!contract().supports(profile ? "road_profile_get" : road ? "road_evaluate" : "vehicle_trial_get"))
            reply["error"] = error("E_GAME_STATE", profile ? "当前构建未开放纵断面读取" : "当前构建未开放此原生评估接口");
        else if (params.size() != params.count(key) || (road && !params.contains(key)) ||
                (params.contains(key) && (!params.at(key).is_string() || params.at(key).get_ref<const std::string&>().empty())))
            reply["error"] = error("E_BAD_PARAMS", profile ? "纵断面读取参数无效" : "评估参数无效");
        else {
            reply.update(game_request(method, params));
            if (road && reply.contains("result")) {
                auto& evaluation = reply.at("result");
                const auto context = evaluation.value("_feedback_context", "");
                evaluation.erase("_feedback_context");
                evaluation["road_version"] = context.empty() ? json(nullptr) :
                    json(ledger.observed_version(context, evaluation.at("road_id"), prefix + std::to_string(id.get<int64_t>())));
                if (!profile) {
                    evaluation["coverage"]["road_version_known"] = !context.empty();
                    for (auto& item : evaluation.at("quantity_items"))
                        if (!item.contains("unit")) item["unit"] = nullptr;
                }
            }
        }
    } else if (method == "traffic.verify") {
        if (!traffic_available()) {
            reply["error"] = error("E_GAME_STATE", "桥接未适配此构建的原生交通读取");
            return reply;
        }
        const auto ids = params.value("road_ids", json::array());
        json query = {{"for_traffic", true}};
        if (!ids.empty()) query["road_ids"] = ids;
        if (params.contains("lane_routes")) {
            if (!valid_lane_routes(params.at("lane_routes"))) {
                reply["error"] = error("E_BAD_PARAMS", "车道寻路参数无效，最多 32 组起终车道");
                return reply;
            }
            query["lane_routes"] = params.at("lane_routes");
        }
        const auto captured = game_request("road.capture", query);
        if (captured.contains("error")) reply["error"] = captured.at("error");
        else {
            try {
                const auto& capture = captured.at("result");
                if (!capture.contains("runtime") || !capture.at("runtime").is_object()) {
                    reply["error"] = error("E_GAME_STATE", "原生交通读取未就绪");
                    return reply;
                }
                auto result = inspect_saved_lane_links(capture.at("roads"), ids);
                auto runtime = capture.at("runtime");
                if (runtime.contains("stuck_vehicles")) {
                    result["stuck_vehicles"] = runtime.at("stuck_vehicles");
                    runtime.erase("stuck_vehicles");
                }
                // The Lua bridge omits object fields whose JSON value is null.
                if (runtime.contains("lane_routes")) {
                    for (auto& route : runtime["lane_routes"]) {
                        for (const auto* key : {"from_graph_lane", "to_graph_lane", "reachable"}) {
                            if (!route.contains(key)) route[key] = nullptr;
                        }
                    }
                }
                result["runtime"] = std::move(runtime);
                reply["result"] = std::move(result);
            } catch (const std::exception& e) {
                reply["error"] = error("E_GAME_STATE", e.what());
            }
        }
    } else if (method == "road.get" || method == "road.list" || (method == "camera.focus" && params.contains("road_id"))) {
        try { reply.update(with_roads(method, params)); }
        catch (const std::invalid_argument& e) { reply["error"] = error("E_BAD_PARAMS", e.what()); }
        catch (const std::runtime_error& e) { reply["error"] = error("E_GAME_STATE", e.what()); }
    } else if (method == "game.status" || method.rfind("camera.", 0) == 0 || method == "view.screenshot" ||
        method == "terrain.sample" || method == "cross_section.templates" || method == "cross_section.get") {
        const auto from_game = game_request(method, params);
        if (from_game.contains("result")) {
            reply["result"] = from_game.at("result");
            if (method == "game.status") {
                reply["result"]["game_build"] = build;
                reply["result"]["product_version"] = ALIGNMENT_PRODUCT_VERSION;
                reply["result"].update(contract().status(allow_write, reply["result"].at("level").get<std::string>(), traffic_available()));
                reply["result"]["coordinate_system"] = "UE_LEFT_HANDED_Z_UP_METERS";
                reply["result"]["available_save_slots"] = nullptr;
                if (contract().supports_level(reply["result"].at("level").get<std::string>())) {
                    const auto slots = game_request("operation.readback", {{"include_slots", "only"}});
                    if (slots.contains("result") && slots.at("result").at("level") == reply["result"].at("level"))
                        reply["result"]["available_save_slots"] = slots.at("result").at("available_save_slots");
                }
            }
        } else reply["error"] = from_game.at("error");
    } else if (const char* feature = write_feature(method)) {
        const bool dry = params.value("dry_run", false);
        const auto sequence = id.get<int64_t>();
        if (!dry && sequence <= last_write) {
            reply["error"] = error("E_BAD_PARAMS", "写入序号已使用，请查询原操作回执");
            return reply;
        }
        if (!dry) last_write = sequence;
        const auto denied = contract().write_error(feature, allow_write);
        json receipt;
        if (!denied.is_null()) receipt["error"] = denied;
        else if (params.contains("backup") && (method == "game.save" ||
                (params["backup"] != "none" && params["backup"] != "slot")))
            receipt["error"] = error("E_BAD_PARAMS", "未知备份方式");
        else {
            try {
                if (method == "game.reload_checkpoint") {
                    receipt = checkpoints.reload(params, prefix + std::to_string(sequence),
                        [&](const json& trusted) { return game_request(method, trusted, true); },
                        [](const std::string& previous) { return read_checkpoint_reload(previous, false); });
                } else if (method == "game.save" && !dry) {
                    auto save = params;
                    save["capture_checkpoint"] = contract().supports("game_reload_checkpoint");
                    receipt = game_request(method, save, true);
                } else receipt = native_edit(method, params);
            }
            catch (const json::exception&) { receipt["error"] = error("E_BAD_PARAMS", "桥接请求格式无效"); }
            catch (const std::invalid_argument& e) { receipt["error"] = error("E_BAD_PARAMS", e.what()); }
            catch (const std::runtime_error& e) { receipt["error"] = error("E_GAME_STATE", e.what()); }
        }
        if (!dry) {
            const auto operation_id = prefix + std::to_string(sequence);
            auto register_checkpoint = [&](json& body) {
                if (!body.contains("_checkpoint")) {
                    if (body.contains("checkpoint")) body["checkpoint"]["checkpoint_id"] = nullptr;
                    return;
                }
                auto snapshot = std::move(body.at("_checkpoint"));
                body.erase("_checkpoint");
                const auto context = snapshot.at("context").get<std::string>();
                const auto replaced = checkpoints.add(operation_id, std::move(snapshot));
                if (!replaced.empty()) ledger.forget_checkpoint(replaced);
                ledger.save_checkpoint(operation_id, context);
                body["checkpoint"] = {{"available", true}, {"checkpoint_id", operation_id}, {"reason", nullptr}};
            };
            std::string verified_reload_id;
            // Ledger normalization consumes _observations. Preserve the
            // verified origin privately for recovery after a native timeout.
            const json* body = nullptr;
            if (receipt.contains("result")) body = &receipt.at("result");
            else if (receipt.at("error").contains("data")) body = &receipt.at("error").at("data");
            if (body && body->contains("_observations")) {
                const auto& observation = body->at("_observations");
                if (observation.contains("checkpoint_origin") && observation.at("checkpoint_origin").is_object())
                    verified_reload_id = observation.at("checkpoint_origin").value("reload_id", "");
            }
            if (receipt.contains("result")) {
                auto& result = receipt.at("result");
                register_checkpoint(result);
                if (method == "game.reload_checkpoint" && result.value("topology", "") == "verified") {
                    const auto context = result.at("world").get<std::string>() + "/" + result.at("editor").get<std::string>();
                    ledger.restore_checkpoint(context, {{"save_id",params.at("save_operation_id")},{"reload_id",operation_id}});
                }
                ledger.record_success(result,operation_id,method,params);
            } else {
                auto& failure = receipt.at("error");
                auto& data = failure["data"];
                data["operation_id"] = operation_id;
                register_checkpoint(data);
                if (method == "game.reload_checkpoint" && data.value("reloaded", false))
                    checkpoints.observe_reload(operation_id, data);
                if (data.contains("_observations") && data.value("effect","") == "partial") {
                    data["game_messages"] = data.value("messages",json::array());
                    ledger.record(data,operation_id,method,params);
                    data.erase("game_messages");
                } else if (!data.contains("effect") && (failure.at("code") == "E_TIMEOUT" || failure.at("code") == "E_GAME_STATE" ||
                    failure.at("code") == "E_INTERNAL" || (data.value("submitted", false) &&
                    failure.at("code") != "E_NOT_APPLIED" && failure.at("code") != "E_GAME_REJECTED")))
                    data["effect"] = "unknown";
            }
            const bool include_slots = method == "game.save" || method == "game.reload_checkpoint" || params.value("backup", json(nullptr)) == "slot";
            bridge::Operation operation{operation_id, method, include_slots, std::move(receipt), std::move(verified_reload_id)};
            checkpoints.observe_edit(operation);
            if (operation.receipt.contains("error")) {
                auto& data = operation.receipt.at("error")["data"];
                if (data.value("recovery_required", false))
                    data["recovery"] = {{"save_operation_ids", checkpoints.recovery_ids()}};
            }
            // Reserve a small envelope for operation.get, including a readback error
            // when a large snapshot cannot travel alongside the original receipt.
            reply.update(operation.receipt);
            if (reply.dump().size() > max_frame - 1024) {
                reply = json::parse(bridge::response_frame(std::move(reply), max_frame - 1024));
                operation.receipt = reply.contains("result") ? json{{"result", reply.at("result")}} : json{{"error", reply.at("error")}};
            }
            operations.push_back(std::move(operation));
            if (operations.size() > 64) operations.pop_front();
            return reply;
        }
        if (receipt.contains("error") && receipt.at("error").contains("data")) {
            auto& data = receipt.at("error").at("data");
            if (data.is_object() && data.value("recovery_required", false))
                data["recovery"] = {{"save_operation_ids", checkpoints.recovery_ids()}};
        }
        reply.update(receipt);
    } else reply["error"] = error("E_GAME_STATE", "桥接未适配该操作");
    return reply;
}

bool write_frame(HANDLE pipe, std::string response) {
    if (response.size() > max_frame) return false;
    response.push_back('\n');
    DWORD sent = 0;
    return WriteFile(pipe, response.data(), static_cast<DWORD>(response.size()), &sent, nullptr) &&
        sent == response.size();
}

void serve(HANDLE pipe) {
    bool hello = false;
    const auto prefix = new_operation_prefix();
    int64_t last_write = -1;
    std::string frame;
    char buffer[8192];
    DWORD size = 0;
    while (ReadFile(pipe, buffer, sizeof buffer, &size, nullptr) && size != 0) {
        for (DWORD i = 0; i < size; ++i) {
            if (buffer[i] != '\n') {
                if (frame.size() >= max_frame) return;
                frame.push_back(buffer[i]);
                continue;
            }
            const auto request = json::parse(frame, nullptr, false);
            frame.clear();
            if (!request.is_object()) return;
            json reply;
            try { reply = route(request, hello, prefix, last_write); }
            catch (const json::exception&) {
                reply = {{"jsonrpc", "2.0"}, {"id", request.value("id", json(nullptr))},
                    {"error", error("E_BAD_PARAMS", "桥接请求格式无效")}};
            }
            if (!write_frame(pipe, bridge::response_frame(std::move(reply)))) return;
        }
    }
}

void run() noexcept {
    try {
        const auto settings = directory / L"config.json";
        std::ifstream config_file(settings);
        const auto config = config_file ? json::parse(config_file) : json::object();
        if (!config.value("enabled", true)) { log("Bridge disabled"); return; }
        allow_write = config.value("allow_write", false);
        build = read_build();
        const auto& selected = contract();
        if (selected.supports("traffic_verify") && !traffic_available()) log("Traffic ABI check failed");
        PSECURITY_DESCRIPTOR descriptor = current_user_descriptor();
        if (!descriptor) throw std::runtime_error("Cannot restrict named pipe to current user");
        SECURITY_ATTRIBUTES security{sizeof(SECURITY_ATTRIBUTES), descriptor, FALSE};
        Handle pipe(CreateNamedPipeW(pipe_name, PIPE_ACCESS_DUPLEX | FILE_FLAG_FIRST_PIPE_INSTANCE,
            PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS, 1,
            65536, 65536, 0, &security));
        LocalFree(descriptor);
        if (!pipe.valid()) throw std::runtime_error("Cannot bind local bridge pipe: " + std::to_string(GetLastError()));
        log("AlignmentBridge " ALIGNMENT_PRODUCT_VERSION " started for " + build + " SHA-256=" + selected.sha256 +
            (selected.hit ? " (contract hit)" : " (unknown executable)"));
        while (true) {
            if (!ConnectNamedPipe(pipe.get(), nullptr) && GetLastError() != ERROR_PIPE_CONNECTED)
                throw std::runtime_error("ConnectNamedPipe failed");
            serve(pipe.get());
            DisconnectNamedPipe(pipe.get());
        }
    } catch (const std::exception& e) { log(e.what()); }
}

// These short Lua C functions are called only from UE4SS's serialized Lua execution path.
// The server thread never accesses Lua state or Unreal objects.
int start(lua_State*) {
    if (!started.exchange(true)) {
        try {
            directory = module_path(module_handle).parent_path();
            // Keep the DLL resident while the process owns the pipe worker.
            HMODULE pinned = nullptr;
            if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                    reinterpret_cast<LPCWSTR>(module_handle), &pinned)) {
                log("Cannot pin native module");
                return 0;
            }
            std::thread(run).detach();
        } catch (const std::exception& e) { log(e.what()); }
    }
    return 0;
}

int take(lua_State* state) {
    std::string request;
    {
        std::lock_guard<std::mutex> lock(job_mutex);
        if (job.request.empty() || job.claimed) return 0;
        job.claimed = true;
        request = job.request;
    }
    lua_pushlstring(state, request.data(), request.size());
    return 1;
}

int finish(lua_State* state) {
    int ok = 0;
    const auto generation = lua_tointegerx(state, 1, &ok);
    size_t count = 0;
    const char* response = lua_tolstring(state, 2, &count);
    // This is an in-process Lua value. Budget the serialized pipe envelope
    // after routing, when its id and any native-added fields are known.
    if (!ok || !response || count == 0) return 0;
    {
        std::lock_guard<std::mutex> lock(job_mutex);
        if (generation != job.generation || job.request.empty()) return 0;
        job.response.assign(response, count);
    }
    completed.notify_one();
    return 0;
}
}

// Explicit exports used by package.loadlib. Lua 5.4.7 sources match the pinned UE4SS release.
extern "C" __declspec(dllexport) int alignment_start(lua_State* state) { return start(state); }
extern "C" __declspec(dllexport) int alignment_take(lua_State* state) { return take(state); }
extern "C" __declspec(dllexport) int alignment_job_active(lua_State* state) {
    const auto generation = lua_tointeger(state, 1);
    bool active;
    {
        std::lock_guard<std::mutex> lock(job_mutex);
        active = generation == job.generation && !job.request.empty() && job.claimed;
    }
    lua_pushboolean(state, active);
    return 1;
}
extern "C" __declspec(dllexport) int alignment_finish(lua_State* state) { return finish(state); }
extern "C" __declspec(dllexport) int alignment_to_m(lua_State* state) {
    lua_pushnumber(state, roadkit::coords::to_metres(lua_tonumber(state, 1)));
    return 1;
}
extern "C" __declspec(dllexport) int alignment_trial_token(lua_State* state) {
    try {
        auto token = new_operation_prefix();
        token.replace(0, 3, "trial-");
        token.pop_back();
        lua_pushlstring(state, token.data(), token.size());
        return 1;
    } catch (const std::exception&) {
        return luaL_error(state, "Cannot allocate trial token");
    }
}
extern "C" __declspec(dllexport) int alignment_level_supported(lua_State* state) {
    size_t size = 0;
    const auto* level = lua_tolstring(state, 1, &size);
    lua_pushboolean(state, level && contract().supports_level(std::string(level, size)));
    return 1;
}
extern "C" __declspec(dllexport) int alignment_direct_connect_candidate(lua_State* state) {
    const auto& build_contract = contract();
    if (!build_contract.supports("road_connect")) return 0;
    const bridge::DirectConnectComponent component{
        static_cast<std::uintptr_t>(luaL_checkinteger(state, 1)),
        static_cast<std::uintptr_t>(luaL_checkinteger(state, 2)),
        static_cast<std::uintptr_t>(luaL_checkinteger(state, 3)),
    };
    const bridge::DirectConnectEndpoint source{
        static_cast<std::int32_t>(luaL_checkinteger(state, 4)), lua_toboolean(state, 5) != 0,
    };
    const bridge::DirectConnectEndpoint target{
        static_cast<std::int32_t>(luaL_checkinteger(state, 6)), lua_toboolean(state, 7) != 0,
    };
    const auto candidate = bridge::read_direct_connect_candidate(build_contract.sha256, component, source, target);
    if (!candidate) return 0;
    lua_pushinteger(state, static_cast<lua_Integer>(candidate->widget));
    return 1;
}
extern "C" __declspec(dllexport) int alignment_traffic_runtime(lua_State* state) {
    try {
        if (!traffic_available()) return 0;
        auto routes = json::array();
        if (!lua_isnoneornil(state, 1)) {
            std::size_t size = 0;
            const auto* data = lua_tolstring(state, 1, &size);
            if (!data || size > 16384) return 0;
            routes = json::parse(data, data + size);
            if (!valid_lane_routes(routes)) return 0;
        }
        const auto result = read_runtime_traffic(routes, contract().sha256);
        if (result.is_null()) return 0;
        const auto encoded = result.dump();
        lua_pushlstring(state, encoded.data(), encoded.size());
        return 1;
    } catch (const std::exception& e) {
        log(std::string("native traffic capture unavailable: ") + e.what());
        return 0;
    }
}
extern "C" __declspec(dllexport) int alignment_to_cm(lua_State* state) {
    lua_pushnumber(state, roadkit::coords::to_centimetres(lua_tonumber(state, 1)));
    return 1;
}
extern "C" __declspec(dllexport) int alignment_clock_ms(lua_State* state) {
    lua_pushinteger(state, static_cast<lua_Integer>(GetTickCount64()));
    return 1;
}
extern "C" __declspec(dllexport) int alignment_is_foreground(lua_State* state) {
    DWORD pid = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &pid);
    lua_pushboolean(state, pid == GetCurrentProcessId());
    return 1;
}
extern "C" __declspec(dllexport) int alignment_game_pointer(lua_State* state) {
    const auto action = luaL_checkinteger(state, 1);
    const auto x = luaL_checkinteger(state, 2);
    const auto y = luaL_checkinteger(state, 3);
    const auto width = luaL_checkinteger(state, 4);
    const auto height = luaL_checkinteger(state, 5);
    const HWND window = action == 2
        ? reinterpret_cast<HWND>(static_cast<intptr_t>(lua_tointeger(state, 6)))
        : GetForegroundWindow();
    DWORD pid = 0;
    RECT rect{};
    GetWindowThreadProcessId(window, &pid);
    if (pid != GetCurrentProcessId() || !GetClientRect(window, &rect) || action < 0 || action > 2 ||
        x < 0 || y < 0 || x > 32767 || y > 32767 ||
        (action != 2 && (width != rect.right || height != rect.bottom || x >= width || y >= height))) {
        lua_pushnil(state);
        return 1;
    }
    const LPARAM client_point = MAKELPARAM(static_cast<short>(x), static_cast<short>(y));
    if (action != 2) {
        POINT screen{static_cast<LONG>(x), static_cast<LONG>(y)};
        if (!ClientToScreen(window, &screen) || GetAncestor(WindowFromPoint(screen), GA_ROOT) != window ||
            GetForegroundWindow() != window || !SetCursorPos(screen.x, screen.y)) {
            lua_pushnil(state);
            return 1;
        }
    }
    const UINT message = action == 0 ? WM_MOUSEMOVE : action == 1 ? WM_LBUTTONDOWN : WM_LBUTTONUP;
    if (!PostMessageW(window, message, action == 1 ? MK_LBUTTON : 0, client_point)) lua_pushnil(state);
    else lua_pushinteger(state, static_cast<lua_Integer>(reinterpret_cast<intptr_t>(window)));
    return 1;
}
extern "C" __declspec(dllexport) int alignment_view_delta(lua_State* state) {
    const auto v = roadkit::coords::view_delta({lua_tonumber(state, 1), lua_tonumber(state, 2), lua_tonumber(state, 3)},
        lua_tonumber(state, 4), lua_tonumber(state, 5));
    lua_pushnumber(state, v.x);
    lua_pushnumber(state, v.y);
    lua_pushnumber(state, v.z);
    return 3;
}

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) module_handle = instance;
    return TRUE;
}
