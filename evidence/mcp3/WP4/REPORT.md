# WP4 离线候选与实机验收进度

2026-11-28 从 G2 与 WP2 基线 `7c901a3` 开发。离线读取 Shipping EXE 得到 SHA-256 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`。候选构建契约仅在该 SHA 的 MapLevel05 增加四个 WP4 工具。实机时段当前由 WP3 占用。

## 离线验证

| 检查 | 结果 |
|---|---|
| CMake 构建候选 DLL、CTest bridge | 12/12，通过实录回放和身份、超时等变体 |
| CMake 构建 roadkit、CTest | 1/1 |
| TypeScript 编译、生成协议、Vitest | 44/44，含候选构建上公开 MCP 工具的模拟管道回执 |
| `node --test probe/tests/phase3-trial.test.mjs` | 6/6，覆盖建造返回、运行级 Passed/Failed、主动中止、抢先完成、超时和历史 RunId 不符 |
| PowerShell 场景助手与 CLI | 语法解析通过，`--help` 通过 |

原生锚点来自 [WP1 实录](../WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl)。`evaluation` 记录中的工程量、七项质量及日志分别读取；回放还注入独立读取失败。`exercise_start_before` 的 RunId 1 为 VehicleFailed，DesignAcceptance 2，问题卡保留原文。`exercise_start_after` 与 `exercise_abort_after` 记录原生返回的新 RunId 2 和 OperatorAbort。离线 Completed/Passed、超时后晚到的 Passed 和世界/车辆复用 RunId 使用可控变体；均保留其证据类型。[Lua 回归](../../../src/bridge/tests/assessment.lua)

## WP3 固定版本集成

WP4 独立提交 `3c302ac` 后合并 WP3 `2cdf44c`。从最终 TypeScript 源码重新生成公开协议，按方法比较得到 WP3 全部 25 个协议项（含握手）和 WP4 新增 4 项完全一致。试验写入使用操作台账，逐路写入继续经过 WP3 的评审台账。候选构建同时包含 `design_review` 和 `feedback_ack`。按父执行方指示继续合入 WP3 后续提交 `568d3e2`，保留未解决的原生日志及读取失败时的恢复回执。WP4 的回归同时覆盖切换车辆后超时仍有效、原生调用后的读回错误保留返回快照。

集成构建生成的本地 DLL SHA-256 为 `4e5b3cd3f303f4f2a75acc8e0c94dde0a543a031be75ff8d23d9f1bc50636caf`，使用本目录的候选契约。集成离线结果为 bridge 13/13、MCP 45/45、roadkit 1/1、场景 7/7。[bridge](bridge-integrated.txt) · [MCP](mcp-integrated.txt) · [roadkit](roadkit-integrated.txt) · [场景](scenario-integrated.txt)

## WP7 同会话入口

从含测试道路的 MapLevel05 建造世界运行。CLI 使用当前会话 PID 绑定的 relay，生成独立的 `evidence/mcp3/WP4/run-*/receipts.jsonl`。已持有连接的 WP7 runner 直接导入 `runTrialScenario({call, windowAction, record}, mode, expected)`，复用同一 SDK 客户端。调用者通过 `call(name,args)` 返回 SDK 工具回执，通过 `windowAction(action)` 调用现有 PID/UserDir 绑定助手。[场景代码](../../../probe/phase3-trial.mjs)

```powershell
node probe/phase3-trial.mjs $UserDir $GamePid $RelayName abort
node probe/phase3-trial.mjs $UserDir $GamePid $RelayName finish passed
node probe/phase3-trial.mjs $UserDir $GamePid $RelayName finish failed
```

WP1 窗口输入采用客户区归一化坐标。09:37:19 UTC 点 (0.981,0.982)，09:37:32 点 (0.301,0.614)，09:37:44 与 09:38:15 分别点 (0.440,0.566)、(0.451,0.570)。退出时 09:40:00 按 B，09:40:26 点 (0.575,0.876) 返回建造。场景助手按窗口颜色核对确认框和黄色重新设计按钮。试验启动只发一次公开工具请求。退出前以无参 get 直接读取原生组件终态。返回后分别查询当前车辆和指定运行，记录当前车辆是否还能读取，逐字段比对归档中的身份、原生 RunId、全部快照、独立评估、覆盖范围、结论，并读取建造角色和道路编号集合。[WP1 输入与原始时间](../WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/ui.jsonl)

## 实机门禁

同一新档经公开 MCP 读到了主线、短出口、大纵坡和急弯的七项指标。各路的最大纵坡依次为 0.864%、3.864%、13.860%、0.787%。短出口的最小转弯半径为 10.023 m，急弯为 36.976 m。游戏的工程竣工界面显示全图最大纵坡 14%、最小半径 10 m、最短坡长 5 m，与本档逐路值汇总后按 UI 精度一致。[逐路回执，第 24、46、48、50 行](resumed-live/test-user-d02af593-6f87-44dc-8a87-3a213921351f-receipts.jsonl.gz) · [同档四路截图](resumed-live/img_quality_roads.jpg) · [同档工程指标画面](resumed-live/img_quality_summary.jpg)

| 车辆试验 | 结果 |
|---|---|
| 主动中止与返回 | 原生终态 `RunState=5`、`EndReason=7`、`DesignAcceptance=0`。回到建造后按桥接 Run ID 读取历史，终态快照及原生评估与退出前一致。[第 9–16 行](resumed-live/run-kBhxsg-receipts.jsonl.gz) |
| 故障及问题卡 | 约 3.01 秒后车辆仍近乎静止，`EndReason=8`、`DesignAcceptance=2`，问题卡原文 `Stuck S1 v=0 peakLat=0cm`。本轮预期取得 `Passed`，实际为 `Failed`。[第 14–22 行](resumed-live/run-zklduV-receipts.jsonl.gz) |
| 旧运行 | 新车辆重新使用原生 Run ID 1 时，旧桥接 ID 的中止调用返回 `E_NOT_FOUND`；按旧 ID 可查历史。新旧运行均未被误判为通过。[第 67–70、83–96 行](resumed-live/test-user-d02af593-6f87-44dc-8a87-3a213921351f-receipts.jsonl.gz) |
| 通过及超时 | 正常道路的原生 `Passed` 和实机车辆超时仍未达成。离线夹具覆盖迟到的通过结果、超时后的中止和历史查询。 |

`NearbyOd/0` 属于本次车辆试验，道路版本归属未知。严格预览仍关闭，原生取消证据见 [WP1 侦察](../../../probe/PHASE3-RECON.md)。两次运行的原始记录和存档哈希见 [来源清单](resumed-live/source-manifest.json)。中断后的隔离游戏与中继已退出，卸载比较结果为 0 改动、0 缺失、0 新增。[卸载记录](resumed-live/final-clean.txt)
