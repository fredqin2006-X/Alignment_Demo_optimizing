#include "direct_connect_read.hpp"

#include <windows.h>
#include <array>
#include <cstddef>
#include <cstring>
#include <limits>

namespace bridge {
namespace {
constexpr std::string_view steam_26976905 =
    "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d";
constexpr std::uintptr_t object_registry_rva = 0xb08b240;
constexpr std::size_t tips_offset = 0x2e0;
constexpr std::int32_t tip_limit = 256;
constexpr std::uint32_t invalid_object_flags = 0x10200000;

struct WeakObject {
    std::int32_t index;
    std::int32_t serial;
};

struct NativeTip {
    std::int32_t source;
    std::uint8_t source_head;
    std::uint8_t reserved1[3];
    std::int32_t target;
    std::uint8_t target_head;
    std::uint8_t reserved2[0x1b];
    WeakObject widget;
};
static_assert(sizeof(NativeTip) == 0x30 && offsetof(NativeTip, source_head) == 4 &&
              offsetof(NativeTip, target) == 8 && offsetof(NativeTip, target_head) == 0xc &&
              offsetof(NativeTip, widget) == 0x28);

struct TipArray {
    std::uintptr_t data;
    std::int32_t count;
    std::int32_t capacity;
};
static_assert(sizeof(TipArray) == 0x10);

struct RegistryItem {
    std::uint32_t reserved;
    std::uint32_t flags;
    std::uintptr_t object;
    std::int32_t serial;
};
static_assert(sizeof(RegistryItem) == 0x18 && offsetof(RegistryItem, object) == 8 &&
              offsetof(RegistryItem, serial) == 0x10);

bool aligned(std::uintptr_t value) noexcept {
    return value != 0 && value % alignof(std::uintptr_t) == 0;
}

bool read_bytes(std::uintptr_t base, std::size_t offset, void* out, std::size_t size) noexcept {
    constexpr auto max_address = (std::numeric_limits<std::uintptr_t>::max)();
    if (!base || offset > max_address - base || size > max_address - base - offset) return false;
    SIZE_T copied = 0;
    return ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<const void*>(base + offset),
                             out, size, &copied) && copied == size;
}

template<class T>
bool read_field(std::uintptr_t base, std::size_t offset, T& value) noexcept {
    return read_bytes(base, offset, &value, sizeof value);
}

bool read_registry_item(std::uintptr_t registry, std::int32_t index, RegistryItem& item) noexcept {
    std::int32_t count = 0;
    std::uintptr_t chunks = 0, chunk = 0;
    return index >= 0 && read_field(registry, 8, count) && index < count &&
           read_field(registry, 0, chunks) && aligned(chunks) &&
           read_field(chunks, static_cast<std::uint32_t>(index) / 0x10000 * sizeof chunk, chunk) &&
           aligned(chunk) &&
           read_field(chunk, static_cast<std::uint32_t>(index) % 0x10000 * sizeof item, item) &&
           !(item.flags & invalid_object_flags) && aligned(item.object);
}

bool typed_object(std::uintptr_t object, std::uintptr_t exact_class, std::int32_t& index) noexcept {
    std::uintptr_t actual_class = 0;
    return aligned(object) && aligned(exact_class) &&
           read_field(object, 0xc, index) && index >= 0 &&
           read_field(object, 0x10, actual_class) && actual_class == exact_class;
}

template<std::size_t N>
bool mapped_code(std::uintptr_t base, std::size_t rva, const std::uint8_t (&expected)[N]) noexcept {
    MEMORY_BASIC_INFORMATION region{};
    std::uint8_t actual[N]{};
    return VirtualQuery(reinterpret_cast<const void*>(base + rva), &region, sizeof region) &&
           reinterpret_cast<std::uintptr_t>(region.AllocationBase) == base && region.Type == MEM_IMAGE &&
           read_bytes(base, rva, actual, sizeof actual) && !std::memcmp(actual, expected, N);
}

bool layout_matches(std::uintptr_t base) noexcept {
    constexpr std::uint8_t weak_lookup[] = {0x3b, 0x05, 0xf3, 0x39, 0xa1, 0x09, 0x7d, 0x3a};
    constexpr std::uint8_t weak_slot[] = {0x45, 0x39, 0x48, 0x10, 0x75, 0x13, 0x49, 0x8b, 0x00};
    constexpr std::uint8_t tip_array[] = {0x48, 0x05, 0xe0, 0x02, 0x00, 0x00};
    constexpr std::uint8_t widget_handle[] = {0x48, 0x83, 0xc0, 0x28, 0x48, 0x8b, 0xc8};
    constexpr std::uint8_t append_fields[] = {
        0x42, 0x89, 0x04, 0xc2, 0x33, 0xc0, 0x42, 0x88, 0x4c, 0xc2, 0x04,
        0x46, 0x89, 0x7c, 0xc2, 0x08, 0x42, 0x88, 0x6c, 0xc2, 0x0c
    };
    constexpr std::uint8_t release_lookup[] = {0xe8, 0x33, 0x41, 0xfd, 0xff};
    constexpr std::uint8_t object_class[] = {0x48, 0x8b, 0x40, 0x10};
    return base && mapped_code(base, 0x167784f, weak_lookup) && mapped_code(base, 0x1677878, weak_slot) &&
           mapped_code(base, 0x5761c0b, tip_array) && mapped_code(base, 0x5761ccd, widget_handle) &&
           mapped_code(base, 0x574ad1a, append_fields) && mapped_code(base, 0x578daa8, release_lookup) &&
           mapped_code(base, 0x2adc141, object_class);
}
}

std::optional<DirectConnectCandidate> direct_connect_detail::read_snapshot(
    std::uintptr_t registry, DirectConnectComponent component,
    DirectConnectEndpoint source, DirectConnectEndpoint target) noexcept {
    if (!aligned(registry) || source.road_id < 0 || target.road_id < 0 ||
        source.road_id == target.road_id || component.geo_edit_class == component.widget_class)
        return std::nullopt;

    std::int32_t geo_index = 0;
    RegistryItem geo_item{};
    if (!typed_object(component.geo_edit, component.geo_edit_class, geo_index) ||
        !read_registry_item(registry, geo_index, geo_item) || geo_item.object != component.geo_edit)
        return std::nullopt;

    TipArray array{};
    std::array<NativeTip, tip_limit> tips{};
    if (!read_field(component.geo_edit, tips_offset, array) || !aligned(array.data) ||
        array.count <= 0 || array.count > tip_limit || array.capacity < array.count ||
        !read_bytes(array.data, 0, tips.data(), static_cast<std::size_t>(array.count) * sizeof(NativeTip)))
        return std::nullopt;

    std::int32_t match = -1;
    for (std::int32_t i = 0; i < array.count; ++i) {
        const auto& tip = tips[i];
        if (tip.source != source.road_id || tip.target != target.road_id) continue;
        if (tip.source_head > 1 || tip.target_head > 1) return std::nullopt;
        if (tip.source_head != source.is_head || tip.target_head != target.is_head) continue;
        if (match >= 0) return std::nullopt;
        match = i;
    }
    if (match < 0) return std::nullopt;

    const auto& tip = tips[match];
    for (std::int32_t i = 0; i < array.count; ++i) {
        // The native callback selects the first record whose weak handle resolves
        // to the widget. Reject a widget shared by any other candidate.
        if (i != match && tips[i].widget.index == tip.widget.index && tips[i].widget.serial == tip.widget.serial)
            return std::nullopt;
    }

    RegistryItem widget_item{};
    std::int32_t widget_index = 0;
    if (tip.widget.serial <= 0 || !read_registry_item(registry, tip.widget.index, widget_item) ||
        widget_item.serial != tip.widget.serial ||
        !typed_object(widget_item.object, component.widget_class, widget_index) || widget_index != tip.widget.index)
        return std::nullopt;

    TipArray current{};
    NativeTip selected{};
    if (!read_field(component.geo_edit, tips_offset, current) || current.data != array.data ||
        current.count != array.count || current.capacity != array.capacity ||
        !read_field(current.data, static_cast<std::size_t>(match) * sizeof(NativeTip), selected) ||
        std::memcmp(&selected, &tip, sizeof tip))
        return std::nullopt;

    return DirectConnectCandidate{source, target, widget_item.object, widget_index, widget_item.serial};
}

std::optional<DirectConnectCandidate> read_direct_connect_candidate(
    std::string_view verified_sha256, DirectConnectComponent component,
    DirectConnectEndpoint source, DirectConnectEndpoint target) noexcept {
    const auto base = reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr));
    if (verified_sha256 != steam_26976905 || !layout_matches(base)) return std::nullopt;
    return direct_connect_detail::read_snapshot(base + object_registry_rva, component, source, target);
}
}
