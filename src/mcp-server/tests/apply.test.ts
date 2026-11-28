import { expect, test } from "vitest";
import { MockGame } from "../src/mock/state.js";
import { tools } from "../src/tools.js";

test("candidate applies one whole road, preserves others and refuses connected scope", () => {
  const game = new MockGame(true, "", { digest: "candidate", inLevel: true, editorBusy: false,
    contract: { levels: ["MapLevel05"], features: ["road_create", "road_diverge", "cross_section_apply", "edit_undo"] } });
  const create = () => (game.dispatch("road.create", { control_points: [{ x: 0, y: 0, z: 0 }, { x: 20, y: 0, z: 0 }],
    road_class: "Expressway", cross_section: "MOCK_3L", design_speed_kmh: 97 }) as { road_id: string }).road_id;
  const id = create(), other = create();
  const read = (road_id: string) => game.dispatch("cross_section.get", { road_id });
  const before = read(id), outside = read(other);
  const args = { road_id: id, template_key: "MOCK_2L" };
  expect(tools.cross_section_apply.input.safeParse({ ...args, station_m: 0 }).success).toBe(false);
  expect(game.dispatch("cross_section.apply", { ...args, dry_run: true })).toEqual({ ready: true, dry_run: true });
  expect(read(id)).toEqual(before);
  const receipt = tools.cross_section_apply.output.parse(game.dispatch("cross_section.apply", args));
  expect(receipt).toMatchObject({ road_id: id, previous_key: "MOCK_3L", template_key: "MOCK_2L",
    backup: null, road: game.dispatch("road.get", { road_id: id }), cross_section: read(id) });
  expect(read(id)).toMatchObject({ template_key: "MOCK_2L", lanes: [{ id: -1 }, { id: -2 }] });
  expect(read(other)).toEqual(outside);
  for (const dry_run of [true, false]) {
    expect(() => game.dispatch("edit.undo", { dry_run, backup: "slot" })).toThrow(expect.objectContaining({
      code: "E_GAME_STATE", message: expect.stringContaining("检查点"),
    }));
    expect(read(id)).toEqual(receipt.cross_section);
    expect(read(other)).toEqual(outside);
    expect(game.dispatch("game.status", {})).toMatchObject({ available_save_slots: 7 });
  }
  game.dispatch("road.diverge", { road_id: id, s_nose_m: 5, ramp_design_speed_kmh: 35,
    ramp_control_points: [{ x: 5, y: 0, z: 0 }, { x: 20, y: 20, z: 0 }] });
  const connected = read(id);
  expect(() => game.dispatch("cross_section.apply", { ...args, template_key: "MOCK_3L" })).toThrow("确认已取消");
  expect(read(id)).toEqual(connected);
});


test("seven explicit checkpoints, mixed default writes with full slots, and 64 cached receipts", () => {
  const game = new MockGame(true, "", { digest: "candidate", inLevel: true, editorBusy: false,
    contract: { levels: ["MapLevel05"], features: ["road_create", "road_diverge", "road_delete", "cross_section_apply",
      "cross_section_select", "edit_undo", "game_save"] } });
  const points = [{ x: 0, y: 0, z: 0 }, { x: 20, y: 0, z: 0 }];
  const args = { cross_section: "MOCK_3L", control_points: points, road_class: "Expressway", design_speed_kmh: 97 };
  const call = (method: string, p = {}) => game.dispatch(method, p) as Record<string, unknown>;
  for (let i = 1; i <= 6; i++) expect(call("game.save")).toMatchObject({ slot: i });
  const last = call("cross_section.select", { template_key: "MOCK_3L", backup: "slot" });
  const query = (operation_id: unknown) => call("operation.get", { operation_id });
  const slots = (query(last.operation_id).current_readback as { result: { slots: unknown[] } }).result.slots;
  expect(slots).toHaveLength(7);
  expect(slots[6]).toEqual({ slot: 7, name: last.backup });
  expect(() => call("road.create", { ...args, backup: "slot" })).toThrow("空存档槽不足");
  expect(call("road.create", { ...args, dry_run: true })).toEqual({ dry_run: true, ready: true });
  const operations: unknown[] = [];
  for (let i = 0; i < 13; i++) {
    const main = call("road.create", args);
    const apply = call("cross_section.apply", { road_id: main.road_id, template_key: "MOCK_2L" });
    const ramp = call("road.diverge", { road_id: main.road_id, s_nose_m: 10, ramp_control_points: points });
    const del = call("road.delete", { road_id: ramp.ramp_road_id, backup: "none" });
    const undo = call("edit.undo");
    for (const receipt of [main, apply, ramp, del, undo]) {
      expect(receipt).toMatchObject({ effect: "applied", backup: null });
      operations.push(receipt.operation_id);
    }
  }
  expect(new Set(operations).size).toBe(65);
  expect(() => query(operations[0])).toThrow("没有此操作回执");
  for (const operation_id of operations.slice(1)) expect(query(operation_id)).toMatchObject({ receipt: { result: { operation_id } } });
  const full = (() => { try { call("game.save"); } catch (error) { return error; } })();
  expect(full).toMatchObject({ code: "E_GAME_STATE" });
  expect(query((full as { data: { operation_id: string } }).data.operation_id)).toMatchObject({
    current_readback: { result: { slots } },
  });
});
