// Archived phase acceptance script.
// Run inside this checkout's dev-env profile after tools/wp2-session.ps1 -Action start.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { createRequire } from "node:module";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { copyFile, mkdir, readFile, writeFile } from "node:fs/promises";
import { basename, dirname, join, resolve } from "node:path";
import { Run, checkRoad, rejection } from "../src/mcp-server/dist/write-scenario.js";
import { GameSession, archives, expectedHash, manualSlot, waitFor, repo } from "../src/mcp-server/dist/wp7-session.js";

const require = createRequire(new URL("../src/mcp-server/package.json", import.meta.url));
const {Client} = require("@modelcontextprotocol/sdk/client/index.js");
const {StdioClientTransport} = require("@modelcontextprotocol/sdk/client/stdio.js");
const {userDir:user,pid,relay} = JSON.parse(await readFile(join(repo,"build/wp2-session.json"),"utf8"));
assert.equal(dirname(user),resolve(repo,"build"));
assert.match(basename(user),/^test-user-[a-f0-9-]{36}$/);
assert.match(relay,/^alignment-wp7-[a-f0-9-]{36}$/);
const dir=join(repo,"evidence/mcp3/WP3",basename(user));
await mkdir(dir,{recursive:true});
const client=new Client({name:"wp3-acceptance",version:"1"});
const run=new Run(dir), exec=promisify(execFile);
const args=action=>["-NoProfile","-File",join(repo,"tools/wp7-session.ps1"),"-Action",action,"-GamePid",String(pid),"-UserDir",user];
const window=action=>exec("pwsh",args(action),{windowsHide:true,timeout:45000});
run.game={client,user,window};
const six="EXPWY_6L_34.5m", warning="匝道长度不足", refusal="匝道不能单向切换双向";
const stateFile=join(user,"wp3-state.json");
const state=async()=>JSON.parse(await readFile(stateFile,"utf8"));
const store=s=>writeFile(stateFile,JSON.stringify(s));
async function capture(text, submit) {
    const burst="tip-"+randomUUID();
    const result=await GameSession.prototype.captureTip.call({args,game:{pid}},burst,submit);
    const folder=join(user,burst);
    const frames=await exec("powershell",["-NoProfile","-File",join(repo,"tools/wp7-tip-frames.ps1"),
        "-Folder",folder,"-ExpectedText",text],{timeout:90000,windowsHide:true});
    const names=frames.stdout.trim().split(/\r?\n/).filter(Boolean);
    for(const name of names){
        assert(/^frame-\d+\.jpg$/.test(name));
        await copyFile(join(folder,name),join(dir,burst+"-"+name));
    }
    await run.record({capture:burst,expectedText:text,matches:names});
    return result;
}
async function initialise() {
    assert.deepEqual(await archives(user),[]);
    await run.status("menu");
    await run.record({user,pid,relay,sha256:expectedHash});
    await window("new-map");await run.status("level");await run.terrainReady();await run.roadEditor();
}
async function short() {
    await initialise();
    const road=await run.commit("road_create",{road_class:"Expressway",design_speed_kmh:120,cross_section:six,
        control_points:[{x:140,y:-160,z:15},{x:140,y:160,z:15}]});
    const main=road.road_id;
    const prior=await run.detail(main),section=await run.call("cross_section_get",{road_id:main});
    const checkpoint=await run.save();
    await store({main,prior,section,checkpoint});
    const branch={road_id:main,s_nose_m:160,n_before:3,n_main_after:3,n_ramp:1,side:"Right",exit_form:"Direct",
        ramp_design_speed_kmh:70,ramp_control_points:[{x:140,y:0,z:14},{x:113,y:15,z:14}]};
    assert(!(await run.editorPreflight("road_diverge",branch)).isError);
    const response=await capture(warning,()=>run.raw("road_diverge",branch));
    assert(!response.isError,JSON.stringify(response.structuredContent));
    const out=response.structuredContent;
    await store({...await state(),ramp:out.ramp_road_id,operation:out.operation_id});
    assert.equal(out.effect,"applied");assert.equal(out.review_state,"pending");
    assert.deepEqual(out.affected_road_ids,[main,out.ramp_road_id]);
    const issue=out.feedback.find(f=>f.source==="show_tip" && f.message===warning);
    assert(issue && issue.actionable && issue.native_severity===null);
    assert(response.content[0].text.startsWith("游戏反馈（已生效，待处理）：\n"));
    assert.deepEqual(await run.list(),[main,out.ramp_road_id].sort());
    assert((await run.detail(main)).ramp_connections.some(c=>c.ramp_road_id===out.ramp_road_id));
    await store({...await state(),feedback:issue.feedback_id});
}
async function review() {
    const s=await state();
    const r=await run.raw("design_review",{road_ids:[s.main,s.ramp]});
    assert(r.isError && r.structuredContent.code==="E_DESIGN_REVIEW_PENDING");
    const report=r.structuredContent.data;
    assert.equal(report.verdict,"issues");
    assert(report.issues.some(i=>i.feedback_id===s.feedback && i.message===warning));
    assert.equal(report.coverage.native_reads.length,2);
    assert(report.coverage.native_reads.every(row=>row.status==="read"));
    const q=await run.call("operation_get",{operation_id:s.operation});
    assert.equal(q.receipt.result.feedback.find(f=>f.message===warning).feedback_id,s.feedback);
}
async function repaired() {
    const s=await state();
    assert.deepEqual(await run.list(),[s.main]);
    checkRoad(await run.detail(s.main),s.prior);
    assert.deepEqual(await run.call("cross_section_get",{road_id:s.main}),s.section);
    const r=await run.call("design_review",{road_ids:[s.main]});
    assert.equal(r.verdict,"not_evaluated");assert.deepEqual(r.issues,[]);
    assert.deepEqual(r.accepted_by_caller,[]);
    await run.record({verifiedRemoval:s.ramp,retiredFeedback:s.feedback,remaining:[s.main],verdict:r.verdict});
}
async function restore() {
    const s=await state();
    const saved=(await archives(user)).find(f=>f.path===s.checkpoint.path);
    assert.equal(saved?.sha256,s.checkpoint.sha256);
    const before=await run.raw("design_review",{road_ids:[s.main]});
    const old=(before.structuredContent.data??before.structuredContent).coverage.context;
    await exec("pwsh",[...args("load-slot"),"-Slot",String(manualSlot(saved))],{windowsHide:true,timeout:45000});
    await run.status("level");
    await run.terrainReady();
    await waitFor("different active editor and readable restored main",async()=>{
        const r=await run.raw("design_review",{road_ids:[s.main]});
        const c=(r.structuredContent.data??r.structuredContent).coverage;
        if(!c || c.context===old || c.native_reads[0]?.status!=="read")return;
        const d=await run.raw("road_get",{road_id:s.main});
        return d.isError?undefined:true;
    });
    await verifyRestored();
    await run.record({restoredCheckpoint:saved,priorContext:old});
}
async function verifyRestored() {
    const s=await state();
    await waitFor("checkpoint road geometry, lanes and links",async()=>{
        const d=await run.raw("road_get",{road_id:s.main});
        if(d.isError)return;
        try {checkRoad(d.structuredContent,s.prior);}
        catch(error) {await run.record({waitingForCheckpoint:String(error)});return;}
        return true;
    },90000);
    await repaired();
}
async function undoOrRestore(removeResidual = false) {
    const s=await state();
    assert(!(await run.editorPreflight("edit_undo",{})).isError);
    const response=await run.raw("edit_undo");
    if(!response.isError) {await repaired();return;}
    const error=response.structuredContent;
    assert.equal(error.code,"E_GAME_STATE");
    assert.equal(error.data.effect,"partial");
    assert.equal(error.data.ramp_present,false);
    assert.deepEqual(await run.list(),[s.main]);
    const query=await run.call("operation_get",{operation_id:error.data.operation_id});
    assert.deepEqual(query.receipt.error,error);
    const review=await run.raw("design_review",{road_ids:[s.main]});
    await run.record({partialUndo:error.data.operation_id,actualMain:await run.detail(s.main),
        currentReview:review.structuredContent});
    if(removeResidual){
        // Only the generated parent remains on this isolated map. Exercise an
        // explicit correction of both affected versions, under the native scope guard.
        assert.deepEqual(await run.list(),[s.main]);
        const params={road_id:s.main};
        const dry=await run.editorPreflight("road_delete",params);
        if(!dry.isError){
            const deletion=await run.raw("road_delete",params);
            if(!deletion.isError){
                assert.deepEqual(await run.list(),[]);
                const clean=await run.call("design_review",{road_ids:[s.main,s.ramp]});
                assert.equal(clean.verdict,"not_evaluated");
                assert.deepEqual(clean.issues,[]);
                await run.record({sameEditor:clean.coverage.context,priorEditor:review.structuredContent.data?.coverage.context,
                    retiredAfterRemoval:s.feedback,removedIds:[s.main,s.ramp],verdict:clean.verdict});
                assert.equal(clean.coverage.context,review.structuredContent.data.coverage.context);
            }else{
                await run.call("operation_get",{operation_id:deletion.structuredContent.data.operation_id});
            }
        }
    }
    await restore();
}
async function acknowledgement() {
    const s=await state();
    await repaired();
    await run.roadEditor();
    const result=await run.commit("road_diverge",{road_id:s.main,s_nose_m:160,n_before:3,n_main_after:3,n_ramp:1,
        side:"Right",exit_form:"Direct",ramp_design_speed_kmh:70,ramp_control_points:[{x:140,y:0,z:14},{x:113,y:15,z:14}]});
    const issue=result.feedback.find(f=>f.message===warning && f.actionable);
    assert(issue);
    const before=await run.raw("design_review");
    assert.equal(before.structuredContent.data.verdict,"issues");
    const args={feedback_id:issue.feedback_id,reason:"WP3 隔离档验证调用方接受记录"};
    const accepted=await run.call("feedback_ack",args);
    assert.deepEqual(await run.call("feedback_ack",args),accepted);
    const report=await run.call("design_review",{road_ids:[s.main,result.ramp_road_id]});
    assert.equal(report.verdict,"not_evaluated");
    assert.deepEqual(report.issues,[]);
    assert(report.accepted_by_caller.some(f=>f.feedback_id===issue.feedback_id && f.reason===args.reason && f.message===warning));
    await run.record({confirmedAcknowledgement:accepted,verdict:report.verdict});
}
async function reject() {
    await initialise();
    const main=await run.create(0), ramp=await run.diverge(main);
    const before=await run.detail(main), section=await run.call("cross_section_get",{road_id:ramp});
    const params=await run.selectApplyTarget(ramp,six,true);
    const result=await capture(refusal,()=>run.raw("cross_section_apply",params));
    rejection(result);
    assert.equal(result.structuredContent.message,refusal);
    checkRoad(await run.detail(main),before);
    assert.deepEqual(await run.call("cross_section_get",{road_id:ramp}),section);
    assert.deepEqual(await run.list(),[main,ramp].sort());
    await run.record({singleVerbatimRefusal:refusal,main,ramp});
}
try {
    await client.connect(new StdioClientTransport({command:process.execPath,args:[join(repo,"src/mcp-server/dist/index.js")],
        env:{ALIGNMENT_PIPE:"\\\\.\\pipe\\"+relay}}));
    run.declared=new Set((await client.listTools()).tools.map(t=>t.name));
    assert.equal((await run.call("game_status")).executable_sha256.toUpperCase(),expectedHash);
    for(const cmd of process.argv.slice(2)){
        if(cmd==="short")await short();
        else if(cmd==="review")await review();
        else if(cmd==="undo"){await run.commit("edit_undo");await repaired();}
        else if(cmd==="verify-restored")await verifyRestored();
        else if(cmd==="remove-and-restore")await undoOrRestore(true);
        else if(cmd==="undo-or-restore")await undoOrRestore();
        else if(cmd==="restore")await restore();
        else if(cmd==="inspect")await run.raw("design_review");
        else if(cmd==="acknowledge")await acknowledgement();
        else if(cmd==="refusal")await reject();
        else throw Error("Unknown scenario "+cmd);
    }
} catch(e) {
    await run.record({stopped:String(e),archives:await archives(user)});
    throw e;
} finally {await client.close();}
