# WP2 检查点与拓扑恢复

使用独立隔离档。每个场景的 `receipts.jsonl` 首行列出运行时 DLL、Lua、MCP dist、构建契约及 Steam EXE 哈希。各 `profile.json` 记录存档名称路径、大小和 SHA-256。这里是开发验收记录。

| 场景 | 结果 |
|---|---|
| 正常出口 | 短出口原生告警，两次恢复同一主线检查点，修正、逐路评估、再保存与重载、后续建路均已实测。三次重载皆为 `verified`。[回执](exit-e/receipts.jsonl) · [隔离档](exit-e/profile.json) |
| 正常入口 | 短入口原生告警，两次恢复同一主线检查点，修正、逐路评估、再保存与重载、后续建路均已实测。三次重载皆为 `verified`。[回执](entry-e/receipts.jsonl) · [隔离档](entry-e/profile.json) |
| 短出口 | 已存盘的短出口原生重载并核对为 `verified`。[回执](short-e/receipts.jsonl) · [隔离档](short-e/profile.json) |
| 同一主线的入口与出口 | 先移除短出口，再修正并保存正常出口和入口。重载回执为 `verified`，两条连接的方向和原生里程与保存前逐项一致，随后成功建路。[回执](combined-f/receipts.jsonl) · [隔离档](combined-f/profile.json) |
| 回执滚动边界 | 最终开发制品在同一隔离档新增、删除共 66 笔，最早检查点恢复为 `verified`。[回执](journal-e/receipts.jsonl) · [隔离档](journal-e/profile.json) |
| 离线异常注入 | 覆盖保存前快照失败、存盘后登记失败、七槽、过期身份、拓扑差异和缺失读源、重查门禁及最长帧。C++/Lua 15 项。[桥接测试](bridge-tests-retirement.txt) · [MCP 夹具](../../../src/mcp-server/tests/checkpoints.test.ts) |

## 实机发现与改动

原生加载主线检查点后，旧匝道实体仍可被世界枚举。初版将其计入活动道路，返回 `unverified`。修复后结合当前编辑器核心与 OpenDRIVE 注册表证明旧对象退出，并在同世界再次加载时保留已验证的旧对象身份。后续新匝道复用相同编号时，新的几何、注册与物理对象继续核对。真正的核心、注册表差异仍停止写入。[初版重载失败](exit/receipts.jsonl) · [第二次读档后的编号冲突](exit-d/receipts.jsonl)

RC3 独立验收重载入口与出口同存的检查点后，游戏在同一世界为两条连接各返回了两条完全一致的物理记录。`021a68c` 仅在活动编辑器有唯一双向互证且物理端点、方向、里程及其他原生连接字段精确一致时去重。字段差异、缺少有效方向或里程、互证缺失、互证歧义均由离线夹具继续验证为不可放行。[RC3 原始回执](../WP6/rc3-openai-sol/agent-receipts.jsonl) · [离线夹具](../../../src/bridge/tests/reload_checkpoint.lua) · [百里坦途复验](combined-f/receipts.jsonl)

一次前台切换失败发生在进地图前，另一次测试辅助脚本重复打开已恢复的工具栏而关掉了编辑模式。测试驱动已修正，后续按桥接恢复的编辑器状态直接续写。[前台失败](exit-recheck/receipts.jsonl) · [脚本续写失败](exit-c/receipts.jsonl)

最终开发轮结束后，运行输出已归档，Shipping EXE 的哈希与开始时一致，游戏本体核验 0 变更、0 缺失、0 新增。[运行输出](runtime-archive-e.txt) · [EXE 哈希](exe-e-after.txt) · [干净基线](clean-after-e.txt)
