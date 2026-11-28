# P0 运行时探针报告

**结论**　G1 通过。G2 探明了游戏界面的道路提交、原生匝道、模板选择和撤销的部分调用链。当前证据不足以开放程序化建路或改写车道拓扑。原生路线候选 S1 有观察到的游戏行为，S2 的反射导入方法是空实现，S3 缺少可独立创建主线分段的已验证入口。

## 环境与证据

- 游戏版本 `5.8.4-58902052`。Shipping EXE SHA-256 为 `88f4b97770fdda3aa11859eb2d37fa1b301c2902a153ed147dae527c3b797402`。UE4SS 使用正式发布 v4.0.0，ZIP SHA-256 为 `251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45`。
- 5 GB 游戏副本在 `build/p0-game`。测试进程使用 `-UserDir=<仓库>/build/p0-user`。在自由建造 `MapLevel05` 创建存档 `Manual_1.dsarchive`，从该存档重载原生测试道路。
- 反射图、DSGame SDK、原生表 CSV、左右幅 XODR 和测试导入文件在 本机 `probe/dumps/`。原始日志与有限范围反汇编在 本机 `probe/traces/`。反射图含 42,218 个对象条目。

## 验收项

| 项 | 观察与出处 |
|---|---|
| G1 加载、反射、游戏线程调用 | `traces/level-camera-dump.log` 可见 Lua 启动、`ExecuteInGameThread` 回调和 Road、Ramp、Junction 类枚举。活动关卡 Pawn 的 `GetCameraArmLength()` 由 100000 cm 读回，设置到 100100 cm 后读回 100100 cm，再恢复原值。|
| 建路调用链 | `traces/manual-road.log` 记录模板选择 `ARoadBuildingActor::OnCrossSectionKeyChanged(FString)`、反复预览 `RoadBuilding(ESuccessOrFail&)` 和按下提交后的 `SubmitDualRoads(const TArray<FVector2D>&)`。524 m 直路渲染和存档恢复均实测。该入口消费原生已形成的预览状态，独立构建输入结构仍未实证。 |
| 匝道 | `traces/native-ramp.log` 记录 70 km/h 原生 `RAMP_1L_9.25m` 模板，借原 UI 吸附到主线并提交一条约 328 m 单车道右侧出口。该操作出现 `SubmitDualRoads`。主线仍为单个原生车道段，匝道有独立 Actor。提交当时匝道的左右持久化 XODR 字段都为空。完整 jmap 另定位静态反射入口 `ABaseRampObject::StaticGenerateRamp(const FIE_JunctionConnet&, bool) → bool`，这次匝道流程尚未验证该入口的实际入参和返回值。 |
| 横断面与保存 | SDK 显示 `ARoadBuildingActor::OnCrossSectionKeyChanged`、`UDSGameInstanceSubsystem::SaveGameArchive(bool,bool,int32,FSaveGameArchiveCallback)` 和 `SaveFreeArchive(FSaveFreeArchiveCallback)`。已确认模板选择及原生手动槽位保存、退出与重载。既有道路的按里程换断面没有完成反射链实测。 |
| S1 | 原生匝道能渲染并接触既有路面。`StaticGenerateRamp` 仍是可继续调查的候选入口。能否在同一事务新增主线分段并注册原生 laneLink 未知。 |
| S2 | `FCloRoad` 有单一 `CrossSectionKey` 和 `WidthInfo`，未见反射的通用多 laneSection 数组。`ADualRoadGeom` 能在存档重载后持有左右幅 XODR。它能保存该标准断面，不足以证明自定义多段写回后自动重建。 |
| S3 | 反射可见 `JunctionTopologyBlueprintLibrary::CommitJunctionPlan(UObject*, int32, float)` 和 `AddJunctionManualIntent`，暂无完整的建路、车道改写、事务撤销和重载实测。 |
| OpenDRIVE 导入 | 对隔离关卡，通过 `UOpenDRIVE_AccessCtrl::LoadXodrFile(FString)` 调用包含新道路 ID 990 的测试文件。返回后路数为 1，调用前同为 1。jmap 对应 PE 包装器 RVA `0x54c5de0`。其参数解包后调用的目标 RVA `0x46ea770` 是 `ret 0`。因此该反射入口在当前 Shipping 构建没有执行导入。 |
| 游戏线程与截图 | `ExecuteInGameThread` 和 `LoopInGameThreadWithDelay` 以 UE4SS EngineTick 路径实测。PNG 走 `UKismetSystemLibrary::ExecuteConsoleCommand` 和原生 `HighResShot`，验证 1280×720。 |
| 交通诊断 | 首轮使用控制台派发的交通命令未返回可读取日志。补测从这些命令使用的原生诊断入口读得卡死和待生成计数，并从烘焙 OpenDRIVE 读回车道连接。 |
| 标准表 | `DT_RoadDesignStandard.csv` 由原生表实际导出 22 行。`RouteConstraintProfileRow` 的字段在 SDK 可见，本次活动关卡未定位匹配的 DataTable。 |
| SeparateRoad、撤销 | `SeparateRoad(bool bClicked, bool bHead)` 与沿两条 RoadId 的 `FCloRoad_SeparateItem` 反射存在。没有确认它表达同向分流。反射可见 `m_Snapshots` 和 `m_SnapshotCursor`。UI 撤销去除预览额外控制点时记录到 `Undo()`。没有向历史栈注入项目自定义事务。 |

原生试验用直路与加匝道由游戏 UI 绘制，用于查清游戏行为。它们的截图与结果仅覆盖原生样本。

## 2026 年 11 月 28 日自动化补测

- 在百里坦途原生模板激活后，用控制器将世界坐标投影到游戏视口。道路 Pawn 接受鼠标按下与释放，编辑器生成预览。读取 `GetRoadsNeedSync` 后经 `SubmitDualRoads` 提交。没有直接写网格或交通数据。
- 直路、三点弯道、独立道路全长换模板和单车道出口均获得原生道路对象。换模板后曾读到旧 OpenDRIVE 缓存，重载后左右幅更新到四车道对应的数据。
- 通过 `ABaseRampObject.m_ConnetData` 读取到主线 0、匝道 2、连接里程 276.145 m。重载后保持。右幅含匝道相关的车道段，左幅的分段边界不同。
- 直接提交路径实测 `m_SnapshotCursor=0`、`IsCanUndo=false`。现有游戏撤销栈尚未验证可以撤回桥接提交。更多实测、保存和截图见开发报告。

[自动提交探针日志](../evidence/phase1/traces/native-write-probe.log) · [MCP 与存档重载证据](../docs/DEVELOPMENT-REPORT-phase1.md)

## 独立道路删除与近期操作撤销

- 锁定原生道路 ID、进入线形编辑后，`ARoadBuildingActor::RemoveElement` 可逐步删除独立道路的原生几何。多段弯道实测从三段减为一段。最后几何触发原生删除对话框，`UDSMessageWidget::OnUserConfirmed(true)` 生效后目标从核心道路表消失。
- 删除后，待销毁对象可能在一帧内仍能枚举到，实测其右幅道路 ID 已置为 `-1`。桥接过滤这些对象。
- 原生删除确认处理后，游戏预览历史的 `IsCanUndo` 仍为 false。桥接对最近的独立建路和全长换模板分别使用移除和恢复原模板，撤销也经原生提交并保留写前存档。删除和匝道的恢复依靠写前存档。

[反射探针记录](../evidence/phase1/p0-transactions/probe.log) · [MCP 事务复跑回执](../evidence/phase1/transaction-acceptance.txt)

## 车道段、匝道清理与横断面边界

- 从重载场景读取了主线 0、独立道路 1 和匝道 2 的原生 OpenDRIVE。主线右幅有四个车道段，第三条行车道在连续车道段中为 `-5→-5`。匝道独立 OpenDRIVE 具有三个车道段，行车道为 `-1`。各自的 OpenDRIVE 未导出满足跨道路匹配所需的 junction 或 road-level link 字段。原生匝道对象另记录主线 0、匝道 2、里程 276.145 m，`MainLaneID` 为 0。
- 原生道路模板按钮调用 `UI_03_RoadCrossSection:OnSelectionChanged`。已记录参数为 `TypeExpressway, None, EXPWY_6L_34.5m`。冷启动时直接调用编辑器 getter 或单独调用该回调，尚不能稳定进入原生编辑模式。
- 原生删除能移除匝道几何。尝试随后更新主线并等待 10 秒，部分场景仍残留连接对象。独立试验中，重新保存并载入后，主线恢复单车道段，连接记录清空。 [保存回执](../evidence/phase1/ramp-save-cleanup.txt) · [重载读回](../evidence/phase1/ramp-cleanup-reload.txt)
- `FCustomEditor_InOutWidenData` 的渐变字段隶属于交叉口入口数据。当前独立道路的 `FCloRoad` 仍只确认一个全长模板键，缺少按里程编辑行车道的已验证原生写入入口。

## 按里程横断面写入试验

在独立的 `build/p0-section-lab` 档中，将右幅改为五个 OpenDRIVE 车道段。最外行车道从 100 m 处开始由 3.75 m 加宽至 4.75 m，并在 300 至 400 m 间恢复 3.75 m。设置 `m_bOpenDrivePersistedByOwner=true` 后调用 `OnRoadChangedCallback`，再经游戏原生存档与重载。新建的道路对象仍持有五段 OpenDRIVE，证明此字段能够持久化。

原生右幅的 24 个边缘绘制采样点在基线、回调后与重载后的 SHA-256 相同，右缘始终位于 17.25 m，200 至 300 m 的加宽没有反映到道路边缘。该调用链没有满足路面和交通一致的要求，因此按里程横断面依旧只开放规划。 [试验记录](../evidence/phase1/p0-section-lab/probe.log) · [重载后道路边缘](../evidence/phase1/p0-section-lab/after-reload-draw.txt) · [重载后右幅 OpenDRIVE](../evidence/phase1/p0-section-lab/after-reload-Right.xodr)

另将同一独立道路的 `FCloRoad.WidthInfo` 设为右幅 17.25 m 至 13.50 m 的连续变宽曲线，再调用 `SubmitDualRoads`。道路边缘采样仍为 17.25 m，原生导出仍为一个车道段。 [原生宽度曲线试验采样](../evidence/phase1/p0-section-lab/width-corrected-draw.txt)

同一试验档中，通过修改原生 `FCloRoad.Elevations` 的端点和直线系数并调用 `SubmitDualRoads`，右幅终点绘制高程由 15.277 m 变为 20.946 m，缓存稳定后原生 OpenDRIVE 读得 1.50% 纵坡。重载后模型与纵坡一致。 [纵坡探针重载数据](../evidence/phase1/p0-section-lab/linear-grade-reload-Right.xodr) · [道路边缘高程](../evidence/phase1/p0-section-lab/linear-grade-reload-draw.txt)

## 同等级高速的原生接续试验

对仅有一条独立高速的档案，锁定道路 0，进入原生末端直线接续模式，以投影控制点调用 `ConsecutiveGeo`。该调用将道路核心的单个直线段从 524.110 m 延至 872.844 m。右键结束预览，`GetRoadsNeedSync` 只返回道路 0。原生提交及保存后仍为同一道路编号、同一模板和六条车道。MCP 已接入此路径，实测偏离直线的预览可用原生 `Undo` 撤回。 [接续探针](../evidence/phase1/native-continuation-acceptance.txt) · [MCP 复跑](../evidence/phase1/extension-acceptance.txt) · [重载读回](../evidence/phase1/extension-reloaded.txt)

重复载入同一地图期间曾同时枚举到两个有效的道路 0 对象。原生 OpenDRIVE 子系统的道路表只登记其中一个对象。道路读取和编辑现在在重复编号时以登记对象为准。 [重复对象复测](../evidence/phase1/p0-section-lab/duplicate-resolution.txt)

## 原生端点连接的横断面试验

- 原生直接连接在相同端点和约 197 m 间距下拒绝异模板道路。将下游改为与上游相同模板后，原生编辑器接受并生成连接道路 2。
- 用原生 `SubmitDualRoads` 重提交连接三段并将下游改为双向四车道。连接段长 197.294 m，右幅从 17.25 m 平顺减至 13.00 m。其外侧行车道在末端收至 0 m，两条保留行车道宽度均为 3.75 m。原生存档 `build/p0-width-connect` 的 `百里坦途_05_06` 重载后持续保持该几何。 [路面采样](../evidence/phase1/p0-width-connect/taper-reloaded-road-2-RightEdge.txt) · [原生车道多项式](../evidence/phase1/p0-width-connect/taper-reloaded-road-2-Right.xodr)
- 原生交叉口计划只读到上游一个交叉口。其默认三条同向车道意图均指向连接段的中间车道。通过原生覆盖入口可添加同序连接意图。游戏实际寻路另外验证了下游贯通。 [原生默认计划](../evidence/phase1/p0-width-connect/taper-topology-reloaded.txt) · [覆盖后读回](../evidence/phase1/p0-width-connect/taper-topology-upstream-override.txt)
- 在隔离进程内补入两个 OpenDRIVE 直接连接并调用原生路网重建。原生道路对象仍持有新连接 XML，25 秒采样中两个接缝的车辆可视化实例仍累积。采样统计的是渲染实例，无法当作全网卡死车辆总数。此试验未写入验收档，也未部署到桥接写入流程。 [直接连接格式](https://publications.pages.asam.net/standards/ASAM_OpenDRIVE/ASAM_OpenDRIVE_Specification/v1.8.1/specification/12_junctions/12_06_direct_junctions.html) · [基础采样](../evidence/phase1/p0-width-connect/observed-seams.csv) · [重建后采样](../evidence/phase1/p0-width-connect/observed-seams-explicit-links.csv)

### 实际烘焙结果

- 使用固定构建的原生诊断入口读到 `Traffic.DumpStuck` 生成的计数。13 次采样覆盖 120.031 秒，卡死三秒以上计数均为 0，等待生成计数为 52 至 54。 [原生采样](../evidence/phase1/p0-traffic-probe/native-stuck-120s.txt)
- `Traffic.DumpXodrNetwork` 使用的烘焙数据含 8 条道路和一个交叉口。道路 0 的三条车道各自进入引擎生成的道路 200000 至 200002。后三条道路的后继是连接段 2。道路 1 缺少 esmini 烘焙前驱。`Traffic.FindPath` 所使用的游戏交通图仍能求出 `0:-3→1:-3`、`0:-4→1:-4`、`0:-5→1:-4` 和两条对向路径。对向图节点采用有符号整数。 [短原型寻路](../evidence/phase1/p0-taper-path-probe/signed-route-checks.json) · [正式 MCP 重载回执](../evidence/phase1/taper-reloaded.txt)
- 在另一个隔离副本中重载两种显式 OpenDRIVE 试验。直接交叉口声明和直接道路前驱后继均未生成烘焙道路。原型验收档继续使用原生端点连接和原生渐变。 [显式交叉口重载](../evidence/phase1/p0-traffic-probe/explicit-native-after-reload.json) · [显式道路链接重载](../evidence/phase1/p0-traffic-probe/direct-network-after-reload.json)
- 原生端点连接限制为 300 m。本次按照 `LD-TAPER` 的 S 形目标长度，在独立样例中建立 292.004 m 的同模板连接段。桥接以三个受影响的路段重提交，下游换为四车道模板。首次提交即时核对绘制的左右边缘，存档触发 OpenDRIVE 多项式刷新。 `edit_undo` 保存前态并原生恢复三段。 [正式写入和预览](../evidence/phase1/taper-write-acceptance.txt) · [撤销回执](../evidence/phase1/taper-undo-acceptance.txt)

### 单向三车道缩减

原生模板表有 120 km/h 的单向 `EXPWY_3L_SR_34.5m_120` 和 `EXPWY_2L_SR`。以实际 292.004 m 原生连接段从三车道过渡到两车道。采样中左侧距参考线恒为 2.250 m，右侧从 15.000 m 缩至 11.750 m。车道 `-3` 宽度从 3.750 m 收至零，可原生寻路到下游 `-2`。保留车道 `-1` 和 `-2` 各自贯通。桥接现从 `road_lane_drop` 接受该路径，提交、重载和撤销均已实测。 [模板表](../evidence/phase1/p0-oneway-taper/native-templates.tsv) · [原生边缘](../evidence/phase1/p0-oneway-taper/oneway-native-edges.txt) · [写入](../evidence/phase1/oneway-drop-write.txt) · [重载](../evidence/phase1/oneway-drop-reloaded.txt) · [撤销](../evidence/phase1/oneway-drop-undo.txt)

## 既有直路按里程分段试验

- `FRBCore.ConnectRoadManager.Map_ConnectRoads` 的原生三段结构由上游尾、下游头和连接段两端引用同一条连接记录。只添加 `FCloRoad` 数据的试验中，`GetRoadsNeedSync` 返回空列表。直接提交时，隔离版在读取未注册 Actor 的属性时退出。 [原生三段数据](../evidence/phase1/p0-split-lab/stock-connection-core.txt) · [同步标记读回](../evidence/phase1/p0-split-lab/generated-sync-flags.txt)
- 先用 `road_create` 在隔离关卡建立两个独立 Actor，再以原路状态替换它们的临时线形。复用原路方向和纵坡，将 811.678 m 单向直路在 282.000 m、563.250 m 处分为三段。原生提交和保存后经重启读回，接缝和起终点差均小于 1 mm。车辆可直行或从被缩减车道并入，写前档已实际恢复原路。 [原型脚本](../evidence/phase1/p0-split-refinement/split-native-probe.lua) · [几何与路径核对](../evidence/phase1/p0-split-refinement/split-geometry-audit.json) · [写前档恢复](../evidence/phase1/p0-split-refinement/split-restored.txt)
