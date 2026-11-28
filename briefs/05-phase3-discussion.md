# 议题：ALIGNMENT Demo MCP 第三阶段开发计划

> 只读讨论。项目根目录 `E:\Codex-bulid\Alignment_Demo_optimizing`（git `main`，HEAD `b305e65`）。可以读代码、证据和 `probe/dumps/7ead11e2/`（被 git 忽略但在磁盘上），不要改任何文件，不要启动游戏，不要连接管道 `\\.\pipe\alignment-bridge-v1`。

## 1. 背景

项目让 AI agent 通过 MCP 驱动游戏 ALIGNMENT Demo（UE 5.8，Steam build 26976905，EXE SHA-256 `7ead11e2…f6d`）的原生道路编辑和横断面系统。架构：`src/mcp-server`（TS，stdio，zod schema）→ 命名管道 → `src/bridge/native.cpp`（`alignment_native.dll`）→ UE4SS Lua（`src/bridge/lua/*.lua`，在游戏线程调用原生函数、捕获提示、读回）。

第二阶段（计划 `docs/MCP-PLAN.md`，报告 `docs/DEVELOPMENT-REPORT-phase2.md`）已经交付。21 个 MCP 工具在 MapLevel05 实机跑通（`evidence/mcp/WP7/run-D0hTIm/summary.json`）。WP1、WP4、WP5、WP6 的负向验收没有达成：计划要求三种真实游戏拒绝，只拿到一种（“匝道不能单向切换双向”，来自 `cross_section_apply`）。

**最终目标（用户原话的意思）**：让 AI agent 用这个 MCP 建出**符合游戏标准**的道路。

## 2. 用户提出的核心问题

游戏遇到不合规的道路时，往往不直接拒绝生成，而是建好路，再显示一条提示，例如“合流距离太短”。用户认为这也应该算错误，因为 agent 需要知道自己建的路不合游戏标准。用户问这种反馈现在有没有。

## 3. 已核实的事实（请自行复核）

### 3.1 当前怎样处理“建成了但有提示”

- `evidence/mcp/WP4/run-9ppre9/receipts.jsonl`：`road_diverge` 成功创建匝道 1（长约 30.07 m），游戏画面显示“匝道长度不足”（`img_short_ramp_warning.jpg`）。MCP 返回 `isError:false`，回执是 `{"game_messages":[{"source":"show_tip","message":"匝道长度不足","duration":2.5,...}],"backup":...,"ramp_road_id":"1",...}`。道路保留，没有回滚。
- `src/bridge/lua/game_messages.lua` 的 `api.finish`：操作成功时，所有提示原样放进 `result.game_messages`，不分等级。只有操作失败，而且读回无变化（`E_NOT_APPLIED`）或保存被拒时，才在 `correlate()` 中把显示的提示与 `DSTools:Warning` 钩子配对，升级为 `E_GAME_REJECTED`。`key_change_refusal` 表只写了三条横断面拒绝原文。
- `docs/PROTOCOL.md` 第 65 行：“单按钮框、一般提示及日志警告均不足以认定游戏拒绝。”
- `src/mcp-server/src/index.ts`：成功时文本块是回执 JSON，`isError` 为 false。成功和失败的 schema 是 `anyOf`。
- 静态分析（`evidence/mcp/WP6/showtip-reachability.md`）找到的字面量是“匝道的长度不够”，和实测显示的“匝道长度不足”不是同一句，说明至少有两条不同的分支。

### 3.2 游戏自带的分级约束系统（第二阶段没有接入）

`probe/dumps/7ead11e2/DSGame.hpp`、`DSGame_enums.hpp` 和 `UE4SS_ObjectDump.txt` 中可以看到：

- `enum ERouteConstraintSeverity { Pass=0, Assist=1, Warning=2, SevereWarning=3, Block=4 }`（enums 第 718 行）。
- `struct FRouteConstraintCheckResult { Severity; ConstraintProfileId; RuleId; Message; StartStation; EndStation; CurrentValue; RequiredValue; SuggestedFix }`（hpp 第 2514 行）。
- `FRouteConstraintProfileRow`（DataTable 行）：`ProfileName`、`DesignSpeed`，以及 `Warn*`、`SevereWarn*` 和 `Block*` 三档阈值（MinRadius、MaxGradePct、MinSpiralLength、MinElementLength）。另有 `MinPIInterval`、`MinCurveAngleDeg`、`MinReverseCurveTangent`、`WarnStoppingSightDistance`、`WidthTransitionFactor`、`ConnectionPolicy`、`RecommendedAction`、`Description`。
- `FRoadTemplateConstraintMappingRow`：横断面模板 `TypeCode` 对应 `ConstraintProfileId`。
- 反射 hpp 里**没有**直接以 `FRouteConstraintCheckResult` 作参数或返回值的 UFunction。结果可能只在原生 C++ 内部产生或经蓝图传递，入口未定位。第一阶段 `probe/REPORT.md` 第 25 行记录：当时在活动关卡中没有找到 `RouteConstraintProfileRow` 的 DataTable（旧版本）。
- 其他原生评估：`UDSVehicleTrialRunComponent`（hpp 约第 5534 行），含 `StartTrial`、`StartNearbyOdValidationTrial`、`ConfigureTrial(FDSVehicleTrialSpec)`、`GetEvaluation`、`JumpToProblemCard`。结果 `FDSVehicleTrialEvaluation` 有 `DesignAcceptance {NotEvaluated, Passed, Failed}`、`ProblemCards`（Kind 为 LateralDeparture、Airborne、Flipped、SevereImpact 或 Stuck，另含里程、`Summary`）和 `WorstIntervals`。`EDSVehicleTrialGoal` 有 `DesignValidation`。
- 还有：`FRBRules { bAllowGeoSpecialOps, bEnforceForbidArea, Max_DirectConnectionDis }`，`FRoadSlopeRuleResult` / `FSlopeRuleResult`（边坡规则），以及 `ShowVerifyScore(bool)`、`m_ProjectScore`、`m_RatingScore`。

### 3.3 第二阶段的其他缺口（来自报告和代码）

1. 负向验收：`road_create`、`road_diverge` 都没有拿到原生拒绝回执。`道路穿过禁区{0}`、`该道路不允许创建匝道`、`道路存在不连续线元` 等分支只有静态证据。
2. **重载存档后无法写入**：重载后，换模板预检发现世界里有多个原生编辑对象，返回 `E_GAME_STATE`（`evidence/mcp/WP7/run-xXOZ6V/summary.json`）。agent 无法在已有存档上继续编辑。
3. 只开放 `MapLevel05` 一个关卡（`src/bridge/build-contracts.json`）。
4. 建路和分流依赖前台窗口里的 Pawn 鼠标点击。直接调 `CreateGeo(true)` 不出预览（`E_NOT_APPLIED`）。
5. `edit_undo` 只实测过撤销建路。
6. `traffic_verify` 对新匝道返回 `unavailable_road_ids`，快照有缺项。
7. 横断面只能整条道路换模板，没有按里程区间套用，也没有横断面专用撤销。
8. 没有合流（入口匝道）工具，只有 `road_diverge`。没有修改已有道路线形（拖动控制点）、纵断面、桥隧、交叉口的工具。
9. `dry_run` 只检查接入前提，不经过游戏判定，agent 不提交就拿不到游戏的意见。
10. 版本契约钉在一个 EXE 哈希上，游戏一更新写入就关闭。

### 3.4 不能违反的约束（`docs/MCP-PLAN.md` §1，用户已定）

- MCP 和桥接**不做自己的合规判定**：不按国标、项目规则或数据表自行检查、拒绝或警告。合规与否由游戏判定。游戏的文字原样返回，不翻译，不改写。
- 不改游戏资产文件，只用可卸载的 UE4SS mod 和桥接。
- 测试直接在游戏本体上进行，只用新建存档，不碰玩家已有存档。安装和卸载都要对照基线清单。
- 写入优先调用原生函数，模拟输入要写明原因。
- 管道 v1 同时只服务一个客户端，实机任务只能串行。

## 4. 请回答

1. **“建成但有提示”怎样算错误**：在不违反 §3.4 第一条（不自己判合规）的前提下，MCP 应该如何把这类游戏反馈交给 agent，让 agent 必须处理？请比较不同处理方式（例如：返回 `isError` 但保留道路；自动用原生撤销或写前备份回滚后再报错；由调用参数选择；其他），并说明分级的依据从哪里来。只有提示文字，没有结构化等级时怎么办？
2. **游戏自带的约束结果**：怎样拿到 `FRouteConstraintCheckResult` 和车辆试验评估这类结构化结果？请给出定位入口的具体侦察方法（静态分析、钩子、DataTable 读取、蓝图），预估可行性，并说明找不到入口时的退路。这些结果适合做成哪些 MCP 工具或回执字段？
3. **提交前预检**：有没有办法让 agent 在提交前就拿到游戏的判定，例如驱动原生预览草稿、收集提示后再取消？这会不会和“不自己判合规”冲突？
4. **第三阶段工作包**：列出你建议的工作包、顺序、依赖、门禁和**可核对的完成标准**。§3.3 的哪些缺口必须在第三阶段解决，哪些可以推迟？理由要围绕最终目标：agent 能建出符合游戏标准的道路。
5. **约束本身**：§3.4 第一条是否需要修订或补充说明（例如把游戏自己的 Warning 等级映射成 MCP 错误算不算“自己判合规”）？如果需要，请写出建议的条文。
6. 你认为议题漏掉了什么，或者问题问错了的地方。

回答按 `position / options / critiques / risks / open_questions / confidence` 的结构给出。结论尽量引用文件路径和行号。
