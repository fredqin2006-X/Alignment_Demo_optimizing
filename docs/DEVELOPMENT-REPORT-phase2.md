# ALIGNMENT Demo 第二阶段开发与验收报告

2026-11-28，Steam 构建的 Shipping EXE SHA-256 为 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`。在「百里坦途」自由建造关卡 `MapLevel05`，五项原生操作均有成功提交回执，覆盖保存到空槽、创建道路、生成匝道、删除道路、撤销一次建路。模板目录、车道明细、活动模板选择及既有整路换模板均有实机回执。不同轮次合计覆盖当前协议的 21 个工具。最终集成版本的连续场景由 WP7 单独验收。[EXE 指纹](../evidence/mcp/WP6/exe.txt) · [构建与关卡](../evidence/mcp/WP3/live-reads.jsonl#L1) · [工具定义](protocol-schemas.json)

**计划要求三种真实游戏拒绝，目前有一种完成画面与 MCP 双重核对。** 对新建的单向匝道申请双向六车道模板，游戏提示“匝道不能单向切换双向”。MCP 返回 `E_GAME_REJECTED`，唯一文本块和结构化消息逐字相同，来源为 `show_tip`。原车道读回保持一致，随后保存至“百里坦途_05_04”。[原始回执](../evidence/mcp/WP4/run-rq3bXc/receipts.jsonl) · [同次游戏窗口](../evidence/mcp/WP4/run-rq3bXc/img_ramp_refusal.jpg)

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
| `cross_section_apply` | 通过。对独立道路 0 发起整路换模板。原生确认框“是否切换横断面”被确认，模板从六车道切换到四车道，车道元素从 17 条变为 15 条，路长前后均为 320.3825 m，成功回执含道路与横断面双重读回。 | [确认、车道和存档](../evidence/mcp/WP5/run-KwE6Gv/receipts.jsonl) · [提交后视口](../evidence/mcp/WP5/run-KwE6Gv/001-view_screenshot.png) |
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

另一次短匝道试验中，游戏显示“匝道长度不足”，仍创建匝道 1 并读回主线连接。MCP 将该原文放在成功回执的 `game_messages` 中。这次只计入成功操作带提示的验证。[原始回执](../evidence/mcp/WP4/run-9ppre9/receipts.jsonl) · [游戏画面](../evidence/mcp/WP4/run-9ppre9/img_short_ramp_warning.jpg)

一次直接调用原生 `CreateGeo(true)` 没有生成预览。桥接返回 `E_NOT_APPLIED`，消息为“游戏未执行该操作，也没有给出提示”，回执含前后读回、空提示列表和写前备份。建路和分流随后恢复使用能产生完整游戏输入事件的前台 Pawn 点击，再由原生编辑器提交；删除、保存和整路换模板直接调用原生入口。[静默结果](../evidence/mcp/WP7/run-xpUMyU/receipts.jsonl) · [修正后的建路与分流](../evidence/mcp/WP7/run-etBjFv/receipts.jsonl)

在同一构建中可定位受保护道路、禁区及匝道长度条件。Map05 自由建造测试起点为空，在新建路网的样本中未找到受保护目标或禁区。左匝道相关字面量还有继续执行的分支。静态常量、成功操作中的普通提示和桥接取消的确认框均未计入三例。建路、分流分别返回真实原文的负向验收仍未达成。[原生建路与分流分支及存档证据](../evidence/mcp/WP6/showtip-reachability.md) · [整路切换条件](../evidence/mcp/WP8/map05-template-refusals.md) · [自动取消的真实确认框](../evidence/mcp/WP5/run-MaIzBN/receipts.jsonl)

## 环境、基线与存档

- 游戏本体共有 25,717 个基线文件。新版清单的 SHA-256 为 `2594817F90851CC62092E6D93CB8C5B2BC9A844167EF1894037C5F69C3648E20`，上版清单的历史摘要为 `6ADD7B6CEF531F50FA557820CCAEE50555E41FD8978A528A381C98EDB9C6DAB0`。[当前清单](../tools/baseline/game-manifest.txt)
- 构建使用便携 CMake 3.31.12、GCC 16.2.0、UE4SS v4.0.0 及发布提交对应的 LuaRaw。开发脚本临时设置 PATH。每份上游归档的下载地址、版本和 SHA-256 已入库。[工具链与依赖](../evidence/mcp/WP0/build-inputs.json) · [干净克隆实测](../evidence/mcp/WP0/clean-clone-build.txt)
- 首次安装前备份了玩家原有 `Saved` 目录的 458 个文件，本机路径为 `build/saves-backup-20261128/`。清单的 SHA-256 为 `2D1B44F7FD54FDBD438A0DF990C916FD7846BE0B5555455C61563838AF6BCF7C`。实机测试直接启动游戏本体的 Shipping EXE，每次指定隔离的 `-UserDir`。新建档案的界面名称直接取自文件内元数据，清单包含用户目录、槽位文件、大小和 SHA-256。[玩家原始清单](../evidence/mcp/WP0/saved-backup.tsv) · [开发期档案索引](../evidence/mcp/WP8/test-archives.json)

## 最终验收

建路与分流的负向验收还缺可重复的原生拒绝场景。测试另在地形外选点，镜头可设置，但控制点未投影进可用视口，桥接返回 `E_GAME_STATE`，游戏没有收到建路点击。[越界采样与视口回执](../evidence/mcp/WP4/run-aodMVB/receipts.jsonl)

在另一份新档中，对主线 0 发起左侧分流后，游戏创建匝道 1。随后尝试把主线切为单向模板，游戏给出“是否切换横断面”。桥接核对到关联匝道 1，取消确认并记录 `submitted=false`。再次查询主线车道与操作前一致，随后成功保存。该试验没有产生第二种原生拒绝。[左侧分流、确认框与操作后读回](../evidence/mcp/WP4/run-brzCY2/receipts.jsonl)

另一次在同一鼻端、同一终点重复分流，命中了已有匝道。桥接在提交前返回 `E_GAME_STATE`，原生消息列表为空。主线 0 的连接仍为匝道 1，桩号 100.2702 m。随后重叠建路预检发现待同步编辑，未提交。[重复分流前后读回](../evidence/mcp/WP4/run-Lj5MAD/receipts.jsonl)

一键离线构建通过了桥接 11 项、roadkit 1 项、MCP 40 项测试。实机安装的四个 Lua 文件与主线源码逐文件哈希一致。实机 DLL 与离线重建产物共有 7 个字节不同，全部位于 PE 链接时间、导出表时间和校验和字段。[一键测试日志](../evidence/mcp/WP8/offline.txt) · [运行时指纹](../evidence/mcp/WP8/runtime-sha256.txt) · [逐字节比较](../evidence/mcp/WP8/runtime-comparison.txt)
