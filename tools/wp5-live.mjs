// Archived phase acceptance script.
// One scenario per fresh WP2 isolated session, using its PID-bound relay.
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { mkdir, readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { basename, dirname, join, resolve } from "node:path";
import { promisify } from "node:util";
import { Run, checkRoad } from "../src/mcp-server/dist/write-scenario.js";
import { archives, digest, exe, expectedHash, manualSlot, repo, waitFor } from "../src/mcp-server/dist/wp7-session.js";

const scenario = process.argv[2];
assert(["exit", "entry", "template"].includes(scenario), "Choose exit, entry or template");
assert.equal(await digest(exe), expectedHash);
const { userDir: user, pid, relay } = JSON.parse(await readFile(join(repo, "build/wp2-session.json"), "utf8"));
assert.equal(dirname(user), resolve(repo, "build"));
assert.match(basename(user), /^test-user-[a-f0-9-]{36}$/);
assert.match(relay, /^alignment-wp7-[a-f0-9-]{36}$/);
assert.deepEqual(await archives(user), []);
const dir = join(repo, "evidence/mcp3/WP5", basename(user));
await mkdir(dir); // A second invocation cannot overwrite or resume a write run.
const require = createRequire(new URL("../src/mcp-server/package.json", import.meta.url));
const { Client } = require("@modelcontextprotocol/sdk/client/index.js");
const { StdioClientTransport } = require("@modelcontextprotocol/sdk/client/stdio.js");
const client = new Client({ name: "wp5-acceptance", version: "1" });
const window = (action, ...args) => promisify(execFile)("pwsh", ["-NoProfile", "-File", join(repo, "tools/wp7-session.ps1"),
    "-Action", action, "-GamePid", String(pid), "-UserDir", user, ...args], { windowsHide: true, timeout: 45000 });
const run = new Run(dir);
run.game = { client, user, window };

async function snapshot() {
    const roads = {};
    for (const id of await run.list()) {
        roads[id] = { detail: await run.detail(id), section: await run.call("cross_section_get", { road_id: id }) };
    }
    return roads;
}

function sameRoads(actual, expected) {
    assert.deepEqual(Object.keys(actual).sort(), Object.keys(expected).sort());
    for (const [id, saved] of Object.entries(expected)) {
        checkRoad(actual[id].detail, saved.detail);
        assert.deepEqual(actual[id].section, saved.section);
        assert(!actual[id].detail.ramp_core_error, actual[id].detail.ramp_core_error);
        const detail = actual[id].detail;
        assert.equal(detail.sections.length, saved.detail.sections.length);
        detail.sections.forEach((section, i) => {
            const before = saved.detail.sections[i];
            assert.deepEqual(section.xs, before.xs);
            assert(Math.abs(section.s_start_m - before.s_start_m) <= 0.05 && Math.abs(section.s_end_m - before.s_end_m) <= 0.05);
        });
        const lanePairs = links => links.map(l => JSON.stringify([l.from_lane, l.to_lane])).sort();
        assert.deepEqual(lanePairs(detail.links), lanePairs(saved.detail.links));
    }
}

async function loadCheckpoint(file, saved) {
    assert((await archives(user)).some(row => row.path === file.path && row.sha256 === file.sha256));
    const marker = await run.create(-100);
    assert(!saved[marker]);
    await window("load-slot", "-Slot", String(manualSlot(file)));
    await run.status("level");
    await run.terrainReady();
    await waitFor("saved roads after the marker disappears", async () => {
        const r = await run.raw("road_list", { limit: 1000 });
        if (r.isError && ["E_GAME_STATE", "E_TIMEOUT", "E_NOT_CONNECTED"].includes(r.structuredContent.code)) return;
        assert(!r.isError, JSON.stringify(r.structuredContent));
        const ids = r.structuredContent.roads.map(row => row.road_id).sort();
        return JSON.stringify(ids) === JSON.stringify(Object.keys(saved).sort()) || undefined;
    });
    await run.record({ loadedSlot: file, markerRemoved: marker, savedRoads: Object.keys(saved) });
    return snapshot();
}

async function saveReload(saved) {
    const file = await run.save();
    const onSave = await snapshot();
    const onReload = await loadCheckpoint(file, saved);
    // Native OpenDRIVE can populate sections after an edit has already returned.
    // Verify the saved geometry against the edit, then compare the saved and reloaded graph.
    assert.deepEqual(Object.keys(onSave).sort(), Object.keys(saved).sort());
    for (const [id, row] of Object.entries(saved)) {
        checkRoad(onSave[id].detail, row.detail);
        assert.deepEqual(onSave[id].section, row.section);
    }
    for (const [stage, observed] of [["saved", onSave], ["reloaded", onReload]]) {
        for (const [main, row] of Object.entries(saved)) {
            const expected = row.detail.ramp_connections ?? [];
            const links = observed[main]?.detail.ramp_connections ?? [];
            for (const prior of expected) {
                const matches = links.filter(c => c.ramp_road_id === prior.ramp_road_id);
                const actual = matches.length === 1 ? matches[0] : null;
                const before = prior.native_station_m ?? null, after = actual?.native_station_m ?? null;
                await run.record({ stage, main, prior, matches, topologyVerified: !!actual &&
                    actual.direction === prior.direction && ["entry","exit"].includes(actual.direction),
                    stationBefore: before, stationAfter: after, stationCheck: before === null || after === null ?
                        "unavailable" : Math.abs(before - after) <= 0.05 ? "matched" : "changed" });
            }
        }
    }
    sameRoads(onReload, onSave);
}

async function ramp(main, repaired) {
    const entry = scenario === "entry";
    const [station, x, y] = entry ? (repaired ? [230, 40, -160] : [110, 103, -196])
        : (repaired ? [100, 40, 160] : [160, 113, 15]);
    const receipt = await run.commit(entry ? "road_merge" : "road_diverge", {
        road_id: main, s_nose_m: station, side: "Right", n_before: 3, n_main_after: 3, n_ramp: 1,
        ramp_design_speed_kmh: 70, ramp_control_points: [{ x: 140, y: station - 160, z: 14 }, { x, y, z: 14 }],
    });
    const query = await run.call("operation_get", { operation_id: receipt.operation_id });
    assert.deepEqual(query.receipt.result, receipt);
    assert.equal(receipt.effect, "applied", JSON.stringify(receipt));
    assert.equal(receipt.connection_status, "verified");
    assert.equal(receipt.main_road_id, main);
    const link = (await run.detail(main)).ramp_connections.find(c => c.ramp_road_id === receipt.ramp_road_id);
    assert(link && link.direction === scenario && link.m_RoadOut === !entry && link.outIsSubHead === !entry);
    assert(Number.isFinite(link.native_station_m) && Number.isFinite(receipt.native_station_m) &&
        Math.abs(link.native_station_m - receipt.native_station_m) <= 0.05);
    return receipt;
}

async function review(ids) {
    const r = await run.raw("design_review", { road_ids: ids });
    if (!r.isError) return r.structuredContent;
    assert.equal(r.structuredContent.code, "E_DESIGN_REVIEW_PENDING");
    return r.structuredContent.data;
}

async function repair(main, baseline) {
    const checkpoint = await run.save();
    sameRoads(await snapshot(), baseline);
    const flagged = await ramp(main, false);
    const warning = scenario === "exit" ? text => text === "匝道长度不足" : text => text.startsWith("前方长度不足");
    const issue = flagged.feedback.find(f => warning(f.message));
    assert(issue?.feedback_id && flagged.review_state === "pending");
    assert(flagged.game_messages.some(m => m.message === issue.message));
    const gate = await review([main, flagged.ramp_road_id]);
    assert.equal(gate.verdict, "issues");
    assert(gate.issues.some(i => i.feedback_id === issue.feedback_id && i.message === issue.message));
    await run.call("view_screenshot");
    const original = await snapshot();
    const undoProbe = await run.editorPreflight("edit_undo", {});
    assert.deepEqual(undoProbe.structuredContent, { dry_run: true, ready: true });
    const undoReply = await run.raw("edit_undo");
    const body = undoReply.structuredContent;
    const undo = undoReply.isError ? body.data : body;
    const replay = await run.call("operation_get", { operation_id: undo.operation_id });
    assert.deepEqual(replay.receipt[undoReply.isError ? "error" : "result"], body);
    const afterUndo = await snapshot();
    assert.deepEqual(Object.keys(afterUndo).sort(), Object.keys(baseline).sort());
    if (undoReply.isError) {
        assert.equal(body.code, "E_GAME_STATE");
        assert.equal(undo.effect, "partial");
        assert.equal(undo.ramp_present, false);
        assert(undo.evaluation.coverage.some(row => row.road_id === flagged.ramp_road_id && row.status === "removed"));
    } else {
        assert.equal(undo.main_road_id, main);
        assert.equal(undo.ramp_road_id, flagged.ramp_road_id);
        assert.equal(undo.restoration?.ramp_removed, true);
    }
    if (undo.effect === "partial") {
        await run.record({ fullUndoVerified: false, undo, parentAfter: afterUndo[main], parentBefore: baseline[main],
            reviewAfterPartialUndo: await review([main]) });
        sameRoads(await loadCheckpoint(checkpoint, baseline), baseline);
        await run.record({ baselineRecoveredFromSlot: checkpoint.path, fullUndoVerified: false });
        await run.roadEditor();
    } else {
        assert.equal(undo.effect, "applied");
        assert.deepEqual(undo.restoration, { ramp_removed: true, geometry: true, lanes: true, sections: true, connections: true });
        sameRoads(afterUndo, baseline);
        await run.record({ fullUndoVerified: true, operation: undo.operation_id });
    }
    const replacement = await ramp(main, true);
    const saved = await snapshot();
    assert.notDeepEqual(saved[replacement.ramp_road_id].detail.control_points, original[flagged.ramp_road_id].detail.control_points);
    assert(!replacement.feedback.some(f => warning(f.message)));
    assert(!replacement.game_messages.some(m => warning(m.message)));
    const after = await review([main, replacement.ramp_road_id]);
    assert(!replacement.data?.truncated && !after.coverage.truncated, "Incomplete feedback capture");
    for (const id of [main, replacement.ramp_road_id]) {
        assert(after.coverage.native_reads.some(row => row.road_id === id && row.status === "read"));
    }
    const remaining = [...after.issues, ...after.accepted_by_caller, ...after.coverage.unattributed];
    assert(!remaining.some(i => i.feedback_id === issue.feedback_id || warning(i.message)));
    await run.record({ removedOperation: flagged.operation_id, replacementOperation: replacement.operation_id,
        sameStageMessageNotObserved: issue.message, reviewVerdict: after.verdict });
    await run.call("view_screenshot");
    await saveReload(saved);
    return undo.effect === "applied";
}

try {
    await client.connect(new StdioClientTransport({ command: process.execPath, args: [join(repo, "src/mcp-server/dist/index.js")],
        env: { ALIGNMENT_PIPE: "\\\\.\\pipe\\" + relay, ALIGNMENT_SCREENSHOT_ROOT: join(dirname(exe), "ue4ss/Mods/AlignmentBridge/screenshots") } }));
    run.declared = new Set((await client.listTools()).tools.map(t => t.name));
    const status = await run.status("menu");
    assert.equal(status.executable_sha256.toUpperCase(), expectedHash);
    await run.record({ scenario, pid, user, executable_sha256: expectedHash });
    await window("new-map");
    await run.status("level");
    await run.terrainReady();
    await run.roadEditor();
    const main = await run.create(140);
    const baseline = await snapshot();
    let fullUndoVerified;
    if (scenario === "template") {
        const changed = await run.commit("cross_section_apply", { road_id: main, template_key: "EXPWY_4L_26m_100" });
        assert.equal(changed.effect, "applied");
        assert.notDeepEqual((await snapshot())[main].section.lanes, baseline[main].section.lanes);
        const undo = await run.commit("edit_undo", {});
        assert.equal(undo.operation, "cross_section.apply");
        assert.equal(undo.effect, "applied");
        sameRoads(await snapshot(), baseline);
        fullUndoVerified = true;
    } else {
        fullUndoVerified = await repair(main, baseline);
    }
    await run.record({ scenario, repairAndReloadVerified: scenario !== "template", fullUndoVerified });
    assert(fullUndoVerified, "Repair and reload verified independently. Parent restoration by undo remains incomplete.");
} catch (e) {
    await run.record({ stopped: scenario, reason: String(e) });
    throw e;
} finally {
    try { await run.record({ archives: await archives(user) }); } finally { await client.close(); }
}
