---
name: alignment-mcp
description: 使用 ALIGNMENT Demo 的 MCP 工具读取和编辑道路、横断面、纵断面与桥隧，复核交叉几何、车道连通、原生审查及存档恢复。
---

# ALIGNMENT Demo MCP 工作流

技能 v1。

## 会话开场

参数、字段和接入方式见仓库根目录下的 `docs/USER-GUIDE.md` 与 `docs/PROTOCOL.md`。
调用时使用当前会话公开的工具定义，记录实际返回的版本和构建。

1. 确认使用为本任务准备的隔离 `-UserDir` 和百里坦途新档，或本任务在同一隔离会话建立的检查点。
2. 调用 `game_status`，记录 `product_version`、`game_build`、`mode` 和 `level`。
   只在百里坦途 `MapLevel05` 自由建造关卡工作，等关卡和编辑器就绪后再开始。
3. 写入前确认构建契约命中、关卡受支持且 `allow_write: true`。
   核对 `available_save_slots`，为写前检查点和最终存档留空槽。余量为 `null` 时先查明槽位状态。
4. 用 MCP 协议方法 `tools/list` 与 `game_status.capabilities` 的交集确定可用工具。
   重连、换档或切换制品后重新确认。任务所需能力缺失时，报告该项无法执行。

工具列表即使在游戏关闭时也可能显示。以 `game_status` 的成功读回确认当前连接。
若同一隔离会话已有其他调用方在操作，等它退出再连接。

用 `road_list` 获取当前世界的道路 ID。选横断面时从 `cross_section_templates` 获取原生模板键。
如果任务仅要求读取，按任务范围取证即可，无需创建写入检查点。

## 写入循环

### 建立写前状态

- 从 `road_get` 和 `cross_section_get` 记录目标及关联道路的状态，留作写后对照。
- 分流 `road_diverge`、合流 `road_merge`、端点连接 `road_connect`、整路换模板 `cross_section_apply`、纵断面 `road_profile_set` 和桥隧 `road_structure_set` 前，先调用 `game_save`。
  同时看到 `saved: true` 和 `checkpoint.available: true` 才继续，记下检查点 ID 与槽号。
- 有控制点的编辑先按「取景」确认可用视口。工具支持 `dry_run` 时可先预检；就绪回执仅表示预检通过。

### 正式提交与读回

1. 逐笔提交。每次正式写入保留 `operation_id`，在道路写入回执中查看 `effect`、`feedback`、`review_state` 及受影响道路。
2. 用 `road_get` 核对道路、几何和连接。分流核对驶出方向，合流核对驶入方向，并核对主线、匝道和可读的原生里程。
   用 `cross_section_get` 核对实际模板与原生车道。整路换模板以同一道路的写后读回为准。
3. 按游戏原文和读回定位问题。确认当前状态后修正，必要时先恢复写前检查点。
   修正后重新读回并调用 `design_review`，直至交付条件满足或能明确报告未达成项。

把操作 ID 与当次目标、受影响道路和实际效果一起记录。修正操作有自己的 ID。
重载后若任务要求继续建路，须取得实际建路回执并核对新道路。仅选择模板只改变活动模板。

### 端点连接与目的端分流

U14 已将 `road_connect` 纳入 v1.1 发布契约。`road_diverge.destination` 按 U17 降为实验性：至今没有两端连接均核实的成功样本，结果为目的端缺失、方向相反或原生拒绝。
实际调用须满足会话开场的工具交集条件，尤其要检查当前 `game_status.capabilities`。

- `road_connect` 使用游戏原生端点连接。用读回确认 `from_road_id`、`to_road_id` 及各自的 `from_end`、`to_end`（`head` 或 `tail`）。
  原生候选必须与指定的源路、目标路和头尾标记精确匹配。
- 无匹配候选时查看 `submitted: false`，并检查 `cleanup_verified` 是否确认已清除选区。
  清理未确认时，先确认编辑器和道路状态再继续。
- 连接段已写入而原生车道路径缺失时，按 `partial` 处理，保留连接段 ID 和原生告警。
  读回已生成的道路，再决定修正或恢复。直接重复连接可能留下额外的连接段。
- 要把匝道连到另一条主线，**不用 `destination`**：分别用 `road_diverge` 建出口、`road_merge` 建入口，再用 `road_connect` 接剩余路端。这是 v1.0 涡轮立交实际连通的做法。
- 只在明确做实验时才给 `road_diverge` 传 `destination`。检查 `requested_destination_road_id`、`native_destination_station_m` 与实际读回。
  用 `road_get` 核对新匝道及两端道路，另用 `traffic_verify` 查询这条转向。生成匝道的 `partial` 回执应先记录实际接入、残留路段和原生反馈，再决定恢复或调整方案。
- 双向主线的 `side` 是原生侧别。Left 与 Right 的实际行车方向可能相反，布点时结合该侧的方向和参考线里程；用 `m_RoadOut`、`outIsSubHead` 及 `direction` 核对原生驶出或驶入。WP8 复放左侧请求时读到原生入口，回执为 `opposite_direction`，改变侧别后游戏提示「匝道类型错误」。
- 目的端分流预览失败且 `submitted: false` 时，记录原生提示和 `cleanup_verified`。
  清理未核实且 `recovery_required: true` 时，依据 `data.inconsistent_road_ids` 留存证据，并从 `data.recovery.save_operation_ids` 选择写前检查点载入。
- 收到「请求范围外的道路已变化」时暂停写入。即使回执是 `submitted: false`，也应保留回执并重读该道路，对照写前的几何、模板和连接，再按「恢复与撤销」处理。

### 纵断面与桥隧

1. 用 `road_profile_get` 查看变坡点、原生中间点索引、半径和曲线系数。读回中的里程、标高和半径是厘米。用 `road_profile_set` 写入，每次提交一个动作，`station_m`、`elevation_m` 和 `radius_m` 都用米。
2. 用 `add` 和 `station_m` 在目标里程插点。重读确认点索引后，用 `move`、`point_index` 和 `elevation_m` 调整标高。用 `set_radius`、`point_index` 和 `radius_m` 调半径。改变中间点里程时，先核对旧点和目标新位置，再用 `remove` 和 `add`。每次增删后重新读取索引。从 `profile` 核对游戏最终采用的值。
3. 用 `road_crossings` 查当前交点，并把上层道路交叉里程作为桥位依据。将整个待编辑区段放入前台建造视口。向 `road_structure_set` 提供 `road_id`、`kind`、`start_m` 和 `end_m`，桥梁还需要该道路适用的原生 `preset_key`。已验证的匝道预设是 `BRG_RAMP_STD`。用 `road_structure_get` 核对实际里程、类型及左右分侧。
4. 游戏会调整桥隧区段端点。收到 `partial` 时先用原生读回检查目标交点实际位于哪种区段。需要调整已生效的放置时，恢复写前检查点并核实，再改变布点。

### 交叉几何

- 用 `road_crossings {"road_ids":["0","1"]}` 读两条道路间的交点，或用 `bbox` 核查一处节点。记录每处交点的两路 ID、里程、参考线标高及原生结构物。`elevation_difference_m` 按结果中第二条道路减第一条道路的方向报告。
- 参考线高差用于比较两路位置。桥下净空需要下层路面及上层结构底缘的直接证据。几何读回中的坡脚重叠位置和面积为 `unavailable`，用同轮斜视图记录可见的坡脚与开口。
- 读回缺项时记录 `unavailable` 和原因。`design_review` 负责原生审查。几何工具的读数只用于观察与交付取证。

### 超时与断线

- 保留错误数据中的原 `operation_id`。重连后用 `operation_get` 查同一个 ID，先看 `receipt`，再看 `current_readback`。
- 原回执描述当时的结果，当前读回可能已受换档或后续编辑影响。用当前地图和道路状态解释两者的差异。
- 查不到操作记录时，结果仍可能未知。保留错误及可读状态，暂停依赖该结果的写入。
- **超时或断线后不要重发原写入。** 在原操作效果确认前，也不要用新 ID 重放同一请求。重载超时适用同一规则。

## 回执语义

- `isError: true` 是 MCP 工具错误。读取 `structuredContent` 的 `code`、`message` 和 `data`，由具体错误及其读回判断状态。
  错误、超时或断线本身不足以证明原请求没有写入。
- `effect: "applied"` 表示已确认写入生效。继续检查 `feedback` 和 `review_state`，生效的操作仍可能有待处理反馈。
- `effect: "partial"` 表示已有部分实际效果，目标结果或核验尚不完整。记录受影响对象及缺项，先读回再修复或恢复。
- `effect: "unknown"` 表示效果尚未确定。用原操作 ID 追查。

游戏拒绝（如 `E_GAME_REJECTED`）和告警在转述时逐字保留游戏原文，包括空格和换行。
没有原生等级就写「等级未知」。保留提示的操作归属和阶段，预览提示也可能进入待处理。
原生确认框的确认动作仅说明操作经过。审查状态以反馈和最终审查回执为准。

### 审查当前道路版本

1. 对当前交付范围调用 `design_review`。不传 `road_ids` 时，工具审查本会话确认改动及连接的道路。
   若交付范围更广，显式指定相关道路并检查 `coverage`，避免只审最后一次编辑。
2. `E_DESIGN_REVIEW_PENDING` 表示交付门禁未达成。从 `structuredContent.data` 读取完整审查，逐项保留原文、道路范围和处理结果。
   空的原生设计日志仍可能伴随此前的界面提示。检查未归属反馈、读回失败和缺失证据。
3. 确有调用方接受决定时，才用 `feedback_ack` 为当前道路版本登记反馈 ID 和具体理由。
   随后重查，并在交付报告保留 `accepted_by_caller` 的原文和理由。不要为清空列表而确认反馈。

`issues: []` 只表示没有待处理项。`not_evaluated` 表示未取得绑定当前道路版本的正向原生结论。
任务要求「游戏判定通过」时，必须看到 `verdict == "passed"`。
当前工具 schema 只接受 `issues` 和 `not_evaluated`，因此缺少该正向能力时报告「未达成」。

例如，写入同时返回 `applied` 和 `pending` 时，记录已生成对象与游戏提示并开始处理提示。
若后续审查返回 `E_DESIGN_REVIEW_PENDING`，即使原生路径已连通，也继续处理或明确报告未达成。

## 建立交与复杂节点

动手前先读 [立交布局与建造顺序](references/interchanges.md)。选定类型，写出每条来向的直行和转向分配，标明每条匝道的起终点、出入口次序及逐处跨越的上下层。需要规划量级时查 [设计参考值](references/standards.md)。
依照主线层次与纵断面、桥梁区段、匝道、端点连接的顺序安排建造。先核实所需形态有原生写入和读回证据；必需能力缺失时记录未达成，避免用控制点近似原生结构。
画顺每条转向再提交，尽量少用连接段。交付前用同一最终状态的俯视和斜视按 [外观复核清单](references/visual-review.md) 逐项自查，并记录看不出的位置。

## 完成的定义

**交付编辑成果前，逐项勾选，缺一项就把对应验收项写为「未达成」。**

- [ ] **原生审查**：在最终重载后的交付范围内调用 `design_review`，确认无待处理项，并记录 `verdict`、覆盖和调用方接受记录。
      任务要求游戏判定通过时，必须另有 `verdict == "passed"`。
- [ ] **连接与连通**：交付中的每个连接均有 `effect: "applied"`，并在最终状态核对端点与方向。
      任务要求路线可达时，用 `traffic_verify` 查所需原生车道路径，逐条记录结果。
- [ ] **保存与重载**：最终交付档实际载入且返回 `topology: "verified"`。记录槽号、检查点和重载操作 ID。
      重载后若又有实质编辑，旧档的核验只适用于旧状态，须对最终状态重新保存和核验。
- [ ] **几何事实**：按任务范围核对最终状态的几何读回，记下涉及道路和观测值。读不到的必需证据标为未达成。
- [ ] **外观复核**：用最终状态的俯视和斜视按 [外观复核清单](references/visual-review.md) 逐项记录图位与所见。

原生车道图可达只满足连通核对中的一项。涡轮试验八向可达且重载已核验，仍因四条等级未知的原生提示未处理而未达成交付门禁。
汇报时按原生结果、几何事实、外观复核三栏列证据，分别指出缺项。

若任务按路线验收，记录每条路径的端点和返回结果。查到个别连接段通行后，仍须核对任务要求的整条路线。
`reachable: null` 表示端点未解析，`reachable: false` 表示端点存在但没有找到路径。

## 恢复与撤销

### 管理手动槽

七个手动槽只写空槽。槽满时，停止需要新检查点的操作，报告空槽不足。
`saved: true` 与 `checkpoint.available: false` 可以同时出现，此时该存档不能作为 MCP 检查点使用。
记录 `checkpoint.reason` 和实际槽号，再用 `game_status` 更新空槽余量。

### 选择恢复方式

- `edit_undo` 仅适用于支持完整恢复的最近一次编辑。分流、合流、整路换模板、纵断面和桥隧的撤销预检返回 `E_GAME_STATE` 时，载入写前检查点。
- 调用 `game_reload_checkpoint` 时，将本会话的 `checkpoint.checkpoint_id` 填入请求的 `save_operation_id`。
  这个参数接收检查点 ID。查询重载操作则使用该次重载自己的 `operation_id`。
- `reloaded: true` 表示原生载入已发生。`topology` 为 `mismatch` 或 `unverified` 时暂停续写，检查差异。
  收到 `E_GAME_STATE`「此检查点已请求重载，请用 operation_get 查询」时，用 `data.reload_operation_id` 查询原重载。保留原回执和当前读回，依据当前状态决定是否还可继续。
  已确认重载后，新的原生预览即使失败也允许再次有意载入该检查点。结果未知的重载仍须先查原操作。
- 写入或恢复报告道路编号、几何或模板不一致时，保留 `E_GAME_STATE` 回执及 `data`，对照写前记录。旧回执中的 `topology: "verified"` 只适用于该次重载后的已核验状态。
  若恢复返回 `load_attempted: false`，本次尚未发出原生载入。按错误数据检查槽身份、地图和编辑器状态。目的端分流清理未核实后仍可请求载入写前检查点，等 `topology: "verified"` 后再续写。

恢复后重新核对道路 ID、横断面、纵断面、结构物和连接，并对本次交付范围重查审查状态。

## 取景

1. 用 `camera_get` 读取实际镜头。用 `camera_focus` 聚焦道路或工作区域，再用 `camera_set`、`camera_move`、`camera_orbit` 或 `camera_zoom` 调整构图。
2. 正式写入前确认所有控制点都落在游戏可用视口的建造区域内。用 `view_screenshot` 查看实际画面，镜头参数以读回为准。
3. `viewport_preflight` 指布点前的视口检查。若回执指出越界，按失败点索引调整镜头，并检查 `first_click_sent` 和 `submitted`。
   两者均为 `false` 时，该次预检在发送首击和提交前停止。状态不明时先读回。
4. 交付时为同一最终状态保留俯视和斜视图。俯视核对平面位置及接续，斜视核对任务要求观察的竖向关系和可见外观。
   截图提供可见事实，原生审查与重载结论仍以各自回执为准。

若游戏收紧了请求的镜头臂长，按实际镜头重新取景。取景后再检查所有控制点。

## 禁止事项

- 不进入、不写入 MapLevel04（「初见安芸」），也不在该教学关取证。
- 不读取或修改玩家已有存档，不覆盖任何已占用的手动槽。
- 不自行判定合规，不拿国标、项目规则或自设阈值拦截或改写请求。原生反馈原样交给调用方。
- 按仓库根目录 `docs/v1.1/MCP-PLAN.md` §5.1 第 8 条措辞。`not_evaluated`、`issues: []` 和「原生可达」都不得写成「通过」或「合规」。
  几何只报告事实及证据缺口，避免「满足」「超限」等判断。证据支持到哪一项，就写到哪一项。
