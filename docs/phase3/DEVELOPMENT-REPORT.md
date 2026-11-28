# 第三阶段开发与验收报告

第三阶段在 Windows x64、Steam build 26976905 的 MapLevel05 上开发和验收，使用独立 UE4SS 扩展、桥接与 stdio MCP。每次实机测试由 `dev-env.ps1 -StartGame` 创建新的测试用户目录。整阶段验收仍有未达成项，每项结论的适用范围限于对应运行的道路、评估器及读回。[开发计划与逐项标准](MCP-PLAN-v2.0.md) · [游戏构建哈希](../../evidence/mcp3/WP1/build.json)

## WP1 原生观测与 G2 决定

G2 保留布尔 `dry_run` 接入预检，关闭严格预览。逐路评估、车辆试验及有方向读回的合流按后续工作包验收。截至 WP3 的公开 schema 有 24 个 MCP 工具，其中 `operation_get` 查询既有写入，`design_review` 审查当前道路版本，`feedback_ack` 记录调用方确认。[G2 工具契约与覆盖范围](MCP-PLAN-v2.0.md) · [本版工具 schema](../protocol-schemas.json)

| 项目 | 结果与证据 |
|---|---|
| 逐路原生评估 | 原生接口在正常主线、短匝道、大纵坡和弯道上均返回七项质量及工程量。四者的最大纵坡依次为 0.86%、3.94%、13.86%、0.79%。首轮 2,362 次逐路采样中，两个设计日志来源均返回空数组。游戏未给质量数值附道路合规等级。[首轮七项质量读数](../../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/quality-changes.jsonl) · [同轮日志采样](../../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/phases.csv) |
| 已生效道路的提示 | 原生界面在短出口匝道提交入口 16 ms 后显示“匝道长度不足”。入口匝道显示“前方长度不足：110.083 - 98.589”。这两次捕获均没有可归属的原生等级。[同次提交事件与游戏原文](../../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) |
| 原生预览 | 建路和分流分别调用 `CancelOperate()` 后，选区已清除，道路 3 和待同步标志仍在。横断面取消缺少完整的待同步状态对照。三种操作的严格预览恢复条件均未达成。[建路和分流取消前后读回](../../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) · [横断面取消记录](../../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/findings.md) |
| 车辆试验 | 原生 DesignValidation 实际产生过 `Failed` 和问题卡原文。脚本可发起另一轮试验、获取快照与评估并中止。实测 `NearbyOd/0` 没有提供到单条道路当前版本的映射。[首轮原生试验](../../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/trial.json) · [次轮调用与读回](../../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) |
| 重载后的编辑器 | WP1 读档后同世界有两个编辑器和一个活动世界子系统，静态 `Default__RoadBuildingActor:RoadBuilding` 返回新编辑器，`Result=0`。WP2 续写时按活动世界、核心道路 ID、几何和当前选区交叉核对，遇到歧义停止提交。[WP1 各实例读回](../../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/editor.jsonl) · [WP2 选区核对与重载实测](../../evidence/mcp3/WP2/live/REPORT.md) |

## WP2 写入可靠性

| WP2 验收场景 | 本次结果 |
|---|---|
| 手动槽 | 22 次连续默认写入涵盖建路、删除、两种横断面操作和分流，手动槽始终为零。七槽全满时默认写入成功，要求备份的写入在提交前返回槽位不足，七个文件的哈希均保持一致。[22 笔逐笔核对](../../evidence/mcp3/WP2/live/test-user-7037f502-3140-4846-83db-ea60784b3024/checks.jsonl) · [七槽前后核对](../../evidence/mcp3/WP2/live/test-user-9306ee17-c732-4129-b50f-f4187082dc4b/checks.jsonl) |
| 重载续写 | 两份新档各执行了两次重载。两档均从独立主路开始，换模板、建路、撤销、删除、分流后另存，再次载入时主路和匝道保留，额外道路消失。原生连接里程均为 99.666 m。[第一档](../../evidence/mcp3/WP2/live/test-user-4c444612-e467-4ee8-85af-6d2943559aa0/checks.jsonl) · [第二档](../../evidence/mcp3/WP2/live/test-user-9306ee17-c732-4129-b50f-f4187082dc4b/checks.jsonl) |
| 超时恢复 | 将一笔真实建路的客户端等待缩短到 250 ms 后，调用方收到 `E_TIMEOUT` 和操作 ID。重连查询得到原成功回执，路网只新增一条道路。原有道路及槽位哈希一致。[请求与读回](../../evidence/mcp3/WP2/live/test-user-7037f502-3140-4846-83db-ea60784b3024/checks.jsonl) |

WP2 压力测试另有短匝道样本在重载后失去连接对象读回，道路仍在。该档未计入两份合格档。WP1 另一次读档后，活动编辑器核心仍保存可复核的主路编号、匝道编号与方向。单凭某一连接对象消失无法判定游戏删除了整条拓扑关系。[WP2 前后对照](../../evidence/mcp3/WP2/live/test-user-7037f502-3140-4846-83db-ea60784b3024/short-ramp-history.json) · [WP1 活动编辑器快照，原始行 636、878](../../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl)

## WP3 原生反馈与交付审查

WP3 生产实现为 `f62601f`，验收证据提交为 `f2be2c9`。三个隔离档共四次短匝道分流已生效，每档留存两帧命中「匝道长度不足」的截图。下表前三行来自最终短匝道档，拒绝来自另一份隔离档。[分档记录与截图索引](../../evidence/mcp3/WP3/REPORT.md) · [同轮回执摘录](../../evidence/mcp3/WP3/integrated-snapshot.json)

| 场景 | 原生读回和审查结果 |
|---|---|
| 写入、断线重连 | 主路 0 接入匝道 1，连接里程 159.32676148685 m。`ShowTip` 在 `submit` 阶段显示「匝道长度不足」，归属本次操作，游戏未给告警等级、类型或告警里程。写入为 `applied / pending`。新 MCP 客户端审查道路 0、1，并按原操作 ID 查回分流回执。两路当前设计日志均为空，审查仍以同一反馈 ID 返回 `E_DESIGN_REVIEW_PENDING`、`verdict: issues`。[同轮快照](../../evidence/mcp3/WP3/test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/snapshot.json) · [提示截图](../../evidence/mcp3/WP3/test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/tip-7ba8a260-13cc-4054-9a39-4b5da15f48ba-frame-639314614988266802.jpg) |
| 部分撤销、恢复检查点 | `edit_undo` 移除匝道 1 后，主路 0 仍连向 1。回执为 `E_GAME_STATE / partial`，菜单确认框记为 `actionable: false`，主路仍有短匝道告警。删除主路被范围守卫拦下。载入分流前显式保存的槽 1 并核对主路几何、连接和车道后，当前版本的 `issues` 为空，`verdict: not_evaluated`。三个短匝道档均出现部分撤销，同一编辑器内完整撤销尚未达成。[最终档调用全文](../../evidence/mcp3/WP3/test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/receipts.jsonl.gz) · [三档恢复记录](../../evidence/mcp3/WP3/REPORT.md) |
| 调用方确认 | 恢复后再次分流产生新反馈 ID。对该 ID 用同一理由确认两次，审查中 `accepted_by_caller` 保留原文和理由。`issues` 为空，`verdict: not_evaluated`。本轮没有绑定到道路当前版本的原生通过证据。[确认及其后审查](../../evidence/mcp3/WP3/integrated-snapshot.json) |
| 原生拒绝 | 长匝道 1 请求改为双向模板，返回 `E_GAME_REJECTED`、`submitted: false`。唯一文本块逐字为「匝道不能单向切换双向」。原路网 ID、主路几何与匝道横断面经读回复核一致。[该档回执](../../evidence/mcp3/WP3/test-user-51ef5798-9855-42d1-a2f9-44e8798cf208/snapshot.json) · [同次截图](../../evidence/mcp3/WP3/test-user-51ef5798-9855-42d1-a2f9-44e8798cf208/tip-cbc8a67e-6e57-450d-8b84-28ccf50f932f-frame-639314611535949492.jpg) |

**覆盖边界。** 最终短匝道实机提示来自 `ShowTip`。同文 `Warning/Error` 配对、新非空设计日志、同来源读回失败时保留原问题、写后观察失败仍返回带操作 ID 的回执，以及已证明车辆与道路版本绑定时的正向判定，均有离线夹具覆盖。WP3 留存的离线结果为桥接 12/12、RoadKit 1/1、MCP 44/44，共 57/57。[测试与实机覆盖说明](../../evidence/mcp3/WP3/REPORT.md) · [桥接](../../evidence/mcp3/WP3/bridge-tests.txt) · [RoadKit](../../evidence/mcp3/WP3/roadkit-tests.txt) · [MCP](../../evidence/mcp3/WP3/mcp-tests.txt)

**WP3 退出时的资产基线。** Shipping EXE 开始、收尾的 SHA-256 均为 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`。三次安装各为 0 改动、0 缺失、26 新增，三次卸载均为 0/0/0。最终游戏进程、桥接管道、中继计数均为 0。三个短匝道档各显式保存一个 `Manual_1.dsarchive`，拒绝档没有手动存档。[开发前 SHA](../../evidence/mcp3/WP3/exe-before.txt) · [安装与卸载记录](../../evidence/mcp3/WP3/REPORT.md) · [最终卸载](../../evidence/mcp3/WP3/final-clean.txt) · [退出状态及 SHA](../../evidence/mcp3/WP3/final-idle.json) · [存档清单](../../evidence/mcp3/WP3/archive-manifest.json)

## WP4 原生评估与车辆试验

同一新档的正常主线、短出口、大纵坡和急弯经 `road_evaluate` 返回不同的原生数值，最大纵坡分别为 0.864%、3.864%、13.860%、0.787%。游戏工程界面显示全图最大纵坡 14%、最小半径 10 m、最短坡长 5 m，与逐路读数按 UI 精度汇总一致。[逐路回执与同档截图](../../evidence/mcp3/WP4/REPORT.md)

车辆试验证实可主动中止、保留故障问题卡，并在返回建造后用桥接运行 ID 读回原结果。新车辆复用同一个原生运行编号时，旧桥接 ID 的中止请求返回 `E_NOT_FOUND`。正常路线的原生 `Passed` 和实机超时仍未达成。试验覆盖为本次 `NearbyOd/0`，缺少当前道路版本的归属。严格预览继续关闭。[本轮实机回执](../../evidence/mcp3/WP4/REPORT.md) · [预览取消证据](../../probe/PHASE3-RECON.md)

## WP5 合流与修复

短出口和入口分别从已生效告警出发，经界面载入独立检查点后修正。复评的 `issues` 为空。重新保存、载入后核实主路与匝道的几何、横断面、分段和车道后继，原生连接里程分别保持 99.667 m、229.321 m。匝道完整撤销未达成。整路换模板当次写入已生效，随后游戏历史未提供可撤销操作，专用撤销继续关闭。[分流、合流与撤销回执](../../evidence/mcp3/WP5/REPORT.md)

## WP6 原生拒绝与告警取证

三份独立新档的截图、原生事件及 MCP 回执逐字一致，分别为「匝道长度不足」「封闭式道路禁止设置平面交叉路口」「前方长度不足：110.096 - 98.563」。三次均在提交阶段取得原生 `ShowTip`，写入生效，等级为 `null`。MapLevel05 样本未发现活动禁区或受保护道路。用户恢复前台后，备用图 MapLevel04 的只读普查发现四个原生禁区，观察到的两条道路均允许创建匝道。[逐字核对与实机普查](../../evidence/mcp3/WP6/REPORT.md) · [备用地图探针读回](../../evidence/mcp3/WP6/map04-survey/foreground-retry-survey.jsonl)

建路和分流的原生拒绝均未达成。MapLevel04 独立候选测得一处禁区范围和候选落点的地形高度。游戏仍在「找到当前需求点」教学步骤，取消选择前后的建路预检均返回 `E_GAME_STATE`，活动编辑道路为 2，未进入原生提交。前后道路读回均只有已登记道路 0，隔离档没有新存档。已观测道路中缺少禁止创建匝道的目标。[禁区与地形读回](../../evidence/mcp3/WP6/map04-survey/candidate-observations.json) · [首次预检](../../evidence/mcp3/WP6/map04-survey/candidate-preflight.json) · [重试与前后读回](../../evidence/mcp3/WP6/map04-survey/candidate-release-check.json) · [教学画面](../../evidence/mcp3/WP6/map04-survey/img_candidate_tutorial.jpg)

## WP7 公开 MCP 回归与独立 agent

多轮实机先在检查点读档时崩溃。移除检查点对旧编辑器反馈观察和临时存档对象的依赖后，原生重载能核对新编辑器、原槽及已保存道路集合。最终同一新档成功调用全部 30 个工具，包括保存重载、合流、主动中止车辆试验和返回建造后的历史查询。[完整同轮回归](../../evidence/mcp3/WP7/integrated-build/final-regression-run.txt) · [故障、修复与独立验收记录](../../evidence/mcp3/WP7/REPORT.md)

独立 Sol 代理全程只用公开 MCP。首笔建路超时后按原 ID 查回成功，无重复提交。代理读到短出口告警和交付审查错误，通过原生检查点回到主线后改建右侧入口和左侧出口，两个匝道均为 `applied / verified`。显式保存、重载、再编辑和撤销后，道路仍为 0、1、2，各出现一次，审查 `issues: []`、`verdict: not_evaluated`。覆盖为该档三条道路及其当前版本的原生设计日志。[独立验收审计](../../evidence/mcp3/WP7/test-user-611cb08e-9876-44c5-b4b3-cf4a9681f80c/agent-audit.json) · [对应真实档哈希](../../evidence/mcp3/WP7/test-user-611cb08e-9876-44c5-b4b3-cf4a9681f80c/archives.json)

## WP8 文档、安装与卸载

协议 schema 从 TypeScript 定义导出，链接和截图证据哈希均已核对。最终离线测试为桥接 15 项、RoadKit 1 项、MCP 52 项、车辆场景 7 项和负向取证 4 项，共 79 项通过。发布范围限于登记哈希的 MapLevel05 写入，开放检查点重载、逐路评估、入口合流和车辆结果查询。车辆启动和中止保留在候选构建。严格预览及整路模板专用撤销保持关闭。[发布构建与离线验证](../../evidence/mcp3/WP8/REPORT.md) · [协议 schema](../protocol-schemas.json)

崩溃产生的地形临时缓存已逐个核对哈希并归档到工作区。发布版完成安装、MCP 握手和卸载。备用图候选收尾时再次核对 Steam 基线，结果为 0 改动、0 缺失、0 新增，游戏进程和桥接管道计数均为 0。[首轮缓存清单](../../evidence/mcp3/WP7/integrated-build/crash-generated-cache.json) · [发布版卸载核验](../../evidence/mcp3/WP8/final-clean.txt) · [最终基线](../../evidence/mcp3/WP8/post-map04-clean.txt) · [最终进程、管道及 EXE 哈希](../../evidence/mcp3/WP8/post-map04-idle.json)
