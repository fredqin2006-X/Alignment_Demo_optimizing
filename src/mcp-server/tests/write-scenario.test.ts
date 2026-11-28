import { afterEach, expect, test, vi } from "vitest";
import { mkdtemp, mkdir, readFile, writeFile, rm, link } from "node:fs/promises";
import { join, dirname } from "node:path";
import { tmpdir } from "node:os";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { CallToolRequestSchema, ListToolsRequestSchema } from "@modelcontextprotocol/sdk/types.js";
import { exercise, mayWrite, options, rejection, Run, scopedArgs } from "../src/write-scenario.js";
import { archives, savedSlot, stageReload, type GameSession } from "../src/wp7-session.js";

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
  const call = vi.spyOn(run, "call").mockImplementation(async name => {
    expect(readTools).toContain(name);
    return name === "road_list" ? { roads: [{ road_id: "5" }] } : {};
  });
  await exercise(run, dir, requested, {});
  expect(window.mock.calls).toEqual([["new-map"], ["capture"]]);
  expect(call.mock.calls.map(c => c[0])).toEqual(["camera_get","road_list","cross_section_templates",
    "terrain_sample","traffic_verify","view_screenshot","road_get"]);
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
  const details = { road_id: "7", template_key: reference, sections: [] };
  let active = reference;
  const selections: unknown[] = [];
  const server = new Server({ name: "offline-G1", version: "1" }, { capabilities: { tools: {} } });
  server.setRequestHandler(ListToolsRequestSchema, async () => ({
    tools: names.map(name => ({ name, inputSchema: { type: "object" as const } })),
  }));
  server.setRequestHandler(CallToolRequestSchema, async ({ params: { name, arguments: args } }) => {
    let body;
    if (name === "game_status") body = { ...writable, capabilities: names };
    else if (name === catalog) body = { templates: [{ key: reference }, { key: "other" }], active_template_key: active };
    else if (name === select) {
      selections.push(args);
      if (args?.dry_run) body = { dry_run: true, ready: true };
      else { active = String(args?.template_key); body = { template_key: active }; }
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
    expect(selections).toEqual([{ template_key: "other", dry_run: true },{ template_key: "other" },
      { template_key: reference, dry_run: true },{ template_key: reference }]);
    expect(run.skipped.size).toBe(0);
  } finally { await client.close(); await server.close(); }
});
