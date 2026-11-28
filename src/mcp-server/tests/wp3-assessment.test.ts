import { expect, test } from "vitest";
import { roadEvaluation } from "../src/assessment.js";
import { mockReviewCoverage, mockRoadEvaluation } from "../src/mock/assessment.js";
import { tools } from "../src/tools.js";

test("road evaluation declares time, bridge revision and native units", () => {
  const road = { road_id: "mock-8", length_m: 32 };
  const result = roadEvaluation.parse(mockRoadEvaluation(road, "op-10"));
  expect(result).toMatchObject({
    road_id: road.road_id, road_version: "op-10", observed_at_utc: expect.stringMatching(/Z$/),
    quality_items: { ok: true, value: [{ Unit: "m", Value: 32, comparison_granularity: "native_read_only" }] },
    coverage: { road_version_known: true, quantity_attribution: "unknown",
      quantity_source: "RoadQualityBPLib.CalcRoadQuantityReport", verdict: "not_evaluated" },
    quantity_items: [],
  });
  expect(roadEvaluation.parse(mockRoadEvaluation(road, null))).toMatchObject({
    road_version: null, coverage: { road_version_known: false },
  });

  const quantityItems = roadEvaluation.shape.quantity_items;
  const quantityItem = { field_path: "Earthwork.StationData[].CutArea", unit: null,
    unit_source: "not_reported", comparison_granularity: "native_read_only" };
  expect(quantityItems.parse([quantityItem])).toEqual([quantityItem]);
  expect(quantityItems.safeParse([{ ...quantityItem, unit: "m²" }]).success).toBe(false);
  const cut = { field_path: "Earthwork.CutVolume", unit: "m³",
    unit_source: "same_road_ui", comparison_granularity: "same_road_ui" };
  expect(quantityItems.parse([cut])).toEqual([cut]);
  expect(quantityItems.safeParse([{ ...cut, field_path: "ProtectionArea" }]).success).toBe(false);
});

test("design review lists uncovered requested IDs and disallows a pass in v1.0", () => {
  const coverage = mockReviewCoverage(["mock-1", "missing", "__proto__"], { "mock-1": "op-4" },
    new Map([["mock-1", {}]]));
  const body = { verdict: "not_evaluated", issues: [], accepted_by_caller: [], coverage };
  expect(tools.design_review.output.parse(body)).toMatchObject({
    coverage: {
      requested_road_ids: ["mock-1", "missing", "__proto__"],
      roads: [{ road_id: "mock-1", road_version: "op-4" }],
      native_reads: [
        { road_id: "mock-1", road_version: "op-4", status: "read", design_standard_logs: [] },
        { road_id: "missing", road_version: null, status: "unavailable", design_standard_logs: null },
        { road_id: "__proto__", road_version: null, tracked_road_version: null, status: "unavailable" },
      ],
      missing_evidence: expect.arrayContaining([
        { road_id: "mock-1", kind: "version_bound_native_pass" },
        { road_id: "missing", kind: "design_standard_log_read" },
      ]),
      positive_evidence: false,
    },
  });
  expect(tools.design_review.output.safeParse({ ...body, verdict: "passed" }).success).toBe(false);
  expect(tools.design_review.output.safeParse({ ...body,
    coverage: { ...coverage, positive_evidence: true } }).success).toBe(false);
});
