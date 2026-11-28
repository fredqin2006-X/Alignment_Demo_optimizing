# WP2 离线交付

2026-11-28，分支 `mcp3/wp2`，基线 `main@33d80d8`，独立工作树 `build/phase3-wp2`。开发前用 PowerShell `Get-FileHash -Algorithm SHA256` 读取游戏文件，Shipping EXE 命中计划限定的构建。

| 文件 | SHA-256 |
| --- | --- |
| `DSGame/Binaries/Win64/DSGame-Win64-Shipping.exe` | `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D` |
| `DSGame.exe` | `B49B8028294D87B31D64BAAE8D297DBB1CE20A0D327AF5493CA92BB232A08152` |

## 离线结果

| 验证 | 本轮结果 |
| --- | --- |
| MinGW Release 构建与桥接 CTest | DLL 构建成功，11/11 通过，含生产 Lua 状态机、撤销、读回、选区和 4 MiB 帧测试。[桥接输出](bridge-tests.txt) |
| RoadKit CTest | 独立构建，1/1 通过。[RoadKit 输出](roadkit-tests.txt) |
| MCP 服务 | Node 24.18.0，工作树内 `npm ci --offline`，TypeScript 构建成功，Vitest 43/43 通过，含公开 schema 一致性检查。[MCP 输出](mcp-tests.txt) |

七个模拟槽位分别由六次显式保存和一次显式备份占用。此后 `backup: "slot"` 写入失败，默认备份策略下的建路、整路换模板、分流、删除和撤销连续执行 13 轮。65 份回执的 ID 各异，备份字段均为 null，七个槽位的名称和槽号保持一致。按 ID 可查最后 64 次写入，再前一份返回 `E_NOT_FOUND`。[测试用例](../../../src/mcp-server/tests/apply.test.ts) · [运行记录](mcp-tests.txt)

重载夹具中两个有效编辑器共享一个世界，旧编辑器枚举在先。生产 Lua 状态机经静态入口取得新编辑器，在默认无备份路径建路并原生撤销。独立用例分别改变静态返回状态、对象身份、子系统数量、道路编号、端点、末里程和关卡选区，均得到 `E_GAME_STATE`。原生撤销栈所有权检查和限定范围删除逆操作沿用现有实现。[夹具与断言](../../../src/bridge/tests/scoped_undo.lua) · [运行记录](bridge-tests.txt)

模拟桥接完成建路后丢弃回包。通过 stdio 的 MCP 调用实际等到 30 秒超时，收到 `effect: "unknown"` 和操作 ID。重连后 `operation_get` 返回原成功回执，当前世界只有 `mock-1`。删除该路后再次查询，原回执仍含该 ID，当前道路集合为空。[端到端用例](../../../src/mcp-server/tests/mcp.test.ts) · [运行记录](mcp-tests.txt)

## 待实机验收

**计划中的实机完成标准未达成。** 本次仅运行离线夹具与模拟管道。游戏启动、桥接安装和连接、游戏窗口操作均为零。新建游戏存档数为零，无存档哈希。

1. 在隔离的 MapLevel05 新档完成至少 20 次混合写入。核对每个手动槽的文件名和哈希，覆盖默认、显式备份和满槽拒绝。
2. 两份新档分别保存、重载、逐种调用写工具、另存和再次重载。对比目标及非目标道路的几何、横断面、连接和选区。重点核对重载后道路对象的左右绘制端点、横向偏移和末里程能否与活动核心对应，以及原有选区、临时选区和确认框期间的子系统读回。
3. 使用真实桥接验证提交后丢失回包、游戏线程读回超时和重新连接。保留错误、操作 ID、查询原回执和当前路网，并核对道路数量。

WP1 第 6 项的双编辑器、单世界子系统和静态入口成功结果来自本次任务交接。上述离线结果覆盖 WP2 对这些条件的处理。实机取证要求见[开发计划 WP2](../../../docs/MCP-PLAN.md)。
