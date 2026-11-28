#include "roadkit/plan.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <set>
#include <sstream>
#include <stdexcept>
#include <utility>

namespace roadkit {
namespace {
constexpr double tolerance = 1e-8;

bool finite(Vec3 point) {
    return std::isfinite(point.x) && std::isfinite(point.y) && std::isfinite(point.z);
}
std::string number(double value) {
    std::ostringstream out;
    out.precision(10);
    out << value;
    return out.str();
}
void issue(RoadPlan& plan, const Rule* rule, std::string id, std::string message,
           std::optional<double> actual = {}, std::optional<double> limit = {}) {
    if (rule && !rule->verified) message += "（条文待核实）";
    plan.violations.push_back({std::move(id), rule ? rule->source + " " + rule->clause : "",
        std::move(message), limit, actual, rule && rule->verified});
}
std::optional<double> lookup(RoadPlan& plan, const Rule* rule, std::string id, std::string_view key) {
    if (rule) {
        const auto limit = rule->limits.find(key);
        if (limit != rule->limits.end()) return limit->second;
    }
    issue(plan, rule, std::move(id), "缺少适用的规范条文或数值");
    return {};
}
void compare(RoadPlan& plan, const Rule* rule, const std::string& id, const std::string& name,
             std::optional<double> actual, std::optional<double> limit, bool minimum,
             std::string_view units) {
    if (!limit) return;
    if (!actual || !std::isfinite(*actual)) {
        issue(plan, rule, id, name + "缺少实测值", {}, limit);
    } else if (minimum ? *actual + tolerance < *limit : *actual - tolerance > *limit) {
        const std::string unit = units.empty() ? "" : " " + std::string(units);
        issue(plan, rule, id, name + "：要求 " + (minimum ? "≥ " : "≤ ") + number(*limit) +
            unit + "，实际 " + number(*actual) + unit, actual, limit);
    }
}
void limit_check(RoadPlan& plan, const RoadContext& road, const Standards& standards, const std::string& id,
                 std::string_view key, const std::string& name, std::optional<double> actual,
                 bool minimum = true, std::string_view units = "m") {
    const auto* rule = standards.find(id, road);
    const auto cn = lookup(plan, rule, id, key);
    const auto native = road.game_limits.find(id);
    if (!cn || native == road.game_limits.end()) {
        compare(plan, rule, id, name, actual, cn, minimum, units);
        return;
    }
    const double limit = minimum ? std::max(*cn, native->second) : std::min(*cn, native->second);
    const auto before = plan.violations.size();
    compare(plan, rule, id, name, actual, limit, minimum, units);
    if (plan.violations.size() != before)
        plan.violations.back().message += "（规范 " + number(*cn) + "，游戏 " + number(native->second) + "）";
}
bool valid_profile(const CrossSection& xs) {
    std::set<std::string> ids;
    for (const auto* side : {&xs.left, &xs.right}) {
        for (const auto& lane : *side) {
            if (lane.id.empty() || !ids.insert(lane.id).second || !std::isfinite(lane.width_m) || lane.width_m <= 0)
                return false;
        }
    }
    return std::any_of(xs.left.begin(), xs.left.end(), [](const auto& l){ return is_travel_lane(l.type); }) ||
           std::any_of(xs.right.begin(), xs.right.end(), [](const auto& l){ return is_travel_lane(l.type); });
}
bool valid_context(const RoadContext& road) {
    if (!std::isfinite(road.length_m) || road.length_m <= 0 || road.sections.empty()) return false;
    double last = 0;
    for (const auto& section : road.sections) {
        if (!std::isfinite(section.s_start_m) || !std::isfinite(section.s_end_m) ||
            std::abs(section.s_start_m - last) > tolerance || section.s_start_m >= section.s_end_m ||
            !valid_profile(section.xs)) return false;
        last = section.s_end_m;
    }
    return std::abs(last - road.length_m) <= tolerance;
}
const LaneSection* section_at(const RoadContext& road, double s) {
    if (!std::isfinite(s) || s < 0 || s >= road.length_m) return nullptr;
    const auto it = std::find_if(road.sections.begin(), road.sections.end(),
        [s](const auto& section){ return section.s_start_m <= s && s < section.s_end_m; });
    return it == road.sections.end() ? nullptr : &*it;
}
void append_existing(RoadPlan& plan, const RoadContext& road, double lower, double upper) {
    for (const auto& section : road.sections) {
        const double from = std::max(section.s_start_m, lower), to = std::min(section.s_end_m, upper);
        if (from < to) plan.sections.push_back({from, to, section.xs});
    }
}
double round_to_5(double value) { return std::ceil(value / 5) * 5; }
double slope_factor(TaperShape shape) { return shape == TaperShape::SCurve ? 1.5 : 1.0; }

int count_travel(const std::vector<LaneSpec>& lanes) {
    return static_cast<int>(std::count_if(lanes.begin(), lanes.end(),
        [](const auto& lane){ return is_travel_lane(lane.type); }));
}
void check_drop_site(RoadPlan& plan, const RoadContext& road, double station, const Standards& standards) {
    const auto* position = standards.find("LD-POS", road);
    if (!road.drop_site || !road.drop_reference_station_m ||
        !std::isfinite(*road.drop_reference_station_m) || *road.drop_reference_station_m < 0) {
        issue(plan, position, "LD-POS", "需要互通位置分类及参照里程");
    } else {
        const bool inside = *road.drop_site == DropSite::InsideSingleLaneEntrance;
        const auto limit = lookup(plan, position, "LD-POS", inside ? "inside_after_nose_m" : "outside_after_accel_end_m");
        compare(plan, position, "LD-POS", "车道缩减渐变起点距离", station - *road.drop_reference_station_m, limit, true, "m");
    }
    limit_check(plan, road, standards, "LD-SIGHT", "min_sight_m", "车道缩减停车视距", road.stopping_sight_m);
    const auto* mark = standards.find("LD-MARK", road);
    if (!road.drop_markings_verified || !mark || !mark->verified)
        issue(plan, mark, "LD-MARK", "车道缩减标线验收依据未齐备");
}
RoadPlan finish(const RoadContext& road, RoadPlan plan, const Standards& standards) {
    plan.violations = validate(road, plan, standards);
    return plan;
}
} // namespace

bool is_travel_lane(LaneType type) {
    return type == LaneType::Driving || type == LaneType::Auxiliary || type == LaneType::Ramp;
}
double polyline_length(const std::vector<Vec3>& points) {
    if (points.size() < 2 || !std::all_of(points.begin(), points.end(), finite)) return 0;
    double length = 0;
    for (std::size_t i = 1; i < points.size(); ++i) {
        const auto distance = std::hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y);
        if (!std::isfinite(distance) || distance <= 0) return 0;
        length += distance;
    }
    return std::isfinite(length) ? length : 0;
}
double WidthPoly::at(double station) const {
    const double ds = station - s0_m;
    return a + ds * (b + ds * (c + ds * d));
}
double WidthPoly::slope(double station) const {
    const double ds = station - s0_m;
    return b + ds * (2 * c + ds * 3 * d);
}
WidthPoly width_transition(std::string lane_id, double start, double length, double initial,
                           double final, TaperShape shape) {
    if (!std::isfinite(start) || !std::isfinite(length) || length <= 0 ||
        !std::isfinite(initial) || !std::isfinite(final) || initial < 0 || final < 0)
        throw std::invalid_argument("Invalid taper interval or endpoint width");
    const double change = final - initial;
    WidthPoly poly{start, initial, 0, 0, 0, std::move(lane_id)};
    if (shape == TaperShape::Linear) poly.b = change / length;
    else {
        const double rate = change / length;
        poly.c = 3 * rate / length;
        poly.d = -2 * rate / length / length;
    }
    if (!std::isfinite(poly.b) || !std::isfinite(poly.c) || !std::isfinite(poly.d))
        throw std::invalid_argument("Taper coefficients overflow");
    return poly;
}

RoadPlan plan_lane_drop(const RoadContext& road, const LaneDropSpec& spec, const Standards& standards) {
    RoadPlan plan;
    const auto* segment = valid_context(road) ? section_at(road, spec.s_start_m) : nullptr;
    if (!segment) {
        issue(plan, nullptr, "PLAN-INTERVAL", "缩减起点或原有车道段无效");
        return plan;
    }
    auto next = segment->xs;
    auto& lanes = next.right;
    const auto dropped = std::find_if(lanes.rbegin(), lanes.rend(), [](const auto& l){ return is_travel_lane(l.type); });
    if (dropped == lanes.rend() || dropped->type != LaneType::Driving ||
        (!spec.dropped_lane_id.empty() && spec.dropped_lane_id != dropped->id) || count_travel(lanes) < 2) {
        issue(plan, standards.find("LD-SIDE", road), "LD-SIDE", "首期只支持缩减最外侧右侧基本车道，且右侧须保留行车道");
        return plan;
    }
    const auto* rule = standards.find("LD-TAPER", road);
    const auto denominator = lookup(plan, rule, "LD-TAPER", "max_rate_denominator");
    if (!denominator || *denominator <= 0) return plan;
    const double width = dropped->width_m;
    const std::string lane_id = dropped->id;
    const double minimum = width * *denominator * slope_factor(spec.shape);
    const double length = spec.taper_length_m.value_or(round_to_5(minimum));
    compare(plan, rule, "LD-TAPER", "车道缩减渐变段长度", length, minimum, true, "m");
    check_drop_site(plan, road, spec.s_start_m, standards);
    const double end = spec.s_start_m + length;
    if (!std::isfinite(end) || end <= spec.s_start_m || end >= segment->s_end_m ||
        segment->s_end_m < road.length_m - tolerance) {
        issue(plan, nullptr, "PLAN-INTERVAL", "缩减须在最后一个既有车道段内完成并保留下游路段");
        return plan;
    }
    lanes.erase(std::next(dropped).base());
    append_existing(plan, road, 0, spec.s_start_m);
    plan.sections.push_back({spec.s_start_m, end, segment->xs});
    plan.sections.push_back({end, segment->s_end_m, next});
    plan.width_polys.push_back(width_transition(lane_id, spec.s_start_m, length, width, 0, spec.shape));
    for (const auto& lane : next.right) plan.links.push_back({lane.id, lane.id, end, false});
    for (const auto& lane : next.left) plan.links.push_back({lane.id, lane.id, end, false});
    return finish(road, std::move(plan), standards);
}

RoadPlan plan_diverge(const RoadContext& road, const DivergeSpec& spec, const Standards& standards, PlanOptions options) {
    RoadPlan plan;
    const auto* segment = valid_context(road) ? section_at(road, spec.s_nose_m) : nullptr;
    if (!segment || spec.side != Side::Right || spec.n_ramp != 1 || spec.n_before < 2 ||
        spec.n_before > 32 || spec.n_main_after < 1 || spec.n_main_after > 32) {
        issue(plan, nullptr, "PLAN-DIVERGE", "首期要求右侧单车道出口、有效鼻端里程和车道数");
        return plan;
    }
    auto downstream = segment->xs;
    auto& right = downstream.right;
    const auto n = count_travel(right);
    if (n != spec.n_before) {
        issue(plan, nullptr, "PLAN-DIVERGE", "分流前车道数与右侧现状不一致", spec.n_before, n);
        return plan;
    }
    const auto* lower = standards.find("LB-DIV-1", road);
    const auto* upper = standards.find("LB-DIV-2", road);
    for (const bool minimum : {true, false}) {
        const auto* rule = minimum ? lower : upper;
        const std::string id = minimum ? "LB-DIV-1" : "LB-DIV-2";
        const auto delta = lookup(plan, rule, id, "outgoing_minus_incoming");
        if (delta) {
            const double expected = spec.n_main_after + spec.n_ramp - *delta;
            compare(plan, rule, id, "分流前主线车道数", spec.n_before, expected, minimum, "条");
        }
    }
    limit_check(plan, road, standards, "BL-ONE", "max_mainline_lane_change", "主线车道数变化",
        std::abs(n - spec.n_main_after), false, "条");
    if (spec.n_main_after > n || n - spec.n_main_after > 1) {
        issue(plan, nullptr, "PLAN-DIVERGE", "单车道出口的主线只能保持不变或预览减少一条");
        return plan;
    }
    const bool same_count = n == spec.n_main_after;
    const auto outer = std::find_if(right.rbegin(), right.rend(), [](const auto& lane){ return is_travel_lane(lane.type); });
    const double width = outer->width_m;
    const std::string outgoing = same_count ? outer->id + "/exit" : outer->id;
    if (same_count && std::any_of(right.begin(), right.end(), [&](const auto& l){ return l.id == outgoing; })) {
        issue(plan, nullptr, "PLAN-DIVERGE", "辅助车道 ID 和既有车道冲突");
        return plan;
    }
    if (!same_count) {
        limit_check(plan, road, standards, "BL-CONT", "max_basic_lanes_removed_on_principal_flow",
            "主交通流方向减少的基本车道数", outer->type == LaneType::Driving ? 1.0 : 0.0, false, "条");
        if (options.auto_mark_auxiliary && outer->type == LaneType::Driving)
            plan.warnings.push_back("保留原基本车道分类。辅助车道应按实际布置认定。");
    }
    auto approach = downstream;
    if (same_count) {
        const auto index = std::distance(right.begin(), outer.base());
        approach.right.insert(approach.right.begin() + index, {outgoing, LaneType::Auxiliary, width});
    } else right.erase(std::next(outer).base());

    const auto* taper = standards.find("EXIT-TAPER", road);
    const auto* decel = standards.find("EXIT-DECEL", road);
    const auto min_taper = lookup(plan, taper, "EXIT-TAPER", "min_length_m");
    const auto taper_rate = lookup(plan, taper, "EXIT-TAPER", "max_rate_denominator");
    const auto min_decel = lookup(plan, decel, "EXIT-DECEL", "min_length_m");
    if (!min_taper || !taper_rate || !min_decel) return plan;
    double taper_len = std::max(*min_taper, width * *taper_rate);
    double decel_len = *min_decel;
    const auto slope_threshold = lookup(plan, decel, "EXIT-DECEL", "slope_correction_threshold_pct");
    if (road.grade_pct && slope_threshold && std::abs(*road.grade_pct) > *slope_threshold)
        issue(plan, decel, "EXIT-DECEL", "变速车道在大纵坡上的长度修正和坡向待核验");
    const double start = spec.s_nose_m - taper_len - decel_len;
    const double taper_end = spec.s_nose_m - decel_len;
    if (start < segment->s_start_m || taper_len <= 0 || decel_len <= 0) {
        issue(plan, taper, "EXIT-TAPER", "原车道段内缺少出口渐变段和减速段所需长度",
            spec.s_nose_m - segment->s_start_m, taper_len + decel_len);
        return plan;
    }
    const auto* speed = standards.find("RAMP-SPEED", road);
    if (!speed || speed->ranges.find(spec.ramp_category) == speed->ranges.end())
        issue(plan, speed, "RAMP-SPEED", "缺少互通和匝道基本路段类别");
    else {
        const auto [low, high] = speed->ranges.at(spec.ramp_category);
        compare(plan, speed, "RAMP-SPEED", "匝道基本路段设计速度", spec.ramp_design_speed_kmh, low, true, "km/h");
        compare(plan, speed, "RAMP-SPEED", "匝道基本路段设计速度", spec.ramp_design_speed_kmh, high, false, "km/h");
    }
    limit_check(plan, road, standards, "EXIT-SIGHT", road.complex_exit ? "complex_m" : "min_sight_m",
        "出口识别视距", road.exit_sight_m);
    limit_check(plan, road, standards, "NOSE-OFFSET", "min_main_m", "鼻端主线偏置", spec.nose_main_offset_m);
    limit_check(plan, road, standards, "NOSE-OFFSET", "min_ramp_widening_m", "鼻端匝道偏置加宽", spec.nose_ramp_widening_m);
    limit_check(plan, road, standards, "NOSE-OFFSET", "radius_min_m", "鼻端圆弧半径", spec.nose_radius_m);
    limit_check(plan, road, standards, "NOSE-OFFSET", "radius_max_m", "鼻端圆弧半径", spec.nose_radius_m, false);
    limit_check(plan, road, standards, "NOSE-OFFSET", "min_transition_m", "鼻端偏置过渡长度", spec.nose_transition_m);
    if (spec.exit_form == ExitForm::Parallel)
        issue(plan, decel, "EXIT-DECEL", "平行式需原生线形及适用条件证据");
    issue(plan, decel, "EXIT-GEOMETRY", "原生分流三角区、匝道曲线及局部渐变率尚未核验");

    append_existing(plan, road, 0, start);
    plan.sections.push_back({start, taper_end, approach});
    plan.sections.push_back({taper_end, spec.s_nose_m, approach});
    plan.sections.push_back({spec.s_nose_m, segment->s_end_m, downstream});
    append_existing(plan, road, segment->s_end_m, road.length_m);
    if (same_count) plan.width_polys.push_back(width_transition(outgoing, start, taper_len, 0, width, TaperShape::Linear));
    for (const auto& lane : downstream.right) plan.links.push_back({lane.id, lane.id, spec.s_nose_m, false});
    const double ramp_length = polyline_length(spec.ramp_control_points);
    if (ramp_length > 0) {
        plan.ramp_control_points = spec.ramp_control_points;
        plan.ramp_sections.push_back({0, ramp_length, {{}, {{"R1", LaneType::Ramp, width}}}});
        plan.links.push_back({outgoing, "R1", spec.s_nose_m, true});
    } else issue(plan, nullptr, "PLAN-INTERVAL", "匝道控制点无效");
    return finish(road, std::move(plan), standards);
}

RoadPlan plan_cross_section(const RoadContext& road, const CrossSectionSpec& spec, const Standards& standards) {
    RoadPlan plan;
    const auto* segment = valid_context(road) ? section_at(road, spec.s_start_m) : nullptr;
    if (!segment || !valid_profile(spec.cross_section)) {
        issue(plan, nullptr, "PLAN-INTERVAL", "横断面或起始里程无效");
        return plan;
    }
    const auto& old = segment->xs;
    const auto& next = spec.cross_section;
    if (old.left.size() != next.left.size() || old.right.size() != next.right.size()) {
        if (!spec.s_end_m && old.left.size() == next.left.size() && old.right.size() == next.right.size() + 1) {
            auto remaining = old.right;
            const auto lane = std::find_if(remaining.rbegin(), remaining.rend(),
                [](const auto& l){ return is_travel_lane(l.type); });
            if (lane != remaining.rend()) {
                const auto id = lane->id;
                remaining.erase(std::next(lane).base());
                const auto equal = [](const auto& a, const auto& b) {
                    return a.id == b.id && a.type == b.type && a.width_m == b.width_m;
                };
                if (std::equal(remaining.begin(), remaining.end(), next.right.begin(), equal) &&
                    std::equal(old.left.begin(), old.left.end(), next.left.begin(), equal))
                    return plan_lane_drop(road, {spec.s_start_m, id, spec.shape, spec.taper_length_m}, standards);
            }
        }
        issue(plan, standards.find("LA-TAPER", road), "LA-TAPER", "横断面增减车道的适用渐变尚未确认");
        return plan;
    }
    const double length = spec.taper_length_m.value_or(0);
    const double end = spec.s_end_m.value_or(segment->s_end_m);
    const double start = spec.s_start_m;
    const double stable_start = start + length;
    const double stable_end = spec.s_end_m ? end - length : end;
    if (!std::isfinite(end) || !std::isfinite(length) || length <= 0 || stable_start >= stable_end || end > segment->s_end_m) {
        issue(plan, nullptr, "PLAN-INTERVAL", "渐变段和等宽段必须位于同一既有车道段");
        return plan;
    }
    for (const auto* pair : {&old.left, &old.right}) {
        const auto& after = pair == &old.left ? next.left : next.right;
        for (std::size_t i = 0; i < pair->size(); ++i) {
            const auto& a = (*pair)[i];
            const auto& b = after[i];
            if (a.id != b.id || a.type != b.type) {
                issue(plan, nullptr, "PLAN-PROFILE", "变宽过渡要求车道 ID、顺序和用途相同");
                return plan;
            }
            if (a.width_m != b.width_m) {
                plan.width_polys.push_back(width_transition(a.id, start, length, a.width_m, b.width_m, spec.shape));
                if (spec.s_end_m)
                    plan.width_polys.push_back(width_transition(a.id, stable_end, length, b.width_m, a.width_m, spec.shape));
            }
        }
    }
    if (!plan.width_polys.empty())
        issue(plan, nullptr, "PLAN-PROFILE", "变宽走廊的过渡长度及原生路幅限制待核验");
    append_existing(plan, road, 0, start);
    plan.sections.push_back({start, stable_start, old});
    plan.sections.push_back({stable_start, stable_end, next});
    if (spec.s_end_m) plan.sections.push_back({stable_end, end, next});
    append_existing(plan, road, end, road.length_m);
    return finish(road, std::move(plan), standards);
}

std::vector<Violation> validate(const RoadContext& road, const RoadPlan& plan, const Standards& standards) {
    RoadPlan report;
    report.violations = plan.violations;
    for (const auto& section : plan.sections) {
        for (const auto* side : {&section.xs.left, &section.xs.right}) {
            for (const auto& lane : *side) {
                if (is_travel_lane(lane.type))
                    limit_check(report, road, standards, "LANE-WIDTH", "min_lane_width_m",
                        "车道 " + lane.id + " 的标称宽度", lane.width_m);
            }
        }
        if (road.full_carriageway)
            limit_check(report, road, standards, "LANE-COUNT", "min_total_lanes", "全幅车道数",
                count_travel(section.xs.left) + count_travel(section.xs.right), true, "条");
    }
    if (road.grade_pct) limit_check(report, road, standards, "GRADE-MAX", "max_grade_pct",
        "主线纵坡绝对值", std::abs(*road.grade_pct), false, "%");
    if (road.radius_m) limit_check(report, road, standards, "RADIUS-MIN", "general_m", "主线圆曲线半径", road.radius_m);
    if (road.superelevation_pct) limit_check(report, road, standards, "SUPERELEVATION-MAX", "normal_pct",
        "一般地区圆曲线超高", std::abs(*road.superelevation_pct), false, "%");
    const auto same = [](const auto& a, const auto& b) {
        return a.rule_id == b.rule_id && a.message == b.message && a.actual == b.actual && a.limit == b.limit;
    };
    std::vector<Violation> unique;
    for (auto& item : report.violations) {
        if (std::none_of(unique.begin(), unique.end(), [&](const auto& existing){ return same(existing, item); }))
            unique.push_back(std::move(item));
    }
    return unique;
}
} // namespace roadkit
