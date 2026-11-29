# ALIGNMENT Demo 游戏 MCP 接入

在 Windows 上，用支持 stdio 的 MCP 客户端读取 ALIGNMENT Demo 的道路、原生横断面、镜头和交通状态，也可以调用游戏的道路编辑和保存操作。游戏拒绝时，客户端收到游戏原文。道路已写入但带有游戏提示时，回执保留原文，交付前用 `design_review` 查看哪些道路版本仍有待处理项。

## 从源码运行

1. 在 Windows x64 安装 PowerShell 7、Node.js 20.19 或更高版本（含 npm）和 Python 3，确保 Windows 自带的 `curl.exe`、`tar.exe` 可用。
2. 检出发布标签（例如 `v1.1.0`），在干净的仓库根目录生成清单。脚本校验原生依赖的 SHA-256，构建 Win64 桥接与 TypeScript 服务，并运行离线测试。[发布报告](docs/v1.0/RELEASE-REPORT.md)

```powershell
Set-Location E:/Codex-bulid/Alignment_Demo_optimizing
pwsh -File ./tools/release-manifest.ps1
```

3. 退出游戏，在 Steam 安装目录添加可卸载的 UE4SS 桥接并核验安装。以下示例使用默认只读配置。

```powershell
$game = 'F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo'
$manifest = './tools/baseline/game-manifest.txt'
$release = './build/release/1.1.0/manifest.json'
./tools/install-bridge.ps1 -Root $game -UE4SS ./build/downloads/ue4ss -NativeDll ./build/bridge/alignment_native.dll -ReleaseManifest $release
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Installed -ReleaseManifest $release
```

4. 将客户端的 stdio 命令指向刚构建的 `src/mcp-server/dist/index.js`，按手册配置截图根目录。用以下命令启动独立测试用户，在游戏中新建「百里坦途」自由建造存档，连接后首先调用 `game_status {}`。[可复制的客户端配置、新存档和卸载步骤](docs/USER-GUIDE.md)

```powershell
./tools/dev-env.ps1 -StartGame -GameRoot $game
```

## 能力与验收

v1.1 面向 Steam build 26976905 的百里坦途自由建造，写入开启时公开 34 项工具。在 v1.0 的道路、横断面、镜头和交通读取之上，v1.1 增加端点连接 `road_connect`、纵断面读写（`road_profile_get`、`road_profile_set`）、桥梁与隧道区段读写（`road_structure_get`、`road_structure_set`）和交叉几何事实 `road_crossings`。几何事实只报事实，不判合规。`road_diverge.destination` 为实验性参数，尚无两端连接均核实的样本。原生车辆试验只提供状态读回。[能力矩阵、调用步骤与已知限制](docs/USER-GUIDE.md) · [v1.1 开发计划](docs/v1.1/MCP-PLAN.md) · [v1.0 工作包与门禁](docs/v1.0/MCP-PLAN.md)

项目技能 `.claude/skills/alignment-mcp/` 给出建造工作流、立交布局方法和外观自查清单。

`game_status.capabilities` 给出此刻可用的工具。桥接根据游戏 EXE 的实际 SHA-256、已适配能力、安装时的写入开关和当前关卡决定能否写入。选择活动横断面模板会影响随后新建的道路。对独立的已建整路换模板使用 `cross_section_apply`。读取已建道路的车道、护栏、标线和绿化带参数使用 `cross_section_get`。[使用手册与实测回执](docs/USER-GUIDE.md) · [构建契约](src/bridge/build-contracts.json)

- 编辑默认使用 `backup: "none"`。使用 `game_save` 后确认 `checkpoint.available`，记下 `checkpoint_id`。恢复后确认 `topology: "verified"` 再续写。写入超时后按原 `operation_id` 调用 `operation_get`。[操作步骤](docs/USER-GUIDE.md)
- 有待处理反馈时，已生效的写入返回 `review_state: "pending"`，`design_review` 返回 `E_DESIGN_REVIEW_PENDING` 和 `verdict: "issues"`。调用方显式接受时用 `feedback_ack` 登记理由。缺少当前道路版本的正向原生证据时，审查结果为 `not_evaluated` 或仍有 `issues`。[反馈协议](docs/PROTOCOL.md) · [实际审查与确认](evidence/mcp3/WP3/integrated-snapshot.json)
- 开发者构建、离线调试和协议导出见[桥接开发说明](src/bridge/README.md)。第二阶段的工具实测与独占复验步骤见[第二阶段报告](docs/phase2/DEVELOPMENT-REPORT.md)和[第二阶段开发者实机场景](tests/scenarios/WP7/run.md)。
- 工具参数、结果、错误和单位见[接口协议](docs/PROTOCOL.md)及[机器可读 schema](docs/protocol-schemas.json)。工作包和验收进度见[项目开发计划](docs/README.md)。
