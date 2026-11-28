// Archived phase acceptance script.
// Run in a fresh dev-env map using the production stdio server. The independent
// agent gets a separate empty map; this regression is never counted as its work.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { mkdir, writeFile } from "node:fs/promises";
import { basename, join } from "node:path";
import { Run, checkRoad, mayWrite } from "../src/mcp-server/dist/write-scenario.js";
import { archives, attachTestSession, expectedHash, repo, waitFor } from "../src/mcp-server/dist/wp7-session.js";
import { runTrialScenario } from "../probe/phase3-trial.mjs";

const mode = process.argv[2];
assert(["prepare-agent", "roads"].includes(mode), "Expected prepare-agent or roads");
const session = await attachTestSession("alignment-wp7-" + mode);
const folder = join(repo, "evidence/mcp3/WP7", basename(session.user), mode + "-" + randomUUID());
await mkdir(folder, { recursive: true });
const run = new Run(folder);
run.game = session;
const six = "EXPWY_6L_34.5m", four = "EXPWY_4L_26m_100";

async function start() {
  const { tools } = await session.client.listTools();
  run.declared = new Set(tools.map(t => t.name));
  await run.record({ profile: basename(session.user), pid: session.pid, build: expectedHash, tools: [...run.declared] });
  assert.deepEqual(await archives(session.user), []);
  await run.status("menu");
  await session.window("new-map");
  assert(mayWrite(await run.status("level")));
  await run.terrainReady();
  assert.deepEqual(await run.list(), []);
  await run.roadEditor();
}

async function reloadSingleRoad(save, id, original) {
  const result = await run.call("game_reload_checkpoint", { save_operation_id: save.operation_id });
  await run.record({ reloaded: save.operation_id, receipt: result });
  await run.status("level");
  await run.terrainReady();
  await waitFor("saved road", async () => {
    const list = await run.raw("road_list", { limit: 1000 });
    if (!list.isError && list.structuredContent?.roads?.length === 1 &&
        list.structuredContent.roads[0].road_id === id) return true;
  });
  checkRoad(await run.detail(id), original);
}

async function roads() {
  await run.reads();
  assert.deepEqual(run.errors, []);
  await run.call("camera_move", { dx_m: 1, dy_m: 3, dz_m: 0, frame: "world" });
  await run.call("camera_zoom", { arm_length_m: 700 });
  await run.call("camera_orbit", { dyaw_deg: 5, dpitch_deg: -10 });
  await run.call("camera_focus", { point: { x: 0, y: 0, z: 14 } });
  await run.call("camera_set", { location: { x: 0, y: 0, z: 14 }, arm_length_m: 800, pitch: -80, yaw: 0 });
  const id = await run.create(140);
  await run.selectTemplates(id);
  for (const key of [four, six]) {
    const applied = await run.commit("cross_section_apply", { road_id: id, template_key: key });
    assert.equal(applied.template_key, key);
    assert.deepEqual(applied.cross_section, await run.call("cross_section_get", { road_id: id }));
  }
  await run.create(-100);
  await run.commit("edit_undo", {});
  assert.deepEqual(await run.list(), [id]);
  const temporary = await run.create(-100);
  await run.commit("road_delete", { road_id: temporary });
  assert.deepEqual(await run.list(), [id]);
  const original = await run.detail(id);
  const save = await run.commit("game_save");
  const stored = await run.call("operation_get", { operation_id: save.operation_id });
  assert.deepEqual(stored.receipt.result, save);
  const args = { road_id: id, n_before: 3, n_main_after: 3, n_ramp: 1, side: "Right", ramp_design_speed_kmh: 70 };
  const exit = await run.commit("road_diverge", { ...args, exit_form: "Direct", s_nose_m: 160,
    ramp_control_points: [{ x: 140, y: 0, z: 14 }, { x: 113, y: 15, z: 14 }] });
  assert.equal(exit.effect, "applied");
  assert.equal(exit.review_state, "pending");
  const tip = exit.feedback.find(f => f.message === "匝道长度不足");
  assert(tip?.feedback_id && tip.native_severity === null);
  const verdict = await run.raw("design_review");
  assert(verdict.isError && verdict.structuredContent?.code === "E_DESIGN_REVIEW_PENDING");
  assert(verdict.content.some(c => c.type === "text" && c.text.includes(tip.message)));
  const evaluated = await run.call("road_evaluate", { road_id: exit.ramp_road_id });
  assert.equal(evaluated.road_id, exit.ramp_road_id);
  await run.call("feedback_ack", { feedback_id: tip.feedback_id, reason: "本次回归核对确认回执，随后从独立主线检查点重载。" });
  const accepted = await run.call("design_review");
  assert.notEqual(accepted.verdict, "passed");
  assert(accepted.accepted_by_caller.some(f => f.feedback_id === tip.feedback_id));
  await reloadSingleRoad(save, id, original);
  const entry = await run.commit("road_merge", { ...args, s_nose_m: 110,
    ramp_control_points: [{ x: 140, y: -50, z: 14 }, { x: 103, y: -196, z: 14 }] });
  assert.equal(entry.effect, "applied");
  assert.equal(entry.main_road_id, id);
  await run.detail(entry.ramp_road_id);
  await run.call("traffic_verify");
  await run.call("view_screenshot");
  await runTrialScenario({
    call: async (name, args) => {
      const reply = await run.raw(name, args);
      if (!reply.isError) run.seen.add(name);
      return reply;
    },
    windowAction: session.window,
    record: data => data.name ? Promise.resolve() : run.record(data),
  }, "abort");
  const untested = [...run.declared].filter(name => !run.seen.has(name));
  assert.deepEqual(untested, [], "Advertised tools without a successful same-session call");
}

try {
  await start();
  if (mode === "roads") await roads();
} catch (error) {
  run.errors.push(String(error));
  process.exitCode = 1;
} finally {
  await session.client.close();
  const summary = { mode, pid: session.pid, profile: basename(session.user), seen: [...run.seen],
    errors: run.errors, archives: await archives(session.user) };
  await writeFile(join(folder, "summary.json"), JSON.stringify(summary, null, 2) + "\n");
  console.log(JSON.stringify(summary));
}
