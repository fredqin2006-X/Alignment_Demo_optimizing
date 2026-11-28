# 真实游戏镜头和道路读取场景

1. 在隔离副本安装桥接，从自由建造加载 `MapLevel05` 中原生建造的一条约 524 m、120 km/h、双向各三车道的测试直路。
2. 配置 `ALIGNMENT_SCREENSHOT_ROOT` 为隔离副本的 `DSGame/Binaries/Win64/ue4ss/Mods/AlignmentBridge/screenshots`。
3. 从仓库根运行 `node src/mcp-server/dist/scenario.js`。脚本经官方 MCP SDK 依次核对状态、臂长、视点平移、旋转、道路读取、路上里程聚焦、PNG、规范查询与只读保护，并恢复初始镜头。
4. 截图留在 `.clawbench/generated/img_alignment_road.png`。是手动原生建造并重载的读回证据。WP6/WP7 的原生自动建路与分流提交另见开发报告。
