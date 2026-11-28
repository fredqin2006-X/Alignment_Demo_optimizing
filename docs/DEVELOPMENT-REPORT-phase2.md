# ALIGNMENT Demo 第二阶段开发与验收报告（草案）

2026-11-28，Steam 构建的 Shipping EXE SHA-256 为 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`。在「百里坦途」自由建造关卡 `MapLevel05`，五项原生操作均有成功提交回执，覆盖保存到空槽、创建道路、生成匝道、删除道路、撤销一次建路。原生模板选择也有独立的提交和读回。不同轮次合计覆盖当前协议的 20 个工具。最终集成版本的连续场景由 WP7 单独验收。[EXE 指纹](../evidence/mcp/WP6/exe.txt) · [构建与关卡](../evidence/mcp/WP3/live-reads.jsonl#L1) · [工具定义](protocol-schemas.json)

**三种真实游戏拒绝的验收未达成，已证实 0/3。** 短道路与回折道路均被游戏接受，回头匝道返回桥接状态错误。三次试验均未取得可与画面逐字核对的游戏拒绝原文。[短道路](../evidence/mcp/WP4/live-short.jsonl) · [回折道路](../evidence/mcp/WP4/live-folded.jsonl) · [回头匝道](../evidence/mcp/WP4/live-return.jsonl)

## 交付范围

- MCP 通过本机 stdio 服务、命名管道和可卸载的 UE4SS 桥接操作游戏。WP2 删除了项目侧的规范查询、规划预览和合规拒绝。现在写请求的 `dry_run` 检查接入前提，返回就绪状态。[协议](PROTOCOL.md) · [WP2 离线验收](../evidence/mcp/WP2/mcp-report.md)
- 版本契约按 EXE 哈希登记原生交通读取和每个写工具，写入还要求配置开启、关卡匹配。MapLevel04 实测 `level_supported=false`、`allow_write=false`，保存预检返回 `E_GAME_STATE`。表外哈希保留反射读取、镜头和截图，已在离线契约测试中覆盖。[构建契约](../src/bridge/build-contracts.json) · [异关卡回执](../evidence/mcp/WP3/off-map.jsonl) · [离线契约回执](../evidence/mcp/WP3/contract-test.txt)
- WP1 对照了 109 项 Lua 使用的 DSGame 声明，其中 15 项保留名称与类型但布局变化。G1 接入了模板目录、已建道路车道参数和新建道路活动模板选择。在原生界面切换模板后，道路 0 重载仍读回原模板。既有道路按里程替换横断面和专用撤销缺少已验证入口。[反射对照](../evidence/mcp/WP1/reflection.md) · [选择前后及重载记录](../evidence/mcp/WP5/g1-inputs.txt) · [道路重载读回](../evidence/mcp/WP1/road-reload.jsonl)

## 逐工具实机结果

每行记录一次成功调用及其可核对的结果。写工具列出的成功均来自实际提交。道路编号、备份和槽位属于该行所引的测试会话。

| MCP 工具 | 实机结果与范围 | 原始证据 |
| --- | --- | --- |
| `game_status` | 通过。命中当前 EXE 契约，MapLevel05 返回 `mode=level` 和该轮实际能力。 | [状态](../evidence/mcp/WP3/live-reads.jsonl#L1) |
| `camera_get` | 通过。读到位置、角度、1,000 m 臂长和 90° 视场角。 | [读取](../evidence/mcp/WP3/live-reads.jsonl#L3) |
| `camera_set` | 通过。请求俯仰 −80°、臂长 800 m，读回约 −79.96°、800 m。 | [设置](../evidence/mcp/WP3/live-reads.jsonl#L8) |
| `camera_move` | 通过。按世界坐标移动 (1, 3, 0) m，读回平面位置 (1, 3) m。 | [移动](../evidence/mcp/WP3/live-reads.jsonl#L4) |
| `camera_orbit` | 通过。请求偏航 +5°、俯仰 −10°，读回约 4.98°、−21.96°。 | [环绕](../evidence/mcp/WP3/live-reads.jsonl#L6) |
| `camera_zoom` | 通过。臂长从 1,000 m 调至 700 m。 | [缩放](../evidence/mcp/WP3/live-reads.jsonl#L5) |
| `camera_focus` | 通过。点聚焦读回 (0, 0, 14) m。本次覆盖世界坐标输入。 | [聚焦](../evidence/mcp/WP3/live-reads.jsonl#L7) |
| `view_screenshot` | 通过。请求 960 × 540 隐藏 UI 的视口截图，得到文件路径并留存 PNG。 | [调用](../evidence/mcp/WP3/live-reads.jsonl#L10) · [图像](../evidence/mcp/WP3/img_view.png) |
| `road_list` | 通过。新地图返回空数组，建路后列出道路 0 及其长度、等级和车道数。 | [空地图](../evidence/mcp/WP3/live-reads.jsonl#L2) · [建路后](../evidence/mcp/WP6/trial-writes.jsonl#L5) |
| `road_get` | 通过。读回道路 0，等级 Expressway、设计速度 120 km/h、长度约 359.57 m，附控制点和车道段。 | [道路详情](../evidence/mcp/WP6/trial-writes.jsonl#L6) |
| `cross_section_templates` | 通过。WP5 接口返回 86 条原生模板行，含 `TypeCode`、`SectionExpr`、`TotalWidth` 等字段。 | [完整目录](../evidence/mcp/WP5/live.jsonl#L1) |
| `cross_section_get` | 通过。道路 0 的模板为 `EXPWY_6L_34.5m`，返回 17 条原生车道记录，附护栏、标线和绿化带参数。 | [车道数组](../evidence/mcp/WP5/live.jsonl#L2) |
| `cross_section_select` | 通过。预检就绪后实际提交，从 `EXPWY_6L_34.5m` 切换至 `EXPWY_4L_26m_100`，返回旧键、新键及备份。随后读取已建道路 0，仍为旧键。 | [提交与道路读回](../evidence/mcp/WP5/live-select.jsonl) |
| `terrain_sample` | 通过。平面点 (0, 0) 的高程约为 12.257 m。 | [地形采样](../evidence/mcp/WP3/live-reads.jsonl#L9) |
| `traffic_verify` | 通过。空地图读到运行中世界的卡住车辆数 0。分流后，烘焙路网包含匝道 1，同次返回的 `unavailable_road_ids` 也列有 1，表明其道路快照仍有缺项。 | [空地图](../evidence/mcp/WP3/live-reads.jsonl#L11) · [分流后交通](../evidence/mcp/WP6/trial-ramp.jsonl#L3) |
| `road_create` | 通过。实际提交返回道路 0 和备份「百里坦途_05_02」，随后列表与详情均读到新路。 | [提交及读回](../evidence/mcp/WP6/trial-writes.jsonl#L4) |
| `road_diverge` | 通过。主线 0 在请求里程 100 m 处分出匝道 1，原生连接里程约 100.27 m，运行时路网中读到该匝道。 | [分流及路网](../evidence/mcp/WP6/trial-ramp.jsonl) |
| `road_delete` | 通过。该轮先创建道路 2，删除同一编号返回 `ok=true` 及备份「百里坦途_05_07」。 | [建路及删除](../evidence/mcp/WP6/trial-delete.jsonl) |
| `edit_undo` | 通过。创建道路 2 后立即撤销，回执操作为 `road.create`，随后道路列表只剩 0。此次证实建路撤销的效果。 | [撤销及读回](../evidence/mcp/WP6/trial-create-undo.jsonl) |
| `game_save` | 通过。保存预检就绪，实际保存返回「百里坦途_05_01」、手动槽 1。该轮另存有槽文件的 SHA-256。 | [保存](../evidence/mcp/WP6/trial-writes.jsonl#L2) · [槽文件指纹](../evidence/mcp/WP6/trial-saves.json) |

WP6 探针在上述试验中记录到 `SubmitDualRoads` 与 `SaveGameArchive`。后续 WP6 实现还调整了建路调用和按目标撤销的处理。表中五项成功描述相应构建上的实机效果。最终 DLL 的连续执行、匝道重载和原生撤销历史的覆盖范围仍需分别核验。[同期原生调用](../evidence/mcp/WP6/trial-trace.txt) · [WP6 实现与离线测试范围](../evidence/mcp/WP6/REPORT.md)

## 游戏拒绝与未生效

| 真实试验 | 游戏及桥接回执 | 验收判定 |
| --- | --- | --- |
| 0.2 m 的短线建路 | 创建道路 1，列表读回长度 0.01 m，`game_messages=[]`。[回执](../evidence/mcp/WP4/live-short.jsonl) | 游戏接受。 |
| 折返线形建路 | 创建道路 2，随后列表含道路 2，`game_messages=[]`。[回执](../evidence/mcp/WP4/live-folded.jsonl) | 游戏接受。 |
| 匝道折回主线 | 返回 `E_GAME_STATE`，消息为“原生工具未生成道路预览”，`submitted=false`、`messages=[]`。[回执](../evidence/mcp/WP4/live-return.jsonl#L1) | 桥接在提交前停止。 |

已定位 `DSMessageWidget:ShowMessageBox` 和 `DSTools:Warning`，模拟测试覆盖消息原文、来源与 MCP 结构化错误。真实拒绝的验收还缺同一请求的游戏提示画面、原文、来源及 `E_GAME_REJECTED` 回执。真实 `E_NOT_APPLIED` 以及自动处理拒绝弹窗后下一次写入成功也待实证。[反射入口](../evidence/mcp/WP4/hook-evidence.txt) · [离线验收范围](../evidence/mcp/WP4/REPORT.md)

## WP7 / WP8 最终记录（主持方补录）

| 项目 | 已有记录 | 待补 |
| --- | --- | --- |
| 最终测试 | WP7 首轮在首次写入前遇到“地形未就绪”和截图超时，场景摘要为 `incomplete`。[该轮摘要](../evidence/mcp/WP7/run-mtVfvm/summary.json) | 最终集成提交、离线测试计数、完整场景退出码、保存重载对照和剩余缺项。 |
| 测试存档 | WP1、WP5、WP6 分会话记录了手动槽文件和哈希。[WP1](../evidence/mcp/WP1/saves.json) · [WP5](../evidence/mcp/WP5/saves.json) · [WP6](../evidence/mcp/WP6/trial-saves.json) | WP7/8 本轮新建存档名、用户目录、槽号和 SHA-256。 |
| 安装与收尾 | WP3 安装核验为 `CHANGED 0 MISSING 0 ADDED 26`，该轮卸载后为 `CHANGED 0 MISSING 0 ADDED 0`。[安装回执](../evidence/mcp/WP3/install.txt) · [卸载回执](../evidence/mcp/WP3/uninstall.txt) | WP8 最终核验回执、游戏目录最终安装状态及工作包结论。 |
