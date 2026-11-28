# ALIGNMENT Demo MCP v1.0 开发与验收报告

## 版本与范围

目标制品版本为 `1.0.0`，协议版本为 1。游戏范围是 Steam build 26976905 的「百里坦途」自由建造，Shipping EXE 的 SHA-256 为 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`。实机使用各自的隔离 `-UserDir`。车辆试验为只读状态，MCP 写入覆盖道路与横断面编辑及其保存、恢复。[开发计划](MCP-PLAN.md) · [使用手册](../USER-GUIDE.md)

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

RC3 完成长会话和全工具回归。独立模型在同一主线含入口和出口的存档重载后发现物理连接重复，故 RC3 未通过。RC4 纳入修复，发布决定取决于 RC4 的独立模型和长会话结果。[RC3 验收](../../evidence/v1.0/WP6/REPORT.md) · [实机复验](../../evidence/v1.0/WP2/REPORT.md#实机发现与改动)

用户追加的四向涡轮立交安排在 v1.0 验收完成后，使用百里坦途隔离档和公开 MCP 验证。
