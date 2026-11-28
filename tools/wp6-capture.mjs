// Attach only to the coordinator's already started isolated WP2 session.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { execFile, spawn } from "node:child_process";
import { randomUUID, createHash } from "node:crypto";
import { appendFile, copyFile, mkdir, open, readFile, readdir, stat, writeFile } from "node:fs/promises";
import { basename, dirname, join, resolve } from "node:path";
import { createInterface } from "node:readline";
import { gzipSync } from "node:zlib";
import { setTimeout as wait } from "node:timers/promises";
import { promisify } from "node:util";
import { cases, checkCase, mainArgs, map as defaultMap, request } from "./wp6-cases.mjs";

const [flag, id, targetFile] = process.argv.slice(2);
if (flag !== "--live" || !(id === "prepare" || Object.hasOwn(cases,id))) {
  console.error("After slot allocation: node tools/wp6-capture.mjs --live prepare|CASE [survey-target.json]");
  process.exit(2);
}
const alternate = process.env.WP6_MAP04_CANDIDATE === "1";
if (alternate) assert.equal(id, "forbidden-crossing", "Map04 is scoped to the forbidden-area scenario");
const map = alternate ? "/Game/Maps/Levels/MapLevel04" : defaultMap;
const { Run } = await import("../src/mcp-server/dist/write-scenario.js");
const { archives, digest, exe, expectedHash, repo } = await import("../src/mcp-server/dist/wp7-session.js");
const require = createRequire(new URL("../src/mcp-server/package.json", import.meta.url));
const { Client } = require("@modelcontextprotocol/sdk/client/index.js");
const { StdioClientTransport } = require("@modelcontextprotocol/sdk/client/stdio.js");
const json = async file => JSON.parse(await readFile(file,"utf8"));
const save = (file, data) => writeFile(file, JSON.stringify(data,null,2)+"\n",{flag:"wx"});
const {pid, relay, userDir:user} = await json(join(repo,"build/wp2-session.json"));
assert.equal(dirname(user),resolve(repo,"build"));
assert.match(basename(user),/^test-user-[0-9a-f-]{36}$/i);
assert.match(relay,/^alignment-wp7-[0-9a-f-]{36}$/i);
assert(Number.isSafeInteger(pid) && pid > 0);
assert.equal((await readFile(join(user,"relay.out"),"utf8")).trim(), "READY " + pid);
assert.equal(await digest(exe),expectedHash);
const helper = join(repo,"tools/wp7-session.ps1");
const cli = (action,...extra) => ["-NoProfile","-File",helper,"-Action",action,"-GamePid",String(pid),"-UserDir",user,...extra];
const windowAction = (action,...extra) => promisify(execFile)("pwsh",cli(action,...extra),{windowsHide:true,timeout:45000});
const mods = join(dirname(exe),"ue4ss/Mods");
const probe = join(mods,"Phase3Probe/observations.jsonl");
const root = join(repo,"evidence/mcp3/WP6",basename(user));
if (id === "prepare") await mkdir(root);
const dir = join(root,id);
await mkdir(dir); // one attempt per case/profile, including incomplete attempts
const base = join(root,"profile.json");
const stamp = () => new Date().toISOString();
const record = row => appendFile(join(dir,"receipts.jsonl"),JSON.stringify({utc:stamp(),...row})+"\n");
const client = new Client({name:"wp6-capture",version:"1"});
const run = new Run(dir);
run.record = record;
run.game = {user,client,window:windowAction};
const scriptHashes = {};
async function hashTree(p, prefix) {
  for (const ent of await readdir(p,{withFileTypes:true})) {
    const name = prefix+"/"+ent.name;
    if (ent.isDirectory()) await hashTree(join(p,ent.name),name);
    else if (/\.(lua|js|dll|json)$/i.test(ent.name)) scriptHashes[name] = await digest(join(p,ent.name));
  }
}
async function snapshot() {
  const roads = {};
  for (const key of await run.list())
    roads[key] = {road:await run.detail(key), section:await run.call("cross_section_get",{road_id:key})};
  return {utc:stamp(), roads, archives:await archives(user)};
}
async function probeSlice(start, end) {
  const handle = await open(probe,"r");
  try {
    assert(end >= start,"Probe log rotated during session");
    const chunks = [];
    for (let pos=start; pos<end;) {
      const buf = Buffer.alloc(Math.min(65536,end-pos));
      const {bytesRead} = await handle.read(buf,0,buf.length,pos);
      assert(bytesRead > 0,"Probe truncated during read");
      chunks.push(buf.subarray(0,bytesRead));
      pos += bytesRead;
    }
    return Buffer.concat(chunks);
  } finally { await handle.close(); }
}
function nativeRows(bytes) {
  return bytes.toString("utf8").split("\n").filter(Boolean).map(line=>JSON.parse(line));
}
async function latestSurvey(offset) {
  const data = nativeRows(await probeSlice(offset,(await stat(probe)).size));
  const last = data.filter(r=>r.event==="wp6_survey" || r.event==="wp6_survey_error").at(-1);
  assert(last?.event === "wp6_survey" && last.data.map === basename(map),
    "Missing current map survey; inspect WP6_SURVEY_MAP and probe read errors");
  return last;
}
async function startBurst() {
  const label = "tip-"+randomUUID();
  const folder = join(user,label);
  const proc = spawn("pwsh",cli("capture-tip","-BurstName",label,"-UntilReceipt"),{stdio:["ignore","pipe","inherit"],windowsHide:true});
  const lines = createInterface({input:proc.stdout});
  const done = new Promise((res,rej) => {
    proc.once("error",rej);
    proc.once("close",code=>code===0 ? res() : rej(Error("Frame capture exit "+code)));
  });
  done.catch(()=>{});
  const timer = setTimeout(()=>proc.kill(),100000);
  try {
    const line = await Promise.race([lines[Symbol.asyncIterator]().next(),done.then(()=>({done:true}))]);
    assert.equal(line.value,"READY "+pid);
  } catch (e) {proc.kill(); clearTimeout(timer); throw e;}
  return async () => {
    try {
      await writeFile(join(folder,"capture.done"),"");
      await done;
      const frames = [];
      for (const name of (await readdir(folder)).filter(n=>/^frame-\d+\.jpg$/.test(n)).sort()) {
        const ms = Number((BigInt(name.slice(6,-4))-621355968000000000n)/10000n);
        frames.push({name,utc:new Date(ms).toISOString(),sha256:await digest(join(folder,name))});
      }
      await save(join(dir,"frames.json"),{folder,frames});
      assert(frames.length >= 2,"Missing operation frame burst");
    } finally {clearTimeout(timer); lines.close();}
  };
}

try {
  await windowAction("capture"); // helper checks actual EXE, foreground window owner and isolated -UserDir
  await client.connect(new StdioClientTransport({command:process.execPath,args:[join(repo,"src/mcp-server/dist/index.js")],
    env:{ALIGNMENT_PIPE:"\\\\.\\pipe\\"+relay}}));
  run.declared = new Set((await client.listTools()).tools.map(t=>t.name));
  const initial = await run.call("game_status");
  assert.equal(initial.executable_sha256?.toUpperCase(),expectedHash);
  if (id === "prepare") {
    assert.equal(initial.mode,"menu");
    assert.deepEqual(await archives(user),[]);
    await hashTree(join(mods,"AlignmentBridge"),"mod");
    await hashTree(join(mods,"Phase3Probe/scripts"),"probe");
    await hashTree(join(repo,"src/mcp-server/dist"),"mcp/dist");
    const session = {pid,user,relay,map,exe_sha256:expectedHash,utc:stamp(),offset:(await stat(probe)).size,
      revision:(await promisify(execFile)("git",["rev-parse","HEAD"],{cwd:repo})).stdout.trim(),scriptHashes};
    await save(base,session);
    await windowAction("new-map");
    await run.status("level");
    await run.terrainReady();
    await run.roadEditor();
    await save(join(dir,"baseline.json"),await snapshot());
    await wait(1200);
    const survey = await latestSurvey(session.offset);
    await save(join(dir,"survey.json"),survey);
  } else {
    const session = await json(base);
    assert(session.pid===pid && session.user===user && session.relay===relay && session.map===map);
    assert(initial.mode==="level" && initial.level===map && initial.executable_verified && initial.allow_write);
    const {tool,rejection} = cases[id];
    assert(initial.capabilities.includes(tool) && run.declared.has(tool),tool+" unavailable");
    assert(initial.capabilities.includes("design_review") && run.declared.has("design_review"),"WP3 feedback contract unavailable");
    let parent, target;
    if (rejection) {
      assert(targetFile,"Requires measured survey target");
      target = await json(targetFile);
      assert(target.user === basename(user) && target.map===map && target.pid === pid,"Target belongs to another session");
      assert(typeof target.frame==="string" && /^game-\d+\.jpg$/.test(target.frame),"Provide the survey capture filename");
      await copyFile(join(user,target.frame),join(dir,"target.jpg"));
      await save(join(dir,"target.json"),target);
      parent = target.parent_road_id;
    } else {
      assert.deepEqual(await run.list(),[],"Use a fresh profile for each feedback candidate");
      parent = (await run.commit("road_create",mainArgs())).road_id;
      assert.equal(typeof parent,"string");
      if (id==="short-entry" || id==="closed-intersection")
        await run.commit("road_diverge",request("short-exit",parent));
      if (id==="closed-intersection") {
        await run.commit("road_create",{...mainArgs([{x:30,y:-120,z:14},{x:30,y:120,z:48}]),elevation_mode:"LinearProfile"});
        await run.commit("road_create",mainArgs([{x:-90,y:-110,z:14},{x:-90,y:-20,z:14},{x:-150,y:10,z:14}]));
      }
    }
    const survey = await latestSurvey(session.offset);
    await save(join(dir,"survey.json"),survey);
    const args = request(id,parent,survey.data,target,alternate);
    const pre = await run.editorPreflight(tool,args);
    assert(!pre.isError && pre.structuredContent?.ready,"Preflight failed, see receipt");
    const before = await snapshot();
    if (id==="protected-endpoint") assert(before.roads[parent],"Parent absent in MCP readback");
    await save(join(dir,"before.json"),before);
    const finish = await startBurst();
    const start = (await stat(probe)).size;
    let result, recheck, after;
    try {
      await record({dispatch:tool,args,probe_offset:start});
      result = await run.raw(tool,args); // exactly once, including on timeout
      await save(join(dir,"response.json"),result);
      after = await snapshot();
      await save(join(dir,"after.json"),after);
      const b = result.structuredContent, op = b?.operation_id ?? b?.data?.operation_id;
      if (op) {
        recheck = await run.raw("operation_get",{operation_id:op});
        await save(join(dir,"operation.json"),recheck);
      }
      if (b?.affected_road_ids?.length) await run.raw("design_review",{road_ids:b.affected_road_ids});
    } finally {
      await wait(2600); // WP1 display lifetime 2.5 s
      try {
        const end = (await stat(probe)).size, raw = await probeSlice(start,end);
        await writeFile(join(dir,"native.jsonl.gz"),gzipSync(raw),{flag:"wx"});
        await record({probe_start:start,probe_end:end,sha256:createHash("sha256").update(raw).digest("hex")});
      } finally {await finish();}
    }
    const delayed = await snapshot();
    await save(join(dir,"delayed.json"),delayed);
    const finalSurvey = await latestSurvey(session.offset);
    await save(join(dir,"survey-after.json"),finalSurvey);
    const message = checkCase(id,result,before,after,recheck);
    if (rejection) {
      assert.deepEqual(delayed.roads,before.roads,"Delayed readback differs after refusal");
      for (const key of ["world","editor","roads","covering","passing"])
        assert.deepEqual(finalSurvey.data[key],survey.data[key],"Native state differs after refusal: "+key);
    }
    await save(join(dir,"candidate.json"),{id,message,status:"receipt_and_immediate_readback_checked; visual_and_native_review_pending"});
  }
} catch(e) {
  await record({incomplete:String(e)});
  throw e;
} finally {
  try {await save(join(dir,"archive-manifest.json"),await archives(user));}
  finally {await client.close();}
}
