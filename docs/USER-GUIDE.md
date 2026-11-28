# AlignmentBridge 使用手册

当前交付面向已校验的 **ALIGNMENT Demo 5.8.4-58902052** 隔离构建。桥接提供读取、镜头、截图、地形取样、规划预览、原生自动建路、右侧单车道出口、独立道路删除、近期操作撤销、原生保存重载与车道段检查。安装默认只读。

> 2026-11-28 更新：第一阶段的全长换模板、原生连接段渐变和按里程减道已移除，改由游戏原生横断面系统承担。项目 `build/` 目录已清空，下文引用的隔离游戏副本（`build/p0-game`、`build/p0-user`）、便携工具链（`build/toolchain`）、UE4SS 源码与发布包（`build/ue4ss-source`、`build/downloads`）以及各验收存档均不再存在，按下文操作前须重新准备。桥接仍钉在旧版 EXE 的 SHA-256 上，Steam 更新后的游戏只开放只读能力。

## 打开验收存档

从仓库根目录执行以下命令启动隔离副本，随后点「继续旅程」读取 `百里坦途_05_06`。该存档包含报告的道路、横断面和原生出口。

```powershell
$game = (Resolve-Path build/p0-game).Path
$data = (Resolve-Path build/p0-user).Path
Start-Process -FilePath "$game/DSGame/Binaries/Win64/DSGame-Win64-Shipping.exe" -WorkingDirectory $game -ArgumentList @("-UserDir=$data",'-windowed','-ResX=1280','-ResY=720','-NOINI')
```

## 构建

本次使用 Node 24.18.0、CMake 3.31.12、MinGW-w64/GCC 16.2.0。CMake 和编译器使用项目 `build/toolchain` 下的便携版。Windows 上确保 CMake、C/C++ 和相应构建工具在 PATH 中。本机有 MinGW 时可按下列命令构建。

```powershell
cmake -S src/roadkit -B build/roadkit -G "MinGW Makefiles" -DCMAKE_BUILD_TYPE=Release
cmake --build build/roadkit --parallel
ctest --test-dir build/roadkit --output-on-failure
cmake -S src/bridge -B build/bridge -G "MinGW Makefiles" -DCMAKE_BUILD_TYPE=Release -DUE4SS_LUA_RAW="E:/Codex-bulid/Alignment_Demo_optimizing/build/ue4ss-source/LuaRaw"
cmake --build build/bridge --parallel
Push-Location src/mcp-server
npm ci
npm run build
npm test
Pop-Location
```

`UE4SS_LUA_RAW` 应指向 RE-UE4SS v4.0.0 源码的 `deps/first/LuaRaw`。本版与发布提交 `30afe5fff94a94c2313e220b2002059a080da9a0` 的 Lua 5.4.7 配套。下载二进制使用正式发布包。 [UE4SS v4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0)

## 安装和撤除

安装脚本检查目标游戏已关闭、版本和可执行文件 SHA-256 均匹配，且 Win64 内没有其他 UE4SS 安装。对同一套包重复安装可安全退出。2026 年 11 月 28 日 00:56 的 Steam 更新沿用了同一个版本字符串，但已经换了 EXE。当前工作站的实际验证使用项目内隔离副本。

```powershell
$game = 'E:/Codex-bulid/Alignment_Demo_optimizing/build/p0-game'
./tools/install-bridge.ps1 -Root $game -UE4SS build/downloads/ue4ss -NativeDll build/bridge/alignment_native.dll
./tools/verify-install.ps1 -Root $game -Manifest tools/baseline/game-manifest.txt
./tools/uninstall-bridge.ps1 -Root $game
./tools/verify-install.ps1 -Root $game -Manifest tools/baseline/game-manifest.txt
```

卸载会移除这套安装所拥有的 `ue4ss` 目录及代理 DLL。桥接日志与桥接所生成的截图也位于该目录。需要保存的截图可在卸载前复制到项目目录。

## MCP 客户端和预览

按协议设置 MCP 客户端的 stdio 命令和截图目录。以隔离副本根目录替换配置示例中的路径。启动游戏并进入建造关卡后，用 `game_status` 检查版本、关卡和能力。当前原生写入支持 `MapLevel05`。 [协议与配置示例](PROTOCOL.md)

`road_list` 列出可读取的高速与一级公路。使用返回的 ID 调用 `road_get` 或进行 `dry_run: true` 规划。预览中的原生测量缺项和待核实规则列入 `violations`。 `cross_section_templates` 可查询原生模板编号、总宽度和设计速度。

## 原生写入与复验

1. 游戏关闭时编辑目标副本的 `DSGame/Binaries/Win64/ue4ss/Mods/AlignmentBridge/config.json`，把 `allow_write` 设为 `true`。当前验收副本已开启。
2. 进入关卡，在道路面板选择一次模板，保持游戏前台。调用工具时，建路控制点应处于当前可见建造区域。写前备份占用一个空的手动存档槽。
3. `E_WRITE_DISABLED` 提示写入未开启。 `E_GAME_STATE` 可由道路工具未初始化、窗口失焦、存档位用尽等引起。 `E_TIMEOUT` 后先读回道路和存档，确认状态后再操作。

验收存档重载后的只读复验可从项目根目录运行。

```powershell
$env:ALIGNMENT_SCREENSHOT_ROOT = (Resolve-Path build/p0-game/DSGame/Binaries/Win64/ue4ss/Mods/AlignmentBridge/screenshots).Path
node src/mcp-server/dist/write-scenario.js .clawbench/generated --reloaded
```

主验收档也可以用 `--ramp-traffic-120` 复跑两分钟的原生卡死计数和外侧车道到匝道的寻路测试。

从隔离存档 `Manual_1.dsarchive` 单独复制的干净测试环境重跑全流程时，省略 `--reloaded`，并先打开道路工具选一个模板。测试需要至少四个空的手动存档槽。建议为复跑指定新的图片输出目录。

删除及撤销的复跑从仅有 `Manual_6.dsarchive` 的隔离数据目录开始，使用 `--transactions`。流程需要六个空的手动存档槽。已验证删除后的存档位于 `build/p0-edit-retest`，读取 `百里坦途_05_07` 后运行 `--deletion-reloaded` 可核对读回和截图。

原生匝道撤销的复跑从独立的单主线基线开始，使用 `--ramp-undo`。匝道建造使用一个备份槽。撤销再使用两个槽，分别保存撤销前路网和供自动重载的撤销结果。已验证的撤销结果保存在 `build/p0-ramp-acceptance` 的 `百里坦途_05_07`，可用 `--ramp-undo-reloaded` 核对。

指定直线纵坡时，调用 `road_create` 并传入 `elevation_mode: "LinearProfile"`，以两个控制点的 `z` 设置起终点高程。纵坡验收从独立的单主线基线开始。先将镜头支点设为 `(70, 0, 14)` m、镜头臂长设为 650 m，再选择道路模板并运行 `--linear-profile`。流程使用一个备份槽和一个结果槽。验收档保存在 `build/p0-grade-acceptance` 的 `百里坦途_05_03`，重载后运行 `--linear-profile-reloaded` 核对。

接续既有独立直路时，`road_create` 另带 `extend_road_id`，并使用既有道路的末端点、接续终点和原模板。接续复跑从独立的单主线基线开始。镜头支点 `(70, 280, 14)` m、镜头臂长 900 m，选好模板后运行 `--extend-road`。场景包含偏离直线的预览撤回和有效接续，需要三个空槽。写入后通过 `--extend-road-reloaded` 复核。已提交接续可从回执的 `backup` 存档恢复。

模拟桥接用于验证 MCP 协议和客户端集成。由 `npm run mock` 启动，`--allow-write` 仅作用于模拟内存状态。模拟结果采用固定截图与模拟道路，适用规范仍由真实规划器评估。

## 源码依赖

- Roadkit 使用 doctest 2.4.12 和 nlohmann/json 3.12.0 的单头文件。
- 原生桥接使用 TinyXML-2 11.0.0 和 rxi/json.lua 0.1.2，许可声明随源文件。
