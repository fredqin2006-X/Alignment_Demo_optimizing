# AlignmentBridge 协议 v1

`alignment-mcp` 使用 MCP stdio。桥接端监听 `\\.\pipe\alignment-bridge-v1`，UTF-8 NDJSON，单行 JSON 最大 4 MiB（换行符不计）。真实管道拒绝远端客户端，DACL 只授权启动游戏的 Windows 用户。桥接每次服务一个连接。断线重连使用 200 ms 起步的指数退避，上限 10 s，已发送的命令不会自动重放。

每帧为 JSON-RPC 2.0 形状。请求使用整数 `id`、`method`、对象 `params` 和 `jsonrpc: "2.0"`。响应保留相同 `id`，附 `result` 或项目定义的字符串错误码对象 `error`。首帧是 `bridge.hello`，请求 `protocol_version: 1`，返回协议版本、桥接版本、游戏构建、可用 MCP 工具名数组 `capabilities`。握手能力反映构建与配置。进入关卡后可由 `game_status.capabilities` 获取当前可用操作。

所有方法的 params 和 result 见 [protocol-schemas.json](protocol-schemas.json)。定义与程序共用，运行 `node src/mcp-server/dist/protocol-schema.js` 可重新导出。MCP 工具输入由同一 schema 校验。`tools/list` 列出 MCP 能处理的 20 个工具。某项操作在当前游戏构建上是否可用，以桥接的能力列表和调用回执为准。

## 单位与参数

- 三维坐标使用 `{x,y,z}`，单位 m，`UE_LEFT_HANDED_Z_UP_METERS`。水平范围用 `{min_x,min_y,max_x,max_y}`。桥接的坐标和航向换算在 `roadkit/coords.hpp`。
- `camera_get`、`camera_set` 读取和设置位姿，`camera_move`、`camera_orbit`、`camera_zoom`、`camera_focus` 分别移动、旋转、缩放和聚焦。镜头位姿给出支点位置、yaw、pitch、臂长和 FOV。俯视 pitch 为负。视角坐标移动以当前 yaw/pitch 为基准。真实游戏可能在后续帧按地表调整支点高度。
- `game_status` 返回当前关卡、模式、构建字符串和可执行文件 SHA-256（`executable_sha256`，读取失败时为 null）。`contract_hit` 表示哈希命中，`executable_verified` 保留同一含义。`contract_features` 和 `contract_levels` 是该构建登记的扩展能力及可写关卡。`level_supported` 表示当前关卡命中。`allow_write` 表示当前配置和关卡至少开放一项写入，具体写入以 `capabilities` 为准。`road_list` 支持按平面范围和条数读取道路摘要。
- `road_get` 返回原生 `template_key` 和 `ramp_connections`。匝道记录来自关卡连接对象，含匝道 ID 和连接里程。 `link_coverage: "lane_section_successors"` 表示原生 OpenDRIVE 车道段后继关系。两幅使用相同全长但不同分段时，在共有里程上合并。
- 原生 OpenDRIVE 等待刷新时，`link_coverage: "editor_geometry"` 采用编辑器几何与游戏道路对象的横断面。此时宽度多项式和后继关系返回空数组。`road_get.width_polys` 表示从原生道路读取的宽度多项式。
- `traffic_verify` 在 `coverage: "native_lane_sections"` 下核对原生 OpenDRIVE 中相邻车道段行车道的前驱和后继。可传入主线、一级公路和匝道的道路 ID。 `local_link_gaps` 表示核对范围内的冲突与缺项，`unavailable_road_ids` 标识无可用快照的请求。
- 支持运行时交通读取的构建上，`runtime.scope: "loaded_world"` 覆盖整个当前关卡。 `stuck_vehicles` 来自原生 `Traffic.DumpStuck` 的卡死三秒以上计数，`runtime.pending_vehicles` 是原生等待生成计数。 `runtime.network` 列出已烘焙的道路前驱、后继和交叉口车道连接，包括引擎生成的连接道路编号。 `missing_driving_lane_references` 统计已列出连接中找不到行车道编号的记录。 `broken_lanes` 和 `lane_link_gaps` 保留为 `null`，分别表示全网断链和车道端点几何缺口尚无完整测量。
- `traffic_verify.lane_routes` 每次可查询最多 32 组 `from` 和 `to`。每个端点使用原生 OpenDRIVE 道路编号 `road_id` 和整数 `od_lane_id`。结果 `runtime.lane_routes` 按请求顺序返回游戏交通图的 A* 路径。`reachable: null` 表示一个或两个端点未在当前交通图中解析，`false` 表示两端存在但寻路未到达。`graph_path` 与端点的图编号允许使用有符号整数。对向道路编号以运行时路网回执为准。
- `cross_section_templates {}` 返回 `{templates: [...]}`。每行对应引擎子系统 `ResourceManage:GetCrossSections()` 返回的一个 `FRSDLElementData`，按原顺序保留重复记录、空键和隐藏行。21 个标量和文本字段沿用游戏字段名，枚举使用整数，文本保留游戏原文。保留原接口的 `key`、`native_class`、`design_speed_kmh`、`total_width_m`、`section_expr`，分别对应 `TypeCode`、`RoadClass`、`DesignSpeed`、`TotalWidth`、`SectionExpr`。模板表达式原样返回。以前读取模板推算字段 `lanes` 的调用方，查询已建道路时改用 `cross_section_get`。
- `cross_section_get {"road_id":"0"}` 使用与 `road_list` 相同的道路编号（`m_RightRoadID`）。返回 `road_id`、道路对象的 `template_key` 和 `lanes`。按本地建造关卡的世界实例查找道路。车道数组按对象内的原顺序包含每个 `FRoadSectionLaneParam`，以 `id/type/width/height` 返回原生 `LaneId/LaneType/LaneWidth/LaneHeight`，包括编号零、负编号和零宽记录。每项附完整的 `GuardrailParam`、`LaneMarkParam` 和 `GreenBeltParam`，字段值使用原生单位，枚举为整数。关卡未就绪或编号有歧义返回 `E_GAME_STATE`，当前世界缺少该道路返回 `E_NOT_FOUND`。
- `terrain_sample` 按输入顺序返回采样点及地面高程。
- `view_screenshot` 自定义宽高成对传入。真实视口上限为 4096×4096，当前截图入口隐藏 UI。MCP 只从已配置截图目录读 PNG，成功时同时返回路径和 MCP image。

## 写入与接入前提

以下六个工具都支持 `dry_run: true`。桥接检查版本契约、`allow_write`、关卡、编辑器状态及请求引用的目标。检查通过时只返回 `{"dry_run":true,"ready":true}`，不提交道路、建立撤销记录或占用存档槽。实际提交时，游戏仍可拒绝该请求。MCP 服务只校验参数格式，游戏决定操作能否生效。

| 工具 | 提交请求及回执 |
|---|---|
| `cross_section_select` | 传 `template_key` 选择后续新建道路的活动模板。确认空槽备份后，桥接在同一世界的空闲编辑器调用 `OnCrossSectionKeyChanged`。下一帧开始读取 `m_CreateParams.SelectedCrossSectionKey`，读到目标值才返回 `selected_key`、`previous_key`、`backup` 和 `game_messages`。调用期间编辑器变忙会中止提交。 |
| `cross_section_apply` | 候选写入。参数为字符串 `road_id`、非空 `template_key` 和可选 `dry_run`。以整条已建道路为目标。预检只返回 `{dry_run:true,ready:true}`。提交先备份，随后复核同一世界的编辑器、选区和同步队列。成功回执含 `road_id`、`template_key`、`previous_key`、`backup`、`game_messages`、与 `road_get` 同结构的 `road` 及与 `cross_section_get` 同结构的 `cross_section`。 |
| `road_create` | 传控制点、等级、设计速度、横断面及可选高程模式。用 `extend_road_id` 指定接续目标。成功返回 `road_id`。 |
| `road_diverge` | 传主线编号、鼻端里程、车道数、匝道设计速度和控制点，可指定侧向与形式。返回主线及匝道编号，桥接读到连接里程时附 `native_station_m`。 |
| `road_delete` | 按 `road_id` 删除，成功返回 `ok: true`。 |
| `edit_undo` | 撤销最近一次可撤销操作，返回 `operation`，如经存档恢复则可附 `restored_from`。 |
| `game_save` | 使用空槽保存，可传 `name`，回执以游戏实际存档名为准，槽号 `slot` 从 1 起算。 |

`backup` 记录写前备份的实际存档名。支持提示捕获的桥接在提交回执中附 `game_messages`，按发生时间排列。新版游戏的可写构建与原生操作仍需按开发计划复验。 [开发计划](MCP-PLAN.md)

整路应用允许空闲编辑器按 ID 临时选路，也允许线形编辑器已选中请求道路。其他活动选区会阻止提交。原生校验可在有连接的道路上运行。确认时只允许已证明在请求范围内的变化，范围拒绝的 `error.data.scope` 记录原生字段、道路 ID 和相关数量。成功要求道路核心、原生 getter 和可见道路对象的模板键一致，且目标同步队列为空。重复应用同一键会在备份后返回当前读回。验证期间，仅主线实测使用的临时构建契约开放此工具。[WP5 回执与范围说明](../evidence/mcp/WP5/REPORT.md)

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
