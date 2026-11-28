import { randomUUID } from "node:crypto";
import { RpcError } from "../rpc.js";

export class MockTrial {
  private sequence = 0;
  private token = "";
  private aborted = false;
  private history = new Map<string, Record<string, unknown>>();

  dispatch(method: string, requested: unknown) {
    const start = method === "vehicle_trial.start";
    const abort = method === "vehicle_trial.abort";
    if (!start && !abort && typeof requested === "string" && this.history.has(requested))
      return this.history.get(requested)!;
    if (start) {
      if (this.token && !this.aborted) throw new RpcError("E_GAME_STATE", "当前车辆已有运行中的试验");
      this.token = randomUUID();
      this.sequence++;
      this.aborted = false;
    } else {
      if (!this.token) throw new RpcError("E_GAME_STATE", "当前车辆没有可核对的设计验证运行");
      if (requested !== undefined && this.token !== requested) throw new RpcError("E_NOT_FOUND", "运行身份已过期");
      if (abort && this.aborted) throw new RpcError("E_GAME_STATE", "试验已结束");
      if (abort) this.aborted = true;
    }
    const Evaluation = { DesignAcceptance: 0, Attribution: 0, EffectiveTimeSec: 0, bEffectiveTimeValid: false,
      MaxSpeedKmh: 0, PeakAbsLateralCm: 0, CruiseAttainmentFraction: -1, DesignSpeedCoverageFraction: -1,
      EnvelopeCoverageFraction: -1, StraightDesignCoverageFraction: -1, PeakLonAccelMps2: 0, PeakLonBrakeMps2: 0,
      WorstIntervals: [], ProblemCards: [] };
    const snapshot = { RunId: this.sequence, RunState: this.aborted ? 5 : 3, EndReason: this.aborted ? 7 : 0,
      ElapsedSec: 0, bReachedDestination: false, SampleCount: 0, bAccepted: true, Evaluation,
      Spec: { Goal: 1, RouteId: "NearbyOd", RouteVersion: 0, DesignSpeedKmh: 120, CruiseSpeedKmh: 138,
        SpeedStrategy: 0, SettleTimeoutSec: 10, RunTimeoutSec: 0, TelemetryHz: 20 } };
    const result = { observation: "live", run_id: this.token, world: "mock-world", component: "mock-trial-component", vehicle: "mock-vehicle",
      snapshot, ...((start || abort) && {native_return: snapshot}), evaluation: {ok: true, value: Evaluation},
      building_pawn_active: false, coverage: {scope: "trial_only", route_id: "NearbyOd", route_version: 0,
        road_version_known: false}, verdict: "not_evaluated" };
    if (this.aborted) {
      const { native_return, ...record } = result;
      this.history.set(this.token, { ...record, observation: "historical" });
      if (this.history.size > 64) this.history.delete(this.history.keys().next().value!);
    }
    return result;
  }
}
