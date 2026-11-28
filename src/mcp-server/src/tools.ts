import { z } from "zod";

const num = z.number();
const positive = num.positive();
const nonnegative = num.nonnegative();
const id = z.string().trim().min(1).max(128);
const point2 = z.strictObject({ x: num, y: num });
const point = point2.extend({ z: num });
const points = z.array(point).min(2).max(4096);
const roadClass = z.enum(["Expressway", "Class1"]);
const shape = z.enum(["Linear", "SCurve"]);
const speed = z.union([z.literal(120), z.literal(100), z.literal(80), z.literal(60)]);
const lane = z.strictObject({
  id,
  type: z.enum(["Driving", "Auxiliary", "Ramp", "HardShoulder", "SoftShoulder", "Median", "Curb"]),
  width_m: positive,
});
const observedLane = lane.extend({ width_m: nonnegative });
const crossSection = z.union([
  id,
  z.strictObject({ left: z.array(lane).max(32), right: z.array(lane).max(32) }),
]);
const road = z.strictObject({ road_id: id });
const dry_run = z.boolean().optional();
const create = z.strictObject({
  control_points: points, road_class: roadClass, design_speed_kmh: speed, cross_section: crossSection,
  elevation_mode: z.enum(["Terrain", "LinearProfile"]).optional(),
  extend_road_id: id.optional(),
});
const diverge = road.extend({
  s_nose_m: positive, n_before: z.int().min(2).max(32), n_main_after: z.int().min(1).max(31),
  n_ramp: z.int().min(1).max(31), side: z.enum(["Left", "Right"]).optional(),
  exit_form: z.enum(["Direct", "Parallel"]).optional(), ramp_design_speed_kmh: positive,
  ramp_control_points: points,
});
const drop = road.extend({
  s_start_m: nonnegative, dropped_lane_id: id.optional(), shape: shape.optional(), taper_length_m: positive.optional(),
});
const camera = z.strictObject({ location: point, yaw: num, pitch: num, arm_length_m: positive, fov: num.gt(0).lt(180) });
const arm = z.strictObject({ arm_length_m: positive.optional() });
const noop = z.strictObject({});
const bbox = z.strictObject({ min_x: num, min_y: num, max_x: num, max_y: num })
  .refine(b => b.min_x <= b.max_x && b.min_y <= b.max_y, "bbox 上下界顺序错误");
const transition = z.strictObject({
  shape: shape.optional(), taper_length_m: positive.optional(), connector_road_id: z.string().regex(/^\d{1,10}$/).optional(),
});
const violation = z.strictObject({
  rule_id: id, clause: z.string(), message: z.string(),
  limit: num.nullable(), actual: num.nullable(), verified: z.boolean(),
});
const section = z.strictObject({
  s_start_m: nonnegative, s_end_m: positive, xs: z.strictObject({ left: z.array(observedLane), right: z.array(observedLane) }),
});
const summary = z.strictObject({
  road_id: id, road_class: roadClass, design_speed_kmh: num, length_m: nonnegative,
  min_lane_count: z.int().nonnegative(), max_lane_count: z.int().nonnegative(),
});
const link = z.strictObject({ from_lane: id, to_lane: id });
const width = z.strictObject({ lane_id: id, s0_m: nonnegative, a: num, b: num, c: num, d: num });
const plan = z.strictObject({
  violations: z.array(violation), sections: z.array(section).optional(),
  ramp_sections: z.array(section).optional(), links: z.array(link).optional(),
  width_polys: z.array(width).optional(), warnings: z.array(z.string()).optional(),
});
const resultPlan = plan.extend({ road_id: id.optional(), main_road_id: id.optional(), ramp_road_id: id.optional(),
  connector_road_id: id.optional(), native_taper_length_m: positive.optional(), backup: id.optional(),
  downstream_road_id: id.optional(), saved_as: id.optional(),
  standard_reference: z.literal("demo_game").optional(), native_station_m: nonnegative.optional() });
const status = z.strictObject({
  game_build: id, level: z.string(), mode: z.string(), capabilities: z.array(id),
  allow_write: z.boolean(), executable_verified: z.boolean().optional(), coordinate_system: z.literal("UE_LEFT_HANDED_Z_UP_METERS"),
});
const define = (method: string, description: string, input: z.ZodType, output: z.ZodType, write = false) =>
  ({ method, description, input, output, write });

export const helloInput = z.strictObject({ protocol_version: z.literal(1) });
export const helloOutput = z.strictObject({
  protocol_version: z.literal(1), bridge_version: id, game_build: id, capabilities: z.array(id),
});
const bakedRoadLink = z.strictObject({
  element_type: z.enum(["road", "junction"]), element_id: id,
  contact: z.enum(["start", "end", "unspecified"]),
});
const laneRouteEndpoint = z.strictObject({
  road_id: z.string().regex(/^\d{1,10}$/),
  od_lane_id: z.int().min(-2147483648).max(2147483647),
});
const laneRoute = z.strictObject({ from: laneRouteEndpoint, to: laneRouteEndpoint });

export const tools = {
  game_status: define("game.status", "读取游戏版本、关卡和桥接能力", noop, status),
  camera_get: define("camera.get", "读取镜头位姿", noop, camera),
  camera_set: define("camera.set", "设置镜头位姿", camera.partial(), camera),
  camera_move: define("camera.move", "移动镜头", z.strictObject({ dx_m: num, dy_m: num, dz_m: num, frame: z.enum(["world", "view"]) }), camera),
  camera_orbit: define("camera.orbit", "旋转镜头", z.strictObject({ dyaw_deg: num, dpitch_deg: num }), camera),
  camera_zoom: define("camera.zoom", "改变镜头臂长", z.union([z.strictObject({ arm_length_m: positive }), z.strictObject({ factor: positive })]), camera),
  camera_focus: define("camera.focus", "聚焦到世界坐标或道路里程", z.union([arm.extend({ point }), arm.extend({ road_id: id, station_m: nonnegative })]), camera),
  view_screenshot: define("view.screenshot", "获取游戏视口 PNG", z.strictObject({
    width: z.int().min(1).max(8192).optional(), height: z.int().min(1).max(8192).optional(), hide_ui: z.boolean().optional(),
  }), z.strictObject({ path: z.string().min(1) })),
  road_list: define("road.list", "列出道路摘要", z.strictObject({ bbox: bbox.optional(), limit: z.int().min(1).max(1000).optional() }), z.strictObject({ roads: z.array(summary) })),
  road_get: define("road.get", "读取道路、车道段和连接", road, summary.extend({
    control_points: points, sections: z.array(section), width_polys: z.array(width), links: z.array(link),
    link_coverage: z.enum(["lane_section_successors", "editor_geometry"]).optional(),
    template_key: id.optional(),
    ramp_connections: z.array(z.strictObject({ ramp_road_id: id, native_station_m: nonnegative })).optional(),
  })),
  standards_get: define("standards.get", "查询适用的规范条文", z.strictObject({ road_class: roadClass, design_speed_kmh: speed }), z.strictObject({
    rules: z.array(z.looseObject({ id, source: id, clause: z.string(), verified: z.boolean() })),
  })),
  cross_section_templates: define("cross_section.templates", "列出原生横断面模板", noop, z.strictObject({
    templates: z.array(z.strictObject({ key: id, lanes: z.array(lane), total_width_m: nonnegative,
      native_class: z.int().optional(), design_speed_kmh: nonnegative.optional(), section_expr: z.string().optional() })),
  })),
  terrain_sample: define("terrain.sample", "读取地表高程", z.strictObject({ points: z.array(point2).min(1).max(4096) }), z.strictObject({ points: z.array(point) })),
  traffic_verify: define("traffic.verify", "检查原生车道段与运行时交通", z.strictObject({
    road_ids: z.array(id).max(1000).optional(), lane_routes: z.array(laneRoute).max(32).optional(),
  }), z.strictObject({
    broken_lanes: z.int().nonnegative().nullable(), lane_link_gaps: z.int().nonnegative().nullable(), stuck_vehicles: z.int().nonnegative().nullable(),
    coverage: z.literal("native_lane_sections").optional(),
    checked_successors: z.int().nonnegative().optional(),
    local_link_gaps: z.int().nonnegative().nullable().optional(),
    roads: z.array(z.strictObject({ road_id: id, checked_successors: z.int().nonnegative(),
      local_link_gaps: z.int().nonnegative() })).optional(),
    unavailable_road_ids: z.array(id).optional(),
    runtime: z.strictObject({
      scope: z.literal("loaded_world"),
      pending_vehicles: z.int().nonnegative().optional(),
      stuck_threshold_s: z.literal(3).optional(),
      lane_routes: z.array(laneRoute.extend({
        from_graph_lane: z.int().nullable(), to_graph_lane: z.int().nullable(),
        reachable: z.boolean().nullable(), graph_path: z.array(z.int()),
      })).optional(),
      network: z.strictObject({
        roads: z.array(z.strictObject({
          road_id: id, length_m: nonnegative, driving_lane_ids: z.array(z.int()),
          predecessor: bakedRoadLink.optional(), successor: bakedRoadLink.optional(),
        })),
        junction_count: z.int().nonnegative(),
        junction_links: z.array(z.strictObject({
          junction_id: id, from_road_id: id, to_road_id: id, from_lane_id: z.int(), to_lane_id: z.int(),
        })),
        missing_driving_lane_references: z.int().nonnegative(),
      }).optional(),
    }).optional(),
  })),
  road_validate: define("road.validate", "仅规划及校验道路参数", z.discriminatedUnion("operation", [
    create.extend({ operation: z.literal("road_create"), dry_run }),
    diverge.extend({ operation: z.literal("road_diverge"), dry_run }),
    drop.extend({ operation: z.literal("road_lane_drop"), dry_run }),
  ]), plan),
  road_create: define("road.create", "创建道路", create.extend({ dry_run }), resultPlan, true),
  road_diverge: define("road.diverge", "创建直接分流", diverge.extend({ dry_run }), resultPlan, true),
  road_lane_drop: define("road.lane_drop", "缩减车道", drop.extend({
    connector_road_id: z.string().regex(/^\d{1,10}$/).optional(), split_existing: z.boolean().optional(), dry_run,
  }), resultPlan, true),
  road_set_cross_section: define("road.set_cross_section", "按里程编辑横断面", road.extend({
    s_start_m: nonnegative, s_end_m: positive.optional(), cross_section: crossSection, transition, dry_run,
  }).refine(p => p.s_end_m === undefined || p.s_end_m > p.s_start_m, "结束里程必须大于起始里程"), resultPlan, true),
  road_delete: define("road.delete", "删除独立道路", road.extend({ dry_run }), z.strictObject({ ok: z.boolean(), dry_run, backup: id.optional() }), true),
  edit_undo: define("edit.undo", "撤销最近的原生自动建路、横断面编辑或右侧出口", z.strictObject({ dry_run }),
    z.strictObject({ operation: id, dry_run, backup: id.optional(), restored_from: id.optional() }), true),
  game_save: define("game.save", "创建原生存档", z.strictObject({ name: id.optional(), dry_run }), z.strictObject({ name: id, dry_run, slot: z.int().positive().optional() }), true),
};

export const toolEntries = Object.entries(tools);
export const schemas = (schema: z.ZodType) => z.toJSONSchema(schema, { target: "draft-7" });

