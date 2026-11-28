// WP7 may pass its existing client and PID-bound window helper directly.
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { appendFile, mkdir, mkdtemp } from "node:fs/promises";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import { setTimeout as wait } from "node:timers/promises";
import { pathToFileURL } from "node:url";
import { promisify } from "node:util";

const methods = ["road_evaluate", "vehicle_trial_start", "vehicle_trial_get", "vehicle_trial_abort"];
const runFields = ["run_id", "world", "vehicle", "component", "snapshot", "evaluation", "coverage", "verdict"];
const isActive = result => [2, 3].includes(result?.snapshot?.RunState);
const sha = "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d";
const usage = "node probe/phase3-trial.mjs <UserDir> <GamePid> <alignment-wp7-UUID> <abort|finish> [passed|failed]";

// call uses the public MCP SDK result shape; windowAction uses tools/wp7-session.ps1 actions.
// The caller supplies an initialized MapLevel05 building world and its test road(s).
export async function runTrialScenario({call, windowAction, record = async () => {}, sleep = wait,
    now = Date.now}, mode = "abort", expected) {
  assert(["abort", "finish"].includes(mode));
  if (expected !== undefined) assert(mode === "finish" && ["passed", "failed"].includes(expected));
  async function raw(name, args = {}) {
    const reply = await call(name, args);
    await record({name, args, reply});
    return reply;
  }
  async function invoke(name, args = {}) {
    const reply = await raw(name, args);
    if (reply.isError) throw Object.assign(new Error(name + ": " + reply.structuredContent?.message),
      {receipt: reply.structuredContent});
    return reply.structuredContent;
  }
  async function window(action) {
    await record({window: action, phase: "begin"});
    await windowAction(action);
    await record({window: action, phase: "end"});
  }
  const status = await invoke("game_status");
  assert.equal(status.mode, "level");
  assert.equal(status.level_supported, true);
  assert.equal(status.allow_write, true);
  assert.equal(status.executable_sha256?.toLowerCase(), sha);
  for (const name of methods) assert(status.capabilities.includes(name), "Missing capability " + name);
  const before = (await invoke("road_list", {limit: 1000})).roads;
  assert(before.length > 0, "Build the scenario roads first");
  for (const road of before) await invoke("road_evaluate", {road_id: road.road_id});
  await window("trial-enter");
  let token, terminal, error, after, abortSent = false;
  try {
    const start = await invoke("vehicle_trial_start");
    token = start.run_id;
    assert(token && start.native_return?.RunId === start.snapshot.RunId);
    const observe = () => invoke("vehicle_trial_get", {run_id: token});
    terminal = await observe();
    if (mode === "abort" && isActive(terminal)) {
      abortSent = true;
      terminal = await invoke("vehicle_trial_abort", {run_id: token});
    }
    const deadline = now() + 125000;
    while (isActive(terminal) && now() < deadline) {
      await sleep(500);
      terminal = await observe();
    }
    assert([4, 5].includes(terminal.snapshot.RunState), "No terminal observation");
    assert.equal(terminal.run_id, token);
    assert.equal(terminal.snapshot.RunId, start.snapshot.RunId);
    // The sampler may have already archived the named query. Read the actual component
    // before returning to building so the comparison has a native side.
    const live = await invoke("vehicle_trial_get");
    assert.equal(live.observation, "live");
    for (const field of runFields)
      assert.deepEqual(live[field], terminal[field], "Native terminal mismatch in " + field);
    if (mode === "abort") {
      assert.equal(terminal.snapshot.EndReason, 7, "Run ended before operator abort could be verified");
      assert.equal(terminal.verdict, "not_evaluated");
    }
  } catch (err) {
    error = err;
    // An ambiguous start/abort must never be replayed. Cleanup only with a known active token.
    if (token && !abortSent && isActive(err.receipt?.data ?? terminal)) {
      try { await invoke("vehicle_trial_abort", {run_id: token}); }
      catch (cleanup) { await record({cleanup_error: String(cleanup)}); }
    }
  }
  try {
    await window("trial-leave");
    for (let attempt = 0; attempt < 15; attempt++) {
      after = await invoke("game_status");
      if (after.mode === "level" && after.level_supported && after.level === status.level) break;
      await sleep(500);
    }
    assert.equal(after.mode, "level");
    assert.equal(after.level, status.level);
    assert(after.level_supported);
    const ids = roads => roads.map(r => r.road_id).sort();
    assert.deepEqual(ids((await invoke("road_list", {limit: 1000})).roads), ids(before));
    if (token && terminal && !isActive(terminal)) {
      const current = await raw("vehicle_trial_get");
      const archive = await invoke("vehicle_trial_get", {run_id: token});
      if (current.isError) {
        assert.equal(current.structuredContent.code, "E_GAME_STATE", "Unexpected current-vehicle read failure");
      } else {
        const live = current.structuredContent;
        assert.equal(live.observation, "live");
        if (live.run_id === archive.run_id) {
          for (const key of runFields)
            assert.deepEqual(live[key], archive[key], "Post-return current mismatch in " + key);
        }
      }
      assert.equal(archive.observation, "historical");
      assert.equal(archive.building_pawn_active, true);
      for (const field of runFields)
        assert.deepEqual(archive[field], terminal[field], "Historical mismatch in " + field);
      assert.equal(archive.coverage.scope, "trial_only");
      assert.equal(archive.coverage.road_version_known, false);
      if (expected) assert.equal(archive.verdict, expected);
      if (!error) return archive;
    }
  } catch (returnError) {
    if (error) throw new AggregateError([error, returnError], "Trial and building return both require review");
    throw returnError;
  }
  throw error ?? new Error("Missing terminal run record");
}

async function main(args) {
  if (args[0] === "--help") return console.log(usage);
  const [user, pid, relay, mode, expected] = args;
  assert(args.length >= 4 && args.length <= 5 && ["abort", "finish"].includes(mode), usage);
  assert(/^[1-9]\d*$/.test(pid) && /^alignment-wp7-[a-f0-9-]{36}$/.test(relay), usage);
  if (expected) assert(mode === "finish" && ["passed", "failed"].includes(expected), usage);
  const {repo, digest, exe} = await import("../src/mcp-server/dist/wp7-session.js");
  assert.equal((await digest(exe)).toLowerCase(), sha);
  const windowAction = action => promisify(execFile)("pwsh", ["-NoProfile", "-File",
    join(repo, "tools/wp7-session.ps1"), "-Action", action, "-GamePid", pid, "-UserDir", resolve(user)],
    {windowsHide: true, timeout: 50000});
  await windowAction("validate");
  const base = join(repo, "evidence/mcp3/WP4");
  await mkdir(base, {recursive: true});
  const dir = await mkdtemp(join(base, "run-"));
  const record = row => appendFile(join(dir, "receipts.jsonl"),
    JSON.stringify({utc: new Date().toISOString(), ...row}) + "\n");
  const require = createRequire(new URL("../src/mcp-server/package.json", import.meta.url));
  const {Client} = require("@modelcontextprotocol/sdk/client/index.js");
  const {StdioClientTransport} = require("@modelcontextprotocol/sdk/client/stdio.js");
  const client = new Client({name: "alignment-trial-scenario", version: "1"});
  try {
    console.log(dir);
    await record({user: resolve(user), pid, relay, mode, expected, exe_sha256: sha});
    await client.connect(new StdioClientTransport({command: process.execPath, args: [join(repo, "src/mcp-server/dist/index.js")],
      env: {ALIGNMENT_PIPE: "\\\\.\\pipe\\" + relay}}));
    const result = await runTrialScenario({call: (name, args) => client.callTool({name, arguments: args}),
      windowAction, record}, mode, expected);
    console.log(JSON.stringify({run_id: result.run_id, native_run_id: result.snapshot.RunId, verdict: result.verdict}));
  } catch (error) {
    await record({error: String(error), causes: error.errors?.map(String)});
    throw error;
  } finally { await client.close(); }
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href)
  await main(process.argv.slice(2));
