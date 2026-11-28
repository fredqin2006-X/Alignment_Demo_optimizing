import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import { join } from "node:path";
import { withLiveSession } from "./client.mjs";
import { mainArgs, request } from "../wp6-cases.mjs";

const scenario = process.argv[2];
const session = process.argv[3] ?? "v1-wp2";
assert(["entry", "exit", "short", "journal"].includes(scenario));
const label = process.argv[4] ?? scenario;
assert.match(label, /^[a-z0-9][a-z0-9.-]*$/);
const folder = join("evidence/v1.0/WP2", label);
await mkdir(folder, { recursive: true });
await withLiveSession(session, folder, async ({run, record, list, window}) => {
  const save = async name => {
    const receipt = await run.call("game_save", {name});
    assert.equal(receipt.saved, true);
    assert.equal(receipt.checkpoint.available, true);
    return receipt.checkpoint.checkpoint_id;
  };
  const reload = async (id, short = false) => {
    const receipt = await run.call("game_reload_checkpoint", {save_operation_id: id});
    assert.equal(receipt.reloaded, true);
    const verdict = typeof receipt.topology === "string" ? receipt.topology : receipt.topology.status;
    const lookup = await run.call("operation_get", {operation_id: receipt.operation_id});
    assert.deepEqual(lookup.receipt.result, receipt);
    if (!short || verdict === "verified") {
      if (verdict !== "verified") {
        await run.raw("road_list", {limit: 1000});
        await run.raw("road_get", {road_id: "0"});
        await run.raw("road_get", {road_id: "1"});
        await window("capture");
      }
      assert.equal(verdict, "verified");
      await run.status("level");
      await run.terrainReady();
      await run.call("camera_set", {location: {x: 0, y: 0, z: 14}, arm_length_m: 800, pitch: -80, yaw: 0});
    } else {
      assert(["mismatch", "unverified"].includes(verdict));
      const blocked = await run.raw("road_create", mainArgs());
      assert(blocked.isError && blocked.structuredContent?.code === "E_GAME_STATE");
    }
    return receipt;
  };
  const evaluate = async ids => {
    for (const id of ids) await run.call("road_evaluate", {road_id: id});
    const result = await run.call("design_review", {road_ids: ids});
    assert.equal(result.verdict, "not_evaluated");
    assert.deepEqual(result.issues, []);
  };
  await run.status("menu");
  await window("new-map");
  assert.equal((await run.status("level")).allow_write, true);
  await list();
  await run.terrainReady();
  await run.roadEditor();
  const main = await run.call("road_create", mainArgs());
  if (scenario === "journal") {
    const earliest = await save("journal-earliest");
    const ids = new Set();
    for (let round = 0; round < 33; ++round) {
      const temp = await run.create(-100);
      const result = await run.call("road_delete", { road_id: temp });
      ids.add(result.operation_id);
    }
    assert.equal(ids.size, 33);
    await reload(earliest);
    assert.deepEqual(await run.list(), [main.road_id]);
    await record({confirmed_road_writes: 66, oldest_checkpoint: earliest});
    return;
  }
  const entry = scenario === "entry";
  const tool = entry ? "road_merge" : "road_diverge";
  const baseline = scenario === "short" ? undefined : await save("before-branch");
  const short = await run.call(tool, request(entry ? "short-entry" : "short-exit", main.road_id));
  assert.equal(short.effect, "applied");
  assert.equal(short.connection_status, "verified");
  assert(short.feedback.some(item => item.actionable));
  const pending = await run.raw("design_review", {road_ids: [main.road_id, short.ramp_road_id]});
  assert(pending.isError && pending.structuredContent?.code === "E_DESIGN_REVIEW_PENDING");
  if (scenario === "short") {
    await reload(await save("short-branch"), true);
    return;
  }
  await reload(baseline);
  await run.create(-100);
  await reload(baseline);
  assert.deepEqual(await run.list(), [main.road_id]);
  const [station, x, y] = entry ? [230, 40, -160] : [100, 40, 160];
  const args = { road_id: main.road_id, s_nose_m: station, side: "Right", n_before: 3, n_main_after: 3, n_ramp: 1,
    ramp_design_speed_kmh: 70, ramp_control_points: [{x: 140, y: station - 160, z: 14}, {x, y, z: 14}],
    ...(entry ? {} : {exit_form: "Direct"}) };
  const fixed = await run.call(tool, args);
  assert.equal(fixed.connection_status, "verified");
  await evaluate([main.road_id, fixed.ramp_road_id]);
  const latest = await save("branch-repaired");
  await reload(latest);
  const links = (await run.detail(main.road_id)).ramp_connections;
  assert(links.some(link => link.ramp_road_id === fixed.ramp_road_id && link.direction === scenario));
  await run.create(-100);
  await window("capture");
});
