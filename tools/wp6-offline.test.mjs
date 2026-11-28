import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { request, cases, checkCase } from "./wp6-cases.mjs";

test("WP1 raw inputs survive the exit-to-entry API change", () => {
  const url = new URL("../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/receipts.jsonl",import.meta.url);
  const rows = readFileSync(url,"utf8").trim().split("\n").map(s=>JSON.parse(s));
  const runs = rows.filter(r=>r.name==="road_diverge" && !r.args.dry_run);
  assert.equal(runs.length,2);
  for (const [i,id] of ["short-exit","short-entry"].entries()) {
    const expected = {...runs[i].args,backup:"none"};
    if (i===1) delete expected.exit_form;
    assert.deepEqual(request(id,"0"),expected);
  }
});

test("unconfirmed area, permissive road, same road and other map cannot bind the refusal requests", () => {
  const survey = {map:"MapLevel05",bEnforceForbidArea:false,actors:{},roads:[{id:9,bAllowModify:true,bAllowCreateRamp:true}]};
  const points = [{x:1,y:2,z:3},{x:4,y:5,z:6}];
  const target = {area_guid:"x",protected_road_id:"9",s_nose_m:160,control_points:points,ramp_control_points:points};
  assert.throws(()=>request("forbidden-crossing",null,survey,target));
  survey.bEnforceForbidArea=true;
  assert.throws(()=>request("forbidden-crossing",null,survey,target));
  survey.actors.x={name:"test"};
  assert.deepEqual(request("forbidden-crossing",null,survey,target).control_points,points);
  const alternate = {...survey,map:"MapLevel04"};
  assert.throws(()=>request("forbidden-crossing",null,alternate,target));
  assert.deepEqual(request("forbidden-crossing",null,alternate,target,true).control_points,points);
  assert.throws(()=>request("protected-endpoint","0",alternate,target,true));
  assert.throws(()=>request("protected-endpoint","0",survey,target));
  survey.roads[0].bAllowCreateRamp=false;
  assert.throws(()=>request("protected-endpoint","9",survey,target));
  assert.deepEqual(request("protected-endpoint","0",survey,target).ramp_control_points,points);
  survey.map="MapLevel01";
  assert.throws(()=>request("protected-endpoint","0",survey,target));
});

const scene = {archives:[],roads:{}};
function replay(id, body, isError, after=scene) {
  const result = {isError,structuredContent:body,content:[{type:"text",text:body.message || body.feedback?.[0].message}]};
  const original = isError ? {error:body} : {result:body};
  return checkCase(id,result,scene,after,{isError:false,structuredContent:{operation_id:"op-x",receipt:original,current_readback:{result:{}}}});
}
test("commit branch, exact text and unchanged roads are all required for a refusal", () => {
  for (const id of ["forbidden-crossing","protected-endpoint"]) {
    const c=cases[id], message=c.historical.replace("{0}","测试区");
    const data = {operation_id:"op-x",source:"show_tip",submitted:c.submitted,messages:[{source:"show_tip",message}]};
    const body = {code:"E_GAME_REJECTED",message,data};
    assert.equal(replay(id,body,true),message);
    for (const code of ["E_NOT_APPLIED","E_GAME_STATE","E_TIMEOUT"])
      assert.throws(()=>replay(id,{...body,code},true));
    assert.throws(()=>replay(id,{...body,data:{...data,submitted:!c.submitted}},true));
    assert.throws(()=>replay(id,body,true,{archives:[],roads:{"1":{}}}));
    assert.throws(()=>replay(id,{...body,message:message+" "},true));
  }
});
test("applied intersection candidate requires a new road and attributed feedback with a reported phase and severity field", () => {
  const id="closed-intersection",message=cases[id].historical;
  const row={source:"show_tip",message,feedback_id:"f",attribution:"operation",phase:"submit",native_severity:null};
  const body={effect:"applied",road_id:"1",review_state:"pending",operation_id:"op-x",affected_road_ids:["1"],feedback:[row]};
  const after={archives:[],roads:{"1":{road:{length_m:313}}}};
  assert.equal(replay(id,body,false,after),message);
  assert.throws(()=>replay(id,body,false));
  assert.throws(()=>replay(id,{...body,effect:"partial"},false,after));
  assert.throws(()=>replay(id,{...body,feedback:[{...row,attribution:"unattributed"}]},false,after));
  assert.throws(()=>replay(id,{...body,feedback:[{message}]},false,after));
});
