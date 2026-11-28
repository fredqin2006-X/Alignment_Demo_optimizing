# WP2 MCP 离线验收

2026-11-28，在 `mcp/wp2` 工作树的 `src/mcp-server` 目录执行验证。游戏 EXE 实测 194,619,904 字节，SHA-256 为 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`，与计划 §2.1 一致。游戏保持离线，本次新建游戏存档数为零。 [环境与哈希](mcp-environment.json)

| 验收项 | 结果 | 证据 |
|---|---|---|
| 依赖与编译 | `npm ci --no-audit --no-fund` 与 `npm run build` 成功。构建时一并移除两份第一阶段场景脚本的旧编译产物。 | [依赖安装](mcp-npm-ci.txt) · [构建输出](mcp-build.txt) |
| 工具与协议 | 用 `node dist/protocol-schema.js` 重新导出协议。SDK 经 stdio 与独立模拟管道调用全部 18 个工具，逐个校验输出和发布的 schema。 | [测试输出](mcp-tests.txt) · [导出协议](../../../docs/protocol-schemas.json) |
| 写入前提 | 五个写工具的就绪回执一致；检查期间道路、撤销目标和存档编号保持原值。禁写、构建未适配、关卡或编辑器未就绪、目标缺失和参数类型错误均有测试。 | [离线测试](../../../src/mcp-server/tests/mcp.test.ts) · [运行输出](mcp-tests.txt) |
| 提示透传 | 模拟拒绝的中文标点、换行及首尾空格在 MCP 文本和结构化消息中逐字一致。来源字段和两条有序提示保留，无提示未生效时保留固定消息与前后读回。 | [断言与样例原文](../../../src/mcp-server/tests/mcp.test.ts) · [运行输出](mcp-tests.txt) |
| 重连 | 停止并重启模拟桥接，同一 MCP 会话先收到断线错误，随后恢复读取。 | [运行输出](mcp-tests.txt) |
| 代码检索与文档链接 | 本次交付范围的规范关键字检索零命中。全库链接检查未达成，第一阶段历史报告第 54、168 行仍引用已删除的规范出处。 | [检索](mcp-scan.txt) · [链接检查](mcp-links.txt) |

写入回执已移除规划字段。只读 `road_get.width_polys` 保留原生 OpenDRIVE 宽度数据。旧版真实管道场景脚本已删除，新建存档的游戏内场景待 WP7。此次仅验证 MCP 的 WP4 提示透传；游戏提示捕获、弹窗及屏幕原文对照仍待游戏内验证。 [协议](../../../docs/PROTOCOL.md)
