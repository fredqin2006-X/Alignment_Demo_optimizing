#define DOCTEST_CONFIG_IMPLEMENT
#include "doctest.h"
#include "roadkit/coords.hpp"
#include "roadkit/opendrive.hpp"
#include "roadkit/plan.hpp"

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <optional>

using namespace roadkit;
static std::optional<Standards> standards;
static std::filesystem::path xml_output;

RoadContext expressway() {
    RoadContext ctx;
    ctx.road_class = RoadClass::Expressway;
    ctx.design_speed_kmh = 120;
    ctx.length_m = 1000;
    ctx.sections = {{0, 1000, {{}, {{"L1", LaneType::Driving, 3.75}, {"L2", LaneType::Driving, 3.75},
        {"L3", LaneType::Driving, 3.75}, {"S1", LaneType::HardShoulder, 3.0}}}}};
    ctx.drop_site = DropSite::InsideSingleLaneEntrance;
    ctx.drop_reference_station_m = 100;
    ctx.stopping_sight_m = 250;
    ctx.exit_sight_m = 400;
    ctx.grade_pct = 1;
    return ctx;
}
bool fails(const RoadPlan& plan, std::string_view id) {
    return std::any_of(plan.violations.begin(), plan.violations.end(), [id](const auto& v){ return v.rule_id == id; });
}
DivergeSpec exit_spec(int main, int ramps = 1) {
    DivergeSpec spec;
    spec.s_nose_m = 600;
    spec.n_before = 3;
    spec.n_main_after = main;
    spec.n_ramp = ramps;
    spec.ramp_design_speed_kmh = 60;
    spec.ramp_control_points = {{600, 15, 0}, {800, 60, 0}};
    spec.ramp_category = "general_standard_direct";
    spec.nose_main_offset_m = 3;
    spec.nose_ramp_widening_m = 0.6;
    spec.nose_radius_m = 0.8;
    spec.nose_transition_m = 40;
    return spec;
}

TEST_CASE("D21 balance uses equality and checks basic lanes") {
    const auto original = plan_diverge(expressway(), exit_spec(2), *standards, {});
    CHECK(fails(original, "LB-DIV-2"));
    CHECK(fails(original, "BL-CONT"));
    REQUIRE_FALSE(original.links.empty());
    CHECK(original.links.back().from_lane == "L3");
    CHECK(original.links.back().to_lane == "R1");

    const auto balanced = plan_diverge(expressway(), exit_spec(3), *standards);
    CHECK_FALSE(fails(balanced, "LB-DIV-1"));
    CHECK_FALSE(fails(balanced, "LB-DIV-2"));
    CHECK_FALSE(fails(balanced, "BL-CONT"));
    CHECK(fails(balanced, "EXIT-GEOMETRY"));
    REQUIRE(balanced.sections.size() == 4);
    CHECK(balanced.width_polys.at(0).at(balanced.sections.at(1).s_start_m) == 0);
    CHECK(balanced.width_polys.at(0).at(balanced.sections.at(1).s_end_m) == doctest::Approx(3.75));

    auto too_many = exit_spec(4);
    CHECK(fails(plan_diverge(expressway(), too_many, *standards), "LB-DIV-1"));
    CHECK(fails(plan_diverge(expressway(), exit_spec(1), *standards), "BL-ONE"));
}
TEST_CASE("lane drop validates taper lengths and preserves shoulder") {
    const auto road = expressway();
    const auto before = road.sections.front().xs.right;
    const auto factor = standards->find("LD-TAPER", road)->limits.at("max_rate_denominator");
    const double minimum = before.at(2).width_m * factor;
    for (const auto delta : {-1.0, 0.0, 1.0}) {
        const auto plan = plan_lane_drop(road, {300, "", TaperShape::Linear, minimum + delta}, *standards);
        CHECK(fails(plan, "LD-TAPER") == (delta < 0));
        CHECK(fails(plan, "LD-MARK"));
        REQUIRE(plan.sections.size() == 3);
        CHECK(plan.sections.back().xs.right.size() == 3);
        CHECK(plan.sections.back().xs.right.back().type == LaneType::HardShoulder);
    }
    CHECK(fails(plan_lane_drop(road, {300, "L2", TaperShape::Linear, {}}, *standards), "LD-SIDE"));
    CHECK(fails(plan_lane_drop(road, {950, "", TaperShape::Linear, minimum}, *standards), "PLAN-INTERVAL"));
    CHECK(fails(plan_lane_drop(road, {130, "", TaperShape::Linear, {}}, *standards), "LD-POS"));
    CHECK(fails(plan_lane_drop(road, {300, "", TaperShape::SCurve, minimum}, *standards), "LD-TAPER"));
    const auto plan = plan_lane_drop(road, {300, "L3", TaperShape::Linear, minimum}, *standards);
    CHECK_FALSE(fails(plan, "LD-POS"));
    CHECK(plan.width_polys.at(0).at(300 + minimum) == doctest::Approx(0).epsilon(1e-8));
    std::ofstream file(xml_output);
    REQUIRE(file.good());
    file << to_opendrive_lanes(plan);
}
TEST_CASE("width functions preserve endpoint widths and slopes") {
    auto linear = width_transition("L1", 10, 120, 3.75, 0, TaperShape::Linear);
    auto smooth = width_transition("L1", 10, 120, 3.75, 0, TaperShape::SCurve);
    for (const auto& polynomial : {linear, smooth}) {
        CHECK(polynomial.at(10) == doctest::Approx(3.75));
        CHECK(polynomial.at(130) == doctest::Approx(0));
        CHECK(polynomial.at(70) == doctest::Approx(1.875));
    }
    CHECK(smooth.slope(10) == 0);
    CHECK(smooth.slope(130) == doctest::Approx(0));
    CHECK(linear.slope(130) == doctest::Approx(-3.75 / 120));
    CHECK_THROWS(width_transition("L1", 0, 0, 3.75, 0, TaperShape::Linear));
}
TEST_CASE("bounded cross-section transitions restore the original width") {
    const auto road = expressway();
    auto xs = road.sections.front().xs;
    xs.right[0].width_m = 4;
    const auto plan = plan_cross_section(road, {200, 700, xs, TaperShape::SCurve, 100}, *standards);
    REQUIRE(plan.sections.size() == 5);
    REQUIRE(plan.width_polys.size() == 2);
    CHECK(plan.width_polys[0].at(300) == doctest::Approx(4));
    CHECK(plan.width_polys[1].at(700) == doctest::Approx(3.75));
    CHECK(plan.sections.back().xs.right[0].width_m == 3.75);
}
TEST_CASE("coordinates preserve scale, turn and right side") {
    using namespace coords;
    const Vec3 initial{104948.32, 3333.123, -221.039};
    const auto protocol = ue_to_protocol(initial);
    const auto od = protocol_to_opendrive(protocol);
    const auto result = protocol_to_ue(opendrive_to_protocol(od));
    CHECK(std::hypot(std::hypot(initial.x-result.x, initial.y-result.y), initial.z-result.z) / 100 < 1e-6);
    CHECK(protocol.y > 0);
    CHECK(od.y < 0);
    CHECK(protocol_offset_to_t(3.75) == -3.75);
    CHECK(heading_to_protocol(heading_to_opendrive(63)) == doctest::Approx(63));
    CHECK(view_delta({1, 0, 0}, 90, 0).y == doctest::Approx(1));
}
int main(int argc, char** argv) {
    if (argc != 3) return 2;
    standards = Standards::load(argv[1]);
    xml_output = argv[2];
    doctest::Context context;
    return context.run();
}
