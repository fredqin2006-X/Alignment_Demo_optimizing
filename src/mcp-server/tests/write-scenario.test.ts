import { afterEach, expect, test, vi } from "vitest";
import { mkdtemp, mkdir, readFile, writeFile, rm, link } from "node:fs/promises";
import { join, dirname, basename } from "node:path";
import { tmpdir } from "node:os";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { CallToolRequestSchema, ListToolsRequestSchema } from "@modelcontextprotocol/sdk/types.js";
import { checkRoad, loadSavedRoad, exercise, mayWrite, options, rejection, Run, scopedArgs } from "../src/write-scenario.js";
import { archives, manualSlot, verifyStagedSlot, savedSlot, stageReload, type GameSession } from "../src/wp7-session.js";

const roots: string[] = [];
async function temp() {
  const root = await mkdtemp(join(tmpdir(), "wp7-offline-"));
  roots.push(root);
  return root;
}
afterEach(async () => { for (const root of roots.splice(0)) await rm(root, { recursive: true, force: true }); });

test("CLI requires an explicit mode and cannot attach, import a user directory or select a pipe", () => {
  for (const args of [[], ["--write","--read-only"], ["--write","--user-dir","existing"], ["--attach","100"],
    ["--write","--pipe","elsewhere"], ["--write","--cases","--attach"]]) expect(() => options(args)).toThrow();
  expect(options(["--read-only"])).toEqual({ write: false });
  expect(options(["--write","--cases","confirmed.json"])).toEqual({ write: true, casesFile: "confirmed.json" });
});

const level = "/Game/Maps/Levels/MapLevel05";
const readTools = ["game_status","camera_get","road_list","road_get","terrain_sample","cross_section_templates","traffic_verify","view_screenshot"];
const writable = { mode: "level", level, allow_write: true, executable_verified: true, capabilities: readTools };
test("writes require all positive signals for the target level", () => {
  expect(mayWrite(writable)).toBe(true);
  for (const override of [{ level: "MapLevel05" }, { mode: "menu" }, { allow_write: false },
    { executable_verified: undefined }, { allow_write: "true" }]) expect(mayWrite({ ...writable, ...override })).toBe(false);
});

test.each([
  { requested: false, status: writable },
  { requested: true, status: { ...writable, executable_verified: false } },
  { requested: true, status: { ...writable, allow_write: false } },
  { requested: true, status: writable }, // tools absent even though flags are true
])("read-only fallback makes only read calls after the new-map menu", async ({ requested, status }) => {
  const dir = await temp();
  const run = new Run(dir);
  const window = vi.fn();
  vi.spyOn(run, "connect").mockImplementation(async user => {
    run.game = { user, window } as unknown as GameSession;
    run.declared = new Set(readTools);
  });
  vi.spyOn(run, "status").mockImplementation(async mode => {
    run.caps = new Set(readTools);
    return { ...status, mode };
  });
  const terrain = vi.spyOn(run,"terrainReady").mockResolvedValue();
  const call = vi.spyOn(run, "call").mockImplementation(async name => {
    expect(readTools).toContain(name);
    return name === "road_list" ? { roads: [{ road_id: "5" }] } : {};
  });
  await exercise(run, dir, requested, {});
  expect(terrain).toHaveBeenCalledTimes(1);
  expect(window.mock.calls).toEqual([["new-map"], ["capture"]]);
  expect(call.mock.calls.map(c => c[0])).toEqual(["camera_get","road_list","cross_section_templates",
    "traffic_verify","view_screenshot","road_get"]);
  expect(run.skipped.size).toBeGreaterThan(0);
});

test("an imported archive on the menu aborts before any click or road request", async () => {
  const dir = await temp();
  const run = new Run(dir);
  const window = vi.fn();
  vi.spyOn(run, "connect").mockImplementation(async user => {
    run.game = { user, window } as unknown as GameSession;
    const file = join(user,"Saved/DSRecord/Archive/Level_5/Manual_1.dsarchive");
    await mkdir(dirname(file), { recursive: true }); await writeFile(file,"unexpected");
  });
  vi.spyOn(run, "status").mockResolvedValue({ mode: "menu" });
  await expect(exercise(run,dir,true,{})).rejects.toThrow("Existing archives");
  expect(window).not.toHaveBeenCalled();
});

test("reload is staged exclusively from the hashed slot produced by this run", async () => {
  const dir = await temp();
  const user = join(dir,"user"), reload = join(dir,"reload-user");
  const file = join(user,"Saved/DSRecord/Archive/Level_5/Manual_1.dsarchive");
  const config = join(user,"Saved/Config/Windows/GameUserSettings.ini");
  await mkdir(dirname(file), { recursive: true }); await mkdir(dirname(config), { recursive: true });
  await writeFile(config,"fixture"); await writeFile(file,"abc");
  const saves = await archives(user);
  expect(saves).toEqual([{ path: "Saved/DSRecord/Archive/Level_5/Manual_1.dsarchive", bytes: 3,
    sha256: "BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD" }]);
  expect(savedSlot([], saves, 2)).toBeUndefined();
  expect(() => savedSlot(saves,saves,1)).toThrow("occupied slot");
  expect(() => savedSlot([],saves,"1")).toThrow("slot receipt");
  await expect(stageReload(user,reload,{ ...saves[0], path: "../Manual_1.dsarchive" })).rejects.toThrow();
  await writeFile(file,"changed");
  await expect(stageReload(user,reload,saves[0])).rejects.toThrow("changed");
  await writeFile(file,"abc");
  await writeFile(join(dirname(file),"Manual_2.dsarchive"),"other run-created slot");
  await stageReload(user,reload,saves[0]);
  expect(await archives(reload)).toEqual(saves);
  await expect(stageReload(user,reload,saves[0])).rejects.toThrow();
  expect(await readFile(file,"utf8")).toBe("abc");
  await link(file,join(dirname(file),"Manual_3.dsarchive"));
  await expect(archives(user)).rejects.toThrow("private regular file");
});

test("a refusal needs the unmodified text, matching captured source and real game error", () => {
  const msg = "  游戏提示\n第二行。 ";
  const r = { content: [{ type: "text" as const, text: msg }], isError: true, structuredContent: {
    code: "E_GAME_REJECTED", message: msg, data: { source: "message_box", messages: [{ message: msg, source: "message_box" }] },
  } };
  rejection(r);
  expect(() => rejection({ ...r, content: [{ type: "text", text: msg.trim() }] })).toThrow();
  expect(() => rejection({ ...r, structuredContent: { ...r.structuredContent,code: "E_GAME_STATE" } })).toThrow();
  expect(scopedArgs({ road_id: "$road" },"7")).toEqual({ road_id: "7" });
  expect(() => scopedArgs({ extend_road_id: "0" },"7")).toThrow();
});

test("G1 selects an alternate editor template and restores the 120 km/h reference without editing the road", async () => {
  const run = new Run(await temp());
  const select = "cross_section_select", get = "cross_section_get", catalog = "cross_section_templates";
  const names = [get,select,catalog,"game_status","road_get"];
  run.caps = run.declared = new Set(names);
  const reference = "EXPWY_6L_34.5m";
  const details = { road_id: "7", template_key: reference, sections: [], length_m: 10,
    control_points: [{ x: 0, y: 0, z: 0 },{ x: 0, y: 10, z: 0 }] };
  let active = reference;
  const selections: unknown[] = [];
  const server = new Server({ name: "offline-G1", version: "1" }, { capabilities: { tools: {} } });
  server.setRequestHandler(ListToolsRequestSchema, async () => ({
    tools: names.map(name => ({ name, inputSchema: { type: "object" as const } })),
  }));
  server.setRequestHandler(CallToolRequestSchema, async ({ params: { name, arguments: args } }) => {
    let body;
    if (name === "game_status") body = { ...writable, capabilities: names };
    else if (name === catalog) body = { templates: [{ key: reference }, { key: "EXPWY_4L_26m_100" }], active_template_key: active };
    else if (name === select) {
      selections.push(args);
      if (args?.dry_run) body = { dry_run: true, ready: true };
      else { active = String(args?.template_key); body = { selected_key: active }; }
    } else {
      expect([get,"road_get"]).toContain(name);
      expect(args).toEqual({ road_id: "7" });
      body = details;
    }
    return { structuredContent: body, content: [{ type: "text", text: JSON.stringify(body) }] };
  });
  const [local,remote] = InMemoryTransport.createLinkedPair();
  const client = new Client({ name: "scenario-test", version: "1" });
  run.game = { client } as GameSession;
  try {
    await server.connect(remote);
    await client.connect(local);
    expect(await run.selectTemplates("7")).toEqual(details);
    expect(selections).toEqual([{ template_key: "EXPWY_4L_26m_100", dry_run: true },{ template_key: "EXPWY_4L_26m_100" },
      { template_key: reference, dry_run: true },{ template_key: reference }]);
    expect(run.skipped.size).toBe(0);
  } finally { await client.close(); await server.close(); }
});

test("reload selects the verified manual row once and waits for the saved road, including on timeout", async () => {
  const dir = await temp(), user = join(dir,"reload-user");
  const path = join(user,"Saved/DSRecord/Archive/Level_5/Manual_6.dsarchive");
  await mkdir(dirname(path),{ recursive: true });
  await writeFile(path,"test save");
  const [save] = await archives(user);
  const loadSlot = vi.fn(), window = vi.fn();
  const run = new Run(dir);
  run.game = { user, loadSlot, window } as unknown as GameSession;
  vi.spyOn(run,"status").mockResolvedValue(writable);
  vi.spyOn(run,"terrainReady").mockResolvedValue();
  vi.spyOn(run,"list").mockResolvedValue([]);
  const raw = vi.spyOn(run,"raw").mockResolvedValue({ content: [], structuredContent: { roads: [] } });
  raw.mockResolvedValueOnce({ content: [], structuredContent: { roads: [{ road_id: "7" }] } });
  await loadSavedRoad(run,save,"7");
  expect(loadSlot.mock.calls).toEqual([[save,[]]]);
  expect(await verifyStagedSlot(user,save)).toBe(6);
  await expect(loadSavedRoad(run,save,"7",1)).rejects.toThrow("Timed out waiting for saved road 7");
  expect(loadSlot).toHaveBeenCalledTimes(2);
  await writeFile(path,"changed");
  await expect(loadSavedRoad(run,save,"7")).rejects.toThrow("changed staged manual save");
  expect(window.mock.calls).toEqual([["new-map"],["new-map"]]);
  for (const n of [0,8]) expect(() => manualSlot({ ...save,path: save.path.replace("_6","_" + n) })).toThrow();
});

test("native road reload tolerates serialization and resampling while detecting geometry regressions", async () => {
  const readRoad = async (file: string) => JSON.parse(await readFile(new URL("../../../evidence/mcp/WP1/" + file,import.meta.url),"utf8")).body;
  const before = await readRoad("road-before.jsonl"), after = await readRoad("road-reload.jsonl");
  checkRoad(after,before);
  const link = { ramp_road_id: "2", direction: "entry" };
  expect(() => checkRoad({ ...after, ramp_connections: [{ ...link, native_station_m: null }] },
    { ...before, ramp_connections: [{ ...link, native_station_m: 110.0829214277 }] })).toThrow("after=unavailable");
  const changed = structuredClone(after);
  changed.control_points[0].x += 0.06;
  expect(() => checkRoad(changed,before)).toThrow("endpoints");
  expect(() => checkRoad({ ...after, length_m: after.length_m + 0.06 },before)).toThrow("length");
  expect(() => checkRoad({ ...after, template_key: "wrong" },before)).toThrow("template_key");
});

test("MCP viewport PNG requests pin the dimensions independently of the game window", async () => {
  const run = new Run(await temp());
  const callTool = vi.fn().mockResolvedValue({ content: [], structuredContent: {} });
  run.game = { client: { callTool } } as unknown as GameSession;
  await run.raw("view_screenshot");
  expect(callTool.mock.calls[0][0].arguments).toEqual({ width: 960, height: 540 });
});

test("terrain waits for the one observed loading error and immediately propagates other errors", async () => {
  const run = new Run(await temp());
  const raw = vi.spyOn(run,"raw");
  const busy = { content: [], isError: true, structuredContent: { code: "E_GAME_STATE", message: "地形未就绪" } };
  raw.mockResolvedValueOnce(busy).mockResolvedValueOnce({ content: [], structuredContent: { points: [{x:0,y:0,z:14}] } });
  await run.terrainReady();
  expect(raw.mock.calls).toEqual(Array(2).fill(["terrain_sample",{points:[{x:0,y:0}]}]));
  for (const [code,message] of [["E_TIMEOUT","地形未就绪"],["E_GAME_STATE","编辑器忙"]]) {
    raw.mockReset().mockResolvedValue({ ...busy, structuredContent: {code,message} });
    await expect(run.terrainReady()).rejects.toThrow(code);
    expect(raw).toHaveBeenCalledTimes(1);
  }
  raw.mockReset().mockResolvedValue(busy);
  await expect(run.terrainReady(1)).rejects.toThrow("Timed out waiting for terrain_sample(0,0)");
});

test("only the exact transient native save precondition repeats dry_run; writes are submitted once", async () => {
  const run = new Run(await temp());
  run.declared = new Set(["game_save","game_status"]);
  const failed = (code: string, message: string) => ({ content: [], isError: true, structuredContent: { code,message } });
  const busy = failed("E_GAME_STATE","当前关卡不能原生保存");
  const ok = (body: Record<string, unknown>) => ({ content: [], structuredContent: body });
  const status = ok({ ...writable, capabilities: ["game_save"] });
  const ready = ok({ dry_run: true, ready: true });
  const raw = vi.spyOn(run,"raw").mockResolvedValueOnce(status).mockResolvedValueOnce(busy)
    .mockResolvedValueOnce(ready).mockResolvedValueOnce(ok({slot: 2}));
  await expect(run.commit("game_save")).resolves.toEqual({slot: 2});
  expect(raw.mock.calls.map(([name,args]) => [name,args])).toEqual([
    ["game_status",{}], ["game_save",{dry_run:true}], ["game_save",{dry_run:true}], ["game_save",{}],
  ]);
  for (const r of [failed("E_TIMEOUT","当前关卡不能原生保存"), failed("E_GAME_STATE","当前关卡不能原生保存。")]) {
    raw.mockReset().mockResolvedValueOnce(status).mockResolvedValueOnce(r);
    await expect(run.commit("game_save")).rejects.toThrow(r.structuredContent.code);
    expect(raw).toHaveBeenCalledTimes(2);
  }
  raw.mockReset().mockResolvedValueOnce(status).mockResolvedValueOnce(ready).mockResolvedValueOnce(busy);
  await expect(run.commit("game_save")).rejects.toThrow("当前关卡不能原生保存");
  expect(raw).toHaveBeenCalledTimes(3);
  raw.mockReset().mockResolvedValue(busy);
  await expect(run.dryRun("game_save",{},1)).rejects.toThrow("Timed out waiting");
  expect(raw).toHaveBeenCalledTimes(1);
});

const baseMain = {
  road_id: "0", template_key: "EXPWY_6L_34.5m", road_class: "Expressway", design_speed_kmh: 120,
  length_m: 360, control_points: [{ x: 0, y: -180, z: 15 },{ x: 0, y: 180, z: 15 }],
  min_lane_count: 6, max_lane_count: 6, ramp_connections: [],
};

test.each([true,false])("ordinary busy preflight releases once and rechecks the same target (ready=%s)", async ready => {
  const run = new Run(await temp());
  const window = vi.fn();
  run.game = { window } as unknown as GameSession;
  const args = { road_id: "0" };
  vi.spyOn(run,"call").mockResolvedValueOnce({ ...writable, capabilities: ["road_diverge"] }).mockResolvedValue({});
  const busy = { isError: true, content: [], structuredContent: { code: "E_GAME_STATE", message: "请先完成当前编辑并关闭游戏对话框" } };
  const dry = vi.spyOn(run,"dryRun").mockResolvedValueOnce(busy)
    .mockResolvedValueOnce(ready ? {content:[],structuredContent:{dry_run:true,ready:true}} : busy);
  if (ready) await run.commit("road_diverge",args);
  else await expect(run.commit("road_diverge",args)).rejects.toThrow(busy.structuredContent.message);
  expect(window.mock.calls).toEqual([["release-road"]]);
  expect(dry.mock.calls).toEqual([["road_diverge",args],["road_diverge",args]]);
  expect(vi.mocked(run.call).mock.calls.filter(([name]) => name === "road_diverge")).toHaveLength(ready ? 1 : 0);
});

test("all writes use fresh maps, then both hashed checkpoints reload read-only", async () => {
  const dir = await temp(), run = new Run(dir);
  const tools = ["road_create","road_diverge","road_delete","edit_undo","game_save","cross_section_apply"];
  run.caps = run.declared = new Set(tools);
  let profile = "", state = "empty", tempRoad = false;
  const trace: string[] = [];
  const step = (event: string) => trace.push(profile + ":" + event);
  vi.spyOn(run,"connect").mockImplementation(async user => {
    profile = basename(user);
    state = "empty";
    run.game = { user, window: vi.fn(), close: vi.fn(), loadSlot: async (save: {path:string}) => {
      state = await readFile(join(user,save.path),"utf8");
      step("load " + state);
    }} as unknown as GameSession;
    const ini = join(user,"Saved/Config/Windows/GameUserSettings.ini");
    await mkdir(dirname(ini),{recursive:true});
    if (["user","extras-user"].includes(profile)) await writeFile(ini,"fixture");
  });
  vi.spyOn(run,"status").mockResolvedValue(writable);
  vi.spyOn(run,"terrainReady").mockResolvedValue();
  vi.spyOn(run,"reads").mockResolvedValue();
  vi.spyOn(run,"roadEditor").mockResolvedValue();
  vi.spyOn(run,"list").mockImplementation(async () => tempRoad ? ["2"] : state === "empty" ? [] : [state === "four" ? "4" : "0"]);
  vi.spyOn(run,"raw").mockImplementation(async () => ({content:[],structuredContent:{roads:(await run.list()).map(road_id => ({road_id}))}}));
  vi.spyOn(run,"detail").mockImplementation(async () => ({...baseMain,template_key:state === "four" ? "EXPWY_4L_26m_100" : baseMain.template_key,
    ramp_connections: state === "network" ? [{ ramp_road_id:"1",native_station_m:100 }] : []}));
  vi.spyOn(run,"call").mockImplementation(async () => ({ section:state }));
  const archive = async () => {
    const user = run.game.user;
    const occupied = (await archives(user)).map(manualSlot);
    const number = [1,2,3,4,5,6,7].find(slot => !occupied.includes(slot));
    expect(number).toBeDefined();
    const path = join(user,"Saved/DSRecord/Archive/Level_5","Manual_" + number + ".dsarchive");
    await mkdir(dirname(path),{recursive:true});
    await writeFile(path,state,{flag:"wx"});
    return (await archives(user)).find(s => basename(s.path) === basename(path))!;
  };
  vi.spyOn(run,"save").mockImplementation(async () => { step("save " + state); return archive(); });
  vi.spyOn(run,"create").mockImplementation(async x => {
    if (x === 0) { step("create main"); state = "six"; return profile === "user" ? "0" : "4"; }
    expect(state).toBe("empty");
    step("create temporary");
    await archive();
    tempRoad = true;
    return "2";
  });
  vi.spyOn(run,"diverge").mockImplementation(async () => { step("diverge"); state = "network"; return "1"; });
  vi.spyOn(run,"selectTemplates").mockImplementation(async id => { expect(id).toBe("4"); step("select templates"); return {}; });
  vi.spyOn(run,"applyIsolated").mockImplementation(async () => { step("apply"); state = "four"; return {section:state}; });
  vi.spyOn(run,"commit").mockImplementation(async name => { step(name); await archive(); tempRoad = false; return {}; });
  vi.spyOn(run,"rejectRamp").mockImplementation(async () => { step("reject " + state); });
  await exercise(run,dir,true,{});
  expect(run.errors).toEqual([]);
  expect(trace).toEqual(["user:save empty","user:create main","user:save six","user:diverge","user:save network",
    "user:reject network","extras-user:create main","extras-user:apply","extras-user:save four","extras-user:select templates",
    "edits-user:create temporary","edits-user:edit_undo","edits-user:create temporary","edits-user:road_delete",
    "edits-user:load four","reload-user:load network"]);
});

test("isolated apply requires native receipt, changed actor lanes and independent target readback", async () => {
  const run = new Run(await temp());
  const before = { road_id: "0", template_key: baseMain.template_key, lanes: [1,2,3,4,5,6] };
  const after = { road_id: "0", template_key: "EXPWY_4L_26m_100", lanes: [1,2,3,4] };
  const road = { ...baseMain, template_key: after.template_key, min_lane_count: 4, max_lane_count: 4 };
  vi.spyOn(run,"detail").mockResolvedValueOnce(baseMain).mockResolvedValueOnce(road);
  vi.spyOn(run,"list").mockResolvedValue(["0"]);
  vi.spyOn(run,"selectApplyTarget").mockResolvedValue({road_id:"0", template_key:after.template_key});
  run.game = {window:vi.fn()} as unknown as GameSession;
  const call = vi.spyOn(run,"call").mockResolvedValueOnce(before).mockResolvedValueOnce({
    road_id:"0", previous_key:before.template_key, template_key:after.template_key,
    backup:"isolated", road, cross_section:after,
  }).mockResolvedValueOnce(after);
  expect(await run.applyIsolated("0")).toEqual(after);
  expect(call.mock.calls.map(c => c[0])).toEqual(["cross_section_get","cross_section_apply","cross_section_get"]);
});

test.each(["native","wrong text","wrong id","bridge error","accepted"])("ramp probe: %s", async variant => {
  const run = new Run(await temp());
  run.caps = run.declared = new Set(["cross_section_apply"]);
  const main = { ...baseMain, ramp_connections:[{ramp_road_id:"1",native_station_m:100.27}] };
  const message = variant === "wrong text" ? "其他提示" : "匝道不能单向切换双向";
  vi.spyOn(run,"detail").mockResolvedValue(main);
  vi.spyOn(run,"list").mockResolvedValue(["0"]); // Ramps do not appear in road_list.
  vi.spyOn(run,"call").mockImplementation(async n => n === "game_status" ?
    {...writable,capabilities:["cross_section_apply"]} : {road_id:"1",template_key:"RAMP_1L_9.25m",lanes:[1]});
  const timeline: string[] = [];
  run.game = { user:join(run.dir,"user"), captureTip: async (_name:string, submit:()=>Promise<unknown>) => {
    timeline.push("first frame"); const r=await submit(); timeline.push("burst complete"); return r;
  }} as unknown as GameSession;
  const publish = vi.spyOn(run,"publishTipFrames").mockResolvedValue();
  const raw = vi.spyOn(run,"raw").mockImplementation(async (name,args) => {
    expect(name).toBe("cross_section_apply");
    expect(args?.road_id).toBe("1");
    expect(args?.template_key).toBe("EXPWY_6L_34.5m");
    if (args?.dry_run) return variant === "wrong id" ?
      {content:[],isError:true,structuredContent:{code:"E_NOT_FOUND",message:"absent"}} :
      {content:[],structuredContent:{dry_run:true,ready:true}};
    timeline.push("submit");
    return {content:[{type:"text" as const,text:message}],isError:variant!=="accepted",structuredContent:{
      code:variant==="bridge error" ? "E_GAME_STATE" : "E_GAME_REJECTED",message,
      data:{source:"tips_warning",messages:[{source:"tips_warning",message}]},
    }};
  });
  if (variant === "native") await run.rejectRamp("0","1");
  else await expect(run.rejectRamp("0","1")).rejects.toThrow();
  expect(run.rampRejectionVerified).toBe(variant === "native");
  expect(timeline).toEqual(variant === "wrong id" ? [] : ["first frame","submit","burst complete"]);
  expect(raw.mock.calls.length).toBe(variant === "wrong id" ? 1 : 2);
  expect(publish).toHaveBeenCalledTimes(variant === "native" ? 1 : 0);
});
