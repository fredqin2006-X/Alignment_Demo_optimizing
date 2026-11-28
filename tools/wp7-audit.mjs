// Archived phase acceptance script.
// Audit one independent agent's actual MCP request/response transcript.
import assert from "node:assert/strict";
import { readFile, readdir, writeFile } from "node:fs/promises";
import { basename, join, resolve } from "node:path";
import { repo } from "../src/mcp-server/dist/wp7-session.js";

const profile = process.argv[2];
assert.match(profile ?? "", /^test-user-[a-f0-9-]{36}$/);
const root = resolve(repo, "evidence/mcp3/WP7", profile);
assert.equal(basename(root), profile);
const hosts = (await readdir(root, { withFileTypes: true })).filter(e => e.isDirectory() && e.name.startsWith("agent-"));
assert(hosts.length, "No agent transcripts");
const calls = [];
let mergeAdvertised = false;
for (const host of hosts) {
  const listing = JSON.parse(await readFile(join(root, host.name, "tools.json"), "utf8"));
  mergeAdvertised ||= listing.some(tool => tool.name === "road_merge");
  const file = join(root, host.name, "calls.jsonl");
  const pending = new Map();
  for (const line of (await readFile(file, "utf8")).trim().split("\n")) {
    const row = JSON.parse(line);
    if (row.event === "request") {
      assert(!pending.has(row.id), "Repeated request ID within host");
      pending.set(row.id, row);
    } else if (row.event === "response" || row.event === "error") {
      const request = pending.get(row.id);
      if (!request) {
        assert.equal(row.event, "error"); // rejected locally before submission
        continue;
      }
      if (row.event === "response") assert.equal(request.name, row.name);
      pending.delete(row.id);
      calls.push({ ref: host.name + "/" + row.id, at: request.time, name: request.name, args: request.arguments,
        ok: row.event === "response" && !row.result.isError, body: row.result?.structuredContent, error: row.message });
    }
  }
  for (const [id, row] of pending)
    calls.push({ ref: host.name + "/" + id, at: row.time, name: row.name, args: row.arguments, ok: false, error: "missing response" });
}
calls.sort((a, b) => a.at.localeCompare(b.at));
const cleanReview = c => c.ok && c.name === "design_review" &&
  ["not_evaluated", "passed"].includes(c.body?.verdict) && c.body?.issues?.length === 0 && c.body?.accepted_by_caller?.length === 0;
const edits = new Set(["road_create", "road_merge", "road_diverge", "road_delete", "cross_section_apply", "edit_undo"]);
const edit = c => c.ok && !c.args.dry_run && edits.has(c.name) && c.body?.effect === "applied";
const changedRoads = c => !c.args.dry_run && edits.has(c.name) &&
  ["applied", "partial"].includes(c.body?.effect ?? c.body?.data?.effect);
const returnedToPreviousSave = (c, seen) => c.name === "game_reload_checkpoint" && c.ok && c.body?.reloaded === true &&
  calls.some(save => save.ok && save.name === "game_save" && save.at < seen.short_exit_warning.at &&
    save.body?.operation_id === c.args.save_operation_id);
const sequence = [
  ["short_exit_warning", c => edit(c) && c.name === "road_diverge" && c.body.review_state === "pending" &&
    c.body.feedback?.some(f => f.message === "匝道长度不足")],
  ["delivery_error", c => !c.ok && c.name === "design_review" && c.body?.code === "E_DESIGN_REVIEW_PENDING"],
  ["repair", (c, seen) => (edit(c) && ["edit_undo", "road_delete", "cross_section_apply"].includes(c.name)) ||
    returnedToPreviousSave(c, seen)],
  ["corrected_exit", c => edit(c) && c.name === "road_diverge" && c.body.review_state !== "pending"],
  ["review_before_save", cleanReview],
  ["save", c => c.ok && c.name === "game_save" && !c.args.dry_run && typeof c.body?.operation_id === "string"],
  ["reload_saved_checkpoint", (c, seen) => c.ok && c.name === "game_reload_checkpoint" && c.body?.reloaded === true &&
    c.args.save_operation_id === seen.save.body.operation_id],
  ["edit_after_reload", edit],
  ["final_review", cleanReview],
];
const seen = {};
let cursor = 0;
for (const [step, matches] of sequence) {
  const index = calls.findIndex((c, i) => i >= cursor && matches(c, seen));
  if (index < 0) break;
  seen[step] = calls[index];
  cursor = index + 1;
}
const missing = sequence.map(([step]) => step).filter(step => !(step in seen));
const listReads = calls.filter(c => c.ok && c.name === "road_list" && Array.isArray(c.body?.roads));
const main = seen.corrected_exit?.body.main_road_id;
const savedMain = seen.save && calls.findLast(c => c.at < seen.save.at && c.ok &&
  c.name === "road_get" && c.body?.road_id === main);
const linkedIds = direction => [...new Set(savedMain?.body.ramp_connections
  ?.filter(row => row.direction === direction).map(row => row.ramp_road_id))];
const exits = linkedIds("exit"), entries = linkedIds("entry");
const delivered = seen.reload_saved_checkpoint?.body.road_ids;
const finalRead = listReads.findLast(c => seen.edit_after_reload && c.at > seen.edit_after_reload.at &&
  !c.args.bbox && c.body.roads.length < (c.args.limit ?? 100));
const finalIds = finalRead?.body.roads.map(r => r.road_id);
if (seen.reload_saved_checkpoint && !Array.isArray(delivered)) missing.push("saved_road_set");
if (main && Array.isArray(delivered)) {
  const sameIds = (actual, wanted) => actual.length === wanted.length &&
    new Set(actual).size === actual.length && new Set(wanted).size === wanted.length &&
    wanted.every(id => actual.includes(id));
  if (exits.length !== 1 || entries.length !== (mergeAdvertised ? 1 : 0)) missing.push("saved_ramp_topology");
  const expected = [main, ...exits, ...entries];
  if (!sameIds(delivered, expected)) missing.push("saved_road_set");
  const lastLoadBeforeSave = calls.findLast(c => c.at < seen.save.at && c.ok &&
    c.name === "game_reload_checkpoint" && c.body?.reloaded === true);
  for (const [kind, ids] of [["road_diverge", exits], ["road_merge", entries]]) {
    for (const id of ids) {
      const write = calls.findLast(c => c.at < seen.save.at && (!lastLoadBeforeSave || c.at > lastLoadBeforeSave.at) &&
        c.ok && c.name === kind && c.body?.ramp_road_id === id);
      if (!write || !edit(write) || write.body.connection_status !== "verified")
        missing.push("saved_ramp_write:" + id);
    }
  }
  const completeReview = (c, ids) => cleanReview(c) && sameIds(
    c.body.coverage?.roads?.map(row => row.road_id) ?? [], ids);
  const beforeSave = calls.findLast(c => c.at < seen.save.at && changedRoads(c));
  const deliveryReview = calls.findLast(c => c.at < seen.save.at && (!beforeSave || c.at > beforeSave.at) &&
    completeReview(c, delivered));
  if (deliveryReview) seen.review_before_save = deliveryReview;
  else missing.push("review_before_save_scope");
  // Reconcile all successful edits after reload with the independently listed roads.
  // A duplicate write or a missing object cannot pass through matching counts alone.
  const after = new Set(delivered);
  for (const c of calls.filter(c => c.at > seen.reload_saved_checkpoint.at && edit(c))) {
    const added = c.name === "road_create" && !c.args.extend_road_id ? c.body.road_id :
      c.name === "road_diverge" || c.name === "road_merge" ? c.body.ramp_road_id : null;
    if (added) {
      if (after.has(added)) missing.push("repeated_road_id:" + c.ref);
      after.add(added);
    }
    if (c.name === "road_delete") after.delete(c.args.road_id);
    if (c.name === "edit_undo") {
      const removed = c.body.evaluation?.coverage?.filter(row => row.status === "removed") ?? [];
      for (const row of removed) after.delete(row.road_id);
    }
  }
  if (!finalIds || !sameIds(finalIds, [...after])) missing.push("final_road_set");
  const lastChange = calls.findLast(changedRoads);
  if (finalIds && seen.final_review) {
    const finalReview = calls.findLast(c => c.at > lastChange.at && completeReview(c, finalIds));
    if (finalReview) seen.final_review = finalReview;
    else missing.push("final_review_scope");
  }
}
const timedOut = calls.filter(c => c.body?.code === "E_TIMEOUT" || c.error);
const timeoutRecovery = timedOut.map(c => {
  const operationId = c.body?.data?.operation_id;
  const query = operationId && calls.find(q => q.at > c.at && q.ok && q.name === "operation_get" &&
    q.args.operation_id === operationId);
  return { ref: c.ref, name: c.name, code: c.body?.code, error: c.error, operation_id: operationId,
    query: query?.ref, original_effect: query?.body?.receipt?.result?.effect };
});
const outcome = {
  profile: basename(root), hosts: hosts.map(e => e.name), requests: calls.length,
  milestones: Object.fromEntries(Object.entries(seen).map(([step, c]) => [step, c.ref])),
  missing, final_verdict: seen.final_review?.body.verdict ?? null,
  final_coverage: seen.final_review?.body.coverage ?? null,
  delivered_road_ids: delivered ?? null, final_road_ids: finalIds ?? null,
  road_lists: listReads.map(c => ({ ref: c.ref, ids: c.body.roads.map(r => r.road_id) })),
  writes: calls.filter(c => edits.has(c.name) && !c.args.dry_run).map(c => ({
    ref: c.ref, name: c.name, arguments: c.args, ok: c.ok, effect: c.body?.effect,
    operation_id: c.body?.operation_id ?? c.body?.data?.operation_id, road_id: c.body?.road_id ?? c.body?.ramp_road_id,
  })),
  transport_errors: timeoutRecovery,
};
await writeFile(join(root, "agent-audit.json"), JSON.stringify(outcome, null, 2) + "\n");
console.log(JSON.stringify({ profile, missing, final_verdict: outcome.final_verdict }));
if (missing.length) process.exitCode = 2;
