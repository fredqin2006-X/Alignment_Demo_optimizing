import { randomUUID } from "node:crypto";
import { RpcError, gameBuild } from "../rpc.js";
import { toolEntries } from "../tools.js";

type Point = { x: number; y: number; z: number };
type Lane = { id: string; type: string; width_m: number };
type CrossSection = { left: Lane[]; right: Lane[] };
type Section = { s_start_m: number; s_end_m: number; xs: CrossSection };
type Link = { from_lane: string; to_lane: string };
type Road = {
  parent?: string;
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
type Options = {
  digest: string;
  contract?: { features: string[]; levels: string[] };
  inLevel: boolean;
  editorBusy: boolean;
  rejectMethod?: string;
  notAppliedMethod?: string;
  incompleteReload?: boolean;
};

export class MockGame {
  private get levelSupported() {
    return this.options.inLevel && !!this.options.contract?.levels.includes("MapLevel05");
  }
  capabilities(checkLevel = true) {
    const contract = this.options.contract;
    return toolEntries.filter(([name, tool]) => {
      if (tool.method === "traffic.verify") return contract?.features.includes(name);
      if (!tool.write) return true;
      return this.allowWrite && contract?.features.includes(name) && contract.levels.length > 0 &&
        (!checkLevel || this.levelSupported);
    }).map(([name]) => name);
  }
  private camera: Camera = { location: { x: 0, y: 0, z: 0 }, yaw: 0, pitch: -45, arm_length_m: 100, fov: 75 };
  private roads = new Map<string, Road>();
  private history: { operation: string; roads: Map<string, Road> }[] = [];
  private nextId = 1;
  private nextSave = 1;
  private selectedKey = "";
  private slots: string[] = [];
  private editor = 1;
  private lastReload?: { id: string; roads: Map<string, Road> };
  private slotTokens = new Map<number, string>();
  private operations = new Map<string, { method: string; includeSlots: boolean; receipt: Request;
    checkpoint?: { roads: Map<string, Road>; slot: number; token: string; key: string; nextId: number; reloadId?: string } }>();

  constructor(readonly allowWrite: boolean, readonly screenshot: string, private readonly options: Options) {}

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
    if (!this.levelSupported || this.options.editorBusy) throw new RpcError("E_GAME_STATE", "关卡或编辑器未就绪");
    if (p.road_id !== undefined) this.get(p.road_id);
    if (p.extend_road_id !== undefined) this.get(p.extend_road_id);
    if (method === "road.create") this.section(p.cross_section);
    if ((method === "cross_section.select" || method === "cross_section.apply") && !mockTemplates.some(row => row.key === p.template_key)) {
      throw new RpcError("E_NOT_FOUND", "未找到请求的原生横断面模板");
    }
    if (method === "edit.undo" && !this.history.length) throw new RpcError("E_NOT_FOUND", "没有可撤销的操作");
    const needsSlot = method === "game.save" || p.backup === "slot";
    if (needsSlot && this.slots.length >= 7) throw new RpcError("E_GAME_STATE", "原生写入所需的空存档槽不足");
    if (p.dry_run === true) return { dry_run: true, ready: true };
    const backup = p.backup === "slot" ? "Mock_Backup_" + (this.slots.length + 1) : null;
    if (backup) this.slots.push(backup);
    if (method === this.options.rejectMethod) {
      const message = "  道路“出口”无法连接。\n请重新选择位置！  ";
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
    switch (method) {
      case "cross_section.select": {
        const previous_key = this.selectedKey;
        this.selectedKey = p.template_key as string;
        return { selected_key: this.selectedKey, previous_key, backup, game_messages: [] };
      }
      case "cross_section.apply": {
        const road = this.get(p.road_id);
        const previous_key = road.template_key, template_key = p.template_key as string;
        if (previous_key !== template_key) {
          if (road.parent || [...this.roads.values()].some(r => r.parent === road.road_id))
            throw new RpcError("E_GAME_STATE", "确认已取消，无法证明变更仅影响目标道路", { backup });
          const xs = this.section(template_key);
          this.roads.set(road.road_id, { ...road, template_key, sections: road.sections.map(s => ({ ...s, xs })) });
          this.history = [];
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
      case "road.diverge": {
        const main = this.get(p.road_id);
        this.saveUndo("road_diverge");
        const ramp_road_id = this.addRoad(p.ramp_control_points as Point[], main.road_class, p.ramp_design_speed_kmh as number, template);
        this.get(ramp_road_id).parent = main.road_id;
        return { backup, main_road_id: main.road_id, ramp_road_id, native_station_m: p.s_nose_m, game_messages: [] };
      }
      case "road.delete":
        this.saveUndo("road_delete");
        this.roads.delete(p.road_id as string);
        return { ok: true, backup, game_messages: [] };
      case "edit.undo": {
        const previous = this.history.pop()!;
        this.roads = previous.roads;
        return { operation: previous.operation, backup, game_messages: [] };
      }
      case "game.save": {
        const name = p.name as string ?? "Mock_Save_" + this.nextSave++;
        this.slots.push(name);
        if (operationId && this.options.contract.features.includes("game_reload_checkpoint")) {
          const token = randomUUID(), slot = this.slots.length;
          this.slotTokens.set(slot, token);
          this.operations.get(operationId)!.checkpoint = { roads: structuredClone(this.roads), slot, token,
            nextId: this.nextId, key: this.selectedKey };
        }
        return { name, slot: this.slots.length, game_messages: [] };
      }
      case "game.reload_checkpoint": {
        const save = this.operations.get(p.save_operation_id as string), cp = save?.checkpoint;
        if (!cp || !save?.receipt.result || save.method !== "game.save") throw new RpcError("E_NOT_FOUND", "没有可核对的保存回执");
        if (cp.reloadId) throw new RpcError("E_BAD_PARAMS", "请查询原重载回执", { reload_operation_id: cp.reloadId });
        if (this.slotTokens.get(cp.slot) !== cp.token) throw new RpcError("E_GAME_STATE", "原保存槽已变化");
        cp.reloadId = operationId;
        const previous_editor = String(this.editor++);
        this.roads = structuredClone(cp.roads);
        this.history = [];
        this.nextId = cp.nextId;
        this.selectedKey = cp.key;
        this.lastReload = undefined;
        if (this.options.incompleteReload) throw new RpcError("E_TIMEOUT", "未完成重载读回", { load_attempted: true });
        this.lastReload = { id: operationId!, roads: cp.roads };
        return { reloaded: true, save_operation_id: p.save_operation_id, level: "/Game/Maps/Levels/MapLevel05",
          previous_world: "mock", world: "mock", previous_editor, editor: String(this.editor),
          road_ids: [...this.roads.keys()], slot: cp.slot, name: this.slots[cp.slot - 1] };
      }
      default: throw new RpcError("E_BAD_PARAMS", "未知写入方法");
    }
  }

  dispatch(method: string, p: Request, operationId?: string): unknown {
    if (method === "operation.get") {
      const op = this.operations.get(p.operation_id as string);
      if (!op) throw new RpcError("E_NOT_FOUND", "本次游戏会话中没有此操作回执");
      if (!this.options.inLevel) return { operation_id: p.operation_id, method: op.method, receipt: op.receipt,
        current_readback: { error: { code: "E_GAME_STATE", message: "当前没有自由建造关卡" } } };
      const roads = [...this.roads.values()].map(({ road_id, template_key, length_m, control_points }) => {
        const first = control_points[0], last = control_points.at(-1)!;
        return { road_id, template_key, length_m, start_m: { x: first.x, y: first.y }, end_m: { x: last.x, y: last.y } };
      });
      const result = { level: "/Game/Maps/Levels/MapLevel05", world: "mock", selected_key: this.selectedKey,
        edit_road_id: -1, roads, ...(op.method === "game.reload_checkpoint" && {
          reload_status: this.lastReload && this.lastReload.id === p.operation_id &&
            JSON.stringify([...this.lastReload.roads]) === JSON.stringify([...this.roads]) ? "verified" : "unknown",
        }), ...(op.includeSlots && { slots: this.slots.map((name, i) => ({ slot: i + 1, name })) }) };
      return { operation_id: p.operation_id, method: op.method, receipt: op.receipt, current_readback: { result } };
    }
    if (writes.has(method)) {
      if (p.dry_run) return this.write(method, p);
      const operation_id = operationId ?? "op-" + randomUUID();
      if (this.operations.has(operation_id)) throw new RpcError("E_BAD_PARAMS", "写入序号已使用");
      const receipt: Request = {};
      this.operations.set(operation_id, { method, receipt, includeSlots: method === "game.save" || method === "game.reload_checkpoint" || p.backup === "slot" });
      try {
        receipt.result = { ...this.write(method, p, operation_id), operation_id, effect: "applied" };
        return receipt.result;
      } catch (err) {
        if (!(err instanceof RpcError)) throw err;
        const data = { ...err.data as Request, operation_id, ...(["E_GAME_STATE", "E_TIMEOUT"].includes(err.code) && { effect: "unknown" }) };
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
          game_build: gameBuild, mode: "mock", level: this.options.inLevel ? "/Game/Maps/Levels/MapLevel05" : "",
          executable_sha256: this.options.digest, executable_verified: !!this.options.contract,
          contract_hit: !!this.options.contract, contract_features: this.options.contract?.features ?? [],
          contract_levels: this.options.contract?.levels ?? [], level_supported: this.levelSupported,
          coordinate_system: "UE_LEFT_HANDED_Z_UP_METERS", capabilities: caps,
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
      case "road.get": {
        const r = this.get(p.road_id);
        return { ...this.summary(r), ...(r.template_key && { template_key: r.template_key }), sections: r.sections, control_points: r.control_points, links: r.links, width_polys: [] };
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

