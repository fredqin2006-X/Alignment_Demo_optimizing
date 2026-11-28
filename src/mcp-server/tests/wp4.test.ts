
import { afterAll, beforeAll, expect, test, vi } from "vitest";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { CallToolResultSchema } from "@modelcontextprotocol/sdk/types.js";
import { MockGame } from "../src/mock/state.js";
import { productVersion } from "../src/product-version.js";

const bridge = vi.hoisted(() => ({ request: vi.fn(), transport: vi.fn() }));
vi.mock("../src/rpc.js", async importOriginal => ({
  ...await importOriginal<typeof import("../src/rpc.js")>(),
  BridgeClient: class {
    request = bridge.request;
    close() {}
  },
}));
vi.mock("@modelcontextprotocol/sdk/server/stdio.js", () => ({
  StdioServerTransport: function () { return bridge.transport(); },
}));

const client = new Client({ name: "wp4-offline", version: "1" });
beforeAll(async () => {
  const [clientTransport, serverTransport] = InMemoryTransport.createLinkedPair();
  bridge.transport.mockReturnValue(serverTransport);
  const stdinListeners = new Set(process.stdin.listeners("end"));
  try {
    await import("../src/index.js");
  } finally {
    for (const listener of process.stdin.listeners("end")) {
      if (!stdinListeners.has(listener)) process.stdin.off("end", listener);
    }
  }
  await client.connect(clientTransport);
});
afterAll(() => client.close());

function setup(overrides: Partial<ConstructorParameters<typeof MockGame>[2]> = {}) {
  const game = new MockGame(true, "", {
    digest: "a".repeat(64), inLevel: true, editorBusy: false,
    contract: { levels: ["MapLevel05"], features: [
      "road_create", "road_diverge", "road_merge", "edit_undo", "cross_section_apply",
      "game_save", "game_reload_checkpoint", "design_review",
    ] },
    ...overrides,
  });
  bridge.request.mockImplementation((method: string, params: Record<string, unknown>) => {
    const body = game.dispatch(method, params);
    return method === "game.status" ? { ...(body as Record<string, unknown>), product_version: productVersion } : body;
  });
}
const call = (name: string, args: Record<string, unknown> = {}) =>
  client.callTool({ name, arguments: args }, CallToolResultSchema);
async function read(name: string, args: Record<string, unknown> = {}) {
  const result = await call(name, args);
  expect(result.isError, JSON.stringify(result)).not.toBe(true);
  return result.structuredContent!;
}
const create = {
  control_points: [{ x: 0, y: 0, z: 0 }, { x: 1000, y: 0, z: 0 }],
  road_class: "Expressway", design_speed_kmh: 97, cross_section: "MOCK_3L",
};
const diverge = (road_id: unknown) => ({
  road_id, s_nose_m: 600, n_before: 3, n_main_after: 2, n_ramp: 1, ramp_design_speed_kmh: 60,
  ramp_control_points: [{ x: 600, y: 10, z: 0 }, { x: 810, y: 80, z: 0 }],
});

test.each([
  ["road_create", "road.create", "  道路“出口”无法连接。\n请重新选择位置！  "],
  ["road_diverge", "road.diverge", " \t无法创建分流匝道！\r\n  道路“出口”连接失败。  "],
])("%s forwards exact fixture rejection and retains the pre-edit world", async (tool, method, message) => {
  setup({ rejectMethod: method });
  const road_id = tool === "road_diverge" ? (await read("road_create", create)).road_id : undefined;
  const args = road_id ? diverge(road_id) : create;
  const before = await read("road_list");
  const main = road_id && await read("road_get", { road_id });
  const slots = (await read("game_status")).available_save_slots;

  expect(await read(tool, { ...args, dry_run: true })).toEqual({ dry_run: true, ready: true });
  const result = await call(tool, args);
  const last = { source: "message_box", message, title: "道路编辑", ok_cancel: false, time: 2 };
  expect(result).toMatchObject({
    isError: true, content: [{ type: "text", text: message }],
    structuredContent: { code: "E_GAME_REJECTED", message, data: {
      ...last, messages: [{ source: "tips_warning", message: "请选择连接点", type: 1, time: 1 }, last],
    } },
  });

  const { operation_id } = result.structuredContent!.data as { operation_id: string };
  const query = await read("operation_get", { operation_id });
  expect(query.receipt).toEqual({ error: result.structuredContent });
  expect(query.current_readback).toMatchObject({ result: { roads: road_id ? [{ road_id }] : [] } });
  expect(await read("road_list")).toEqual(before);
  if (road_id) expect(await read("road_get", { road_id })).toEqual(main);
  expect((await read("game_status")).available_save_slots).toBe(slots);
});

test("a silent non-application retains both readbacks", async () => {
  setup({ notAppliedMethod: "game.save" });
  expect(await call("game_save")).toMatchObject({
    isError: true, structuredContent: {
      code: "E_NOT_APPLIED", message: "游戏未执行该操作，也没有给出提示",
      data: { before: { roads: [] }, after: { roads: [] } },
    },
  });
  expect(await read("road_list")).toEqual({ roads: [] });
});

test("refused ramp undo preserves the changed parent, ramp, original receipt and pending feedback", async () => {
  setup({ partialRampUndo: true, feedbackMethod: "road.diverge" });
  const { road_id } = await read("road_create", create);
  const original = await read("road_get", { road_id });
  const ramp = await read("road_diverge", diverge(road_id));
  const changed = await read("road_get", { road_id });
  const rampRoad = await read("road_get", { road_id: ramp.ramp_road_id });
  expect(changed.control_points).not.toEqual(original.control_points);
  expect(changed.ramp_connections).toMatchObject([{ ramp_road_id: ramp.ramp_road_id }]);
  const roads = await read("road_list");
  for (const dry_run of [true, false]) {
    const undo = await call("edit_undo", { dry_run, backup: "slot" });
    expect(undo).toMatchObject({
      isError: true, structuredContent: { code: "E_GAME_STATE", message: expect.stringContaining("检查点") },
    });
    expect(await read("road_list")).toEqual(roads);
    expect(await read("road_get", { road_id })).toEqual(changed);
    expect(await read("road_get", { road_id: ramp.ramp_road_id })).toEqual(rampRoad);
    expect((await read("game_status")).available_save_slots).toBe(7);
  }
  const queried = await read("operation_get", { operation_id: ramp.operation_id });
  expect(queried.receipt).toEqual({ result: ramp });
  expect(await call("design_review", { road_ids: [road_id] })).toMatchObject({
    isError: true, structuredContent: { code: "E_DESIGN_REVIEW_PENDING", data: {
      issues: [{ message: "匝道长度不足", current_road_versions: { [String(road_id)]: ramp.operation_id } }],
    } },
  });
});

test("an undo already in progress can still report partial removal and retained parent geometry", async () => {
  const receipt = {
    operation_id: "op-legacy-partial", operation: "road.diverge", effect: "partial", backup: null,
    main_road_id: "mock-1", ramp_road_id: "mock-2", game_messages: [],
    restoration: { ramp_removed: true, lanes: true, sections: true, geometry: false, connections: true },
    affected_road_ids: ["mock-1", "mock-2"], feedback: [], review_state: "not_evaluated",
    evaluation: {
      design_standard_logs: { "mock-1": [] },
      coverage: [
        { road_id: "mock-1", road_version: "op-legacy-partial", phase: "evaluation",
          evaluator: "FCloRoad.Logs_DesignStandard", status: "read" },
        { road_id: "mock-2", road_version: "op-legacy-partial", phase: "evaluation",
          evaluator: "FCloRoad.Logs_DesignStandard", status: "removed" },
      ],
    },
  };
  const current_readback = { result: { level: "/Game/Maps/Levels/MapLevel05", world: "mock", roads: [
    { road_id: "mock-1", template_key: "MOCK_3L", length_m: 1000, start_m: { x: 0, y: 0 }, end_m: { x: 1000, y: 0 } },
  ] } };
  bridge.request.mockImplementation(method => {
    if (method === "edit.undo") return receipt;
    expect(method).toBe("operation.get");
    return { operation_id: receipt.operation_id, method: "edit.undo", receipt: { result: receipt }, current_readback };
  });
  const undo = await call("edit_undo");
  expect(undo.isError).not.toBe(true);
  expect(undo.structuredContent).toEqual(receipt);
  expect(undo.content[0]).toMatchObject({ text: expect.stringContaining("effect=partial") });
  const query = await call("operation_get", { operation_id: receipt.operation_id });
  expect(query.structuredContent).toMatchObject({ receipt: { result: receipt }, current_readback });
  expect(query.content[0]).toMatchObject({ text: expect.stringContaining('"effect":"partial"') });
});

test("tool descriptions advertise checkpoints and a newly created road remains fully undoable", async () => {
  setup();
  const listing = (await client.listTools()).tools;
  for (const name of ["road_diverge", "road_merge", "cross_section_apply"]) {
    expect(listing.find(tool => tool.name === name)?.description).toContain("game_save 并确认 checkpoint.available");
  }
  expect(listing.find(tool => tool.name === "edit_undo")?.description).toContain("检查点");
  const before = await read("road_list");
  const { road_id } = await read("road_create", create);
  expect(await read("edit_undo", { dry_run: true })).toEqual({ dry_run: true, ready: true });
  expect(await read("road_get", { road_id })).toMatchObject({ road_id });
  expect(await read("edit_undo")).toMatchObject({ operation: "road_create", effect: "applied" });
  expect(await read("road_list")).toEqual(before);
});

test.each(["single-main", "two-main", "missing destination"] as const)(
  "diverge preserves native mock readback for %s",
  async variant => {
    setup({ missingRampDestination: variant === "missing destination" });
    const { road_id } = await read("road_create", create);
    const target = await read("road_create", { ...create,
      control_points: [{ x: 0, y: 80, z: 0 }, { x: 1000, y: 80, z: 0 }],
    });
    const destination = { road_id: target.road_id, s_nose_m: 810, side: "Left" };
    const args = { ...diverge(road_id), ...(variant !== "single-main" && { destination }) };
    expect(await read("road_diverge", { ...args, dry_run: true })).toEqual({ dry_run: true, ready: true });
    expect(await read("road_list")).toMatchObject({ roads: [{ road_id }, { road_id: target.road_id }] });

    const receipt = await read("road_diverge", args);
    const ramp_road_id = receipt.ramp_road_id;
    const connected = variant === "two-main";
    const source = { ramp_road_id, main_road_id: road_id, direction: "exit", native_station_m: args.s_nose_m,
      side: "Right", m_RoadOut: true, outIsSubHead: true };
    const entry = { ramp_road_id, main_road_id: target.road_id, direction: "entry", native_station_m: destination.s_nose_m,
      side: "Left", m_RoadOut: false, outIsSubHead: false };
    expect(receipt).toMatchObject({
      effect: variant === "missing destination" ? "partial" : "applied",
      connection_status: variant === "missing destination" ? "missing" : "verified",
      requested_main_road_id: road_id, main_road_id: road_id, native_station_m: args.s_nose_m,
      affected_road_ids: [ramp_road_id, road_id, ...(connected ? [target.road_id] : [])],
    });
    expect(receipt.observed_connections).toEqual(connected ? [source, entry] : [source]);
    if (variant === "single-main") expect(receipt).not.toHaveProperty("requested_destination_road_id");
    else expect(receipt.requested_destination_road_id).toBe(target.road_id);
    if (connected) expect(receipt.native_destination_station_m).toBe(destination.s_nose_m);
    else expect(receipt).not.toHaveProperty("native_destination_station_m");
    expect(await read("road_get", { road_id })).toMatchObject({ ramp_connections: [{ ramp_road_id, direction: "exit" }] });
    expect(await read("road_get", { road_id: target.road_id })).toMatchObject({
      ramp_connections: connected ? [{ ramp_road_id, direction: "entry", native_station_m: destination.s_nose_m }] : [],
    });
    expect(await read("road_list")).toMatchObject({ roads: [{ road_id }, { road_id: target.road_id }, { road_id: ramp_road_id }] });
    expect(await read("operation_get", { operation_id: receipt.operation_id })).toMatchObject({ receipt: { result: receipt } });
  },
);

test("the destination payload is strict and limited to road_diverge", async () => {
  setup();
  const args = diverge((await read("road_create", create)).road_id);
  const destination = { road_id: "mock-2", s_nose_m: 800, side: "Right" };
  for (const invalid of [{ ...destination, side: "Center" }, { road_id: destination.road_id, side: "Right" },
    { ...destination, extra: true }]) {
    expect(await call("road_diverge", { ...args, destination: invalid })).toMatchObject({
      isError: true, structuredContent: { code: "E_BAD_PARAMS" },
    });
  }
  expect(await call("road_merge", { ...args, destination })).toMatchObject({
    isError: true, structuredContent: { code: "E_BAD_PARAMS" },
  });
});
