import assert from "node:assert/strict";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { setTimeout as wait } from "node:timers/promises";
import { withLiveSession } from "../tools/live/client.mjs";
import { mainArgs, map, request } from "../tools/wp6-cases.mjs";

const stage = process.argv[2];
assert(["short-ramp", "native-trial", "volcano"].includes(stage));
const dir = join("evidence/v1.0/WP1", stage);
await mkdir(dir, { recursive: true });
await withLiveSession("v1-wp1", dir, async ({run, record, list, window, mods}) => {
  const observer = join(mods, "Phase3Probe/observations.jsonl");
  const rows = async () => (await readFile(observer, "utf8")).trimEnd().split("\n").map(row => JSON.parse(row));
  try {
    await run.status("menu");
    if (stage === "volcano") {
      await window("survey-volcano");
      for (let i = 0; i < 45; ++i) {
        const result = await run.raw("game_status");
        if (result.structuredContent?.mode === "level") {
          assert.equal(result.structuredContent.level, "/Game/Maps/Levels/MapLevel_Kurokami");
          assert.equal(result.structuredContent.allow_write, false);
          break;
        }
        await wait(1000);
      }
      await wait(3000);
      await window("capture");
      return;
    }
    await window("new-map");
    const status = await run.status("level");
    assert.equal(status.level, map);
    assert.equal(status.allow_write, true);
    await list();
    await run.terrainReady();
    await run.roadEditor();
    const main = await run.call("road_create", mainArgs());
    const road_id = main.road_id;
    await run.call("road_evaluate", {road_id});
    if (stage === "native-trial") {
      await window("trial-enter");
      await window("trial-run");
      const end = Date.now() + 130_000;
      while (Date.now() < end) {
        const result = await run.raw("vehicle_trial_get");
        if ([4, 5].includes(result.structuredContent?.snapshot?.RunState)) break;
        await wait(2500);
      }
      await window("capture");
      await window("trial-leave");
      await run.status("level");
      await run.call("road_evaluate", {road_id});
      await window("pick-road");
      await window("capture");
      await window("release-road");
      return;
    }
    const ramp = await run.call("road_diverge", request("short-exit", road_id));
    const snapshot = async stage => {
      const native = await rows();
      const editor = native.filter(item => item.event === "editor").at(-1);
      await record({ stage, active_editor: editor?.data.singleton, native_tick: native.at(-1)?.tick_ms });
      for (const road of [road_id, ramp.ramp_road_id]) await run.raw("road_get", { road_id: road });
      await run.raw("traffic_verify", { road_ids: [road_id, ramp.ramp_road_id] });
    };
    await snapshot("after_submit");
    await wait(2000);
    await snapshot("stable_before_save");
    const save = await run.call("game_save", { name: "v1-recon-short-exit" });
    await snapshot("after_save");
    await run.raw("game_reload_checkpoint", { save_operation_id: save.operation_id });
    await snapshot("after_reload");
    await window("capture");
  } finally {
    await writeFile(join(dir, "native-events.jsonl"), await readFile(observer));
  }
});
