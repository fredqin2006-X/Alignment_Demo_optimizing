# AlignmentBridge 协议 v1

`alignment-mcp` 使用 MCP stdio。桥接端监听 `\\.\pipe\alignment-bridge-v1`，UTF-8 NDJSON，单行 JSON 最大 4 MiB（换行符不计）。真实管道拒绝远端客户端，DACL 只授权启动游戏的 Windows 用户。桥接每次服务一个连接。断线重连使用 200 ms 起步的指数退避，上限 10 s，已发送的命令不会自动重放。

每帧为 JSON-RPC 2.0 形状。请求使用整数 `id`、`method`、对象 `params` 和 `jsonrpc: "2.0"`。响应保留相同 `id`，附 `result` 或项目定义的字符串错误码对象 `error`。首帧 `bridge.hello` 使用 `protocol_version: 1`，返回产品版本 `product_version`、桥接版本、游戏构建、连接的 `operation_prefix` 与构建及配置能力。产品版本也出现在 MCP `serverInfo.version`、`game_status.product_version` 与安装清单。连接游戏后，`tools/list` 采用当前关卡的 `game_status.capabilities`。

产品版本使用 `X.Y.Z` 或 `X.Y.Z-dev`。开发版可安装并生成制品清单，冻结发布候选和打标签均使用无后缀的版本。

方法的参数和结果使用与程序共用的发布 schema，可运行 `node src/mcp-server/dist/protocol-schema.js` 重新导出。该快照覆盖发布契约启用的工具。当前地图和读写模式决定当次可用的子集。[机器可读 schema](protocol-schemas.json)

## 发布能力矩阵

Steam build 26976905 的 `MapLevel05`（百里坦途）在写入开启且运行时交通读取可用时公开 34 项工具。构建以 EXE SHA-256 命中为准，实际列表以 `game_status.capabilities` 为准。[构建契约](../src/bridge/build-contracts.json)

| 条件 | 工具 |
|---|---|
| 基础能力（14） | `game_status`、`operation_get`、`camera_get`、`camera_set`、`camera_move`、`camera_orbit`、`camera_zoom`、`camera_focus`、`view_screenshot`、`road_list`、`road_get`、`terrain_sample`、`cross_section_templates`、`cross_section_get` |
| 构建契约命中（2） | `design_review`、`feedback_ack`（调用时需支持的关卡） |
| 构建契约命中且交通读取可用（1） | `traffic_verify` |
| 构建、关卡均命中（5） | `road_evaluate`、`road_profile_get`、`road_structure_get`、`road_crossings`、`vehicle_trial_get` |
| 构建、关卡均命中且开启写入（12） | `cross_section_select`、`cross_section_apply`、`road_create`、`road_diverge`（`destination` 为实验性）、`road_merge`、`road_connect`、`road_delete`、`road_profile_set`、`road_structure_set`、`edit_undo`、`game_save`、`game_reload_checkpoint` |

## 单位与参数

`road_structure_get {"road_id":"0"}` 返回该道路线形对象的原生区段，`station_unit` 为 `m`。每行保留原生数组 `native_array`、分侧 `side`、起终里程以及相应的预设或原生类型。隧道行属于全路。桥梁行的原生 `IsCulvert` 为真时返回涵洞类型。专用涵洞数组的分侧和里程仍待实机校准。来源有同一次原生编辑证据时标为 `native_auto` 或 `native_manual`。经本会话检查点重载核实的相同区段保留来源，其他行标为 `unavailable`。缺失数组列入 `unavailable`，单项字段缺失也标为 `unavailable`。

`road_structure_set` 使用 `road_id`、`kind: "bridge" | "tunnel"`、`start_m` 和 `end_m`。桥梁需要原生 `preset_key`。先用 `game_save` 取得可用检查点，再让目标区段完整进入前台游戏视口。`dry_run: true` 检查编辑前提。写入回执包含原生 `structure`、变更行 `added` 和 `affected_road_ids`。游戏可能调整区段端点。实际端点与请求相差超过 1 m 或桥梁预设不符时回报 `partial` 和原生读回。检查点核对原生结构物区段并以 `structures` 报告差异。需要撤销时载入写前检查点。

`road_crossings` 接受 `road_ids` 或 `bbox`。桥接用原生道路边线按横向偏移重建参考线采样，并在相邻采样点之间求平面交点与各自里程。只报告两条路线内部的交点。交点标高由原生纵断面系数计算。`elevation_difference_m` 是结果中第二条道路的标高减第一条，单位 m。交点、里程和计算所得的标高标记为 `bridge_geometry`，直接从区段取出的结构物类型标记为 `native`。缺失数据附 `unavailable` 和原因。坡脚多边形及其道路归属尚未验证，`footprint_overlap` 的多边形和面积均为 `unavailable`。`design_review.coverage.geometry_facts` 提示单独调用此工具。

- 三维坐标使用 `{x,y,z}`，单位 m，`UE_LEFT_HANDED_Z_UP_METERS`。水平范围用 `{min_x,min_y,max_x,max_y}`。桥接的坐标和航向换算在 `roadkit/coords.hpp`。
- `camera_get`、`camera_set` 读取和设置位姿，`camera_move`、`camera_orbit`、`camera_zoom`、`camera_focus` 分别移动、旋转、缩放和聚焦。镜头位姿给出支点位置、yaw、pitch、臂长和 FOV。俯视 pitch 为负。视角坐标移动以当前 yaw/pitch 为基准。真实游戏可能在后续帧按地表调整支点高度。
- `game_status` 返回当前关卡、模式、构建字符串和可执行文件 SHA-256（`executable_sha256`，读取失败时为 null）。`contract_hit` 表示哈希命中，`executable_verified` 保留同一含义。`contract_features` 和 `contract_levels` 是该构建登记的扩展能力及可写关卡。`level_supported` 表示当前关卡命中。`allow_write` 表示当前配置和关卡至少开放一项写入，具体写入以 `capabilities` 为准。`road_list` 支持按平面范围和条数读取道路摘要。
- `road_get` 返回原生 `template_key` 和 `ramp_connections`。匝道记录来自关卡连接对象，含匝道 ID 和连接里程。 `link_coverage: "lane_section_successors"` 表示原生 OpenDRIVE 车道段后继关系。两幅使用相同全长但不同分段时，在共有里程上合并。
- `road_profile_get {"road_id":"0"}` 在编辑器空闲时读 `FCloRoad.Elevations`，返回桥接道路版本 `road_version` 与 `observed_at_utc`。保留原生点、段顺序和 `use_hermite`。点的 `s_cm`、`z_cm` 和 `tangent_x_cm`、`tangent_y_cm` 均为 cm。段按 `Z = a_cm + b·u + c_per_cm·u² + d_per_cm2·u³` 表示，`u` 为相对该段 `s_cm` 的距离（cm），`b` 为无量纲坡比。点列或段系数缺失时，`profile.status` 为 `unavailable`，并附原因。`profile.radius.points` 列出原生中间变坡点的 `point_index`、半径及能读到的原生范围，均以 cm 返回。原生点索引从 0 起，起点、终点之外的中间点从 1 起。无中间点或该点无法独立读取时标记为 `unavailable`。检查点比对点列、切线、段系数和模式，变化报告 `longitudinal_profile`。
- 原生 OpenDRIVE 等待刷新时，`link_coverage: "editor_geometry"` 采用编辑器几何与游戏道路对象的横断面。此时宽度多项式和后继关系返回空数组。`road_get.width_polys` 表示从原生道路读取的宽度多项式。
- `road_profile_set` 每次应用一个变坡点动作。用 `add` 和 `station_m` 在已有纵断面插点。用 `move`、`point_index` 和 `elevation_m` 修改原生中间点标高。用 `remove` 和 `point_index` 删除中间点，用 `set_radius`、`point_index` 和 `radius_m` 调整原生竖曲线半径。写入前用 `game_save` 获取可用检查点，并将目标里程或点置于游戏可用建造视口。原生指针使用整像素，附带的 `profile` 返回实际结果。加点里程或移点标高偏差超过 0.25 m 时返回 `partial`。原生是否接受写入以游戏为准。纵断面操作的 `edit_undo` 预检返回 `E_GAME_STATE`，可恢复写前检查点。
- `traffic_verify` 在 `coverage: "native_lane_sections"` 下核对原生 OpenDRIVE 中相邻车道段行车道的前驱和后继。可传入主线、一级公路和匝道的道路 ID。 `local_link_gaps` 表示核对范围内的冲突与缺项，`unavailable_road_ids` 标识无可用快照的请求。
- 支持运行时交通读取的构建上，`runtime.scope: "loaded_world"` 覆盖整个当前关卡。 `stuck_vehicles` 来自原生 `Traffic.DumpStuck` 的卡死三秒以上计数，`runtime.pending_vehicles` 是原生等待生成计数。 `runtime.network` 列出已烘焙的道路前驱、后继和交叉口车道连接，包括引擎生成的连接道路编号。 `missing_driving_lane_references` 统计已列出连接中找不到行车道编号的记录。 `broken_lanes` 和 `lane_link_gaps` 保留为 `null`，分别表示全网断链和车道端点几何缺口尚无完整测量。
- `traffic_verify.lane_routes` 每次可查询最多 32 组 `from` 和 `to`。每个端点使用原生 OpenDRIVE 道路编号 `road_id` 和整数 `od_lane_id`。结果 `runtime.lane_routes` 按请求顺序返回游戏交通图的 A* 路径。`reachable: null` 表示一个或两个端点未在当前交通图中解析，`false` 表示两端存在但寻路未到达。`graph_path` 与端点的图编号允许使用有符号整数。对向道路编号以运行时路网回执为准。
- `cross_section_templates {}` 返回 `{templates: [...]}`。每行对应引擎子系统 `ResourceManage:GetCrossSections()` 返回的一个 `FRSDLElementData`，按原顺序保留重复记录、空键和隐藏行。21 个标量和文本字段沿用游戏字段名，枚举使用整数，文本保留游戏原文。保留原接口的 `key`、`native_class`、`design_speed_kmh`、`total_width_m`、`section_expr`，分别对应 `TypeCode`、`RoadClass`、`DesignSpeed`、`TotalWidth`、`SectionExpr`。模板表达式原样返回。以前读取模板推算字段 `lanes` 的调用方，查询已建道路时改用 `cross_section_get`。
- `cross_section_get {"road_id":"0"}` 使用与 `road_list` 相同的道路编号（`m_RightRoadID`）。返回 `road_id`、道路对象的 `template_key` 和 `lanes`。按本地建造关卡的世界实例查找道路。车道数组按对象内的原顺序包含每个 `FRoadSectionLaneParam`，以 `id/type/width/height` 返回原生 `LaneId/LaneType/LaneWidth/LaneHeight`，包括编号零、负编号和零宽记录。每项附完整的 `GuardrailParam`、`LaneMarkParam` 和 `GreenBeltParam`，字段值使用原生单位，枚举为整数。关卡未就绪或编号有歧义返回 `E_GAME_STATE`，当前世界缺少该道路返回 `E_NOT_FOUND`。
- `terrain_sample` 按输入顺序返回采样点及地面高程。
- `view_screenshot` 自定义宽高成对传入。真实视口上限为 4096×4096，当前截图入口隐藏 UI。MCP 只从已配置截图目录读 PNG，成功时同时返回路径和 MCP image。

## 写入与接入前提

以下写入工具都支持 `dry_run: true`。桥接检查版本契约、`allow_write`、关卡、编辑器状态及请求引用的目标。检查通过时只返回 `{"dry_run":true,"ready":true}`，不提交道路、建立撤销记录或占用存档槽。实际提交时，游戏仍可拒绝该请求。MCP 服务只校验参数格式，游戏决定操作能否生效。

| 工具 | 提交请求及回执 |
|---|---|
| `cross_section_select` | 传 `template_key` 选择后续新建道路的活动模板。桥接在同一世界的空闲编辑器调用 `OnCrossSectionKeyChanged`。下一帧开始读取 `m_CreateParams.SelectedCrossSectionKey`，读到目标值才返回 `selected_key`、`previous_key`、`backup` 和 `game_messages`。调用期间编辑器变忙会中止提交。 |
| `cross_section_apply` | 传 `road_id` 和 `template_key`，对该道路发起整路换模板。先核对原生选区和目标。原生确认框只有在可证明改动仅涉及目标时才确认；成功回执含 `road`、`cross_section`、前后键、备份与提示。能力由当前构建契约单独开启。 |
| `road_create` | 传控制点、等级、设计速度、横断面及可选高程模式。用 `extend_road_id` 指定接续目标。成功返回 `road_id`。 |
| `road_diverge` | 传主线编号、鼻端里程、车道数、匝道设计速度和控制点，可指定侧向与形式。可选 `destination` 用 `road_id`、`s_nose_m`、`side` 指定另一条目的主线。回执附 `requested_destination_road_id`，读到目的端连接时附 `native_destination_station_m`。**`destination` 为实验性（U17）**：至今 14 次实测（v1.0 涡轮 4 次、v1.1 WP5 7 次、WP8 3 次）没有两端连接均核实的样本，结果为目的端缺失、方向相反或原生拒绝，不作为 v1.1 发布能力。 |
| `road_merge` | 与分流共用原生布点，省略出口形式。核对驶入方向、主线、侧别与原生连接里程后返回 `applied`。两种工具发现新路但未核对完整时返回 `partial`、`connection_status` 与实际读回。入口在当前构建的 MapLevel05 开放。[合流实机与重载信息](../evidence/mcp3/WP5/REPORT.md) |
| `road_connect` | 传 `from_road_id`、`from_end`、`to_road_id`、`to_end`，端点取 `head` 或 `tail`。原生候选必须精确匹配这四项。无匹配候选时错误数据含 `submitted: false` 及 `cleanup_verified`。提交后核对原生连接记录或车道路径，返回连接段 `road_id` 和 `verification`。只读到已写入路段且路径缺失时返回 `effect: "partial"`、`verification: "native_road_visible"`，并保留捕获到的原生告警。 |
| `road_delete` | 按 `road_id` 删除，成功返回 `ok: true`。 |
| `edit_undo` | 撤销最近一次已支持撤销的道路编辑。分流、合流及整路换模板在预检返回 `E_GAME_STATE`，应在编辑前建立检查点。已发生的部分恢复仍报告 `effect: "partial"` 和读回。 |
| `game_save` | 使用空槽保存，可传 `name`，回执给出 `saved`、`slot`、可读到的实际档名和 `checkpoint`。 |

支持 `backup` 的编辑与撤销接受 `"none"` 或 `"slot"`，缺省为 `none`，回执的 `backup` 为 null。`slot` 在变更前使用一个空手动槽，回执记录实际存档名。七槽均满时返回 `E_GAME_STATE`。`road_connect` 的写前恢复依赖独立的 `game_save` 检查点。支持提示捕获的桥接在提交回执中附 `game_messages`，按发生时间排列。[第三阶段开发与实机报告](phase3/DEVELOPMENT-REPORT.md)

整路应用允许空闲编辑器按 ID 临时选路，也允许线形编辑器已选中请求道路。其他活动选区会阻止提交。原生校验可在有连接的道路上运行。确认时只允许已证明在请求范围内的变化，范围拒绝的 `error.data.scope` 记录原生字段、道路 ID 和相关数量。成功要求道路核心、原生 getter 和可见道路对象的模板键一致，且目标同步队列为空。重复应用同一键返回当前读回。[WP2 重载续写实测](../evidence/mcp3/WP2/live/REPORT.md) · [WP3 原生拒绝](../evidence/mcp3/WP3/REPORT.md)

## 原生逐路评估与试验状态

`road_evaluate {road_id}` 使用当前世界的已注册道路解析 RoadID 与 DualID，并返回 `road_version` 和 UTC `observed_at_utc`。设计日志有属性和 getter 两个来源，每个评估来源分别返回读取值或错误。质量项保留原生 `Unit`、`Value`、`Score`，工程量未报告单位时标为 null。各项 `comparison_granularity` 区分 `same_road_ui`、`map_wide_ui_only` 和 `native_read_only`，只声明已取证的对照粒度。未确认单路归属的工程量标为 `unknown`。

`Earthwork.CutVolume` 和 `Earthwork.FillVolume` 的对照粒度与单位来源均标为 `same_road_ui`，单位为 m³。主路和匝道的原生读数均按精度与同路详情核对。[同路对照](../evidence/v1.0/WP3/REPORT.md)

`vehicle_trial_get {}` 只读当前原生试验，传 `run_id` 读取关联运行记录。桥接核对世界、车辆、组件、原生 RunId、RouteId 与 RouteVersion。正式构建的车辆试验启停入口关闭。[发布边界](../probe/V1.0-RECON.md)

`snapshot` 包含原生 Spec、运行状态、结束原因和 Evaluation，`evaluation` 独立记录 GetEvaluation 的结果。原生结论的覆盖范围为该次试验，`coverage.road_version_known` 为 false。首次观察后 120 秒的超时返回 `E_TIMEOUT` 并附可读的原始结果。

活动试验每 500 ms 尝试读取一次。桥接在本次加载期间保留最近 64 个已观察终态。传完整运行身份查询归档时，`observation: historical` 标明结果来源，`building_pawn_active` 描述本次查询时的活动建造角色。结果保留观测时的车辆、世界、原生编号及试验级结论。无参查询只读当前车辆。跨桥接重载、记录淘汰或角色消失前未观察到终态时，历史读回可能不可用。

## 操作查询

每次正式写入（包括 `game_save`）均有 `operation_id`。桥接在握手时分配连接前缀，拼接该连接的十进制 JSON-RPC 请求序号生成 ID。正式写入使用严格递增的非负序号，因此客户端在发送写入前就能确定 ID。干运行只返回就绪回执。

写入确认生效时返回 `effect: "applied"`。已发送写入遇到超时、断线或无法核对的读回时，查看错误的 `data.operation_id` 和 `data.effect: "unknown"`。重连后调用 `operation_get {"operation_id":"…"}`，桥接返回原方法、已保留的 `receipt.result` 或 `receipt.error`，并重新读取当前世界的道路编号、长度、平面端点、模板与编辑选区。原请求涉及手动槽时也读取槽号和存档名。当前读回在 `current_readback.result`，关卡不可读时返回 `current_readback.error`。查询与写入之间可能已经换档或发生其他编辑。

台账在桥接内存中保留最近 64 次正式写入的回执，跨管道连接有效。进程重启、记录淘汰或原请求未到达桥接时，查询返回 `E_NOT_FOUND`。该错误本身不能确定先前写入的效果。MCP 客户端自动重连。调用方用原 ID 显式查询。

## 错误与超时

| 错误码 | 含义 |
|---|---|
| `E_NOT_CONNECTED` | 连接或握手失败 |
| `E_VERSION_MISMATCH` | 原生写操作的游戏构建或可执行文件 SHA-256 不匹配 |
| `E_WRITE_DISABLED` | 道路写入关闭 |
| `E_BAD_PARAMS` | 参数或请求帧无效 |
| `E_NOT_FOUND` | 当前关卡找不到目标 |
| `E_GAME_REJECTED` | 游戏拒绝，`message` 为游戏原文 |
| `E_NOT_APPLIED` | 读回显示操作没有生效，且游戏没有给出提示 |
| `E_TIMEOUT` | 连接、游戏线程或请求处理超时 |
| `E_GAME_STATE` | 当前模式不支持该操作，或桥接未适配该能力 |
| `E_INTERNAL` | 返回格式或桥接内部错误 |

MCP 错误设置 `isError: true`，`structuredContent` 保留桥接的 `code`、`message` 和可选的 `data`。对 `E_GAME_REJECTED`，唯一文本块直接包含最后一条拒绝提示原文，包括空格和换行。来源在 `data.source`，原始标题、类型、确认方式和按时间排列的全部提示随 `data` 透传。桥接因帧长截断时可附 `data.truncated`。其他错误的文本块包含错误对象的 JSON。

`E_NOT_APPLIED` 的消息固定为“游戏未执行该操作，也没有给出提示”，`data` 附操作前后的读回差异。

原生桥接只有在读回证实操作未生效，或原生保存明确返回 false 且存档槽无法读回时，才用同一请求内的提示判定拒绝。`DSTools:Warning` 的非空原文必须与新显示的提示正文逐字节相等。带确认和取消的问句不参与匹配。多条命中时采用最后一条匹配的界面正文，`data.source` 标识显示来源，`data.type` 保留匹配警告的原始类型，`data.messages` 按观察顺序保留界面消息及已匹配的警告。同文警告按先后顺序一对一配对。

选中道路的 `cross_section.apply` 另可识别已定位的三条原生换断面拒绝分支。必须在该目标的原生调用期间观察到新提示，或先观察到该调用发出 `ShowTip` 再读到同文的新提示，并证实同一道路的模板键未变。返回文本直接读取自界面。[原生分支与字符串证据](../evidence/mcp/WP1/static/g1-cross-section/native.tsv)

原生写入成功回执的 `game_messages` 按界面观察顺序列出本请求中新显示的提示，`time` 为单调时钟毫秒数。`show_tip` 保存提示面板显示的原文和 duration，`message_box` 保存可读的正文、标题和按钮状态。单按钮框、一般提示及日志警告均不足以认定游戏拒绝。同步删除弹窗的文本无法读取时，答复记在 data.dialog_actions 内。自动处理弹窗时，`dialog_action` 记录 `acknowledged`、`confirmed` 或 `cancelled`。超过帧长时，成功回执带 `result.data.truncated: true`，错误回执带 `error.data.truncated: true`。错误优先保留主提示原文，历史提示优先保留较新的条目，字符串按 UTF-8 字符边界截取。

MCP 读取与镜头超时 5 s，普通写入超时 30 s。`edit_undo` 的 MCP 超时为 55 s，真实桥接可等待 50 s。真实 Lua 普通派发等待 4.5 s，其他原生写入可等待 24 s。关卡加载期间可能暂时无法响应。客户端请求超时后断开并重新握手。

## MCP 配置

```json
{
  "mcpServers": {
    "alignment": {
      "command": "node",
      "args": ["E:/Codex-bulid/Alignment_Demo_optimizing/src/mcp-server/dist/index.js"],
      "env": {
        "ALIGNMENT_SCREENSHOT_ROOT": "<游戏根目录>/DSGame/Binaries/Win64/ue4ss/Mods/AlignmentBridge/screenshots"
      }
    }
  }
}
```

模拟服务支持 `--pipe` 或 `ALIGNMENT_PIPE`。离线测试为每组测试创建独立管道及截图目录。单独启动模拟服务时，可用 `--allow-write` 开启模拟提交，用 `--unverified-build`、`--outside-level`、`--editor-busy` 模拟接入条件。将模拟进程的 `ALIGNMENT_MOCK_REJECT_METHOD` 或 `ALIGNMENT_MOCK_NOT_APPLIED_METHOD` 设为管道方法名（如 `road.create`），可分别复现带原文的拒绝或无提示未生效。

## 检查点、反馈与审查

`game_status.available_save_slots` 是 0–7 或 null（空槽余量不可读）。保存前取不到快照时，错误发生在写槽前。原生已保存而登记失败时，`saved: true`，`checkpoint.available: false`，并提供 `reason`。显式 `backup: "slot"` 只有得到可恢复检查点才继续目标编辑。会话检查点登记独立于最近 64 条操作回执，读档前核对隔离档、地图、槽与原生存档身份。

`game_reload_checkpoint({save_operation_id})` 接收 `checkpoint_id`。`reloaded: true` 表示原生载入完成，`topology` 分为 `verified`、`mismatch` 和 `unverified`，后两者附差异并阻止续写。核对范围包括道路 ID、模板、几何、断面分段、主匝道关系、方向、里程和车道后继。再次查询 `operation_get` 会复用这套核验。超时应查询原重载操作，结果未知期间禁止重放。一次核实后发生实质道路编辑，或写入进入原生预览，即可有意回到同一检查点。没有新的编辑时重复请求重载返回 `E_GAME_STATE`，`data.reload_operation_id` 指向此前的重载操作。

目的端分流未提交的预览失败保留捕获的原生拒绝原文和 `submitted: false`。`cleanup_verified: true` 表示已核对涉及道路的写前戳记与编辑器清理状态。`cleanup_verified: false` 时，`inconsistent_road_ids` 列出无法核实恢复的涉及道路，`recovery_required: true` 禁止其它写入。错误的 `data.recovery.save_operation_ids` 列出已登记且可再次请求载入的检查点 ID（载入时仍核对槽身份）。选择写前检查点重载，等到 `topology: "verified"` 后才能续写。载入前跳过核心与可见几何一致性检查，载入后仍完整核验。

`road_diverge` 的 `side` 指原生侧别，双向主线两侧实际行车方向可能相反。请求出口的原生关系若读为入口，返回 `connection_status: "opposite_direction"` 与 `effect: "partial"`。

MapLevel05 当前构建的道路写回执保留原有字段，新增 `affected_road_ids`、`feedback`、`review_state` 和 `evaluation`。道路版本为桥接本次游戏会话内的修订标识。每条反馈保留独立 ID、操作归属、来源、时序、游戏原文及原始类型。能从游戏证明时才填写道路、里程、数值和原生等级，其余字段为 null。日志函数名本身不提供等级。原生确认框及确认动作保存在回执中。有操作归属的未知等级界面提示进入待处理。

已生效且有待处理反馈时，工具成功返回，文本首行为「游戏反馈（已生效，待处理）：」，后接道路范围、逐条原文和 JSON。应先读回并修正，再调用 `design_review`。未生效且具备原生拒绝证据时，唯一文本块逐字返回游戏原文。`operation_get` 重查原回执与当前读回。已证实匝道移除但主线恢复不全时，撤销回执保留 `effect: partial`、主线与匝道编号，以及 `restoration` 中实测完成的各项核对结果。

重载后 `road_get.ramp_connections` 可从活动编辑器的 `Map_Ramps` 主路和匝道互证驶入或驶出方向。只读到 ID 和方向时，`native_station_m` 为 null，`station_source` 为 `unavailable`。里程一致性需要两次都读到原生里程。

`design_review({road_ids?})` 每次按当前活动编辑器及请求范围重新读取 `FCloRoad.Logs_DesignStandard`，省略范围时读取本会话经写入确认的道路和连接道路。每条覆盖行记录道路版本、读取状态及原始日志。当前版本的新非空日志产生稳定反馈 ID，重复审查保持该 ID。空数组、读取失败、数值、截断和过期记录均不构成通过，空日志保留仍适用的界面提示。存在待处理项时，错误码为 `E_DESIGN_REVIEW_PENDING`，完整审查位于 `data`，`verdict` 为 `issues`。调用方使用 `feedback_ack({feedback_id,reason})` 在当前版本登记非空理由，随后可从 `accepted_by_caller` 读取。已确认删除或撤销的对象退出其版本的审查。重新连接相同桥接进程与活动编辑器可读回同一账本。

`coverage` 列出请求道路、实际读取到的版本、评估器结果及 `missing_evidence`。迟到且无法归属的观察位于 `coverage.unattributed`。按 G1，缺少逐路绑定的原生正向结论时返回 `not_evaluated`。需要游戏确认通过的调用方必须检查 `verdict == "passed"`，单独的 `issues: []` 表示没有待处理条目。[协议 schema](protocol-schemas.json)
