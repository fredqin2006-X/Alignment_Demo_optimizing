import assert from "node:assert/strict";
import { writeFile, mkdir } from "node:fs/promises";
import { dirname } from "node:path";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { CallToolResultSchema } from "@modelcontextprotocol/sdk/types.js";
import { fileURLToPath } from "node:url";

const outputPath = process.argv[2] ?? ".clawbench/generated/img_alignment_road.png";
const server = fileURLToPath(new URL("index.js", import.meta.url));
const env = Object.fromEntries(Object.entries(process.env).filter((entry): entry is [string, string] => entry[1] !== undefined));
assert(env.ALIGNMENT_SCREENSHOT_ROOT, "Set ALIGNMENT_SCREENSHOT_ROOT to the installed bridge screenshots directory");
const transport = new StdioClientTransport({ command: process.execPath, args: [server], env });
const client = new Client({ name: "alignment-real-scenario", version: "0.1.0" });
const call = async (name: string, args: Record<string, unknown> = {}) =>
  CallToolResultSchema.parse(await client.callTool({ name, arguments: args }));
const check = async <T>(name: string, args: Record<string, unknown> = {}) => {
  const response = await call(name, args);
  assert(!response.isError, name + ": " + JSON.stringify(response.content));
  return response.structuredContent as T;
};
type Position = { x: number; y: number; z: number };
type Camera = { location: Position; yaw: number; pitch: number; arm_length_m: number; fov: number };
type Road = { road_id: string; length_m: number; design_speed_kmh: number; min_lane_count: number; max_lane_count: number };
type Lane = { id: string; type: string; width_m: number };
type RoadDetail = Road & { control_points: Position[]; sections: { xs: { left: Lane[]; right: Lane[] } }[] };
type Plan = { violations: { rule_id: string; limit: number | null; actual: number | null }[] };

try {
  await client.connect(transport);
  const status = await check<{ game_build: string; mode: string; allow_write: boolean }>("game_status");
  assert.equal(status.game_build, "5.8.4-58902052");
  assert.equal(status.mode, "level");
  assert.equal(status.allow_write, false);
  const original = await check<Camera>("camera_get");
  const target = original.arm_length_m * 0.96;
  try {
    await check<Camera>("camera_set", { arm_length_m: target });
    await new Promise(resolve => setTimeout(resolve, 400));
    const readback = await check<Camera>("camera_get");
    assert(Math.abs(readback.arm_length_m - target) <= 0.01, JSON.stringify({ target, readback }));
    const world = await check<Camera>("camera_focus", { point: { ...original.location, x: original.location.x + 10 } });
    assert(Math.abs(world.location.x - original.location.x - 10) <= 0.01);
    const moved = await check<Camera>("camera_move", { dx_m: 3, dy_m: 4, dz_m: 0, frame: "world" });
    assert(Math.abs(moved.location.y - world.location.y - 4) <= 0.01);
    const zoomed = await check<Camera>("camera_zoom", { arm_length_m: target + 5 });
    assert(Math.abs(zoomed.arm_length_m - target - 5) <= 0.01);
    const orbit = await check<Camera>("camera_orbit", { dyaw_deg: 8, dpitch_deg: 0 });
    const yawDelta = (orbit.yaw - zoomed.yaw + 540) % 360 - 180;
    assert(Math.abs(yawDelta - 8) < 0.5, JSON.stringify({ yawDelta, orbit }));
    const { roads } = await check<{ roads: Road[] }>("road_list");
    const summary = roads.find(road => road.design_speed_kmh === 120 && road.min_lane_count === 6);
    assert(summary, "Expected the isolated 120 km/h six-lane sample road");
    const detail = await check<RoadDetail>("road_get", { road_id: summary.road_id });
    for (const side of [detail.sections[0].xs.left, detail.sections[0].xs.right]) {
      const driving = side.filter(lane => lane.type === "Driving");
      assert.equal(driving.length, 3);
      assert(driving.every(lane => lane.width_m === 3.75));
    }
    assert.equal(Math.round(detail.length_m), 524);
    await check<Camera>("camera_focus", { road_id: summary.road_id, station_m: detail.length_m / 2, arm_length_m: original.arm_length_m });
    await check<Camera>("camera_set", { pitch: -78, yaw: original.yaw });
    const image = await call("view_screenshot", { width: 1280, height: 720, hide_ui: true });
    assert(!image.isError, JSON.stringify(image.content));
    const png = image.content.find(item => item.type === "image");
    assert(png?.type === "image");
    const bytes = Buffer.from(png.data, "base64");
    assert.equal(bytes.readUInt32BE(16), 1280);
    assert.equal(bytes.readUInt32BE(20), 720);
    await mkdir(dirname(outputPath), { recursive: true });
    await writeFile(outputPath, bytes);
    const [start, finish] = [detail.control_points[0], detail.control_points.at(-1)!];
    const plan = await check<Plan>("road_diverge", { road_id: summary.road_id, s_nose_m: 400,
      n_before: 3, n_main_after: 2, n_ramp: 1, ramp_design_speed_kmh: 60,
      ramp_control_points: [start, finish], dry_run: true });
    assert(plan.violations.some(v => v.rule_id === "LB-DIV-2" && v.actual === 3 && v.limit === 2));
    const prohibited = await call("road_delete", { road_id: summary.road_id });
    assert.equal(prohibited.structuredContent?.code, "E_WRITE_DISABLED");
    const after = await check<RoadDetail>("road_get", { road_id: summary.road_id });
    assert.deepEqual(after, detail);
    const standards = await check<{ rules: unknown[] }>("standards_get", { road_class: "Expressway", design_speed_kmh: 120 });
    assert(standards.rules.length > 0);
    console.log(JSON.stringify({ status, arm_target_m: target, arm_readback_m: readback.arm_length_m,
      focus_x_delta_m: world.location.x - original.location.x, yaw_delta_deg: yawDelta,
      road: summary, lanes_per_side: 3, lane_width_m: 3.75, split_violations: plan.violations.map(x => x.rule_id),
      png: outputPath, png_bytes: bytes.length, standards_count: standards.rules.length }, null, 2));
  } finally {
    await check<Camera>("camera_set", { ...original });
  }
} finally {
  await client.close();
}
