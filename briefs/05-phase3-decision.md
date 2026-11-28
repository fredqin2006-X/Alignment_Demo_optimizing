# 第三阶段计划讨论：决策记录（2026-11-28）

议题见 [05-phase3-discussion.md](05-phase3-discussion.md)。Foreman 计划 `20261128-170543-h00o`，组 `phase3-plan-1128`，等级 complex，普通模式，一轮。三个外部席的结论基本一致，所以没有进行第二轮。

| 席位 | 模型 · 推理强度 | run_id | 用时 | 用量 |
|---|---|---|---|---|
| Claude Code（自评） | claude-opus-5-5 | 20261128-170552-o5r5 | — | 不统计 |
| 1 | gpt-6.2-sol · high | 20261128-170602-qvjt | 363 s | 输出 9,365 tok，$0.28 |
| 2 | gemini-4-neon（opencode）· high | 20261128-170611-v595 | 392 s | 输入 2.29 M / 输出 13,139 tok，$2.11 |
| 3 | gpt-6.2-astra · high | 20261128-170610-g3en | 326 s | 输入 190 k / 输出 6,288 tok，$0.69 |

glm-5.3 缺席：CodeBuddy 因用户 settings.json 中的 hooks 无法启动。

## 各方观点与去留

**Claude Code（自评）**
- P1 ⚠ 写入已生效但有游戏反馈时，直接返回 `isError:true`（E_GAME_WARNED）。部分接受：三方都指出，对已生效的写入报错，会诱使 agent 盲目重试、重复建路（类似 `run-Lj5MAD` 撞上已有匝道）。改为写入回执标“已生效 + 反馈待处理”，把“算错误”放到交付门禁上（见最终方案 §1）。
- P2 ❌ 拿不到结构化等级时，把请求期间的所有提示都算作问题。拒绝：这等于桥接替原文补造等级。改为标 `native_severity: null`（等级未知），在门禁中按“待处理”对待。
- P3 ❌ 以 `FRouteConstraintCheckResult` 为主线。拒绝：gemini 和 astra 复核 ObjectDump，该结构除自身定义外没有任何引用，也没有加载的 DataTable。降为低成本静态排查项。
- P4 ✅ 接入车辆试验 DesignValidation。
- P5 ✅ 驱动原生预览，收集反馈后取消，作为提交前预检。
- P6 ⚠ 增加 `road_merge`：先侦察原生入口，再决定是否纳入。
- P7 ⚠ 改写负向验收口径：第二阶段欠下的“三种真实拒绝”单独保留，不用警告样本抵扣（astra）。
- P8 ✅ 修复重载后无法写入。

**gpt-6.2-astra**
- P1 ✅ 回执拆成三部分：世界变更 `effect`、游戏反馈 `feedback`、处理状态 `review_state`，并附 `operation_id`，支持重查、防止重放。
- P2 ✅ §1 补充条文：可以透传游戏实际产生的等级和结论；不得从文案、日志级别、阈值表或“没看到提示”推导等级；策略状态与游戏原判分开表示。
- P3 ✅ 第二阶段的负向欠项保留原通过条件；第三阶段另外验收“修正后复评”。
- P4 ✅ 车辆试验把握较高：ObjectDump 中 `GetEvaluation` / `GetSnapshot` 有结构返回属性（hpp 把它们导成了 void）。
- P5 ✅ 预览在 `preview_id` 与 `submit` 之间分支，占用单写者。正常、超时、断线三种退出后都要核对历史游标、选区和待同步状态；清理结果不明时，禁止下一次写入。
- P6 ⚠ 从活动 Pawn 或控制器追到正在使用的 builder。部分接受：gemini 给出的静态入口 `ARoadBuildingActor::RoadBuilding()` 更具体，以它为首选，astra 的交叉读回作为校验。
- P7 ✅ 锁定一个构建、一张图、一条可修正路径；多关卡、跨版本写入、桥隧、交叉口等推迟。

**gpt-6.2-sol**
- P1 ✅ 保留道路，由受检交付先处理反馈（与 astra P1 相同）。
- P2 ✅ 先定义“符合游戏标准”的评估范围。只有拿到正向原生证据的范围才报告通过；空提示、截断、未评估都不能推定为通过。
- P3 ✅ §1 补充条文（与 astra P2 相同，合并）。
- P4 ✅ 静态字面量“匝道的长度不够”和实测“匝道长度不足”是两条分支，需要分别取证。
- P5 ✅ 反射里有 `WarnMinSpiralLength`、`BlockMinSpiralLength`，却没有 `SevereWarnMinSpiralLength`。字段存在只说明类型已注册，不说明系统在运行。
- P6 ✅ 分阶段工作包加门禁：真实拒绝取证、重载续写和修复路径是本期必做。
- P7 ✅ 实测目标 agent 宿主对 `isError` 和超时的处理（是否自动重试），纳入测试矩阵。

**gemini-4-neon**（以下事实均已在 `probe/dumps/7ead11e2/` 和源码中逐条核实）
- P1 ✅ 双轨反馈：默认 `applied_with_game_feedback`，严格模式在预览阶段拦截并返回 isError（与 astra P1 相同）。
- P2 ✅ 已反射、可直接调用的原生评估：
  - `FCloRoad.Logs_DesignStandard`（hpp:366），每条道路自带设计规范日志，可用 `UCloRoadLib::GetLog_DesignStandard(InRoadId, OutLogs)`（hpp:4628）读取；
  - `URoadQualityBPLib::GetAllRoadQualityItems(DualIDs)`（hpp:5977），返回 `FRoadQualityInfo{Name, Description, Unit, Value, Score}`；
  - `UUserWidget_GeoInfo::SetMetricItems`（hpp:6292）带 `ERoadMetricDisplayState{Normal, Warning, Error}`（enums:663）；
  - `ARoadBuildingActor.m_WC_FailInfo`（hpp:3954）。
- P3 ✅ 路线约束结构零引用，降级处理（与 Claude P3 的拒绝理由相同）。
- P4 ✅ **现有缺陷**：`game_messages.lua` 在成功路径上只输出 `matched` 的 `DSTools:Warning`，而 `correlate()` 只在失败路径运行，所以成功时这类警告会被丢弃。`DSTools:Error`（hpp:5461）没有挂钩子。
- P5 ✅ 重载歧义的根源是 `road_edit.lua:15-29` 的 `in_world()` 枚举 `FindAllOf`。游戏自己的蓝图通过静态函数 `ARoadBuildingActor::RoadBuilding(ESuccessOrFail&)`（hpp:3993）取编辑器。
- P6 ✅ **现有缺陷**：`road_edit.lua:421-431` 每次写入都要占用一个空手动槽，一共只有 7 个（0–6）。agent 迭代约 6 次就会被 `E_GAME_STATE` 锁死。
- P7 ⚠ 新增 `road_merge` 和纵断面编辑：合流在侦察到原生入口后纳入；纵断面编辑只在修复路径确实需要时纳入（`ExecuteAutoElevation`、`SetElevationPoint_R` 入口已存在）。
- P8 ❌ 把写入从单哈希锁放宽为运行期反射自检。拒绝：超出本期范围，与版本契约原则冲突，推迟。
- P9 ⚠ 开放第二个关卡：只在负向取证确实需要时开放。
- P10 ✅ 前台点击建路的端点偏差超过 1 m（请求 (140, −160)，读回 (140.885, −161.017)，`run-9ppre9` 第 18 行请求、第 20 行读回）。
- P11 ⚠ 只读透传 `GetRoadDesignStandardByTemplate`（hpp:5825）作为参考：允许，优先级低。

## 最终方案（与 Claude Code 初始方案的差别）

1. **反馈模型改了**：写入回执不再因为警告就返回 isError，改为 `effect` + `feedback[]` + `review_state`，并加 `operation_id`。“算作错误”在两处落实：（a）新的交付门禁工具（暂名 `design_review`），在仍有待处理游戏反馈或评估不通过时返回 `isError:true`；（b）调用方显式选择严格预览模式时，预览阶段发现反馈就取消提交并报错，此时没有副作用。提示原文放在文本块开头，让 agent 无法忽略。
2. **评估来源改了**：主线从 `FRouteConstraintCheckResult` 换成已反射的 `Logs_DesignStandard`、`RoadQuality`、`GeoInfo` 指标等级和车辆试验。路线约束结构降为静态排查项。
3. **新增两项现有缺陷**：成功路径丢弃 Warning；7 个备份槽耗尽。
4. 修复重载续写时，首选 `RoadBuilding()` 静态入口。

## 用户决定（2026-11-28）

- 写入生效但游戏显示警告：不算写入错误，回执附可用来改进建造路径的告警反馈；由 `design_review` 门禁和可选严格预览报错（计划 §6 U3）。
- 备份：只在请求时备份，`backup: "none" | "slot"`，默认 `none`（U4）。注意：这与讨论中推荐的“复用桥接专用槽”不同，按用户选择执行。
- 入口合流：有原生入口时必做（U5）。
- 按本记录整合，写入 `docs/MCP-PLAN.md` v2.0，并修订 §1（U6）。
