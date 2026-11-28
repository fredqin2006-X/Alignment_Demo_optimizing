#pragma once

#include <cstdint>
#include <optional>
#include <string_view>

namespace bridge {
struct DirectConnectEndpoint {
    std::int32_t road_id;
    bool is_head;
};

struct DirectConnectCandidate {
    DirectConnectEndpoint source;
    DirectConnectEndpoint target;
    std::uintptr_t widget;
    std::int32_t widget_index;
    std::int32_t widget_serial;
};

struct DirectConnectComponent {
    std::uintptr_t geo_edit;
    std::uintptr_t geo_edit_class;
    std::uintptr_t widget_class;
};

// Call synchronously on the game thread with the active editor's m_GeoEdit,
// the two exact reflected UClass addresses, and the verified EXE digest.
// The result is an observation, not a retained UObject reference.
std::optional<DirectConnectCandidate> read_direct_connect_candidate(
    std::string_view verified_sha256, DirectConnectComponent component,
    DirectConnectEndpoint source, DirectConnectEndpoint target) noexcept;

namespace direct_connect_detail {
// The same decoder is exercised offline with a synthetic object registry.
std::optional<DirectConnectCandidate> read_snapshot(
    std::uintptr_t registry, DirectConnectComponent component,
    DirectConnectEndpoint source, DirectConnectEndpoint target) noexcept;
}
}
