import assert from "node:assert/strict";
import { mkdir, readFile } from "node:fs/promises";
import { join } from "node:path";
import { withLiveSession } from "../../../tools/live/client.mjs";

const scenario = process.argv[2];
assert(["d4", "recovery", "historical"].includes(scenario));
const resume = process.argv[3] === "resume";
const dir = join("evidence/v1.1/WP8", process.argv[3] ? scenario + "-r2" : scenario);
await mkdir(dir, {recursive: true});
const historic = (await readFile("E:/Codex-bulid/Alignment_Demo_optimizing/build/v1.1-wp5b/build/wp5-runs/claude-baseline-r1/mcp.jsonl", "utf8"))
    .trim().split(/\r?\n/).map(JSON.parse);
const params = line => structuredClone(historic[line - 1].params.arguments);

await withLiveSession("wp8-" + scenario, dir, async ({run, record, list, window}) => {
    if (!resume) {
        await run.status("menu");
        await window("new-map");
    }
    const status = await run.status("level");
    const names = await list();
    assert(status.contract_hit && status.allow_write && status.available_save_slots === 7);
    for (const name of ["road_create", "road_diverge", "game_save", "game_reload_checkpoint",
        "road_profile_set", "road_structure_set", "view_screenshot"]) {
        assert(names.includes(name) && status.capabilities.includes(name), name);
    }
    await run.terrainReady();
    if (!resume) await run.roadEditor();
    assert.deepEqual(await run.list(), []);
    const camera = async (x, y, arm, yaw = 0) => {
        await run.call("camera_set", {location: {x, y, z: 18}, pitch: -80, arm_length_m: arm, yaw, fov: 90});
        await run.call("camera_focus", {point: {x, y, z: 18}, arm_length_m: arm});
        await run.call("camera_get");
        await run.call("view_screenshot");
    };
    const readRoads = async () => {
        for (const id of await run.list()) {
            await run.raw("road_get", {road_id: id});
            await run.raw("cross_section_get", {road_id: id});
        }
    };
    const save = async name => {
        const result = await run.call("game_save", {name});
        assert(result.saved && result.checkpoint.available);
        return result.checkpoint.checkpoint_id;
    };
    const reload = async id => {
        const result = await run.raw("game_reload_checkpoint", {save_operation_id: id});
        if (!result.isError) {
            assert.equal(result.structuredContent.topology, "verified");
            await run.terrainReady();
            await run.status("level");
        }
        return result;
    };
    if (scenario === "historical") {
        const reference = (await readFile("evidence/v1.0/Turbine/dev1/receipts.jsonl", "utf8")).trim().split(/\r?\n/).map(JSON.parse);
        for (const line of [15, 18, 20, 21, 26, 27, 30]) {
            const {name, args} = reference[line - 1];
            if (name === "road_create") await run.commit(name, args);
            else await run.call(name, args);
        }
        await readRoads();
        await run.call("view_screenshot");
        await record({attempt: "v1.0-dev1-negative-control", reference_line: 31});
        await run.raw("road_diverge", reference[30].args);
        await run.call("view_screenshot");
        await readRoads();
        return;
    }
    await camera(140, 0, 550, 90);
    const main = await run.commit("road_create", params(20));
    assert.equal(main.road_id, "0");
    await camera(140, 0, 700);
    const second = await run.commit("road_create", params(42));
    assert.equal(second.road_id, "1");
    await readRoads();
    await camera(140, 0, 700);
    await run.call("road_profile_get", {road_id: "1"});
    await save("WP8-before-profile");
    await run.commit("road_profile_set", params(52));
    await run.commit("road_profile_set", params(64));
    await run.commit("road_structure_set", params(74));
    const base = await save("WP8-before-ramp");
    await readRoads();
    await run.call("road_profile_get", {road_id: "1"});
    await run.call("road_structure_get", {road_id: "1"});
    const initial = await reload(base);
    assert(!initial.isError, JSON.stringify(initial.structuredContent));

    const attempt = async (label, args, arm, x, y) => {
        await record({attempt: label});
        await camera(x, y, arm);
        await readRoads();
        const result = await run.raw("road_diverge", args);
        await run.call("view_screenshot");
        await run.raw("road_list", {limit: 1000});
        if (!result.isError) {
            await readRoads();
            await run.raw("traffic_verify", {road_ids: ["0","1",result.structuredContent.ramp_road_id]});
        } else {
            await run.raw("operation_get", {operation_id: result.structuredContent.data.operation_id});
        }
        return result;
    };

    if (scenario === "d4") {
        const cases = [
            [56, 116, 420, 160, 0, {action: "move", elevation_m: 21.6, point_index: 1, road_id: "1"}],
            [100, 204, 500, 140, -60, {action: "move", elevation_m: 20.4, point_index: 1, road_id: "1"}],
        ];
        for (const [historicalId, line, arm, x, y, profile] of cases) {
            await camera(140, 0, 700);
            await run.commit("road_profile_set", profile);
            const checkpoint = await save("WP8-D4-" + historicalId);
            const original = params(line);
            await attempt("original-" + historicalId, original, arm, x, y);
            const restored = await reload(checkpoint);
            if (restored.isError) break;
            const variant = structuredClone(original);
            if (historicalId === 100) variant.side = "Right";
            else variant.ramp_control_points = [original.ramp_control_points[0], original.ramp_control_points.at(-1)];
            await attempt("one-variable-" + historicalId, variant, arm, x, y);
            assert(!(await reload(base)).isError);
        }
    } else {
        const result = await attempt("historical-102", params(208), 500, 140, -20);
        const data = result.structuredContent?.data;
        if (result.isError && data?.submitted === false && data.cleanup_verified === false) {
            await run.raw("game_save", {dry_run: true});
            await run.raw("game_save");
        }
        const createAfter = async () => {
            await camera(-220, -175, 400);
            await run.raw("road_create", {road_class: "Expressway", cross_section: "EXPWY_4L_26m_100",
                design_speed_kmh: 100, control_points: [{x: -220, y: -260, z: 15}, {x: -220, y: -90, z: 15}]});
            await run.call("view_screenshot");
            await readRoads();
        };
        if (data?.cleanup_verified === true) await createAfter();
        const restored = await reload(base);
        if (!restored.isError) {
            await readRoads();
            await createAfter();
        }
    }
});
