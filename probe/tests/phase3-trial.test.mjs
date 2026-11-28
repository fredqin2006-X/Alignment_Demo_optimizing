import test from "node:test";
import assert from "node:assert/strict";
import {runTrialScenario} from "../phase3-trial.mjs";

function fixture(verdict, {race = false, timeout = false, mismatch = false, replacement = false} = {}) {
  let building = true, time = 0, state = 2;
  const sequence = [];
  const status = {mode: "level", level: "MapLevel05", level_supported: true, allow_write: true,
    executable_sha256: "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d",
    capabilities: ["road_evaluate", "vehicle_trial_start", "vehicle_trial_get", "vehicle_trial_abort"]};
  function trial() {
    return {run_id: "world/vehicle/2", world: "W", vehicle: "V", component: "C",
      observation: building ? "historical" : "live", building_pawn_active: building,
      snapshot: {RunId: mismatch && building ? 3 : 2, RunState: state, EndReason: state === 5 ? 7 : state === 4 ? 1 : 0},
      evaluation: {ok: true, value: {DesignAcceptance: state === 4 ? (verdict === "passed" ? 1 : 2) : 0}},
      coverage: {scope: "trial_only", route_id: "NearbyOd", route_version: 0, road_version_known: false},
      verdict: state === 4 ? verdict : "not_evaluated"};
  }
  const deps = {now: () => time, sleep: async ms => { time += ms; },
    windowAction: async action => { sequence.push(action); building = action === "trial-leave"; },
    call: async (name, args) => {
      sequence.push(name);
      let data;
      switch (name) {
        case "game_status": data = status; break;
        case "road_list": data = {roads: [{road_id: "9"}]}; break;
        case "road_evaluate": assert.deepEqual(args, {road_id: "9"}); data = {}; break;
        case "vehicle_trial_start": assert(!building); data = {...trial(), native_return: {RunId: 2}}; break;
        case "vehicle_trial_abort": assert(!building && state === 2); assert.equal(args.run_id, trial().run_id);
          state = 5; data = trial(); break;
        case "vehicle_trial_get":
          if (args.run_id === undefined && building) {
            if (replacement) return {structuredContent: {...trial(), observation: "live", run_id: "world/othercar/2"}};
            return {isError: true, structuredContent: {code: "E_GAME_STATE", message: "no vehicle"}};
          }
          if (args.run_id !== undefined) assert.equal(args.run_id, trial().run_id);
          if (state === 2 && timeout) return {isError: true, structuredContent: {code: "E_TIMEOUT", message: "deadline", data: trial()}};
          if (state === 2 && (race || time >= 1000)) state = 4;
          data = trial(); break;
        default: assert.fail(name);
      }
      return {structuredContent: data};
    }};
  return {deps, sequence};
}

for (const result of ["passed", "failed"]) test("finish and recover historical " + result, async () => {
  const {deps, sequence} = fixture(result);
  const archive = await runTrialScenario(deps, "finish", result);
  assert.equal(archive.verdict, result);
  assert.equal(archive.observation, "historical");
  assert(!sequence.includes("vehicle_trial_abort"));
});
test("abort once and validate after building return", async () => {
  const {deps, sequence} = fixture("failed");
  assert.equal((await runTrialScenario(deps)).snapshot.EndReason, 7);
  assert.equal(sequence.filter(s => s === "vehicle_trial_abort").length, 1);
});
test("natural completion before abort does not claim an operator abort", async () => {
  const {deps, sequence} = fixture("passed", {race: true});
  await assert.rejects(runTrialScenario(deps), /ended before operator abort/);
  assert(!sequence.includes("vehicle_trial_abort"));
  assert(sequence.includes("trial-leave"));
});
test("latched timeout cleans up scoped active run and reports error", async () => {
  const {deps, sequence} = fixture("passed", {timeout: true});
  await assert.rejects(runTrialScenario(deps, "finish"), /deadline/);
  assert.equal(sequence.filter(s => s === "vehicle_trial_start").length, 1);
  assert.equal(sequence.filter(s => s === "vehicle_trial_abort").length, 1);
  assert(sequence.includes("trial-leave"));
});
test("post-return native RunId mismatch fails", async () => {
  const {deps} = fixture("passed", {mismatch: true});
  await assert.rejects(runTrialScenario(deps, "finish"), /Historical mismatch in snapshot/);
});

test("a new vehicle reusing native RunId after return is independent of history", async () => {
  const {deps} = fixture("failed", {replacement: true});
  const result = await runTrialScenario(deps, "finish", "failed");
  assert.equal(result.run_id, "world/vehicle/2");
  assert.equal(result.snapshot.RunId, 2);
});
