import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { once } from "node:events";
import { mkdir } from "node:fs/promises";
import net from "node:net";
import { join } from "node:path";
import { setTimeout as wait } from "node:timers/promises";
import { LineReader, line } from "../../src/mcp-server/dist/rpc.js";
import { withLiveSession } from "./client.mjs";
import { mainArgs, request } from "../wp6-cases.mjs";

const session = process.argv[2] ?? "v1-wp6";
const folder = join("evidence/v1.0/WP6", session);
await mkdir(folder, { recursive: true });
const six = "EXPWY_6L_34.5m";
const four = "EXPWY_4L_26m_100";
const spare = mainArgs([{x: -100, y: -160, z: 15}, {x: -100, y: 160, z: 15}]);
let deliveryArmed = false;
let withheld = 0;
let relay;
const sockets = new Set();

// Keep the frozen MCP executable intact. Drop exactly one bridge reply after the
// original request reaches the native pipe, then recover with the SDK's normal timeout.
async function faultRelay(upstreamPipe) {
  const proxyPipe = "\\\\.\\pipe\\alignment-v1-timeout-" + randomUUID();
  relay = net.createServer(client => {
    const bridge = net.createConnection(upstreamPipe);
    sockets.add(client).add(bridge);
    let delayed;
    const requests = new LineReader();
    const replies = new LineReader();
    const close = () => { client.destroy(); bridge.destroy(); sockets.delete(client); sockets.delete(bridge); };
    for (const socket of [client, bridge]) socket.on("error", close).once("close", close);
    client.on("data", chunk => {
      try {
        requests.feed(chunk, row => {
          if (deliveryArmed && row.method === "road.create" && row.params.dry_run !== true) {
            deliveryArmed = false;
            delayed = row.id;
          }
          bridge.write(line(row));
        });
      } catch { close(); }
    });
    bridge.on("data", chunk => {
      try {
        replies.feed(chunk, row => {
          if (row.id === delayed) withheld += 1;
          else client.write(line(row));
        });
      } catch { close(); }
    });
  }).listen(proxyPipe);
  await once(relay, "listening");
  return proxyPipe;
}

try {
  await withLiveSession(session, folder, async ({run, record, list, reconnect, window}) => {
    const called = new Set();
    run.record = async row => {
      if (row.name) called.add(row.name);
      return record(row);
    };
    await run.status("menu");
    await window("new-map");
    assert.equal((await run.status("level")).allow_write, true);
    await run.terrainReady();
    await run.roadEditor();
    const tools = await list();
    assert.deepEqual([...tools].sort(), [...run.caps].sort());
    const started = performance.now();
    await record({ session_started_utc: new Date().toISOString(), frozen_tools: tools });
    const save = async name => {
      const receipt = await run.call("game_save", {name});
      assert(receipt.saved && receipt.checkpoint.available, JSON.stringify(receipt));
      return receipt.checkpoint.checkpoint_id;
    };
    let reloadCount = 0;
    async function reload(id) {
      const result = await run.call("game_reload_checkpoint", {save_operation_id: id});
      assert(result.reloaded && result.topology === "verified", JSON.stringify(result));
      const query = await run.call("operation_get", {operation_id: result.operation_id});
      assert.deepEqual(query.receipt.result, result);
      assert.equal(query.current_readback.result.topology, "verified");
      reloadCount += 1;
      await run.status("level");
      await run.terrainReady();
      await run.call("camera_set", {location: {x: 0, y: 0, z: 14}, arm_length_m: 800, pitch: -80, yaw: 0});
    }
    const initial = await run.call("road_create", mainArgs());
    const parent = initial.road_id;
    await run.reads();
    assert.deepEqual(run.errors, []);
    await run.call("camera_move", {dx_m: 1, dy_m: 3, dz_m: 0, frame: "world"});
    await run.call("camera_orbit", {dyaw_deg: 5, dpitch_deg: -10});
    await run.call("camera_zoom", {arm_length_m: 700});
    await run.call("camera_focus", {point: {x: 0, y: 0, z: 14}});
    await run.call("camera_set", {location: {x: 0, y: 0, z: 14}, arm_length_m: 800, pitch: -80, yaw: 0});
    await run.call("cross_section_select", {template_key: four});
    const changed = await run.call("cross_section_apply", await run.selectApplyTarget(parent, four));
    assert.equal(changed.template_key, four);
    await window("release-road");
    const refusedUndo = await run.raw("edit_undo");
    assert(refusedUndo.isError && refusedUndo.structuredContent.code === "E_GAME_STATE");
    assert.match(refusedUndo.structuredContent.message, /检查点/u);
    await run.call("cross_section_apply", await run.selectApplyTarget(parent, six));
    await window("release-road");
    await run.call("cross_section_select", {template_key: six});
    const ephemeral = await run.call("road_create", spare);
    await run.call("edit_undo");
    assert(!(await run.list()).includes(ephemeral.road_id));
    const evaluated = await run.call("road_evaluate", {road_id: parent});
    for (const field_path of ["Earthwork.CutVolume", "Earthwork.FillVolume"]) {
      assert(evaluated.quantity_items.some(item => item.field_path === field_path && item.unit === "m³" &&
        item.unit_source === "same_road_ui" && item.comparison_granularity === "same_road_ui"));
    }
    const currentTrial = await run.raw("vehicle_trial_get");
    if (currentTrial.isError) assert(["E_GAME_STATE", "E_NOT_FOUND"].includes(currentTrial.structuredContent.code));
    for (const [name, args] of [["vehicle_trial_start", {}], ["vehicle_trial_abort", {run_id: "unavailable"}]]) {
      assert(!tools.includes(name));
      const unavailable = await run.raw(name, args);
      assert(unavailable.isError && unavailable.structuredContent.code === "E_GAME_STATE");
    }
    const checkpoint = await save("release-main");
    const exit = await run.call("road_diverge", request("short-exit", parent));
    const feedback = exit.feedback.find(row => row.message === "匝道长度不足");
    assert(feedback && feedback.native_severity === null && exit.effect === "applied");
    const beforeRejection = await run.call("cross_section_get", {road_id: exit.ramp_road_id});
    const rejectArgs = await run.selectApplyTarget(exit.ramp_road_id, six, true);
    const rejected = await run.raw("cross_section_apply", rejectArgs);
    assert(rejected.isError && rejected.structuredContent.code === "E_GAME_REJECTED");
    assert.equal(rejected.structuredContent.message, "匝道不能单向切换双向");
    assert.deepEqual(rejected.content, [{type: "text", text: rejected.structuredContent.message}]);
    assert.deepEqual(await run.call("cross_section_get", {road_id: exit.ramp_road_id}), beforeRejection);
    await window("release-road");
    assert((await run.raw("design_review")).isError);
    await run.call("feedback_ack", {feedback_id: feedback.feedback_id, reason: "验收记录原生反馈，恢复检查点。"});
    assert.equal((await run.call("design_review")).verdict, "not_evaluated");
    await reload(checkpoint);
    const entry = await run.call("road_merge", request("short-entry", parent));
    assert(entry.effect === "applied" && entry.feedback.some(row => row.actionable));
    await reload(checkpoint);
    assert.deepEqual(await run.list(), [parent]);

    const writes = new Set();
    for (let round = 0; round < 40; ++round) {
      let temp;
      if (round === 0) {
        deliveryArmed = true;
        const timed = await run.raw("road_create", spare);
        assert(timed.isError && timed.structuredContent.code === "E_TIMEOUT" && withheld === 1);
        const id = timed.structuredContent.data.operation_id;
        await reconnect();
        await list();
        const observed = await run.call("operation_get", {operation_id: id});
        temp = observed.receipt.result;
        assert.equal(temp.operation_id, id);
        assert((await run.list()).includes(temp.road_id));
      } else temp = await run.call("road_create", spare);
      assert.equal(temp.effect, "applied");
      writes.add(temp.operation_id);
      const removed = await run.call("road_delete", {road_id: temp.road_id});
      assert(removed.ok);
      writes.add(removed.operation_id);
      assert.deepEqual(await run.list(), [parent]);
      if (round === 0) assert.deepEqual(tools.filter(tool => !called.has(tool)), []);
      if ([23, 39].includes(round)) await reload(checkpoint);
      assert.equal((await run.status("level")).available_save_slots, 6);
      const elapsed = performance.now() - started;
      const target = 3600000 * (round + 1) / 40;
      while (performance.now() - started < target) await wait(Math.min(15000, target - (performance.now() - started)));
      if ((round + 1) % 10 === 0) await record({round: round + 1, writes: writes.size, elapsed_ms: elapsed, reloadCount});
    }
    const final = await run.call("design_review", {road_ids: [parent]});
    assert.equal(final.verdict, "not_evaluated");
    assert.deepEqual(final.issues, []);
    const elapsed = performance.now() - started;
    assert(writes.size >= 80 && reloadCount >= 4 && elapsed >= 3600000);
    const missing = tools.filter(tool => !called.has(tool));
    assert.deepEqual(missing, []);
    await record({ writes: writes.size, reloadCount, elapsed_ms: elapsed, withheld, verdict: final.verdict });
  }, faultRelay);
} finally {
  for (const socket of sockets) socket.destroy();
  if (relay) await new Promise(done => relay.close(done));
}
