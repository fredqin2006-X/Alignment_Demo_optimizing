import { MockTrial } from "./trial.js";
import { mockReviewCoverage, mockRoadEvaluation } from "./assessment.js";
import type { z } from "zod";
import { randomUUID } from "node:crypto";
import { RpcError, gameBuild } from "../rpc.js";
import { feedbackItem, toolEntries, type RampDestination } from "../tools.js";

type Point = { x: number; y: number; z: number };
type ProfilePoint = { s_cm: number; z_cm: number; radius_cm?: number };
type Lane = { id: string; type: string; width_m: number };
type CrossSection = { left: Lane[]; right: Lane[] };
type Section = { s_start_m: number; s_end_m: number; xs: CrossSection };
type Link = { from_lane: string; to_lane: string };
type RampConnection = {
  native_station_m: number; direction: "entry" | "exit" | "unknown"; m_RoadOut?: boolean; outIsSubHead?: boolean;
};
type Road = {
  profile?: ProfilePoint[];
  structures?: Array<{ start_m: number; end_m: number; type: string; side: string;
    native_array: string; origin: string; preset_key?: string; tunnel_type?: number; door_type?: number }>;
  parent?: string;
  ramp_side?: string;
  connection?: RampConnection;
  destination?: { road_id: string; side: RampDestination["side"]; connection: RampConnection };
  template_key: string;
  road_id: string; road_class: string; design_speed_kmh: number; length_m: number;
  control_points: Point[]; sections: Section[]; links: Link[];
};
type Request = Record<string, unknown>;
type Camera = { location: Point; yaw: number; pitch: number; arm_length_m: number; fov: number };

const template = { left: [], right: [1, 2, 3].map(i => ({ id: "L" + i, type: "Driving", width_m: 3.75 })) };
const mockTemplate = {
  TemplateName: "模拟三车道", Standard: "", RoadClass: 0, AccessType: 2, TypeCode: "MOCK_3L", DesignSpeed: 97,
  LeftWidth: 0, RightWidth: 11.25, TotalWidth: 11.25, WideningType: "", SectionExpr: "(T3.75*3)",
  Price: 0, Unit: "米", Description: "测试模板", IsBridgeSep: false, BridgeConfig: "",
  LeftGuardrailIndex: -1, RightGuardrailIndex: -1, CenterGuardrailIndex: -1, BridgeElementKey: "", IsHideUI: false,
};
const narrow = { left: [], right: template.right.slice(0, 2) };
const mockTemplates = [mockTemplate,
  { ...mockTemplate, TemplateName: "模拟双车道", TypeCode: "MOCK_2L", TotalWidth: 7.5, RightWidth: 7.5, SectionExpr: "(T3.75*2)" }, { ...mockTemplate, TypeCode: "", IsHideUI: true, SectionExpr: "" }]
  .map(row => ({ ...row, key: row.TypeCode, native_class: row.RoadClass, design_speed_kmh: row.DesignSpeed,
    total_width_m: row.TotalWidth, section_expr: row.SectionExpr }));
const mockLaneTypes: Record<string, number> = { Driving: 1, HardShoulder: 2, SoftShoulder: 3, Median: 9, Curb: 10, Ramp: 11 };
function mockActorLane(lane: Lane, fallbackId: number) {
  return {
    id: /^-?\d+$/.test(lane.id) ? Number(lane.id) : fallbackId, type: mockLaneTypes[lane.type] ?? 12,
    width: lane.width_m, height: 0,
    GuardrailParam: { IsLaneGuardrail: false, Type: 0, Index: -1, Dir: 0, OffsetT: 0, SideTag: 0, LRTag: 0 },
    LaneMarkParam: { MarkerType: 0, MarkerColor: 0, MarkerWidth: 0, MarkerOffset: 0,
      MarkerLength: 0, MarkerSpacing: 0, BoundarySideTag: 0, BoundaryLRTag: 0 },
    GreenBeltParam: { bIsGreenBelt: false, Key: "None", Spacing: 0, FrontClearance: 0, BackClearance: 0, LateralOffset: 0 },
  };
}
const driveCount = (xs: CrossSection) => [...xs.left, ...xs.right].filter(l => ["Driving", "Auxiliary", "Ramp"].includes(l.type)).length;
const segment = (a: Point, b: Point) => Math.hypot(b.x - a.x, b.y - a.y);
const writes = new Set(toolEntries.filter(([, tool]) => tool.write).map(([, tool]) => tool.method));
const roadEdits = new Set(["road.create", "road.diverge", "road.merge", "road.connect", "road.delete", "edit.undo",
  "cross_section.apply", "road.profile_set", "road.structure_set"]);

function readStructures(road: Road) {
  const segments = road.structures ?? [{ type: "subgrade", side: "right", native_array: "DataRows_Subgrade_R",
    origin: "unavailable", start_m: 0, end_m: road.length_m }];
  return { road_id: road.road_id, source: "native", station_unit: "m", unavailable: [], segments };
}

function profilePoints(road: Road): ProfilePoint[] {
  if (road.profile) return road.profile;
  let station = 0;
  return road.control_points.map((point, index, all) => {
    if (index > 0) station += 100 * segment(all[index - 1], point);
    return { s_cm: station, z_cm: 100 * point.z };
  });
}

function readProfile(road: Road) {
  const rows = profilePoints(road);
  const points = rows.map(({ s_cm, z_cm }) => ({ s_cm, z_cm, tangent_x_cm: 0, tangent_y_cm: 0 }));
  const curves = points.slice(0, -1).map((point, index) => {
    const next = points[index + 1];
    return { s_cm: point.s_cm, a_cm: point.z_cm, b: (next.z_cm - point.z_cm) / (next.s_cm - point.s_cm),
      c_per_cm: 0, d_per_cm2: 0 };
  });
  if (!curves.length || curves.some(curve => !Number.isFinite(curve.b)))
    return { status: "unavailable", reason: "missing_elevation_rows" };
  const radius = rows.length <= 2 ? { status: "unavailable", reason: "no_interior_elevation_points" } :
    { status: "available", points: rows.slice(1, -1).map((point, index) => ({
      point_index: index + 1, status: "available", radius_cm: point.radius_cm ?? 0,
    })) };
  return { status: "available", use_hermite: false, points, curves, radius };
}
type Options = {
  digest: string;
  contract?: { features: string[]; levels: string[] };
  inLevel: boolean;
  map?: string;
  editorBusy: boolean;
  feedbackMethod?: string;
  rejectMethod?: string;
  notAppliedMethod?: string;
  incompleteReload?: boolean;
  checkpointFault?: "snapshot_unavailable" | "slot_identity_unverified" | "topology_unavailable" | "lane_successors_changed";
  rampObservation?: "entry" | "exit" | "missing" | "unknown";
  missingRampDestination?: boolean;
  destinationPreviewFailure?: "restored" | "dirty";
  partialRampUndo?: boolean;
};

export class MockGame {
  private get levelSupported() {
    return this.options.inLevel && !!this.options.contract?.levels.includes(this.options.map ?? "MapLevel05");
  }
  capabilities(checkLevel = true) {
    const contract = this.options.contract;
    return toolEntries.filter(([name, tool]) => {
      if (["design.review","feedback.ack"].includes(tool.method)) return contract?.features.includes(name);
      if (tool.method === "traffic.verify") return contract?.features.includes(name);
      if (["road.evaluate", "road.profile_get", "road.structure_get", "road.crossings", "vehicle_trial.get"].includes(tool.method))
        return !!contract?.features.includes(name) && (!checkLevel || this.levelSupported);
      if (!tool.write) return true;
      return this.allowWrite && contract?.features.includes(name) && contract.levels.length > 0 &&
        (!checkLevel || this.levelSupported);
    }).map(([name]) => name);
  }
  private trial = new MockTrial();
  private camera: Camera = { location: { x: 0, y: 0, z: 0 }, yaw: 0, pitch: -45, arm_length_m: 100, fov: 75 };
  private roads = new Map<string, Road>();
  private history: ({ operation: string; roads: Map<string, Road> } | { blocked: true })[] = [];
  private nextId = 1;
  private nextSave = 1;
  private selectedKey = "";
  private slots = new Map<number, { name: string; token: string }>();
  private editor = 1;
  private lastReload?: { id: string; checkpointId: string; pending: boolean; completed: boolean };
  private recoveryRoads?: string[];
  private operations = new Map<string, { method: string; includeSlots: boolean; receipt: Request }>();
  private checkpoints = new Map<string, { roads: Map<string, Road>; slot: number; token: string; key: string; nextId: number;
    versions: MockGame["versions"]; issues: MockGame["issues"]; reloadId?: string; retryAllowed?: boolean }>();
  private recovery() {
    return { recovery_required: true, inconsistent_road_ids: this.recoveryRoads,
      recovery: { save_operation_ids: [...this.checkpoints].filter(([, cp]) => !cp.reloadId || cp.retryAllowed).map(([id]) => id) } };
  }

  private versions: Record<string,string> = {};
  private issues = new Map<string,{item:z.infer<typeof feedbackItem>; owner?:string; reason?:string; scope:Record<string,string>}>();

  private review(roads?: string[]) {
    const relevant = [...this.issues.values()].filter(i => !roads || !Object.keys(i.scope).length || roads.some(id=>id in i.scope));
    const issues = relevant.filter(i=>!i.reason).map(i=>({...i.item,current_road_versions:i.scope}));
    const accepted = relevant.filter(i=>i.reason).map(i=>({...i.item,current_road_versions:i.scope,reason:i.reason}));
    const coverage = mockReviewCoverage(roads, this.versions, this.roads);
    if (this.options.contract?.features.includes("road_crossings"))
      coverage.geometry_facts = "交叉几何事实不属于原生评估，请另行调用 road_crossings";
    const result={verdict:issues.length?"issues":"not_evaluated",issues,accepted_by_caller:accepted,coverage};
    if(issues.length)throw new RpcError("E_DESIGN_REVIEW_PENDING","仍有待处理的游戏反馈",result);
    return result;
  }
  private recordFeedback(method:string, op:string, result:Request, before:Map<string,Road>) {
    const ids = method === "road.connect" ? result.affected_road_ids as string[] :
      [...new Set([...before.keys(), ...this.roads.keys()])].filter(id => before.get(id) !== this.roads.get(id));
    for(const id of [...ids]){
      const road = this.roads.get(id) ?? before.get(id);
      for (const connected of [road?.parent, road?.destination?.road_id]) {
        if (connected && !ids.includes(connected)) ids.push(connected);
      }
    }
    const scope=Object.fromEntries(ids.map(id=>[id,op]));
    for(const id of ids){
      if(this.roads.has(id))this.versions[id]=op;else delete this.versions[id];
      for(const [key,issue] of this.issues){
        if(result.effect !== "partial" && issue.owner===id && (!this.roads.has(id)||!before.has(id)))this.issues.delete(key);
        else if(id in issue.scope){issue.scope[id]=op;delete issue.reason;}
      }
    }
    if (result.effect === "partial") {
      let index = 0;
      for (const [key, issue] of [...this.issues]) {
        if (!ids.some(id => id in issue.scope)) continue;
        const feedback_id = op + "/carry/" + ++index;
        this.issues.delete(key);
        this.issues.set(feedback_id, { ...issue, item: { ...issue.item, feedback_id } });
      }
    }
    const feedback:z.infer<typeof feedbackItem>[]=[];
    if(method===this.options.feedbackMethod){
      const raw={source:"show_tip",message:"匝道长度不足",phase:"submit"};
      result.game_messages=[raw];
      const item=feedbackItem.parse({...raw,feedback_id:op+"/1",operation_id:op,native_severity:null,native_type:null,
        road_id:null,road_versions:scope,attribution:"operation",station_start_m:null,station_end_m:null,value:null,raw,actionable:true});
      this.issues.set(item.feedback_id,{item,scope:{...scope},owner:result.ramp_road_id as string??ids[0]});
      feedback.push(item);
    }
    return {...result,affected_road_ids:ids,feedback,review_state:feedback.length?"pending":"not_evaluated",
      evaluation:{design_standard_logs:Object.fromEntries(ids.filter(id=>this.roads.has(id)).map(id=>[id,[]])),
        coverage:ids.map(road_id=>({road_id,road_version:op,phase:"evaluation",evaluator:"FCloRoad.Logs_DesignStandard",
          status:this.roads.has(road_id)?"read":"removed"}))}};
  }

  constructor(readonly allowWrite: boolean, readonly screenshot: string, private readonly options: Options) {}

  private captureSave(slot: number, name: string, operationId: string) {
    const supported = this.options.contract?.features.includes("game_reload_checkpoint");
    if (supported && this.options.checkpointFault === "snapshot_unavailable")
      throw new RpcError("E_GAME_STATE", "存盘前无法读取检查点快照",
        { saved: false, checkpoint: { available: false, checkpoint_id: null, reason: "snapshot_unavailable" } });
    const snapshot = {
      roads: structuredClone(this.roads), versions: { ...this.versions }, issues: structuredClone(this.issues),
      slot, token: randomUUID(), nextId: this.nextId, key: this.selectedKey,
    };
    this.slots.set(slot, { name, token: snapshot.token });
    let reason = null;
    if (!supported) reason = "reload_not_supported";
    else if (this.options.checkpointFault === "slot_identity_unverified") reason = "slot_identity_unverified";
    else {
      for (const [id, cp] of this.checkpoints) if (cp.slot === slot) this.checkpoints.delete(id);
      this.checkpoints.set(operationId, snapshot);
    }
    return { saved: true, slot, name, checkpoint: { available: reason === null, checkpoint_id: reason === null ? operationId : null, reason } };
  }

  private reloadReadback() {
    const last = this.lastReload;
    const expected = last && this.checkpoints.get(last.checkpointId);
    if (!expected || this.options.incompleteReload)
      return { reloaded: false, topology: "unverified", topology_differences: [
        { kind: "unavailable", field: "reload_completion", detail: "awaiting_editor" },
      ], reload_status: "unknown" };
    if (this.slots.get(expected.slot)?.token !== expected.token || this.options.checkpointFault === "topology_unavailable")
      return { reloaded: true, topology: "unverified", topology_differences: [
        { kind: "unavailable", field: "opendrive", detail: "missing_native_source" },
      ], reload_status: "unknown" };
    const topology_differences: { kind: string; field: string; road_id: string; detail: string }[] = [];
    const compare = (field: string, road_id: string, before: unknown, after: unknown) => {
      if (JSON.stringify(before) !== JSON.stringify(after))
        topology_differences.push({ kind: "mismatch", field, road_id, detail: "changed" });
    };
    for (const road_id of new Set([...expected.roads.keys(), ...this.roads.keys()])) {
      const before = expected.roads.get(road_id), after = this.roads.get(road_id);
      if (!before || !after) {
        compare("road_id", road_id, !!before, !!after);
        continue;
      }
      compare("template_key", road_id, before.template_key, after.template_key);
      compare("geometry", road_id, before.control_points, after.control_points);
      compare("cross_section_segments", road_id, before.sections, after.sections);
      compare("lane_successors", road_id, before.links, after.links);
      compare("ramp_relationship", road_id, before.parent, after.parent);
      compare("ramp_direction", road_id, before.connection?.direction, after.connection?.direction);
      compare("ramp_station_m", road_id, before.connection?.native_station_m, after.connection?.native_station_m);
      compare("ramp_side", road_id, before.ramp_side, after.ramp_side);
      compare("ramp_destination", road_id, before.destination, after.destination);
    }
    const verified = topology_differences.length === 0;
    return { reloaded: true, topology: verified ? "verified" : "mismatch", topology_differences,
      reload_status: verified ? "verified" : "unknown" };
  }

  private get(id: unknown) {
    const road = this.roads.get(id as string);
    if (!road) throw new RpcError("E_NOT_FOUND", "道路不存在");
    return road;
  }
  private section(value: unknown): CrossSection {
    if (value === "MOCK_2L") return narrow;
    if (value === "MOCK_3L") return template;
    if (typeof value !== "object") throw new RpcError("E_NOT_FOUND", "横断面模板不存在");
    return value as CrossSection;
  }
  private saveUndo(operation: string) { this.history.push({ operation, roads: new Map(this.roads) }); }
  private summary(road: Road) {
    const counts = road.sections.map(s => driveCount(s.xs));
    return {
      road_id: road.road_id, road_class: road.road_class, design_speed_kmh: road.design_speed_kmh, length_m: road.length_m,
      min_lane_count: Math.min(...counts), max_lane_count: Math.max(...counts),
    };
  }
  private location(road: Road, station: number): Point {
    if (station > road.length_m) throw new RpcError("E_BAD_PARAMS", "里程超出道路");
    const points = road.control_points;
    for (let i = 1; i < points.length; i++) {
      const a = points[i - 1], b = points[i], length = segment(a, b);
      if (station <= length && length > 0) {
        const k = station / length;
        return { x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k, z: a.z + (b.z - a.z) * k };
      }
      station -= length;
    }
    return points.at(-1)!;
  }
  private addRoad(control_points: Point[], road_class: string, design_speed_kmh: number, xs: CrossSection, id?: string) {
    const road_id = id ?? "mock-" + this.nextId++;
    const length_m = control_points.slice(1).reduce((n, p, i) => n + segment(control_points[i], p), 0);
    this.roads.set(road_id, { road_id, road_class, design_speed_kmh, length_m, control_points, template_key: xs === template ? mockTemplate.TypeCode : xs === narrow ? "MOCK_2L" : "",
      sections: [{ s_start_m: 0, s_end_m: length_m, xs }], links: [] });
    return road_id;
  }

  private write(method: string, p: Request, operationId?: string) {
    if (!this.options.contract) throw new RpcError("E_VERSION_MISMATCH", "模拟构建未适配写入");
    if (!this.options.contract.features.includes(method.replace(".", "_")))
      throw new RpcError("E_GAME_STATE", "桥接未适配此构建的写入操作");
    if (!this.allowWrite) throw new RpcError("E_WRITE_DISABLED", "道路写入未开启");
    if (this.recoveryRoads && method !== "game.reload_checkpoint")
      throw new RpcError("E_GAME_STATE", "预览清理未能核实，请载入检查点恢复", this.recovery());
    if (this.lastReload?.pending && (method !== "game.reload_checkpoint" || this.options.incompleteReload))
      throw new RpcError("E_GAME_STATE", "上一检查点重载的拓扑尚未核实", { reload_operation_id: this.lastReload.id });
    if (method.startsWith("vehicle_trial.")) {
      if (!this.levelSupported) throw new RpcError("E_GAME_STATE", "当前世界没有试验车辆");
      return this.trial.dispatch(method, p.run_id);
    }
    if (!this.levelSupported || this.options.editorBusy) throw new RpcError("E_GAME_STATE", "关卡或编辑器未就绪");
    if (p.road_id !== undefined) this.get(p.road_id);
    if (p.extend_road_id !== undefined) this.get(p.extend_road_id);
    if (method === "road.connect" && this.get(p.from_road_id) === this.get(p.to_road_id))
      throw new RpcError("E_BAD_PARAMS", "连接需要两条道路");
    if (method === "road.profile_set") {
      const rows = profilePoints(this.get(p.road_id));
      if (p.action === "add") {
        const station = Number(p.station_m) * 100;
        if (station <= rows[0].s_cm || station >= rows.at(-1)!.s_cm)
          throw new RpcError("E_BAD_PARAMS", "变坡点里程须在道路起终点之间");
      } else if (Number(p.point_index) < 1 || Number(p.point_index) >= rows.length - 1) {
        throw new RpcError("E_BAD_PARAMS", "需要已读回的中间变坡点索引");
      }
    }
    if (method === "road.structure_set") {
      const road = this.get(p.road_id);
      if (Number(p.start_m) >= Number(p.end_m) || Number(p.end_m) > road.length_m)
        throw new RpcError("E_BAD_PARAMS", "需要有效的结构物起终里程");
    }
    const destination = method === "road.diverge" ? p.destination as RampDestination | undefined : undefined;
    if (destination) this.get(destination.road_id);
    if (method === "road.create") this.section(p.cross_section);
    if ((method === "cross_section.select" || method === "cross_section.apply") && !mockTemplates.some(row => row.key === p.template_key)) {
      throw new RpcError("E_NOT_FOUND", "未找到请求的原生横断面模板");
    }
    const undo = method === "edit.undo" ? this.history.at(-1) : undefined;
    if (method === "edit.undo" && !undo) throw new RpcError("E_NOT_FOUND", "没有可撤销的操作");
    if (undo && "blocked" in undo) throw new RpcError("E_GAME_STATE", "最近的道路编辑无法完整撤销，请载入编辑前的检查点");
    const needsSlot = method === "game.save" || p.backup === "slot";
    const slot = needsSlot ? [1, 2, 3, 4, 5, 6, 7].find(i => !this.slots.has(i)) : undefined;
    if (needsSlot && slot === undefined) throw new RpcError("E_GAME_STATE", "原生写入所需的空存档槽不足",
      { saved: false, checkpoint: { available: false, checkpoint_id: null, reason: "no_empty_slots" } });
    if (p.dry_run === true) return { dry_run: true, ready: true };
    const backup = p.backup === "slot" ? "Mock_Backup_" + slot : null;
    if (backup) {
      const saved = this.captureSave(slot!, backup, operationId!);
      if (saved.checkpoint.reason === "slot_identity_unverified")
        throw new RpcError("E_GAME_STATE", "原生已存盘，无法登记可恢复备份", saved);
    }
    if (method === this.options.rejectMethod) {
      const message = method === "road.diverge"
        ? " \t无法创建分流匝道！\r\n  道路“出口”连接失败。  "
        : "  道路“出口”无法连接。\n请重新选择位置！  ";
      const messages = [
        { source: "tips_warning", message: "请选择连接点", type: 1, time: 1 },
        { source: "message_box", message, title: "道路编辑", ok_cancel: false, time: 2 },
      ];
      throw new RpcError("E_GAME_REJECTED", message, { ...messages[1], messages });
    }
    if (method === this.options.notAppliedMethod) {
      const roads = [...this.roads.keys()];
      throw new RpcError("E_NOT_APPLIED", "游戏未执行该操作，也没有给出提示", { before: { roads }, after: { roads } });
    }
    if (destination && this.options.destinationPreviewFailure) {
      for (const cp of this.checkpoints.values()) if (cp.reloadId) cp.retryAllowed = true;
      const dirty = this.options.destinationPreviewFailure === "dirty";
      if (dirty) this.recoveryRoads = [destination.road_id];
      const message = "匝道类型错误";
      throw new RpcError("E_GAME_REJECTED", message, { submitted: false, preview_entered: true,
        cleanup_verified: !dirty, ...(dirty && { ...this.recovery(), effect: "unknown" }),
        messages: [{ source: "fail_info", message, phase: "preview" }, { source: "show_tip", message, phase: "preview" }] });
    }
    switch (method) {
      case "road.structure_set": {
        const road = this.get(p.road_id);
        const start_m = Number(p.start_m), end_m = Number(p.end_m);
        const range = { start_m, end_m, origin: "native_manual" };
        const added = p.kind === "bridge" ? ["L", "R"].map(side => ({ ...range,
          type: "bridge", side: side === "L" ? "left" : "right", native_array: "DataRows_Bridge_" + side,
          preset_key: String(p.preset_key) })) :
          [{ ...range, type: "tunnel", side: "whole_road", native_array: "DataRows_Tunnel", tunnel_type: 0, door_type: 0 }];
        const segments = readStructures(road).segments.flatMap(row => {
          if (row.type !== "subgrade" || row.end_m <= start_m || row.start_m >= end_m) return [row];
          return [
            ...(row.start_m < start_m ? [{ ...row, end_m: start_m }] : []),
            ...(row.end_m > end_m ? [{ ...row, start_m: end_m }] : []),
          ];
        });
        road.structures = [...segments, ...added];
        this.history.push({ blocked: true });
        return { road_id: road.road_id, structure: readStructures(road), added, affected_road_ids: [road.road_id],
          backup, game_messages: [] };
      }
      case "road.profile_set": {
        const road = this.get(p.road_id);
        const rows = profilePoints(road).map(point => ({ ...point }));
        const index = Number(p.point_index);
        if (p.action === "add") {
          const s_cm = Number(p.station_m) * 100;
          const next = rows.findIndex(point => point.s_cm >= s_cm);
          if (rows[next].s_cm === s_cm)
            throw new RpcError("E_NOT_APPLIED", "游戏未执行该操作，也没有给出提示");
          const a = rows[next - 1], b = rows[next];
          rows.splice(next, 0, { s_cm, z_cm: a.z_cm + (b.z_cm - a.z_cm) * (s_cm - a.s_cm) / (b.s_cm - a.s_cm) });
        } else if (p.action === "move") rows[index].z_cm = Number(p.elevation_m) * 100;
        else if (p.action === "remove") rows.splice(index, 1);
        else rows[index].radius_cm = Number(p.radius_m) * 100;
        road.profile = rows;
        this.history.push({ blocked: true });
        return { road_id: road.road_id, action: p.action, affected_road_ids: [road.road_id], profile: readProfile(road), backup, game_messages: [] };
      }
      case "cross_section.select": {
        const previous_key = this.selectedKey;
        this.selectedKey = p.template_key as string;
        return { selected_key: this.selectedKey, previous_key, backup, game_messages: [] };
      }
      case "cross_section.apply": {
        const road = this.get(p.road_id);
        const previous_key = road.template_key, template_key = p.template_key as string;
        if (previous_key !== template_key) {
          if (road.parent || [...this.roads.values()].some(r =>
            r.parent === road.road_id || r.destination?.road_id === road.road_id))
            throw new RpcError("E_GAME_STATE", "确认已取消，无法证明变更仅影响目标道路", { backup });
          const xs = this.section(template_key);
            this.history.push({ blocked: true });
            this.roads.set(road.road_id, { ...road, template_key, sections: road.sections.map(s => ({ ...s, xs })) });
        }
        return { road_id: road.road_id, template_key, previous_key, backup, game_messages: [],
          road: this.dispatch("road.get", p), cross_section: this.dispatch("cross_section.get", p) };
      }
      case "road.create": {
        const parent = p.extend_road_id === undefined ? undefined : this.get(p.extend_road_id);
        const points = p.control_points as Point[];
        this.saveUndo("road_create");
        const road_id = this.addRoad(parent ? [...parent.control_points, ...points.slice(1)] : points,
          p.road_class as string, p.design_speed_kmh as number, this.section(p.cross_section), parent?.road_id);
        return { road_id, backup, game_messages: [] };
      }
      case "road.diverge":
      case "road.merge": {
        const main = this.get(p.road_id);
        const requested = method === "road.merge" ? "entry" : "exit";
        const actual = this.options.rampObservation ?? requested;
        this.history.push({ blocked: true });
        const ramp_road_id = this.addRoad(p.ramp_control_points as Point[], "Ramp", p.ramp_design_speed_kmh as number, template);
        const common = { backup, requested_main_road_id: main.road_id, requested_direction: requested, ramp_road_id,
          connection_coverage: "live_native_objects", game_messages: [],
          ...(destination && { requested_destination_road_id: destination.road_id }) };
        if (actual === "missing") return { ...common, effect: "partial", connection_status: "missing",
          affected_road_ids: [ramp_road_id], observed_connections: [] };
        const side = p.side ?? "Right";
        const connection = { native_station_m: p.s_nose_m as number, direction: actual,
          ...(actual !== "unknown" && { m_RoadOut: actual === "exit", outIsSubHead: actual === "exit" }) };
        const ramp = this.get(ramp_road_id);
        Object.assign(ramp, { parent: main.road_id, ramp_side: side, connection });
        if (destination && actual === requested && !this.options.missingRampDestination) {
          ramp.destination = { road_id: destination.road_id, side: destination.side, connection: {
            native_station_m: destination.s_nose_m, direction: "entry", m_RoadOut: false, outIsSubHead: false,
          } };
        }
        if (this.options.partialRampUndo) {
          const control_points = main.control_points.map((point, i) => i === 0 ? { ...point, z: point.z + 1 } : point);
          this.roads.set(main.road_id, { ...main, control_points });
        }
        const observed_connections = [{ ...connection, main_road_id: main.road_id, ramp_road_id, side }];
        const affected_road_ids = [ramp_road_id, main.road_id];
        if (ramp.destination) {
          const { road_id, side, connection } = ramp.destination;
          observed_connections.push({ ...connection, main_road_id: road_id, ramp_road_id, side });
          affected_road_ids.push(road_id);
        }
        const connection_status = actual !== requested ? (actual === "unknown" ? "direction_unverified" : "opposite_direction")
          : destination && !ramp.destination ? "missing" : "verified";
        return { ...common, main_road_id: main.road_id, native_station_m: connection.native_station_m,
          ...(ramp.destination && { native_destination_station_m: ramp.destination.connection.native_station_m }),
          effect: connection_status === "verified" ? "applied" : "partial",
          affected_road_ids, connection_status, observed_connections };
      }
      case "road.connect": {
        const from = this.get(p.from_road_id), to = this.get(p.to_road_id);
        const start = from.control_points.at(p.from_end === "head" ? 0 : -1)!;
        const end = to.control_points.at(p.to_end === "head" ? 0 : -1)!;
        this.history.push({ blocked: true });
        const road_id = this.addRoad([start, end], from.road_class, from.design_speed_kmh, from.sections[0].xs);
        return { road_id, from_road_id: from.road_id, to_road_id: to.road_id,
          affected_road_ids: [from.road_id, to.road_id, road_id], verification: "native_records", backup };
      }
      case "road.delete":
        this.saveUndo("road_delete");
        this.roads.delete(p.road_id as string);
        return { ok: true, backup, game_messages: [] };
      case "edit.undo": {
        this.history.pop();
        this.roads = undo!.roads;
        return { operation: undo!.operation, backup, game_messages: [] };
      }
      case "game.save": {
        const name = p.name as string ?? "Mock_Save_" + this.nextSave;
        const saved = this.captureSave(slot!, name, operationId!);
        this.nextSave++;
        return { ...saved, game_messages: [] };
      }
      case "game.reload_checkpoint": {
        if (Object.keys(p).length !== 1 || typeof p.save_operation_id !== "string")
          throw new RpcError("E_BAD_PARAMS", "需要原保存操作 ID");
        const cp = this.checkpoints.get(p.save_operation_id);
        if (!cp) throw new RpcError("E_NOT_FOUND", "没有可核对的保存回执");
        if (cp.reloadId && !cp.retryAllowed)
          throw new RpcError("E_GAME_STATE", "此检查点已请求重载，请用 operation_get 查询", { reload_operation_id: cp.reloadId });
        const savedSlot = this.slots.get(cp.slot);
        if (savedSlot?.token !== cp.token) throw new RpcError("E_GAME_STATE", "原保存槽已变化", { load_attempted: false });
        cp.reloadId = operationId;
        cp.retryAllowed = false;
        const previous_editor = String(this.editor++);
        this.roads = structuredClone(cp.roads);
        this.versions = { ...cp.versions };
        this.issues = structuredClone(cp.issues);
        this.history = [];
        this.nextId = cp.nextId;
        this.selectedKey = cp.key;
        this.lastReload = { id: operationId!, checkpointId: p.save_operation_id, pending: true, completed: false };
        if (this.options.incompleteReload) throw new RpcError("E_TIMEOUT", "未完成重载读回", { load_attempted: true });
        if (this.options.checkpointFault === "lane_successors_changed") {
          const first = this.roads.values().next().value;
          if (first) first.links.push({ from_lane: "L1", to_lane: "L2" });
        }
        const { topology, topology_differences } = this.reloadReadback();
        this.lastReload.completed = true;
        this.lastReload.pending = topology !== "verified";
        if (topology === "verified") this.recoveryRoads = undefined;
        cp.retryAllowed = this.lastReload.pending;
        for (const other of this.checkpoints.values()) if (other !== cp && other.reloadId) other.retryAllowed = true;
        return { reloaded: true, topology, topology_differences, checkpoint_id: p.save_operation_id,
          save_operation_id: p.save_operation_id, level: "/Game/Maps/Levels/MapLevel05",
          previous_world: "mock", world: "mock", previous_editor, editor: String(this.editor),
          road_ids: [...this.roads.keys()], slot: cp.slot, name: savedSlot.name };
      }
      default: throw new RpcError("E_BAD_PARAMS", "未知写入方法");
    }
  }

  dispatch(method: string, p: Request, operationId?: string): unknown {
    if (method==="design.review" || method==="feedback.ack") {
      if(!this.options.contract?.features.includes(method.replace(".","_")) || !this.levelSupported)
        throw new RpcError("E_GAME_STATE","当前构建或关卡没有可用台账");
      if(method==="design.review")return this.review(p.road_ids as string[]|undefined);
      const entry=this.issues.get(String(p.feedback_id));
      if(!entry)throw new RpcError("E_NOT_FOUND","当前版本没有该待处理反馈");
      if(typeof p.reason!=="string" || !p.reason.trim() || entry.reason && entry.reason!==p.reason)
        throw new RpcError("E_BAD_PARAMS","确认理由无效或与原理由不一致");
      entry.reason=p.reason;
      return {feedback_id:p.feedback_id,reason:p.reason,road_versions:{...entry.scope}};
    }
    if (method === "operation.get") {
      const op = this.operations.get(p.operation_id as string);
      if (!op) throw new RpcError("E_NOT_FOUND", "本次游戏会话中没有此操作回执");
      if (!this.options.inLevel) return { operation_id: p.operation_id, method: op.method, receipt: op.receipt,
        current_readback: { error: { code: "E_GAME_STATE", message: "当前没有自由建造关卡" } } };
      const roads = [...this.roads.values()].map(({ road_id, template_key, length_m, control_points }) => {
        const first = control_points[0], last = control_points.at(-1)!;
        return { road_id, template_key, length_m, start_m: { x: first.x, y: first.y }, end_m: { x: last.x, y: last.y } };
      });
      let reload = {};
      if (op.method === "game.reload_checkpoint") {
        if (this.lastReload?.id === p.operation_id && this.lastReload) {
          const observed = this.reloadReadback();
          if (observed.reloaded && !this.lastReload.completed) {
            const cp = this.checkpoints.get(this.lastReload.checkpointId)!;
            this.lastReload.completed = true;
            cp.retryAllowed = observed.topology !== "verified";
          }
          if (observed.topology === "verified") this.lastReload.pending = false;
          reload = observed;
        } else reload = { reloaded: (op.receipt.result as Request | undefined)?.reloaded === true,
          topology: "unverified", reload_status: "unknown",
          topology_differences: [{ kind: "unavailable", field: "reload_context", detail: "reload_not_current" }] };
      }
      const result = { level: "/Game/Maps/Levels/MapLevel05", world: "mock", selected_key: this.selectedKey,
        edit_road_id: -1, roads, ...reload,
        ...(op.includeSlots && { slots: [...this.slots].map(([slot, { name }]) => ({ slot, name })).sort((a, b) => a.slot - b.slot) }) };
      return { operation_id: p.operation_id, method: op.method, receipt: op.receipt, current_readback: { result } };
    }
    if (writes.has(method)) {
      if (p.dry_run) return this.write(method, p);
      const operation_id = operationId ?? "op-" + randomUUID();
      if (this.operations.has(operation_id)) throw new RpcError("E_BAD_PARAMS", "写入序号已使用");
      const receipt: Request = {};
      this.operations.set(operation_id, { method, receipt, includeSlots: method === "game.save" || method === "game.reload_checkpoint" || p.backup === "slot" });
      try {
        const before = new Map(this.roads);
        const result = { effect: "applied", ...this.write(method, p, operation_id), operation_id };
        receipt.result = method === "game.save" || method === "game.reload_checkpoint" || method.startsWith("vehicle_trial.")
          ? result : this.recordFeedback(method,operation_id,result,before);
        if (p.backup === "slot" && this.checkpoints.has(operation_id))
          Object.assign(receipt.result as Request, { checkpoint: { available: true, checkpoint_id: operation_id, reason: null } });
        if (roadEdits.has(method) && Array.isArray((receipt.result as Request).affected_road_ids)
            && ((receipt.result as Request).affected_road_ids as unknown[]).length) {
          for (const cp of this.checkpoints.values()) if (cp.reloadId) cp.retryAllowed = true;
        }
        return receipt.result;
      } catch (err) {
        if (!(err instanceof RpcError)) throw err;
        const data = { ...err.data as Request, operation_id, ...(["E_GAME_STATE", "E_TIMEOUT"].includes(err.code) && { effect: "unknown" }) };
        if (p.backup === "slot" && this.checkpoints.has(operation_id))
          Object.assign(data, { saved: true, checkpoint: { available: true, checkpoint_id: operation_id, reason: null } });
        receipt.error = { code: err.code, message: err.message, data };
        throw new RpcError(err.code, err.message, data);
      } finally {
        if (this.operations.size > 64) this.operations.delete(this.operations.keys().next().value!);
      }
    }
    const cam = this.camera;
    switch (method) {
      case "game.status": {
        const caps = this.capabilities();
        return {
          game_build: gameBuild, mode: "mock", level: this.options.inLevel ? "/Game/Maps/Levels/" + (this.options.map ?? "MapLevel05") : "",
          executable_sha256: this.options.digest, executable_verified: !!this.options.contract,
          contract_hit: !!this.options.contract, contract_features: this.options.contract?.features ?? [],
          contract_levels: this.options.contract?.levels ?? [], level_supported: this.levelSupported,
          coordinate_system: "UE_LEFT_HANDED_Z_UP_METERS", capabilities: caps,
          available_save_slots: this.levelSupported ? 7 - this.slots.size : null,
          allow_write: toolEntries.some(([name, tool]) => tool.write && caps.includes(name)),
        };
      }
      case "camera.set": this.camera = { ...cam, ...p }; return this.camera;
      case "camera.get": return cam;
      case "camera.move": {
        const a = p.frame === "view" ? cam.yaw * Math.PI / 180 : 0;
        const dx = p.dx_m as number, dy = p.dy_m as number;
        cam.location = { x: cam.location.x + dx * Math.cos(a) - dy * Math.sin(a), y: cam.location.y + dx * Math.sin(a) + dy * Math.cos(a), z: cam.location.z + (p.dz_m as number) };
        return cam;
      }
      case "camera.orbit": cam.yaw += p.dyaw_deg as number; cam.pitch = Math.max(-90, Math.min(90, cam.pitch + (p.dpitch_deg as number))); return cam;
      case "camera.zoom": cam.arm_length_m = (p.arm_length_m ?? cam.arm_length_m * (p.factor as number)) as number; return cam;
      case "camera.focus": cam.location = (p.point as Point | undefined) ?? this.location(this.get(p.road_id), p.station_m as number); cam.arm_length_m = (p.arm_length_m ?? cam.arm_length_m) as number; return cam;
      case "view.screenshot": return { path: this.screenshot };
      case "road.list": {
        const b = p.bbox as { min_x: number; max_x: number; min_y: number; max_y: number } | undefined;
        const roads = [...this.roads.values()].filter(r => {
          if (!b) return true;
          const x = r.control_points.map(p => p.x), y = r.control_points.map(p => p.y);
          return Math.min(...x) <= b.max_x && Math.max(...x) >= b.min_x && Math.min(...y) <= b.max_y && Math.max(...y) >= b.min_y;
        });
        return { roads: roads.slice(0, (p.limit as number | undefined) ?? 100).map(r => this.summary(r)) };
      }
      case "vehicle_trial.get":
      case "road.evaluate": {
        if (!this.levelSupported || !this.options.contract?.features.includes(method.replace(".", "_")))
          throw new RpcError("E_GAME_STATE", "当前构建或关卡未开放此评估接口");
        if (method === "vehicle_trial.get") return this.trial.dispatch(method, p.run_id);
        const road = this.get(p.road_id);
        return mockRoadEvaluation(road, this.versions[road.road_id] ?? null);
      }
      case "road.get": {
        const r = this.get(p.road_id);
        const ramp_connections = [...this.roads.values()].flatMap(child => {
          const connections = [];
          if (child.parent === r.road_id && child.connection) connections.push(child.connection);
          if (child.destination?.road_id === r.road_id) connections.push(child.destination.connection);
          return connections.map(connection => ({ ramp_road_id: child.road_id, ...connection }));
        });
        return { ...this.summary(r), ...(r.template_key && { template_key: r.template_key }), sections: r.sections, control_points: r.control_points, links: r.links, width_polys: [], ramp_connections };
      }
      case "road.profile_get": {
        if (!this.levelSupported || !this.options.contract?.features.includes("road_profile_get"))
          throw new RpcError("E_GAME_STATE", "当前构建或关卡未开放纵断面读取");
        const r = this.get(p.road_id);
        const result = { road_id: r.road_id, source: "FCloRoad.Elevations", observed_at_utc: new Date().toISOString(),
          road_version: this.versions[r.road_id] ?? null };
        return { ...result, profile: readProfile(r) };
      }
      case "road.structure_get": {
        if (!this.levelSupported || !this.options.contract?.features.includes("road_structure_get"))
          throw new RpcError("E_GAME_STATE", "当前构建或关卡未开放结构物读取");
        return readStructures(this.get(p.road_id));
      }
      case "road.crossings": {
        if (!this.levelSupported || !this.options.contract?.features.includes("road_crossings"))
          throw new RpcError("E_GAME_STATE", "当前构建或关卡未开放交叉几何读取");
        const roadIds = (p.road_ids as string[] | undefined) ?? [...this.roads.keys()];
        return { crossings: [], unavailable_roads: [...new Set(roadIds)].map(road_id => ({road_id,
          reason: this.roads.has(road_id) ? "mock_native_reference_line_unavailable" : "road_not_found"})),
          footprint_overlap: {polygons: "unavailable", area_m2: "unavailable", reason: "native_road_footprint_and_attribution_unavailable"} };
      }
      case "cross_section.templates": return { templates: mockTemplates };
      case "cross_section.get": {
        if (!this.options.inLevel) throw new RpcError("E_GAME_STATE", "当前没有建造关卡");
        const r = this.get(p.road_id);
        const xs = r.sections[0].xs;
        return { road_id: r.road_id, template_key: r.template_key, lanes: [
          ...xs.left.map((lane, i) => mockActorLane(lane, i + 1)),
          ...xs.right.map((lane, i) => mockActorLane(lane, -i - 1)),
        ] };
      }
      case "terrain.sample": return { points: (p.points as Point[]).map(p => ({ ...p, z: 0 })) };
      case "traffic.verify":
        if (!this.options.contract?.features.includes("traffic_verify"))
          throw new RpcError("E_GAME_STATE", "桥接未适配此构建的原生交通读取");
        (p.road_ids as string[] | undefined)?.forEach(id => this.get(id));
        return { broken_lanes: 0, lane_link_gaps: 0, stuck_vehicles: 0 };
      default: throw new RpcError("E_BAD_PARAMS", "未知方法");
    }
  }
}

