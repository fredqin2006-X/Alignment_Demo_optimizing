# WP7 四处一致性核对

主持方 2026-11-29 在 `main` `e0c8c0f` 上核对，不需要游戏。比对对象：`src/mcp-server/src/tools.ts` 的工具定义、`src/bridge/build-contracts.json` 的构建契约、`docs/protocol-schemas.json` 的发布 schema、[协议](../../../docs/PROTOCOL.md)与[手册](../../../docs/USER-GUIDE.md)的能力矩阵。

## 结果

| 比对 | 结果 |
|---|---|
| 代码定义的工具 | 36 项 |
| 发布 schema 的方法（不含 `bridge.hello`） | 34 项；与代码相差的 `vehicle_trial_start`、`vehicle_trial_abort` 不在发布契约内 |
| 构建契约 `features` | 20 项，全部出现在两份文档的能力矩阵中 |
| 协议能力矩阵 | 34 项（基础 14 + 契约 2 + 交通 1 + 关卡 5 + 写入 12），与 schema 集合相同 |
| 手册能力矩阵 | 34 项（基础 14 + 契约扩展 8 + 写入 12），与协议集合相同 |
| 运行时 `tools/list` 与 `game_status.capabilities` | 由 MCP 测试 `published schemas match every advertised MCP tool`（`src/mcp-server/tests/mcp.test.ts`）在模拟桥接上断言：34 项、两者集合相等、schema 方法数为工具数加一、两项车辆试验写入返回 `E_GAME_STATE` |
| `road_diverge.destination` | 四处都保留该参数；工具说明、协议、手册、README、技能和验收计划都标为实验性（U17） |

基础 14 项：`game_status`、`operation_get`、`camera_get`、`camera_set`、`camera_move`、`camera_orbit`、`camera_zoom`、`camera_focus`、`view_screenshot`、`road_list`、`road_get`、`terrain_sample`、`cross_section_templates`、`cross_section_get`。

## 本次文档改动

- 手册：安装示例改为发布标签与 `1.1.0` 制品清单；能力矩阵去掉“开发版”；新增“已知限制”一节，列出 U16 各项、U17 和本版推迟项及替代做法。
- README：能力段落按 v1.1 重写，安装示例改为发布标签。
- `CHANGELOG.md`：“未发布”改为 `1.1.0` 一节（新增、变更、修复、已知限制），日期在 G3 填写。

## 留给 G2

更正（G2 复核）：上一版此处列出的 `src/mcp-server/tests/mcp.test.ts` 第 23、34 行、`src/bridge/CMakeLists.txt` 第 52 行和 `tools/test-install-bridge.ps1` 的几处，都在临时目录里写入自备的版本号，用来测试版本格式校验，与仓库的 `VERSION` 无关，不需要改。真正依赖仓库版本的只有 `mcp.test.ts` 中断言 `serverInfo.version` 与 `game_status.product_version` 的两行，G2 已改为读取 `VERSION`。
