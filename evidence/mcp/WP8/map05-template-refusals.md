# MapLevel05 整路换模板的三个原生提示

Steam Build 26976905，EXE SHA-256 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`。本次只读 EXE 和未挂钩 JMAP，WP1 的 383 项见证全部复现。**三条文字均见于磁盘，下列条件取自静态分析。后续实机已捕获“匝道不能单向切换双向”，见[回执](../WP4/run-rq3bXc/receipts.jsonl)及[同次截图](../WP4/run-rq3bXc/img_ramp_refusal.jpg)。** 下文的 RVA 均相对 EXE 映像基址；额外分支可用 `objdump -d -M intel --start-address=0x1457ea4b0 --stop-address=0x1457eabff <EXE>` 复核。[复核脚本](../WP1/static/g1-cross-section/check_evidence.py) · [回放](../WP1/static/g1-cross-section/replay.txt) · [指令与字面量](../WP1/static/g1-cross-section/native.tsv)

## 先确认点中了哪条路

后续每例从独立 `-UserDir` 下该场景的 MapLevel05 写前存档起步。记录本次生成的核心道路 ID、模板键、关联道路和车道。打开道路面板的线形按钮（`UI_03_RoadNetwork.Button_Geo`，未挂钩 JMAP 中按钮事件跳到图内 `+0x64a`，在 `+0x6b5` 调用 `SetOperateType(EditGeo=1)`）。可先用只读 `GetCloRoadAnchor(目标ID)` 找到对应锚点。在无预览、无弹窗时，点选目标独有路段的编辑锚点，避开接鼻和交叉处。原生 `SwitchEditAnchor()` 消费本帧有效命中，从锚点取 `ACloGeoActor.m_RoadID`，查核心道路后设置选区；它没有 ID 参数。命中失败会直接返回，旧选区可能仍在。相关 RVA 为 `5805761`（取命中）、`576b370`（锚点 ID）、`5805857`（切换）和 `57fd204`（记录已查到的 ID）。[选择分支](../WP1/static/g1-cross-section/native.tsv) · [编辑器与核心布局](../WP1/static/g1-cross-section/replay.txt)

点模板前可比对 `GetEditAnchor():GetRoadId()` 与目标锚点，再核对 `GetEditRoadId()==目标ID`、`IsEditRoad(目标ID)` 和 `GetCrossSectionKey(目标ID)==原键`，保留当次读回。任一不符即停止。通过原生横断面面板点**具体模板行**，面板会发 `OnCrossSectionKeyChanged(InKey)`。校验器按编辑 ID 重新取整条道路。WP5 已实测的 `cross_section_select` 用于空闲编辑器，切换后已建道路 0 仍是原键；其回执不能证明这套整路选取步骤已跑通。[面板事件](../WP1/static/g1-cross-section/replay.txt) · [空闲选择回执](../WP5/live-select.jsonl)

## 三个原生分支

单向匝道改双向已实机复现。另一次试验在新建主线 0 上请求左侧分流，游戏生成了匝道 1。对主线发起单向模板切换后，原生界面发出“是否切换横断面”确认。桥接发现关联路 1，取消了超出单路范围的操作，随后读回原车道并成功保存。此次没有产生“主线左侧存在匝道”的拒绝回执。受保护道路的分支仍缺可选目标。[左侧请求及确认框回执](../WP4/run-brzCY2/receipts.jsonl)

| 磁盘原文 | 原生校验器实际检查的条件 | 隔离场景与判读 |
|---|---|---|
| 该道路无法切换横断面 | 道路查找成功，`57ea56b` 调用 `576f010` 读 `FCloRoad+0x1f0`，即 `PrimaryData.bAllowModify`。为假时取文字（`57ea57b`）并返回假。`bAllowModifyCross` 位于另一个字节 `+0x1f3`。 | 在游戏正常提供的 Map05 场景中，只读筛选 `m_Core.Map_Road` 中真实存在且该位为假的道路。若有任务预置路，可用 `MissionDirector.Map_RoadIdByRoadKey` 对照任务道路键，再核实核心实值。点中可选锚点，换一个可见的同方向异键模板，以隔离权限条件。WP1 的空白起点没有道路；若没有合格且可选的原生道路，记“缺场景”，不要把无效 ID 当作样本。 |
| 匝道不能单向切换双向 | 通过上项后，用目标 ID 查 `m_Core.RampManager.Map_Ramps`。其 `RampOut` 或 `RampIn` 的两个 ID 至少有一个非 `-1`，且新旧模板的方向分类改变，才在 `57ea7d1` 取文字并返回假。分类比较的是两份解析结果中 `[+0x10]==0 && [+0x14]!=0` 的真假。 | 按 WP6 回执布置六车道主线，在约 100 m 处分出一条 `RAMP_1L_9.25m`。用连接回执中的 **ramp_road_id** 选中远离鼻端的支路，核实端点记录，点同类可见的双向 `RAMP_2L_SYM_17m`。WP6 样本的主线为 0、匝道为 1；新档沿用实际返回的 ID。仅在平地画一条匝道模板道路，不能证明原生挂接条件成立。 |
| 主线左侧存在匝道 | 目标为主线，遍历其 `Ramps[]`，按子路 ID 和 `bAsOut` 读取子路的 `bOnRightAsOut/In`（`57e53d9`）。读到假且新旧方向分类改变，在 `57ea97e` 取文字。随后 `57ea9ec → 57ea9f3` **把该阶段的结果设为通过**，继续检查分离关系。单纯左匝道可能最终弹出换模板确认。 | 在双向 `EXPWY_6L_34.5m` 上用原生分流建立一个左侧出口。要求主线与支路 ID 匹配、相关 `bOnRightAsOut=false`，并排除额外分离关系。选中**主线**独有的一段，点可见的单向 `EXPWY_3L_SR_34.5m_120`。若出现“是否切换横断面”，截取确认框、取消并记“进入确认”；若显示其他原文，照录。右侧 WP6 出口只可作对照。 |

场景用到的模板在 86 行目录中可核对 `TemplateName`、`SectionExpr` 和 `IsHideUI`。WP6 记录了主线、原生连接及运行时匝道，不能据画面朝向、世界坐标正负或只含主线的 `road_list` 推断左右与父子关系。[模板目录](../WP5/live.jsonl) · [空白地图](../WP1/reads.jsonl) · [建路坐标](../WP6/trial-writes.jsonl) · [出口回执](../WP6/trial-ramp.jsonl) · [连接读回实现](../../../src/bridge/lua/road_edit.lua)

## 怎样计入拒绝

每次只发起一次换模板，保留目标 ID、原键、请求键、游戏可见原文及截图，再读目标和关联道路的键、车道与连接。UI 试验可证实游戏表现。计入 MCP 验收还需同一请求的 `E_GAME_REJECTED`、`data.source`、原文及时间顺序。确认框由操作者取消、无预览、适配器拒绝、只有磁盘文字或只有旧提示，均单独记录。WP4 的短路和折线路被接受；回头匝道出现桥接状态错误。[消息协议](../../../docs/PROTOCOL.md) · [短路](../WP4/live-short.jsonl) · [折线](../WP4/live-folded.jsonl) · [回头匝道](../WP4/live-return.jsonl)

这些试验只观察原生选择与校验。排除手填 `EditRoadId` 或权限位、直接改 `CrossSectionKey`、伪造连接或警告、强制确认及手造提交 flags。旧版全路换键还曾直接写道路字段后提交；即使读回成功，也绕过了本次追查的原生校验。原生确认回调可波及关联道路与快照。`LaneOffsetRoad`、`GeoTransform`、任务强制模板及删除/接续选区各有其他用途；用它们代替点选既有道路不能验证这三个分支。当前静态链只覆盖整路，没有起止里程入参。[原生回调与操作](../WP1/static/g1-cross-section/native.tsv) · [接口说明](../../../probe/NATIVE-API.md)
