# WP5 离线实现与实机验收入口

工作树 `mcp3/wp5` 从 G2 的 `7c901a3` 开始。Shipping EXE SHA-256 为 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`。实机结果见文末。

同一套原生布点和提交流程按请求创建入口或出口。提交后以活动世界的主路、匝道、侧别和原生进出标志核对结果。已读到新道路但方向相反或连接证据不足时，两种工具都返回 `effect: partial`，附可查询的操作 ID 和实际读回。写工具的连接覆盖限于当次活动世界。[原生方向和站点样本](../WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) [生产读回重放](../../../src/bridge/tests/ramp_readback.lua)

WP1 的原始行 636 和 878 中，活动单例的主路 0 同时列有出口 1 和入口 2，各匝道也有对应的反向索引。`road_get` 可从活动编辑器的 `Map_Ramps` 读回这两端，并保留来源。两份记录都缺少连接里程。物理连接对象缺失时，对应站点输出 null，`station_source` 为 `unavailable`。两次重载样本均纳入离线测试。WP2 另有长出口保留实测里程的对照档。[WP1 原始快照](../WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) [WP2 实机记录](../WP2/live/REPORT.md)

## 离线集成

WP5 独立提交 `32783a6` 已在隔离分支合入 WP3 的 `2cdf44c`，公开 schema 由合并后的 TypeScript 生成。发布契约和候选契约均已编译，分别通过 13 项桥接测试。RoadKit 通过 1 项，MCP 通过 49 项。[发布契约测试](bridge-tests.txt) · [候选契约测试](candidate-tests.txt) · [RoadKit](roadkit-tests.txt) · [MCP](mcp-tests.txt)

针对 WP3 实测的短匝道撤销，离线夹具重放两种结果。原生核心与道路对象均确认移除、主线几何仍与写前不同，返回 `effect=partial`、`ramp_removed=true`、`geometry=false`。MCP 文本与重查保留该结果，审查仍能看到父路范围中的警告。父路的几何、车道、分段数及连接逐项核对成功，才可返回完整恢复。核心仍有匝道时如实报告读回冲突。[生产 Lua 夹具](../../../src/bridge/tests/ramp_readback.lua) · [台账夹具](../../../src/bridge/tests/feedback_ledger.cpp) · [MCP 往返](../../../src/mcp-server/tests/mcp.test.ts)

## 实机验收

父任务分配实机时段后，用集成工作树中的生产 Lua、MCP 和 `build/bridge-wp5-candidate/alignment_native.dll`。本次候选 DLL 的 SHA-256 为 `9C3B4A8028E593ED37C9F8ABA664D81CFE52E056031BCAAE37BCFA61E90AF461`。候选契约从该工作树的 `src/bridge/build-contracts.json` 复制，仅给上述游戏 SHA 的 MapLevel05 条目增加 `road_merge`，经现有 CMake 变量 `ALIGNMENT_BUILD_CONTRACTS` 嵌入。发布契约启用该能力须有 WP5 实测结果。

用现有安装和基线核验流程部署一次。每个场景分别用 `tools/wp2-session.ps1 -Action start` 建立隔离档与单 PID 中继，执行下列一个命令，然后用同一脚本的 `-Action close` 收尾。最后卸载并对照基线，保留安装清单、文件哈希和收尾核验。

```text
node tools/wp5-live.mjs exit
node tools/wp5-live.mjs entry
node tools/wp5-live.mjs template
```

出口场景复现短匝道，入口场景复现上游布点。驱动记录原始回执、反馈 ID、门禁、截图和几何，撤销后比对父路几何、原生车道与连接，再用更长路径重建。再次审查时分别记录新版本结论和同阶段提示。保存后新建一条标记道路，重载后验证标记道路消失、已保存的几何、横断面、连接方向与可测里程一致。模板场景在独立道路上变更整路模板，以已核对的原生历史步撤销。原生栈归属不足时保留拒绝，记录未达项。每档记录全部原生存档名称、路径和哈希。[验收驱动](../../../tools/wp5-live.mjs)

每个匝道场景在首次布点前保存独立检查点。如果撤销只移除了匝道，驱动保留部分结果及父路前后读回，用同档哈希和标记道路验证载回检查点，再进行修复。保存与重载分别记录站点前值、后值和方向来源。

### 短出口修正

同档首次分流已生效，回执保留「匝道长度不足」，审查返回 `issues`。撤销只移除了匝道，未能完整恢复父路，从原生菜单载入槽 1 后恢复原几何和连接。随后把鼻端从 160 m 改为 100 m，拉长出口。新匝道再次评估时未观察到同一告警，`design_review` 的 `issues` 为空，`verdict: not_evaluated`。

另存到槽 2 并重载后，主路 0、匝道 1、几何、横断面、原生段及行车道后继均与保存时一致，原生出口里程两次都为 99.667044455861 m。初版验收脚本用提交后立即读到的单段结果和保存后已刷新的四段主路比较，因 4 对 1 停止。复核同档回执中保存完成与重载后的数据，两次原生路网段和后继完全一致。短出口完整撤销仍未达成。[同档回执，第 30–47、77–95、161–170 行](test-user-95035902-5c77-49ef-b7bf-0b99368532af/receipts.jsonl) · [保存与重载复核](test-user-95035902-5c77-49ef-b7bf-0b99368532af/persisted-graph-check.json)

### 入口合流与整路模板撤销

另一份新档第一次入口合流写入生效，原生 `ShowTip` 和回执逐字同为「前方长度不足：110.098 - 98.558」。部分撤销后也用原生菜单恢复槽 1，再把入口鼻端移到 230 m。新入口的 `m_RoadOut=false`、`outIsSubHead=false`，两路 `design_review.issues` 为空，覆盖为 `not_evaluated`。槽 2 保存和重载均读到入口里程 229.32082553521 m，几何、横断面、分段与后继一致。[同档回执，第 33、72–90、159–168 行](test-user-8fecf2f6-808a-43c6-a27a-125845e34fc2/receipts.jsonl) · [原生提示对照](test-user-8fecf2f6-808a-43c6-a27a-125845e34fc2/native-tip.json) · [保存与重载复核](test-user-8fecf2f6-808a-43c6-a27a-125845e34fc2/persisted-graph-check.json)

整路模板切换实机生效，车道数组发生变化，随后的 `edit_undo` 预检返回 `E_NOT_FOUND` 和「没有可撤销的桥接操作」。整路换模板的专用撤销保持关闭。[独立模板实机档](test-user-86b517fc-1474-45fa-956b-8c3271bc6c8c/receipts.jsonl)
