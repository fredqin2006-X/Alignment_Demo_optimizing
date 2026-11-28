import { expect, test } from "vitest";
import { MockGame } from "../src/mock/state.js";
import { tools } from "../src/tools.js";

const points = [{ x: 0, y: 0, z: 0 }, { x: 3, y: 3, z: 0 }];
test.each(["entry", "exit", "missing", "unknown"] as const)("merge round-trip with %s connection", observation => {
  const game = new MockGame(true, "", { digest: "candidate", inLevel: true, editorBusy: false,
    contract: { levels: ["MapLevel05"], features: ["road_create", "road_merge", "edit_undo"] }, rampObservation: observation });
  const { road_id } = game.dispatch("road.create", { control_points: points, road_class: "Expressway",
    design_speed_kmh: 97, cross_section: "MOCK_3L" }) as { road_id: string };
  const args = { road_id, s_nose_m: 1, n_before: 3, n_main_after: 3, n_ramp: 1,
    ramp_design_speed_kmh: 70, ramp_control_points: points };
  expect(tools.road_merge.input.safeParse({ ...args, dry_run: "preview" }).success).toBe(false);
  expect(tools.road_merge.input.parse(args)).toEqual(args);
  expect(game.dispatch("road.merge", { ...args, dry_run: true })).toEqual({ dry_run: true, ready: true });
  const receipt = game.dispatch("road.merge", args, "op-merge");
  expect(tools.road_merge.output.parse(receipt)).toMatchObject({
    effect: observation === "entry" ? "applied" : "partial", backup: null, requested_direction: "entry",
  });
  expect(game.dispatch("operation.get", { operation_id: "op-merge" })).toMatchObject({ receipt: { result: receipt } });
  const detail = tools.road_get.output.parse(game.dispatch("road.get", { road_id })) as { ramp_connections: unknown[] };
  if (observation === "missing") expect(detail.ramp_connections).toEqual([]);
  else expect(detail.ramp_connections[0]).toMatchObject({ ramp_road_id: "mock-2", direction: observation });
  for (const dry_run of [true, false]) {
    expect(() => game.dispatch("edit.undo", { dry_run, backup: "slot" })).toThrow(expect.objectContaining({
      code: "E_GAME_STATE", message: expect.stringContaining("检查点"),
    }));
    expect(game.dispatch("road.get", { road_id })).toEqual(detail);
    expect(game.dispatch("road.list", {})).toMatchObject({ roads: [{ road_id }, { road_id: "mock-2" }] });
    expect(game.dispatch("game.status", {})).toMatchObject({ available_save_slots: 7 });
  }
});
