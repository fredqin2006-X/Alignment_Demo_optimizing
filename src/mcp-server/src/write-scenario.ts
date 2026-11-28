import assert from "node:assert/strict";
import { mkdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { setTimeout as wait } from "node:timers/promises";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { CallToolResultSchema } from "@modelcontextprotocol/sdk/types.js";

const out = process.argv[2] ?? ".clawbench/generated";
const reloaded = process.argv[3] === "--reloaded";
const rampTraffic = process.argv[3] === "--ramp-traffic-120";
const transactions = process.argv[3] === "--transactions";
const deletionReload = process.argv[3] === "--deletion-reloaded";
const rampUndo = process.argv[3] === "--ramp-undo";
const rampUndoReload = process.argv[3] === "--ramp-undo-reloaded";
const linearProfile = process.argv[3] === "--linear-profile";
const linearProfileReload = process.argv[3] === "--linear-profile-reloaded";
const extension = process.argv[3] === "--extend-road";
const extensionReload = process.argv[3] === "--extend-road-reloaded";
const taperTraffic = ["--traffic-taper", "--lane-drop-reloaded"].includes(process.argv[3]);
const taperWrite = ["--taper-write", "--lane-drop-write"].includes(process.argv[3]);
const taperUndo = ["--taper-undo", "--lane-drop-undo"].includes(process.argv[3]);
const oneWay = process.argv[3]?.startsWith("--lane-drop-") ?? false;
const splitWrite = process.argv[3] === "--split-write";
const splitUndo = process.argv[3] === "--split-undo";
const splitRollback = process.argv[3] === "--split-rollback";
const env = Object.fromEntries(Object.entries(process.env).filter((entry): entry is [string, string] => entry[1] !== undefined));
assert(env.ALIGNMENT_SCREENSHOT_ROOT, "Missing ALIGNMENT_SCREENSHOT_ROOT");
const transport = new StdioClientTransport({
  command: process.execPath, args: [fileURLToPath(new URL("index.js", import.meta.url))], env,
});
const client = new Client({ name: "alignment-write-scenario", version: "1" });
const call = async (name: string, args: Record<string, unknown> = {}) => {
  const response = CallToolResultSchema.parse(await client.callTool({ name, arguments: args }, CallToolResultSchema,
    { timeout: ["edit_undo", "road_lane_drop"].includes(name) ? 60_000 : 35_000 }));
  assert(!response.isError, name + ": " + JSON.stringify(response.structuredContent ?? response.content));
  return response;
};
const result = async (name: string, args: Record<string, unknown> = {}) =>
  (await call(name, args)).structuredContent!;
const laneRoute = (fromRoad: string, fromLane: number, toRoad: string, toLane: number) => ({
  from: { road_id: fromRoad, od_lane_id: fromLane },
  to: { road_id: toRoad, od_lane_id: toLane },
});
const image = async (name: string) => {
  const response = await call("view_screenshot", { width: 1280, height: 720, hide_ui: true });
  const png = response.content.find(item => item.type === "image");
  assert(png?.type === "image");
  const bytes = Buffer.from(png.data, "base64");
  assert.deepEqual([bytes.readUInt32BE(16), bytes.readUInt32BE(20)], [1280, 720]);
  await mkdir(out, { recursive: true });
  await writeFile(join(out, name), bytes);
};
type Road = { road_id: string; length_m: number; max_lane_count: number; template_key: string;
  control_points: { x: number; y: number; z: number }[];
  link_coverage?: string; width_polys: { lane_id: string; s0_m: number; a: number; b: number; c: number; d: number }[];
  sections: unknown[]; ramp_connections: { ramp_road_id: string; native_station_m: number }[] };
try {
  await client.connect(transport);
  const status = await result("game_status");
  assert.equal(status.allow_write, true);
  assert.equal(status.executable_verified, true);
  assert.equal(status.level, "/Game/Maps/Levels/MapLevel05");
  const { templates } = await result("cross_section_templates");
  assert(Array.isArray(templates) && templates.length >= 70);
  const baseline = await result("road_list");
  if (splitWrite || splitUndo || splitRollback) {
    assert.deepEqual((baseline.roads as Road[]).map(road => road.road_id), ["0", "1"]);
    const original = await result("road_get", { road_id: "1" }) as Road;
    assert.equal(original.template_key, "EXPWY_3L_SR_34.5m_120");
    await result("camera_set", { location: { x: splitRollback ? 240 : 320, y: 25, z: 14 },
      arm_length_m: splitRollback ? 345 : 1000, yaw: 0, pitch: -88 });
    const request = { road_id: "1", split_existing: true, s_start_m: 282, shape: "SCurve", taper_length_m: 281.25 };
    const preview = await result("road_lane_drop", { ...request, dry_run: true });
    assert.deepEqual(preview.violations, []);
    const tooShort = { ...request, taper_length_m: 280.25 };
    const rejected = CallToolResultSchema.parse(await client.callTool({ name: "road_lane_drop",
      arguments: tooShort }, CallToolResultSchema, { timeout: 60_000 }));
    assert(rejected.isError && rejected.structuredContent?.code === "E_STANDARD_VIOLATION");
    assert.deepEqual(await result("road_list"), baseline);
    if (splitRollback) {
      const failed = CallToolResultSchema.parse(await client.callTool({ name: "road_lane_drop", arguments: request },
        CallToolResultSchema, { timeout: 60_000 }));
      assert(failed.isError);
      const state = failed.structuredContent?.data as
        { submitted?: boolean; rolled_back?: boolean; created_roads?: number } | undefined;
      assert(state?.submitted && state.rolled_back, JSON.stringify(failed.structuredContent));
      assert.equal(state.created_roads, 1);
      assert.deepEqual(await result("road_list"), baseline);
      assert.deepEqual(await result("road_get", { road_id: "1" }), original);
      console.log(JSON.stringify({ baseline, preview, rejected: rejected.structuredContent, failed: failed.structuredContent }, null, 2));
    } else {
      const edited = await result("road_lane_drop", request);
      assert.deepEqual(edited.sections, preview.sections);
      assert.equal(edited.road_id, "1");
      assert.equal(typeof edited.saved_as, "string");
      const downstream = edited.downstream_road_id as string;
      const connector = edited.connector_road_id as string;
      const parts = await Promise.all(["1", connector, downstream].map(async road_id =>
        await result("road_get", { road_id }) as Road));
      assert.deepEqual(parts.map(road => road.max_lane_count), [3, 3, 2]);
      assert.deepEqual(parts.slice(0, 2).map(road => road.length_m), [282, 281.25]);
      const distance = (a: Road["control_points"][0], b: Road["control_points"][0]) =>
        Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z);
      assert(distance(parts[0].control_points.at(-1)!, parts[1].control_points[0]) < 0.001);
      assert(distance(parts[1].control_points.at(-1)!, parts[2].control_points[0]) < 0.001);
      assert(distance(parts[0].control_points[0], original.control_points[0]) < 0.001);
      assert(distance(parts[2].control_points.at(-1)!, original.control_points.at(-1)!) < 0.001);
      const audit = await result("traffic_verify", { road_ids: ["1", connector, downstream],
        lane_routes: [laneRoute("1", -1, downstream, -1), laneRoute("1", -2, downstream, -2), laneRoute("1", -3, downstream, -2)] });
      const runtime = audit.runtime as { lane_routes: { reachable: boolean }[] };
      assert.deepEqual(runtime.lane_routes.map(route => route.reachable), [true, true, true]);
      assert.equal(audit.stuck_vehicles, 0);
      if (splitUndo) {
        const undone = await result("edit_undo");
        assert.equal(undone.restored_from, edited.backup);
        assert.deepEqual(await result("road_list"), baseline);
        assert.deepEqual(await result("road_get", { road_id: "1" }), original);
        console.log(JSON.stringify({ baseline, preview, edited, parts, audit, undone }, null, 2));
      } else {
        await result("camera_set", { location: { x: 120, y: 31, z: 15 }, arm_length_m: 430, yaw: 0, pitch: -88 });
        await image("img_alignment_split_accepted.png");
        console.log(JSON.stringify({ baseline, preview, edited, parts, audit }, null, 2));
      }
    }
  } else if (taperTraffic || taperWrite || taperUndo) {
    assert.deepEqual((baseline.roads as Road[]).map(road => road.road_id), ["0", "1", "2"]);
    let preview: Record<string, unknown> | undefined;
    let committed: Record<string, unknown> | undefined;
    let saved: Record<string, unknown> | undefined;
    const boundaries = [];
    const connectorBaseline = (baseline.roads as Road[]).find(road => road.road_id === "2");
    assert(connectorBaseline);
    const length = connectorBaseline.length_m;
    const template = oneWay ? "EXPWY_2L_SR" : "EXPWY_4L_26m";
    const tool = oneWay ? "road_lane_drop" : "road_set_cross_section";
    const transition = { shape: "SCurve", connector_road_id: "2" };
    const request = oneWay
      ? { road_id: "0", s_start_m: (baseline.roads as Road[])[0].length_m, dropped_lane_id: "-3", ...transition }
      : { road_id: "1", s_start_m: 0, cross_section: template, transition };
    if (taperWrite || taperUndo) {
      assert(length >= 281.25);
      if (oneWay) {
        for (const taper_length_m of [280.25, 281.25, 282.25]) {
          const plan = await result("road_validate", { operation: "road_lane_drop", road_id: "0", s_start_m: 100,
            dropped_lane_id: "-3", shape: "SCurve", taper_length_m });
          const tooShort = (plan.violations as { rule_id: string }[]).some(issue => issue.rule_id === "LD-TAPER");
          assert.equal(tooShort, taper_length_m < 281.25);
          boundaries.push({ taper_length_m, tooShort });
        }
      }
      const badRequest = oneWay ? { ...request, taper_length_m: 280.25 }
        : { ...request, transition: { ...transition, taper_length_m: 280.25 } };
      const badPreview = await result(tool, { ...badRequest, dry_run: true });
      assert.deepEqual((badPreview.violations as { rule_id: string; limit: number }[]).map(v => [v.rule_id, v.limit]),
        [["LD-TAPER", 281.25]]);
      const rejected = CallToolResultSchema.parse(await client.callTool({ name: tool,
        arguments: badRequest }, CallToolResultSchema, { timeout: 12_000 }));
      assert(rejected.isError && rejected.structuredContent?.code === "E_STANDARD_VIOLATION");
      assert.deepEqual(await result("road_list"), baseline);
      preview = await result(tool, { ...request, dry_run: true });
      assert.equal(preview.connector_road_id, "2");
      assert.deepEqual(preview.violations, []);
      committed = await result(tool, request);
      assert.deepEqual(committed.sections, preview.sections);
      assert.equal(typeof committed.backup, "string");
      if (taperUndo) {
        const undo = await result("edit_undo");
        assert.equal(undo.operation, oneWay ? "road.lane_drop" : "road.set_cross_section");
        assert.deepEqual(await result("road_list"), baseline);
        const restored = await result("road_get", { road_id: "1" }) as Road;
        assert.equal(restored.template_key, oneWay ? "EXPWY_3L_SR_34.5m_120" : "EXPWY_6L_34.5m");
        const restoredSave = await result("game_save");
        console.log(JSON.stringify({ baseline, boundaries, preview, committed, undo, restored, restoredSave }, null, 2));
      } else saved = await result("game_save");
    }
    if (!taperUndo) {
      const downstreamRoad = await result("road_get", { road_id: "1" }) as Road;
      assert.equal(downstreamRoad.template_key, template);
      assert.equal(downstreamRoad.max_lane_count, oneWay ? 2 : 4);
      const connector = await result("road_get", { road_id: "2" }) as Road;
      if (preview) {
        const [expected] = preview.sections as { s_end_m: number; xs: unknown }[];
        const [measured] = downstreamRoad.sections as { s_end_m: number; xs: unknown }[];
        assert(Math.abs(expected.s_end_m - measured.s_end_m) < 0.001);
        assert.deepEqual(expected.xs, measured.xs);
      }
      const removed = oneWay ? ["-3"] : ["5", "-5"];
      if (preview) {
        assert.deepEqual((preview.width_polys as Road["width_polys"]).map(poly => poly.lane_id), removed);
      }
      for (const lane of removed) {
        const poly = connector.width_polys.find(row => row.lane_id === lane && row.s0_m === 0);
        assert(poly);
        const at = (s: number) => poly.a + s * (poly.b + s * (poly.c + s * poly.d));
        assert(Math.abs(at(0) - 3.75) < 1e-6);
        assert(Math.abs(at(length / 2) - 1.875) < 1e-6);
        assert(Math.abs(at(length)) < 1e-6);
        const maximumRate = Math.abs(poly.b + length * poly.c + 0.75 * length * length * poly.d);
        if (length >= 281.25) assert(maximumRate <= 1 / 50 + 1e-8);
      }
      const routes = oneWay ? [laneRoute("0", -1, "1", -1), laneRoute("0", -2, "1", -2), laneRoute("0", -3, "1", -2),
        laneRoute("0", -1, "1", -2)] : [
          laneRoute("0", -3, "1", -3), laneRoute("0", -4, "1", -4), laneRoute("0", -5, "1", -4),
          laneRoute("100001", 3, "100000", 3), laneRoute("100001", 4, "100000", 4),
          laneRoute("0", -3, "2", -4),
        ];
      const audit = await result("traffic_verify", {
        road_ids: ["0", "1", "2"],
        lane_routes: [...routes, laneRoute("99999", 3, "99999", 3)],
      });
      assert(Number.isInteger(audit.stuck_vehicles));
      const runtime = audit.runtime as {
        scope: string; pending_vehicles: number; stuck_threshold_s: number;
        lane_routes: { reachable: boolean | null; graph_path: number[] }[];
        network: { junction_count: number; missing_driving_lane_references: number;
          junction_links: { from_road_id: string; from_lane_id: number }[] };
      };
      assert.equal(runtime.scope, "loaded_world");
      assert(Number.isInteger(runtime.pending_vehicles));
      assert.equal(runtime.stuck_threshold_s, 3);
      const reachable = oneWay ? [true, true, true, false, null] : [true, true, true, true, true, false, null];
      assert.deepEqual(runtime.lane_routes.map(route => route.reachable), reachable);
      assert(runtime.lane_routes.slice(0, oneWay ? 3 : 5).every(route => route.graph_path.length === 3));
      assert.equal(runtime.network.junction_count, 1);
      assert.deepEqual(runtime.network.junction_links.filter(link => link.from_road_id === "0")
        .map(link => link.from_lane_id).sort((a, b) => a - b), oneWay ? [-3, -2, -1] : [-5, -4, -3]);
      assert.equal(runtime.network.missing_driving_lane_references, 0);
      assert.equal(audit.stuck_vehicles, 0);
      if (length >= 281.25) {
        await result("camera_set", { location: { x: 55, y: 399, z: 14 }, arm_length_m: oneWay ? 345 : 450, yaw: 0, pitch: -88 });
        await image(`img_alignment_${oneWay ? "oneway_drop" : "taper"}_${taperWrite ? "accepted" : "reloaded"}.png`);
      }
      console.log(JSON.stringify({ baseline, boundaries, preview, committed, saved, downstreamRoad, connector, audit }, null, 2));
    }
  } else if (extension || extensionReload) {
    assert.deepEqual((baseline.roads as Road[]).map(road => road.road_id), ["0"]);
    const before = await result("road_get", { road_id: "0" }) as Road;
    if (extension) {
      assert(Math.abs(before.length_m - 524.11) < 0.02);
      const request = {
        extend_road_id: "0", road_class: "Expressway", design_speed_kmh: 120, cross_section: before.template_key,
        control_points: [before.control_points.at(-1), { x: 18.9, y: 600, z: 15.4 }],
      };
      const rejected = CallToolResultSchema.parse(await client.callTool({
        name: "road_create", arguments: {
          ...request, control_points: [request.control_points[0], { x: 100, y: 600, z: 15.4 }],
        },
      }, CallToolResultSchema, { timeout: 35_000 }));
      assert(rejected.isError && rejected.structuredContent?.code === "E_NATIVE_REJECTED");
      assert.deepEqual(await result("road_list"), baseline);
      console.log("rejected", JSON.stringify(rejected.structuredContent));
      const extended = await result("road_create", request);
      assert.equal(extended.road_id, "0");
      console.log("extended", JSON.stringify(extended));
      console.log("saved", JSON.stringify(await result("game_save")));
    }
    const road = await result("road_get", { road_id: "0" }) as Road;
    assert.equal(road.max_lane_count, 6);
    assert.equal(road.template_key, before.template_key);
    assert(road.length_m > 870 && road.length_m < 876);
    assert(road.control_points.at(-1)!.y > 597);
    assert.deepEqual(((await result("road_list")).roads as Road[]).map(item => item.road_id), ["0"]);
    if (extensionReload) await image("img_alignment_extend_road_reloaded.png");
    console.log(JSON.stringify({ road_id: road.road_id, length_m: road.length_m,
      control_points: road.control_points, max_lane_count: road.max_lane_count, link_coverage: road.link_coverage }));
  } else if (linearProfile || linearProfileReload) {
    const start = { x: 140, y: -160, z: 13 };
    const end = { x: 140, y: 160, z: 17.8 };
    let id = "1";
    if (linearProfile) {
      assert.deepEqual((baseline.roads as Road[]).map(road => road.road_id), ["0"]);
      const created = await result("road_create", {
        control_points: [start, end], road_class: "Expressway", design_speed_kmh: 120,
        cross_section: "EXPWY_6L_34.5m", elevation_mode: "LinearProfile",
      });
      id = String(created.road_id);
      console.log("created", JSON.stringify(created));
    }
    const road = await result("road_get", { road_id: id }) as Road;
    assert(road.length_m > 315 && road.length_m < 325);
    assert.equal(road.max_lane_count, 6);
    assert.equal(road.control_points.length, 2);
    assert(Math.abs(road.control_points[0].z - start.z) < 0.001);
    assert(Math.abs(road.control_points[1].z - end.z) < 0.001);
    const grade_pct = (road.control_points[1].z - road.control_points[0].z) / road.length_m * 100;
    assert(Math.abs(grade_pct - 1.5) < 0.03);
    if (linearProfile) {
      const saved = await result("game_save");
      const persisted = await result("road_get", { road_id: id }) as Road;
      assert.equal(persisted.link_coverage, "lane_section_successors");
      assert(Math.abs(persisted.control_points[0].z - start.z) < 0.001);
      assert(Math.abs(persisted.control_points[1].z - end.z) < 0.001);
      console.log("saved", JSON.stringify(saved));
    }
    if (linearProfileReload) {
      assert.equal(road.link_coverage, "lane_section_successors");
      await result("camera_set", { location: { x: 145, y: 0, z: 14 }, yaw: -32, pitch: -18, arm_length_m: 265 });
      await new Promise(resolve => setTimeout(resolve, 1200));
      await image("img_alignment_linear_profile_reloaded.png");
    }
    console.log(JSON.stringify({ road_id: id, length_m: road.length_m, control_points: road.control_points,
      grade_pct, link_coverage: road.link_coverage }));
  } else if (rampUndo || rampUndoReload) {
    assert.deepEqual((baseline.roads as Road[]).map(road => road.road_id), ["0"]);
    const before = await result("road_get", { road_id: "0" }) as Road;
    assert.deepEqual(before.ramp_connections, []);
    if (rampUndoReload) {
      assert.equal(before.sections.length, 1);
      assert.equal(before.max_lane_count, 6);
      const audit = await result("traffic_verify", { road_ids: ["0", "1"] });
      assert.deepEqual(audit.unavailable_road_ids, ["1"]);
      await image("img_alignment_ramp_undo_reloaded.png");
      console.log(JSON.stringify({ baseline, ramp_connections: before.ramp_connections, audit }, null, 2));
    } else {
      const ramp = await result("road_diverge", {
        road_id: "0", s_nose_m: 276, n_before: 3, n_main_after: 3, n_ramp: 1,
        ramp_design_speed_kmh: 70,
        ramp_control_points: [{ x: 10, y: 4, z: 14 }, { x: -65, y: 320, z: 14 }],
      });
      assert.equal(ramp.main_road_id, "0");
      const preview = await result("edit_undo", { dry_run: true });
      assert.equal(preview.operation, "road.diverge");
      const undone = await result("edit_undo");
      assert.equal(undone.operation, "road.diverge");
      assert.equal(typeof undone.restored_from, "string");
      const after = await result("road_get", { road_id: "0" }) as Road;
      assert.equal(after.length_m, before.length_m);
      assert.equal(after.template_key, before.template_key);
      assert.equal(after.max_lane_count, 6);
      assert.deepEqual(after.ramp_connections, []);
      await image("img_alignment_ramp_undo_reloaded.png");
      console.log(JSON.stringify({ ramp, preview, undone, remaining_lanes: after.max_lane_count }));
    }
  } else if (deletionReload) {
    assert.deepEqual((baseline.roads as Road[]).map(road => road.road_id), ["0"]);
    const main = (await result("road_get", { road_id: "0" })) as Road;
    assert(main.ramp_connections.some(c => c.ramp_road_id === "2" && Math.abs(c.native_station_m - 276) < 5));
    await image("img_alignment_delete_reloaded.png");
    console.log(JSON.stringify({ baseline, ramp_connections: main.ramp_connections }, null, 2));
  } else if (transactions) {
    assert.deepEqual((baseline.roads as Road[]).map(road => [road.road_id, road.max_lane_count]), [["0", 6], ["1", 4]]);
    const original = await result("road_get", { road_id: "1" }) as Road;
    const rejected = CallToolResultSchema.parse(await client.callTool({
      name: "road_delete", arguments: { road_id: "0", dry_run: true },
    }, CallToolResultSchema));
    assert(rejected.isError && rejected.structuredContent?.code === "E_NATIVE_REJECTED");
    const edited = await result("road_set_cross_section", {
      road_id: "1", s_start_m: 0, cross_section: "EXPWY_6L_34.5m", transition: {},
    });
    assert.equal((await result("road_get", { road_id: "1" })).max_lane_count, 6);
    const preview = await result("edit_undo", { dry_run: true });
    assert.equal(preview.operation, "road.set_cross_section");
    assert.equal((await result("road_get", { road_id: "1" })).max_lane_count, 6);
    const undoneTemplate = await result("edit_undo");
    const restored = await result("road_get", { road_id: "1" }) as Road;
    assert.equal(restored.max_lane_count, original.max_lane_count);
    assert.equal(restored.template_key, original.template_key);
    assert.equal(restored.length_m, original.length_m);
    console.log("undo_template", JSON.stringify({ edited, undoneTemplate }));
    await result("camera_set", { location: { x: 340, y: -35, z: 14 }, arm_length_m: 900 });
    await new Promise(resolve => setTimeout(resolve, 650));
    const created = await result("road_create", {
      road_class: "Expressway", design_speed_kmh: 120, cross_section: "EXPWY_6L_34.5m",
      control_points: [{ x: 300, y: -450, z: 14 }, { x: 300, y: -100, z: 14 }, { x: 430, y: 325, z: 14 }],
    });
    const curve = await result("road_get", { road_id: created.road_id }) as Road;
    assert(curve.length_m > 750 && curve.length_m < 850);
    const undoneRoad = await result("edit_undo");
    assert.equal(undoneRoad.operation, "road.create");
    assert.deepEqual(await result("road_list"), baseline);
    console.log("undo_create", JSON.stringify({ created, undoneRoad, length_m: curve.length_m }));
    const deletion = await result("road_delete", { road_id: "1", dry_run: true });
    assert(deletion.ok && deletion.dry_run);
    assert.deepEqual(await result("road_list"), baseline);
    const deleted = await result("road_delete", { road_id: "1" });
    assert(deleted.ok);
    assert.deepEqual(((await result("road_list")).roads as Road[]).map(road => road.road_id), ["0"]);
    await result("camera_set", { location: { x: 0, y: 0, z: 14 }, arm_length_m: 650 });
    const saved = await result("game_save");
    console.log("delete_road", JSON.stringify({ deleted, saved }));
  } else if (reloaded || rampTraffic) {
    assert.deepEqual((baseline.roads as Road[]).map(road => [road.road_id, road.max_lane_count]), [["0", 6], ["1", 4]]);
    const main = (await result("road_get", { road_id: "0" })) as Road;
    const narrowed = (await result("road_get", { road_id: "1" })) as Road;
    assert.equal(narrowed.template_key, "EXPWY_4L_26m");
    assert(main.ramp_connections.some(c => c.ramp_road_id === "2" && Math.abs(c.native_station_m - 276) < 5));
    const audit = await result("traffic_verify", {
      road_ids: ["0", "1", "2"],
      lane_routes: [-5, -4, -3].map(lane => laneRoute("0", lane, "2", -1)),
    });
    assert.equal(audit.local_link_gaps, 0);
    assert.equal(audit.checked_successors, 11);
    assert.deepEqual(audit.unavailable_road_ids, []);
    assert(Number.isInteger(audit.stuck_vehicles));
    const runtime = audit.runtime as {
      scope: string; stuck_threshold_s: number;
      lane_routes: { reachable: boolean | null; graph_path: number[] }[];
    };
    assert.equal(runtime.scope, "loaded_world");
    assert.equal(runtime.stuck_threshold_s, 3);
    assert.deepEqual(runtime.lane_routes.map(route => route.reachable), [true, false, false]);
    assert.equal(runtime.lane_routes[0].graph_path.length, 2);
    await image("img_alignment_reloaded.png");
    const samples = [];
    if (rampTraffic) {
      const start = performance.now();
      for (let sample = 0; sample <= 12; sample++) {
        await wait(Math.max(0, Math.ceil(start + sample * 10000 - performance.now())));
        const reading = await result("traffic_verify", { road_ids: ["0", "1", "2"] });
        const counters = reading.runtime as { pending_vehicles: number; stuck_threshold_s: number };
        assert.equal(counters.stuck_threshold_s, 3);
        assert.equal(reading.stuck_vehicles, 0);
        assert(Number.isInteger(counters.pending_vehicles));
        samples.push({ elapsed_s: (performance.now() - start) / 1000, stuck_vehicles: reading.stuck_vehicles,
          pending_vehicles: counters.pending_vehicles });
      }
      assert(samples.at(-1)!.elapsed_s >= 120);
    }
    console.log(JSON.stringify({ baseline, main, narrowed, audit, samples }, null, 2));
  } else {
    assert.deepEqual((baseline.roads as Road[]).map(road => road.road_id), ["0"]);
    const request = {
      control_points: [{ x: 140, y: -160, z: 14 }, { x: 140, y: 160, z: 14 }],
      road_class: "Expressway", design_speed_kmh: 120, cross_section: "EXPWY_6L_34.5m",
    };
    const steep = [{ x: 140, y: -160, z: 14 }, { x: 140, y: 160, z: 30 }];
    const dry = await result("road_create", { ...request, control_points: steep, dry_run: true });
    assert((dry.violations as { rule_id: string }[]).some(issue => issue.rule_id === "GRADE-MAX"));
    const rejected = CallToolResultSchema.parse(await client.callTool({
      name: "road_create", arguments: { ...request, control_points: steep },
    }, CallToolResultSchema, { timeout: 35_000 }));
    assert(rejected.isError && rejected.structuredContent?.code === "E_STANDARD_VIOLATION");
    assert.deepEqual(await result("road_list"), baseline);
    console.log("grade_rejection", JSON.stringify(rejected.structuredContent));
    const created = await result("road_create", request);
    assert.equal(created.standard_reference, "demo_game");
    console.log("created", JSON.stringify(created));
    assert.equal(typeof created.road_id, "string");
    const road = (await result("road_get", { road_id: created.road_id })) as Road;
    assert.equal(road.max_lane_count, 6);
    assert(Math.abs(road.length_m - 320) < 5);
    await image("img_alignment_auto_create.png");
    const edited = await result("road_set_cross_section", {
      road_id: created.road_id, s_start_m: 0, cross_section: "EXPWY_4L_26m", transition: {},
    });
    assert.equal(edited.road_id, created.road_id);
    console.log("cross_section", JSON.stringify(edited));
    const narrowed = (await result("road_get", { road_id: created.road_id })) as Road;
    assert.equal(narrowed.max_lane_count, 4);
    assert.equal(narrowed.template_key, "EXPWY_4L_26m");
    await image("img_alignment_auto_cross_section.png");
    const ramp = await result("road_diverge", {
      road_id: "0", s_nose_m: 276, n_before: 3, n_main_after: 3, n_ramp: 1,
      ramp_design_speed_kmh: 70,
      ramp_control_points: [{ x: 10, y: 4, z: 14 }, { x: -65, y: 320, z: 14 }],
    });
    assert.equal(ramp.main_road_id, "0");
    assert.equal(typeof ramp.ramp_road_id, "string");
    assert(Math.abs(Number(ramp.native_station_m) - 276) < 5);
    console.log("ramp", JSON.stringify(ramp));
    const main = (await result("road_get", { road_id: ramp.main_road_id })) as Road;
    assert(main.ramp_connections.some(connection => connection.ramp_road_id === ramp.ramp_road_id &&
      Math.abs(connection.native_station_m - 276) < 5));
    await image("img_alignment_auto_diverge.png");
    const saved = await result("game_save");
    assert.equal(typeof saved.slot, "number");
    console.log(JSON.stringify({ templates: templates.length, created, road, edited, narrowed, ramp, saved }, null, 2));
  }
} finally {
  await client.close();
}
