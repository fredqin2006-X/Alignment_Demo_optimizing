# 第三阶段验收审查

> 2026-11-28 · 审查方 Claude（claude-opus-5-5）· 对象：`main` 065f1c6（文件树与 `mcp3/wp7` 7a73b73 相同）及[第三阶段报告](DEVELOPMENT-REPORT.md)
> Foreman 审查计划 `20261128-211936-dlur`（证据审查，normal）：Claude Code 席 `20261128-211944-os3v`、gpt-6.2-astra（high）`20261128-211952-3rqp`。gemini-4-neon 席两次被提供方限流（429），未交回报告，本审查在这一席上不完整。

## 结论：功能结论成立，不足以签发正式版

第三阶段报告的结论与证据基本相符，“未达成”项也照实写了。但作为“正式版”的依据，还有两类缺口：一是交付门禁拿不到游戏的正向结论，二是恢复路径和发布制品本身没有经过验收。这些缺口全部转入 [v1.0 计划](../v1.0/MCP-PLAN.md) §2。

## 复核结果

| 项 | 结果 | 依据 |
|---|---|---|
| 离线构建与测试 | 本次在该提交复跑 `tools/dev-env.ps1`：桥接 15/15、RoadKit 1/1、MCP 52/52 | 本次运行日志（主机临时目录，未入库） |
| 游戏构建 | EXE SHA-256 仍为 `7EAD11E2…F6D`，Steam buildid 26976905 | `Get-FileHash`、`appmanifest_4782680.acf` |
| C1 离线 79 项 | 成立；79 是离线用例数，不代表 79 次实机成功 | [WP8 测试日志](../../evidence/mcp3/WP8/REPORT.md) |
| C2 按需备份、重载续写、超时查回 | 在所测样本上成立；两份合格档用的是同一长出口几何 | [WP2 报告](../../evidence/mcp3/WP2/live/REPORT.md) |
| C3 告警反馈与原生拒绝 | 成立 | [同轮快照](../../evidence/mcp3/WP3/integrated-snapshot.json) |
| C4 逐路评估与车辆试验 | 部分成立：四路原生数值不同；与界面的对照只有全图三项极值，不是逐路逐指标 | [WP4 报告](../../evidence/mcp3/WP4/REPORT.md) |
| C5 修复路径 | 作为两条修复实例成立；不能证明原生评估通过 | [WP5 报告](../../evidence/mcp3/WP5/REPORT.md) |
| C6 告警语料与拒绝取证 | 三类告警成立；建路、分流拒绝未达成 | [WP6 报告](../../evidence/mcp3/WP6/REPORT.md) |
| C7 30 工具回归与独立 agent | 作为候选构建上的存在性结论成立；两份记录是不同场景，不能合并算成功率 | [WP7 报告](../../evidence/mcp3/WP7/REPORT.md) |
| C8 发布契约与卸载 | 配置与卸载数字成立；发布 DLL 只做过主菜单冒烟 | [WP8 报告](../../evidence/mcp3/WP8/REPORT.md) |

## 缺陷（按严重程度）

1. **高｜生产 `design_review` 拿不到 `passed`。** `src/bridge/native.cpp:406` 调用 `ledger.review` 时不传道路版本绑定的通过证据，`feedback_ledger.hpp:255` 却要求每条请求道路都有；车辆试验覆盖只写 `trial_only`（`vehicle_trial.lua:186`），设计规范日志实机采样全空，正常道路从未取得原生 `Passed`。交付门禁最好的结果是 `issues: []` + `not_evaluated`。
2. **高｜发布 DLL 未经关卡内验收。** WP8 冒烟为 `mode: menu`、`allow_write: false`；30 工具同轮回归跑在 WP7 候选 DLL（哈希不同）上；检查点重载在修复前崩溃过四轮（`evidence/mcp3/WP8/smoke.json`、`evidence/mcp3/WP7/REPORT.md`）。
3. **高｜`reloaded: true` 不保证匝道拓扑恢复。** 检查点只核对道路 ID、模板、长度和平面端点（`road_edit.lua:803、889`），不比对父子连接、方向、里程、车道后继；WP2 有短匝道重载后连接读回为空的反例。
4. **高｜检查点会静默失去重载入口。** 操作回执超过 64 条时，最早的检查点登记被一并丢弃（`native.cpp:571`）；修复依赖检查点，而手动槽只写 0–6 号空槽。
5. **高｜`game_save` 成功但检查点未登记时调用方不知道。** 保存前快照或保存后槽身份读取失败时（`road_edit.lua:1805-1830` 的 `pcall`），回执照常成功，之后重载返回 `E_NOT_FOUND`。
6. **中｜建路、分流原生拒绝仍缺。** MapLevel05 三份测试档无活动禁区或受保护道路；唯一有禁区的 MapLevel04（初见安芸）是教学关，用户已决定不做 MCP 适配。
7. **中｜撤销与预览缺口。** 匝道只能部分撤销，整路模板撤销与严格预览关闭；短匝道重载丢连接的根因未查。
8. **中｜安装维护。** 安装标记固定 `AlignmentBridge 0.1.0`，重复安装只查文件存在；卸载递归删除整个 `ue4ss`（`tools/install-bridge.ps1:27-36`）。
9. **中｜游戏更新后的行为没有验证与流程。** 未知 EXE 写入返回 `E_VERSION_MISMATCH`，但 Clean 核验用固定基线，更新后按设计失败。
10. **低｜能力声明不一致。** `tools/list` 只按能力过滤 `game_reload_checkpoint`，发布构建仍列出未开放的 `vehicle_trial_start/abort`（`src/mcp-server/src/index.ts:41-43`，v1.0 讨论中由 gpt-6.2-sol 指出、主持方核实）。

主持方原报告中“车辆试验 `Stuck` 是试验起点或路线设置问题”属于推测，没有原生证据，只部分采纳，转为 v1.0 WP1 的诊断项。

## 去向

以上各项写入 [MCP-PLAN v1.0](../v1.0/MCP-PLAN.md) §2 的 D1–D12，并分配到 WP0–WP6。
