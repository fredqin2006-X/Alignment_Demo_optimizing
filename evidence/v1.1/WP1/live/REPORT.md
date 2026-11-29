# WP1 交互式实机侦察

2026-11-29，Windows 交互式会话 1，百里坦途 MapLevel05。开发树基线 `eff8c756ebc398f5871b043c70df3db165c8966d`，产品 `1.1.0-dev`，构建 `5.8.4-58902052`。EXE、实际加载的 DLL 和只读观察器的 SHA-256 见预检。公开 MCP 回执记录了每次连接的制品哈希、工具清单及原始结果。原生观测由独立的 Lua 探针在游戏线程采样。[预检](preflight.json) · [MCP 握手与回执](receipts.jsonl#L1) · [原生观测](observations.jsonl) · [探针源码](../../../../probe/lua/V11Probe/scripts/main.lua)

| 项目 | 可追溯实机窗口（UTC，当日） | 结论 |
|---|---|---|
| ① 纵断面 | 03:38:54–03:54:11，约 15 分 17 秒 | 主线变坡点可增、移、删，半径可编辑，提交后的原生点列和系数可读且可重载。一次 Undo 跨回上次提交 |
| ② 桥隧与分层 | 03:32:49–03:37:54 和 03:54:11–04:03:21，共约 14 分 15 秒 | 上层匝道可手工设桥，挖方段可设隧道，均有持久区段读回。桥隧撤销未验证 |
| ③ 提示 | 04:12:38–04:13:57，约 1 分 19 秒，另含桥隧样本中的隧道拒绝 | 净空开关显示 `Unfinished`。观测到隧道布点拒绝，计划列举的其余提示阶段仍未定位 |
| ④ 曲线失败和异常退出 | 04:10:32–04:10:35，约 3 秒 | 首个分流对照在预览阶段中止。曲线触发条件和历史异常退出复测均未达成 |

计时使用首尾可追溯操作的墙钟时间，包含操作间隔。①与②在同一隔离进程中执行。隔离档的相对路径与四个手动槽的 SHA-256 已记录。[存档及哈希](profile.json)

## ① 纵断面

道路 0 初始两点同高 26 m。进入模式 14 添加变坡点，模式 13 用原生控件移动里程和高程，模式 15 点选删除。新增点在 K622.1668，移动并调整高度后在 K646.4906、Z35.9326 m，删除后活动道路读回回到两点。分别捕获了 `EditElevation_Started/Completed(UScreenPointWidgetComponent)` 和 `SetElevationPoint_R(0,180000,true)`。确认编辑时 `GetElevationPoint_R` 的参数样本包含索引 1、半径 180000，随后进入 `SubmitDualRoads`。探针观察了参数样本，未完整解析半径范围结构或提交标记。[加点](observations.jsonl#L87) · [移动与提交](observations.jsonl#L107) · [删除](observations.jsonl#L133) · [界面提交](profile-submit.jpg)

`FCloRoad.Elevations` 的 `ControlPoints` 每项依次为 S、Z、Tangent.X、Tangent.Y。四者按原生 cm 表示，Tangent 的两个分量用于界定竖曲线的两边，样本中为 6163.18 cm，对应曲线起终里程以变坡点为中心各约 61.63 m。段为 S、A、B、C、D，原生坐标公式是 `Z = A + B·u + C·u² + D·u³`，其中 `u` 为相对段起点的 cm。S/A 为 cm，B 为无量纲坡比，C/D 分别为 cm⁻¹/cm⁻²。样本的 UI 半径 1800 m 对应调用参数 180000 cm，且该竖曲线段 C 为 −2.7777777777778×10⁻⁶ cm⁻¹。保留原生段序与 `bUseHermite`，半径无法独立读回时明确记为缺失。[三段系数](observations.jsonl#L119) · [半径界面](profile-height-radius.jpg)

Undo 在一次未完整提交的编辑中，把 K452.1480、Z43.8103 m 的活动点恢复为上一提交的 K646.4906、Z35.9326 m。此次撤销没有保留本次会话新加但尚未提交的 K452.1480 平点。槽 2 保存前与重载后，上一提交的点列、切线和三段系数逐值相同。MCP 当时核验的是既有拓扑范围，纵断面另有探针逐值比对。应把纵断面纳入 WP2 检查点比对，并维持检查点恢复作为工具级撤销路径，直至验证桥接的完整编辑事务。[原生 Undo 与保存](observations.jsonl#L155) · [重载读回](observations.jsonl#L167) · [槽 2 回执](receipts.jsonl#L76)

## ② 桥隧、分层与占地

主线 0、1 与首对匝道 2、3 在同一隔离新档建立。原生自动给道路 2 的右侧生成全长桥梁行 K0–K431.2791，`PresetKey=None`。纵断面提交也使道路 0 出现自动桥梁区段。桥隧读回应保留原生对象、分幅和预设键，自动来源须有证据，不能把同一预设键视为所有场景的来源标志。[建路回执](receipts.jsonl#L18) · [自动区段](observations.jsonl#L49) · [纵断面提交后的区段](observations.jsonl#L124)

第二对直线匝道 4、5 取代首对作为“设桥前后”对照。由公开道路读回的端点求得平面交点约 (651.273, −299.699) m，分别在道路 4 的 K194.799 和道路 5 的 K190.366，参考线标高 27 m 和 13 m。这个 14 m 是参考线高差。设桥前道路 4 的两侧均是路基。桥梁面板选 `BRG_RAMP_STD` 后，在世界视口选起终位置，钩子见 `ApplyNewBridge(true, BRG_RAMP_STD)` 与两次管理器 `MouseLeftClick()`。原生区段为 K95.0566–K308.7836，两侧均出现桥梁行，路基行在此区间断开。槽 3 重载后保持该区段。没有直接观察到管理器内部的创建和提交调用，WP3 需验证可复用的事务入口。[道路读回](receipts.jsonl#L108) · [桥前区段](observations.jsonl#L188) · [桥梁操作与桥后区段](observations.jsonl#L195) · [槽 3 重载](observations.jsonl#L203)

| 时点 | 俯视 | 斜视 | 观察 |
|---|---|---|---|
| 设桥前 | [图](005-view_screenshot.png) | [图](006-view_screenshot.png) | 上层填方色带连续通过交叉。地表材质处于灰蓝显示状态 |
| 设桥后 | [图](007-view_screenshot.png) | [图](008-view_screenshot.png) | 中段改为桥，交叉两侧可见下层路面，上层连续填方在跨线处断开 |

以上对照支持原生能创建桥式上跨。单组镜头无法量化桥下占地或核对每个桥墩和下层边线。截图文件经 SHA-256 与本轮原生截图源逐一匹配。[原生归档哈希](runtime-archive.txt)

隧道面板 `ApplyNewTunnel(true)` 后在道路 6 的挖方段选择两处位置。全路的 `DataRows_Tunnel` 产生 K78.8098–K159.8098、`TunnelType=0`、`DoorType=0`，两侧路基行相应断开。槽 4 重载后区段一致。桥隧都缺结构专用的撤销对照，重载后的稳定样本可用于校准 WP3 的验证。[挖方样本](tunnel-before.jpg) · [设隧道后](tunnel-after.jpg) · [操作与重载](observations.jsonl#L220) · [槽 4 回执](receipts.jsonl#L143)

`DataRows_Bridge_L/R`、`DataRows_Subgrade_L/R`、`DataRows_Tunnel` 的里程样本为 m，左右行是原生几何的两侧，单幅路亦可两侧有行。路缘 `EdgePositions.S/T` 为 m，`Loc` 是世界 cm，`Sections.BS/Length` 为 cm。桥梁动作后的边线包含路基、桥梁、路基三段。边线组件的长度区间因方向不同而反排。重载重建窗口一度同时采到旧、新 Actor，稳定后才得到唯一一组。坡面可读 `ASlopePart` 的世界 cm 包围盒、边侧、类别、采样点数。包围盒和路缘样本无法提供可归属到各道路的实际坡脚多边形或重叠面积。WP4 可公开交点、里程、参考线标高、标高差和读得到的结构类型，坡脚占地字段目前记为 `unavailable`。[边线和坡面](observations.jsonl#L190) · [重建后的唯一组](observations.jsonl#L209)

## ③ 原生提示

| 情况 | 游戏原文 | 阶段和等级 |
|---|---|---|
| 在非挖方样本布置隧道 | 仅能在挖方超过10米的段落布设隧道 | 布点时显示，等级未知。两次点击后均无隧道区段 [界面](tunnel-native-refusal.jpg) · [事件](observations.jsonl#L65) |
| 纵断面「净空显示」 | Unfinished | 启用该功能时即时显示，等级未知。本样本无净空数值 [界面](clearance-attempt.jpg) · [原生提示](observations.jsonl#L241) |

`GradeDeny_Overlap`、`GradeDeny_OverlapHint`、`GradeReverse_Overlap`、`RB_Fail_1_5` 和 `RB_Fail_2_6` 的实机显示阶段未达成。保留第一轮静态定位和历史提示材料。[静态阶段表](../tips/key-stages.tsv)

## ④ 曲线失败与异常退出

本轮首个两点分流对照返回 `E_GAME_STATE`，消息为「请求范围外的道路已变化」，`submitted:false`、`effect:unknown`。公开道路列表仍为七条，观察器读到核心中目标主线的活动纵断面已变化。槽 4 已经请求过重载，此次重复请求被桥接拒绝，后续对照没有执行。没有观测到 `RB_Fail_2_2`，不能从这一样本判定转角、点距或高差效应。历史 `EXCEPTION_ACCESS_VIOLATION` 只有既有报告证据，本轮没有重放，也没有新的异常退出。[分流与恢复回执](receipts.jsonl#L153) · [活动核心状态](observations.jsonl#L237) · [历史记录](../../../v1.0/Turbine/turbine-short-offramps/crash-summary.json)

## 收尾与 G1 建议

- 安装前后 Steam 树均为 `CHANGED 0 MISSING 0 ADDED 0`，EXE SHA-256 一致。已关闭专用游戏进程并卸载。游戏、relay、崩溃报告进程计数及项目管道均为零。[安装前](clean-before.txt) · [卸载](uninstall.txt) · [安装后](clean-after.txt) · [终态](final-state.json)
- 主持方离线核对桥接 17/17、RoadKit 1/1、MCP 68/68。[测试输出](host-offline.txt)
- 建议 WP2、WP3 接入原生读写。已观察到原生界面事务和稳定读回，桥接能否安全复用写入入口仍须各工作包给出实机回执。结构物和纵断面在工具级撤销经验证前走检查点恢复。
- 建议 WP4 接入平面交点、里程、参考线标高、标高差及原生结构类型，坡面占地暂记缺失。WP6 维持原生桥式跨线目标，坡脚重叠仍需证据。
- 桥隧撤销、指定的冲突提示、曲线条件对照和历史异常退出复测未达成。本轮取证没有耗尽各项预算。
