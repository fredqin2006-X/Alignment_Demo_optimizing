#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <sddl.h>
#include <wincrypt.h>
#include "lua.hpp"
#include "json.hpp"
#include "roadkit/coords.hpp"
#include "road_read.hpp"
#include "traffic_read.hpp"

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
constexpr DWORD max_frame = 4 * 1024 * 1024;
constexpr auto pipe_name = LR"(\\.\pipe\alignment-bridge-v1)";
constexpr auto verified_build = "5.8.4-58902052";
constexpr auto verified_exe_sha256 = "88f4b97770fdda3aa11859eb2d37fa1b301c2902a153ed147dae527c3b797402";
constexpr auto features = {"game_status", "camera_get", "camera_set", "camera_move", "camera_orbit",
    "camera_zoom", "camera_focus", "view_screenshot", "standards_get", "road_list", "road_get", "road_validate",
    "terrain_sample", "cross_section_templates", "traffic_verify"};

HMODULE module_handle;
std::atomic<bool> started{false};
std::filesystem::path directory;
std::string build;
bool allow_write = false;
bool executable_verified = false;
json rule_data;
std::optional<roadkit::Standards> standards;

bool writable() {
    return allow_write && executable_verified;
}

json capabilities() {
    auto result = json(features);
    if (writable()) {
        for (const auto* feature : {"road_create", "road_diverge", "road_lane_drop", "road_set_cross_section", "road_delete",
                "edit_undo", "game_save"})
            result.push_back(feature);
    }
    return result;
}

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

bool matches_verified_executable() {
    std::ifstream file(module_path(nullptr), std::ios::binary);
    if (!file) return false;
    HCRYPTPROV provider{};
    if (!CryptAcquireContextW(&provider, nullptr, MS_ENH_RSA_AES_PROV_W, PROV_RSA_AES, CRYPT_VERIFYCONTEXT))
        return false;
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
    if (!ok) return false;
    constexpr auto hex = "0123456789abcdef";
    std::string checksum;
    for (const auto byte : digest) {
        checksum.push_back(hex[byte >> 4]);
        checksum.push_back(hex[byte & 15]);
    }
    return checksum == verified_exe_sha256;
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
        job.request = json{{"generation", generation}, {"method", method}, {"params", params}, {"build", build}}.dump();
    }
    std::unique_lock<std::mutex> lock(job_mutex);
    const auto timeout = !edit ? 4500ms : (method == "edit.undo" || method == "road.lane_drop") ? 50000ms : 24000ms;
    if (!completed.wait_for(lock, timeout, [&]{ return !job.response.empty(); })) {
        job.request.clear();
        return {{"error", error("E_TIMEOUT", "游戏线程未在时限内响应")}};
    }
    auto response = std::move(job.response);
    job.request.clear();
    return json::parse(response);
}

json point_payload(roadkit::Vec3 p) { return {{"x", p.x}, {"y", p.y}, {"z", p.z}}; }
json preview(const std::string& method, const json& params, const RoadSnapshot* road);

json native_taper_request(const std::string& method, const RoadSnapshot& road, json options,
                          json native_params, bool dry_run) {
    const auto* rule = standards->find("LD-TAPER", road.context);
    if (!rule || !rule->verified || !rule->limits.contains("max_rate_denominator"))
        return {{"error", error("E_BAD_PARAMS", "找不到该道路等级和速度的已核实渐变率")}};
    if (options.value("shape", "SCurve") != "SCurve")
        return {{"error", error("E_BAD_PARAMS", "原生连接段采用 S 形渐变")}};
    options["max_rate_denominator"] = rule->limits.at("max_rate_denominator");
    native_params["taper"] = std::move(options);
    native_params["dry_run"] = dry_run;
    return game_request(method, native_params, !dry_run);
}

json native_edit(const std::string& method, const json& params) {
    using namespace roadkit;
    if (method == "game.save") return game_request(method, json::object(), true);
    if (method == "edit.undo") return game_request(method, params, !params.value("dry_run", false));
    if (method == "road.create") {
        const auto& profile = params.at("cross_section");
        if (!profile.is_string()) return {{"error", error("E_BAD_PARAMS", "原生建路需要游戏模板 key")}};
        const auto& points = params.at("control_points");
        if (points.size() < 2 || points.size() > 12 || polyline_length(read_points(points)) <= 0)
            return {{"error", error("E_BAD_PARAMS", "原生建路需要 2 至 12 个有效控制点")}};
        const auto klass = params.at("road_class").get<std::string>();
        if (klass != "Expressway" && klass != "Class1") return {{"error", error("E_BAD_PARAMS", "不支持该道路等级")}};
        const auto review = preview(method, params, nullptr);
        if (review.contains("error")) return review;
        const auto& violations = review.at("result").at("violations");
        for (const auto& issue : violations) {
            if (issue.at("verified") == true && !issue.at("actual").is_null()) {
                auto rejection = error("E_STANDARD_VIOLATION", "建路控制点违反已核实的规范");
                rejection["data"] = review.at("result");
                return {{"error", std::move(rejection)}};
            }
        }
        json native_params = {{"template_key", profile}, {"native_class", klass == "Expressway" ? 0 : 1},
            {"design_speed_kmh", params.at("design_speed_kmh")}, {"points", points}};
        const bool extend = params.contains("extend_road_id");
        if (extend || params.value("elevation_mode", "Terrain") == "LinearProfile") {
            RoadContext context;
            context.road_class = klass == "Expressway" ? RoadClass::Expressway : RoadClass::Class1;
            context.design_speed_kmh = params.at("design_speed_kmh");
            const auto* rule = standards->find("GRADE-MAX", context);
            if (!rule || !rule->verified || !rule->limits.contains("max_grade_pct"))
                return {{"error", error("E_BAD_PARAMS", "直线纵坡或接续需要该等级和设计速度有已核实的纵坡上限")}};
            native_params["max_grade_pct"] = rule->limits.at("max_grade_pct");
        }
        if (extend) native_params["extend_road_id"] = params.at("extend_road_id");
        return game_request(method, native_params, true);
    }
    if (method == "road.lane_drop" && !params.contains("connector_road_id") && !params.value("split_existing", false))
        return {{"error", error("E_GAME_STATE", "原生缩减需要现有连接段，任意里程可进行规划")}};
    const auto capture = game_request("road.capture", {{"road_id", params.at("road_id")}});
    if (capture.contains("error")) return capture;
    const auto& roads = capture.at("result").at("roads");
    if (roads.size() != 1) return {{"error", error("E_NOT_FOUND", "当前关卡未找到唯一的主线道路")}};
    const auto road = read_road(roads.at(0));
    const int id = std::stoi(road.id);
    if (method == "road.delete") {
        const bool dry_run = params.value("dry_run", false);
        return game_request(method, {{"parent", id}, {"dry_run", dry_run}}, !dry_run);
    }
    if (method == "road.lane_drop") {
        if (road.template_key != "EXPWY_3L_SR_34.5m_120" || road.context.design_speed_kmh != 120 ||
            road.context.road_class != RoadClass::Expressway || params.value("dropped_lane_id", "-3") != "-3")
            return {{"error", error("E_BAD_PARAMS", "原生缩减支持 120 km/h 单向三车道的最外侧车道 -3")}};
        const auto station = params.at("s_start_m").get<double>();
        const bool split = params.value("split_existing", false);
        if (split && params.contains("connector_road_id"))
            return {{"error", error("E_BAD_PARAMS", "自动分段和既有连接段为独立入口")}};
        if (!split && std::abs(station - road.context.length_m) > 0.01)
            return {{"error", error("E_BAD_PARAMS", "缩减起点须为上游道路末端，即指定连接段的起点")}};
        json transition = {{"shape", params.value("shape", "SCurve")}, {"upstream", id}, {"upstream_station_m", station}};
        json native_params = {{"template_key", split ? "EXPWY_3L_SR_34.5m_120" : "EXPWY_2L_SR"},
                              {"native_class", 0}, {"design_speed_kmh", 120}};
        if (split) {
            const auto* rule = standards->find("GRADE-MAX", road.context);
            if (!rule || !rule->verified || !rule->limits.contains("max_grade_pct"))
                return {{"error", error("E_BAD_PARAMS", "原生分段需要已核实的纵坡上限")}};
            transition["split_existing"] = true;
            native_params["max_grade_pct"] = rule->limits.at("max_grade_pct");
        } else transition["connector_road_id"] = params.at("connector_road_id");
        if (params.contains("taper_length_m")) transition["taper_length_m"] = params.at("taper_length_m");
        return native_taper_request(method, road, std::move(transition), std::move(native_params), params.value("dry_run", false));
    }
    if (method == "road.set_cross_section") {
        if (params.at("s_start_m") != 0 ||
            (params.contains("s_end_m") && std::abs(params.at("s_end_m").get<double>() - road.context.length_m) > 0.01) ||
            !params.at("cross_section").is_string()) {
            return {{"error", error("E_BAD_PARAMS", "原生提交要求指定目标道路的全长和游戏模板编号")}};
        }
        json native_params = {{"parent", id}, {"template_key", params.at("cross_section")},
            {"native_class", road.context.road_class == RoadClass::Expressway ? 0 : 1},
            {"design_speed_kmh", road.context.design_speed_kmh}};
        const auto transition = params.value("transition", json::object());
        const bool dry_run = params.value("dry_run", false);
        if (transition.contains("connector_road_id"))
            return native_taper_request(method, road, transition, std::move(native_params), dry_run);
        return game_request(method, native_params, !dry_run);
    }
    const double s = params.at("s_nose_m");
    if (!std::isfinite(s) || s < 1 || s > road.context.length_m - 1 ||
        params.value("side", "Right") != "Right" || params.value("exit_form", "Direct") != "Direct" ||
        params.at("n_ramp") != 1) return {{"error", error("E_BAD_PARAMS", "支持有效里程上的右侧单车道直接式出口")}};
    const auto section = std::find_if(road.context.sections.begin(), road.context.sections.end(), [&](const auto& row) {
        return row.s_start_m <= s && s < row.s_end_m;
    });
    int lanes = 0;
    double offset = 0, lane_center = 0;
    if (section != road.context.sections.end()) {
        for (const auto& lane : section->xs.right) {
            if (is_travel_lane(lane.type)) {
                ++lanes;
                lane_center = offset + lane.width_m / 2;
            }
            offset += lane.width_m;
        }
    }
    if (params.at("n_before") != lanes || params.at("n_main_after") != lanes)
        return {{"error", error("E_BAD_PARAMS", "该原生出口保留主线车道数，暂不能在同一鼻端缩减")}};
    const auto a = road.location(s - 1), b = road.location(s + 1);
    auto start = road.location(s);
    const double length = std::hypot(b.x - a.x, b.y - a.y);
    if (length <= 0) return {{"error", error("E_NATIVE_REJECTED", "无法确定主线走向")}};
    start.x -= lane_center * (b.y - a.y) / length;
    start.y += lane_center * (b.x - a.x) / length;
    auto points = params.at("ramp_control_points");
    if (points.size() != 2) return {{"error", error("E_BAD_PARAMS", "原生出口需要鼻端提示点和一个终点")}};
    points.at(0) = point_payload(start);
    const auto geometry = read_points(points);
    const auto& end = geometry.back();
    if ((b.x - a.x) * (end.y - start.y) - (b.y - a.y) * (end.x - start.x) <= 0 ||
        (b.x - a.x) * (end.x - start.x) + (b.y - a.y) * (end.y - start.y) <= 0)
        return {{"error", error("E_BAD_PARAMS", "匝道终点须在出发点的下游右侧")}};
    return game_request(method, {{"parent", id}, {"points", points}, {"native_class", 5},
        {"design_speed_kmh", params.at("ramp_design_speed_kmh")}, {"template_key", ""}}, true);
}

std::optional<double> number_if_present(const json& params, const char* key) {
    if (!params.contains(key)) return {};
    const auto number = params.at(key).get<double>();
    if (!std::isfinite(number)) throw std::invalid_argument("数值超出范围");
    return number;
}

RoadSnapshot snapshot(const json& record) {
    auto road = read_road(record);
    if (record.contains("game_limits"))
        for (const auto& [name, value] : record.at("game_limits").items())
            road.context.game_limits.emplace(name, value.get<double>());
    return road;
}

json preview(const std::string& method, const json& params, const RoadSnapshot* road) {
    using namespace roadkit;
    if (method == "road.create") {
        RoadPlan plan;
        const auto points = read_points(params.at("control_points"));
        const auto elevation_mode = params.value("elevation_mode", "Terrain");
        if (elevation_mode != "Terrain" && elevation_mode != "LinearProfile")
            return {{"error", error("E_BAD_PARAMS", "未知高程模式")}};
        if (elevation_mode == "LinearProfile" && points.size() != 2)
            return {{"error", error("E_BAD_PARAMS", "指定直线纵坡需要恰好两个控制点")}};
        if (params.contains("extend_road_id") && (points.size() != 2 || elevation_mode != "Terrain"))
            return {{"error", error("E_BAD_PARAMS", "既有直路接续需要两个控制点和 Terrain 高程模式")}};
        RoadContext context;
        context.design_speed_kmh = params.at("design_speed_kmh");
        const auto klass = params.at("road_class").get<std::string>();
        if (klass == "Expressway") context.road_class = RoadClass::Expressway;
        else if (klass == "Class1") context.road_class = RoadClass::Class1;
        else return {{"error", error("E_BAD_PARAMS", "道路等级不在当前范围")}};
        context.length_m = polyline_length(points);
        if (context.length_m <= 0) return {{"error", error("E_BAD_PARAMS", "控制点连续重合或道路长度无效")}};
        const auto& profile = params.at("cross_section");
        if (profile.is_object()) {
            const auto xs = read_cross_section(profile);
            context.full_carriageway = true;
            plan.sections.push_back({0, context.length_m, xs});
        } else {
            plan.violations.push_back({"PLAN-TEMPLATE", "", "需要解析原生横断面模板", {}, {}, false});
        }
        double grade = 0;
        for (std::size_t i = 1; i < points.size(); ++i) {
            const auto& a = points.at(i - 1);
            const auto& b = points.at(i);
            const double horizontal = std::hypot(b.x - a.x, b.y - a.y);
            if (horizontal <= 0)
                return {{"error", error("E_BAD_PARAMS", "相邻控制点的平面位置必须不同")}};
            grade = std::max(grade, std::abs(b.z - a.z) * 100 / horizontal);
        }
        context.grade_pct = grade;
        plan.violations.push_back({"PLAN-NATIVE-GEOMETRY", "", "待核对原生平纵线形、视距及提交条件", {}, {}, false});
        plan.violations = validate(context, plan, *standards);
        return {{"result", plan_payload(plan)}};
    }
    if (!road) return {{"error", error("E_NOT_FOUND", "当前关卡未找到道路")}};
    const auto shape = [](const json& data) {
        const auto name = data.value("shape", "Linear");
        if (name == "Linear") return TaperShape::Linear;
        if (name == "SCurve") return TaperShape::SCurve;
        throw std::invalid_argument("未知渐变形状");
    };
    RoadPlan plan;
    if (method == "road.lane_drop") {
        const LaneDropSpec spec{params.at("s_start_m"), params.value("dropped_lane_id", ""), shape(params),
            number_if_present(params, "taper_length_m")};
        plan = plan_lane_drop(road->context, spec, *standards);
    } else if (method == "road.diverge") {
        DivergeSpec spec;
        spec.s_nose_m = params.at("s_nose_m");
        spec.n_before = params.at("n_before");
        spec.n_main_after = params.at("n_main_after");
        spec.n_ramp = params.at("n_ramp");
        spec.side = params.value("side", "Right") == "Right" ? Side::Right : Side::Left;
        spec.exit_form = params.value("exit_form", "Direct") == "Direct" ? ExitForm::Direct : ExitForm::Parallel;
        spec.ramp_design_speed_kmh = params.at("ramp_design_speed_kmh");
        spec.ramp_control_points = read_points(params.at("ramp_control_points"));
        plan = plan_diverge(road->context, spec, *standards);
    } else if (method == "road.set_cross_section") {
        const auto& profile = params.at("cross_section");
        if (profile.is_string() && profile != road->template_key)
            return {{"error", error("E_GAME_STATE", "目标模板尚未通过原生解析")}};
        const auto& transition = params.at("transition");
        const CrossSectionSpec spec{params.at("s_start_m"), number_if_present(params, "s_end_m"),
            profile.is_object() ? read_cross_section(profile) : road->context.sections.front().xs,
            shape(transition), number_if_present(transition, "taper_length_m")};
        plan = plan_cross_section(road->context, spec, *standards);
    }
    return {{"result", plan_payload(plan)}};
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
            const auto road = snapshot(record);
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
    if (roads.size() != 1) return {{"error", error("E_NATIVE_REJECTED", "原生道路编号重复")}};
    const auto road = snapshot(roads.at(0));
    if (method == "road.get") return {{"result", road.detail()}};
    if (method == "camera.focus") {
        const auto point = road.location(params.at("station_m"));
        json focus = {{"point", {{"x", point.x}, {"y", point.y}, {"z", point.z}}}};
        if (params.contains("arm_length_m")) focus["arm_length_m"] = params.at("arm_length_m");
        return game_request(method, focus);
    }
    return preview(method, params, &road);
}

json route(const json& request, bool& hello) {
    const auto id = request.value("id", json(nullptr));
    json reply = {{"jsonrpc", "2.0"}, {"id", id}};
    const auto method = request.value("method", std::string{});
    const auto params = request.value("params", json::object());
    if (request.value("jsonrpc", "") != "2.0" || !id.is_number_integer() || !params.is_object()) {
        reply["error"] = error("E_BAD_PARAMS", "请求格式无效");
    } else if (method == "bridge.hello" && !hello && params.value("protocol_version", 0) == 1) {
        hello = true;
        reply["result"] = {{"protocol_version", 1}, {"bridge_version", "0.1.0"}, {"game_build", build}, {"capabilities", capabilities()}};
    } else if (!hello || method == "bridge.hello") {
        reply["error"] = error("E_BAD_PARAMS", "握手无效");
    } else if (method == "standards.get") {
        json matches = json::array();
        const auto klass = params.value("road_class", "");
        const auto speed = params.value("design_speed_kmh", 0);
        for (const auto& rule : rule_data.at("rules")) {
            const auto& scope = rule.at("applies");
            const auto& classes = scope.at("road_class");
            const auto& speeds = scope.at("design_speed_kmh");
            if (std::find(classes.begin(), classes.end(), klass) != classes.end() &&
                std::find(speeds.begin(), speeds.end(), speed) != speeds.end()) matches.push_back(rule);
        }
        if (matches.empty()) reply["error"] = error("E_BAD_PARAMS", "没有适用的道路等级与设计速度");
        else reply["result"] = {{"rules", std::move(matches)}};
    } else if (method == "traffic.verify") {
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
                auto result = inspect_saved_lane_links(capture.at("roads"), ids);
                if (capture.contains("runtime")) {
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
                }
                reply["result"] = std::move(result);
            } catch (const std::exception& e) {
                reply["error"] = error("E_NATIVE_REJECTED", e.what());
            }
        }
    } else if (method == "road.get" || method == "road.list" || (method == "camera.focus" && params.contains("road_id")) ||
        method == "road.validate" || (params.value("dry_run", false) && (method == "road.create" ||
            (method == "road.lane_drop" && !params.contains("connector_road_id") && !params.value("split_existing", false)) ||
            method == "road.diverge" || (method == "road.set_cross_section" &&
                !params.value("transition", json::object()).contains("connector_road_id"))))) {
        const auto operation = method == "road.validate" ? params.value("operation", "") : method;
        const auto source = operation == "road_create" ? "road.create" :
            operation == "road_lane_drop" ? "road.lane_drop" :
            operation == "road_diverge" ? "road.diverge" : operation;
        if (method == "road.validate" && source != "road.create" && source != "road.lane_drop" && source != "road.diverge")
            reply["error"] = error("E_BAD_PARAMS", "未知规划操作");
        else {
            try {
                reply.update(source == "road.create" ? preview(source, params, nullptr) : with_roads(source, params));
            } catch (const std::invalid_argument& e) {
                reply["error"] = error("E_BAD_PARAMS", e.what());
            } catch (const std::runtime_error& e) {
                reply["error"] = error("E_NATIVE_REJECTED", e.what());
            }
        }
    } else if (method == "game.status" || method.rfind("camera.", 0) == 0 || method == "view.screenshot" ||
        method == "terrain.sample" || method == "cross_section.templates") {
        const auto from_game = game_request(method, params);
        if (from_game.contains("result")) {
            reply["result"] = from_game.at("result");
            if (method == "game.status") {
                reply["result"]["game_build"] = build;
                reply["result"]["executable_verified"] = executable_verified;
                reply["result"]["allow_write"] = writable();
                reply["result"]["capabilities"] = capabilities();
                reply["result"]["coordinate_system"] = "UE_LEFT_HANDED_Z_UP_METERS";
            }
        } else reply["error"] = from_game.at("error");
    } else {
        const bool write = method == "road.create" || method == "road.delete" || method == "road.diverge" ||
            method == "road.lane_drop" || method == "road.set_cross_section" || method == "edit.undo" || method == "game.save";
        if (write && !executable_verified)
            reply["error"] = error("E_VERSION_MISMATCH", "游戏版本或可执行文件 SHA-256 与已验证构建不同");
        else if (write && !params.value("dry_run", false) && !allow_write)
            reply["error"] = error("E_WRITE_DISABLED", "道路写入未开启");
        else if (method == "road.create" || method == "road.diverge" || method == "road.lane_drop" || method == "road.set_cross_section" ||
            method == "road.delete" || method == "edit.undo" || method == "game.save") {
            try { reply.update(native_edit(method, params)); }
            catch (const std::invalid_argument& e) { reply["error"] = error("E_BAD_PARAMS", e.what()); }
            catch (const std::runtime_error& e) { reply["error"] = error("E_NATIVE_REJECTED", e.what()); }
        }
        else reply["error"] = error("E_GAME_STATE", "当前构建尚未通过此原生操作的验证");
    }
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
            try { reply = route(request, hello); }
            catch (const json::exception&) {
                reply = {{"jsonrpc", "2.0"}, {"id", request.value("id", json(nullptr))},
                    {"error", error("E_BAD_PARAMS", "桥接请求格式无效")}};
            }
            if (!write_frame(pipe, reply.dump())) return;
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
        std::ifstream rules(directory / L"cn-road-standards.json");
        rule_data = json::parse(rules);
        standards = roadkit::Standards::load(directory / L"cn-road-standards.json");
        build = read_build();
        executable_verified = build == verified_build && matches_verified_executable();
        PSECURITY_DESCRIPTOR descriptor = current_user_descriptor();
        if (!descriptor) throw std::runtime_error("Cannot restrict named pipe to current user");
        SECURITY_ATTRIBUTES security{sizeof(SECURITY_ATTRIBUTES), descriptor, FALSE};
        Handle pipe(CreateNamedPipeW(pipe_name, PIPE_ACCESS_DUPLEX | FILE_FLAG_FIRST_PIPE_INSTANCE,
            PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS, 1,
            65536, 65536, 0, &security));
        LocalFree(descriptor);
        if (!pipe.valid()) throw std::runtime_error("Cannot bind local bridge pipe: " + std::to_string(GetLastError()));
        log("AlignmentBridge 0.1.0 started for " + build +
            (executable_verified ? " (verified executable)" : " (unverified executable)") +
            (writable() ? " (demo writes enabled)" : " (road writes disabled)"));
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
    if (!ok || !response || count == 0 || count > max_frame) return 0;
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
extern "C" __declspec(dllexport) int alignment_finish(lua_State* state) { return finish(state); }
extern "C" __declspec(dllexport) int alignment_to_m(lua_State* state) {
    lua_pushnumber(state, roadkit::coords::to_metres(lua_tonumber(state, 1)));
    return 1;
}
extern "C" __declspec(dllexport) int alignment_traffic_runtime(lua_State* state) {
    if (!executable_verified) return 0;
    try {
        auto routes = json::array();
        if (!lua_isnoneornil(state, 1)) {
            std::size_t size = 0;
            const auto* data = lua_tolstring(state, 1, &size);
            if (!data || size > 16384) return 0;
            routes = json::parse(data, data + size);
            if (!valid_lane_routes(routes)) return 0;
        }
        const auto result = read_runtime_traffic(routes);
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
