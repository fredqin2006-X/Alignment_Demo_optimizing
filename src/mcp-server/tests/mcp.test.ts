import { randomUUID } from "node:crypto";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { spawn, type ChildProcessWithoutNullStreams } from "node:child_process";
import { once } from "node:events";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { CallToolResultSchema } from "@modelcontextprotocol/sdk/types.js";
import { expect, test } from "vitest";
import Ajv from "ajv";

const pipe = () => process.platform === "win32"
  ? "\\\\.\\pipe\\alignment-test-" + randomUUID()
  : join(tmpdir(), "alignment-" + randomUUID() + ".sock");
async function setup(start: boolean, write = false) {
  const root = await mkdtemp(join(tmpdir(), "alignment-test-"));
  const env = { ...process.env, ALIGNMENT_PIPE: pipe(), ALIGNMENT_SCREENSHOT_ROOT: root } as Record<string, string>;
  let mock: ChildProcessWithoutNullStreams | undefined;
  const client = new Client({ name: "alignment-tests", version: "1" });
  const transport = new StdioClientTransport({ command: process.execPath, args: ["dist/index.js"], env });
  const close = async () => {
    await client.close();
    if (mock && mock.exitCode === null && mock.signalCode === null) {
      const exited = once(mock, "exit");
      mock.kill();
      await exited;
    }
    await rm(root, { recursive: true, force: true });
  };
  try {
    if (start) {
      mock = spawn(process.execPath, ["dist/mock/index.js", ...(write ? ["--allow-write"] : [])], { env });
      await Promise.race([
        once(mock.stdout, "data"),
        once(mock, "exit").then(([code]) => { throw new Error("mock exited with " + code); }),
      ]);
    }
    await client.connect(transport);
  } catch (error) { await close(); throw error; }
  return { client, close };
}

const create = {
  control_points: [{ x: 0, y: 0, z: 0 }, { x: 1000, y: 0, z: 0 }],
  road_class: "Expressway", design_speed_kmh: 120, cross_section: "MOCK_3L",
};
const lane = (i: number) => ({ id: "L" + i, width_m: 3.75, type: "Driving" });
const xs = { left: [], right: [lane(1), lane(2), lane(3)] };

test("published schema validates and covers its source references", async () => {
  const [schema, table] = await Promise.all(["schema", "cn-road-standards"].map(async file =>
    JSON.parse(await readFile(new URL("../../../standards/" + file + ".json", import.meta.url), "utf8")),
  ));
  const validate = new Ajv().compile(schema);
  expect(validate(table)).toBe(true);
  const sources = table.sources.map((source: { id: string }) => source.id);
  expect(table.rules.every((rule: { source: string }) => sources.includes(rule.source))).toBe(true);
  expect(table.rules.filter((rule: { verified: boolean }) => !rule.verified)
    .map((rule: { id: string }) => rule.id)).toEqual(["LD-SIDE", "LA-TAPER"]);
});

test("MCP SDK client invokes all 22 tools over the mock pipe", async () => {
  const { client, close } = await setup(true, true);
  try {
    const listing = await client.listTools();
    const called = new Set<string>();
    const call = async (name: string, args: Record<string, unknown> = {}) => {
      called.add(name);
      const response = await client.callTool({ name, arguments: args }, CallToolResultSchema);
      expect(response.isError, name + ": " + JSON.stringify(response.content)).not.toBe(true);
      const spec = listing.tools.find(spec => spec.name === name);
      expect(spec?.outputSchema).toBeDefined();
      expect(new Ajv({ strict: false }).validate(spec!.outputSchema!, response.structuredContent)).toBe(true);
      return response;
    };
    expect((await call("game_status")).structuredContent?.mode).toBe("mock");
    await call("camera_get");
    expect((await call("camera_set", { arm_length_m: 245 })).structuredContent?.arm_length_m).toBe(245);
    await call("camera_move", { dx_m: 1, dy_m: 2, dz_m: 3, frame: "view" });
    await call("camera_orbit", { dyaw_deg: 12, dpitch_deg: -4 });
    await call("camera_zoom", { factor: 0.9 });
    await call("camera_focus", { point: { x: 3, y: 2, z: 1 } });
    expect((await call("view_screenshot")).content.some(x => x.type === "image")).toBe(true);
    await call("cross_section_templates");
    await call("terrain_sample", { points: [{ x: 1, y: 2 }] });
    await call("standards_get", { road_class: "Expressway", design_speed_kmh: 120 });
    await call("road_validate", { operation: "road_create", ...create });
    expect((await call("road_list")).structuredContent?.roads).toEqual([]);
    const preview = (await call("road_create", { ...create, dry_run: true })).structuredContent;
    const created = (await call("road_create", create)).structuredContent;
    const road_id = created?.road_id;
    expect(road_id).toBeTypeOf("string");
    expect((await call("road_get", { road_id })).structuredContent?.sections).toEqual(preview?.sections);
    await call("road_diverge", {
      road_id, s_nose_m: 600, n_before: 3, n_main_after: 2, n_ramp: 1, ramp_design_speed_kmh: 60,
      ramp_control_points: [{ x: 600, y: 10, z: 0 }, { x: 810, y: 80, z: 0 }],
    });
    await call("road_lane_drop", { road_id, s_start_m: 700, taper_length_m: 190, dry_run: true });
    await call("road_set_cross_section", { road_id, s_start_m: 800, cross_section: xs, transition: {} });
    await call("traffic_verify", { road_ids: [road_id] });
    await call("game_save");
    await call("road_delete", { road_id });
    expect((await call("edit_undo")).structuredContent?.operation).toBe("road_delete");
    expect([...called].sort()).toEqual(listing.tools.map(t => t.name).sort());
    expect(listing.tools).toHaveLength(22);
  } finally { await close(); }
}, 15_000);

test("reports a disconnected bridge", async () => {
  const { client, close } = await setup(false);
  try {
    const result = await client.callTool({ name: "game_status" });
    expect(result.isError).toBe(true);
    expect(result.structuredContent).toMatchObject({ code: "E_NOT_CONNECTED" });
  } finally { await close(); }
});

test("disables committed writes and preserves dry run", async () => {
  const { client, close } = await setup(true);
  try {
    const result = await client.callTool({ name: "road_create", arguments: create });
    expect(result.structuredContent).toMatchObject({ code: "E_WRITE_DISABLED" });
    const preview = await client.callTool({ name: "road_create", arguments: { ...create, dry_run: true } });
    expect(preview.isError).not.toBe(true);
    expect(preview.structuredContent).toMatchObject({ violations: [] });
    expect((await client.callTool({ name: "road_list" })).structuredContent).toEqual({ roads: [] });
  } finally { await close(); }
});

