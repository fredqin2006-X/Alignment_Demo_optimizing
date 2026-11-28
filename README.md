# ALIGNMENT Demo 游戏 MCP 接入

AI 客户端通过本机 MCP 服务和可卸载的 UE4SS 桥接读取游戏状态、操作镜头并调用游戏原生道路编辑。道路与横断面由游戏判定，MCP 将游戏拒绝的提示原文交给调用方。当前工具及可用条件见[接口协议](docs/PROTOCOL.md)。

## 离线验证

在仓库根目录运行以下命令。测试使用独立模拟管道，覆盖 18 个 MCP 工具及写入前提、错误透传和断线重连。

```powershell
Push-Location src/mcp-server
npm ci
npm run build
npm test
Pop-Location
```

新版 Steam 构建的原生横断面接口和道路写入能力按游戏 EXE 的 SHA-256 逐项复验。游戏内测试使用新建存档。进度和验收条件见[开发计划](docs/MCP-PLAN.md)。

- [桥接组件](src/bridge/README.md)
- [协议 JSON Schema](docs/protocol-schemas.json)
- [第一阶段验收报告](docs/DEVELOPMENT-REPORT-phase1.md)和[旧构建使用手册](docs/USER-GUIDE.md)记录旧版环境与存档。
