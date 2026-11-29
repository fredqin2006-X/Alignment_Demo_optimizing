# rc1 安装与收尾记录

本轮由 Windows 交互会话 `1` 执行，`UserInteractive: true`。会话号 `01a226f8-5b26-7361-9615-915d799156c1`。候选工作树为 `build/v1.1-rc1`，`HEAD` 命中交接的 `043111dc676f5344390f35b4c3f97e561349dede`，受版本控制的文件无差异。[G2 交接单](../../G2/HANDOFF.md)

| 核验 | 实测 |
|---|---|
| 制品清单 SHA-256 | `85f463f12ba1753afbbd7e3d28c4ff54adfea1b3b98666d37a9a7e25738c3b96` |
| 桥接 DLL SHA-256 | `6924ec53d44a61ab5fb8f0def190b51ac26fc5c9e6ea2567a292fba80771d594` |
| MCP 入口 SHA-256 | `9631b976b132b3d5645507909b016c8adb69144027513cec5fdff4645f6ce825` |
| 发布 schema SHA-256 | `eaf750590dc2ec70b9d13a115de66b19bbaee1c9667a2256468ef9712c840117` |
| Shipping EXE SHA-256 | `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`，起止一致 |
| 安装前 | `wp7-session.ps1 -Action idle` 退出 0。`verify-install.ps1 -State Clean` 退出 0，`CHANGED 0 MISSING 0 ADDED 0` |
| 新安装 | 交接单 `install-bridge.ps1`，含 `-AllowWrite`，退出 0。`verify-install.ps1 -State Installed -ReleaseManifest ...` 退出 0，`CHANGED 0 MISSING 0 ADDED 30`。这 30 项为发布清单的 29 个文件和安装标记 |
| MCP 注册 | 用临时 stdio 客户端按交接单启动 `node`、冻结入口及截图根路径。初始化返回 `serverInfo.version: 1.1.0`，实机菜单和关卡状态都返回 `product_version: 1.1.0`。[初始化](mcp-receipts.jsonl#L4) · [菜单](mcp-receipts.jsonl#L5) · [关卡](mcp-receipts.jsonl#L7) |
| 卸载后 | 发布清单文件余量 0，安装标记不存在，游戏及报告器进程余量 0，桥接及验收客户端管道余量 0。[文件、进程与管道复核](post-uninstall.json) |
| 卸载后基线 | `CHANGED 0 MISSING 0 ADDED 79`，退出 1。79 项均为 `DSGame/Content/Config/Terrain/MapLevel05/PlayTemp/CacheCur/*.Elevations`，已做只读散列取证。[控制台](cleanup-console.txt#L95) · [缓存散列](terrain-cache.sha256) |

两次启动均使用交接单的 `dev-env.ps1`，从 Steam 本体启动，分别记录了独立 `-UserDir`。A1 进程 PID `4132`，正常退出后归档。A2 和 A3 使用 PID `22884`，同一游戏进程内重连 MCP，原生崩溃后保存转储并归档。Bridge 和 UE4SS 运行日志归档到 `build/v1.1-rc1/build/runtime-archives/acceptance-rc1-a1/` 与 `build/v1.1-rc1/build/runtime-archives/acceptance-rc1/`。卸载输出管道追加日志时发生参数集错误，卸载结果另由独立的基线核验、安装清单逐文件检查和空闲探测取得。[归档及核验控制台](cleanup-console.txt) · [隔离档和归档散列](artifacts.sha256)
