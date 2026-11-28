# 第二阶段 MCP 桥接验收审查

> 2026-11-28 · 审查方 Claude（claude-opus-5-5）· 对象：`main` b305e65 及[第二阶段报告](DEVELOPMENT-REPORT.md)
> 交叉讨论：Foreman 计划 `20261128-170543-h00o`（gpt-6.2-sol、gemini-4-neon、gpt-6.2-astra）。[决策记录](../../briefs/05-phase3-decision.md)

## 结论：有条件验收

第二阶段交付的 MCP 能读取并驱动游戏原生的道路编辑和横断面系统，正向能力有实机证据。但对项目目标“让 agent 建出符合游戏标准的道路”而言，还有两类关键缺口：一是 agent 拿不到可强制处理的游戏反馈，二是 agent 无法在多次迭代中持续写入。这些缺口转入第三阶段，见 [MCP-PLAN v2.0](../phase3/MCP-PLAN-v2.0.md)。

## 复核结果

| 项 | 结果 | 依据 |
|---|---|---|
| 离线构建与测试 | 本次复跑 `tools/dev-env.ps1`：桥接 11/11、roadkit 1/1、MCP 41/41，与报告一致 | 本次运行日志（主机临时目录，未入库） |
| 游戏构建 | EXE SHA-256 仍为 `7ead11e2…f6d`，Steam buildid 26976905，与版本契约一致 | `certutil` 复核 |
| 卸载状态 | 游戏 `Win64` 目录没有 UE4SS 或桥接文件；基线核对为 `CHANGED 0 MISSING 0 ADDED 0` | [卸载核验](../../evidence/mcp/WP8/uninstalled.txt) |
| 21 个工具的实机成功 | 证据链完整，同一轮场景全部成功 | [run-D0hTIm](../../evidence/mcp/WP7/run-D0hTIm/summary.json) |
| 负向验收 | 真实拒绝 1/3；建路和分流都没有拿到原生拒绝。报告如实标为未达成 | 第二阶段报告 |

## 缺陷（按严重程度）

1. **高｜写入生效但游戏有警告时，不算错误，也不分级。** `road_diverge` 建成 30 m 匝道，游戏显示“匝道长度不足”，MCP 返回 `isError:false`，原文只放在 `game_messages` 里（[回执第 22 行](../../evidence/mcp/WP4/run-9ppre9/receipts.jsonl) · [截图](../../evidence/mcp/WP4/run-9ppre9/img_short_ramp_warning.jpg)）。`game_messages.lua` 的 `api.finish` 只在失败路径调用 `correlate()`，所以成功路径上未配对的 `DSTools:Warning` 被丢弃；`DSTools:Error` 没有挂钩子。
2. **高｜游戏自带的设计评估未接入。** 反射中有每条道路的 `FCloRoad.Logs_DesignStandard`（`UCloRoadLib::GetLog_DesignStandard`）、`URoadQualityBPLib::GetAllRoadQualityItems`、带 `ERoadMetricDisplayState{Normal,Warning,Error}` 的 `UUserWidget_GeoInfo::SetMetricItems`、`m_WC_FailInfo`，以及 DesignValidation 车辆试验（`DesignAcceptance`、`ProblemCards`）。这些都是游戏自己判断“是否符合标准”的直接来源，第二阶段都没有使用（`probe/dumps/7ead11e2/DSGame.hpp:366, 4628, 5977, 6292, 3954, 5534`）。
3. **高｜7 个备份槽耗尽后写入锁死。** 每次写入都要占用一个空手动槽（`src/bridge/lua/road_edit.lua:420-431`，槽 0–6）。agent 迭代约 6 次后就会返回“原生写入所需的空存档槽不足”。
4. **高｜重载存档后无法写入。** `in_world()` 枚举到多个编辑对象，返回 `E_GAME_STATE`（`road_edit.lua:15-29`，[run-xXOZ6V](../../evidence/mcp/WP7/run-xXOZ6V/summary.json)）。游戏自己的蓝图通过静态函数 `ARoadBuildingActor::RoadBuilding()` 取编辑器。
5. **中｜负向验收欠项。** 建路和分流的原生拒绝只有静态依据。“匝道长度不足”（实测）和“匝道的长度不够”（静态字面量）属于不同分支，现有静态分析解释不了实测提示。
6. **中｜能力缺口。** 没有入口匝道合流；不能修改已建道路的线形或纵断面；`dry_run` 不经过游戏判定；撤销只实测过撤销建路；`traffic_verify` 对新匝道报告 `unavailable_road_ids`。
7. **低｜前台点击建路的端点偏差超过 1 m**（请求 (140, −160)，读回 (140.885, −161.017)），对精细匝道和曲线不利。

## 可优化之处

- 写入回执把“世界变化”和“游戏反馈”分开，加入 `operation_id`，以便断线后查询而不是重放写入。
- 在 MCP 文本块开头突出游戏反馈原文；在工具说明中写明遇到反馈时应修正而不是原地重建。
- 把 `FRouteConstraintCheckResult` 降为静态排查项：它在 ObjectDump 中没有任何引用，不值得作为主线投入。
- 预览能力复用现有状态机中从读到 `preview_id` 到提交之间的部分（`road_edit.lua` 约 1251–1273 行），并复用已有的取消与读回核验。

## 去向

以上各项都已写入 [MCP-PLAN v2.0](../phase3/MCP-PLAN-v2.0.md) 的 §2 缺陷表和 WP1–WP8。第二阶段 WP1、WP4、WP5、WP6 未达成的负向验收，保留原通过条件，转入第三阶段 WP6。
