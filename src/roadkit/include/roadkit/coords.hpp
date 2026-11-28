#pragma once
#include "roadkit/model.hpp"

#include <cmath>

namespace roadkit::coords {
inline constexpr double centimetres_per_metre = 100.0;
inline constexpr double pi = 3.14159265358979323846;

inline constexpr double to_metres(double cm) { return cm / centimetres_per_metre; }
inline constexpr double to_centimetres(double m) { return m * centimetres_per_metre; }
inline constexpr Vec3 ue_to_protocol(Vec3 v) { return {to_metres(v.x), to_metres(v.y), to_metres(v.z)}; }
inline constexpr Vec3 protocol_to_ue(Vec3 v) { return {to_centimetres(v.x), to_centimetres(v.y), to_centimetres(v.z)}; }
inline constexpr Vec3 protocol_to_opendrive(Vec3 v) { return {v.x, -v.y, v.z}; }
inline constexpr Vec3 opendrive_to_protocol(Vec3 v) { return protocol_to_opendrive(v); }
inline constexpr double heading_to_opendrive(double yaw_deg) { return -yaw_deg * pi / 180.0; }
inline constexpr double heading_to_protocol(double heading_rad) { return -heading_rad * 180.0 / pi; }
inline constexpr double protocol_offset_to_t(double offset_m) { return -offset_m; }
inline Vec3 view_delta(Vec3 local, double yaw_deg, double pitch_deg) {
    const double yaw = yaw_deg * pi / 180.0;
    const double pitch = pitch_deg * pi / 180.0;
    const double forward = local.x * std::cos(pitch) - local.z * std::sin(pitch);
    return {forward * std::cos(yaw) - local.y * std::sin(yaw),
            forward * std::sin(yaw) + local.y * std::cos(yaw),
            local.x * std::sin(pitch) + local.z * std::cos(pitch)};
}
} // namespace roadkit::coords
