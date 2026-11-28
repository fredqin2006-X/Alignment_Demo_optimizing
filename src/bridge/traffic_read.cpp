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

// Call sites and map layouts for the second row are recorded in WP1/static.
struct TrafficContract {
    std::uintptr_t current_world, mass_subsystem, describe_stuck, destroy_strings, engine_free;
    std::uintptr_t baked_open_drive, find_road_link, resolve_graph_lane, find_graph_path;
    std::size_t lane_map;
    bool graph_is_pointer;
};

constexpr TrafficContract legacy = {
    0x495a600, 0x4948840, 0x494dac0, 0x12b7b20, 0x1323050,
    0x58c8d30, 0x58c8120, 0x495b240, 0x47bf8c0, 0x90, false
};
constexpr TrafficContract november28 = {
    0x4a183c0, 0x49fd7d0, 0x4a05eb0, 0x12b9aa0, 0x1324fd0,
    0x5a117a0, 0x5a10b90, 0x4a19a80, 0x486fda0, 0xe0, true
};
constexpr std::string_view legacy_hash = "88f4b97770fdda3aa11859eb2d37fa1b301c2902a153ed147dae527c3b797402";
constexpr std::string_view november28_hash = "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d";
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
    if ((region.Protect & 0xff) == PAGE_EXECUTE) return false;
    const auto offset = reinterpret_cast<std::uintptr_t>(pointer) -
                        reinterpret_cast<std::uintptr_t>(region.BaseAddress);
    return offset <= region.RegionSize && length <= region.RegionSize - offset;
}

// Cross-check the loaded image as well as the on-disk digest supplied by the caller.
bool mapped_code(std::uintptr_t rva, const void* expected, std::size_t size) {
    const auto base = GetModuleHandleW(nullptr);
    const auto address = reinterpret_cast<const void*>(reinterpret_cast<std::uintptr_t>(base) + rva);
    MEMORY_BASIC_INFORMATION region{};
    return VirtualQuery(address, &region, sizeof region) && region.AllocationBase == base &&
           region.Type == MEM_IMAGE && readable(address, size) && !std::memcmp(address, expected, size);
}

using CodeCheck = bool (*)(std::uintptr_t, const void*, std::size_t);

bool calls(CodeCheck matches, std::uintptr_t site, std::uintptr_t target) {
    const auto displacement = static_cast<std::int32_t>(static_cast<std::int64_t>(target) - (site + 5LL));
    unsigned char instruction[5] = {0xe8};
    std::memcpy(instruction + 1, &displacement, sizeof displacement);
    return matches(site, instruction, sizeof instruction);
}

bool november28_code_matches(CodeCheck matches) {
    constexpr unsigned char graph_load[] = {0x48, 0x8b, 0xb8, 0xf8, 0, 0, 0};
    constexpr unsigned char slot_counts[] = {0x8b, 0x82, 0xe8, 0, 0, 0, 0x3b, 0x82, 0x14, 1, 0, 0};
    constexpr unsigned char buckets[] = {
        0x4c, 0x8b, 0x82, 0x20, 1, 0, 0, 0x48, 0x8d, 0x82, 0x18, 1, 0, 0, 0x44, 0x8b, 0x92, 0x28, 1, 0, 0
    };
    constexpr unsigned char entry_stride[] = {0x48, 0x6b, 0xc0, 0x70};
    constexpr unsigned char entry_next[] = {0x8b, 0x44, 0x10, 0x68};
    constexpr unsigned char entries_load[] = {0x48, 0x8b, 0x92, 0xe0, 0, 0, 0};
    constexpr unsigned char epoch_compare[] = {0x39, 0x05, 0xc1, 0xe5, 0x86, 0x05};
    constexpr unsigned char singleton_address[] = {0x48, 0x8d, 0x05, 0x65, 0xe3, 0x86, 0x05};
    return calls(matches, 0x4a0c0bf, november28.current_world) && calls(matches, 0x4a0c0cc, november28.mass_subsystem) &&
           calls(matches, 0x59ee66f, november28.describe_stuck) && calls(matches, 0x59ee67e, november28.destroy_strings) &&
           calls(matches, 0x59ee68e, november28.engine_free) && calls(matches, 0x59ee6f2, november28.baked_open_drive) &&
           calls(matches, 0x59ee981, november28.find_road_link) && calls(matches, 0x4a0c0f2, november28.resolve_graph_lane) &&
           calls(matches, 0x4a0c116, november28.find_graph_path) &&
           matches(0x4a0c0db, graph_load, sizeof graph_load) &&
           matches(0x486fe34, slot_counts, sizeof slot_counts) && matches(0x486fe46, buckets, sizeof buckets) &&
           matches(0x486fe7b, entries_load, sizeof entries_load) && matches(0x486fe84, entry_stride, sizeof entry_stride) &&
           matches(0x486fe8e, entry_next, sizeof entry_next) &&
           matches(0x5a117c1, epoch_compare, sizeof epoch_compare) &&
           matches(0x5a11804, singleton_address, sizeof singleton_address);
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
    const TrafficContract& contract;
    UnrealArray<UnrealString> lines;

    bool valid() const noexcept {
        return lines.size >= 0 && lines.capacity >= lines.size &&
               static_cast<std::size_t>(lines.capacity) <= entry_budget &&
               (!lines.size || readable(lines.data, lines.size * sizeof(UnrealString)));
    }

    ~StuckReport() {
        if (!lines.data || !valid()) return;
        game_function<void(*)(UnrealString*, int)>(contract.destroy_strings)(lines.data, lines.size);
        game_function<void(*)(void*)>(contract.engine_free)(lines.data);
    }
};

void read_stuck_report(const TrafficContract& contract, void* subsystem, json& result) {
    StuckReport report{contract, {}};
    game_function<void(*)(void*, UnrealArray<UnrealString>*)>(contract.describe_stuck)(subsystem, &report.lines);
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
};
static_assert(sizeof(GraphPath) == 32 && offsetof(GraphPath, lanes) == 16);

struct OwnedPath {
    const TrafficContract& contract;
    GraphPath result;

    ~OwnedPath() {
        if (result.lanes.data) game_function<void(*)(void*)>(contract.engine_free)(result.lanes.data);
    }
};

struct LaneIndex {
    const void* entries;
    const void* buckets;
    int slots;
    int hash_size;
};

LaneIndex read_lane_index(const void* map) {
    // The Shipping native path query looks up signed lane IDs in this sparse TMap.
    const auto slots = read_field<int>(map, 8);
    const auto free_slots = read_field<int>(map, 0x34);
    if (slots < 0 || slots > 1048576 || free_slots < 0 || free_slots > slots)
        throw std::runtime_error("invalid traffic lane slot counts");
    if (slots == free_slots) return {};
    const auto hash_size = read_field<int>(map, 0x48);
    if (hash_size <= 0 || hash_size > 2097152 ||
        (hash_size & (hash_size - 1)) != 0) throw std::runtime_error("invalid traffic bucket count");
    const auto* entries = read_field<const void*>(map, 0);
    const auto* buckets = read_field<const void*>(map, 0x40);
    if (!buckets) {
        if (hash_size * sizeof(int) > 0x40 - 0x38) throw std::runtime_error("invalid inline traffic buckets");
        buckets = static_cast<const char*>(map) + 0x38;
    }
    if (!readable(entries, static_cast<std::size_t>(slots) * 0x70) ||
        !readable(buckets, static_cast<std::size_t>(hash_size) * sizeof(int)))
        throw std::runtime_error("unreadable traffic lane index");
    return {entries, buckets, slots, hash_size};
}

// The native label resolver follows chains without a bound, then iterates
// allocation bits on a miss. Check both inputs before handing it a nonempty map.
void check_resolver_index(const void* map, const LaneIndex& index) {
    if (!index.slots) return;
    const auto bits = read_field<int>(map, 0x28);
    const auto* words = read_field<const void*>(map, 0x20);
    if (bits < 0 || bits > index.slots || (!words && bits > 128))
        throw std::runtime_error("invalid traffic allocation bits");
    if (!words) words = static_cast<const char*>(map) + 0x10;
    if (bits && !readable(words, ((bits + 31) / 32) * sizeof(std::uint32_t)))
        throw std::runtime_error("unreadable traffic allocation bits");
    int visited = 0;
    for (int bucket = 0; bucket < index.hash_size; ++bucket) {
        int row;
        std::memcpy(&row, static_cast<const char*>(index.buckets) + bucket * sizeof(int), sizeof row);
        while (row != -1) {
            if (row < 0 || row >= index.slots || ++visited > index.slots)
                throw std::runtime_error("invalid native traffic bucket chain");
            const auto* next = static_cast<const char*>(index.entries) + static_cast<std::size_t>(row) * 0x70 + 0x68;
            std::memcpy(&row, next, sizeof row);
        }
    }
}

bool graph_contains(const LaneIndex& map, int lane) {
    if (!map.slots) return false;
    const auto bucket = static_cast<unsigned>(lane) & (static_cast<unsigned>(map.hash_size) - 1);
    auto index = read_field<int>(map.buckets, bucket * sizeof(int));
    for (int count = 0; index != -1; ++count) {
        if (index < 0 || index >= map.slots || count >= map.slots)
            throw std::runtime_error("invalid traffic bucket chain");
        const auto offset = static_cast<std::size_t>(index) * 0x70;
        if (read_field<int>(map.entries, offset) == lane) return true;
        index = read_field<int>(map.entries, offset + 0x68);
    }
    return false;
}

std::optional<int> graph_lane(const TrafficContract& contract, void* graph, const LaneIndex& index, const json& endpoint) {
    if (!index.slots) return std::nullopt;
    const auto label = endpoint.at("road_id").get<std::string>() + ":" +
                       std::to_string(endpoint.at("od_lane_id").get<int>());
    std::wstring text(label.begin(), label.end());
    const auto size = static_cast<int>(text.size() + 1);
    const UnrealString argument{text.data(), size, size};
    const auto lane = game_function<int(*)(void*, const UnrealString*)>(contract.resolve_graph_lane)(graph, &argument);
    if (graph_contains(index, lane)) return lane;
    return std::nullopt;
}

void* traffic_graph(const TrafficContract& contract, void* subsystem) {
    if (contract.graph_is_pointer) return read_field<void*>(subsystem, mass_graph_offset);
    return static_cast<char*>(subsystem) + mass_graph_offset;
}

json read_lane_routes(const TrafficContract& contract, void* subsystem, const json& requests) {
    auto* graph = traffic_graph(contract, subsystem);
    if (!graph || !readable(graph, contract.lane_map + 0x4c))
        throw std::runtime_error("traffic lane graph unavailable");
    const auto* map = static_cast<const char*>(graph) + contract.lane_map;
    const auto index = read_lane_index(map);
    if (&contract == &november28) check_resolver_index(map, index);
    auto checks = json::array();
    std::size_t path_entries = 0;
    for (const auto& request : requests) {
        auto check = request;
        const auto from = graph_lane(contract, graph, index, request.at("from"));
        const auto to = graph_lane(contract, graph, index, request.at("to"));
        check["from_graph_lane"] = from ? json(*from) : json(nullptr);
        check["to_graph_lane"] = to ? json(*to) : json(nullptr);
        check["reachable"] = nullptr;
        check["graph_path"] = json::array();
        if (from && to) {
            OwnedPath output{contract, {}};
            auto& path = output.result;
            game_function<GraphPath*(*)(GraphPath*, void*, int, int)>(contract.find_graph_path)(&path, graph, *from, *to);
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

void add_road_link(const TrafficContract& contract, json& road, void* native_road, int side, const char* key) {
    const auto* link = game_function<void*(*)(void*, int)>(contract.find_road_link)(native_road, side);
    if (!link) return;
    const auto type = read_field<int>(link, 8);
    if (type != 1 && type != 2) return;
    const auto point = read_field<int>(link, 12);
    road[key] = {{"element_type", type == 1 ? "road" : "junction"},
                 {"element_id", std::to_string(read_field<int>(link, 4))},
                 {"contact", point == 1 ? "start" : point == 2 ? "end" : "unspecified"}};
}

json read_baked_network(const TrafficContract& contract, const void* open_drive) {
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
        add_road_link(contract, road, native_road, -1, "predecessor");
        add_road_link(contract, road, native_road, 1, "successor");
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

bool traffic_reader_available(std::string_view verified_sha256) {
    if (verified_sha256 == legacy_hash) return true;
    if (verified_sha256 != november28_hash) return false;
    return november28_code_matches(mapped_code);
}

nlohmann::json read_runtime_traffic(const nlohmann::json& routes, std::string_view verified_sha256) {
    if (!traffic_reader_available(verified_sha256))
        throw std::runtime_error("native traffic contract mismatch");
    const auto& contract = verified_sha256 == legacy_hash ? legacy : november28;
    auto* world = game_function<void*(*)()>(contract.current_world)();
    if (!world) return nullptr;
    json result = json::object();
    if (auto* subsystem = game_function<void*(*)(void*)>(contract.mass_subsystem)(world)) {
        read_stuck_report(contract, subsystem, result);
        if (!routes.empty()) {
            try {
                result["lane_routes"] = read_lane_routes(contract, subsystem, routes);
            } catch (const std::runtime_error&) {
                if (&contract == &november28) throw;
                // A rebuilding graph may be unavailable while simulation counters remain readable.
            }
        }
    } else if (!routes.empty() && &contract == &november28) {
        throw std::runtime_error("traffic subsystem unavailable");
    }
    // The new getter constructs the singleton on first use. Only inspect an already baked instance.
    const void* open_drive = nullptr;
    if (&contract == &november28) {
        const auto* image = GetModuleHandleW(nullptr);
        const auto epoch = read_field<int>(image, 0xb27fd88);
        if (epoch != 0 && epoch != -1)
            open_drive = reinterpret_cast<const char*>(image) + 0xb27fb70;
    } else {
        open_drive = game_function<void*(*)()>(contract.baked_open_drive)();
    }
    if (open_drive) {
        try {
            auto network = read_baked_network(contract, open_drive);
            if (!network.is_null()) result["network"] = std::move(network);
        } catch (const std::runtime_error&) {
            if (&contract == &november28) throw;
            // Keep the measured simulation counters if the baked graph is unavailable.
        }
    }
    if (result.empty()) return nullptr;
    result["scope"] = "loaded_world";
    return result;
}

nlohmann::json read_runtime_traffic(const nlohmann::json& routes) {
    // Phase 1 dispatcher verifies this exact digest before reaching the legacy entry.
    return read_runtime_traffic(routes, legacy_hash);
}
