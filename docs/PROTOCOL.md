# AlignmentBridge 协议 v1

`alignment-mcp` 使用 MCP stdio。桥接端监听 `\\.\pipe\alignment-bridge-v1`，UTF-8 NDJSON，单行 JSON 最大 4 MiB（换行符不计）。真实管道拒绝远端客户端，DACL 只授权启动游戏的 Windows 用户。桥接每次服务一个连接。断线重连使用 200 ms 起步的指数退避，上限 10 s，已发送的命令不会自动重放。

每帧为 JSON-RPC 2.0 形状。请求使用整数 `id`、`method`、对象 `params` 和 `jsonrpc: "2.0"`。响应保留相同 `id`，附 `result` 或项目定义的字符串错误码对象 `error`。首帧是 `bridge.hello`，请求 `protocol_version: 1`，返回协议版本、桥接版本、游戏构建、可用 MCP 工具名数组 `capabilities`。按此数组判断真实服务支持的操作。

所有方法的 params 和 result 见 [protocol-schemas.json](protocol-schemas.json)。定义与程序共用，运行 `node src/mcp-server/dist/protocol-schema.js` 可重新导出。MCP 工具输入由同一 schema 校验。MCP 错误同时填入文本、`structuredContent` 和 `isError: true`。

## 单位与参数

- 三维坐标使用 `{x,y,z}`，单位 m，`UE_LEFT_HANDED_Z_UP_METERS`。水平范围用 `{min_x,min_y,max_x,max_y}`。桥接的坐标和航向换算在 `roadkit/coords.hpp`。
- 镜头位姿给出支点位置、yaw、pitch、臂长和 FOV。俯视 pitch 为负。视角坐标移动以当前 yaw/pitch 为基准。真实游戏可能在后续帧按地表调整支点高度。
- `road_validate` 使用 `operation` 指明 `road_create`、`road_diverge` 或 `road_lane_drop`，其余字段对应该操作。预览可携带不合规的段落，依据 `violations` 判断结果。
- `road_get` 返回原生 `template_key` 和 `ramp_connections`。匝道记录来自关卡连接对象，含匝道 ID 和连接里程。 `link_coverage: "lane_section_successors"` 表示原生 OpenDRIVE 车道段后继关系。两幅使用相同全长但不同分段时，在共有里程上合并。两幅的全长不同则返回原生拒绝。
- 原生 OpenDRIVE 等待刷新时，`link_coverage: "editor_geometry"` 采用编辑器几何与游戏道路对象的横断面。此时宽度多项式和后继关系返回空数组。
- `traffic_verify` 在 `coverage: "native_lane_sections"` 下核对原生 OpenDRIVE 中相邻车道段行车道的前驱和后继。可传入主线、一级公路和匝道的道路 ID。 `local_link_gaps` 表示核对范围内的冲突与缺项，`unavailable_road_ids` 标识无可用快照的请求。
- 已验证构建的 `runtime.scope: "loaded_world"` 覆盖整个当前关卡。 `stuck_vehicles` 来自原生 `Traffic.DumpStuck` 的卡死三秒以上计数，`runtime.pending_vehicles` 是原生等待生成计数。 `runtime.network` 列出已烘焙的道路前驱、后继和交叉口车道连接，包括引擎生成的连接道路编号。 `missing_driving_lane_references` 统计已列出连接中找不到行车道编号的记录。 `broken_lanes` 和 `lane_link_gaps` 保留为 `null`，分别表示全网断链和车道端点几何缺口尚无完整测量。
- `traffic_verify.lane_routes` 每次可查询最多 32 组 `from` 和 `to`。每个端点使用原生 OpenDRIVE 道路编号 `road_id` 和整数 `od_lane_id`。结果 `runtime.lane_routes` 按请求顺序返回游戏交通图的 A* 路径。`reachable: null` 表示一个或两个端点未在当前交通图中解析，`false` 表示两端存在但寻路未到达。`graph_path` 与端点的图编号允许使用有符号整数。对向道路编号以运行时路网回执为准。
- `view_screenshot` 自定义宽高成对传入。真实视口上限为 4096×4096，当前截图入口隐藏 UI。MCP 只从已配置截图目录读 PNG，成功时同时返回路径和 MCP image。

## 原生提交

- 安装默认 `allow_write: false`。原生写入要求版本及运行文件 SHA-256 一致，`game_status.executable_verified` 指示检查结果。经验证的百里坦途关卡支持 `road_create`、`road_diverge`、`road_lane_drop`、`road_set_cross_section`、`road_delete`、`edit_undo` 和 `game_save`。写路前应在游戏道路面板选过模板，游戏保持前台。
- `road_create` 使用模板 key。控制点经过屏幕坐标投影后交给原生工具。默认 `elevation_mode: "Terrain"`，由游戏决定落地高程。 `elevation_mode: "LinearProfile"` 接受两个控制点，以各自的 `z`（米）设置独立直路的起终点设计高程。原生吸附后按实际线形长度复核纵坡上限，提交后读回路面高程。首次存档后可复核原生 OpenDRIVE。已能算出的规范违规会在提交前返回。 `dry_run: true` 提供详细规范与缺项。
- `road_create` 也接受 `extend_road_id`。使用相同等级、设计速度和模板的两个控制点，从独立直路末端接续，采用 `Terrain` 高程模式。起点允许距现有末端最多 5 m。成功回执保留既有道路编号。提交前复核预览的终点、纵坡和受影响道路。接续拒绝时可在错误的 `data.rolled_back` 检查预览恢复结果。已提交的接续可以从写前存档恢复。
- `road_diverge` 使用右侧、单车道、直接式，原生出口保留主线车道数。鼻端依据 `road_id` 与 `s_nose_m` 计算，终点来自 `ramp_control_points` 的末点。原生返回实际连接里程。
- `road_set_cross_section` 要求 `s_start_m: 0` 和同等级、同速度的游戏模板。可省略 `s_end_m`，传入时须对应目标道路全长。独立道路使用 `transition: {}`。
- 当 120 km/h 整体式双向六车道之间已有原生端点连接，选下游道路并指定 `cross_section: "EXPWY_4L_26m"`，`transition` 中填写 `connector_road_id`。系统用原生连接段生成双向 S 形渐变，按实测连接段长度校核 `LD-TAPER`。
- `road_lane_drop` 带 `connector_road_id` 时，使用 120 km/h 单向三车道模板 `EXPWY_3L_SR_34.5m_120` 的上游道路编号作为 `road_id`。`s_start_m` 是上游道路末端里程，亦即连接段的起点，`dropped_lane_id` 缺省为 `"-3"`。游戏将连接段的外侧车道渐变收窄，并将下游模板切换至 `EXPWY_2L_SR`。无连接段的任意里程请求可通过 `dry_run: true` 规划。
- 两种原生渐变都采用 S 形。传入 `taper_length_m` 时，该值须与连接段长度相符。`road_id`、`sections` 对应下游道路，`width_polys` 使用 `connector_road_id` 的局部里程。`game_save` 后可从连接段的 `road_get` 复核原生多项式。
- `road_lane_drop` 带 `split_existing: true` 时，在指定里程分段并缩减独立单向直路，支持 120 km/h 的 `EXPWY_3L_SR_34.5m_120` 和单一直线纵断面。输入 `road_id` 选择原路，`s_start_m` 指定原路内的减道起点。`taper_length_m` 缺省为外侧车道在 S 形渐变下的最小长度，回执 `sections` 及 `width_polys` 的里程沿原路累计。写入后 `road_id` 保留原路编号，另有 `connector_road_id` 与 `downstream_road_id`。原生写入需要两个空手动槽位，`backup` 为写前档，`saved_as` 为经游戏自动重载核对的结果档。
- `road_delete` 删除独立道路，带前后连接、匝道、交叉口、分幅连接的道路被拒绝。支持 `dry_run` 检查。实际操作沿用原生线形编辑和删除确认回调。
- `edit_undo` 可撤销当前关卡最近一次独立道路自动建路、全长横断面替换、原生连接段渐变或右侧出口。目标道路须匹配提交后的状态，原生渐变核对三段道路。匝道撤销限原本无匝道的主线，需两个空槽保存撤销前后，随后自动重载并核对，回执的 `restored_from` 是重载档名。独立道路删除后的恢复与跨会话恢复可使用写前存档。
- 成功写路返回 `standard_reference: "demo_game"` 与 `backup`。标记表示采用游戏原生提交条件。空槽原生保存使用游戏生成的名称，`game_save` 返回实际名称和从 1 起算的槽号。

## 错误与超时

| 错误码 | 含义 |
|---|---|
| `E_NOT_CONNECTED` | 连接或握手失败 |
| `E_VERSION_MISMATCH` | 原生写操作的游戏构建或可执行文件 SHA-256 不匹配 |
| `E_WRITE_DISABLED` | 道路写入关闭 |
| `E_BAD_PARAMS` | 参数或请求帧无效 |
| `E_NOT_FOUND` | 当前关卡找不到目标 |
| `E_STANDARD_VIOLATION` | 写操作被适用规范拒绝。预览在结果中返回违规明细 |
| `E_NATIVE_REJECTED` | 原生数据或原生调用不满足适配条件 |
| `E_TIMEOUT` | 连接、游戏线程或请求处理超时 |
| `E_GAME_STATE` | 当前模式不支持该操作，或真实桥接本版尚未通过该能力验证 |
| `E_INTERNAL` | 返回格式或桥接内部错误 |

MCP 读取与镜头超时 5 s，规划和普通写入超时 30 s。`road_lane_drop` 和 `edit_undo` 的 MCP 超时为 55 s，真实桥接可等待 50 s。真实 Lua 普通派发等待 4.5 s，其他原生写入可等待 24 s。关卡加载期间可能暂时无法响应。客户端请求超时后断开并重新握手。

## MCP 配置

```json
{
  "mcpServers": {
    "alignment": {
      "command": "node",
      "args": ["E:/Codex-bulid/Alignment_Demo_optimizing/src/mcp-server/dist/index.js"],
      "env": {
        "ALIGNMENT_SCREENSHOT_ROOT": "E:/Codex-bulid/Alignment_Demo_optimizing/build/p0-game/DSGame/Binaries/Win64/ue4ss/Mods/AlignmentBridge/screenshots"
      }
    }
  }
}
```

模拟服务支持 `--pipe` 或 `ALIGNMENT_PIPE`。真实桥接固定使用 v1 管道。
