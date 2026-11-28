import assert from "node:assert/strict";

export const map = "/Game/Maps/Levels/MapLevel05";
export const cases = {
  "forbidden-crossing": { tool: "road_create", rejection: true, submitted: true, historical: "道路穿过禁区{0}" },
  "protected-endpoint": { tool: "road_diverge", rejection: true, submitted: false, historical: "该道路不允许创建匝道" },
  "short-exit": { tool: "road_diverge", historical: "匝道长度不足" },
  "closed-intersection": { tool: "road_create", historical: "封闭式道路禁止设置平面交叉路口" },
  "short-entry": { tool: "road_merge", historical: "前方长度不足：110.083 - 98.589" },
};
const pt = (x,y,z) => ({x,y,z});
export const mainArgs = (control_points = [pt(140,-160,15), pt(140,160,15)]) => ({
  road_class: "Expressway", design_speed_kmh: 120, cross_section: "EXPWY_6L_34.5m", backup: "none", control_points
});
const ramp = (road_id, s_nose_m, ramp_control_points) => ({
  road_id, s_nose_m, n_before: 3, n_main_after: 3, n_ramp: 1, side: "Right",
  ramp_design_speed_kmh: 70, backup: "none", ramp_control_points
});
function points(value) {
  assert(Array.isArray(value) && value.length === 2);
  for (const p of value) for (const axis of ["x", "y", "z"]) assert(Number.isFinite(p[axis]));
  return value;
}

// Only materialize the two rejection requests after a survey of this session.
// Actor origins describe placement, not polygon boundaries or pointer hits.
export function request(id, parent, survey, target, allowMap04 = false) {
  switch (id) {
    case "forbidden-crossing":
      assert((survey?.map === "MapLevel05" || (allowMap04 && survey?.map === "MapLevel04")) &&
        survey.bEnforceForbidArea === true);
      assert(typeof target?.area_guid === "string" && Object.hasOwn(survey.actors, target.area_guid),
        "Expected a forbidden-area actor in the active world");
      return mainArgs(points(target.control_points));
    case "protected-endpoint": {
      assert(survey?.map === "MapLevel05" && typeof parent === "string");
      assert(typeof target?.protected_road_id === "string" && parent !== target.protected_road_id);
      const hit = survey.roads.find(r => String(r.id) === target.protected_road_id);
      assert(hit && (hit.bAllowModify === false || hit.bAllowCreateRamp === false), "No protected second road");
      assert(Number.isFinite(target.s_nose_m));
      return {...ramp(parent, target.s_nose_m, points(target.ramp_control_points)), exit_form: "Direct"};
    }
    case "short-exit":
      return {...ramp(parent, 160, [pt(140,0,14), pt(113,15,14)]), exit_form: "Direct"};
    case "short-entry":
      return ramp(parent, 110, [pt(140,-50,14), pt(103,-196,14)]);
    case "closed-intersection":
      // Candidate fitted to WP1 A6 world-space readback. A6 was drawn in the UI.
      return {road_class:"Ramp", design_speed_kmh:70, cross_section:"RAMP_1L_9.25m", backup:"none",
        control_points:[pt(72.318,-212.906,12.814), pt(133.405,94.919,14.277)]};
    default: throw Error("Unknown WP6 case " + id);
  }
}

export function checkCase(id, result, before, after, recheck) {
  const spec = cases[id], b = result.structuredContent;
  assert.deepEqual(after.archives.filter(s => s.path.includes("/Manual_")), before.archives.filter(s => s.path.includes("/Manual_")));
  const op = b?.operation_id ?? b?.data?.operation_id;
  assert.equal(typeof op, "string");
  assert(recheck && !recheck.isError && recheck.structuredContent?.current_readback?.result, "Missing operation readback");
  assert.equal(recheck.structuredContent.operation_id,op);
  const receipt = recheck.structuredContent.receipt;
  assert.deepEqual(result.isError ? receipt.error : receipt.result, b, "operation_get receipt differs");
  if (spec.rejection) {
    assert(result.isError && b.code === "E_GAME_REJECTED");
    assert.equal(b.data.submitted, spec.submitted);
    assert.deepEqual(result.content, [{type:"text", text:b.message}]);
    assert(b.data.messages.some(row => row.message === b.message && row.source === b.data.source));
    assert(!b.data.truncated && !b.data.rolled_back, "Incomplete capture or reverted apply");
    if (id === "forbidden-crossing") assert(/^道路穿过禁区.+$/u.test(b.message) && !b.message.includes("{0}"));
    else assert.equal(b.message, spec.historical);
    assert.deepEqual(before.roads, after.roads, "World changed on refusal");
    return b.message;
  }
  assert(!result.isError && b.effect === "applied" && b.review_state === "pending");
  assert(!b.data?.truncated);
  const rid = b.ramp_road_id ?? b.road_id;
  assert(typeof rid === "string" && !Object.hasOwn(before.roads,rid) && after.roads[rid]?.road.length_m > 0);
  assert.deepEqual(Object.keys(after.roads).sort(), [...Object.keys(before.roads),rid].sort());
  assert(b.affected_road_ids.includes(rid));
  for (const [key,old] of Object.entries(before.roads)) {
    if (!b.affected_road_ids.includes(key)) assert.deepEqual(after.roads[key],old,"Unreported road change: "+key);
  }
  const row = b.feedback.find(f => typeof f.message === "string" && (id === "short-entry" ?
    /^前方长度不足：.+ - .+$/u.test(f.message) : f.message === spec.historical) &&
    ["road","operation"].includes(f.attribution));
  assert(row && row.feedback_id && row.source && Object.hasOwn(row,"native_severity") &&
    Object.hasOwn(row,"phase"), "Missing attributed native feedback fields");
  assert([null,"preview","submit","post_apply","evaluation"].includes(row.phase));
  if (row.source === "show_tip") assert.equal(row.native_severity,null);
  assert(result.content.some(c => c.type === "text" && c.text.includes(row.message)));
  if (spec.tool !== "road_create") {
    assert(before.roads[b.main_road_id] && b.affected_road_ids.includes(b.main_road_id));
    assert(after.roads[b.main_road_id].road.ramp_connections.some(c => c.ramp_road_id === rid),
      "Immediate connection unavailable; retain partial evidence");
  }
  return row.message;
}
