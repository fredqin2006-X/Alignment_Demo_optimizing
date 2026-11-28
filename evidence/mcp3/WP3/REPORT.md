# WP3 原生反馈与交付审查

2026-11-28，`mcp3/wp3` 从 `main@7c901a3` 开发。WP4 可集成的生产提交为 `f62601fc0698c275bd4a76828b1c79dacfb1c651`，包含首份公开契约 `2cdf44c` 和观察失败修复 `568d3e2`。实机覆盖 MapLevel05。短匝道回执、审查阻断、原文拒绝、调用方确认和检查点恢复均已取证。**同一编辑器内完整撤销短匝道并恢复主线尚未达成。** [集成快照](integrated-snapshot.json)

## 实机验收

| 场景 | 读回与结论 |
| --- | --- |
| 已生效短匝道 | 四次短分流均返回 `applied` 和 `review_state: pending`。三个独立隔离档各保留两张 OCR 命中「匝道长度不足」的截图。最终构建一次提交中主路 0 连到新匝道 1，原生连接里程 159.32676148685 m，反馈阶段为 `submit`，归属为该操作，原生等级、类型和反馈里程均为 null。MCP 首行是「游戏反馈（已生效，待处理）：」。[最终回执](test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/snapshot.json) · [短匝道截图](test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/tip-7ba8a260-13cc-4054-9a39-4b5da15f48ba-frame-639314614988266802.jpg) |
| 重连与当前审查 | 关闭首次 stdio 客户端，使用新的 MCP 进程接回同一游戏会话。`operation_get` 返回原操作回执，`design_review({"road_ids":["0","1"]})` 重新读取两路的 `FCloRoad.Logs_DesignStandard`，两项均成功读到空数组。审查保留同一反馈 ID 和原文，返回 `isError: true`、`E_DESIGN_REVIEW_PENDING`、`verdict: issues`。[原操作与重连审查](integrated-snapshot.json) |
| 部分撤销 | 三档都确认道路 1 已移除，同时主线连接或车道段尚未恢复。最终样本中道路集合只剩 0，主路仍读到指向 1 的连接。错误回执报告 `effect: partial`、`ramp_present: false`。确认框原文「本次删除会影响关联道路，需要更新并提交」保存在回执，其 `actionable` 为 false。对主路再次审查仍有原短匝道提示。尝试显式删除仅剩的主路时，原范围守卫返回「该道路已有匝道连接」，随后按操作 ID 复核。[部分生效与主路读回](integrated-snapshot.json) |
| 检查点恢复 | 三档分别载入分流前显式保存的原生槽位，复核原主路 ID、几何、连接及横断面。最终档在确认新活动编辑器后对道路 0 再次审查，当前版本的 issues 和 accepted_by_caller 为空，`verdict: not_evaluated`。第二档首次读回仍有旧连接，后续只读核对确认恢复。这个结果只覆盖恢复后的道路版本。[首档](test-user-26be192d-f771-49b5-83dd-cde38977cb41/snapshot.json) · [延迟读回原始记录](test-user-582645d8-3155-424e-88af-4e4748715a51/receipts.jsonl.gz) · [最终档](integrated-snapshot.json) |
| 调用方确认 | 最终档在恢复后再次分流。两次用同一 ID 和理由调用 `feedback_ack`，返回一致。当前审查的 `accepted_by_caller` 中保留原生原文、等级 null 和「WP3 隔离档验证调用方接受记录」。issues 为空，判定为 `not_evaluated`。[确认回执与其后审查](integrated-snapshot.json) |
| 真实原生拒绝 | 另一份新档对长匝道 1 请求整路换为双向模板。`E_GAME_REJECTED` 的唯一文本块逐字为「匝道不能单向切换双向」，两帧 OCR 命中。复核路网 ID、主路几何与匝道横断面均保持一致。[拒绝回执](test-user-51ef5798-9855-42d1-a2f9-44e8798cf208/snapshot.json) · [拒绝截图](test-user-51ef5798-9855-42d1-a2f9-44e8798cf208/tip-cbc8a67e-6e57-450d-8b84-28ccf50f932f-frame-639314611535949492.jpg) |

最终样本的短匝道提示来自实际显示的 ShowTip，该次没有相应的 DSTools Warning/Error、Type 或原生指标等级。非空设计日志、Warning/Error 同文配对、失效读取及已绑定车辆通过证据的分支由离线测试覆盖。当前构建未获得可归属到指定道路版本的车辆通过结果。[完整调用记录](test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/receipts.jsonl.gz) · [捕获夹具](../../../src/bridge/tests/game_messages.lua) · [台账夹具](../../../src/bridge/tests/feedback_ledger.cpp)

## 契约及离线验证

- 每次写后对已确认的受影响道路读取原生设计规范日志。每次审查再次访问活动世界的原生编辑器。新非空日志可产生待处理项。同来源新版本缺少读回时保留原日志问题，覆盖行记为 `unavailable`。同文界面提示、确认框、数值项和无法归属的迟到事件各保留原始字段。[协议](../../../docs/PROTOCOL.md) · [公开 schema](../../../docs/protocol-schemas.json) · [原生台账](../../../src/bridge/feedback_ledger.hpp)
- 写后观察抛错时，正常调度路径仍结束该次请求。已证实的部分撤销保留 `partial`。无法确认完整写后范围时，回执保留已知目标字段、`unknown` 和查询恢复方式，原生管道附加操作 ID 并缓存回执。相关故障在离线夹具中注入。[写后观察回归](../../../src/bridge/tests/scoped_undo.lua) · [原生管道](../../../src/bridge/native.cpp)
- WP4 扩展点为 `FeedbackLedger::review` 的 `BoundVehiclePass` 输入。调用侧须先证明游戏的 DesignAcceptance、运行身份、当前编辑器、道路身份和版本。台账再次检查绑定及请求覆盖。仅有 `NearbyOd/0` 时调用侧没有逐路绑定证据。[原生台账与接口](../../../src/bridge/feedback_ledger.hpp) · [错误版本和正向绑定夹具](../../../src/bridge/tests/feedback_ledger.cpp)
- 本次离线 57 项全部通过，桥接 12 项、RoadKit 1 项、MCP 44 项。包含部分生效、截断、未知等级、迟到与归属未知、重复请求、重连、无效版本确认，以及写入 `pending` 对应审查 `issues` 的分别断言。[桥接](bridge-tests.txt) · [RoadKit](roadkit-tests.txt) · [MCP](mcp-tests.txt)

## 游戏资产与取证范围

Shipping EXE 在开发开始及退出时的 SHA-256 均为 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`。三次安装均为 0 改动、0 缺失、26 新增，每次核对工作树 NativeDll 和 Lua 文件字节。三次卸载均为 0/0/0。最终游戏进程、桥接管道、中继计数均为零，游戏操作权已交回并转给 WP4。[开发前 SHA](exe-before.txt) · [入场基线](before.txt) · [首次安装](installed.txt) · [首次文件](installed-files.json) · [首次卸载](interim-clean.txt) · [修复安装](integrated-installed.txt) · [修复文件](integrated-files.json) · [修复卸载](integrated-clean.txt) · [最终安装](final-installed.txt) · [最终文件](final-files.json) · [最终卸载](final-clean.txt) · [退出状态](final-idle.json)

四份用户目录均由 `tools/dev-env.ps1 -StartGame` 创建。三个短匝道档各显式保存一次，均为原生「百里坦途_05_01」的 `Manual_1.dsarchive`。长匝道拒绝档没有手动存档。全部任务记录、存档路径、大小和 SHA-256 列入清单。二进制留在工作树的 `build/test-user-*`。每档的 `receipts.jsonl.gz` 无损保留完整请求与响应，`snapshot.json` 摘取写操作、审查及验收断言。[存档清单](archive-manifest.json) · [实机驱动](../../../tools/wp3-feedback-live.mjs)
