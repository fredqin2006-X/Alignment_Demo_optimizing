# ALIGNMENT Demo 开发与验收报告

**2026 年 11 月 28 日 · AlignmentBridge 0.1.0 · 游戏构建 5.8.4-58902052**

> **审查后更正**　旧版隔离副本验证了部分原生编辑操作。同次失败请求的[标准输出](../../evidence/phase1/split-rollback-level.json)为空，无法证明该次写入已回滚。分流样例实际为 `3→3+1`。本报告保留当时记录，规范覆盖、存档恢复和新版兼容性以[第一阶段审查结论](REVIEW-1128.md)为准。

本轮以阶段验收收尾。隔离实机已验证自动建路、直线纵坡与接续、全长横断面替换、现有连接段渐变、既有单向直路按里程分段减道、右侧单车道出口、独立道路删除与部分操作撤销。**仍未解决的问题是分段写入中途失败后，接口可能在路网实际恢复前结束，无法在同一次请求内确认回滚。**

## 玩家如何操作新道路编辑系统

当前通过 MCP 客户端填写道路编号、里程和断面参数。游戏内使用原生道路面板初始化建造工具，提交后在游戏中查看路面和交通。当前版本的独立游戏内参数面板尚未实现。

### 打开已完成的减道样例

在项目根目录执行以下 PowerShell 命令。从「继续旅程」打开 `百里坦途_05_05`。上方道路从三车道过渡到两车道，下方的六车道是对照。

```powershell
$game = (Resolve-Path 'build/p0-game').Path
$data = (Resolve-Path 'build/p0-split-acceptance').Path
& "$game/DSGame/Binaries/Win64/DSGame-Win64-Shipping.exe" "-UserDir=$data" -windowed -ResX=1280 -ResY=720 -NOINI
```

### 自己做一次按里程减道

1. 创建新的隔离用户目录。以 `build/p0-split-refinement` 为来源，将 `Saved/Config/Windows/GameUserSettings.ini` 和 `Saved/DSRecord/Archive/Level_5/Manual_2.dsarchive` 两个文件按原相对路径复制进去。将启动命令里的 `$data` 改为新目录的绝对路径，从「继续旅程」进入 `百里坦途_05_02`。
2. 按协议配置 MCP stdio。调用 `game_status`，确认关卡为 `MapLevel05`，且 `allow_write`、`executable_verified` 均为 `true`。在游戏中点底部道路图标，再点一张道路模板卡初始化建造工具，提交时保持游戏窗口在前台。 [MCP 配置示例](../PROTOCOL.md#mcp-配置)
3. 用 `road_list` 查看道路，用 `road_get` 传 `{"road_id":"1"}` 核对目标。样例的道路 `1` 是 811.678 m 的独立单向三车道直路，设计速度 120 km/h。用 `camera_set` 传 `{"location":{"x":320,"y":25,"z":14},"arm_length_m":1000,"yaw":0,"pitch":-88}`，将用于生成路段的区域放进建造视口。
4. 调用 `road_lane_drop`，传入以下参数先做预览。检查 `violations`、`warnings` 和 `sections`。样例预览的 `violations` 为空。确认起点和渐变长度后，将 `dry_run` 改为 `false` 并提交。

   ```json
   {"road_id":"1","s_start_m":282,"shape":"SCurve","taper_length_m":281.25,"split_existing":true,"dry_run":true}
   ```

5. 写入前留两个空手动存档槽，紧接着撤销还要一个空槽。提交成功后，`backup` 是写前档，`saved_as` 是自动保存并重载核对的结果档。用 `road_get` 分别查看回执中的 `road_id`、`connector_road_id`、`downstream_road_id`，也可重新打开 `saved_as` 查看成品。
6. 当次操作需撤销时，调用 `edit_undo`。回执的 `restored_from` 是实际加载的写前档，此时 `backup` 指撤销前保存的档。遇到写入失败或超时，先用 `road_list`、`road_get` 只读核对当前路网和可用存档。若路网仍与写前状态不同，再从「继续旅程」手动加载分段请求所返回的写前 `backup`。

| 玩家要做的事 | 使用的工具与操作 |
|---|---|
| 建新路、指定直线纵坡或接长直路 | `road_create` 传模板及可见范围内的控制点。指定直线纵坡时选 `LinearProfile` 并给出两点高程。接长同等级独立直路时传 `extend_road_id`。 |
| 换整条路的横断面 | `road_set_cross_section` 从 `s_start_m: 0` 开始，选择同等级同设计速度的模板。双向六减四的既有连接段样例选下游道路，并在 `transition` 中指定连接段。 |
| 从某个里程减少一条车道 | `road_lane_drop` 传原路编号、`s_start_m` 和 `split_existing: true`。已有连接段的单向三减二则指定 `connector_road_id`，起点为上游道路末端。 |
| 加右侧单车道出口 | `road_diverge` 传主线编号、鼻端里程及匝道控制点。当前原生方案保留主线三条车道。 |
| 删除一条独立道路 | `road_delete` 先预览，核对目标编号和连接关系后提交。 |
| 保存当前关卡 | `game_save` 使用空手动槽，返回游戏内实际档名。 |
| 撤销最近一次受支持的编辑 | `edit_undo` 在当前关卡调用。独立道路删除或已提交的直路接续需要读回写前档来恢复。 |

## 未解决问题

| 问题 | 本轮结论 |
|---|---|
| 分段中途失败后的回滚回执 | 第二条临时路的控制点超出建造视口时，第一条已提交。最新专项回执为 `E_GAME_STATE`，含 `submitted: true`、`created_roads: 1`、`rolled_back: false`，并报告“存在额外道路 2”。随后单独只读查询只剩道路 `0`、`1`，道路 `1` 已恢复为 811.678 m 的全长单向三车道，端点高程为 14 m 和 18 m。**本次场景后续已恢复，接口期限内的同步回滚确认仍未通过。** [最新失败回执](../../evidence/phase1/split-rollback-level.stderr.txt) |
| 主动撤销稳定性 | 最新 Lua 在独立干净档完成一次撤销，撤销后的道路列表及道路 `1` 详情均与写前逐项一致。较早的复跑曾发生道路编号重复。 [最新撤销回执](../../evidence/phase1/split-undo-level.json) · [早期异常](../../evidence/phase1/split-undo-regression.stderr.txt) |
| 编辑范围 | 自定义车道宽度尚不能可靠反映到原生路面。曲线路段区间编辑、多段纵断面、部分操作原位撤销和独立游戏内面板尚未完成或验收。 |
| 国标覆盖 | 适用项已做规则检查，正式样例的 S 形渐变使用已核对的 281.25 m 下限。原设计同鼻端 `3→2+1` 触发 `LB-DIV-2`，出口实测采用 `3→3+1`，独立的 `3→2` 属于另一个减道场景。停车视距、互通参照里程与原生渐变标线仍有待核对，整套功能未完成全面国标验收。 规范来源与核对范围见当时的 `standards/SOURCES.md`。 |

## 验收图

重启游戏并载入 `百里坦途_05_06` 后的原生视口。上方为自动建造后完成横断面替换的道路 1。下方为道路 0 及自动生成的匝道 2。

![重载后的原生道路、横断面和出口](../../evidence/phase1/images/img_alignment_reloaded.png)

出口近景。下方主线右侧的车辆已出现在匝道入口内。背景中的独立道路每方向有两条行车道。

![原生右侧出口和车辆近景](../../evidence/phase1/images/img_alignment_ramp_detail.png)

第 120 秒采样中，两辆蓝色车辆分别出现在匝道入口和下游。

![第 120 秒的匝道交通视口](../../evidence/phase1/images/img_alignment_traffic_120s.png)

独立道路全长横断面替换前后，均为原生视口原图。截图上方的道路 1 是比对对象。

| 替换前，双向六车道 | 替换后，双向四车道 |
|---|---|
| ![自动建造后的道路 1](../../evidence/phase1/images/img_alignment_auto_create.png) | ![换模板后的道路 1](../../evidence/phase1/images/img_alignment_auto_cross_section.png) |

独立道路删除专项档重载后，上方道路 1 已移除，下方主线和右侧匝道保留。主验收档仍保有上方的四车道道路。

![删除独立道路后的重载视口](../../evidence/phase1/images/img_alignment_delete_reloaded.png)

匝道撤销专项档自动重载后，只余原来的 524.110 m 双向六车道主线。

![匝道撤销后的原生主线](../../evidence/phase1/images/img_alignment_ramp_undo_reloaded.png)

指定纵坡专项档重载后，图中后方的道路 1 按 13.000 m 至 17.800 m 建成，坡度读回为 1.497%。

![指定纵坡高速的重载原生视口](../../evidence/phase1/images/img_alignment_linear_profile_reloaded.png)

直线接续专项档重载后，原道路 0 保持六条行车道和原模板，长度由 524.110 m 增至 872.847 m。

![接续后高速的重载原生视口](../../evidence/phase1/images/img_alignment_extend_road_reloaded.png)

横断面验收档重载后，中间的 292.004 m 原生连接段从左侧六车道渐变到右侧四车道。视口中两个方向均有车辆，原生寻路回执列出各保留车道以及外侧并入路径。

![重载后的六车道至四车道原生渐变](../../evidence/phase1/images/img_alignment_taper_reloaded.png)

单向高速原生减道重载后，右侧外缘从 15.000 m 渐变到 11.750 m，另一侧保持 2.250 m。图左到右为单向三车道、292.004 m 渐变段、单向两车道。外侧车道原生路径可并入相邻车道。

![重载后的原生单向三车道至两车道](../../evidence/phase1/images/img_alignment_oneway_drop_reloaded.png)

游戏绘制的两侧边缘和存档重载后的外侧车道宽度如下。 [边缘采样](../../evidence/phase1/p0-oneway-taper/oneway-native-edges.txt) · [原生重载回执](../../evidence/phase1/oneway-drop-reloaded.txt)

![单向减道的原生路面与车道宽度](../../evidence/phase1/images/img_alignment_oneway_drop_profile.png)

下图来自正式写入结果档 `百里坦途_05_05` 的游戏视口。上方道路原为连续的 811.678 m 单向直路，从 282 m 开始经 281.250 m 的 S 形渐变进入两车道。下方的独立六车道作为对照。 [正式写入与重载回执](../../evidence/phase1/split-write-acceptance.txt)

![正式结果档中的单向直路在 282 米开始减道](../../evidence/phase1/images/img_alignment_split_accepted.png)

## 核对值

| 项目 | 真实游戏结果 |
|---|---|
| 原生自动建路 | 验收档的道路 1 为 120 km/h，长度 319.709 m，初始模板 `EXPWY_6L_34.5m`。另在复测档生成 999.058 m 直路和 802.934 m 三点弯道。 |
| 指定直线纵坡 | 纵坡专项档的道路 1 长 320.721 m。起终点按请求为 13.000 m 和 17.800 m，实际纵坡 1.497%。首次保存和重启重载后，OpenDRIVE 读回高程与原生路面一致。 |
| 同等级独立直路接续 | `road_create` 带 `extend_road_id` 后，道路 0 延长约 348.738 m，原生俯视图和重载读回保留同一编号与六条行车道。偏离直线的请求被拒绝并撤回原生预览。成功接续可经写前存档恢复。 |
| 全长横断面 | `road_set_cross_section` 将道路 1 换成 `EXPWY_4L_26m`。重载读回长度 319.709 m，双向各两条 3.75 m 行车道。替换作用于独立道路全长。 |
| 连接段渐变 | 预览和提交所得下游横断面一致。实测连接段 292.004 m，外侧行车道宽度从 3.75 m 经 1.875 m 收到 0。最大局部渐变率约 1/51.91，满足该项 1/50 限值。280.25 m 请求在写入之前被 `LD-TAPER` 拒绝。撤销后下游恢复六车道。 |
| 单向缩减 | `road_lane_drop` 从上游道路 0 的末端 524.110 m 开始，在原生连接段 2 将车道 `-3` 渐变收至 0 m。下游道路 1 保留两条 3.75 m 车道。预览与读回断面一致，原生交通图确认两条直行和一条并入路径。撤销恢复三车道。 |
| 按里程分段减道 | 正式提交后上游保留道路 `1`，渐变段为 `3`，下游为 `2`。三段分别长 282.000 m、281.250 m、248.428 m。重载后核对了原端点、纵坡及两处小于 1 mm 的接缝。游戏交通图确认两条直行及一条外侧并入。 |
| 原生分流 | 120 km/h 主线 0 连接 70 km/h 单车道匝道 2。请求连接里程 276.000 m，游戏读回 276.145 m，偏差 0.145 m。分流前后主线各保持三条同向车道。 |
| 原生删除与撤销 | MCP 将道路 1 的横断面从四车道换为六车道后撤回，读回仍为四车道和 319.709 m。新建的 802.934 m 多段弯道 3 可完整撤回。独立道路 1 删除后保留主线与匝道。新建单车道匝道可经原生保存与重载撤销，读回主线和连接恢复为基线。 |
| 交通观察及车道段检查 | 固定镜头每 15 秒取一帧，覆盖 120 秒，匝道内可见车辆。另有 13 次原生计数采样，历时 120.02 秒，卡死三秒以上的车辆均为 0，等待生成数为 45 至 51。`traffic_verify` 检查 11 条相邻车道段后继，局部缺口为 0。原生寻路显示主线 `0:-5` 能到达匝道 `2:-1`，两个内侧车道在同次测试中均未到达该匝道。 |
| 保存与重载 | 每次改路前调用原生空槽备份。主验收档保存为 `Manual_6.dsarchive`。重启后分别读回道路 0、道路 1 和原生匝道连接。 |
| 标准边界 | 3.75 m 外侧车道的线性缩减下限为 187.5 m，S 形下限为 281.25 m。两种曲线各在下限及下限加 1 m 时通过长度判断，在下限减 1 m 时触发 `LD-TAPER`。实地参照里程、停车视距和标线仍需要输入或核实。 |
| 禁止违规建路 | 120 km/h 高速提交 5% 纵坡的控制点，与 3% 上限对比后命中 `GRADE-MAX`，返回 `E_STANDARD_VIOLATION`。检查在原生备份及建造之前完成，前后道路列表一致。 |
| 游戏文件 | 首轮验收时 Steam 原版 25,705 项基线匹配。Steam 随后自动更新至 BuildID `26976905`，更新后比对为 5,264 CHANGED、0 MISSING、12 ADDED。开发及存档始终在项目下的隔离目录。 |

## 验收范围

| 阶段 | 完成情况 |
|---|---|
| WP0 基线与构建 | 脚手架、编译、测试和游戏文件比对通过。使用项目内便携式 CMake 与 MinGW 工具链。 |
| WP1 规范数据 | 44 条通过 JSON Schema，42 条对应原文。 `LD-SIDE` 的通用限制和 `LA-TAPER` 的通用长度仍待核实。 |
| WP2 规划 | 车道平衡、缩减长度、Linear/SCurve、坐标换算及 OpenDRIVE XML 测试通过。原生测量缺项随预览返回。 |
| WP3 MCP 与 mock | TypeScript 编译和 4 个 Vitest 测试通过，覆盖 22 个工具及断线、禁写、预览。 |
| P0、WP4 实测桥接 | 使用 UE4SS Lua 与独立 DLL。镜头、截图、游戏线程派发和管道已实测。 |
| WP5 道路读取 | 真实道路、模板、车道宽度、匝道连接和左右幅不同分段均可读取。模板表实测 79 个条目。 |
| WP6 原生建路 | 1 km 级直路、含原生圆曲线的三点道路、指定直线纵坡、同等级独立直路末端接续、自动存档、违规拦截、独立道路删除和近期建路撤销已验证。多段纵断面、已提交接续和删除的就地撤销仍待验收。 |
| WP7 分流与横断面 | Demo 原生 `3→3+1`、匝道撤销、全长替换和连接段的双向 `6→4`、单向 `3→2` 已通过专项测试。现有连接段支持规范长度校核、预览、保存重载和原生寻路。既有单向直路按指定里程分段已完成正式写入、重载和一次主动撤销。中途失败后的同步回滚确认仍未通过。原设计同鼻端 `3→2+1` 被车道平衡规则拦截。 |
| WP8 安装与复跑 | 隔离副本已执行安装、拆除和再次安装，另提供可复跑的 MCP 场景。全套 WP6、WP7 场景仍有待验收项。 |
| WP9 游戏内面板 | 设计里的可选交付尚未实现。当前横断面操作入口是 MCP。 |

### 规范和原生对象的边界

原生写入按本轮授权使用游戏原生模板和提交条件，回执标有 `standard_reference: "demo_game"`。JTG/T D21—2014 §5.8.3 采用 `N_C = N_F + N_E − 1`。实测 `3→3+1` 的车道数符合该等式。原设计 `3→2+1` 的同一鼻端方案仍在严格预览中触发 `LB-DIV-2`。完整工程合规还涉及渐变、纵坡、视距、标线等条件。 [交通运输部标准原文](https://xxgk.mot.gov.cn/2020/jigou/glj/202006/P020240611387130375167.pdf)

已核对 GB 5768.3—2025 第 5.7.1、5.7.2 条的换道线要求，规则表记录了减道处白色虚线的 1 m 线段、1 m 间隔及其宽度要求。样例保留游戏原生标线，实际换道线和第 7.1 节的渐变段标线仍需验收。 [国家标准平台正文](https://openstd.samr.gov.cn/bzgk/std/showGb?type=online&hcno=A9BE85F3DDD0EC531B98C84B3312E240&request_locale=zh)

Shipping 构建中的 `LoadXodrFile` 未提供有效写入。原生匝道会使右幅生成分段 OpenDRIVE。独立道路短时间内可能保留旧 OpenDRIVE 缓存，桥接在此期间从当前原生道路对象读回模板数据。按任意里程写入用户定义的车道宽度曲线、在鼻端接续指定车道仍缺已验证的调用链。自动建路和全长换模板的撤销由桥接使用游戏的删除与换模板入口执行。 [运行时探针](../../probe/REPORT.md)

单独测试了五段自定义 OpenDRIVE：右外侧车道在 200–300 m 段的设定宽度由 3.75 m 增至 4.75 m。原生档案可保存并重载这些车道段，但重载后右幅边缘仍保持原宽 17.25 m，24 个绘制采样点与基线逐项相同。任意自定义车道宽度的区间编辑暂保留为预览。 [试验记录](../../probe/REPORT.md#按里程横断面写入试验)

首个 197.294 m 原型验证了原生端点连接和路面渐变。原生寻路随后确认保留车道可通过，外侧车道可并入相邻车道。该原型低于 281.25 m 的 S 形下限。正式写入在原生 292.004 m 连接段完成，预览与下游断面读回一致，双向保留车道及外侧并入路径均已重载验证。 [短原型诊断](../../evidence/phase1/p0-taper-path-probe/signed-route-checks.json) · [正式写入](../../evidence/phase1/taper-write-acceptance.txt) · [正式重载](../../evidence/phase1/taper-reloaded.txt)

渐变样例的 esmini 烘焙回执有 8 条道路、1 个交叉口、3 条上游车道连接，所列车道引用缺项为 0。下游道路 1 没有 esmini 烘焙前驱，游戏实际交通图仍能找到五组贯通或并入路径。正式重载时原生卡死三秒以上计数为 0。显式 OpenDRIVE 直接交叉口和道路前驱后继两种方案重载后均未生成可用烘焙路网。 [重载交通回执](../../evidence/phase1/taper-reloaded.txt) · [短原型两分钟采样](../../evidence/phase1/p0-traffic-probe/native-stuck-120s.txt) · [原生追踪记录](../../probe/REPORT.md)

### 按里程分段减道实测

正式工具调用在原道路 282.000 m 与 563.250 m 处完成分段，将结果写入 `百里坦途_05_05` 并自动重载。原路起终点高程为 14.000 m 和 18.000 m，纵坡约 0.493%。交通检查时三组车道路径均可达，游戏当时的原生卡死三秒以上计数为 0。280.25 m 的 S 形渐变在写入前被 `LD-TAPER` 拒绝。 [正式回执](../../evidence/phase1/split-write-acceptance.txt)

主动撤销专项复跑使用独立干净档，撤销回执的 `backup` 为 `百里坦途_05_04`，`restored_from` 为 `百里坦途_05_01`。写前和撤销后的 `road_list` 与道路 `1` 的 `road_get` 通过逐项比较。部分写入失败专项的异步恢复和回执缺陷见前文。 [撤销专项回执](../../evidence/phase1/split-undo-level.json)

### Steam 更新与版本检查

Steam 内容日志显示，AppID `4782680` 已于 00:56:10 完成更新。F 盘新版 EXE 与 E 盘验收版显示相同的 `5.8.4-58902052`，SHA-256 分别以 `7EAD11E2` 和 `88F4B977` 开头。安装及原生写入均新增文件哈希检查，已从 F 盘复制新版 EXE 到试验目录，确认安装脚本拒绝并未添加桥接文件。 [Steam 更新后完整性记录](../../evidence/phase1/transaction-steam-verify.txt) · [新版 EXE 安装拒绝回执](../../evidence/phase1/updated-executable-check.txt)

## 本机复验

按用户手册用 `build/p0-user` 作为独立用户目录启动验收副本，点「继续旅程」选择 `百里坦途_05_06`。读取道路 1 可核对 `EXPWY_4L_26m` 和四条行车道。读取道路 0 可核对 `ramp_connections` 中的匝道 2 和连接里程。 [用户手册](../USER-GUIDE.md) · [MCP 协议](../PROTOCOL.md) · 当时的规范来源 `standards/SOURCES.md`

| 复验项目 | 独立用户目录 | 存档 |
|---|---|---|
| 指定直线纵坡 | `build/p0-grade-acceptance` | `百里坦途_05_03` |
| 同等级高速接续 | `build/p0-extension-acceptance` | `百里坦途_05_05` |
| 原生匝道撤销 | `build/p0-ramp-acceptance` | `百里坦途_05_07` |
| 292.004 m 原生横断面渐变 | `build/p0-taper-acceptance` | `百里坦途_05_02` |
| 横断面渐变撤销 | `build/p0-taper-replay` | `百里坦途_05_05` |
| 单向三车道至两车道 | `build/p0-oneway-acceptance` | `百里坦途_05_02` |
| 单向减道撤销 | `build/p0-oneway-undo` | `百里坦途_05_03` |
| 直路在 282 m 开始减道的正式结果 | `build/p0-split-acceptance` | `百里坦途_05_05` |

北京时间 2026 年 11 月 28 日 09:10:58 的记录显示，Steam 原版及隔离副本游戏进程数均为 0，隔离副本中安装的两份 Lua 与源码 SHA-256 一致。此报告采用已有回执和截图，构建、自动化测试及实机验收均沿用此前记录。 [安装与文件核对](../../evidence/phase1/final-installation-audit.txt) · [退出核对](../../evidence/phase1/game-closed.txt)

[WP6 场景与截图](../../tests/scenarios/WP6-results.md) · [WP7 场景](../../tests/scenarios/WP7/results.md) · [主验收档重载与车道段检查](../../evidence/phase1/final-readback.txt) · [指定纵坡写入回执](../../evidence/phase1/linear-profile-acceptance.txt) · [纵坡重载回执](../../evidence/phase1/linear-profile-reloaded.txt) · [直路接续写入回执](../../evidence/phase1/extension-acceptance.txt) · [接续重载回执](../../evidence/phase1/extension-reloaded.txt) · [匝道撤销回执](../../evidence/phase1/ramp-undo-acceptance.txt) · [独立道路删除和撤销回执](../../evidence/phase1/transaction-acceptance.txt) · [120 秒视口采样](../../evidence/phase1/traffic-observation) · [规范边界回执](../../evidence/phase1/real-rule-checks.txt)

[单向减道写入](../../evidence/phase1/oneway-drop-write.txt) · [单向减道重载与原生寻路](../../evidence/phase1/oneway-drop-reloaded.txt) · [S 形长度边界与单向减道撤销](../../evidence/phase1/oneway-drop-undo.txt) · [双向渐变回归](../../evidence/phase1/taper-bidirectional-regression.txt)
