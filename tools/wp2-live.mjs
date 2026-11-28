// Archived phase acceptance script.
// Run only with the isolated dev-env profile and the relay bound to its Shipping PID.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { appendFile, mkdir, readFile, writeFile } from "node:fs/promises";
import { createHash } from "node:crypto";
import { basename, dirname, join, resolve } from "node:path";
import { setTimeout as wait } from "node:timers/promises";
import { Run, checkRoad } from "../src/mcp-server/dist/write-scenario.js";
import { archives, repo, manualSlot, expectedHash, waitFor } from "../src/mcp-server/dist/wp7-session.js";
const require = createRequire(new URL("../src/mcp-server/package.json", import.meta.url));
const { Client } = require("@modelcontextprotocol/sdk/client/index.js");
const { StdioClientTransport } = require("@modelcontextprotocol/sdk/client/stdio.js");
const { userDir: user, pid, relay } = JSON.parse(await readFile(join(repo, "build/wp2-session.json"), "utf8"));
assert.equal(dirname(user), resolve(repo, "build"));
assert.match(basename(user), /^test-user-[a-f0-9-]{36}$/);
assert.match(relay, /^alignment-wp7-[a-f0-9-]{36}$/);
const dir = join(repo, "evidence/mcp3/WP2/live", basename(user));
await mkdir(dir, { recursive: true });
const client = new Client({ name: "wp2-live", version: "1" });
const run = new Run(dir);
const exec = promisify(execFile);
const windowAction = (action, ...args) => exec("pwsh", [
    "-NoProfile", "-File", join(repo, "tools/wp7-session.ps1"), "-Action", action,
    "-GamePid", String(pid), "-UserDir", user, ...args
], { windowsHide: true, timeout: 45000 });
run.game = { client, user, window: windowAction };
const hash = v => createHash("sha256").update(JSON.stringify(v)).digest("hex");
let failedWrite;
run.record = async (e) => {
    if (e.isError && e.body?.data?.operation_id)
        failedWrite = e.body.data.operation_id;
    // Store the native result only once. Text-only rejection evidence retains the exact MCP text.
    if (e.name && !e.isError)
        delete e.text;
    if (e.name === "cross_section_templates" && !e.isError)
        e.body = { keys: e.body.templates.map(row => row.key) };
    if (e.name === "game_status" && !e.isError)
        e.body = { mode: e.body.mode, level: e.body.level, sha256: e.body.executable_sha256, allow_write: e.body.allow_write };
    await appendFile(join(dir, "receipts.jsonl"), JSON.stringify({ time: new Date().toISOString(), ...e }) + "\n");
};
const manual = async () => (await archives(user)).filter(x => x.path.includes("/Manual_"));
const six = "EXPWY_6L_34.5m", four = "EXPWY_4L_26m_100";

async function snapshot() {
    const roads = {};
    for (const id of await run.list())
        roads[id] = { detail: await run.detail(id), section: await run.call("cross_section_get", { road_id: id }) };
    return roads;
}

function unchanged(before, after, ignore = []) {
    for (const [id, old] of Object.entries(before)) {
        if (ignore.includes(id))
            continue;
        assert(after[id], "Missing non-target " + id);
        checkRoad(after[id].detail, old.detail);
        assert.deepEqual(after[id].section, old.section);
    }
}

async function edit(name, args = {}, ignore = []) {
    const before = await snapshot(), slots = await manual();
    const receipt = await run.commit(name, args);
    assert.equal(receipt.effect, "applied");
    assert(receipt.operation_id);
    const query = await run.call("operation_get", { operation_id: receipt.operation_id });
    assert.deepEqual(query.receipt.result, receipt);
    assert(query.current_readback.result, JSON.stringify(query.current_readback));
    const after = await snapshot(), next = await manual();
    if (args.backup === "slot") {
        assert.equal(next.length, slots.length + 1);
        for (const slot of slots)
            assert(next.some(s => s.path === slot.path && s.sha256 === slot.sha256));
    }
    else {
        assert.equal(receipt.backup, null);
        assert.deepEqual(next, slots);
    }
    unchanged(before, after, ignore);
    if (name === "road_create") {
        assert(!before[receipt.road_id]);
        assert.equal(after[receipt.road_id].detail.template_key, args.cross_section);
        assert(after[receipt.road_id].detail.length_m > 0);
    }
    else if (name === "cross_section_apply") {
        const target = after[args.road_id];
        assert.equal(target.detail.template_key, args.template_key);
        assert.deepEqual(receipt.cross_section, target.section);
        checkRoad(target.detail, receipt.road);
        assert.notDeepEqual(target.section.lanes, before[args.road_id].section.lanes);
    }
    else if (name === "cross_section_select") {
        assert.equal(receipt.selected_key, args.template_key);
    }
    else if (name === "road_diverge") {
        const ramp = receipt.ramp_road_id;
        assert(!before[ramp]);
        assert.equal(after[ramp].detail.road_class, "Ramp");
        assert(after[args.road_id].detail.ramp_connections?.some(c => c.ramp_road_id === ramp &&
            Math.abs(c.native_station_m - receipt.native_station_m) <= 0.05), "New ramp connection missing");
    }
    const expected = new Set(Object.keys(before));
    if (name === "road_create")
        expected.add(receipt.road_id);
    if (name === "road_diverge")
        expected.add(receipt.ramp_road_id);
    if (name === "road_delete" || name === "edit_undo")
        expected.delete(ignore[0]);
    assert.deepEqual(Object.keys(after).sort(), [...expected].sort());
    await run.record({ verified: name, operation_id: receipt.operation_id, manual: next, nonTargets: Object.keys(before).filter(id => !ignore.includes(id)),
        before: hash(before), after: hash(after) });
    console.log(name, receipt.operation_id, Object.keys(after), next.length, JSON.stringify(receipt.game_messages));
    return receipt;
}
function createArgs(x) {
    return { road_class: "Expressway", design_speed_kmh: 120, cross_section: six,
        control_points: [{ x, y: -160, z: 15 }, { x, y: 160, z: 15 }] };
}

async function create(x) { return (await edit("road_create", createArgs(x))).road_id; }

async function timedCreate(x) {
    const args = createArgs(x), before = await snapshot(), slots = await manual();
    const ready = await run.editorPreflight("road_create", args);
    assert(!ready.isError, JSON.stringify(ready.structuredContent));
    const response = await run.raw("road_create", args);
    const e = response.structuredContent;
    assert(response.isError && e.code === "E_TIMEOUT" && e.data.effect === "unknown", JSON.stringify(e));
    const query = await waitFor("receipt after client timeout", async () => {
        const q = await run.raw("operation_get", { operation_id: e.data.operation_id });
        if (q.isError && q.structuredContent.code === "E_NOT_CONNECTED")
            return;
        assert(!q.isError, JSON.stringify(q.structuredContent));
        return q.structuredContent;
    }, 30000);
    const result = query.receipt.result;
    assert.equal(result?.effect, "applied", JSON.stringify(query));
    assert.equal(result.operation_id, e.data.operation_id);
    const after = await snapshot();
    assert(!before[result.road_id]);
    assert.deepEqual(Object.keys(after).sort(), [...Object.keys(before), result.road_id].sort());
    unchanged(before, after);
    assert.deepEqual(await manual(), slots);
    await run.record({ confirmedAfterTimeout: e.data.operation_id, deadline_ms: 250, method: "road_create", result,
        before_ids: Object.keys(before), after_ids: Object.keys(after), nonTargets: Object.keys(before), manual: slots });
    console.log("Confirmed one create after timeout", result.road_id);
}

async function load(save, roads) {
    const existing = await manual();
    assert(existing.some(s => s.path === save.path && s.sha256 === save.sha256));
    const prior = await snapshot();
    const sameIds = JSON.stringify(Object.keys(prior).sort()) === JSON.stringify(Object.keys(roads).sort());
    await run.record({ loadRequested: save, priorRoads: Object.keys(prior), savedRoads: Object.keys(roads) });
    let finished = false;
    const action = windowAction("load-slot", "-Slot", String(manualSlot(save))).finally(() => { finished = true; });
    // For an immediate reload the saved road IDs already match. Sample through the
    // native loading transition without creating a second road or editing the slot.
    const observe = async () => {
        if (!sameIds)
            return;
        const before = Object.keys(prior).sort();
        let last;
        while (!finished) {
            const result = await run.raw("road_list", { limit: 1000 });
            const state = result.isError ? result.structuredContent.code : result.structuredContent.roads.map(r => r.road_id).sort();
            if (JSON.stringify(state) !== JSON.stringify(last))
                await run.record({ loadingSample: state, savedRoads: before });
            last = state;
            await wait(100);
        }
    };
    await Promise.all([action, observe()]);
    await run.status("level");
    await run.terrainReady();
    await verifyLoaded(save, roads);
}

async function verifyLoaded(save, roads) {
    await waitFor("stable saved road set", async () => {
        const r = await run.raw("road_list", { limit: 1000 });
        if (r.isError && ["E_GAME_STATE", "E_TIMEOUT", "E_NOT_CONNECTED"].includes(r.structuredContent?.code))
            return;
        assert(!r.isError, JSON.stringify(r.structuredContent));
        const ids = r.structuredContent.roads.map(row => row.road_id).sort();
        return JSON.stringify(ids) === JSON.stringify(Object.keys(roads).sort()) ? true : undefined;
    });
    const after = await snapshot();
    assert.deepEqual(Object.keys(after), Object.keys(roads));
    unchanged(roads, after);
    await run.record({ loaded: save, verifiedRoads: Object.keys(after), detailDigest: hash(after) });
}

const commands = process.argv.slice(2);
try {
    const shortDeadline = commands.length === 1 && commands[0].startsWith("timeout:");
    const server = shortDeadline ? "tools/wp2-timeout-server.mjs" : "src/mcp-server/dist/index.js";
    await client.connect(new StdioClientTransport({ command: process.execPath, args: [join(repo, server)], env: { ALIGNMENT_PIPE: "\\\\.\\pipe\\" + relay } }));
    run.declared = new Set((await client.listTools()).tools.map(t => t.name));
    const status = await run.call("game_status");
    assert.equal(status.executable_sha256.toUpperCase(), expectedHash);
    for (const cmd of commands) {
        const [action, param] = cmd.split(":");
        if (action === "init") {
            assert.deepEqual(await archives(user), []);
            assert.equal(status.mode, "menu");
            await run.record({ user, pid, sha256: expectedHash, relay });
            await windowAction("new-map");
            await run.status("level");
            await run.terrainReady();
            await run.roadEditor();
        }
        else if (action === "panel")
            await run.roadEditor();
        else if (action === "release")
            await windowAction("release-road");
        else if (action === "select")
            await edit("cross_section_select", { template_key: param === "4" ? four : six });
        else if (action === "timeout" && shortDeadline)
            await timedCreate(Number(param));
        else if (action === "create")
            await create(Number(param));
        else if (action === "delete")
            await edit("road_delete", { road_id: param }, [param]);
        else if (action === "undo")
            await edit("edit_undo", {}, [param]);
        else if (action === "apply") {
            const [id, lanes] = param.split(",");
            await edit("cross_section_apply", { road_id: id, template_key: lanes === "4" ? four : six }, [id]);
        }
        else if (action === "diverge" || action === "longramp") {
            const [id, xText] = param.split(",");
            const x = Number(xText ?? 140);
            const long = action === "longramp";
            const points = long
                ? [{ x, y: -60, z: 14 }, { x: x - 100, y: 160, z: 14 }]
                : [{ x, y: 0, z: 14 }, { x: x - 27, y: 15, z: 14 }];
            await edit("road_diverge", {
                road_id: id, s_nose_m: long ? 100 : 160, n_before: 3, n_main_after: 3,
                n_ramp: 1, side: "Right", exit_form: "Direct", ramp_design_speed_kmh: 70,
                ramp_control_points: points
            }, [id]);
        }
        else if (action === "cycle") {
            for (let i = 0; i < Number(param); i++) {
                const id = await create(-100);
                await edit("road_delete", { road_id: id }, [id]);
            }
        }
        else if (action === "save") {
            const roads = await snapshot(), save = await run.save();
            await writeFile(join(user, "wp2-slot-" + manualSlot(save) + ".json"), JSON.stringify({ save, roads }), { flag: "wx" });
            console.log("SAVED", save);
            const saved = await snapshot();
            assert.deepEqual(Object.keys(saved), Object.keys(roads));
            unchanged(roads, saved);
        }
        else if (action === "load" || action === "verifyloaded") {
            const { save, roads } = JSON.parse(await readFile(join(user, "wp2-slot-" + Number(param) + ".json"), "utf8"));
            if (action === "load")
                await load(save, roads);
            else
                await verifyLoaded(save, roads);
        }
        else if (action === "backup")
            await edit("cross_section_select", { template_key: param === "6" ? six : four, backup: "slot" });
        else if (action === "fullslot") {
            const slots = await manual(), roads = await snapshot();
            assert.equal(slots.length, 7);
            const args = { template_key: six, backup: "slot" };
            const rejected = await run.raw("cross_section_select", args);
            assert(rejected.isError);
            assert.equal(rejected.structuredContent.code, "E_GAME_STATE");
            assert.equal(rejected.structuredContent.message, "原生写入所需的空存档槽不足");
            const q = await run.call("operation_get", { operation_id: rejected.structuredContent.data.operation_id });
            assert.deepEqual(q.receipt.error, rejected.structuredContent);
            assert.deepEqual(await manual(), slots);
            const after = await snapshot();
            assert.deepEqual(Object.keys(roads), Object.keys(after));
            unchanged(roads, after);
            await run.record({ fullSlotRefusal: rejected.structuredContent, manual: slots, roadIds: Object.keys(roads) });
        }
        else if (action === "inspect")
            console.log("roads", await run.list(), "slots", await manual());
        else if (action === "query")
            console.log(JSON.stringify(await run.call("operation_get", { operation_id: param })));
        else
            throw Error("Unknown action " + cmd);
        await wait(600);
    }
}
catch (e) {
    if (failedWrite)
        await run.raw("operation_get", { operation_id: failedWrite }).catch(() => { });
    await run.record({ stopped: commands, reason: String(e), archives: await archives(user) });
    throw e;
}
finally {
    await client.close();
}
