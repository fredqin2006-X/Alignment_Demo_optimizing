#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include "doctest.h"
#include "roadkit/coords.hpp"
#include "roadkit/opendrive.hpp"

using namespace roadkit;

TEST_CASE("UE centimetres and OpenDRIVE handedness round-trip through protocol metres") {
    const Vec3 ue{1200, -650, 50};
    const auto od = coords::protocol_to_opendrive(coords::ue_to_protocol(ue));
    CHECK(od.x == 12);
    CHECK(od.y == 6.5);
    CHECK(od.z == 0.5);
    const auto restored = coords::protocol_to_ue(coords::opendrive_to_protocol(od));
    CHECK(restored.x == ue.x);
    CHECK(restored.y == ue.y);
    CHECK(restored.z == ue.z);
}

TEST_CASE("OpenDRIVE geometry, widths and lane successors are read back") {
    const std::string xml = R"(<OpenDRIVE><road length="40"><planView>
        <geometry s="0" x="5" y="10" hdg="0" length="40"><line/></geometry></planView>
        <elevationProfile><elevation s="0" a="2" b=".5" c="0" d="0"/></elevationProfile>
        <lanes><laneSection s="0"><right><lane id="-1" type="driving">
        <link><successor id="-2"/></link><width sOffset="0" a="3" b=".1" c="0" d="0"/>
        </lane></right></laneSection><laneSection s="20"><right><lane id="-2" type="exit">
        <link><predecessor id="-1"/></link><width sOffset="0" a="5" b="0" c="0" d="0"/>
        </lane></right></laneSection></lanes></road></OpenDRIVE>)";
    const auto road = read_opendrive(xml, "");
    REQUIRE(road.context.reference_line.size() == 2);
    CHECK(road.context.reference_line.back().x == 45);
    CHECK(road.context.reference_line.back().y == -10);
    CHECK(road.context.reference_line.back().z == 22);
    CHECK(road.context.length_m == 40);
    REQUIRE(road.context.sections.size() == 2);
    CHECK(road.context.sections[1].s_start_m == 20);
    REQUIRE(road.context.sections[1].xs.right.size() == 1);
    CHECK(road.context.sections[1].xs.right.front().type == LaneType::Ramp);
    REQUIRE(road.widths.size() == 2);
    CHECK(road.widths.front().b == .1);
    REQUIRE(road.links.size() == 1);
    CHECK(road.links.front().to_lane == "-2");
    const auto counts = inspect_lane_links(xml, false);
    CHECK(counts.checked == 1);
    CHECK(counts.gaps == 0);
    CHECK_THROWS(read_opendrive("<OpenDRIVE/>", ""));
}
