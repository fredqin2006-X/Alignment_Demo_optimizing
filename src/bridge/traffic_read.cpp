#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>

#include "traffic_read.hpp"

#include <cmath>
#include <charconv>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include <map>
#include <limits>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

namespace {
using nlohmann::json;

// Shipping build 5.8.4-58902052, executable SHA-256 pinned by native.cpp.
// The entry points are the same ones used by Traffic.DumpStuck and Traffic.DumpXodrNetwork.
constexpr std::uintptr_t current_world = 0x495a600;
constexpr std::uintptr_t mass_subsystem = 0x4948840;
constexpr std::uintptr_t describe_stuck = 0x494dac0;
constexpr std::uintptr_t destroy_strings = 0x12b7b20;
constexpr std::uintptr_t engine_free = 0x1323050;
constexpr std::uintptr_t baked_open_drive = 0x58c8d30;
constexpr std::uintptr_t find_road_link = 0x58c8120;
constexpr std::uintptr_t resolve_graph_lane = 0x495b240;
constexpr std::uintptr_t find_graph_path = 0x47bf8c0;
constexpr std::size_t mass_graph_offset = 0xf8;
constexpr std::size_t entry_budget = 8192;

template<class Function>
Function game_function(std::uintptr_t rva) {
    const auto base = reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr));
    return reinterpret_cast<Function>(base + rva);
}

bool readable(const void* pointer, std::size_t length) noexcept {
    MEMORY_BASIC_INFORMATION region{};
    if (!pointer || !VirtualQuery(pointer, &region, sizeof region) || region.State != MEM_COMMIT ||
        (region.Protect & (PAGE_NOACCESS | PAGE_GUARD))) return false;
    const auto offset = reinterpret_cast<std::uintptr_t>(pointer) -
                        reinterpret_cast<std::uintptr_t>(region.BaseAddress);
    return offset <= region.RegionSize && length <= region.RegionSize - offset;
}

template<class T>
T read_field(const void* object, std::size_t offset) {
    if (!object) throw std::runtime_error("native traffic object unavailable");
    const auto* field = static_cast<const char*>(object) + offset;
    if (!readable(field, sizeof(T))) throw std::runtime_error("unreadable native traffic field");
    T result;
    std::memcpy(&result, field, sizeof result);
    return result;
}

struct Pointers {
    void* const* data;
    std::size_t size;
    auto begin() const { return data; }
    auto end() const { return size ? data + size : data; }
};

Pointers read_vector(const void* object, std::size_t offset) {
    const auto first = read_field<std::uintptr_t>(object, offset);
    const auto last = read_field<std::uintptr_t>(object, offset + sizeof(void*));
    if (last < first || (last - first) % sizeof(void*)) throw std::runtime_error("invalid traffic vector");
    const auto size = (last - first) / sizeof(void*);
    const auto* data = reinterpret_cast<void* const*>(first);
    if (size > entry_budget || (size && !readable(data, last - first)))
        throw std::runtime_error("traffic vector exceeds capture bounds");
    return {data, size};
}

template<class T>
struct UnrealArray {
    T* data = nullptr;
    int size = 0;
    int capacity = 0;
};

using UnrealString = UnrealArray<wchar_t>;
static_assert(sizeof(UnrealString) == 16 && sizeof(wchar_t) == 2);

struct StuckReport {
    UnrealArray<UnrealString> lines;

    bool valid() const noexcept {
        return lines.size >= 0 && lines.capacity >= lines.size &&
               static_cast<std::size_t>(lines.capacity) <= entry_budget &&
               (!lines.size || readable(lines.data, lines.size * sizeof(UnrealString)));
    }

    ~StuckReport() {
        if (!lines.data || !valid()) return;
        game_function<void(*)(UnrealString*, int)>(destroy_strings)(lines.data, lines.size);
        game_function<void(*)(void*)>(engine_free)(lines.data);
    }
};

void read_stuck_report(void* subsystem, json& result) {
    StuckReport report;
    game_function<void(*)(void*, UnrealArray<UnrealString>*)>(describe_stuck)(subsystem, &report.lines);
    if (!report.valid()) return;
    for (int i = 0; i < report.lines.size; ++i) {
        const auto& line = report.lines.data[i];
        if (line.size < 2 || line.size > line.capacity || line.size > 4096 ||
            !readable(line.data, line.size * sizeof(wchar_t)) || line.data[line.size - 1] != L'\0') continue;
        int pending = -1, stuck = -1;
        if (std::swscanf(line.data, L"Traffic.DumpStuck: pending=%d stuck>=3s=%d", &pending, &stuck) == 2 &&
            pending >= 0 && stuck >= 0) {
            result["pending_vehicles"] = pending;
            result["stuck_vehicles"] = stuck;
            result["stuck_threshold_s"] = 3;
            return;
        }
    }
}

struct GraphPath {
    std::uint8_t found = 0;
    double cost = 0;
    UnrealArray<int> lanes;

    ~GraphPath() {
        if (lanes.data) game_function<void(*)(void*)>(engine_free)(lanes.data);
    }
};
static_assert(sizeof(GraphPath) == 32 && offsetof(GraphPath, lanes) == 16);

bool graph_contains(const void* graph, int lane) {
    // The Shipping native path query looks up signed lane IDs in this sparse TMap.
    const auto slots = read_field<int>(graph, 0x98);
    if (slots == read_field<int>(graph, 0xc4)) return false;
    const auto hash_size = read_field<int>(graph, 0xd8);
    if (slots <= 0 || slots > 1048576 || hash_size <= 0 || hash_size > 2097152 ||
        (hash_size & (hash_size - 1)) != 0) return false;
    const auto* entries = read_field<const void*>(graph, 0x90);
    const auto* buckets = read_field<const void*>(graph, 0xd0);
    if (!buckets) buckets = static_cast<const char*>(graph) + 0xc8;
    const auto bucket = static_cast<unsigned>(lane) & (static_cast<unsigned>(hash_size) - 1);
    auto index = read_field<int>(buckets, bucket * sizeof(int));
    for (int count = 0; count < slots && index >= 0 && index < slots; ++count) {
        const auto offset = static_cast<std::size_t>(index) * 0x70;
        if (read_field<int>(entries, offset) == lane) return true;
        index = read_field<int>(entries, offset + 0x68);
    }
    return false;
}

std::optional<int> graph_lane(void* graph, const json& endpoint) {
    const auto label = endpoint.at("road_id").get<std::string>() + ":" +
                       std::to_string(endpoint.at("od_lane_id").get<int>());
    std::wstring text(label.begin(), label.end());
    const auto size = static_cast<int>(text.size() + 1);
    const UnrealString argument{text.data(), size, size};
    const auto lane = game_function<int(*)(void*, const UnrealString*)>(resolve_graph_lane)(graph, &argument);
    if (graph_contains(graph, lane)) return lane;
    return std::nullopt;
}

json read_lane_routes(void* subsystem, const json& requests) {
    auto* graph = static_cast<char*>(subsystem) + mass_graph_offset;
    auto checks = json::array();
    std::size_t path_entries = 0;
    for (const auto& request : requests) {
        auto check = request;
        const auto from = graph_lane(graph, request.at("from"));
        const auto to = graph_lane(graph, request.at("to"));
        check["from_graph_lane"] = from ? json(*from) : json(nullptr);
        check["to_graph_lane"] = to ? json(*to) : json(nullptr);
        check["reachable"] = nullptr;
        check["graph_path"] = json::array();
        if (from && to) {
            GraphPath path;
            game_function<GraphPath*(*)(GraphPath*, void*, int, int)>(find_graph_path)(&path, graph, *from, *to);
            if (!path.found) check["reachable"] = false;
            else if (path.lanes.size > 0 && path.lanes.capacity >= path.lanes.size &&
                     static_cast<std::size_t>(path.lanes.size) <= entry_budget - path_entries &&
                     readable(path.lanes.data, path.lanes.size * sizeof(int))) {
                path_entries += path.lanes.size;
                check["reachable"] = true;
                check["graph_path"] = std::vector<int>(path.lanes.data, path.lanes.data + path.lanes.size);
            }
        }
        checks.push_back(std::move(check));
    }
    return checks;
}

bool valid_lane_endpoint(const json& endpoint) {
    if (!endpoint.is_object() || endpoint.size() != 2 || !endpoint.contains("road_id") || !endpoint.at("road_id").is_string() ||
        !endpoint.contains("od_lane_id") || !endpoint.at("od_lane_id").is_number_integer()) return false;
    const auto& label = endpoint.at("road_id").get_ref<const std::string&>();
    if (label.empty() || label.size() > 10 || label.front() < '0' || label.front() > '9') return false;
    int road_id = -1;
    const auto parsed = std::from_chars(label.data(), label.data() + label.size(), road_id);
    const auto lane_id = endpoint.at("od_lane_id").get<double>();
    return parsed.ec == std::errc{} && parsed.ptr == label.data() + label.size() && road_id >= 0 &&
           lane_id >= std::numeric_limits<int>::min() && lane_id <= std::numeric_limits<int>::max();
}

void add_road_link(json& road, void* native_road, int side, const char* key) {
    const auto* link = game_function<void*(*)(void*, int)>(find_road_link)(native_road, side);
    if (!link) return;
    const auto type = read_field<int>(link, 8);
    if (type != 1 && type != 2) return;
    const auto point = read_field<int>(link, 12);
    road[key] = {{"element_type", type == 1 ? "road" : "junction"},
                 {"element_id", std::to_string(read_field<int>(link, 4))},
                 {"contact", point == 1 ? "start" : point == 2 ? "end" : "unspecified"}};
}

json read_baked_network(const void* open_drive) {
    const auto roads = read_vector(open_drive, 8);
    if (!roads.size) return nullptr;
    const auto junctions = read_vector(open_drive, 0x20);
    json network = {{"roads", json::array()}, {"junction_count", junctions.size},
                    {"junction_links", json::array()}};
    std::map<int, std::set<int>> driving_lanes;
    std::size_t entries = 0;
    for (auto* native_road : roads) {
        const auto id = read_field<int>(native_road, 0);
        const auto length = read_field<double>(native_road, 0x30);
        if (!std::isfinite(length) || length < 0 || driving_lanes.count(id))
            throw std::runtime_error("invalid baked road");
        auto& ids = driving_lanes[id];
        for (const auto* section : read_vector(native_road, 0xd0)) {
            for (const auto* lane : read_vector(section, 0x10)) {
                if (++entries > entry_budget) throw std::runtime_error("too many baked lanes");
                // esmini Lane::LaneType::LANE_TYPE_DRIVING
                if (read_field<int>(lane, 0x24) == 2) ids.insert(read_field<int>(lane, 0x18));
            }
        }
        json road = {{"road_id", std::to_string(id)}, {"length_m", length}, {"driving_lane_ids", ids}};
        add_road_link(road, native_road, -1, "predecessor");
        add_road_link(road, native_road, 1, "successor");
        network["roads"].push_back(std::move(road));
    }
    std::size_t missing = 0;
    for (const auto* junction : junctions) {
        const auto id = read_field<int>(junction, 0x48);
        for (const auto* connection : read_vector(junction, 0)) {
            const auto from = read_field<int>(read_field<const void*>(connection, 0), 0);
            const auto to = read_field<int>(read_field<const void*>(connection, 8), 0);
            if (!driving_lanes.count(from) || !driving_lanes.count(to))
                throw std::runtime_error("junction references an unavailable road");
            for (const auto* lane_link : read_vector(connection, 0x18)) {
                if (++entries > entry_budget) throw std::runtime_error("too many baked lane links");
                const auto from_lane = read_field<int>(lane_link, 0);
                const auto to_lane = read_field<int>(lane_link, 4);
                if (!driving_lanes.at(from).count(from_lane) || !driving_lanes.at(to).count(to_lane)) ++missing;
                network["junction_links"].push_back({
                    {"junction_id", std::to_string(id)}, {"from_road_id", std::to_string(from)},
                    {"to_road_id", std::to_string(to)}, {"from_lane_id", from_lane}, {"to_lane_id", to_lane},
                });
            }
        }
    }
    network["missing_driving_lane_references"] = missing;
    return network;
}
} // namespace

bool valid_lane_routes(const nlohmann::json& routes) {
    if (!routes.is_array() || routes.size() > 32) return false;
    for (const auto& route : routes) {
        if (!route.is_object() || route.size() != 2 || !route.contains("from") || !route.contains("to") ||
            !valid_lane_endpoint(route.at("from")) || !valid_lane_endpoint(route.at("to"))) return false;
    }
    return true;
}

nlohmann::json read_runtime_traffic(const nlohmann::json& routes) {
    auto* world = game_function<void*(*)()>(current_world)();
    if (!world) return nullptr;
    json result = json::object();
    if (auto* subsystem = game_function<void*(*)(void*)>(mass_subsystem)(world)) {
        read_stuck_report(subsystem, result);
        if (!routes.empty()) {
            try {
                result["lane_routes"] = read_lane_routes(subsystem, routes);
            } catch (const std::runtime_error&) {
                // A rebuilding graph may be unavailable while simulation counters remain readable.
            }
        }
    }
    if (const auto* open_drive = game_function<void*(*)()>(baked_open_drive)()) {
        try {
            auto network = read_baked_network(open_drive);
            if (!network.is_null()) result["network"] = std::move(network);
        } catch (const std::runtime_error&) {
            // Keep the measured simulation counters if the baked graph is unavailable.
        }
    }
    if (result.empty()) return nullptr;
    result["scope"] = "loaded_world";
    return result;
}
