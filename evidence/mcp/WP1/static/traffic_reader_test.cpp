// Standalone Win64 offline fixture. Include the implementation to exercise the
// private map decoder without adding a test interface to the bridge DLL.
#include "../../../../src/bridge/traffic_read.cpp"

#include <array>
#include <cassert>
#include <iostream>
#include <fstream>

template<class Buffer, class Value>
void put(Buffer& bytes, std::size_t offset, Value value) {
    assert(offset + sizeof value <= bytes.size());
    std::memcpy(bytes.data() + offset, &value, sizeof value);
}

template<class Operation>
void expect_failure(Operation operation) {
    try {
        operation();
    } catch (const std::runtime_error&) {
        return;
    }
    throw std::logic_error("expected a rejected traffic contract or structure");
}

// Pinned PE .text starts at file offset 0x600 / RVA 0x1000. The companion
// verifier checks the digest and maps emitted instructions via the PE headers.
std::ifstream exe;
std::uintptr_t changed_site = 0;
bool file_code(std::uintptr_t rva, const void* expected, std::size_t size) {
    std::vector<char> bytes(size);
    exe.seekg(rva - 0x1000 + 0x600);
    exe.read(bytes.data(), static_cast<std::streamsize>(size));
    if (!exe || rva == changed_site) return false;
    return std::memcmp(bytes.data(), expected, size) == 0;
}

int main(int argc, char** argv) {
    if (argc != 2) throw std::invalid_argument("expected the offline shipping PE path");
    exe.open(argv[1], std::ios::binary);
    assert(november28_code_matches(file_code));
    changed_site = 0x4a0c0db;
    assert(!november28_code_matches(file_code));
    changed_site = 0x486fe46;
    assert(!november28_code_matches(file_code));
    changed_site = 0x59ee66f;
    assert(!november28_code_matches(file_code));
    assert(traffic_reader_available(legacy_hash));
    assert(!traffic_reader_available("unknown"));
    // The host is this test executable. Even the correct November digest
    // cannot bypass the mapped-image cross-check.
    assert(!traffic_reader_available(november28_hash));
    expect_failure([] { read_runtime_traffic(json::array(), november28_hash); });
    expect_failure([] { read_runtime_traffic(json::array(), ""); });

    std::array<char, 0x280> subsystem{};
    std::array<char, 0x130> graph{};
    assert(traffic_graph(legacy, subsystem.data()) == subsystem.data() + 0xf8);
    assert(traffic_graph(november28, subsystem.data()) == nullptr);
    expect_failure([&] { read_lane_routes(november28, subsystem.data(), json::array()); });
    put(subsystem, 0xf8, graph.data());
    assert(traffic_graph(november28, subsystem.data()) == graph.data());

    std::array<char, 2 * 0x70> entries{};
    char* map = graph.data() + november28.lane_map;
    assert(!graph_contains(read_lane_index(map), -7));
    put(graph, 0xe0, entries.data());
    put(graph, 0xe8, 2);
    put(graph, 0xe0 + 0x28, 2);
    put(graph, 0xe0 + 0x10, 3u);
    put(graph, 0x118, 0);
    put(graph, 0x128, 1);
    put(entries, 0, 7);
    put(entries, 0x68, 1);
    put(entries, 0x70, -7);
    put(entries, 0x70 + 0x68, -1);
    auto index = read_lane_index(map);
    check_resolver_index(map, index);
    assert(graph_contains(index, -7) && !graph_contains(index, -3));
    std::array<int, 4> buckets{-1, 0, -1, -1};
    put(entries, 0, 5);
    put(graph, 0x120, buckets.data());
    put(graph, 0x128, 4);
    index = read_lane_index(map);
    check_resolver_index(map, index);
    assert(graph_contains(index, -7) && !graph_contains(index, 6));

    put(entries, 0x68, 0);
    expect_failure([&] { check_resolver_index(map, index); });
    put(entries, 0x68, 2);
    expect_failure([&] { check_resolver_index(map, index); });
    put(entries, 0x68, 1);
    put(graph, 0xe0 + 0x28, 3);
    expect_failure([&] { check_resolver_index(map, index); });
    put(graph, 0x114, 3);
    expect_failure([&] { read_lane_index(map); });
    put(graph, 0x114, 2);
    assert(!graph_contains(read_lane_index(map), 5));
    put(graph, 0x114, 0);
    put(graph, 0x128, 3);
    expect_failure([&] { read_lane_index(map); });

    std::cout << "PASS on-disk contract and altered witnesses, digest gating, mapped-image rejection, graph indirection, signed lookup, "
                 "inline and heap buckets, collision, miss, empty map and malformed structures\n";
}
