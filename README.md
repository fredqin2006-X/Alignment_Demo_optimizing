# ALIGNMENT Demo 游戏 MCP 接入

在 Windows 上，用支持 stdio 的 MCP 客户端读取 ALIGNMENT Demo 的道路、原生横断面、镜头和交通状态，也可以调用游戏的道路编辑和保存操作。游戏负责判定操作结果，桥接把捕获到的游戏拒绝提示原文返回给客户端。

## 从源码运行

1. 在 Windows x64 安装 PowerShell 7、Node.js 20.19 或更高版本（含 npm）和 Python 3，确保 Windows 自带的 `curl.exe`、`tar.exe` 可用。
2. 在仓库根目录运行离线构建。首次运行需要网络下载依赖。脚本校验原生依赖的 SHA-256，构建 Win64 桥接与 TypeScript 服务，并运行桥接、roadkit 和 MCP 测试。

```powershell
Set-Location E:/Codex-bulid/Alignment_Demo_optimizing
pwsh -File ./tools/dev-env.ps1
```

3. 退出游戏，在 Steam 安装目录添加可卸载的 UE4SS 桥接并核验安装。以下示例使用默认只读配置。

```powershell
$game = 'F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo'
$manifest = './tools/baseline/game-manifest.txt'
./tools/install-bridge.ps1 -Root $game -UE4SS ./build/downloads/ue4ss -NativeDll ./build/bridge/alignment_native.dll
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Installed
```

4. 将客户端的 stdio 命令指向刚构建的 `src/mcp-server/dist/index.js`，按手册配置截图根目录。用以下命令启动独立测试用户，在游戏中新建「百里坦途」自由建造存档，连接后首先调用 `game_status {}`。[可复制的客户端配置、新存档和卸载步骤](docs/USER-GUIDE.md)

```powershell
./tools/dev-env.ps1 -StartGame -GameRoot $game
```

## 能力与验收

本次 Steam 构建的逐工具实测、存档重载、拒绝提示和安装完整性记录见[第二阶段开发与验收报告](docs/DEVELOPMENT-REPORT-phase2.md)。

`game_status.capabilities` 给出此刻可用的工具。桥接根据游戏 EXE 的实际 SHA-256、已适配能力、安装时的写入开关和当前关卡决定能否写入。选择活动横断面模板会影响随后新建的道路。对独立的已建整路换模板使用 `cross_section_apply`。读取已建道路的车道、护栏、标线和绿化带参数使用 `cross_section_get`。[使用手册与实测回执](docs/USER-GUIDE.md) · [构建契约](src/bridge/build-contracts.json)

- 开发者构建、离线调试和协议导出见[桥接开发说明](src/bridge/README.md)。独占游戏、从新存档复验的场景见[开发者实机场景](tests/scenarios/WP7/run.md)。
- 工具参数、结果、错误和单位见[接口协议](docs/PROTOCOL.md)及[机器可读 schema](docs/protocol-schemas.json)。工作包和验收进度见[项目开发计划](docs/MCP-PLAN.md)。
