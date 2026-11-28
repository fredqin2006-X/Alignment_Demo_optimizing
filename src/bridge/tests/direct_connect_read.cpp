#include "../direct_connect_read.hpp"

#include <array>
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <iostream>

namespace {
void check(bool condition, const char* name) {
    if (!condition) {
        std::cerr << name << '\n';
        std::exit(1);
    }
}

template<class Buffer, class T>
void put(Buffer& bytes, std::size_t offset, T value) {
    check(offset <= bytes.size() && sizeof value <= bytes.size() - offset, "fixture write out of bounds");
    std::memcpy(bytes.data() + offset, &value, sizeof value);
}

template<class T>
std::uintptr_t address(const T& object) {
    return reinterpret_cast<std::uintptr_t>(&object);
}

struct Fixture {
    static constexpr std::int32_t widget_index = 0x10000 + 2;
    static constexpr std::int32_t widget_serial = 17;
    alignas(8) std::byte geo_class{}, widget_class{};
    alignas(8) std::array<std::byte, 0x300> geo{};
    alignas(8) std::array<std::byte, 0x28> widget{};
    alignas(8) std::array<std::byte, 0x60> tips{};
    alignas(8) std::array<std::byte, 0x48> chunk0{}, chunk1{};
    std::array<std::uintptr_t, 2> chunks{};
    alignas(8) std::array<std::byte, 0x10> registry{};
    const bridge::DirectConnectEndpoint source{2, false}, target{3, true};

    Fixture() {
        chunks = {address(chunk0), address(chunk1)};
        put(registry, 0, address(chunks));
        put(registry, 8, widget_index + 1);
        put(chunk0, 0x18 + 8, address(geo));
        put(geo, 0xc, std::int32_t{1});
        put(geo, 0x10, address(geo_class));
        put(geo, 0x2e0, address(tips));
        put(geo, 0x2e8, std::int32_t{1});
        put(geo, 0x2ec, std::int32_t{2});
        put(tips, 0, source.road_id);
        put(tips, 4, std::uint8_t{0});
        put(tips, 8, target.road_id);
        put(tips, 0xc, std::uint8_t{1});
        put(tips, 0x28, widget_index);
        put(tips, 0x2c, widget_serial);
        put(chunk1, 2 * 0x18 + 8, address(widget));
        put(chunk1, 2 * 0x18 + 0x10, widget_serial);
        put(widget, 0xc, widget_index);
        put(widget, 0x10, address(widget_class));
    }

    bridge::DirectConnectComponent component() const {
        return {address(geo), address(geo_class), address(widget_class)};
    }

    auto read() const {
        return bridge::direct_connect_detail::read_snapshot(address(registry), component(), source, target);
    }
};

template<class Change>
void rejects(const char* name, Change change) {
    Fixture fixture;
    change(fixture);
    check(!fixture.read(), name);
}
}

int main() {
    const Fixture valid;
    const auto result = valid.read();
    check(result && result->source.road_id == 2 && !result->source.is_head &&
          result->target.road_id == 3 && result->target.is_head &&
          result->widget == address(valid.widget) && result->widget_index == Fixture::widget_index &&
          result->widget_serial == Fixture::widget_serial, "exact two-end candidate and live widget");
    check(!bridge::read_direct_connect_candidate("unknown", valid.component(), valid.source, valid.target),
          "unknown executable rejected");
    check(!bridge::read_direct_connect_candidate(
        "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d",
        valid.component(), valid.source, valid.target), "the verified digest cannot replace a mapped-code match");
    rejects("wrong direction", [](auto& f) { put(f.tips, 0xc, std::uint8_t{0}); });
    rejects("invalid endpoint flag", [](auto& f) { put(f.tips, 4, std::uint8_t{2}); });
    rejects("no target", [](auto& f) { put(f.tips, 8, std::int32_t{-1}); });
    rejects("out-of-bounds tip count", [](auto& f) { put(f.geo, 0x2e8, std::int32_t{257}); });
    rejects("count exceeds capacity", [](auto& f) { put(f.geo, 0x2ec, std::int32_t{0}); });
    rejects("unreadable array", [](auto& f) { put(f.geo, 0x2e0, std::uintptr_t{8}); });
    rejects("wrong geo edit type", [](auto& f) { put(f.geo, 0x10, address(f.widget_class)); });
    rejects("wrong widget type", [](auto& f) { put(f.widget, 0x10, address(f.geo_class)); });
    rejects("stale widget serial", [](auto& f) { put(f.tips, 0x2c, std::int32_t{99}); });
    rejects("out-of-bounds registry index", [](auto& f) { put(f.registry, 8, f.widget_index); });
    rejects("native object lifetime flags", [](auto& f) { put(f.chunk1, 2 * 0x18 + 4, std::uint32_t{0x00200000}); });
    rejects("widget object index disagrees", [](auto& f) { put(f.widget, 0xc, std::int32_t{1}); });
    rejects("duplicate endpoint candidate", [](auto& f) {
        std::memcpy(f.tips.data() + 0x30, f.tips.data(), 0x30);
        put(f.geo, 0x2e8, std::int32_t{2});
    });
    rejects("widget shared by an earlier different candidate", [](auto& f) {
        std::memcpy(f.tips.data() + 0x30, f.tips.data(), 0x30);
        put(f.tips, 8, std::int32_t{4});
        put(f.geo, 0x2e8, std::int32_t{2});
    });
}
