import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { mkdir, readFile, writeFile, appendFile, copyFile, readdir, open, unlink } from "node:fs/promises";
import { basename, dirname, join, resolve } from "node:path";
import { tmpdir } from "node:os";
import { fileURLToPath } from "node:url";
import { setTimeout as wait } from "node:timers/promises";
import { CallToolResultSchema } from "@modelcontextprotocol/sdk/types.js";
import { z } from "zod";
import { GameSession, archives, digest, exe, expectedHash, freshSession, repo, savedSlot, stageReload, verifyStagedSlot, waitFor, type Save } from "./wp7-session.js";

type Body = Record<string, unknown>;
const argsObject = z.record(z.string(), z.unknown());
const casesSchema = z.strictObject({
  rejections: z.array(z.strictObject({ tool: z.enum(["road_create","road_diverge","cross_section_select"]), args: argsObject })).optional(),
});
type Cases = z.infer<typeof casesSchema>;
const level = "/Game/Maps/Levels/MapLevel05";
const template = "EXPWY_6L_34.5m";
const fourLane = "EXPWY_4L_26m_100";
const rampTemplate = "RAMP_1L_9.25m";
const rampWarning = "匝道不能单向切换双向";
const editorBusy = "请先完成当前编辑并关闭游戏对话框";
const unsuitableSelection = "已选中的原生编辑目标无法用于整路操作";
const rampEnd = { x: -100, y: 160, z: 15 };
const usage = "node dist/write-scenario.js (--read-only | --write [--cases file.json] | --ramp-rejection)";
export function options(args: string[]) {
  if (args.length === 1 && args[0] === "--ramp-rejection") return { write: true, rampOnly: true };
  if (args.length === 1 && ["--write","--read-only"].includes(args[0])) return { write: args[0] === "--write" };
  if (args.length === 3 && ["--write","--read-only"].includes(args[0]) && args[1] === "--cases" && args[2] && !args[2].startsWith("-")) {
    return { write: args[0] === "--write", casesFile: args[2] };
  }
  throw Error(usage);
}

export function mayWrite(status: Body) {
  return status.mode === "level" && status.level === level && status.allow_write === true && status.executable_verified === true;
}

export function scopedArgs(args: Body, road: string) {
  const result = { ...args };
  for (const key of ["road_id","extend_road_id"]) {
    if (key in result) {
      assert.equal(result[key], "$road", "Fixtures may only reference the road created by this run");
      result[key] = road;
    }
  }
  assert(!("dry_run" in args), "Fixture must describe a commit");
  return result;
}

export function rejection(result: ReturnType<typeof CallToolResultSchema.parse>) {
  const body = result.structuredContent;
  assert(result.isError && body?.code === "E_GAME_REJECTED", "Expected a real game rejection");
  assert.equal(typeof body.message, "string");
  assert.deepEqual(result.content, [{ type: "text", text: body.message }]);
  const data = z.looseObject({ source: z.string(), messages: z.array(z.looseObject({ message: z.string(), source: z.string() })) }).parse(body.data);
  assert(data.messages.some(m => m.message === body.message && m.source === data.source), "No matching captured game message");
}

function roadIds(body: Body) {
  return z.array(z.looseObject({ road_id: z.string() })).parse(body.roads).map(r => r.road_id).sort();
}

// Editor handles can become a denser sampled centerline after baking the archive.
const positions = z.array(z.object({ x: z.number(), y: z.number(), z: z.number() })).min(2);
type Point = z.infer<typeof positions>[number];
const distance = (a: Point, b: Point) => Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z);
export function checkRoad(actual: Body, saved: Body) {
  for (const field of ["road_id","template_key","road_class","design_speed_kmh","min_lane_count","max_lane_count"])
    assert.deepEqual(actual[field], saved[field], "Road changed: " + field);
  assert(Math.abs(z.number().parse(actual.length_m) - z.number().parse(saved.length_m)) <= 0.05, "Road length changed");
  const old = positions.parse(saved.control_points), fresh = positions.parse(actual.control_points);
  assert(distance(old[0],fresh[0]) <= 0.05 && distance(old.at(-1)!,fresh.at(-1)!) <= 0.05, "Road endpoints changed");
  if (old.length === fresh.length) {
    old.forEach((point,i) => assert(distance(point,fresh[i]) <= 0.20, "Road control point changed at " + i));
  } else {
    const [anchors, samples] = old.length < fresh.length ? [old,fresh] : [fresh,old];
    let index = 1;
    for (const anchor of anchors.slice(1,-1)) {
      while (index < samples.length - 1 && distance(anchor,samples[index]) > 0.20) index++;
      assert(index < samples.length - 1, "Resampled road lost an ordered control point");
      index++;
    }
  }
  const connections = z.array(z.object({ ramp_road_id: z.string(), native_station_m: z.number().nullish(),
    direction: z.string().optional() }));
  const sorted = (v: unknown) => connections.parse(v ?? []).sort((a,b) => a.ramp_road_id.localeCompare(b.ramp_road_id));
  const a = sorted(actual.ramp_connections), b = sorted(saved.ramp_connections);
  assert.deepEqual(a.map(c => c.ramp_road_id), b.map(c => c.ramp_road_id), "Ramp connections changed");
  a.forEach((c,i) => {
    if (b[i].direction !== undefined) assert.equal(c.direction, b[i].direction, "Ramp direction changed");
    const before = b[i].native_station_m;
    assert(before != null && c.native_station_m != null,
      `Ramp ${c.ramp_road_id} topology matched; station unverified (before=${before ?? "unavailable"}, after=${c.native_station_m ?? "unavailable"})`);
    assert(Math.abs(c.native_station_m - before) <= 0.05, "Ramp station changed");
  });
}

export class Run {
  readonly seen = new Set<string>();
  readonly ready = new Set<string>();
  readonly skipped = new Map<string, string>();
  readonly errors: string[] = [];
  declared = new Set<string>();
  caps = new Set<string>();
  serial = 0;
  rampRejectionVerified = false;
  rampTipFrames: string[] = [];
  game!: GameSession;
  schema: Awaited<ReturnType<GameSession["client"]["listTools"]>>["tools"] = [];
  constructor(readonly dir: string) {}
  async record(event: Body) {
    await appendFile(join(this.dir, "receipts.jsonl"), JSON.stringify({ time: new Date().toISOString(), ...event }) + "\n");
  }
  async connect(user: string, save?: Save) {
    this.game = new GameSession(user);
    const pid = await this.game.start(save);
    const listing = await this.game.client.listTools();
    this.declared = new Set(listing.tools.map(t => t.name));
    this.schema = listing.tools;
    await this.record({ pid, user, tools: [...this.declared] });
  }
  async raw(name: string, args: Body = {}, timeout = 65000) {
    if (name === "view_screenshot") args = { ...args, width: 960, height: 540 };
    const r = CallToolResultSchema.parse(await this.game.client.callTool({ name, arguments: args }, CallToolResultSchema, { timeout }));
    const files = [];
    for (const item of r.content) if (item.type === "image") {
      const file = String(++this.serial).padStart(3, "0") + "-" + name + ".png";
      await writeFile(join(this.dir, file), Buffer.from(item.data, "base64"), { flag: "wx" });
      files.push(file);
    }
    await this.record({ name, args, isError: !!r.isError, body: r.structuredContent,
      text: r.content.filter(c => c.type === "text").map(c => c.text), files });
    return r;
  }
  async call(name: string, args: Body = {}): Promise<Body> {
    assert(this.declared.has(name), "MCP does not advertise " + name);
    const r = await this.raw(name, args);
    if (r.isError || !r.structuredContent) throw Error(name + ": " + JSON.stringify(r.structuredContent ?? r.content));
    if (name === "view_screenshot") assert(r.content.some(c => c.type === "image"), "Missing MCP image");
    if (args.dry_run === true) this.ready.add(name);
    else { this.seen.add(name); this.skipped.delete(name); }
    return r.structuredContent;
  }
  async status(mode: "menu" | "level", timeout = 60000) {
    const s = await waitFor(mode, async () => {
      const r = await this.raw("game_status");
      if (r.isError) {
        if (["E_TIMEOUT","E_GAME_STATE","E_NOT_CONNECTED"].includes(String(r.structuredContent?.code))) return;
        throw Error(JSON.stringify(r.structuredContent));
      }
      const s = r.structuredContent;
      if (s?.mode === "level") assert.equal(s.level, level, "Unexpected level");
      if (s?.mode === mode) return s;
    }, timeout);
    this.seen.add("game_status");
    this.caps = new Set(z.array(z.string()).parse(s.capabilities));
    return s;
  }
  async dryRun(name: string, args: Body = {}, timeout = 45000) {
    assert(this.declared.has(name), "MCP does not advertise " + name);
    const until = Date.now() + timeout;
    return waitFor(name + " dry_run: 当前关卡不能原生保存", async () => {
      const r = await this.raw(name, { ...args, dry_run: true }, Math.max(1, until - Date.now()));
      if (r.isError && r.structuredContent?.code === "E_GAME_STATE" &&
        r.structuredContent.message === "当前关卡不能原生保存") return;
      if (!r.isError) this.ready.add(name);
      return r;
    }, timeout);
  }
  async commit(name: string, args: Body = {}) {
    const status = await this.call("game_status");
    assert(mayWrite(status) && Array.isArray(status.capabilities) && status.capabilities.includes(name), "Write unavailable: " + name);
    const probe = await this.editorPreflight(name,args);
    assert(!probe.isError, name + " dry_run: " + JSON.stringify(probe.structuredContent ?? probe.content));
    assert.deepEqual(probe.structuredContent, { dry_run: true, ready: true });
    return this.call(name, args);
  }
  async editorPreflight(name: string, args: Body) {
    const probe = await this.dryRun(name,args);
    const error = probe.structuredContent;
    if (probe.isError && error?.code === "E_GAME_STATE" && (error.message === editorBusy ||
      (name === "cross_section_apply" && error.message === unsuitableSelection))) {
      await this.record({ editorRecovery: name, args, message: error.message, action: "release-road" });
      await this.game.window("release-road");
      return this.dryRun(name,args);
    }
    return probe;
  }
  async save() {
    const before = await archives(this.game.user);
    const receipt = await this.commit("game_save");
    const file = await waitFor("new manual slot " + receipt.slot, async () => savedSlot(before, await archives(this.game.user), receipt.slot), 12000);
    await this.record({ manualSave: receipt.name, ...file });
    return file;
  }
  async terrainReady(timeout = 45000) {
    await waitFor("terrain_sample(0,0)", async () => {
      const r = await this.raw("terrain_sample", { points: [{ x: 0, y: 0 }] });
      if (r.isError) {
        if (r.structuredContent?.code === "E_GAME_STATE" && r.structuredContent.message === "地形未就绪") return;
        throw Error("terrain_sample: " + JSON.stringify(r.structuredContent ?? r.content));
      }
      z.tuple([z.object({ x: z.literal(0), y: z.literal(0), z: z.number() })]).parse(r.structuredContent?.points);
      this.seen.add("terrain_sample");
      return true;
    }, timeout);
  }
  async reads() {
    const ids: string[] = [];
    const reads: [string, Body][] = [["camera_get", {}], ["road_list", { limit: 1000 }], ["cross_section_templates", {}],
      ["traffic_verify", {}], ["view_screenshot", {}]];
    for (const [name,args] of reads) {
      if (!this.declared.has(name) || !this.caps.has(name)) { this.skipped.set(name, "Not advertised by this build"); continue; }
      try {
        const body = await this.call(name,args);
        if (name === "road_list") ids.push(...roadIds(body));
      } catch (e) { this.errors.push(String(e)); }
    }
    if (ids.length && this.caps.has("road_get")) {
      try {
        await this.call("road_get", { road_id: ids[0] });
        if (this.caps.has("cross_section_get") && this.declared.has("cross_section_get")) {
          await this.call("cross_section_get", { road_id: ids[0] });
        }
      } catch (e) { this.errors.push(String(e)); }
    } else this.skipped.set("road_get", "No readable road in the new map");
  }
  async list() { return roadIds(await this.call("road_list", { limit: 1000 })); }
  detail(id: string) { return this.call("road_get", { road_id: id }); }
  async create(x: 0 | 180, backup: "none" | "slot" = "none") {
    const endY = x === 0 ? 180 : 160;
    const before = await this.list();
    const created = await this.commit("road_create", { backup, road_class: "Expressway", design_speed_kmh: 120, cross_section: template,
      control_points: [{ x, y: -endY, z: 15 }, { x, y: endY, z: 15 }] });
    const id = z.string().parse(created.road_id);
    assert(!before.includes(id), "Create returned a pre-existing road");
    assert.deepEqual(await this.list(), [...before,id].sort());
    const detail = await this.detail(id);
    assert.equal(detail.template_key, template);
    assert(Number(detail.length_m) > 0);
    return id;
  }
  async roadEditor() {
    await this.game.window("template");
    await this.call("camera_set", { location: { x: 0, y: 0, z: 14 }, arm_length_m: 800, pitch: -80, yaw: 0 });
    await wait(700);
    const list = await this.call("cross_section_templates");
    assert(z.array(z.looseObject({ key: z.string() })).parse(list.templates).some(t => t.key === template));
  }
  async selectTemplates(id?: string) {
    const get = "cross_section_get", select = "cross_section_select";
    if (![get,select].every(n => this.caps.has(n) && this.declared.has(n))) {
      this.skipped.set(select, "G1 read or editor selection capability unavailable");
      return;
    }
    const before = id === undefined ? undefined : await this.call(get, { road_id: id });
    const detail = id === undefined ? undefined : await this.detail(id);
    const catalog = await this.call("cross_section_templates");
    const entries = z.array(z.looseObject({ key: z.string() })).parse(catalog.templates);
    assert(entries.some(t => t.key === template), "Reference template missing");
    const alternate = entries.find(t => t.key === fourLane);
    assert(alternate, "No second native template to select");
    for (const key of [alternate.key, template]) {
      const receipt = await this.commit(select, { template_key: key });
      const active = receipt.selected_key;
      assert.equal(active,key,"Unexpected editor template readback");
      if (id !== undefined) {
        assert.deepEqual(await this.call(get, { road_id: id }), before, "Selection changed the existing road section");
        checkRoad(await this.detail(id), detail!);
      }
      await this.record({ editorSelection: key, reportedKey: active, committedRoadChecked: id });
    }
    return before;
  }
  async selectApplyTarget(id: string, key: string, ramp: boolean) {
    const name = "cross_section_apply";
    const status = await this.call("game_status");
    assert(mayWrite(status) && this.declared.has(name) && Array.isArray(status.capabilities) && status.capabilities.includes(name),
      "WP5 scoped apply unavailable for this build");
    const args = { road_id: id, template_key: key };
    let result = await this.editorPreflight(name,args);
    if (result.isError && result.structuredContent?.code === "E_GAME_STATE" &&
      result.structuredContent.message === unsuitableSelection) {
      let focus;
      if (!ramp) {
        const d = await this.detail(id);
        focus = { road_id: id, station_m: Number(d.length_m) / 2 };
      } else {
        // Ramps are excluded from the WP6 main-road station lookup.
        focus = { point: { x: rampEnd.x + 1.5, y: rampEnd.y - 4, z: rampEnd.z } };
      }
      await this.call("camera_set", { yaw: 0, pitch: -85, arm_length_m: 120 });
      await this.call("camera_focus", { ...focus, arm_length_m: 120 });
      await wait(650);
      await this.game.window("pick-road");
      result = await this.dryRun(name,args);
    }
    assert(!result.isError, "Native editor did not confirm road " + id + ": " + JSON.stringify(result.structuredContent));
    assert.deepEqual(result.structuredContent, { dry_run: true, ready: true });
    await this.record({ scopedApplyPreflight: args });
    return args;
  }

  async applyIsolated(id: string) {
    const before = await this.call("cross_section_get", { road_id: id });
    assert.equal(before.template_key,template);
    const ids = await this.list();
    const original = await this.detail(id);
    assert.deepEqual(original.ramp_connections ?? [],[]);
    const args = await this.selectApplyTarget(id,fourLane,false);
    const receipt = await this.call("cross_section_apply",{ ...args, backup: "slot" });
    assert.equal(receipt.road_id,id);
    assert.equal(receipt.previous_key,template);
    assert.equal(receipt.template_key,fourLane);
    assert.equal(typeof receipt.backup,"string");
    const section = await this.call("cross_section_get", { road_id: id });
    assert.equal(section.road_id,id);
    assert.equal(section.template_key,fourLane);
    assert.deepEqual(receipt.cross_section,section);
    assert.notDeepEqual(section.lanes,before.lanes,"Actor lane parameters did not change");
    const after = await this.detail(id);
    assert.equal(after.template_key,fourLane);
    checkRoad(after,z.record(z.string(),z.unknown()).parse(receipt.road));
    assert.deepEqual(await this.list(),ids);
    checkRoad(after, { ...original, template_key: fourLane, min_lane_count: after.min_lane_count,
      max_lane_count: after.max_lane_count, design_speed_kmh: after.design_speed_kmh });
    await this.game.window("capture");
    await this.record({ verifiedIsolatedApply: id, previous: template, current: fourLane });
    return section;
  }

  async diverge(id: string) {
    const ramp = await this.commit("road_diverge", { road_id: id, s_nose_m: 100, n_before: 3,
      n_main_after: 3, n_ramp: 1, ramp_design_speed_kmh: 70,
      ramp_control_points: [{ x: 0, y: -80, z: 14 }, rampEnd] });
    assert.equal(ramp.main_road_id,id);
    const rampId = z.string().parse(ramp.ramp_road_id);
    const detail = await this.detail(id);
    assert(z.array(z.looseObject({ ramp_road_id: z.string() })).parse(detail.ramp_connections).some(c => c.ramp_road_id === rampId));
    return rampId;
  }

  async publishTipFrames(folder: string) {
    const result = await promisify(execFile)("powershell.exe", ["-NoProfile","-NonInteractive","-File",
      join(repo,"tools/wp7-tip-frames.ps1"),"-Folder",folder,"-ExpectedText",rampWarning], { timeout: 90000, windowsHide: true });
    for (const name of result.stdout.split(/\r?\n/).filter(Boolean)) {
      assert(/^frame-\d+\.jpg$/.test(name) && this.rampTipFrames.length < 2, "Unexpected capture result");
      const out = basename(folder) + "-" + name;
      await copyFile(join(folder,name),join(this.dir,out));
      this.rampTipFrames.push(out);
    }
  }

  async rejectRamp(id: string, ramp: string) {
    const ids = await this.list();
    const main = await this.detail(id);
    const before = await this.call("cross_section_get", { road_id: ramp });
    assert.equal(before.road_id,ramp);
    assert.equal(before.template_key,rampTemplate);
    assert.equal(main.template_key,template);
    assert(z.array(z.looseObject({ ramp_road_id: z.string() })).parse(main.ramp_connections).some(c => c.ramp_road_id === ramp));
    const args = await this.selectApplyTarget(ramp,template,true);
    const burst = "tip-" + randomUUID();
    const folder = join(dirname(this.game.user),burst);
    await this.record({ capture: burst, rawFolder: folder, tool: "cross_section_apply", args });
    const result = await this.game.captureTip(burst, async () => {
      await this.record({ capture: burst, submitting: "cross_section_apply", args });
      return this.raw("cross_section_apply",args);
    });
    const receipt = result.structuredContent;
    await this.record({ capture: burst, receipt, text: result.content.filter(item => item.type === "text") });
    if (result.isError && receipt?.code === "E_GAME_REJECTED" && receipt.message === rampWarning) {
      try { await this.publishTipFrames(folder); }
      catch (e) { await this.record({ capture: burst, ocrError: String(e) }); }
      if (!this.rampTipFrames.length) this.skipped.set("on-screen ramp tip","Review raw capture " + folder);
      await this.record({ capture: burst, matchingFrames: this.rampTipFrames, receipt });
    }
    const after = await this.call("cross_section_get", { road_id: ramp });
    const current = await this.detail(id);
    rejection(result);
    assert.equal(result.structuredContent?.message,rampWarning,"Unexpected native refusal");
    assert.deepEqual(after,before);
    checkRoad(current,main);
    assert.deepEqual(await this.list(),ids);
    this.rampRejectionVerified = true;
    await this.record({ verifiedRampRejection: { main: id, ramp, template_key: template, message: rampWarning } });
  }

  async refusals(id: string, cases: Cases) {
    for (const c of cases.rejections ?? []) {
      const args = scopedArgs(c.args,id);
      if (c.tool === "road_diverge") assert.equal(args.road_id,id);
      const before = await this.list();
      const detail = await this.detail(id);
      const status = await this.call("game_status");
      assert(mayWrite(status) && Array.isArray(status.capabilities) && status.capabilities.includes(c.tool));
      const result = await this.raw(c.tool,args); // Exactly one submission, including on timeout.
      await this.game.window("capture");
      const after = await this.list();
      const afterDetail = await this.detail(id);
      rejection(result);
      assert.deepEqual(after,before);
      checkRoad(afterDetail,detail);
      await this.record({ verifiedGameRejection: c.tool });
    }
  }
}

async function blankMap(run: Run) {
  await run.game.window("new-map");
  const status = await run.status("level");
  await run.terrainReady();
  return status;
}

async function freshMap(run: Run, user: string) {
  await mkdir(user);
  await run.connect(user);
  await run.status("menu");
  assert.deepEqual(await archives(user), [], "Existing archives on the new-game menu");
  await wait(1000);
  return blankMap(run);
}

export async function loadSavedRoad(run: Run, final: Save, id: string, timeout = 60000, exerciseEdits = false) {
  await verifyStagedSlot(run.game.user,final);
  await blankMap(run);
  const backups = exerciseEdits ? await freshEdits(run,final) : [];
  assert(!(await run.list()).includes(id), "Reload target already present before loading");
  await run.game.loadSlot(final,backups);
  await run.status("level");
  await run.terrainReady();
  await waitFor("saved road " + id, async () => {
    const result = await run.raw("road_list", { limit: 1000 });
    if (result.isError) {
      if (["E_GAME_STATE","E_TIMEOUT","E_NOT_CONNECTED"].includes(String(result.structuredContent?.code))) return;
      throw Error(JSON.stringify(result.structuredContent));
    }
    if (result.structuredContent && roadIds(result.structuredContent).includes(id)) return true;
  }, timeout);
  await run.status("level");
  await run.terrainReady();
  await verifyStagedSlot(run.game.user,final,backups);
}

async function freshEdits(run: Run, staged?: Save) {
  const before = await run.list();
  assert.deepEqual(before, [], "Edits require a newly opened empty map");
  await run.roadEditor();
  await run.create(180, "slot");
  await run.commit("edit_undo", { backup: "slot" });
  assert.deepEqual(await run.list(),before);
  const temp = await run.create(180, "slot");
  await run.commit("road_delete", { road_id: temp, backup: "slot" });
  assert.deepEqual(await run.list(),before);
  const backups = (await archives(run.game.user)).filter(s => s.path !== staged?.path && /\/Manual_[1-7]\.dsarchive$/.test(s.path));
  assert.equal(backups.length,4,"Expected four native edit backups");
  await run.record({ verifiedFreshEdits: true, backups });
  return backups;
}

async function reloadCheckpoint(run: Run, source: string, dest: string, save: Save, id: string, exerciseEdits = false) {
  await run.game.close();
  await stageReload(source,dest,save);
  await run.connect(dest,save);
  await run.status("menu");
  await loadSavedRoad(run,save,id,60000,exerciseEdits);
  await run.record({ verifiedReload: save, profile: basename(dest) });
}

export async function exercise(run: Run, session: string, write: boolean, cases: Cases, rampOnly = false) {
  const user = join(session, "user");
  const status = await freshMap(run,user);
  await run.game.window("capture");
  if (!rampOnly) await run.reads();
  if (!write || !mayWrite(status)) {
    run.skipped.set("write acceptance", write ? "Build or allow_write gate is closed" : "Read-only run");
    return;
  }
  if (run.errors.length) throw Error("Read failures before first write");
  const required = rampOnly ? ["road_create","road_diverge","cross_section_apply"] : ["road_create","road_diverge","road_delete","edit_undo","game_save"];
  for (const n of required) if (!run.caps.has(n) || !run.declared.has(n)) run.skipped.set(n,"Write capability unavailable");
  if (required.some(n => run.skipped.has(n))) {
    if (!rampOnly && ["cross_section_get","cross_section_select"].every(n => run.declared.has(n) && run.caps.has(n))) {
      const [road] = await run.list();
      await run.game.window("template");
      await run.selectTemplates(road);
    }
    return;
  }
  const supported = run.caps.has("cross_section_apply") && run.declared.has("cross_section_apply");
  if (!supported) {
    run.skipped.set("cross_section_apply","WP5 scoped apply is unavailable in this build");
    if (rampOnly) return;
  }
  if (!rampOnly) {
    await run.save();
    // Use the sequence measured on MapLevel05, without restoring a stale pawn position.
    await run.call("camera_move", { dx_m: 1, dy_m: 3, dz_m: 0, frame: "world" });
    await run.call("camera_zoom", { arm_length_m: 700 });
    await run.call("camera_orbit", { dyaw_deg: 5, dpitch_deg: -10 });
    await run.call("camera_focus", { point: { x: 0, y: 0, z: 14 } });
  }
  await run.roadEditor();
  const id = await run.create(0);
  if (rampOnly) {
    const ramp = await run.diverge(id);
    await run.rejectRamp(id,ramp);
    return;
  }

  await run.save(); // Isolated six-lane checkpoint in the original profile.
  // Build the ramp with the same native editor that created its parent.
  const ramp = await run.diverge(id);
  const final = await run.save();
  const prior = await run.detail(id);
  const section = await run.call("cross_section_get", { road_id: id });
  const rampSection = await run.call("cross_section_get", { road_id: ramp });
  const ids = await run.list();
  if (supported) {
    try {
      await run.rejectRamp(id,ramp);
    } catch (e) { run.errors.push("Native ramp refusal: " + e); }
  }

  const extras = join(session,"extras-user"), edits = join(session,"edits-user");
  let four: { id: string, save: Save, detail: Body, section: Body } | undefined;
  try {
    await run.game.close();
    await freshMap(run,extras);
    await run.roadEditor();
    const isolated = await run.create(0);
    if (supported) {
      try {
        const section = await run.applyIsolated(isolated);
        const detail = await run.detail(isolated);
        assert.equal(detail.template_key,fourLane);
        four = { id: isolated, save: await run.save(), detail, section };
      } catch (e) { run.errors.push("Isolated road apply: " + e); }
    }
    await run.selectTemplates(isolated);
    await run.refusals(isolated,cases);
  } catch (e) { run.errors.push("Fresh extras profile: " + e); }

  try {
    if (four) {
      // The staged archive is untouched while undo/delete run on a NEW blank map.
      await reloadCheckpoint(run,extras,edits,four.save,four.id,true);
      checkRoad(await run.detail(four.id),four.detail);
      assert.deepEqual(await run.call("cross_section_get", { road_id: four.id }),four.section);
    } else {
      await run.game.close();
      await freshMap(run,edits);
      await freshEdits(run);
    }
  } catch (e) {
    run.errors.push("Fresh edits or four-lane reload: " + e);
  }

  await reloadCheckpoint(run,user,join(session,"reload-user"),final,id);
  assert.deepEqual(await run.list(),ids);
  checkRoad(await run.detail(id),prior);
  assert.deepEqual(await run.call("cross_section_get", { road_id: id }),section);
  assert.deepEqual(await run.call("cross_section_get", { road_id: ramp }),rampSection);
  await run.call("view_screenshot");
}

async function main() {
  const config = options(process.argv.slice(2));
  const cases = config.casesFile ? casesSchema.parse(JSON.parse(await readFile(config.casesFile,"utf8"))) : {};
  assert.equal(process.platform,"win32","Requires Windows");
  const hash = await digest(exe);
  assert.equal(hash,expectedHash,"Game EXE changed; confirm the WP3 contract");
  const lockPath = join(tmpdir(),"alignment-wp7-session.lock");
  const lock = await open(lockPath,"wx");
  try {
    await lock.writeFile(String(process.pid));
    const session = await freshSession();
    const dir = join(repo,"evidence/mcp/WP7",basename(session));
    await mkdir(dirname(dir),{ recursive: true });
    await mkdir(dir);
    const run = new Run(dir);
    console.log("WP7 receipts: " + dir);
    await run.record({ session, exe, sha256: hash, requested: config.rampOnly ? "ramp-rejection" : config.write ? "write" : "read-only" });
    try { await exercise(run,session,config.write,cases,config.rampOnly); }
    catch (e) { run.errors.push(String(e)); }
    finally {
      try { await run.game?.close(); } catch (e) { run.errors.push("Closing game: " + e); }
      for (const item of await readdir(session, { withFileTypes: true })) {
        if (item.isFile() && item.name.endsWith(".jpg")) await copyFile(join(session,item.name),join(dir,item.name));
        if (item.isDirectory() && ["user","edits-user","extras-user","reload-user"].includes(item.name)) {
          try { await run.record({ profile: item.name, archives: await archives(join(session,item.name)) }); }
          catch (e) { run.errors.push("Hashing archives: " + e); }
        }
      }
    }
    const tools = Object.fromEntries([...run.declared].map(n => [n, run.seen.has(n) ? "successful MCP call" : run.skipped.get(n) ?? (run.ready.has(n) ? "dry run only" : "not exercised")]));
    const complete = config.write && !config.rampOnly && run.rampRejectionVerified && !run.errors.length && !run.skipped.size && [...run.declared].every(n => run.seen.has(n));
    const focusedPass = config.rampOnly && run.rampRejectionVerified && run.rampTipFrames.length > 0 && !run.errors.length;
    const summary = { status: focusedPass ? "ramp rejection verified" : complete ? "write scenario passed" : !config.write && !run.errors.length ? "read-only observations completed" : "incomplete",
      fullScenarioVerified: complete, rampRejectionVerified: run.rampRejectionVerified, rampTipFrames: run.rampTipFrames, tools,
      skipped: Object.fromEntries(run.skipped), errors: run.errors };
    await writeFile(join(dir,"tools.json"),JSON.stringify(run.schema ?? [],null,2));
    await writeFile(join(dir,"summary.json"),JSON.stringify(summary,null,2));
    console.log(JSON.stringify(summary,null,2));
    if (run.errors.length || (config.write && !complete && !focusedPass)) process.exitCode = 2;
  } finally { await lock.close(); await unlink(lockPath); }
}
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  if (process.argv.includes("--help")) console.log(usage);
  else main().catch(e => { console.error(String(e)); process.exitCode = 1; });
}
