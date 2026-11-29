# v1.1 验收交接单：rc1

主持方 2026-11-29 在 G2 写给验收会话。按 [v1.1 验收计划](../../../docs/v1.1/ACCEPTANCE-PLAN.md) 验收本候选，本文只提供该计划规则 1 要求的候选信息和命令。

## 候选

| 项 | 值 |
|---|---|
| 候选编号 | `rc1` |
| 冻结提交 | `043111dc676f5344390f35b4c3f97e561349dede`（`main`，`VERSION` = `1.1.0`） |
| 候选工作树 | `E:\Codex-bulid\Alignment_Demo_optimizing\build\v1.1-rc1`（分离头，已在其中完成干净构建） |
| 制品清单 | 工作树内 `build/release/1.1.0/manifest.json`，SHA-256 `85f463f12ba1753afbbd7e3d28c4ff54adfea1b3b98666d37a9a7e25738c3b96`；副本见 [rc1/manifest.json](rc1/manifest.json) |
| 桥接 DLL | `build/bridge/alignment_native.dll`，SHA-256 `6924ec53d44a61ab5fb8f0def190b51ac26fc5c9e6ea2567a292fba80771d594` |
| MCP 入口 | `src/mcp-server/dist/index.js`，SHA-256 `9631b976b132b3d5645507909b016c8adb69144027513cec5fdff4645f6ce825` |
| 发布 schema | `docs/protocol-schemas.json`，SHA-256 `eaf750590dc2ec70b9d13a115de66b19bbaee1c9667a2256468ef9712c840117` |
| 游戏 EXE | `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`（Steam build 26976905） |
| 公开工具 | 34 项，清单见 [rc1/verification.json](rc1/verification.json)；`road_diverge.destination` 为实验性 |
| 冻结时离线测试 | 桥接 19/19、RoadKit 1/1、MCP 71/71；`release-manifest.ps1 -Check` 通过。[构建日志](rc1/release-build.txt) |

**候选工作树里不要改任何受版本控制的文件**，也不要重新构建：改了就不再是这个候选。工作树的 `build/` 下可以放运行产物（隔离存档、运行归档）。

## 证据目录

验收报告和小文件写到 `E:\Codex-bulid\Alignment_Demo_optimizing\evidence\v1.1\acceptance\rc1\`（根检出，不要提交），大文件放候选工作树的 `build/`，并在报告里记路径和 SHA-256。

## 命令

以下在 PowerShell 7 中运行（找不到 `pwsh` 时用 `%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe`；`tools/wp7-session.ps1` 需要 PowerShell 7）。先确认当前进程不在会话 0：`(Get-Process -Id $PID).SessionId`。

```powershell
Set-Location E:\Codex-bulid\Alignment_Demo_optimizing\build\v1.1-rc1
$game = 'F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo'
$manifest = './tools/baseline/game-manifest.txt'
$release = './build/release/1.1.0/manifest.json'
(Get-FileHash "$game\DSGame\Binaries\Win64\DSGame-Win64-Shipping.exe" -Algorithm SHA256).Hash
./tools/wp7-session.ps1 -Action idle
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Clean
```

**A0 安装**（写入开启）：

```powershell
./tools/install-bridge.ps1 -Root $game -UE4SS ./build/downloads/ue4ss -NativeDll ./build/bridge/alignment_native.dll -ReleaseManifest $release -AllowWrite
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Installed -ReleaseManifest $release
```

`build/downloads` 是真实目录，不是联接；安装脚本会拒绝联接里的 UE4SS 载荷。

**启动隔离新档**：

```powershell
./tools/dev-env.ps1 -StartGame -GameRoot $game
```

记下输出的 `Fresh test user directory`。到主菜单后新建「百里坦途」自由建造。

**A5 收尾，顺序不能换**：先归档运行输出，再卸载，再核对基线。

```powershell
./tools/live/archive-runtime.ps1 -Root $game -Run 'acceptance-rc1'
./tools/uninstall-bridge.ps1 -Root $game
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Clean
./tools/wp7-session.ps1 -Action idle
```

## MCP 服务注册

服务从候选工作树启动。`mcpServers` 形式：

```json
{
  "mcpServers": {
    "alignment": {
      "command": "node",
      "args": ["E:/Codex-bulid/Alignment_Demo_optimizing/build/v1.1-rc1/src/mcp-server/dist/index.js"],
      "env": {
        "ALIGNMENT_SCREENSHOT_ROOT": "F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo/DSGame/Binaries/Win64/ue4ss/Mods/AlignmentBridge/screenshots"
      }
    }
  }
}
```

Codex 的 `config.toml` 形式：

```toml
[mcp_servers.alignment]
command = "node"
args = ["E:/Codex-bulid/Alignment_Demo_optimizing/build/v1.1-rc1/src/mcp-server/dist/index.js"]
env = { ALIGNMENT_SCREENSHOT_ROOT = "F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo/DSGame/Binaries/Win64/ue4ss/Mods/AlignmentBridge/screenshots" }
```

连接后 `game_status` 的 `product_version` 应为 `1.1.0`，`tools/list` 应为 34 项。

## 发布物位置

都以候选工作树为准：`README.md`、`docs/USER-GUIDE.md`（含“已知限制”）、`docs/PROTOCOL.md`、技能 `.claude/skills/alignment-mcp/SKILL.md` 及其 `references/`。Codex 不会自动加载 `.claude/skills`，请直接读该文件。
