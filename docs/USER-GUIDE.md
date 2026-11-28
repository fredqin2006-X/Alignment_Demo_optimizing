# AlignmentBridge 使用手册

以下步骤使用 Windows x64、PowerShell 7 和本机 stdio MCP 客户端。桥接装在 Steam 游戏本体的 Win64 目录，测试存档放在仓库的独立用户目录。下列 PowerShell 示例在同一窗口、从仓库根目录运行。

## 构建和安装

安装 Node.js 20.19 或更高版本（含 npm）、Python 3，并准备好 Windows 的 `curl.exe` 和 `tar.exe`。首次构建会下载固定版本的 UE4SS、编译工具和 npm 依赖。仓库位置不同的机器应替换第一行。

```powershell
Set-Location E:/Codex-bulid/Alignment_Demo_optimizing
$game = 'F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo'
$manifest = './tools/baseline/game-manifest.txt'
./tools/dev-env.ps1
```

构建成功后应有 `build/bridge/alignment_native.dll`、已解压的 `build/downloads/ue4ss/` 和 `src/mcp-server/dist/index.js`。退出游戏。首次安装在干净的游戏目录执行以下步骤，每次核验退出码应为 0。

```powershell
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Clean
if ($LASTEXITCODE) { throw '游戏目录与基线不符，请核对上面的差异' }
./tools/install-bridge.ps1 -Root $game -UE4SS ./build/downloads/ue4ss -NativeDll ./build/bridge/alignment_native.dll
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Installed
```

安装器在 `DSGame/Binaries/Win64/` 下添加 `dwmapi.dll` 和带所有权标记的 `ue4ss/` 目录。已有第三方 UE4SS 安装时脚本会停止。`Installed` 状态检查基线文件的大小与哈希，并核对新增文件的位置和桥接必需文件。WP3 记录为 `CHANGED 0 MISSING 0 ADDED 26`，探针或运行日志可能改变新增文件数。[安装核验回执](../evidence/mcp/WP3/install.txt)

**需要写入测试时**，在安装命令末尾加 `-AllowWrite`。默认安装仍可移动镜头和截图。如果已有本项目的安装，安装器会直接返回。切换模式或换用新构建时，先保留需要的截图，按文末步骤退出和卸载，再按所需模式安装并核验。

```powershell
./tools/install-bridge.ps1 -Root $game -UE4SS ./build/downloads/ue4ss -NativeDll ./build/bridge/alignment_native.dll -AllowWrite
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Installed
```

## 配置 MCP 客户端

在支持 `mcpServers` 的客户端中添加以下配置。对于分别填写传输、命令、参数和环境变量的客户端，选择 **stdio**，使用同样的值。若客户端无法从 PATH 找到 `node`，将 `command` 改为 `node.exe` 的绝对路径。两个绝对路径分别对应源码构建位置和实际安装游戏的位置。

```json
{
  "mcpServers": {
    "alignment": {
      "command": "node",
      "args": ["E:/Codex-bulid/Alignment_Demo_optimizing/src/mcp-server/dist/index.js"],
      "env": {
        "ALIGNMENT_SCREENSHOT_ROOT": "F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo/DSGame/Binaries/Win64/ue4ss/Mods/AlignmentBridge/screenshots"
      }
    }
  }
}
```

保存配置并重新加载该服务。客户端负责启动 Node，Node 以当前 Windows 用户连接游戏内的本机管道 `\\.\pipe\alignment-bridge-v1`。同一时间使用一个客户端会话。工具列表在游戏关闭时也可显示，实际连接以 `game_status {}` 的回执为准。

## 用新存档连接

```powershell
./tools/dev-env.ps1 -StartGame -GameRoot $game
```

1. 记下终端输出的 `Fresh test user directory`。该命令直接启动 Steam 安装目录内的 Shipping EXE，传入全新的 `-UserDir`（仓库下的 `build/test-user-<GUID>/`）。每次运行都会另建目录。
2. 到主菜单后调用 `game_status {}`，应返回 `mode: "menu"`。在游戏中选「开始」，新建「百里坦途」自由建造游戏。再次调用应返回 `mode: "level"` 和 `level: "/Game/Maps/Levels/MapLevel05"`。
3. 先调用 `camera_get {}`、`road_list {}` 和 `view_screenshot {}`。新地图的道路数组可以为空。需要横断面时调用 `cross_section_templates {}` 枚举原生目录。已有道路时，从 `road_list` 取字符串编号，例如以 `{"road_id":"0"}` 调用 `road_get` 或 `cross_section_get`。截图回执含路径，MCP 客户端还会收到 PNG 图像。
4. 写入前查看 `executable_sha256`、`contract_hit`、`level_supported`、`allow_write` 和 `capabilities`。本次实测的 Steam EXE 为 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`。写入按工具逐项开放。其他哈希或关卡请以本次状态回执为准。表外哈希保留反射读取、镜头和截图。原生交通读取另查 `traffic_verify` 能力。[版本契约](../src/bridge/build-contracts.json) · [其他关卡的门禁回执](../evidence/mcp/WP3/off-map.jsonl)

## 在测试地图操作道路

先打开道路面板，选中原生模板，等待编辑器空闲，并使游戏窗口位于前台。需要设置检查点时，使用本次测试用户的空手动存档槽。以 `game_save {"dry_run":true}` 检查保存前提，成功返回 `{"dry_run":true,"ready":true}`。实际调用 `game_save {}` 后记下 `operation_id`、存档名 `name` 与从 1 开始的槽号 `slot`。该会话的手动档位于输出用户目录的 `Saved/DSRecord/Archive/Level_5/Manual_<slot>.dsarchive`。

- **建路与编辑。** 从模板目录取真实的键、道路等级和设计速度，在当前可见建造区选择控制点，坐标使用米。先以 `dry_run: true` 调用 `road_create`，准备提交时移除该字段。预检只检查接入前提。提交后用回执中的 `road_id` 读取结果。分流、删除及撤销也按 `capabilities` 和各自的请求 schema 调用。[工具参数](PROTOCOL.md)
- **横断面。** `cross_section_get` 返回已建道路当前模板键及原生车道数组。`cross_section_select` 选择随后新建道路使用的活动模板。例如，若目录含该键且状态开放该能力，可先传 `{"template_key":"EXPWY_4L_26m_100","dry_run":true}`。提交后的回执给出 `selected_key`、`previous_key` 和可选的备份名。WP1 在原生界面切换模板后，道路 0 在存档重载后仍为 `EXPWY_6L_34.5m`。[界面调用记录](../evidence/mcp/WP1/trace.txt) · [重载读回](../evidence/mcp/WP1/road-reload.jsonl)
- **备份与读回。** 默认 `backup: "none"`，普通编辑返回 `backup: null`。需要保留写前版本时，在该次请求里传 `backup: "slot"`。七个手动槽都满时，显式备份会在提交前报错，默认编辑仍可进行。用 `road_get` 和 `cross_section_get` 核对目标道路及相邻道路。[七槽实测](../evidence/mcp3/WP2/live/REPORT.md)
- **断线或超时。** 保留错误数据里的 `operation_id`。重新连接后将它传给 `operation_get`。先读 `receipt` 看原操作的结果，再读 `current_readback` 核对当前道路。实机测试的一次建路在客户端超时后已生效，重查可定位新道路，避免重复提交。[超时与重连记录](../evidence/mcp3/WP2/live/REPORT.md)

## 第二阶段实机回执

| 工作包 | 此次记录 |
| --- | --- |
| WP3 读取 | 在 MapLevel05 成功调用六个镜头工具、截图、地形采样、道路列表和交通读取。模板目录返回 86 项。[调用回执](../evidence/mcp/WP3/live-reads.jsonl) · [视口 PNG](../evidence/mcp/WP3/img_view.png) |
| WP6 道路与保存 | 保存到手动槽 1，创建并读回道路 0。分流回执给出主线 0、匝道 1、原生连接里程约 100.27 m。另一轮创建道路 2 后撤销，再次列出道路只剩 0。删除测试也返回成功。[保存与建路](../evidence/mcp/WP6/trial-writes.jsonl) · [分流](../evidence/mcp/WP6/trial-ramp.jsonl) · [建路撤销](../evidence/mcp/WP6/trial-create-undo.jsonl) · [删除](../evidence/mcp/WP6/trial-delete.jsonl) |
| WP5 横断面工具 | 已验证目录、道路车道明细、新建模板选择及独立整路换模板。原生拒绝的同次截图和回执见[Phase 2 报告](DEVELOPMENT-REPORT-phase2.md)。[WP5 交付记录](../evidence/mcp/WP5/REPORT.md)。 |

**给已有道路换模板。** 从 `cross_section_templates` 获取游戏键，从 `road_list` 获取目标 ID。对整条独立道路调用 `cross_section_apply`，例如 `{"road_id":"0","template_key":"EXPWY_4L_26m_100","dry_run":true}`。预检就绪后移除 `dry_run` 提交。成功时可从 `cross_section.lanes`、`road`、`previous_key` 和 `backup` 核对变更。关联道路可能一同变化时，桥接取消确认并报告原因。针对里程区间的局部套用仍未适配。[实际换模板回执](../evidence/mcp/WP5/run-KwE6Gv/receipts.jsonl)

## 排查与卸载

| 回执 | 操作 |
| --- | --- |
| `E_NOT_CONNECTED` | 核对游戏已启动、安装核验通过、客户端与游戏属于同一 Windows 用户，其他客户端已释放桥接。 |
| `E_WRITE_DISABLED` / `E_VERSION_MISMATCH` | 前者检查安装时的 `-AllowWrite`。后者比较实际 EXE 哈希与契约，Steam 更新后重新核对构建。 |
| `E_GAME_STATE` | 检查关卡、前台窗口和编辑器状态。保存或显式请求备份时还需核对空槽。若读档后出现“当前世界的原生编辑对象有歧义”，本次写入已停止，可用 `road_get` 与 `cross_section_get` 核对读档结果。原生交通读取还要求相应构建的 ABI 检查通过。 |
| `E_GAME_REJECTED` / `E_NOT_APPLIED` | 前者保留游戏提示原文和来源，后者可查看 `data` 中的前后读回。 |
| 截图返回 `E_INTERNAL` | 核对客户端的 `ALIGNMENT_SCREENSHOT_ROOT` 指向当前安装的 screenshots 目录。PNG 超过 4 MiB 时可指定较小的宽高重试。 |

结束测试后退出 MCP 会话，正常关闭游戏。若要保留截图或 `ue4ss/Mods/AlignmentBridge/bridge.log`，先复制到仓库或其他目录。卸载移除本项目拥有的 UE4SS 目录和代理 DLL。测试用户目录与存档保留在仓库 `build/` 下。

```powershell
./tools/uninstall-bridge.ps1 -Root $game
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Clean
```

干净基线的预期末行为 `CHANGED 0 MISSING 0 ADDED 0`，退出码为 0。[WP3 卸载核验](../evidence/mcp/WP3/uninstall.txt)
