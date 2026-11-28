# WP0 基线、版本与工具声明

- 产品版本由根目录的 VERSION 提供。CMake 在编译时注入桥接，MCP 构建写入 dist；握手保留协议号 1。
- 发布契约只包含 Steam build 26976905 和 MapLevel05。MCP 根据当前 `game_status.capabilities` 列出工具。候选契约的试验启停仍可单独在模拟环境验证。教学关夹具验证 `level_supported:false` 和 `allow_write:false`。
- 共享隔离会话入口是 `tools/live/session.ps1`。阶段脚本已注明归档。教学关地图切换入口已撤下，历史证据与工作树保留。

| 检查 | 结果 |
|---|---|
| 桥接 | [15/15](bridge-tests.txt) |
| RoadKit | [1/1](roadkit-tests.txt) |
| MCP | [53/53](mcp-tests.txt) |
| 仓库存量 | [盘点](inventory.md) |
