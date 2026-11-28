# WP8 发布构建、文档与卸载

使用仓库默认的构建契约编译 Win64 桥接。Windows 游戏 EXE 的类型与 SHA-256 已在安装前和卸载后核对。发布版现场安装后，DLL 和两份关键 Lua 文件与工作区文件哈希相同。安装前后核对原始游戏文件，新增项由项目安装器提供。[发布文件哈希](release-build.json) · [入场基线](before.txt) · [安装核验](installed.txt)

使用新的隔离用户目录启动原生主菜单，MCP 握手命中 Steam EXE 哈希，发布写入契约只包含 MapLevel05。已启用检查点、逐路评估、合流及车辆结果查询。车辆启动和中止仅在 WP7 的实机候选中验证，发布契约未启用。本次冒烟未创建存档。[发布版握手与存档清单](smoke.json) · [隔离会话](smoke-session.json) · [候选端到端同轮验证](../WP7/integrated-build/final-regression-run.txt)

桥接 15 项、RoadKit 1 项、MCP 52 项、车辆场景与负向取证 11 项通过。三个实机告警原帧及其报告引用的源文件哈希均一致，两个匝道修正档的回执哈希也一致。协议 schema 已从 TypeScript 重新生成，与提交内容一致。[桥接](bridge-tests.txt) · [RoadKit](roadkit-tests.txt) · [MCP](mcp-tests.txt) · [场景](scenario-tests.txt) · [证据完整性](evidence-check.txt) · [文档链接核验](link-check.txt)

退出发布版隔离游戏后卸载，核验结果为 `CHANGED 0 MISSING 0 ADDED 0`。备用图候选随后也已卸载，Steam 目录再次通过同一基线核验，游戏进程与桥接管道计数均为 0。[发布版卸载](uninstall.txt) · [发布版基线](final-clean.txt) · [候选卸载](post-map04-uninstall.txt) · [最终基线](post-map04-clean.txt) · [最终进程和 EXE 哈希](post-map04-idle.json)
