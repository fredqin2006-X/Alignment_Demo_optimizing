import { fileURLToPath } from "node:url";
import { randomUUID } from "node:crypto";
import { copyFile, mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { spawn, spawnSync, type ChildProcessWithoutNullStreams } from "node:child_process";
import { once } from "node:events";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { CallToolResultSchema } from "@modelcontextprotocol/sdk/types.js";
import { expect, test } from "vitest";
import Ajv from "ajv";
import { tools } from "../src/tools.js";

test("product version injection accepts numeric versions and only the -dev suffix", async () => {
  const root = await mkdtemp(join(tmpdir(), "alignment-version-"));
  try {
    const scripts = join(root, "src", "mcp-server", "scripts");
    const script = join(scripts, "product-version.mjs");
    const output = join(scripts, "..", "dist", "product-version.json");
    await mkdir(scripts, { recursive: true });
    await copyFile(new URL("../scripts/product-version.mjs", import.meta.url), script);
    for (const version of ["1.0.0", "1.1.0-dev"]) {
      await writeFile(join(root, "VERSION"), version + "\n");
      const result = spawnSync(process.execPath, [script], { encoding: "utf8" });
      expect(result.status, result.stderr).toBe(0);
      expect(JSON.parse(await readFile(output, "utf8"))).toBe(version);
    }
    for (const version of ["1.1.0-rc1", "1.1.0-alpha", "1.1.0+build", "1.1.0-DEV"]) {
      await writeFile(join(root, "VERSION"), version + "\n");
      const result = spawnSync(process.execPath, [script], { encoding: "utf8" });
      expect(result.status).toBe(1);
      expect(result.stderr).toContain("Invalid product VERSION");
      expect(JSON.parse(await readFile(output, "utf8"))).toBe("1.1.0-dev");
    }
  } finally { await rm(root, { recursive: true, force: true }); }
});

test("write output validation preserves a truncated native success receipt", () => {
  const receipt = {
    saved: true, name: "slot", slot: 1, checkpoint: { available: true, checkpoint_id: "op-1", reason: null },
    operation_id: "op-1", effect: "applied", data: { truncated: true },
    game_messages: [{ source: "message_box", message: "  中\n😀\u0000 ", ok_cancel: false, title: "", dialog_action: "acknowledged" }],
  };
  expect(tools.game_save.output.parse(receipt)).toEqual(receipt);
});

test("structure output preserves native placement that differs from the request", () => {
  const bridge = { type: "bridge", side: "left", native_array: "DataRows_Bridge_L", origin: "native_manual",
    start_m: 90.014601962557, end_m: 312.59660196256, center_m: 201.30560196256, preset_key: "BRG_RAMP_STD" };
  const receipt = {
    operation_id: "op-structure", effect: "partial", affected_road_ids: ["0"], game_messages: [],
    feedback: [], review_state: "not_evaluated", evaluation: { design_standard_logs: {}, coverage: [] },
    road_id: "0", backup: null, added: [bridge],
    structure: { road_id: "0", source: "native", station_unit: "m", segments: [bridge], unavailable: [] },
    readback_error: { message: "原生结构物区段位置与请求存在差异" },
  };
  expect(tools.road_structure_set.output.parse(receipt)).toEqual(receipt);
});

const pipe = () => process.platform === "win32"
  ? "\\\\.\\pipe\\alignment-test-" + randomUUID()
  : join(tmpdir(), "alignment-" + randomUUID() + ".sock");
async function setup(start: boolean, flags: string[] = [], mockEnv: Record<string, string> = {}) {
  const root = await mkdtemp(join(tmpdir(), "alignment-test-"));
  const env = { ...process.env, ALIGNMENT_PIPE: pipe(), ALIGNMENT_SCREENSHOT_ROOT: root } as Record<string, string>;
  const mockEnvironment = { ...env, ALIGNMENT_MOCK_REJECT_METHOD: "", ALIGNMENT_MOCK_NOT_APPLIED_METHOD: "", ...mockEnv };
  let mock: ChildProcessWithoutNullStreams | undefined;
  const client = new Client({ name: "alignment-tests", version: "1" });
  const transport = new StdioClientTransport({ command: process.execPath, args: ["dist/index.js"], env });
  const stopMock = async () => {
    if (mock && mock.exitCode === null && mock.signalCode === null) {
      const exited = once(mock, "exit");
      mock.kill();
      await exited;
      if (process.platform !== "win32") await rm(env.ALIGNMENT_PIPE, { force: true });
    }
  };
  const startMock = async () => {
    mock = spawn(process.execPath, ["dist/mock/index.js", ...flags], { env: mockEnvironment });
    await Promise.race([
      once(mock.stdout, "data"),
      once(mock, "exit").then(([code]) => { throw new Error("mock exited with " + code); }),
    ]);
  };
  const close = async () => {
    await client.close();
    await stopMock();
    await rm(root, { recursive: true, force: true });
  };
  try {
    if (start) await startMock();
    await client.connect(transport);
  } catch (error) { await close(); throw error; }
  return { client, close, startMock, stopMock, env };
}

const create = {
  control_points: [{ x: 0, y: 0, z: 0 }, { x: 1000, y: 0, z: 0 }],
  road_class: "Expressway", design_speed_kmh: 97, cross_section: "MOCK_3L",
};

test("published schemas match every advertised MCP tool", async () => {
  const { client, close } = await setup(true, ["--allow-write"], {
    ALIGNMENT_MOCK_EXE_SHA256: "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d",
  });
  try {
    const doc = JSON.parse(await readFile(new URL("../../../docs/protocol-schemas.json", import.meta.url), "utf8"));
    const contracts = JSON.parse(await readFile(new URL("../../bridge/build-contracts.json", import.meta.url), "utf8"));
    const contract = contracts["7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d"];
    const productVersion = (await readFile(new URL("../../../VERSION", import.meta.url), "utf8")).trim();
    const { tools } = await client.listTools();
    const status = (await client.callTool({ name: "game_status" })).structuredContent;
    expect(client.getServerVersion()?.version).toBe(productVersion);
    expect(status).toMatchObject({ product_version: productVersion, contract_hit: true, allow_write: true,
      level: "/Game/Maps/Levels/MapLevel05", contract_levels: ["MapLevel05"], contract_features: contract.features });
    expect(contract.features).toEqual(expect.arrayContaining(["road_connect", "road_diverge"]));
    expect(tools).toHaveLength(34);
    expect(tools.map(entry => entry.name).sort()).toEqual([...(status?.capabilities as string[])].sort());
    expect(tools.find(entry => entry.name === "road_diverge")?.inputSchema.properties).toHaveProperty("destination");
    expect(tools.some(entry => ["vehicle_trial_start", "vehicle_trial_abort"].includes(entry.name))).toBe(false);
    for (const method of ["vehicle_trial_start", "vehicle_trial_abort"]) {
      const reply = await client.callTool({ name: method, arguments: method.endsWith("abort") ? { run_id: "missing" } : {} });
      expect(reply).toMatchObject({ isError: true, structuredContent: { code: "E_GAME_STATE" } });
    }
    expect(Object.keys(doc.methods)).toHaveLength(tools.length + 1);
    expect(doc.methods["bridge.hello"]).toBeDefined();
    for (const tool of tools) {
      const spec = Object.values<{ tool?: string; params: object; result: object }>(doc.methods)
        .find(entry => entry.tool === tool.name)!;
      expect(spec.tool).toBe(tool.name);
      expect(tool.inputSchema).toEqual({ ...spec.params, type: "object" });
      expect(tool.outputSchema).toEqual({ type: "object", anyOf: [
        spec.result, doc.error,
      ] });
    }
    const call = async (name: string, args: Record<string, unknown> = {}) => {
      const reply = await client.callTool({ name, arguments: args });
      expect(reply.isError, JSON.stringify(reply.structuredContent)).not.toBe(true);
      return reply.structuredContent;
    };
    const from = await call("road_create", create);
    expect(await call("road_structure_get", { road_id: from?.road_id })).toMatchObject({
      road_id: from?.road_id, source: "native", station_unit: "m", unavailable: [],
      segments: [{ type: "subgrade", start_m: 0, end_m: 1000, side: "right", origin: "unavailable" }],
    });
    expect(await call("road_profile_get", { road_id: from?.road_id })).toMatchObject({
      road_id: from?.road_id, source: "FCloRoad.Elevations", profile: { status: "available",
        points: [{ s_cm: 0, z_cm: 0 }, { s_cm: 100000, z_cm: 0 }],
        curves: [{ s_cm: 0, b: 0 }], radius: { status: "unavailable" } },
    });
    const target = { road_id: from?.road_id };
    expect(await call("road_profile_set", { ...target, action: "add", station_m: 500, dry_run: true }))
      .toEqual({ dry_run: true, ready: true });
    expect(await call("road_profile_set", { ...target, action: "add", station_m: 500 }))
      .toMatchObject({ effect: "applied", profile: { points: [{ s_cm: 0 }, { s_cm: 50000 }, { s_cm: 100000 }] } });
    expect(await call("road_profile_set", { ...target, action: "move", point_index: 1, elevation_m: 8 }))
      .toMatchObject({ effect: "applied", profile: { points: [{ z_cm: 0 }, { z_cm: 800 }, { z_cm: 0 }] } });
    expect(await call("road_profile_set", { ...target, action: "set_radius", point_index: 1, radius_m: 1500 }))
      .toMatchObject({ effect: "applied", profile: { radius: { points: [{ radius_cm: 150000 }] } } });
    expect((await client.callTool({ name: "edit_undo", arguments: { dry_run: true } })).structuredContent?.code).toBe("E_GAME_STATE");
    expect(await call("road_profile_set", { ...target, action: "remove", point_index: 1 }))
      .toMatchObject({ effect: "applied", profile: { points: [{ s_cm: 0 }, { s_cm: 100000 }] } });
    expect(await call("road_structure_set", { ...target, kind: "bridge", start_m: 250, end_m: 410, preset_key: "BRG_RAMP_STD" }))
      .toMatchObject({ effect: "applied", added: [{ type: "bridge", side: "left" }, { type: "bridge", side: "right" }],
        structure: { road_id: from?.road_id, station_unit: "m" } });
    const to = await call("road_create", { ...create, control_points: [{ x: 1200, y: 0, z: 0 }, { x: 1800, y: 0, z: 0 }] });
    expect(await call("road_crossings", { road_ids: [from?.road_id, to?.road_id] })).toMatchObject({
      crossings: [], unavailable_roads: [{road_id: from?.road_id}, {road_id: to?.road_id}],
      footprint_overlap: {polygons: "unavailable", area_m2: "unavailable"},
    });
    expect(await call("design_review")).toMatchObject({coverage: {geometry_facts: expect.stringContaining("road_crossings")}});
    expect(await call("game_save")).toMatchObject({ checkpoint: { available: true } });
    const args = { from_road_id: from?.road_id, to_road_id: to?.road_id, from_end: "tail", to_end: "head" };
    expect(await call("road_connect", { ...args, dry_run: true })).toEqual({ dry_run: true, ready: true });
    const receipt = await call("road_connect", args);
    expect(receipt).toMatchObject({ effect: "applied", verification: "native_records", road_id: "mock-3", backup: null,
      from_road_id: from?.road_id, to_road_id: to?.road_id, affected_road_ids: [from?.road_id, to?.road_id, "mock-3"] });
    expect(await call("road_get", { road_id: receipt?.road_id })).toMatchObject({ road_id: "mock-3", length_m: 200 });
  } finally { await close(); }
});

test("the teaching map is outside the publish contract, including with writes enabled", async () => {
  const { client, close } = await setup(true, ["--allow-write"], {
    ...selectionBuild, ALIGNMENT_MOCK_MAP: "MapLevel04",
  });
  try {
    const status = (await client.callTool({ name: "game_status" })).structuredContent;
    expect(status).toMatchObject({ level: "/Game/Maps/Levels/MapLevel04", level_supported: false, allow_write: false });
    expect((await client.listTools()).tools.map(entry => entry.name).sort()).toEqual([...(status?.capabilities as string[])].sort());
    expect((await client.callTool({ name: "road_create", arguments: create })).structuredContent?.code).toBe("E_GAME_STATE");
    expect((await client.callTool({ name: "road_profile_get", arguments: { road_id: "0" } })).structuredContent?.code).toBe("E_GAME_STATE");
    expect((await client.callTool({ name: "road_structure_get", arguments: { road_id: "0" } })).structuredContent?.code).toBe("E_GAME_STATE");
    expect((await client.callTool({ name: "road_crossings", arguments: { road_ids: ["0", "1"] } })).structuredContent?.code).toBe("E_GAME_STATE");
  } finally { await close(); }
});

test("MCP SDK client invokes every legacy-contract capability over the mock pipe", async () => {
  const { client, close } = await setup(true, ["--allow-write"]);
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
    const status = (await call("game_status")).structuredContent;
    expect(status?.mode).toBe("mock");
    await call("camera_get");
    expect((await call("camera_set", { arm_length_m: 245 })).structuredContent?.arm_length_m).toBe(245);
    await call("camera_move", { dx_m: 1, dy_m: 2, dz_m: 3, frame: "view" });
    await call("camera_orbit", { dyaw_deg: 12, dpitch_deg: -4 });
    await call("camera_zoom", { factor: 0.9 });
    await call("camera_focus", { point: { x: 3, y: 2, z: 1 } });
    expect((await call("view_screenshot")).content.some(x => x.type === "image")).toBe(true);
    const rows = (await call("cross_section_templates")).structuredContent?.templates;
    expect(rows).toMatchObject([
      { TypeCode: "MOCK_3L", key: "MOCK_3L", SectionExpr: "(T3.75*3)", TemplateName: "模拟三车道" },
      { TypeCode: "MOCK_2L", key: "MOCK_2L" },
      { TypeCode: "", key: "", SectionExpr: "", IsHideUI: true },
    ]);
    expect(rows).not.toEqual(expect.arrayContaining([expect.objectContaining({ lanes: expect.anything() })]));
    await call("terrain_sample", { points: [{ x: 1, y: 2 }] });
    expect((await call("road_list")).structuredContent?.roads).toEqual([]);
    const ready = { dry_run: true, ready: true };
    const dry = async (name: string, args = {}) =>
      expect((await call(name, { ...args, dry_run: true })).structuredContent).toEqual(ready);
    await dry("road_create", create);
    expect((await call("road_list")).structuredContent).toEqual({ roads: [] });
    const created = (await call("road_create", create)).structuredContent;
    await call("operation_get", { operation_id: created?.operation_id });
    const road_id = created?.road_id;
    expect(road_id).toBeTypeOf("string");
    const original = (await call("road_get", { road_id })).structuredContent;
    expect(original?.design_speed_kmh).toBe(97);
    expect((await client.callTool({ name: "cross_section_apply", arguments: { road_id, template_key: "MOCK_2L" } })).structuredContent?.code).toBe("E_GAME_STATE");
    const section = (await call("cross_section_get", { road_id })).structuredContent;
    expect(section).toMatchObject({ road_id, template_key: "MOCK_3L", lanes: [-1, -2, -3].map(id => ({
      id, type: 1, width: 3.75, height: 0, GuardrailParam: { Index: -1 },
      LaneMarkParam: { MarkerType: 0 }, GreenBeltParam: { Key: "None" },
    })) });
    expect((await client.callTool({ name: "cross_section_select", arguments: { template_key: "MOCK_3L" } })).structuredContent?.code).toBe("E_GAME_STATE");
    expect((await call("cross_section_get", { road_id })).structuredContent).toEqual(section);
    const diverge = {
      road_id, s_nose_m: 600, n_before: 8, n_main_after: 2, n_ramp: 1, ramp_design_speed_kmh: 60,
      ramp_control_points: [{ x: 600, y: 10, z: 0 }, { x: 810, y: 80, z: 0 }],
    };
    await dry("road_diverge", diverge);
    await dry("road_delete", { road_id });
    await dry("edit_undo");
    await dry("game_save");
    expect((await call("road_get", { road_id })).structuredContent).toEqual(original);
    expect((await call("road_list")).structuredContent?.roads).toHaveLength(1);
    expect((await call("road_diverge", diverge)).structuredContent?.ramp_road_id).toBe("mock-2");
    await call("traffic_verify", { road_ids: [road_id] });
    expect((await call("game_save")).structuredContent?.name).toBe("Mock_Save_1");
    await call("road_delete", { road_id });
    expect((await client.callTool({ name: "cross_section_get", arguments: { road_id } })).structuredContent?.code).toBe("E_NOT_FOUND");
    expect((await call("edit_undo")).structuredContent?.operation).toBe("road_delete");
    expect((await call("cross_section_get", { road_id })).structuredContent).toEqual(section);
    expect([...called].sort()).toEqual((status?.capabilities as string[]).sort());
    expect(listing.tools.map(tool => tool.name).sort()).toEqual([...(status?.capabilities as string[])].sort());
  } finally { await close(); }
}, 15_000);

const selectionBuild = { ALIGNMENT_MOCK_EXE_SHA256: "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d" };

test.each([false, true])("public checkpoint reload and operation recovery, incomplete=%s", async incomplete => {
  const { client, close } = await setup(true, ["--allow-write"], {
    ...selectionBuild, ALIGNMENT_MOCK_INCOMPLETE_RELOAD: incomplete ? "1" : "0",
  });
  try {
    const call = async (name: string, args: Record<string, unknown> = {}) =>
      (await client.callTool({ name, arguments: args })).structuredContent!;
    expect((await client.listTools()).tools.map(t => t.name)).toContain("game_reload_checkpoint");
    const first = await call("road_create", create);
    const save = await call("game_save");
    const target = { save_operation_id: save.operation_id };
    expect((await call("game_reload_checkpoint", { ...target, slot: 1 })).code).toBe("E_BAD_PARAMS");
    expect((await call("game_reload_checkpoint", { save_operation_id: first.operation_id })).code).toBe("E_NOT_FOUND");
    expect((await call("game_reload_checkpoint", { save_operation_id: "another-session" })).code).toBe("E_NOT_FOUND");
    await call("road_delete", { road_id: first.road_id });
    const reload = await call("game_reload_checkpoint", target);
    const op = incomplete ? (reload.data as {operation_id: string}).operation_id : reload.operation_id;
    if (incomplete) expect(reload).toMatchObject({ code: "E_TIMEOUT", data: { effect: "unknown" } });
    else expect(reload).toMatchObject({ ...target, reloaded: true, slot: save.slot, name: save.name, road_ids: [first.road_id] });
    expect(await call("game_reload_checkpoint", target)).toMatchObject({
      code: "E_GAME_STATE", data: { reload_operation_id: op },
    });
    expect(await call("operation_get", { operation_id: op })).toMatchObject({
      receipt: incomplete ? { error: { data: { effect: "unknown" } } } : { result: { reloaded: true } },
      current_readback: { result: { reload_status: incomplete ? "unknown" : "verified", roads: [{ road_id: first.road_id }] } },
    });
    if (!incomplete) {
      expect(await call("road_create", { ...create, dry_run: true })).toMatchObject({ ready: true });
      expect(await call("game_reload_checkpoint", target)).toMatchObject({ code: "E_GAME_STATE", data: { reload_operation_id: op } });
      expect(await call("road_create", create)).toMatchObject({ effect: "applied" });
      const repeated = await call("game_reload_checkpoint", target);
      expect(repeated).toMatchObject({ ...target, reloaded: true, road_ids: [first.road_id] });
      expect(repeated.operation_id).not.toBe(op);
      expect(await call("game_reload_checkpoint", target)).toMatchObject({
        code: "E_GAME_STATE", data: { reload_operation_id: repeated.operation_id },
      });
    }
  } finally { await close(); }
});
test("selects only the active template on the new contract", async () => {
  const { client, close } = await setup(true, ["--allow-write"], selectionBuild);
  try {
    await client.listTools();
    const select = async (args: Record<string, unknown>) =>
      (await client.callTool({ name: "cross_section_select", arguments: args })).structuredContent;
    expect((await client.callTool({ name: "game_status" })).structuredContent?.capabilities).toContain("cross_section_select");
    expect(await select({ template_key: "absent" })).toMatchObject({ code: "E_NOT_FOUND" });
    expect(await select({ template_key: "MOCK_3L", road_id: "0" })).toMatchObject({ code: "E_BAD_PARAMS" });
    expect(await select({ template_key: "MOCK_3L", dry_run: true })).toEqual({ dry_run: true, ready: true });
    expect(await select({ template_key: "MOCK_3L", backup: "slot" })).toMatchObject({
      previous_key: "", selected_key: "MOCK_3L", backup: "Mock_Backup_1", game_messages: [],
    });
    expect(await select({ template_key: "" })).toMatchObject({ previous_key: "MOCK_3L", selected_key: "" });
    expect((await client.callTool({ name: "road_list" })).structuredContent).toEqual({ roads: [] });
  } finally { await close(); }
});

test("cross-section reads use distinct engine and world scopes with writes disabled", async () => {
  const { client, close } = await setup(true, ["--outside-level"]);
  try {
    const status = await client.callTool({ name: "game_status" });
    expect(status.structuredContent?.capabilities).toEqual(expect.arrayContaining(["cross_section_templates", "cross_section_get"]));
    expect((await client.callTool({ name: "cross_section_templates" })).isError).not.toBe(true);
    const get = (args: Record<string, unknown>) => client.callTool({ name: "cross_section_get", arguments: args });
    expect((await get({ road_id: "0" })).structuredContent?.code).toBe("E_GAME_STATE");
    expect((await get({ road_id: 0 })).structuredContent?.code).toBe("E_BAD_PARAMS");
  } finally { await close(); }
});

test("same MCP session reconnects after the mock bridge disappears and restarts", async () => {
  const { client, startMock, stopMock, close } = await setup(true);
  try {
    const status = () => client.callTool({ name: "game_status" });
    expect((await status()).structuredContent?.mode).toBe("mock");
    await stopMock();
    expect((await status()).structuredContent?.code).toBe("E_NOT_CONNECTED");
    await startMock();
    await expect.poll(async () => (await status()).structuredContent?.mode, { timeout: 4000 }).toBe("mock");
  } finally { await close(); }
}, 10_000);

test.each([
  [[], "E_WRITE_DISABLED"],
  [["--allow-write", "--unverified-build"], "E_VERSION_MISMATCH"],
  [["--allow-write", "--editor-busy"], "E_GAME_STATE"],
  [["--allow-write", "--outside-level"], "E_GAME_STATE"],
] as const)("gates committed writes and dry runs with flags %j", async (flags, code) => {
  const { client, close } = await setup(true, [...flags]);
  try {
    for (const dry_run of [true, false]) {
      const result = await client.callTool({ name: "road_create", arguments: { ...create, dry_run } });
      expect(result.isError).toBe(true);
      expect(result.structuredContent?.code).toBe(code);
    }
    expect((await client.callTool({ name: "road_list" })).structuredContent).toEqual({ roads: [] });
  } finally { await close(); }
});

test.each([
  "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d",
  "88f4b97770fdda3aa11859eb2d37fa1b301c2902a153ed147dae527c3b797402",
  "a".repeat(64),
])("reports and enforces the selected build contract with writing off (%s)", async digest => {
  const contracts: Record<string, { levels: string[]; features: string[] }> = JSON.parse(
    await readFile(new URL("../../bridge/build-contracts.json", import.meta.url), "utf8"),
  );
  const entry = contracts[digest];
  const { client, close } = await setup(true, [], { ALIGNMENT_MOCK_EXE_SHA256: digest });
  try {
    const status = (await client.callTool({ name: "game_status" })).structuredContent;
    expect(status).toMatchObject({
      executable_sha256: digest, contract_hit: !!entry, executable_verified: !!entry,
      contract_features: entry?.features ?? [], contract_levels: entry?.levels ?? [],
      level_supported: !!entry?.levels.includes("MapLevel05"), allow_write: false,
    });
    const caps = status?.capabilities as string[];
    expect(caps).toEqual(expect.arrayContaining(["road_get", "camera_move", "view_screenshot"]));
    expect(caps).not.toContain("game_save");
    const traffic = await client.callTool({ name: "traffic_verify", arguments: {} });
    if (entry?.features.includes("traffic_verify")) {
      expect(caps).toContain("traffic_verify");
      expect(traffic.isError).not.toBe(true);
    } else {
      expect(caps).not.toContain("traffic_verify");
      expect(traffic.structuredContent?.code).toBe("E_GAME_STATE");
    }
    const save = await client.callTool({ name: "game_save", arguments: { dry_run: true } });
    const denial = !entry ? "E_VERSION_MISMATCH" : entry.features.includes("game_save") ? "E_WRITE_DISABLED" : "E_GAME_STATE";
    expect(save.structuredContent?.code).toBe(denial);
  } finally { await close(); }
});

test("rejects malformed input and checks dry-run targets", async () => {
  const { client, close } = await setup(true, ["--allow-write"]);
  try {
    const check = async (name: string, args: Record<string, unknown>, code: string) => {
      const result = await client.callTool({ name, arguments: { ...args, dry_run: true } });
      expect(result.isError).toBe(true);
      expect(result.structuredContent?.code).toBe(code);
    };
    await check("road_create", { ...create, design_speed_kmh: "97" }, "E_BAD_PARAMS");
    await check("road_create", { ...create, extend_road_id: "absent" }, "E_NOT_FOUND");
    await check("road_create", { ...create, cross_section: "absent" }, "E_NOT_FOUND");
    await check("road_delete", { road_id: "absent" }, "E_NOT_FOUND");
    await check("edit_undo", {}, "E_NOT_FOUND");
  } finally { await close(); }
});

test("lost write reply times out, then MCP queries the committed road without replaying", async () => {
  const { client, close } = await setup(true, ["--allow-write"], { ALIGNMENT_MOCK_LOSE_REPLY: "road.create" });
  try {
    const timedOut = await client.callTool({ name: "road_create", arguments: create }, CallToolResultSchema, { timeout: 40_000 });
    expect(timedOut.isError).toBe(true);
    expect(timedOut.structuredContent).toMatchObject({ code: "E_TIMEOUT", data: { effect: "unknown", operation_id: expect.any(String) } });
    const { operation_id } = timedOut.structuredContent!.data as { operation_id: string };
    const get = async () => (await client.callTool({ name: "operation_get", arguments: { operation_id } })).structuredContent;
    await expect.poll(get).toMatchObject({
      operation_id, method: "road.create", receipt: { result: { operation_id, effect: "applied", road_id: "mock-1", backup: null } },
      current_readback: { result: { roads: [{ road_id: "mock-1" }] } },
    });
    await client.callTool({ name: "road_delete", arguments: { road_id: "mock-1" } });
    expect(await get()).toMatchObject({ receipt: { result: { road_id: "mock-1" } }, current_readback: { result: { roads: [] } } });
    expect((await client.callTool({ name: "operation_get", arguments: { operation_id: "missing" } })).structuredContent?.code).toBe("E_NOT_FOUND");
  } finally { await close(); }
}, 45_000);


test("WP4 candidate reads per-road sources and scopes trial writes over the mock pipe", async () => {
  const candidate = new URL("../../../evidence/mcp3/WP4/candidate-contracts.json", import.meta.url);
  const env = { ...selectionBuild, ALIGNMENT_MOCK_CONTRACTS: fileURLToPath(candidate) };
  const { client, close } = await setup(true, ["--allow-write"], env);
  try {
    expect((await client.listTools()).tools.map(tool => tool.name)).toEqual(expect.arrayContaining(["vehicle_trial_start", "vehicle_trial_abort"]));
    const call = async (name: string, args: Record<string, unknown> = {}) =>
      (await client.callTool({ name, arguments: args })).structuredContent!;
    const road = await call("road_create", create);
    const evaluation = await call("road_evaluate", { road_id: road.road_id });
    expect(evaluation).toMatchObject({ design_standard_logs: { getter: { ok: true, value: [] } },
      quality_items: { ok: true }, quantity_report: { ok: false }, coverage: { verdict: "not_evaluated" } });
    const started = await call("vehicle_trial_start");
    expect(started).toMatchObject({ effect: "applied", coverage: { scope: "trial_only", route_id: "NearbyOd",
      route_version: 0, road_version_known: false }, verdict: "not_evaluated" });
    expect(await call("vehicle_trial_get", {run_id: started.run_id})).toMatchObject({run_id: started.run_id});
    expect(await call("vehicle_trial_abort", {run_id: started.run_id})).toMatchObject({
      snapshot: {RunState: 5, EndReason: 7}, verdict: "not_evaluated"});
    expect(await call("vehicle_trial_get", {run_id: started.run_id})).toMatchObject({
      run_id: started.run_id, observation: "historical", verdict: "not_evaluated", snapshot: {EndReason: 7}});
    const next = await call("vehicle_trial_start");
    expect(next.run_id).not.toEqual(started.run_id);
    expect(await call("vehicle_trial_abort", {run_id: started.run_id})).toMatchObject({code: "E_NOT_FOUND"});
    expect(await call("vehicle_trial_get", {run_id: next.run_id})).toMatchObject({snapshot: {RunState: 3}});
  } finally { await close(); }
}, 15_000);

test("pending write, issues verdict, reconnect, scoped acknowledgement and confirmed retirement", async () => {
  const {client,close,env}=await setup(true,["--allow-write"],{...selectionBuild, ALIGNMENT_MOCK_FEEDBACK_METHOD:"road.create"});
  const reader=new Client({name:"wp3-reconnect",version:"1"});
  try {
    const write=await client.callTool({name:"road_create",arguments:create},CallToolResultSchema);
    expect(write.isError).not.toBe(true);
    expect(write.structuredContent).toMatchObject({effect:"applied",review_state:"pending",
      feedback:[{message:"匝道长度不足",native_severity:null}]});
    expect(write.content[0]).toMatchObject({type:"text", text:expect.stringMatching(/^游戏反馈（已生效，待处理）：\n/)});
    const id=String(write.structuredContent!.road_id);
    await client.close();
    await reader.connect(new StdioClientTransport({command:process.execPath,args:["dist/index.js"],env}));
    const call=(name:string,args:Record<string,unknown>={})=>reader.callTool({name,arguments:args},CallToolResultSchema);
    const review=await call("design_review",{road_ids:[id]});
    expect(review.isError).toBe(true);
    expect(review.structuredContent).toMatchObject({code:"E_DESIGN_REVIEW_PENDING",data:{verdict:"issues",
      issues:[{message:"匝道长度不足"}],coverage:{native_reads:[{road_id:id,status:"read",design_standard_logs:[]}]}}});
    const item=(write.structuredContent!.feedback as {feedback_id:string}[])[0];
    const saved = await call("game_save");
    expect(saved.isError).not.toBe(true);
    const checkpoint = {save_operation_id: saved.structuredContent!.operation_id};
    const ack={feedback_id:item.feedback_id,reason:"原文已核阅"};
    expect((await call("feedback_ack",ack)).structuredContent).toMatchObject(ack);
    expect((await call("feedback_ack",ack)).structuredContent).toMatchObject(ack);
    expect((await call("design_review")).structuredContent).toMatchObject({verdict:"not_evaluated",
      issues:[],accepted_by_caller:[{reason:ack.reason,native_severity:null}]});
    await call("road_delete",{road_id:id});
    expect((await call("design_review")).structuredContent).toMatchObject({verdict:"not_evaluated",issues:[],accepted_by_caller:[]});
    expect((await call("feedback_ack",ack)).structuredContent).toMatchObject({code:"E_NOT_FOUND"});
    expect((await call("game_reload_checkpoint",checkpoint)).structuredContent).toMatchObject({
      reloaded:true, road_ids:[id],
    });
    expect((await call("design_review")).structuredContent).toMatchObject({code:"E_DESIGN_REVIEW_PENDING",
      data:{issues:[{feedback_id:item.feedback_id,message:"匝道长度不足"}],accepted_by_caller:[]}});
  } finally {await reader.close();await close();}
});
