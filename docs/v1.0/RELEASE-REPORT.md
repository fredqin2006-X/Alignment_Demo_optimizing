# ALIGNMENT Demo MCP v1.0 开发与验收报告

## 版本与范围

本地发布版本为 `1.0.0`，协议版本为 1。游戏范围是 Steam build 26976905 的「百里坦途」自由建造，Shipping EXE 的 SHA-256 为 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`。实机使用各自的隔离 `-UserDir`。MCP 的游戏写入覆盖道路与横断面编辑及其保存、恢复，车辆试验状态只读，驾驶与试验启停由游戏界面操作。[开发计划](MCP-PLAN.md) · [使用手册](../USER-GUIDE.md)

## 声明的能力

| 前提 | 工具 |
|---|---|
| 桥接连接与相应游戏状态 | `game_status`、`operation_get`、`camera_get`、`camera_set`、`camera_move`、`camera_orbit`、`camera_zoom`、`camera_focus`、`view_screenshot`、`road_list`、`road_get`、`terrain_sample`、`cross_section_templates`、`cross_section_get` |
| 命中构建契约及相应读取入口 | `traffic_verify`、`road_evaluate`、`design_review`、`feedback_ack`、`vehicle_trial_get` |
| 命中构建、百里坦途自由建造、开启写入和满足编辑状态 | `road_create`、`road_diverge`、`road_merge`、`road_delete`、`cross_section_select`、`cross_section_apply`、`edit_undo`、`game_save`、`game_reload_checkpoint` |

上表共 28 项。测试会话以 `tools/list` 和 `game_status.capabilities` 的实时交集确认当前可用工具。[构建契约](../../src/bridge/build-contracts.json) · [发布 schema](../protocol-schemas.json)

## 工作包

| 项目 | 证据 |
|---|---|
| WP0 基线、版本和能力声明 | [报告、盘点与离线测试](../../evidence/v1.0/WP0/REPORT.md) |
| WP1 与 G1 原生侦察 | [试验、拒绝前提和短出口四时点记录](../../probe/V1.0-RECON.md) |
| WP2 检查点 | [出口、入口、重复载入与回执滚动](../../evidence/v1.0/WP2/REPORT.md) |
| WP3 审查覆盖 | [逐路评估、界面对照与离线回归](../../evidence/v1.0/WP3/REPORT.md) |
| WP4 撤销与拒绝 | [实现及离线回归](../../evidence/v1.0/WP4/REPORT.md) |
| WP5 安装与资产完整性 | [所有权、更新门禁与发布清单离线证据](../../evidence/v1.0/WP5/REPORT.md) |
| WP6 冻结制品实机验收 | [稳定性、工具和独立模型的实机记录](../../evidence/v1.0/WP6/REPORT.md) |

## 交付限制

- 每份隔离档有七个可写手动槽。显式保存和备份只使用空槽。恢复用检查点身份，续写以拓扑核验为准。
- 分流、合流与整路换模板前保存检查点。三种操作的撤销预检返回 `E_GAME_STATE`，建路撤销仍由原生编辑器处理。
- G1 保留 `issues` 和 `not_evaluated`。要求原生确认通过时检查 `verdict == "passed"`。没有待处理条目时，正向证据仍可能缺失。
- 建路与分流的原生拒绝样本未达成，离线夹具覆盖原文与不生效回执。横断面拒绝是发布门禁样本。
- 未知游戏构建须重新适配，安装和隔离启动按 `E_VERSION_MISMATCH` 拒绝。

## 发布门禁

G2 冻结 RC4，源码提交为 `18245945cdfcb92e2a47f711c4cee89d20a0882d`，制品清单 SHA-256 为 `259cc2ea8501a83aa0bb60dd4857f85b5411dabc8aa86ba8434d6d62668663e1`。同次干净构建通过桥接 15/15、RoadKit 1/1、MCP 63/63，核对了 28 项公开工具。[制品清单](../../evidence/v1.0/G2/rc4/manifest.json) · [离线构建](../../evidence/v1.0/G2/rc4/offline-build.txt) · [能力声明核验](../../evidence/v1.0/G2/rc4/verification.json)

RC3 独立验收发现同一主线含入口和出口的存档在重载后返回重复的物理连接记录。RC4 修复后，先运行两家独立模型的实机验收复核这个问题，再完成一小时稳定性场景。两家模型分别记录到短匝道原生告警并修正，重载均为 `verified`，随后实际新增道路，独立游戏档结束时均有 4 条唯一道路。两次审查都返回 `not_evaluated` 且 `issues` 为空。[问题与修复](../../evidence/v1.0/WP2/REPORT.md#实机发现与改动) · [DeepSeek 核对结果](../../evidence/v1.0/WP6/rc4-deepseek2/acceptance.json) · [OpenAI 核对结果](../../evidence/v1.0/WP6/rc4-openai2/acceptance.json)

RC4 单会话运行 3,600.060 秒，完成 80 笔道路写入、4 次核验通过的重载，实际调用 28 项公开工具。回执丢失演练按原操作 ID 在重连后查到原建路已生效。原生反馈保留短入口、短出口告警和横断面拒绝原文。安装文件逐项匹配清单，卸载后 EXE 哈希一致，游戏与管道均关闭，资产核验 0 变更、0 缺失、0 新增。未知构建的安装和隔离启动拒绝使用受控夹具验收。[长会话核对结果](../../evidence/v1.0/WP6/rc4/acceptance.json) · [实机回执](../../evidence/v1.0/WP6/rc4/receipts.jsonl) · [收尾基线](../../evidence/v1.0/WP6/rc4/clean-after.txt) · [未知构建夹具](../../evidence/v1.0/WP5/installer-fixtures.txt)

G3 通过。本地标签 `v1.0.0` 指向上述冻结源码。完整验收记录和最终报告提交到本地 `main`。本机的冻结清单位于 `build/v1.0-rc4/build/release/1.0.0/manifest.json`。[开发计划记录](MCP-PLAN.md#7-状态)

## 四向涡轮立交附加试验

G3 通过后，用 `v1.0.0` 冻结制品在百里坦途隔离档建成两条分层的双向六车道高速主线，并写入四组右转的原生出口和入口。`v1.0/turbine-test` 随后验证了用于接续匝道的原生工具 `road_connect`，并修正连接写入回执和车道核验。候选制品通过桥接 16/16、RoadKit 1/1 和 MCP 67/67 项离线测试。实机通过 MCP 编辑道路并读取原生车道图，全程没有执行驾驶或车辆试验启停。[实机报告](../../evidence/v1.0/Turbine/REPORT.md)

附加测试发现后续控制点越界时可能遗留原生待同步状态。`22c04de` 在第一次点击前核验全部控制点，故意给出第三点越界后，同轮仍能建路并保存。修复已合入本地 `main`，本报告的 `v1.0.0` 标签对应 G3 的 RC4 制品。[视口修复实机复验](../../evidence/v1.0/Turbine/viewport-dev/viewport-check.json)

百里坦途全互通场景已建成并保存在同一隔离档的槽 6。两条主线均为设计时速 120 km/h 的双向六车道高速。最终重载通过拓扑核验，重连后的 MCP 读到 50 条唯一道路、156 条主线车道后继和 0 个局部连接缺口。四个直行方向连续，四条左转和四条右转均在游戏原生车道图逐段可达。最终采用短分流接独立跨线匝道，并降低南到西的跨线段末端标高，使南到西和西到北的匝道能够分层接续。[全互通存档、校验值与逐向路径](../../evidence/v1.0/Turbine/turbine-lower-south-feeder/acceptance.json) · [原生回执](../../evidence/v1.0/Turbine/turbine-lower-south-feeder/receipts.jsonl)

试验另发现端点连接未提交时，游戏可能保留源道路选区并阻塞存档。候选提交 `466cc6d` 清理并核验原生选区，实机复现失败后，存档预检、重载、续写与再次保存均通过。一次中间布局试验期间游戏原生崩溃，收尾时移走该轮留下的临时地形缓存。最终同档复验正常退出，Steam EXE 哈希一致，安装文件为 0 变更、0 缺失、0 新增。[选区修复实机复验](../../evidence/v1.0/Turbine/turbine-connect-cleanup-verified/cleanup-check.json) · [中间试验崩溃记录](../../evidence/v1.0/Turbine/turbine-short-offramps/crash-summary.json) · [最终资产核验](../../evidence/v1.0/Turbine/turbine-lower-south-feeder/clean-after.txt)

最后一轮的 `design_review` 保留四条游戏原文“缓和曲线构建失败”，均来自预览阶段，原生等级未知。原生设计审查状态为 `E_DESIGN_REVIEW_PENDING`。[最终原生审查](../../evidence/v1.0/Turbine/turbine-lower-south-feeder/receipts.jsonl)
