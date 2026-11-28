import { RpcError, gameBuild } from "../rpc.js";
import { toolEntries } from "../tools.js";

type Point = { x: number; y: number; z: number };
type Lane = { id: string; type: string; width_m: number };
type CrossSection = { left: Lane[]; right: Lane[] };
type Section = { s_start_m: number; s_end_m: number; xs: CrossSection };
type Link = { from_lane: string; to_lane: string };
type Road = {
  road_id: string; road_class: string; design_speed_kmh: number; length_m: number;
  control_points: Point[]; sections: Section[]; links: Link[];
};
type Request = Record<string, unknown>;
type Rule = { applies: { road_class: string[]; design_speed_kmh: number[] }; id: string };
type Camera = { location: Point; yaw: number; pitch: number; arm_length_m: number; fov: number };

const template = { left: [], right: [1, 2, 3].map(i => ({ id: "L" + i, type: "Driving", width_m: 3.75 })) };
const driveCount = (xs: CrossSection) => [...xs.left, ...xs.right].filter(l => ["Driving", "Auxiliary", "Ramp"].includes(l.type)).length;
const segment = (a: Point, b: Point) => Math.hypot(b.x - a.x, b.y - a.y);
const empty = { violations: [] };

export class MockGame {
  readonly capabilities = toolEntries.map(([name]) => name);
  private camera: Camera = { location: { x: 0, y: 0, z: 0 }, yaw: 0, pitch: -45, arm_length_m: 100, fov: 75 };
  private roads = new Map<string, Road>();
  private history: { operation: string; roads: Map<string, Road> }[] = [];
  private nextId = 1;
  private nextSave = 1;

  constructor(readonly allowWrite: boolean, readonly screenshot: string, private readonly standards: { rules: Rule[] }) {}

  private get(id: unknown) {
    const road = this.roads.get(id as string);
    if (!road) throw new RpcError("E_NOT_FOUND", "道路不存在");
    return road;
  }
  private section(value: unknown): CrossSection {
    if (value === "MOCK_3L") return template;
    if (typeof value !== "object") throw new RpcError("E_NOT_FOUND", "横断面模板不存在");
    const xs = value as CrossSection;
    if (!driveCount(xs)) throw new RpcError("E_BAD_PARAMS", "横断面需要至少一条行车道");
    const ids = [...xs.left, ...xs.right].map(l => l.id);
    if (new Set(ids).size !== ids.length) throw new RpcError("E_BAD_PARAMS", "车道 ID 重复");
    return xs;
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
  private create(params: Request, dry: boolean) {
    const control_points = params.control_points as Point[];
    const length_m = control_points.slice(1).reduce((n, p, i) => n + segment(control_points[i], p), 0);
    if (!Number.isFinite(length_m) || length_m <= 0) throw new RpcError("E_BAD_PARAMS", "道路长度须大于零");
    const sections = [{ s_start_m: 0, s_end_m: length_m, xs: this.section(params.cross_section) }];
    if (dry) return { ...empty, sections };
    this.saveUndo("road_create");
    const road_id = "mock-" + this.nextId++;
    this.roads.set(road_id, {
      road_id, control_points, length_m, sections, links: [],
      road_class: params.road_class as string, design_speed_kmh: params.design_speed_kmh as number,
    });
    return { ...empty, road_id, sections };
  }
  private edit(method: string, params: Request, dry: boolean) {
    const road = this.get(params.road_id);
    const station = (method === "road.diverge" ? params.s_nose_m : params.s_start_m) as number;
    const end = (params.s_end_m ?? road.length_m) as number;
    if (station >= road.length_m || end > road.length_m) throw new RpcError("E_BAD_PARAMS", "里程超出道路");
    const current = road.sections.find(s => s.s_start_m <= station && station < s.s_end_m)!;
    const right = [...current.xs.right];
    const branch = method === "road.diverge";
    let links: Link[] = [];
    if (branch) {
      const count = right.filter(l => ["Driving", "Auxiliary"].includes(l.type)).length;
      if (count !== params.n_before || count !== (params.n_main_after as number) + (params.n_ramp as number)) {
        throw new RpcError("E_BAD_PARAMS", "模拟分流车道数与原路不匹配");
      }
      const removed = right.splice(-(params.n_ramp as number));
      links = removed.map((l, i) => ({ from_lane: l.id, to_lane: "R" + (i + 1) }));
    } else if (method === "road.lane_drop") {
      const index = params.dropped_lane_id === undefined ? right.findLastIndex(l => l.type === "Driving" || l.type === "Auxiliary") : right.findIndex(l => l.id === params.dropped_lane_id);
      if (index < 0 || !["Driving", "Auxiliary"].includes(right[index].type)) throw new RpcError("E_NOT_FOUND", "可缩减车道不存在");
      right.splice(index, 1);
    }
    const xs = method === "road.set_cross_section" ? this.section(params.cross_section) : { ...current.xs, right };
    const sections = [
      ...road.sections.filter(s => s.s_start_m < station).map(s => ({ ...s, s_end_m: Math.min(s.s_end_m, station) })),
      { s_start_m: station, s_end_m: end, xs },
      ...road.sections.filter(s => s.s_end_m > end).map(s => ({ ...s, s_start_m: Math.max(s.s_start_m, end) })),
    ];
    if (dry) return { ...empty, sections, links };
    this.saveUndo(method.replace(".", "_"));
    this.roads.set(road.road_id, { ...road, sections, links });
    if (!branch) return { ...empty, sections, links, road_id: road.road_id };
    const rampPoints = params.ramp_control_points as Point[];
    const rampLength = rampPoints.slice(1).reduce((n, p, i) => n + segment(rampPoints[i], p), 0);
    const ramp_road_id = "mock-" + this.nextId++;
    const ramp_sections = [{
      s_start_m: 0, s_end_m: rampLength,
      xs: { left: [], right: links.map(l => ({ id: l.to_lane, type: "Ramp", width_m: current.xs.right.find(x => x.id === l.from_lane)!.width_m })) },
    }];
    this.roads.set(ramp_road_id, { ...road, road_id: ramp_road_id, control_points: rampPoints, length_m: rampLength, sections: ramp_sections, links: [] });
    return { ...empty, sections, ramp_sections, links, main_road_id: road.road_id, ramp_road_id };
  }

  dispatch(method: string, p: Request): unknown {
    const dry = p.dry_run === true;
    const cam = this.camera;
    switch (method) {
      case "game.status":
        return { game_build: gameBuild, mode: "mock", level: "mock-level", coordinate_system: "UE_LEFT_HANDED_Z_UP_METERS", capabilities: this.capabilities, allow_write: this.allowWrite };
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
        return { ...this.summary(r), sections: r.sections, control_points: r.control_points, links: r.links, width_polys: [] };
      }
      case "standards.get":
        return { rules: this.standards.rules.filter(rule => rule.applies.road_class.includes(p.road_class as string) && rule.applies.design_speed_kmh.includes(p.design_speed_kmh as number)) };
      case "cross_section.templates": return { templates: [{ key: "MOCK_3L", lanes: template.right, total_width_m: template.right.reduce((n, l) => n + l.width_m, 0) }] };
      case "terrain.sample": return { points: (p.points as Point[]).map(p => ({ ...p, z: 0 })) };
      case "traffic.verify": (p.road_ids as string[] | undefined)?.forEach(id => this.get(id)); return { broken_lanes: 0, lane_link_gaps: 0, stuck_vehicles: 0 };
      case "road.validate":
        if (p.operation === "road_create") return this.create(p, true);
        return this.edit(p.operation === "road_diverge" ? "road.diverge" : "road.lane_drop", p, true);
      case "road.create": return this.create(p, dry);
      case "road.diverge": case "road.lane_drop": case "road.set_cross_section": return this.edit(method, p, dry);
      case "road.delete":
        this.get(p.road_id);
        if (!dry) { this.saveUndo("road_delete"); this.roads.delete(p.road_id as string); }
        return { ok: true, dry_run: dry };
      case "edit.undo": {
        const previous = this.history.at(-1);
        if (!previous) throw new RpcError("E_NOT_FOUND", "没有可撤销的桥接操作");
        if (!dry) { this.history.pop(); this.roads = previous.roads; }
        return { operation: previous.operation, dry_run: dry };
      }
      case "game.save": return { name: p.name ?? "Mock_Save_" + (dry ? this.nextSave : this.nextSave++), dry_run: dry };
      default: throw new RpcError("E_BAD_PARAMS", "未知方法");
    }
  }
}

