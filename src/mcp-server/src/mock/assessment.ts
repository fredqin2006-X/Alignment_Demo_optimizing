import type { z } from "zod";
import type { roadEvaluation } from "../assessment.js";
import type { designReviewCoverage } from "../tools.js";

type ReviewCoverage = z.infer<typeof designReviewCoverage>;

export function mockReviewCoverage(
  requested: string[] | undefined, versions: Readonly<Record<string, string>>, roads: ReadonlyMap<string, unknown>,
): ReviewCoverage {
  const requested_road_ids = requested ?? Object.keys(versions);
  const native_reads: ReviewCoverage["native_reads"] = requested_road_ids.map(road_id => {
    const tracked_road_version = Object.hasOwn(versions, road_id) ? versions[road_id] : null;
    const read = roads.has(road_id);
    return {
      road_id, road_version: read ? tracked_road_version : null, tracked_road_version,
      status: read ? "read" : "unavailable", design_standard_logs: read ? [] : null,
    };
  });
  const observedRoads: ReviewCoverage["roads"] = [];
  const missing_evidence: ReviewCoverage["missing_evidence"] = [];
  if (!requested_road_ids.length) missing_evidence.push({road_id: null, kind: "no_target_roads"});
  const processed = new Set<string>();
  for (const {road_id, road_version, status} of native_reads) {
    if (processed.has(road_id)) continue;
    processed.add(road_id);
    missing_evidence.push({road_id, kind: "version_bound_native_pass"});
    if (status !== "read") missing_evidence.push({road_id, kind: "design_standard_log_read"});
    if (road_version !== null) observedRoads.push({road_id, road_version});
  }
  return {
    context: "mock", roads: observedRoads, requested_road_ids, phase: "evaluation",
    evaluator: "FCloRoad.Logs_DesignStandard", positive_evidence: false, native_reads, vehicle_passes: [],
    missing_evidence, truncated: false, unattributed: [],
  };
}

export function mockRoadEvaluation(
  road: {road_id: string; length_m: number}, road_version: string | null,
): z.infer<typeof roadEvaluation> {
  const dual = Number(road.road_id.replace("mock-", ""));
  return {
    road_id: road.road_id, road_version, dual_id: dual, observed_at_utc: new Date().toISOString(),
    design_standard_logs: {property: {ok: true, value: []}, getter: {ok: true, value: []}},
    quality_items: {ok: true, value: [{Name: "模拟长度", Description: "模拟道路长度", Unit: "m",
      Value: road.length_m, Score: -1, comparison_granularity: "native_read_only"}]},
    quantity_report: {ok: false, error: "模拟器无工程量报告"}, quantity_items: [],
    coverage: {world: "mock-world", actor: road.road_id, phase: "evaluation", dual_ids: [dual],
      quantity_source: "RoadQualityBPLib.CalcRoadQuantityReport", quantity_attribution: "unknown",
      road_version_known: road_version !== null, verdict: "not_evaluated"},
  };
}
