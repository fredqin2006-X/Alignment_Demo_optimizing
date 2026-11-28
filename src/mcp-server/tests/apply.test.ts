import { expect, test } from "vitest";
import { MockGame } from "../src/mock/state.js";
import { tools } from "../src/tools.js";

test("candidate applies one whole road, preserves others and refuses connected scope", () => {
  const game = new MockGame(true, "", { digest: "candidate", inLevel: true, editorBusy: false,
    contract: { levels: ["MapLevel05"], features: ["road_create", "road_diverge", "cross_section_apply"] } });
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
    backup: "Mock_Backup_1", road: game.dispatch("road.get", { road_id: id }), cross_section: read(id) });
  expect(read(id)).toMatchObject({ template_key: "MOCK_2L", lanes: [{ id: -1 }, { id: -2 }] });
  expect(read(other)).toEqual(outside);
  game.dispatch("road.diverge", { road_id: id, s_nose_m: 5, ramp_design_speed_kmh: 35,
    ramp_control_points: [{ x: 5, y: 0, z: 0 }, { x: 20, y: 20, z: 0 }] });
  const connected = read(id);
  expect(() => game.dispatch("cross_section.apply", { ...args, template_key: "MOCK_3L" })).toThrow("确认已取消");
  expect(read(id)).toEqual(connected);
});
