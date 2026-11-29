import { roadEvaluation, trialResult } from "./assessment.js";
import { z } from "zod";

const num = z.number();
const positive = num.positive();
const nonnegative = num.nonnegative();
const id = z.string().min(1).max(128);
const point2 = z.strictObject({ x: num, y: num });
const point = point2.extend({ z: num });
const points = z.array(point).min(2).max(4096);
const lane = z.strictObject({
  id,
  type: id,
  width_m: num,
});
const crossSection = z.union([
  id,
  z.strictObject({ left: z.array(lane), right: z.array(lane) }),
]);
const road = z.strictObject({ road_id: id });
const unavailable = z.strictObject({ status: z.literal("unavailable"), reason: z.string().min(1) });
const roadProfile = road.extend({
  source: z.literal("FCloRoad.Elevations"), observed_at_utc: z.iso.datetime(), road_version: id.nullable(),
  profile: z.discriminatedUnion("status", [unavailable, z.strictObject({
    status: z.literal("available"), use_hermite: z.boolean(),
    points: z.array(z.strictObject({ s_cm: num, z_cm: num, tangent_x_cm: num, tangent_y_cm: num })).min(2),
    curves: z.array(z.strictObject({ s_cm: num, a_cm: num, b: num, c_per_cm: num, d_per_cm2: num })).min(1),
    radius: z.discriminatedUnion("status", [unavailable, z.strictObject({
      status: z.literal("available"),
      points: z.array(z.discriminatedUnion("status", [unavailable.extend({ point_index: z.int().positive() }),
        z.strictObject({ status: z.literal("available"), point_index: z.int().positive(),
          radius_cm: num, min_cm: num.optional(), max_cm: num.optional() })])).min(1),
    })]),
  })]),
});
const missingStructureValue = z.literal("unavailable");
const structureNumber = z.union([num, missingStructureValue]);
const structureSegment = z.strictObject({
  type: z.enum(["subgrade", "bridge", "culvert", "tunnel", "unavailable"]),
  side: z.enum(["left", "right", "whole_road"]),
  native_array: z.enum(["DataRows_Bridge_L", "DataRows_Bridge_R", "DataRows_Subgrade_L", "DataRows_Subgrade_R", "DataRows_Tunnel"]),
  origin: z.enum(["native_auto", "native_manual", "unavailable"]),
  start_m: structureNumber, end_m: structureNumber, center_m: structureNumber.optional(),
  preset_key: z.string().optional(),
  tunnel_type: structureNumber.optional(), door_type: structureNumber.optional(),
});
const roadStructure = road.extend({
  source: z.literal("native"), station_unit: z.literal("m"),
  segments: z.array(structureSegment), unavailable: z.array(z.string()),
});
const crossingSource = z.literal("bridge_geometry");
const measuredSource = z.union([crossingSource, missingStructureValue]);
const crossingRoad = road.extend({
  station_m: num, reference_z_m: structureNumber, station_source: crossingSource, elevation_source: measuredSource,
  elevation_unavailable_reason: id.optional(), structures_unavailable_reason: id.optional(),
  structures: z.union([missingStructureValue, z.array(z.strictObject({
    side: structureSegment.shape.side, type: z.enum(["subgrade", "bridge", "culvert", "tunnel"]), source: z.literal("native"),
  })).min(1)]),
});
const roadCrossings = z.strictObject({
  crossings: z.array(z.strictObject({ point: point2, source: crossingSource, roads: z.tuple([crossingRoad, crossingRoad]),
    elevation_difference_m: structureNumber, elevation_difference_source: measuredSource })),
  unavailable_roads: z.array(road.extend({ reason: id })),
  footprint_overlap: z.strictObject({ polygons: missingStructureValue, area_m2: missingStructureValue, reason: id }),
});
const templateRow = z.strictObject({
  key: z.string(), native_class: z.int(), design_speed_kmh: num, total_width_m: num, section_expr: z.string(),
  TemplateName: z.string(), Standard: z.string(), RoadClass: z.int(), AccessType: z.int(), TypeCode: z.string(),
  DesignSpeed: z.int(), LeftWidth: num, RightWidth: num, TotalWidth: num, WideningType: z.string(),
  SectionExpr: z.string(), Price: num, Unit: z.string(), Description: z.string(), IsBridgeSep: z.boolean(),
  BridgeConfig: z.string(), LeftGuardrailIndex: z.int(), RightGuardrailIndex: z.int(), CenterGuardrailIndex: z.int(),
  BridgeElementKey: z.string(), IsHideUI: z.boolean(),
});
const actorLane = z.strictObject({
  id: z.int(), type: z.int(), width: num, height: num,
  GuardrailParam: z.strictObject({
    IsLaneGuardrail: z.boolean(), Type: z.int(), Index: z.int(), Dir: z.int(), OffsetT: num, SideTag: z.int(), LRTag: z.int(),
  }),
  LaneMarkParam: z.strictObject({
    MarkerType: z.int(), MarkerColor: z.int(), MarkerWidth: num, MarkerOffset: num, MarkerLength: num,
    MarkerSpacing: num, BoundarySideTag: z.int(), BoundaryLRTag: z.int(),
  }),
  GreenBeltParam: z.strictObject({
    bIsGreenBelt: z.boolean(), Key: z.string(), Spacing: num, FrontClearance: num, BackClearance: num, LateralOffset: num,
  }),
});
const dry_run = z.boolean().optional();
const backup = z.enum(["none", "slot"]).optional();
const create = z.strictObject({
  control_points: points, road_class: id, design_speed_kmh: num, cross_section: crossSection,
  elevation_mode: z.enum(["Terrain", "LinearProfile"]).optional(),
  extend_road_id: id.optional(),
});
const diverge = road.extend({
  s_nose_m: num, n_before: z.int(), n_main_after: z.int(),
  n_ramp: z.int(), side: z.enum(["Left", "Right"]).optional(),
  exit_form: z.enum(["Direct", "Parallel"]).optional(), ramp_design_speed_kmh: num,
  ramp_control_points: points,
});
const rampDestination = road.extend({ s_nose_m: num, side: z.enum(["Left", "Right"]) })
  .describe("实验性：指定出口所连接的另一条主线及目的端鼻端里程和侧别。v1.1 尚无两端连接均核实的样本，回执多为 partial；要连到另一条主线时，分别用 road_diverge、road_merge 建出入口，再用 road_connect 接剩余路端");
export type RampDestination = z.infer<typeof rampDestination>;
const camera = z.strictObject({ location: point, yaw: num, pitch: num, arm_length_m: positive, fov: num.gt(0).lt(180) });
const arm = z.strictObject({ arm_length_m: positive.optional() });
const noop = z.strictObject({});
const bbox = z.strictObject({ min_x: num, min_y: num, max_x: num, max_y: num })
  .refine(b => b.min_x <= b.max_x && b.min_y <= b.max_y, "bbox 上下界顺序错误");
const section = z.strictObject({
  s_start_m: nonnegative, s_end_m: nonnegative, xs: z.strictObject({ left: z.array(lane), right: z.array(lane) }),
});
const summary = z.strictObject({
  road_id: id, road_class: id, design_speed_kmh: num, length_m: nonnegative,
  min_lane_count: z.int().nonnegative(), max_lane_count: z.int().nonnegative(),
});
const link = z.strictObject({ from_lane: id, to_lane: id });
const width = z.strictObject({ lane_id: id, s0_m: nonnegative, a: num, b: num, c: num, d: num });
const rampConnection = z.strictObject({
  ramp_road_id: id, native_station_m: num.nullish(), direction: z.enum(["entry", "exit", "unknown"]).optional(),
  m_RoadOut: z.boolean().optional(), outIsSubHead: z.boolean().optional(),
  source: z.enum(["BaseRampObject", "Map_Ramps"]).optional(), station_source: z.enum(["outMainRoadS", "unavailable"]).optional(),
  native_main_id: z.int().optional(), native_ramp_id: z.int().optional(), core_direction: z.enum(["entry", "exit", "unknown"]).optional(),
  core_evidence: z.array(z.strictObject({owner_road_id: z.int(), field: z.enum(["Ramps", "RampIn", "RampOut"]), bAsOut: z.boolean()})).optional(),
});
const roadDetail = summary.extend({
  control_points: points, sections: z.array(section), width_polys: z.array(width), links: z.array(link),
  link_coverage: z.enum(["lane_section_successors", "editor_geometry"]).optional(),
  template_key: id.optional(),
  ramp_connections: z.array(rampConnection).optional(), ramp_core_error: z.string().optional(),
});
const actorSection = road.extend({ template_key: z.string(), lanes: z.array(actorLane) });
const ready = z.strictObject({ dry_run: z.literal(true), ready: z.literal(true) });
const gameMessages = z.array(z.looseObject({ source: z.string(), message: z.string() })).optional();
const checkpoint = z.discriminatedUnion("available", [
  z.strictObject({ available: z.literal(true), checkpoint_id: id, reason: z.null() }),
  z.strictObject({ available: z.literal(false), checkpoint_id: z.null(), reason: id }),
]);
const topology = z.enum(["verified", "mismatch", "unverified"]);
const topologyDifferences = z.array(z.strictObject({
  kind: z.enum(["mismatch", "unavailable"]), field: id, road_id: id.optional(),
  ramp_road_id: id.optional(), detail: z.string(), expected: z.unknown().optional(), observed: z.unknown().optional(),
}));
const writeBase = z.strictObject({
  operation_id: id, effect: z.enum(["applied", "partial", "unknown"]),
  game_messages: gameMessages,
  checkpoint: checkpoint.optional(),
  data: z.strictObject({
    truncated: z.literal(true).optional(),
    dialog_actions: z.array(z.strictObject({
      dialog_action: z.enum(["confirmed", "cancelled", "acknowledged"]),
      text_readback: z.literal("unavailable"),
    })).optional(),
  }).optional(),
});
const versions = z.record(z.string(), id);
export const feedbackItem = z.strictObject({
  feedback_id: id, operation_id: id.nullable(),
  source: z.enum(["show_tip","message_box","tools_warning","tools_error","geo_metric","design_standard_log","fail_info"]),
  phase: z.enum(["preview","submit","post_apply","evaluation"]).nullable(), message: z.string(),
  native_severity: z.string().nullable(), native_type: z.union([z.string(),num]).nullable(), road_id: id.nullable(),
  attribution: z.enum(["operation","road","unattributed"]), road_versions: versions,
  station_start_m: num.nullable(), station_end_m: num.nullable(), value: z.union([num,z.string()]).nullable(),
  raw: z.record(z.string(),z.unknown()), actionable: z.boolean(),
});
const reviewItem = feedbackItem.extend({current_road_versions: versions});
const coverageRow = z.strictObject({road_id:id, road_version:id, phase:z.literal("evaluation"),
  evaluator:id, status:z.enum(["read","unavailable","removed"])});
const receipt = writeBase.extend({ affected_road_ids:z.array(id), feedback:z.array(feedbackItem),
  review_state:z.enum(["pending","not_evaluated","clear"]), evaluation:z.strictObject({
    design_standard_logs:z.record(z.string(),z.array(z.string())), coverage:z.array(coverageRow)
  })
});
const backedUp = receipt.extend({ backup: id.nullable() });
const rampReceipt = backedUp.extend({
  requested_main_road_id: id, requested_direction: z.enum(["entry", "exit"]), ramp_road_id: id,
  affected_road_ids: z.array(id), connection_coverage: z.literal("live_native_objects"),
  observed_connections: z.array(rampConnection.extend({
    main_road_id: id, side: z.enum(["Left", "Right"]).optional(),
  })).optional(),
});
const appliedRamp = rampReceipt.extend({
  effect: z.literal("applied"), connection_status: z.literal("verified"), main_road_id: id, native_station_m: num,
});
const partialRamp = rampReceipt.extend({
  effect: z.literal("partial"), main_road_id: id.optional(), native_station_m: num.optional(),
  connection_status: z.enum(["unverified", "missing", "ambiguous", "different_parent", "side_unverified",
    "direction_unverified", "opposite_direction", "station_unverified", "verified"]),
  readback_error: z.looseObject({ message: z.string() }).optional(),
});
const rampOutput = z.union([ready, appliedRamp, partialRamp]);
const destinationReadback = {
  requested_destination_road_id: id.optional(), native_destination_station_m: num.optional(),
};
const divergeOutput = z.union([ready, appliedRamp.extend(destinationReadback), partialRamp.extend(destinationReadback)]);
const status = z.strictObject({
  product_version: id, game_build: id, level: z.string(), mode: z.string(), capabilities: z.array(id),
  executable_sha256: z.string().regex(/^[a-f0-9]{64}$/).nullable().optional(),
  contract_hit: z.boolean().optional(), contract_features: z.array(id).optional(),
  contract_levels: z.array(id).optional(), level_supported: z.boolean().optional(),
  allow_write: z.boolean(), executable_verified: z.boolean().optional(), coordinate_system: z.literal("UE_LEFT_HANDED_Z_UP_METERS"),
  available_save_slots: z.int().min(0).max(7).nullable(),
});
const define = (method: string, description: string, input: z.ZodType, output: z.ZodType, write = false) =>
  ({ method, description, input, output, write });

export const helloInput = z.strictObject({ protocol_version: z.literal(1) });
export const helloOutput = z.strictObject({
  protocol_version: z.literal(1), operation_prefix: id, bridge_version: id, product_version: id, game_build: id, capabilities: z.array(id),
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

export const designReviewCoverage = z.strictObject({
  context:id, roads:z.array(z.strictObject({road_id:id,road_version:id})), requested_road_ids:z.array(id),
  evaluator:id, phase:z.literal("evaluation"), positive_evidence:z.literal(false),
  native_reads:z.array(z.strictObject({road_id:id,road_version:id.nullable(),tracked_road_version:id.nullable(),
    status:z.enum(["read","unavailable","not_observed"]),design_standard_logs:z.array(z.string()).nullable()})),
  vehicle_passes:z.tuple([]),
  missing_evidence:z.array(z.strictObject({road_id:id.nullable(),kind:z.enum(["no_target_roads",
    "design_standard_log_read","version_bound_native_pass","truncated_feedback","unattributed_feedback"])})),
  truncated:z.boolean(), unattributed:z.array(reviewItem), geometry_facts:z.string().optional(),
});

export const tools = {
  design_review: define("design.review", "交付前审查当前道路版本的游戏原文反馈与证据缺口。issues: [] 不等于通过。要求游戏判定通过时须检查 verdict == \"passed\"，v1.0 仅返回 issues 或 not_evaluated",
    z.strictObject({road_ids:z.array(id).max(1000).optional()}),
    z.strictObject({verdict:z.enum(["issues","not_evaluated"]), issues:z.array(reviewItem),
      accepted_by_caller:z.array(reviewItem.extend({reason:z.string()})), coverage:designReviewCoverage})),
  feedback_ack: define("feedback.ack", "按道路版本记录调用方接受理由，保留游戏原判",
    z.strictObject({feedback_id:id,reason:z.string().min(1).max(4096).regex(/\S/)}),
    z.strictObject({feedback_id:id,reason:z.string(),road_versions:versions})),
  operation_get: define("operation.get", "按操作 ID 查询原写入回执和当前关卡读回。写入超时或断线后使用此查询", z.strictObject({ operation_id: id }),
    z.strictObject({ operation_id: id, method: id,
      receipt: z.union([z.strictObject({ result: z.record(z.string(), z.unknown()) }),
        z.strictObject({ error: z.looseObject({ code: id, message: z.string() }) })]),
      current_readback: z.union([z.strictObject({ result: z.strictObject({
        level: z.string(), world: id, selected_key: z.string().optional(), edit_road_id: z.int().optional(),
        reload_status: z.enum(["verified", "unknown"]).optional(),
        reloaded: z.boolean().optional(), topology: topology.optional(), topology_differences: topologyDifferences.optional(),
        readback_error: z.strictObject({ message: z.string() }).optional(),
        roads: z.array(z.strictObject({ road_id: id, template_key: z.string(), length_m: num, start_m: point2, end_m: point2 })).optional(),
        slots: z.array(z.strictObject({ slot: z.int(), name: z.string() })).optional(),
      }) }), z.strictObject({ error: z.looseObject({ code: id, message: z.string() }) })]),
    })),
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
  road_evaluate: define("road.evaluate", "读取已注册道路的原生规范日志、质量项和工程量，附桥接道路版本、UTC 读取时刻、单位来源和逐项对照粒度。工程量归属尚未核实", road, roadEvaluation),
  vehicle_trial_start: define("vehicle_trial.start", "为当前车辆异步启动原生 NearbyOd 设计验证", noop,
    trialResult.extend(writeBase.shape), true),
  vehicle_trial_get: define("vehicle_trial.get", "按完整运行身份查询当前车辆试验", z.strictObject({ run_id: id.optional() }), trialResult),
  vehicle_trial_abort: define("vehicle_trial.abort", "中止指定世界及车辆的当前运行", z.strictObject({ run_id: id }),
    trialResult.extend(writeBase.shape), true),
  road_get: define("road.get", "读取道路、车道段和连接", road, roadDetail),
  road_profile_get: define("road.profile_get", "读取已同步道路的原生变坡点、切线、分段纵断面系数和单位", road, roadProfile),
  road_profile_set: define("road.profile_set", "通过原生编辑器新增或删除变坡点、修改标高或竖曲线半径。调用前先用 game_save 确认 checkpoint.available，编辑后检查原生读回",
    z.discriminatedUnion("action", [
      road.extend({ action: z.literal("add"), station_m: num, dry_run }),
      road.extend({ action: z.literal("move"), point_index: z.int().positive(), elevation_m: num, dry_run }),
      road.extend({ action: z.literal("remove"), point_index: z.int().positive(), dry_run }),
      road.extend({ action: z.literal("set_radius"), point_index: z.int().positive(), radius_m: nonnegative, dry_run }),
    ]), z.union([ready, backedUp.extend({
      road_id: id, action: z.enum(["add", "move", "remove", "set_radius"]), profile: roadProfile.shape.profile,
      game_messages: gameMessages.unwrap(), readback_error: z.strictObject({ message: z.string() }).optional(),
    })]), true),
  road_structure_get: define("road.structure_get", "读取道路的原生路基、桥梁、涵洞和隧道里程区段及可用的类型信息", road, roadStructure),
  road_crossings: define("road.crossings", "读取指定道路之间或世界范围框内的交点、原生结构物和两条道路的参考线高差",
    z.union([z.strictObject({road_ids:z.array(id).min(2).max(1000)}), z.strictObject({bbox})]), roadCrossings),
  road_structure_set: define("road.structure_set", "通过原生桥隧面板布置桥梁或隧道区段。写入前保存可用检查点并将两个布点位置放入建造视口",
    z.discriminatedUnion("kind", [
      road.extend({ kind: z.literal("bridge"), start_m: nonnegative, end_m: positive, preset_key: id, dry_run }),
      road.extend({ kind: z.literal("tunnel"), start_m: nonnegative, end_m: positive, dry_run }),
    ]), z.union([ready, backedUp.extend({
      road_id: id, structure: roadStructure, added: z.array(structureSegment),
      game_messages: gameMessages.unwrap(), readback_error: z.strictObject({ message: z.string() }).optional(),
    })]), true),
  cross_section_templates: define("cross_section.templates", "列出原生横断面模板", noop, z.strictObject({
    templates: z.array(templateRow),
  })),
  cross_section_get: define("cross_section.get", "读取当前关卡道路对象的横断面模板键和原生车道参数", road,
    actorSection),
  cross_section_select: define("cross_section.select", "选择后续新建道路使用的活动模板", z.strictObject({
    template_key: z.string(), backup, dry_run,
  }), z.union([ready, receipt.extend({
    selected_key: z.string(), previous_key: z.string(), backup: id.nullable(), game_messages: gameMessages.unwrap(),
  })]), true),
  cross_section_apply: define("cross_section.apply", "在原生编辑器校验整路模板，仅确认可独立变更的已建道路。换模板前先调用 game_save 并确认 checkpoint.available 为 true", road.extend({
    template_key: id, backup, dry_run,
  }), z.union([ready, receipt.extend({
    road_id: id, template_key: id, previous_key: z.string(), backup: id.nullable(), road: roadDetail,
    cross_section: actorSection, game_messages: gameMessages.unwrap(),
  })]), true),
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
  road_create: define("road.create", "创建或接续道路", create.extend({ backup, dry_run }),
    z.union([ready, backedUp.extend({ road_id: id })]), true),
  road_diverge: define("road.diverge", "为主线创建出口，按原生连接核对驶出方向。双向主线的 side 为原生侧别，Left 与 Right 的行车方向可能相反；以 m_RoadOut、outIsSubHead 和读回方向为准。分流前先调用 game_save 并确认 checkpoint.available 为 true。目的端预览失败时检查 cleanup_verified；为 false 时按 data.recovery.save_operation_ids 载入检查点", diverge.extend({ backup, dry_run, destination: rampDestination.optional() }), divergeOutput, true),
  road_merge: define("road.merge", "为主线创建入口。首点吸附主线，后续控制点向上游布设，提交后核对驶入方向。合流前先调用 game_save 并确认 checkpoint.available 为 true",
    diverge.omit({ exit_form: true }).extend({ backup, dry_run }), rampOutput, true),
  road_connect: define("road.connect", "精确匹配原生端点连接候选。连接前先调用 game_save 并确认 checkpoint.available 为 true", z.strictObject({
    from_road_id: id, to_road_id: id,
    from_end: z.enum(["head", "tail"]).describe("源道路端点，head 为参考线起点，tail 为终点"),
    to_end: z.enum(["head", "tail"]).describe("目标道路端点，head 为参考线起点，tail 为终点"), dry_run,
  }), z.union([ready, backedUp.extend({
    road_id: id, from_road_id: id, to_road_id: id, affected_road_ids: z.array(id),
    verification: z.enum(["native_records", "native_lane_paths", "native_road_visible"]),
  })]), true),
  road_delete: define("road.delete", "删除道路", road.extend({ backup, dry_run }),
    z.union([ready, backedUp.extend({ ok: z.literal(true) })]), true),
  edit_undo: define("edit.undo", "撤销可完整恢复的最近道路编辑。分流、合流和整路换模板请载入编辑前的检查点", z.strictObject({ backup, dry_run }),
    z.union([ready, backedUp.extend({ operation: id, restored_from: id.optional(), main_road_id: id.optional(),
      ramp_road_id: id.optional(), restoration: z.strictObject({ ramp_removed: z.boolean(), lanes: z.boolean().optional(),
        sections: z.boolean().optional(), geometry: z.boolean().optional(), connections: z.boolean().optional() }).optional(),
      readback_error: z.looseObject({ message: z.string() }).optional() })]), true),
  game_save: define("game.save", "保存到空手动槽，检查 saved 和 checkpoint.available 后再使用检查点", z.strictObject({ name: id.optional(), dry_run }),
    z.union([ready, writeBase.extend({ saved: z.literal(true), name: id.optional(), slot: z.int().min(1).max(7), checkpoint,
      topology_differences: topologyDifferences.optional() })]), true),
  game_reload_checkpoint: define("game.reload_checkpoint", "用本次会话的 checkpoint_id 重载，包括预览清理未核实后的恢复。继续写入前检查 topology 是否为 verified。超时或收到重复重载的 E_GAME_STATE 时用 operation_get 查询重载操作 ID",
    z.strictObject({ save_operation_id: id }), writeBase.extend({
      reloaded: z.literal(true), topology, topology_differences: topologyDifferences, checkpoint_id: id,
      save_operation_id: id, level: id, world: id, previous_world: id,
      previous_editor: id, editor: id, road_ids: z.array(id), slot: z.int().min(1).max(7), name: id,
    }), true),
};

export const toolEntries = Object.entries(tools);
const optionalReadTools = new Set(["design_review", "feedback_ack", "road_evaluate", "road_profile_get", "road_structure_get", "road_crossings", "vehicle_trial_get", "traffic_verify"]);
export const baseToolNames = new Set(toolEntries.filter(([name, spec]) => !spec.write && !optionalReadTools.has(name)).map(([name]) => name));
export const schemas = (schema: z.ZodType) => z.toJSONSchema(schema, { target: "draft-7" });

