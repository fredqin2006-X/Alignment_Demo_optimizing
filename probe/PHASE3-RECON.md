# 第三阶段 WP1 原生接口实测

2026-11-28，MapLevel05，Steam build 26976905。两个隔离新档均由 `dev-env.ps1 -StartGame` 启动。**已取得原生质量评估、车辆试验、重载编辑器选择和入口匝道的实机证据。建路和分流预览取消后均残留待同步道路，严格预览的零变化条件未达成。** [版本与哈希](../evidence/mcp3/WP1/build.json) · [首轮完整取证](../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/findings.md) · [次轮事件](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl)

## 逐项结果

| WP1 项目 | 实测结果与接入边界 |
|---|---|
| 1　设计规范日志 | 对正常主线、30 m 短匝道、线性大纵坡和小半径曲线，按活动编辑器的 `RoadId` 读取 `FCloRoad.Logs_DesignStandard`，并以同一 ID 调用 `GetLog_DesignStandard`。首轮 2,362 次逐路采样中两个来源均成功返回空数组，包含提交、保存和重载后的采样。探针只对已注册道路取样，日志的生成时刻和非空原文未达成。空数组不能清除屏幕告警。[分阶段统计](../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/phases.csv) |
| 2　质量与工程量 | 在游戏线程对已注册 `DualRoadGeom` 的 `m_DualID` 逐条调用 `GetAllRoadQualityItems({DualID})`、`CalcRoadQuantityReport({DualID})`。首轮正常主线、短匝道、大纵坡和弯道的最大纵坡分别为 0.86%、3.94%、13.86%、0.79%。短匝道最小半径为 10.02 m，弯道为 36.98 m。返回七项质量指标及原始说明、单位、Value 和 Score，另有工程量报告。其他道路的编辑可改变本路报告中的防护面积。接口可读，逐路传参不能保证所有指标仅归属该路。游戏没有为这七个数值返回合规等级。[七项原值](../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/quality-changes.jsonl) · [工程量范围](../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/quantity-ranges.csv) |
| 3　几何指标与失败提示 | 次轮同时注册 `SetMetricItems`、`SetMetricItem`，本轮两者均未收到调用。实际控件行可读，正常主线显示 `321 m`、`R ∞`、`0.9 %`，短匝道显示 `14 m`、`R 10 m`、`1.3 %`。这些行缺少可归属的原生 MetricId 和 State。编辑器失败组件持有 `UI_OperateLog_C`，在本轮编辑器快照中隐藏，未取得可归属的非空 Text_Log。结构化分级未达成，保留原文和未知等级。[次轮控件行与编辑器快照](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) |
| 4　告警阶段及 D9 | 次轮短匝道先调用 `SubmitDualRoads`，16 ms 后蓝图 `UI_Tips_C:ShowTip` 捕获「匝道长度不足」。同轮上游布点的入口匝道在提交后 16 ms 显示「前方长度不足：110.083 - 98.589」。Warning 和 Error 钩子已注册，在这两次操作中均无对应调用，Type 无原值可填。静态复核发现“匝道的长度不够”是显示文案“匝道长度不足”的查找名，三个长度检查点共用它。建议修订计划 D9，具体命中点仍未知。[次轮原生时序](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) · [D9 静态依据](../evidence/mcp3/WP1/static.md) |
| 5　车辆试验 | 右下角驾驶按钮进入驾驶模式，车辆实例的 O 键发起原生 DesignValidation。首轮真实 Spec 的 Goal=1、RouteId=NearbyOd、RouteVersion=0、DesignSpeedKmh=120、TelemetryHz=20。实测车停在路端仍在运行，玩家接管后终止，产生问题卡原文 `LateralDeparture S0-1473 peakLat=750cm vMax=20`。次轮原生运行 1 返回 VehicleFailed、DesignAcceptance=Failed，问题卡含原文 `Stuck S58 v=2 peakLat=750cm`。随后脚本调用 `StartNearbyOdValidationTrial` 发起运行 2，经 `GetSnapshot`、`GetEvaluation` 读回，从 Running 调用 `AbortTrial(7)` 得到 Aborted、OperatorAbort。经退出驾驶、重新设计，MCP 再次读到本关和三条已保存道路。未取得试验线路到单条 RoadId 和道路版本的映射，尚无可用于逐路交付的 Passed 证据。[首轮快照](../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/trial.json) · [脚本调用前后值](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) · [退出驾驶后 MCP 读回](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/actions.jsonl) |
| 6　重载后的编辑器 | 两轮均观察到同世界的新旧编辑器短暂并存，活动世界子系统为一个。`Default__RoadBuildingActor:RoadBuilding(result)` 返回新编辑器，`result.Result=0`。首轮第二次读档时旧核心仍含未提交道路 4，新编辑器仅保留槽 5 的四条道路。WP2 可按静态入口、世界、已注册道路与选区交叉核对，身份冲突时保留 E_GAME_STATE。[首轮逐实例证据](../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/editor.jsonl) |
| 7　进入匝道 | **有原生入口**。普通道路编辑器中选择匝道模板，首点吸附主线外侧、第二点布在上游，原生预览与 `SubmitDualRoads` 生成进入连接。首轮由界面完成；次轮沿现有桥接的原生编辑手势与提交链复现，主线 0、进入匝道 2，`m_RoadOut=false`、`outIsSubHead=false`，原生里程 110.0829214277 m。两点反向绘制时二阶段的 `road_diverge` 也会返回成功，现有回执无法区分方向。WP5 应从原生连接对象核对进出方向。只有接入动作和连接读回得到证实，前台定位仍是依赖；没有证实可绕过建造模式的单函数入口。重载后主线 MCP 的 `ramp_connections` 为空，持久拓扑和通行性待 WP5 验证。[界面取证](../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/findings.md) · [次轮桥接回执](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/receipts.jsonl) · [连接标志](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) |
| 8　原生预览 | 分流和普通建路分别在已读到可提交的预览道路 3 时单次调用 `CancelOperate()`。两次均从选中 3 变成 −1；游标仍为 1，核心均保留 0、1、2、3，`GetRoadsNeedSync(3)` 仍有 `{X:3,Y:1}`，`IsCanPushRoads()` 仍为真。两次均未提交，随后从本轮槽 4 重载去掉残留。换横断面的原生确认框中选择取消后，路 2 仍为六车道原模板；此次缺少确认前后全量同步标志的对照。三个工具均未达到严格预览的开放条件。[调用前后完整读回，原始行 278–280、568–570](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) · [换模板取消取证](../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/findings.md) |
| 9　约束类型与求解器 | 限时静态排查定位到两种约束类型的反射注册，未找到当前道路的结果生产入口。活动编辑器中 `bUseAlignmentLabSolver=false`；切换求解器对端点误差的改善未证实。保持原生前台建造路径。[静态引用与误差数值](../evidence/mcp3/WP1/static.md) |

## 给 G2 的建议

优先开放按 RoadId 查询的原生质量、工程量与日志读回，并标明实际传入的 DualID。已实现写入如有可归属提示，应保留逐字原文并记为待处理。仅收到数值、空日志或无等级提示时，不能发布 `passed`。车辆试验可记录本次 RunId 的结果，`NearbyOd/0` 尚无法证明它覆盖哪一条道路的当前版本。建议将进出方向读回列为合流实现条件，将严格预览留在能力表之外。[首轮指标](../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/quality-changes.jsonl) · [次轮原生事件](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl)

短匝道和合流的两条提示均晚于提交入口事件。探针没有记录提交函数的返回时刻，精确区分 `submit` 和 `post_apply` 还需返回事件或同步读回。`native_severity` 和 `native_type` 应留空。它们不能作为 `reject_in_preview` 的验收样本。由于取消仍留有待同步道路，建议 G2 同时暂缓 `dry_run: "preview"` 和 `reject_in_preview`。约束枚举的 `Assist` 只有静态声明，未观测到结果生产方，当前没有该来源可映射的实测反馈。[两次提交与取消快照](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) · [约束类型静态复核](../evidence/mcp3/WP1/static.md)

## 复核与还原

通过安装器的 `-Phase3Probe` 启用被动探针；定向试验另需在启动隔离游戏前设置 `WP1_EXERCISE=1`。测试使用 PID 绑定的单连接中继。`phase3-roads.mjs` 接受由 dev-env 创建的隔离目录、游戏 PID、中继名以及 `corpus` 或 `exercise`，路网操作沿用当前公开 MCP。两轮仍使用二阶段桥接的自动备份行为，共产生六份和四份手动档，文件名与 SHA-256 已登记。[场景脚本](phase3-roads.mjs) · [首轮存档](../evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/archives.csv) · [次轮存档与原始观测哈希](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/sources.json)

次轮事件文件保留所有非评估事件，每个世界与道路实例的连续相同评估取首条；`source_line` 为原始 JSONL 物理行号。两轮卸载后游戏文件清单均为 `CHANGED 0 MISSING 0 ADDED 0`。[首次卸载](../evidence/mcp3/WP1/first-clean.txt) · [第二次卸载](../evidence/mcp3/WP1/clean.txt)

取证后收紧了定向试验的启动条件。当前驱动仅在命令行有且仅有一个 `-UserDir`、且目录匹配本机项目下的 `build/test-user-<GUID>` 时注册 F6–F9 和文件请求。离线夹具覆盖了引号、Windows 路径、重复参数、错误 GUID 和非隔离目录。另已验证已有桥接但缺少探针时，显式请求探针会报错。次轮实际加载的脚本哈希见[探针模块清单](../evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/probe-hashes.json)。
