import assert from "node:assert/strict";
import { createHash, randomUUID } from "node:crypto";
import { mkdir, readFile, readdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { setTimeout as wait } from "node:timers/promises";
import { withLiveSession } from "./client.mjs";
import { mainArgs, request } from "../wp6-cases.mjs";

const mode = process.argv[2];
assert(["review", "undo"].includes(mode));
const session = mode === "review" ? "v1-wp3" : "v1-wp4";
const folder = join("evidence/v1.0", mode === "review" ? "WP3" : "WP4", "live");
await mkdir(folder, { recursive: true });
const six = "EXPWY_6L_34.5m";
const four = "EXPWY_4L_26m_100";

await withLiveSession(session, folder, async ({run, record, list, window, user, mods}) => {
  const observer = join(mods, "Phase3Probe/observations.jsonl");
  const initial = await readFile(observer);
  const first = initial.lastIndexOf(10) + 1;
  const native = async () => (await readFile(observer)).subarray(first);
  const readNative = async () => {
    const bytes = await native();
    return bytes.subarray(0, bytes.lastIndexOf(10) + 1).toString("utf8").split("\n")
      .filter(Boolean).map(line => JSON.parse(line));
  };
  const verifyTip = async (message, offset) => {
    await wait(400);
    const matched = (await readNative()).slice(offset).filter(row =>
      row.event.endsWith(":ShowTip") && row.data.Message === message);
    assert(matched.length, "Missing native tip: " + message);
    await record({native_text: message, native_events: matched});
  };
  const snapshot = async () => {
    const rows = {};
    for (const road_id of await run.list()) {
      rows[road_id] = { road: await run.detail(road_id), xs: await run.call("cross_section_get", {road_id}) };
    }
    return rows;
  };
  const undoBlocked = async () => {
    const before = await snapshot();
    const slots = (await run.status("level")).available_save_slots;
    for (const dry_run of [true, false]) {
      const blocked = await run.raw("edit_undo", {backup: "slot", dry_run});
      assert(blocked.isError && blocked.structuredContent.code === "E_GAME_STATE");
      assert.match(blocked.structuredContent.message, /检查点/u);
      assert.deepEqual(await snapshot(), before);
      assert.equal((await run.status("level")).available_save_slots, slots);
    }
  };
  const returnTo = async checkpoint => {
    const result = await run.call("game_reload_checkpoint", {save_operation_id: checkpoint});
    assert.equal(result.topology, "verified", JSON.stringify(result));
    await run.status("level");
    await run.terrainReady();
    await run.call("camera_set", {location: {x: 0, y: 0, z: 14}, arm_length_m: 800, pitch: -80, yaw: 0});
  };
  const checkShort = async (direction, road_id) => {
    const entry = direction === "entry";
    const offset = (await readNative()).length;
    const result = await run.call(entry ? "road_merge" : "road_diverge", request("short-" + direction, road_id));
    assert(result.effect === "applied" && result.connection_status === "verified");
    const warning = result.feedback.find(row => row.actionable && (entry ? row.message.startsWith("前方长度不足") :
      row.message === "匝道长度不足"));
    assert(warning && warning.native_severity === null);
    await verifyTip(warning.message, offset);
    const pending = await run.raw("design_review", {road_ids: [road_id, result.ramp_road_id]});
    assert(pending.isError && pending.structuredContent.code === "E_DESIGN_REVIEW_PENDING");
    assert.equal(pending.structuredContent.data.verdict, "issues");
    assert(pending.structuredContent.data.issues.some(issue => issue.message === warning.message));
    return result;
  };

  try {
    await run.status("menu");
    await window("new-map");
    assert.equal((await run.status("level")).allow_write, true);
    await list();
    await run.terrainReady();
    await run.roadEditor();
    const { road_id } = await run.call("road_create", mainArgs());
    const saved = await run.call("game_save", {name: "validation-before-edits"});
    assert(saved.saved && saved.checkpoint.available);
    const checkpoint = saved.checkpoint.checkpoint_id;
    if (mode === "undo") {
      const applied = await run.call("cross_section_apply", await run.selectApplyTarget(road_id, four));
      assert.equal(applied.template_key, four);
      await window("release-road");
      await undoBlocked();
      await returnTo(checkpoint);
      const before = await snapshot();
      const created = await run.create(-100);
      assert((await run.list()).includes(created));
      const undone = await run.call("edit_undo");
      assert.equal(undone.effect, "applied");
      assert.deepEqual(await snapshot(), before);
      const exit = await checkShort("exit", road_id);
      await undoBlocked();
      const beforeRejection = await snapshot();
      const args = await run.selectApplyTarget(exit.ramp_road_id, six, true);
      const offset = (await readNative()).length;
      const burst = "tip-" + randomUUID();
      const frames = window("capture-tip", "-BurstName", burst);
      await wait(900);
      const rejected = await run.raw("cross_section_apply", args);
      await frames;
      const frameFolder = join(user, burst);
      const frameFiles = (await readdir(frameFolder)).filter(name => name.endsWith(".jpg")).sort();
      await record({tip_frames: await Promise.all(frameFiles.map(async name => {
        const path = join(frameFolder, name);
        return {path, sha256: createHash("sha256").update(await readFile(path)).digest("hex")};
      }))});
      const text = "匝道不能单向切换双向";
      assert(rejected.isError && rejected.structuredContent.code === "E_GAME_REJECTED");
      assert.equal(rejected.structuredContent.message, text);
      assert.deepEqual(rejected.content, [{type: "text", text}]);
      await verifyTip(text, offset);
      await window("release-road");
      assert.deepEqual(await snapshot(), beforeRejection);
      await returnTo(checkpoint);
      await checkShort("entry", road_id);
      await undoBlocked();
      return;
    }
    await checkShort("exit", road_id);
    await returnTo(checkpoint);
    const fixed = await run.call("road_diverge", {
      road_id, s_nose_m: 100, side: "Right", exit_form: "Direct", n_before: 3, n_main_after: 3, n_ramp: 1,
      ramp_design_speed_kmh: 70, ramp_control_points: [{x: 140, y: -60, z: 14}, {x: 40, y: 160, z: 14}],
    });
    assert.equal(fixed.connection_status, "verified");
    const road_ids = [road_id, fixed.ramp_road_id];
    for (const id of road_ids) {
      const result = await run.call("road_evaluate", {road_id: id});
      assert.equal(result.road_id, id);
      assert(result.road_version && !Number.isNaN(Date.parse(result.observed_at_utc)));
      assert.equal(result.quality_items.value.length, 7);
      for (const item of result.quality_items.value) assert(typeof item.Unit === "string" && item.comparison_granularity);
      const road = await run.detail(id);
      await run.call("camera_focus", {road_id: id, station_m: road.length_m / 2, arm_length_m: 130});
      await window("pick-road");
      await wait(900);
      await window("capture");
      const editor = (await readNative()).filter(row => row.event === "editor").at(-1);
      const active = editor?.data.editors.find(item => item.object === editor.data.singleton);
      await record({ ui_target: id, observed_selection: active?.selected, native_editor: active?.object });
      await window("release-road");
    }
    const review = await run.call("design_review", {road_ids});
    assert.equal(review.verdict, "not_evaluated");
    assert.deepEqual(review.issues, []);
    assert.deepEqual(review.coverage.requested_road_ids, road_ids);
    assert.deepEqual(review.coverage.native_reads.map(row => row.road_id), road_ids);
  } finally {
    await writeFile(join(folder, "native-events.jsonl"), await native());
  }
});
