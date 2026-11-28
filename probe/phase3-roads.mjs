// WP1 road corpus. The caller owns the dev-env process and its PID-bound relay.
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { mkdir } from "node:fs/promises";
import { basename, dirname, join, resolve } from "node:path";
import { setTimeout as wait } from "node:timers/promises";
import { promisify } from "node:util";
import { createRequire } from "node:module";
import { Run } from "../src/mcp-server/dist/write-scenario.js";
import { archives, digest, exe, expectedHash, repo } from "../src/mcp-server/dist/wp7-session.js";

const require = createRequire(new URL("../src/mcp-server/package.json", import.meta.url));
const { Client } = require("@modelcontextprotocol/sdk/client/index.js");
const { StdioClientTransport } = require("@modelcontextprotocol/sdk/client/stdio.js");
const [user, pid, relay, mode = "corpus"] = process.argv.slice(2);
assert(["corpus", "exercise"].includes(mode));
assert.equal(dirname(resolve(user)), resolve(repo, "build"));
assert.match(basename(user), /^test-user-[a-f0-9-]{36}$/);
assert.match(pid, /^\d+$/);
assert.match(relay, /^alignment-wp7-[a-f0-9-]{36}$/);
assert.equal(await digest(exe), expectedHash);
assert.deepEqual(await archives(user), []);
const dir = join(repo, "evidence/mcp3/WP1", basename(user));
await mkdir(dir);
const run = new Run(dir);
const client = new Client({name: "phase3-wp1", version: "1"});
const windowAction = (action, ...args) => promisify(execFile)("pwsh",
  ["-NoProfile", "-File", join(repo, "tools/wp7-session.ps1"), "-Action", action,
    "-GamePid", pid, "-UserDir", user, ...args], {windowsHide: true, timeout: 40000});
run.game = {client, user, window: windowAction};
try {
  await client.connect(new StdioClientTransport({command: process.execPath,
    args: [join(repo, "src/mcp-server/dist/index.js")], env: {ALIGNMENT_PIPE: "\\\\.\\pipe\\" + relay}}));
  run.declared = new Set((await client.listTools()).tools.map(t => t.name));
  await run.record({user, pid, exe_sha256: expectedHash});
  await run.status("menu");
  await windowAction("new-map");
  await run.status("level");
  await run.terrainReady();
  await run.roadEditor();
  const main = await run.create(140);
  await wait(1200);
  const ramp = await run.commit("road_diverge", {road_id: main, s_nose_m: 160, n_before: 3,
    n_main_after: 3, n_ramp: 1, side: "Right", exit_form: "Direct", ramp_design_speed_kmh: 70,
    ramp_control_points: [{x: 140, y: 0, z: 14}, {x: 113, y: 15, z: 14}]});
  await run.detail(ramp.ramp_road_id);
  await run.detail(main);
  if (mode === "exercise") {
    // Reuse the Phase 2 native gesture. Only the game connection object can
    // establish whether this geometry produced an entry ramp.
    await wait(1500);
    await run.commit("road_diverge", {road_id: main, s_nose_m: 110, n_before: 3,
      n_main_after: 3, n_ramp: 1, side: "Right", exit_form: "Direct", ramp_design_speed_kmh: 70,
      ramp_control_points: [{x: 140, y: -50, z: 14}, {x: 103, y: -196, z: 14}]});
    await run.list();
    await run.detail(main);
    await run.save();
  } else {
    for (const shape of [
      {elevation_mode: "LinearProfile", control_points: [{x: 30, y: -120, z: 14}, {x: 30, y: 120, z: 48}]},
      {control_points: [{x: -90, y: -110, z: 14}, {x: -90, y: -20, z: 14}, {x: -150, y: 10, z: 14}]}
    ]) {
      const args = {road_class: "Expressway", design_speed_kmh: 120, cross_section: "EXPWY_6L_34.5m", ...shape};
      const probe = await run.editorPreflight("road_create", args);
      if (!probe.isError) {
        const receipt = await run.raw("road_create", args);
        if (!receipt.isError) await run.detail(receipt.structuredContent.road_id);
      }
      await wait(1600);
    }
    const before = await run.list();
    const save = await run.save();
    const slot = /^.*Manual_(\d+)\.dsarchive$/.exec(save.path)[1];
    await windowAction("load-slot", "-Slot", slot);
    await run.status("level");
    await run.terrainReady();
    assert.deepEqual(await run.list(), before);
    await run.detail(main);
    await run.detail(ramp.ramp_road_id);
  }
} finally {
  await run.record({archives: await archives(user)});
  await client.close();
}
