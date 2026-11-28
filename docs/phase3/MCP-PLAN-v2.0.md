# ALIGNMENT Demo：游戏 MCP 接入开发计划（第三阶段）

> 版本 v2.0 · 2026-11-28 · 作者 Claude（claude-opus-5-5）· 基线提交 `main` b305e65
> **本文是项目唯一的开发计划。** v1.2（第二阶段，WP0–WP8）已结束，全文保留在 git 历史（`b305e65:docs/MCP-PLAN.md`），结果见[第二阶段报告](../phase2/DEVELOPMENT-REPORT.md)、[第二阶段验收审查](../phase2/ACCEPTANCE-REVIEW-1128.md)和本文 §7。
> 每个工作包都按可以直接派给执行方的格式写。派出时附上 §5「执行方通用约束」。本计划经 Foreman 讨论定稿：[议题](../../briefs/05-phase3-discussion.md) · [决策记录](../../briefs/05-phase3-decision.md)。

## 0. 摘要

- **目标**：让 AI agent 经 MCP 建出**符合游戏标准**的道路。agent 需要拿到游戏自己的判定，按判定修正，再让游戏复评，形成闭环。
- **第二阶段留下的核心缺口**：游戏建成道路但给出警告时（实测“匝道长度不足”，`evidence/mcp/WP4/run-9ppre9/receipts.jsonl` 第 22 行），MCP 返回 `isError:false`，警告只放在 `game_messages` 里，没有等级，也没有后续处理要求。成功路径还会丢掉 `DSTools:Warning`。游戏自带的设计规范日志、道路质量评分、指标等级和车辆试验都还没有接入。
- **第三阶段主线**：
  1. 写入回执分开报告“世界变化”和“游戏反馈”。写入生效但游戏有警告时，回执带上告警反馈，供 agent 改进建造路径；
  2. 新增交付门禁 `design_review`：还有未处理的游戏反馈或评估不通过时，返回 `isError:true`；
  3. 接入游戏原生评估（设计规范日志、质量评分、指标等级、车辆试验）和原生预览预检；
  4. 拆除阻塞 agent 迭代的两个基础缺陷：7 个备份槽耗尽，以及重载后不能写入；
  5. 找到原生入口时增加入口匝道合流 `road_merge`；
  6. 由真实 agent 完成“建错 → 收到反馈 → 修正 → 游戏复评 → 保存重载 → 继续编辑”的端到端验收。
- **顺序**：WP1 侦察 → G2 门禁 → WP2 基础修复与 WP3 反馈模型并行 → WP4 评估与预览、WP5 合流与修复路径 → WP6 负向取证 → WP7 端到端验收 → WP8 文档收尾（§4）。
- **范围**：只针对一个构建（EXE `7ead11e2…`，Steam build 26976905）和一张图（MapLevel05），先打通一条可修正路径。推迟的事项见 §4 末尾。

## 1. 原则（所有工作包必须遵守）

1. **只接入游戏操作。** MCP 工具做四件事：读取游戏状态，调用游戏原生操作，调用游戏原生评估，读回结果。不自建规划器，不替游戏计算道路几何或车道布置。
2. **合规判定只来自游戏（v2.0 修订）。** 道路是否满足标准、问题的等级，只以当前游戏对指定对象实际产生的原生结果为准。
   - **允许**：调用游戏的原生评估、预览和试验；逐字透传游戏原文、原生等级或枚举、规则或指标标识、里程与数值，以及游戏给出的建议原文；按本文公开的协议规则（§3.3），根据这些原生结果把反馈标为“待处理”，或让 `design_review` 和严格预览返回工具错误；只读透传游戏自带的设计标准表供 agent 参考。
   - **禁止**：依据外部规范、项目自定义规则或自行读取的数据表阈值做计算、拦截、警告或改写请求；根据提示文义、日志级别或“没看到提示”推导等级或通过结论。没有原生等级的反馈一律写 `native_severity: null`（等级未知）。空提示、截断、未评估和评估过期都不能推定为通过。
   - **分开报告**：操作的生效状态（`effect`）与评估状态（`review_state`）分开报告。已写入世界且未回滚的操作，不得报成未生效的错误。
3. **游戏拒绝时原样返回**（沿用 v1.2）。`E_GAME_REJECTED` 只用于证据确凿的原生拒绝，`message` 是游戏原文，不翻译、不改写、不拼接说明。游戏没有提示、操作也没有生效时返回 `E_NOT_APPLIED`。
4. **允许的桥接自检只限于“接入正确性”**：参数格式、目标存在、关卡与编辑器状态、版本契约、单写者、超时、操作范围、预览清理是否完整。“桥接尚未适配”返回 `E_GAME_STATE`，不得写成规范理由。
5. **不改动游戏资产文件**（exe、pak/ucas/utoc、美术资源、数据表等游戏自带文件）。接入只通过独立加载、可完整卸载的 UE4SS mod 和桥接完成。
6. **写入优先调用原生函数**（UFunction 或已定位的原生入口）。只在找不到原生入口时才模拟键鼠，并在 WP 报告中写明原因。
7. **只对有正向原生证据的范围声称“通过”**。报告和 `design_review` 都要写明：由哪个原生评估器、针对哪些道路及版本、覆盖哪个阶段得出这个结论。

## 2. 现状（2026-11-28，`main` b305e65）

第二阶段交付 21 个 MCP 工具，MapLevel05 一轮实机全部成功，离线测试 53 项通过（本文写作时复跑结果一致）。交付时桥接已卸载，游戏目录与基线清单一致。逐项审查见[第二阶段验收审查](../phase2/ACCEPTANCE-REVIEW-1128.md)，结论为**有条件验收**。第三阶段要解决的缺陷如下：

| # | 缺陷 | 依据 | 处理 |
|---|---|---|---|
| D1 | 写入生效但游戏有警告时 `isError:false`，提示没有等级，也没有处理要求；成功路径丢弃 `DSTools:Warning`；`DSTools:Error` 没有挂钩子 | `src/bridge/lua/game_messages.lua` 的 `api.finish` 只在失败路径调用 `correlate()`，成功路径只输出 `matched` 的警告；`DSGame.hpp:5461` | WP3 |
| D2 | 游戏自带的评估未接入：`FCloRoad.Logs_DesignStandard`、`UCloRoadLib::GetLog_DesignStandard`、`URoadQualityBPLib::GetAllRoadQualityItems`、`UUserWidget_GeoInfo::SetMetricItems`（`ERoadMetricDisplayState{Normal,Warning,Error}`）、`ARoadBuildingActor.m_WC_FailInfo`、`UDSVehicleTrialRunComponent`（DesignValidation） | `probe/dumps/7ead11e2/DSGame.hpp:366, 4628, 5977, 6292, 3954, 5534`；`DSGame_enums.hpp:663` | WP1、WP4 |
| D3 | 每次写入占用一个空手动槽，共 7 个（0–6），agent 迭代约 6 次后写入就被锁死 | `src/bridge/lua/road_edit.lua:421-431` | WP2 |
| D4 | 重载存档后，`in_world()` 枚举到多个原生编辑对象，返回 `E_GAME_STATE`，无法继续编辑 | `road_edit.lua:15-29`；`evidence/mcp/WP7/run-xXOZ6V/summary.json` | WP2 |
| D5 | 负向验收：三种真实拒绝只拿到 1 种；建路和分流都没有原生拒绝回执 | 第二阶段报告“游戏拒绝与未生效” | WP6 |
| D6 | 没有入口匝道合流；`dry_run` 不经过游戏判定 | §2.3 工具表 | WP4、WP5 |
| D7 | 前台点击建路的端点偏差超过 1 m（请求 (140, −160)，读回 (140.885, −161.017)） | `run-9ppre9` 第 18 行请求、第 20 行读回 | WP1 评估，WP4 记录 |
| D8 | 撤销只实测过撤销建路；`traffic_verify` 对新匝道返回 `unavailable_road_ids` | 第二阶段报告 | WP5（只做修复路径用到的部分） |
| D9 | 静态字面量“匝道的长度不够”（提交后的匝道生成失败）和实测显示的“匝道长度不足”不是同一条分支 | `evidence/mcp/WP6/showtip-reachability.md` | WP1 |

`FRouteConstraintCheckResult`、`RouteConstraintProfileRow` 和 `ERouteConstraintSeverity{Pass,Assist,Warning,SevereWarning,Block}` 在反射中存在，但 ObjectDump 里除定义本身外没有任何引用，也没有加载的 DataTable（另见 `probe/REPORT.md:25`）。WP1 只对它们做限时的静态排查，不作为主线。

## 3. 第三阶段协议变更

### 3.1 写入回执（成功分支）

所有写工具（`road_create`、`road_diverge`、`road_merge`、`road_delete`、`cross_section_select`、`cross_section_apply`、`edit_undo`）在成功回执中保留现有字段（包括 `game_messages`，保持兼容），另外加入：

```jsonc
{
  "operation_id": "op-…",                // 桥接分配，可用 operation_get 重查，不会重放写入
  "effect": "applied",                   // applied | partial | unknown（超时或读回不全时）
  "affected_road_ids": ["0", "1"],       // 读回确认的新建或修改道路，含被连接的主线
  "feedback": [                          // 本次写入期间及写后评估中，游戏给出的全部反馈
    {
      "feedback_id": "…",                 // 台账中可由 feedback_ack 引用的稳定 ID
      "source": "show_tip | message_box | tools_warning | tools_error | geo_metric | design_standard_log | fail_info",
      "phase": "preview | submit | post_apply | evaluation | null",
      "message": "匝道长度不足",           // 游戏原文，逐字保留
      "native_severity": null,           // 游戏原生等级（枚举名原样，如 "Warning"）；没有则为 null
      "native_type": "…",                // DSTools:Warning/Error 的 Type、MetricId 等原始标识
      "road_id": "1",                    // 能归属时填；不能归属时为 null，并设 attribution
      "attribution": "operation | road | unattributed",
      "station_start_m": null, "station_end_m": null, "value": null,   // 游戏提供时原样填
      "raw": {}                          // 来源的原始字段
    }
  ],
  "review_state": "clear | pending | not_evaluated",
  "evaluation": { "design_standard_logs": { "1": ["…"] }, "coverage": "…" },  // 写后自动对 affected_road_ids 读取（WP3、WP4）
  "backup": null                         // 只有调用方请求备份时才有值（§3.4）
}
```

**告警反馈（用户要求）**：写入生效但游戏给出警告时，agent 在同一次回执里就能拿到可以用来改进建造路径的信息：哪条道路、哪段里程、哪个原生指标、数值多少、游戏原文是什么，以及游戏给出的建议原文（如有）。MCP 文本块的第一行固定写成 `游戏反馈（已生效，待处理）：` 加上逐条原文和道路 ID，后面再接回执 JSON。这样只读文本的 agent 也不会漏看。`isError` 仍为 `false`，以免 agent 以为写入未生效而在原处重复建路。

### 3.2 G2 定稿的工具契约（2026-11-28）

G2 依据 WP1 的两次原生观测以及 WP2 的两份重载验收档定稿。下表是实现与验收的契约，工具须经过各自工作包验证后才能列入该构建的能力表。[WP1 逐项证据](../../probe/PHASE3-RECON.md) · [WP2 逐笔验收](../../evidence/mcp3/WP2/live/REPORT.md)

| 工具 | 输入 | 回执与覆盖范围 | 工作包 |
|---|---|---|---|
| `operation_get` | `operation_id` | 保留 WP2 实现的 `method`、原始 `receipt` 与 `current_readback`。原回执和当前读回各自保留结果或错误。 | WP2 |
| `game_reload_checkpoint` | 本次游戏会话内成功执行 `game_save` 的 `save_operation_id` | 供 WP7 agent 在公开 MCP 内完成重载。由保存回执定位本关的槽并核对存档身份，调用原生 `LoadGameArchive`。回执关联原保存操作、槽及当前重新载入的道路状态。读回不足时返回效果未知并允许按操作 ID 重查。 | WP7 |
| `design_review` | 可选 `road_ids: string[]`，缺省覆盖本会话改动的道路及其连接道路 | `verdict, issues, accepted_by_caller, coverage`。每项列出反馈 ID、操作 ID、可归属的道路和版本、阶段、游戏原文、原生等级与可用里程。仍有待处理反馈时返回 `E_DESIGN_REVIEW_PENDING` 和 `isError:true`，错误数据保留整份审查。 | WP3 |
| `feedback_ack` | `feedback_id, reason`（非空） | 返回原反馈 ID 及确认理由，按原道路版本列入 `accepted_by_caller`，保留游戏原判。 | WP3 |
| `road_evaluate` | `road_id` | 返回 `road_id, dual_id, design_standard_logs, quality_items, quantity_report, coverage`。各来源标明是否成功读到。质量项保留 Name、Description、Unit、Value、Score。工程量记录实际传入的 DualID，多路共用数据的归属未知。 | WP4 |
| `vehicle_trial_start/get/abort` | 启动用游戏当前车辆的 NearbyOd 原生设定。查询可传 `run_id`，中止必传 `run_id` | 返回运行身份、原生 RunState、EndReason、DesignAcceptance、ProblemCards、WorstIntervals、RouteId、RouteVersion 和覆盖范围。验证活动世界、车辆与 RunId，对旧运行不能中止新的试验。当前 `NearbyOd/0` 仅能归属该次试验。 | WP4 |
| `road_merge` | 主路 `road_id`、`s_nose_m`、`n_before`、`n_main_after`、`n_ramp`、`side`、`ramp_design_speed_kmh`、`ramp_control_points`、`backup`、布尔 `dry_run`，沿用分流输入的单位及可选字段语义 | 返回 §3.1 回执及 `main_road_id, ramp_road_id, native_station_m`，须由原生连接对象证实是入口；方向或持久连接不能证实时须呈现实际读回及其边界。纳入 WP5。 | WP5 |

**预览覆盖。** 保留布尔 `dry_run: true` 的接入预检。建路和分流在取消后仍有待同步道路，换模板也缺少全量恢复证据。所有写工具均不发布 `dry_run: "preview"`、`reject_in_preview` 或相应能力声明，默认按 §3.1 报告已生效写入的反馈。`E_GAME_FEEDBACK` 为保留码。标准表透传目前仅有静态依据，暂缓公开。[取消前后读回](../../probe/PHASE3-RECON.md)

### 3.3 G2 定稿的反馈与交付规则

- 每条反馈有稳定的 `feedback_id`。有道路或操作归属的游戏警告、错误、失败结果或无等级提示进入 `pending`。成功操作中的普通原生确认框作为回执证据保留，其确认动作本身不代表游戏评估。无法归属的提示原样列出，归属标为 `unattributed`。只收到数值、空日志、过期或截断数据时，不能产生通过结论。
- 只从实际捕获的原生结构填写等级与类型。WP1 没有捕获到指标行的 State、约束枚举的结果生产者或可归属的非空失败组件文本。界面可见的数值与描述可作原始数据，等级未知填 null。`Assist` 目前无运行时映射；将来遇到该枚举原值先保留来源和原值并复核，不能自行解释为通过或拦截。
- 阶段按调用和读回时序归属。已进入提交链、尚无写入完成证据的事件记为 `submit`，确认生效后的事件记为 `post_apply`。时序无法判定时保留原事件时间并将阶段记为 null。保存连接、确认框和数值记录应与问题提示分别追踪。
- `clear` 与 `passed` 均需要当前版本、同一道路与对应范围的正向原生证据，`coverage` 记录评估器、道路及版本、阶段。无充分覆盖时取 `not_evaluated`。车辆结果可报告当前 RunId 的 Failed 或 Passed；只有确证覆盖该路版本时才能用于该路审查。
- 当前版本仍有待处理项时，`design_review` 返回 `issues`。确认删除或撤销后释放所移除版本的反馈，道路 ID 复用时须区分版本。修改后需要对新版本重新评估。仅有界面提示时可报告“同一阶段未再观察到”，空日志不能清除仍适用的告警。调用方显式确认后保留理由，结论不能写为 `passed`。重连应能取回同一游戏会话的台账。

### 3.4 写前备份（§6 U4：只在请求时备份）

- 写工具新增参数 `backup: "none" | "slot"`，默认 `none`，不再自动占用存档槽。`slot` 时取一个空手动槽保存。没有空槽就返回 `E_GAME_STATE`，不腾挪已有存档。
- agent 用 `game_save` 自行设检查点。`edit_undo` 优先走原生撤销。从存档恢复（`restored_from`）只在调用方提供了检查点时可用。
- 测试脚本仍然只在隔离的 `-UserDir` 新档中运行（§5 第 2a 条）。

### 3.5 错误码变更

G2 启用 `E_DESIGN_REVIEW_PENDING`。以下两码为原计划的错误码定义，严格预览关闭期间仅前者可返回：`E_DESIGN_REVIEW_PENDING`（只由 `design_review` 返回）和 `E_GAME_FEEDBACK`（只在 `on_game_feedback: "reject_in_preview"` 时，在预览阶段返回，且保证 `submitted:false`）。其余错误码不变。

## 4. 工作包

| WP | 名称 | 需要游戏 | 依赖 | 交付位置 |
|---|---|---|---|---|
| WP1 | 原生评估、预览、合流与编辑器入口侦察 | 是 | 无 | `probe/PHASE3-RECON.md`、`evidence/mcp3/WP1/` |
| G2 | 门禁：定稿工具清单与 schema | — | WP1 | 本文 §3.2、§3.3 更新 |
| WP2 | 基础修复：按需备份、重载续写、操作 ID | 是 | WP1 第 6 项（离线部分可提前） | 代码、`evidence/mcp3/WP2/` |
| WP3 | 反馈模型、捕获修复与 `design_review` | 是 | G2（离线部分可提前） | 代码、`evidence/mcp3/WP3/` |
| WP4 | 原生评估工具、车辆试验与原生预览 | 是 | G2、WP3 | 代码、`evidence/mcp3/WP4/` |
| WP5 | 合流与修复路径 | 是 | G2、WP2 | 代码、`evidence/mcp3/WP5/` |
| WP6 | 负向取证补齐 | 是 | WP3 | `evidence/mcp3/WP6/` |
| WP7 | 端到端 agent 验收 | 是 | WP2–WP6 | 场景、`evidence/mcp3/WP7/` |
| WP8 | 文档、安装与收尾 | 部分 | WP7 | 文档、`evidence/mcp3/WP8/` |

WP2 与 WP3 可以并行开发，WP4 与 WP5 也可以并行开发。但同一时间只能有一个执行方连接游戏管道，所以实机部分一律串行。

---

### WP1 原生评估、预览、合流与编辑器入口侦察（需要游戏）

**目标**：用实测证据回答 G2 需要的问题。只用只读探针，并在新建测试存档中操作，不改桥接的写入逻辑。

**步骤**（每项都要附钩子日志、读回或截图）：
1. **设计规范日志**：分别在正常道路、短匝道（复现 `run-9ppre9`：主线 0 在 160 m 处右侧分流，终点 (113, 15)）、大纵坡和小半径道路上读取 `FCloRoad.Logs_DesignStandard` 和 `UCloRoadLib::GetLog_DesignStandard`。记录：内容何时生成（预览、提交、同步或保存之后）、原文示例、能否按道路 ID 读取。
2. **质量评分**：对同样的道路调用 `URoadQualityBPLib::GetAllRoadQualityItems`、`CalcRoadQuantityReport`。记录：返回值、刷新时机、对匝道是否有效。
3. **指标等级**：给 `UUserWidget_GeoInfo::SetMetricItems` 挂钩子并读 `m_WC_FailInfo`，记录各种情形下的 `MetricId`、`Value` 和 `ERoadMetricDisplayState`。
4. **警告钩子**：复现短匝道时，同时记录 `DSTools:Warning` 和 `DSTools:Error` 的 `Message`/`Type` 原值，以及它们与显示出来的 `ShowTip` 是什么关系。查清“匝道长度不足”和“匝道的长度不够”分别属于哪条分支、处于哪个阶段（D9）。
5. **车辆试验**：在自由建造关卡中，找到持有 `UDSVehicleTrialRunComponent` 的对象（`AFGearVehicleActor.TrialRunComponent` 或游戏界面的发起链）。先观察游戏原生发起一次 DesignValidation，记录真实的 `FDSVehicleTrialSpec`；再用脚本验证 `ConfigureTrial`/`StartTrial` 或 `StartNearbyOdValidationTrial`、`GetSnapshot`/`GetEvaluation`（返回值以 ObjectDump 中的属性为准）、`AbortTrial`。确认 `RouteId`/`RouteVersion` 如何对应道路，以及试验结束后能否无损回到建造模式。
6. **重载后的编辑器**：保存并重载后，验证静态函数 `ARoadBuildingActor::RoadBuilding(ESuccessOrFail&)`（`DSGame.hpp:3993`）是否唯一而稳定地返回游戏正在使用的编辑器，以及 `DSGameLevelSubsystem` 在重载后是否也有多个实例。
7. **合流入口**：在游戏界面里走一遍入口匝道合流（建造面板的 `T_Merge` 图标、`WT_Bt_Merge` 控件），记录触发的 UFunction、参数和原生提示（重点是合流距离类提示的原文），并判断能否不经界面直接调用。
8. **原生预览**：在现有 `road_create`/`road_diverge` 流程读到 `preview_id` 之后、调用 `SubmitDualRoads` 之前停下（`road_edit.lua` 约 1251–1273 行），记录预览阶段出现的反馈，然后调用 `CancelOperate()`。逐项核对道路集合、父路几何与连接、历史游标、选区和待同步状态是否恢复。`cross_section_apply` 在确认框选择取消时做同样的核对。
9. **限时静态排查（不超过 2 小时）**：查 `FRouteConstraintCheckResult`、`RouteConstraintProfileRow` 在 EXE 中的交叉引用，以及 `AAlignmentLabActor`、`bUseAlignmentLabSolver` 的默认值和用途。查清 `SetUseAlignmentLabSolver` 能否让建路脱离前台点击、减少端点偏差（D7）。只记结论，不实现。

**交付**：`probe/PHASE3-RECON.md`（入库）。每项给出结论（“可用：入口、参数、时机”，或“不可用：原因及已查范围”），并链接到 `evidence/mcp3/WP1/`。

**完成标准**：
- 第 1–8 项都有实测结论。第 1、3、4 项至少覆盖正常道路和短匝道两种情形，各有逐字原文。
- 第 6 项给出重载后正确选择编辑器的可行方法，或者证明不可行。
- 第 7 项明确写出“有原生入口”或“只能经界面”。

---

### G2 门禁：定稿工具清单与 schema

由主持方根据 WP1 报告修改本文 §3.2、§3.3：确定每个工具的参数和返回字段、`review_state` 的映射规则（包括 `Assist` 怎么处理）、预览覆盖的阶段，以及 `road_merge` 是否进入 WP5。原则：
- WP1 证实有原生入口和输出的能力才进实现包。只有静态证据的能力不开放。
- 如果没有任何原生评估能对已建道路给出结构化结果，只剩界面提示，就停下来向用户报告，并说明第三阶段能交付到什么程度。

---

### WP2 基础修复：按需备份、重载续写、操作 ID（需要游戏）

**步骤**：
1. 按 §3.4 实现 `backup: "none" | "slot"`，默认 `none`。删除写入时自动调用 `available_save()` 的逻辑，`slot` 时保留原有的空槽检查。更新模拟桥接和测试。
2. 按 WP1 第 6 项的结论改写编辑器选择：首选 `ARoadBuildingActor::RoadBuilding()`，再用道路核心、选区和世界身份交叉读回校验；仍有歧义时停止，返回 `E_GAME_STATE`。`DSGameLevelSubsystem` 的选择按同样方式处理。
3. 加入 `operation_id` 和 `operation_get`：桥接在内存中保留本次游戏会话的写入回执（至少最近 64 条）。超时或读回不全时，`effect` 写 `unknown`，`operation_get` 返回当前读回。MCP 服务在超时后不自动重放写入。

**完成标准**：
- 在一份新建测试档中，连续执行 20 次以上写入（建路、分流、换模板、删除混合），没有因为存档槽不足而中断。只有显式 `backup: "slot"` 的写入会新增存档。
- 两份新建测试档分别做到：保存、重载、继续写入（每种写工具至少一次）、另存、再重载，目标变化正确，非目标道路不变；人为制造歧义的用例仍然拒绝写入。
- 模拟超时后用 `operation_get` 查到真实效果，并且没有重复建路。

---

### WP3 反馈模型、捕获修复与 `design_review`（需要游戏；离线部分可先做）

**步骤**：
1. 修复 `game_messages.lua`：成功路径保留请求期间捕获的全部 `DSTools:Warning`，并把它们与同文的 `ShowTip` 关联标注，而不是丢弃；给 `DSTools:Error` 挂钩子；按 WP1 结论接入 `SetMetricItems` 和 `m_WC_FailInfo` 的捕获。
2. 按 §3.1 组装成功回执：`effect`、`affected_road_ids`、`feedback[]`、`review_state`。写后自动读取 `affected_road_ids` 的设计规范日志，放入 `evaluation`。MCP 文本块的开头按 §3.1 写告警行。
3. 实现 `design_review` 和 `feedback_ack`（§3.2、§3.3）：在桥接或 MCP 服务中维护本次游戏会话的反馈台账，按道路和版本记录；道路被删除、撤销或修改后，旧判定失效。
4. 更新 `docs/PROTOCOL.md`、schema 和模拟桥接。模拟桥接增加“写入生效但带游戏反馈”的可配置样本，例如用 `ALIGNMENT_MOCK_FEEDBACK_METHOD` 返回固定原文“匝道长度不足”。
5. 在 MCP 工具说明中写明：遇到 `review_state: pending` 应先读回并修正，不要原地重建；交付前必须调用 `design_review`。

**完成标准**：
- 实机复现短匝道：回执中 `effect: "applied"`、`ramp_road_id` 正确、`review_state: "pending"`，`feedback` 中有逐字的“匝道长度不足”，与截图一致；如果同时捕获到 `DSTools:Warning`/`Error`，附上它们的 `Type` 原值；`design_review` 返回 `isError:true` 且原文一致。
- 删除这条匝道或把它修正后，再调用 `design_review`，结果不再列出这条反馈（结论按 §3.3 措辞）。
- 第二阶段的真实拒绝（“匝道不能单向切换双向”）仍然返回 `E_GAME_REJECTED`，唯一文本块与原文逐字相同。
- 离线测试覆盖：部分生效、等级未知、提示迟到或截断、无法归属、重复请求和断线重连。

---

### WP4 原生评估工具、车辆试验与原生预览（需要游戏）

G2 已按下列完成标准的取消恢复条件关闭原生预览，第 3、4 步仅保留 WP1 证据和协议中的覆盖说明。

**步骤**：
1. 按 G2 定稿实现 `road_evaluate`，可选实现 `road_design_standard_get`。
2. 实现 `vehicle_trial_start/get/abort`：异步执行，设超时，可以中止；结束后核对已回到建造模式。试验结果绑定 `RouteId/RouteVersion` 和道路版本，道路修改后旧结果失效。
3. 实现 `dry_run: "preview"` 和 `on_game_feedback`（§3.2），覆盖 `road_create`、`road_diverge`、`cross_section_apply`，以及 WP5 实现的 `road_merge`。预览占用单写者；清理结果不明时，禁止下一次写入，直到重新核对。
4. 对同一输入分别预览和正式提交，标注哪些反馈只在提交或生成之后才出现，写进 `docs/PROTOCOL.md` 的预览覆盖说明。

**完成标准**：
- `road_evaluate` 在正常道路和至少两种有问题的道路上返回不同的原生结果，与游戏界面一致。
- 车辆试验在正常道路上拿到 `Passed`，在有问题的道路上拿到 `Failed` 或问题卡；另外测超时、中止、旧 RunId 三种情形，都不能得到本次的 `Passed`。如果 WP1 只证实能读取，就只交付 `vehicle_trial_get`，并在报告中写明原因。
- 预览在正常、超时、断线三种退出下都没有调用 Submit，道路集合和存档槽零变化。`reject_in_preview` 至少演示一次 `E_GAME_FEEDBACK`。如果取消后无法证明状态已恢复，就关闭这项预览能力，在报告中写“未达成”。

---

### WP5 合流与修复路径（需要游戏）

**步骤**：
1. 如果 G2 确认有原生合流入口：实现 `road_merge`，返回与 `road_diverge` 对称的读回（主线、匝道、连接里程）和 §3.1 的反馈；实测至少一种合流距离或长度类游戏反馈，原文逐字一致。如果只能经界面：按 §6 U5 推迟，在报告中写明证据。
2. 修复路径：对 WP3 的短匝道（以及合流反馈样本，若有），至少验证一条从“有反馈”到“反馈消失”的路径。优先用原生撤销，其次用经读回验证的删除后重建，再次用原生的局部编辑。只有修复确实需要时，才引入纵断面编辑（`ExecuteAutoElevation`、`SetElevationPoint_R`）。
3. 扩展 `edit_undo` 的实测覆盖：分流和整路换模板各撤销一次，核对父路几何、车道和连接都恢复；做不到的写明原因，并在能力列表中关闭。
4. 修复用例依赖 `traffic_verify` 时，查清并解决新匝道 `unavailable_road_ids` 的原因（例如原生 OpenDRIVE 刷新），否则改用原生连接对象读回。

**完成标准**：
- 至少一条修复路径实测完成：首次反馈、具体修改、修改前后的几何与拓扑、再次评估无该反馈、保存重载后读回一致。
- `road_merge`（如实现）完成一次成功操作和一次游戏反馈，重载后读回一致。

---

### WP6 负向取证补齐（需要游戏）

**步骤**：
1. 第二阶段欠下的部分：按 `evidence/mcp/WP6/showtip-reachability.md` 的静态依据，为建路和分流各构造一个真实拒绝场景（例如“道路穿过禁区{0}”“该道路不允许创建匝道”）。MapLevel05 无法构造时，可以为负向取证增开一个有禁区或受保护道路的关卡（§6 U6），写入版本契约。
2. 告警语料：用新的反馈模型收集至少三种“生效但有游戏反馈”的样本（短匝道、大纵坡、小半径，或 WP1 发现的其他样本；如有合流，包括合流类）。每种都要有原文、来源、阶段、原生等级（或 null）、截图和读回。

**完成标准**：
- 告警语料三种以上，全部逐字核对。
- 建路和分流的真实拒绝各取得一例，用画面、提交状态、回执和完整读回核对。取不到的，保留“未达成”及原因，不能用告警样本抵扣。

---

### WP7 端到端 agent 验收（需要游戏）

**步骤**：
1. 重写或扩展 `src/mcp-server/src/write-scenario.ts`：从新建存档开始，回归第二阶段的 21 项，再覆盖本阶段的新工具。
2. 真实 agent 验收：由一个独立的 AI agent（例如经 Foreman 派出的 Codex 席位）只通过公开的 MCP 工具完成以下任务：在 MapLevel05 建一条高速主线和一条出口匝道（入口合流在实现时一并做），交付前必须让 `design_review` 不再报 `issues`。任务说明里刻意给出会触发游戏反馈的初始参数（例如短匝道），观察 agent 能否读到告警、修正并复评。全程保存 MCP 调用日志。
3. 记录目标 agent 宿主对 `isError` 和超时的处理（是否自动重试），检查是否出现重复建路。

**完成标准**：
- 21 项回归和新工具在同一轮场景中全部成功，离线测试全部通过。
- 真实 agent 至少一次完成“收到游戏反馈 → 修正 → `design_review` 无 issues → 保存 → 重载 → 继续编辑一次 → 再次 `design_review`”，没有出现重复道路。结论按 §1 第 7 条写明覆盖范围。

---

### WP8 文档、安装与收尾

**步骤**：按最终代码更新 `docs/PROTOCOL.md`、`docs/USER-GUIDE.md`、`README.md`，导出 schema；在游戏本体上复验安装和卸载；写第三阶段开发与验收报告 `docs/DEVELOPMENT-REPORT-phase3.md`；在本文 §7 登记结果。

**完成标准**：文档链接检查通过；卸载后游戏目录与基线清单一致；报告中每个结论都链接到同一次运行的证据。

---

**本阶段推迟**：多关卡开放（负向取证需要时除外）、跨版本自动开放写入或放宽单哈希契约、完全去掉前台输入（WP1 第 9 项只做评估）、按里程区间换横断面及横断面专用撤销、任意线形编辑、桥隧与平面交叉口编辑。

## 5. 执行方通用约束

1. 先读根目录 `Agents.md` 和本文 §1、§3。与本文冲突的旧文档、旧报告一律以本文为准。
2. 测试直接在游戏本体 `F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo` 上进行，不复制游戏。游戏目录里不修改、不删除任何游戏自带文件，只经 `tools/install-bridge.ps1` 添加、经 `tools/uninstall-bridge.ps1` 移除本项目的文件，每次安装、卸载后用 `tools/verify-install.ps1` 对照基线清单。
   - 2a. 存档：每次测试都用 `tools/dev-env.ps1 -StartGame` 的隔离 `-UserDir` 新建存档，不读取、不覆盖、不删除玩家已有存档（`%LOCALAPPDATA%\DSGame\Saved`）。备份只在调用方请求时占用空槽（§3.4），空槽不够时停下报告。报告中列出本次新建的全部存档名和哈希。
   - 2b. 每个 WP 开始前记录游戏 EXE 的 SHA-256。与 `7EAD11E2…F6D` 不一致时（Steam 又更新了），停下报告。
3. 不使用 computer use。执行方可以自行启动、操作、关闭游戏，用脚本向游戏窗口注入键鼠和截图；不操作游戏以外的程序。
4. 同一时间只有一个执行方连接游戏管道或操作游戏。开始前检查有没有其他进程占用（游戏进程、管道），有就停下报告。
5. 每个 WP 在 `main` 上开分支 `mcp3/wp<N>`，完成后提交本地 commit，不 push；由主持方验收后合并进 `main`。不改写已有的提交历史。
6. 证据（小文本、JSON、截图）放进 `evidence/mcp3/<WP>/` 并入库；大文件（转储、存档）放 `build/` 或 `probe/dumps/`，报告里只记路径和哈希。报告里的每个结论都链接到同一次运行的证据。
7. 报告措辞：没有达到完成标准的写“未达成”并说明原因，不写“通过”。不得把“没看到提示”写成“合规”。
8. 不新建别的计划文档。发现本文有误或需要调整时，在报告里提出，由主持方修改本文。

## 6. 用户决定

| # | 日期 | 事项 | 用户决定 |
|---|---|---|---|
| U1 | 2026-11-28 | 执行方能否自行启动、关闭游戏，并用脚本注入键鼠和截图（不是 computer use） | **允许** |
| U2 | 2026-11-28 | 测试地点 | 直接装进游戏本体测试，不用游戏副本；只用新建存档，不动已有存档 |
| U3 | 2026-11-28 | 写入生效但游戏显示警告时，写工具返回什么 | **不算写入错误**：`isError:false`，回执标 `effect: applied`，并附可以用来改进建造路径的告警反馈（§3.1）；由交付门禁 `design_review` 和可选的严格预览返回 `isError:true` |
| U4 | 2026-11-28 | 写前备份 | **只在请求时备份**：`backup: "none" \| "slot"`，默认 `none`；agent 用 `game_save` 自设检查点（§3.4） |
| U5 | 2026-11-28 | 入口匝道合流 | **有原生入口时必做**：WP1 找到原生入口后，`road_merge` 和合流反馈验收成为必做项；只能经界面时推迟，并报告证据 |
| U6 | 2026-11-28 | §1 第 2 条修订（合规判定只来自游戏，允许透传原生等级并按公开规则标待处理） | **同意**（按本文 §1 执行） |

遇到会推翻上表前提的情况（例如必须修改游戏自带文件，或者必须动用已有存档才能继续），停下来报告用户。为负向取证增开关卡，须在 WP6 报告中说明理由，并写入版本契约。

## 7. 状态

### 第二阶段（v1.2，已结束）

| WP | 最终状态 | 分支 / 提交 | 报告 |
|---|---|---|---|
| WP0 | 通过 | `mcp/wp0` | [环境与构建](../../evidence/mcp/WP0/offline-build.md) |
| WP1 | 未达成（三种原生拒绝只取得一种） | `mcp/wp1` · `5aad23f` | [原生接口报告](../../probe/NATIVE-API.md) |
| WP2 | 通过 | `mcp/wp2` · `cf12cc8` | [离线拆除与测试](../../evidence/mcp/WP2/mcp-report.md) |
| G1 | 通过 | `8b7d181` | [实机选择](../../evidence/mcp/WP5/live-select.jsonl) |
| WP3 | 通过 | `mcp/wp3` · `49e4e9e` | [实机读取](../../evidence/mcp/WP3/live-reads.jsonl) |
| WP4 | 未达成（真实拒绝逐字核对 1/3） | `mcp/wp4` · `1b8810c` | [拒绝回执](../../evidence/mcp/WP4/run-rq3bXc/receipts.jsonl) |
| WP5 | 未达成（三个工具缺少游戏拒绝回执） | `mcp/wp5` · `44c63ea` | [原生工具与回执](../../evidence/mcp/WP5/REPORT.md) |
| WP6 | 未达成（建路、分流缺少原生拒绝） | `mcp/wp6` · `ebd11df` | [编辑入口与撤销](../../evidence/mcp/WP6/REPORT.md) |
| WP7 | 通过 | `mcp/wp7` · `b671e3e` | [实机结果](../../evidence/mcp/WP7/run-D0hTIm/summary.json) |
| WP8 | 通过（交付时已卸载） | `mcp/wp8` · `32f3c16` | [卸载验收](../../evidence/mcp/WP8/uninstalled.txt) |

第二阶段未达成的负向验收转入本阶段 WP6。验收结论见[第二阶段验收审查](../phase2/ACCEPTANCE-REVIEW-1128.md)。

### 第三阶段（v2.0）

| WP | 状态 | 分支 / 提交 | 报告 |
|---|---|---|---|
| WP1 | 已交付两轮实机侦察。逐路质量、车辆试验、合流方向及重载入口已取证。非空设计日志、界面原生等级及无残留预览未达成 | `mcp3/wp1` · `03cd440`、`1959d29` | [逐项结论与原始证据](../../probe/PHASE3-RECON.md) |
| G2 | 已定稿，原生评估、车辆试验及有方向读回的合流进入实现，严格预览关闭 | `mcp3/g2` · `7c901a3` | [原生证据](../../probe/PHASE3-RECON.md)，工具契约见 §3.2–3.3 |
| WP2 | 三项验收场景均达成。22 次连续默认写入零备份，两份新档重载续写正确，建路超时后重查只新增一条路。额外的短匝道样本重载后连接读回为空，原因待查 | `mcp3/wp2` · `c9f4d3d`、`1b175bd` | [实机报告](../../evidence/mcp3/WP2/live/REPORT.md) |
| WP3 | 已验收合入。四次短匝道写入为 `applied / pending`，重连审查保留原文并返回 `issues`。原生拒绝逐字返回，调用方确认按版本留痕。部分撤销后经检查点恢复，审查为 `not_evaluated`。同一编辑器完整撤销尚未达成 | `mcp3/wp3` · `f62601f`、`f2be2c9`，合入 `11b9034` | [同轮回执](../../evidence/mcp3/WP3/integrated-snapshot.json) · [实机及离线验收](../../evidence/mcp3/WP3/REPORT.md) |
| WP4 | 逐路数值与游戏界面对照完成，车辆故障、主动中止及旧运行查询已复核。原生 `Passed`、实机超时和严格预览未达成 | `mcp3/wp4` · `3a74027` | [同档实机记录](../../evidence/mcp3/WP4/REPORT.md) |
| WP5 | 出口和入口修正、保存与重载均已达成。完整匝道撤销与整路模板撤销未达成 | `mcp3/wp5` · `102a644`，集成验收 `35e9ff7` | [验收记录](../../evidence/mcp3/WP5/REPORT.md) |
| WP6 | 三类已生效告警的回执与截图已逐字核对。备用图查到四个原生禁区，教学期间的建路预检仍被拦截。建路和分流的原生拒绝均未达成 | `mcp3/wp6` · `3b8cd92`，集成验收 `35e9ff7` | [同档告警、地图普查及预检](../../evidence/mcp3/WP6/REPORT.md) |
| WP7 | 30 个工具完成同轮回归。独立 agent 修正告警并保存、重载、续写，最终只剩三条交付道路，审查 `issues: []`。首笔超时按原 ID 恢复，无重复写入 | `mcp3/wp7` · `6e56ac3`、`ea4b9bc` | [同轮回归与独立验收](../../evidence/mcp3/WP7/REPORT.md) |
| WP8 | 文档和 schema 已核验，发布构建安装、MCP 握手和卸载均已复验，最终游戏目录与基线一致 | `mcp3/wp8` · `82d4d1f` | [第三阶段开发与验收报告](DEVELOPMENT-REPORT.md) · [发布及卸载证据](../../evidence/mcp3/WP8/REPORT.md) |

## 8. 参考资料

- [接口协议](../PROTOCOL.md) · [使用手册](../USER-GUIDE.md) · [协议 schema](../protocol-schemas.json)
- [第二阶段开发与验收报告](../phase2/DEVELOPMENT-REPORT.md) · [第二阶段验收审查](../phase2/ACCEPTANCE-REVIEW-1128.md)
- [第三阶段计划讨论议题](../../briefs/05-phase3-discussion.md) · [决策记录](../../briefs/05-phase3-decision.md)
- [原生接口报告](../../probe/NATIVE-API.md) · [建路与分流拒绝分支](../../evidence/mcp/WP6/showtip-reachability.md)
- [第一阶段报告](../phase1/DEVELOPMENT-REPORT.md)、[第一阶段审查](../phase1/REVIEW-1128.md)（历史记录）
