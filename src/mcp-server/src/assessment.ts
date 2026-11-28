import { z } from "zod";

const n = z.number();
const text = z.string();
const flag = z.boolean();
const fields = z.strictObject;
function observed<T extends z.ZodType>(value: T) {
  return z.discriminatedUnion("ok", [
    fields({ ok: z.literal(true), value }),
    fields({ ok: z.literal(false), error: text }),
  ]);
}

const station = fields({ Station: n, CutArea: n, FillArea: n });
const structure = fields({ Name: text, StartK: n, EndK: n, Length: n, Area: n });
const quantity = fields({
  Earthwork: fields({ CutVolume: n, FillVolume: n, Balance: n, StationData: z.array(station) }),
  Pavement: fields({ SlopeArea: n, BridgeArea: n, TunnelArea: n, TotalArea: n }),
  BridgeTunnel: fields({
    BridgeCount: n, TotalBridgeLength: n, TotalBridgeArea: n,
    Bridges: z.array(structure.extend({ BeamType: text, PierType: text, Spans: z.array(n),
      StartAbutmentLen: n, EndAbutmentLen: n, SkewAngle: n, bRightSide: flag })),
    TunnelCount: n, TotalTunnelLength: n, TotalTunnelArea: n,
    Tunnels: z.array(structure.extend({ TunnelType: n, DoorType: n })),
  }),
  ProtectionArea: n, LandUseArea: n,
});
export const roadEvaluation = fields({
  road_id: text, dual_id: z.int(), design_standard_logs: fields({
    property: observed(z.array(text)), getter: observed(z.array(text)),
  }),
  quality_items: observed(z.array(fields({ Name: text, Description: text, Unit: text, Value: n, Score: n }))),
  quantity_report: observed(quantity),
  coverage: fields({ world: text, actor: text, phase: z.literal("evaluation"), dual_ids: z.tuple([z.int()]),
    quantity_attribution: z.literal("unknown"), road_version_known: z.literal(false), verdict: z.literal("not_evaluated") }),
});

// UE floating values that JSON cannot encode are copied as text by the Lua reader.
const float = z.union([n, z.enum(["NaN", "+Infinity", "-Infinity"])]);
const span = fields({ StationStartCm: float, StationEndCm: float, PeakAbsLateralCm: float, PeakSpeedKmh: float });
const evaluation = fields({
  EffectiveTimeSec: float, bEffectiveTimeValid: flag, MaxSpeedKmh: float, PeakAbsLateralCm: float,
  CruiseAttainmentFraction: float, DesignSpeedCoverageFraction: float, EnvelopeCoverageFraction: float,
  StraightDesignCoverageFraction: float, DesignAcceptance: z.int(), Attribution: z.int(),
  PeakLonAccelMps2: float, PeakLonBrakeMps2: float,
  WorstIntervals: z.array(span.extend({ TimeStartSec: float, TimeEndSec: float })),
  ProblemCards: z.array(span.extend({ Kind: z.int(), Summary: text, WorldLocation: fields({ X: float, Y: float, Z: float }) })),
});
const spec = fields({ Goal: z.int(), RouteId: text, RouteVersion: z.int(), DesignSpeedKmh: float,
  CruiseSpeedKmh: float, SpeedStrategy: z.int(), SettleTimeoutSec: float, RunTimeoutSec: float, TelemetryHz: float });
const snapshot = fields({ RunId: z.int(), RunState: z.int(), EndReason: z.int(), ElapsedSec: float,
  bReachedDestination: flag, SampleCount: z.int(), bAccepted: flag, Spec: spec, Evaluation: evaluation });
export const trialResult = fields({
  observation: z.enum(["live", "historical"]), run_id: text.min(1), world: text, vehicle: text, component: text, snapshot,
  evaluation: observed(evaluation), native_return: snapshot.optional(), building_pawn_active: flag,
  coverage: fields({ scope: z.literal("trial_only"), route_id: text, route_version: z.int(), road_version_known: z.literal(false) }),
  verdict: z.enum(["passed", "failed", "not_evaluated"]),
});
