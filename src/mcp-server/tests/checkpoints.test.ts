import { expect, test } from "vitest";
import { MockGame } from "../src/mock/state.js";
import { tools } from "../src/tools.js";

const create = {
  cross_section: "MOCK_3L", control_points: [{ x: 0, y: 0, z: 0 }, { x: 320, y: 0, z: 0 }],
  road_class: "Expressway", design_speed_kmh: 97,
};

function fixture() {
  const options: ConstructorParameters<typeof MockGame>[2] = {
    digest: "candidate", inLevel: true, editorBusy: false,
    contract: { levels: ["MapLevel05"], features: [
      "road_create", "road_diverge", "road_delete", "game_save", "game_reload_checkpoint", "cross_section_select",
    ] },
  };
  const game = new MockGame(true, "", options);
  const call = (method: string, args: Record<string, unknown> = {}) =>
    game.dispatch(method, args) as Record<string, unknown>;
  return { game, options, call };
}

test("checkpoint registry and reload eligibility survive receipt eviction", () => {
  const { call } = fixture();
  const main = call("road.create", create);
  const ramp = call("road.diverge", { road_id: main.road_id, s_nose_m: 160, ramp_design_speed_kmh: 70,
    ramp_control_points: [{ x: 160, y: 0, z: 0 }, { x: 180, y: 20, z: 0 }] });
  const saved = call("game.save");
  const target = { save_operation_id: saved.operation_id };
  expect(saved).toMatchObject({ saved: true, slot: 1, checkpoint: { available: true, checkpoint_id: saved.operation_id, reason: null } });
  for (let i = 0; i < 65; i++) call("cross_section.select", { template_key: "MOCK_3L" });
  expect(() => call("operation.get", { operation_id: saved.operation_id })).toThrow("没有此操作回执");
  call("road.delete", { road_id: ramp.ramp_road_id });
  const loaded = call("game.reload_checkpoint", target);
  expect(loaded).toMatchObject({ reloaded: true, topology: "verified", topology_differences: [],
    road_ids: [main.road_id, ramp.ramp_road_id] });
  call("road.delete", { road_id: ramp.ramp_road_id });
  for (let i = 0; i < 65; i++) call("cross_section.select", { template_key: "MOCK_3L" });
  expect(() => call("operation.get", { operation_id: loaded.operation_id })).toThrow("没有此操作回执");
  expect(call("game.reload_checkpoint", target)).toMatchObject({ reloaded: true, topology: "verified",
    road_ids: [main.road_id, ramp.ramp_road_id] });
});

test.each(["dirty", "restored"] as const)("destination preview failure permits checkpoint recovery (%s)", fault => {
  const { options, call } = fixture();
  const main = call("road.create", create);
  const destination = call("road.create", create);
  const target = { save_operation_id: call("game.save").operation_id };
  const loaded = call("game.reload_checkpoint", target);
  expect(loaded.topology).toBe("verified");
  options.destinationPreviewFailure = fault;
  expect(() => call("road.diverge", { road_id: main.road_id, s_nose_m: 160, ramp_design_speed_kmh: 70,
    destination: { road_id: destination.road_id, s_nose_m: 150, side: "Right" },
    ramp_control_points: [{ x: 160, y: 0, z: 0 }, { x: 180, y: 20, z: 0 }] })).toThrow(expect.objectContaining({
    code: "E_GAME_REJECTED", message: "匝道类型错误",
    data: expect.objectContaining({ submitted: false, cleanup_verified: fault === "restored" }),
  }));
  if (fault === "dirty") {
    expect(() => call("game.save")).toThrow(expect.objectContaining({
      code: "E_GAME_STATE", data: expect.objectContaining({ recovery: { save_operation_ids: [target.save_operation_id] } }),
    }));
  }
  expect(call("game.reload_checkpoint", target)).toMatchObject({ reloaded: true, topology: "verified" });
  expect(call("road.create", create)).toMatchObject({ effect: "applied" });
});

test("slot counts, pre-save failure, post-save registration failure, and stale identity", () => {
  const { game, options, call } = fixture();
  const slots = () => call("game.status").available_save_slots;
  expect(slots()).toBe(7);
  options.checkpointFault = "snapshot_unavailable";
  expect(() => call("game.save")).toThrow(expect.objectContaining({ code: "E_GAME_STATE",
    data: expect.objectContaining({ saved: false, checkpoint: expect.objectContaining({ available: false }) }) }));
  expect(slots()).toBe(7);
  options.checkpointFault = "slot_identity_unverified";
  expect(call("game.save")).toMatchObject({ saved: true, slot: 1, checkpoint: {
    available: false, checkpoint_id: null, reason: "slot_identity_unverified",
  } });
  expect(() => call("road.create", { ...create, backup: "slot" })).toThrow(expect.objectContaining({
    code: "E_GAME_STATE", data: expect.objectContaining({ saved: true, slot: 2 }),
  }));
  expect(call("road.list").roads).toEqual([]);
  expect(slots()).toBe(5);
  options.checkpointFault = undefined;
  const saved = call("game.save");
  game["slots"].set(3, { name: String(saved.name), token: "replaced" });
  expect(() => call("game.reload_checkpoint", { save_operation_id: saved.operation_id })).toThrow(expect.objectContaining({
    code: "E_GAME_STATE", data: expect.objectContaining({ load_attempted: false }),
  }));
  const backed = call("road.create", { ...create, backup: "slot" });
  expect(backed.checkpoint).toEqual({ available: true, checkpoint_id: backed.operation_id, reason: null });
  expect(call("game.reload_checkpoint", { save_operation_id: backed.operation_id })).toMatchObject({
    reloaded: true, topology: "verified", road_ids: [],
  });
  for (let i = 0; i < 3; i++) call("game.save");
  expect(slots()).toBe(0);
  expect(() => call("game.save")).toThrow("空存档槽不足");
  expect(() => call("road.create", { ...create, backup: "slot" })).toThrow("空存档槽不足");
  expect(call("road.create", create)).toMatchObject({ effect: "applied" });
});

test.each([
  ["topology_unavailable", "unverified", "unavailable", "opendrive"],
  ["lane_successors_changed", "mismatch", "mismatch", "lane_successors"],
] as const)("loaded checkpoint gates writes while %s", (fault, topology, kind, field) => {
  const { options, call } = fixture();
  call("road.create", create);
  const target = { save_operation_id: call("game.save").operation_id };
  options.checkpointFault = fault;
  const loaded = call("game.reload_checkpoint", target);
  const query = () => call("operation.get", { operation_id: loaded.operation_id });
  const expected = { reloaded: true, topology, topology_differences: [{ kind, field, detail: expect.any(String) }] };
  expect(loaded).toMatchObject(expected);
  const richer = {
    ...loaded, topology_differences: [{ kind, field, detail: "native readback", road_id: "0",
      ramp_road_id: "1", expected: { direction: "exit", station_m: 100 }, observed: null }],
  };
  expect(tools.game_reload_checkpoint.output.parse(richer)).toEqual(richer);
  expect(query()).toMatchObject({ receipt: { result: expected }, current_readback: { result: expected } });
  options.checkpointFault = undefined;
  expect(() => call("road.create", create)).toThrow("上一检查点重载的拓扑尚未核实");
  if (topology === "unverified") {
    expect(query()).toMatchObject({ current_readback: { result: { topology: "verified" } } });
  } else {
    expect(call("game.reload_checkpoint", target)).toMatchObject({ reloaded: true, topology: "verified" });
  }
  expect(call("road.create", create)).toMatchObject({ effect: "applied" });
});
