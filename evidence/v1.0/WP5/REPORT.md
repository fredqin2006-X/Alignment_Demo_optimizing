# v1.0 WP5 离线开发报告

## 交付范围

WP5 离线安装、卸载、核验、依赖锁定和发布清单在 `v1.0/wp5` 开发。产品版本读取根目录 `VERSION`，由主持方在集成时提供。Steam 安装、游戏启动、桌面操作和 G2 冻结属于后续验收。

## 离线验收

- [安装夹具回执](installer-fixtures.txt)覆盖初装、同版无操作重装、版本与写入模式差异、相同版本但 DLL 变更、残缺安装恢复、第三方同名冲突及所有权路径越界。卸载后原始文件核验返回 `CHANGED 0 MISSING 0 ADDED 0`。预置第三方文件、用户修改的配置及安装后生成的文件均按原字节保留并逐项输出。
- 旧 `0.1.0` 标记触发可回退的备份流程。夹具验证迁移、卸载和原样恢复的完整树哈希。版本化清单中的文件路径和哈希用于判定卸载所有权。预先存在的目录和不匹配的文件会保留。
- 未知 EXE 夹具验证资产完整性与构建兼容性独立。对更新后的文件重采基线可以得到 `0/0/0`。只读安装、写入安装和 `dev-env -StartGame` 仍返回 `E_VERSION_MISMATCH`。未知构建的只读能力和实际 MCP 回执未做实机验证。
- `-Phase3Probe` 保留既有 EXE SHA-256 门槛。夹具验证了探针文件和启用配置的暂存，以及不匹配构建的拒绝路径。实际探针启动由 WP1 验证。已知构建的 `dev-env -StartGame` 保留 `Fresh test user directory: …` 输出，供 `tools/wp2-session.ps1` 使用。

- [干净离线构建](offline-release-build.txt)通过桥接 15/15、RoadKit 1/1、MCP 52/52。构建克隆的提交为 ce6a5569705effe40e2c93fe5c7e7dd0abcb667e，其文件树相对 WP5 实现 a89139e 仅多根目录 VERSION 1.0.0。清单位于 WP5 工作树的 build/wp5-release-fixture/build/release/1.0.0/manifest.json，SHA-256 为 cc1027ebc074304d632f18f8448c287b6cd52f23e75236062b9fb5301307aa8b。
- [发布清单复核](release-manifest-checks.txt)独立读取 21 个制品哈希、两种模式各 27 个安装文件及依赖锁定值。切换区域设置复跑时清单哈希一致。篡改 DLL、修改 UE4SS 解包文件、污染源码树以及换用其他干净提交都会被拒绝。

## 主持方接续

1. 集成 WP5 并提交根目录 `VERSION`，值为 `1.0.0`。如需重跑夹具，执行 `pwsh -NoProfile -File tools/test-install-bridge.ps1`。
2. 在干净的集成提交上运行 `pwsh -NoProfile -File tools/release-manifest.ps1`。依赖缓存齐备时可追加 `-Offline`。构建和测试完成后生成 `build/release/1.0.0/manifest.json`，再用 `-Check` 重算校验。冻结时保留这一批 DLL、Lua、MCP `dist`、构建契约和固定的 UE4SS 归档。清单记录生成它的 Git 提交，并包含默认只读与 `-AllowWrite` 两种模式的安装文件哈希。
3. WP4 后实机安装时，先在游戏关闭状态下记录 EXE SHA-256 并运行 `tools/verify-install.ps1 -Root $game -Manifest $baseline -State Clean`。调用 `tools/install-bridge.ps1 -Root $game -UE4SS ./build/downloads/ue4ss -NativeDll ./build/bridge/alignment_native.dll -ReleaseManifest $release`，需要写入才加 `-AllowWrite`。紧接着执行 `tools/verify-install.ps1 -Root $game -Manifest $baseline -State Installed -ReleaseManifest $release` 核对逐文件哈希。开发探针用独立的 `-Phase3Probe` 安装，不传 `-ReleaseManifest`。
4. 用 `dev-env.ps1 -StartGame` 建隔离档，完成 MCP 握手、地图及能力确认和一次游戏原生审查。关闭游戏后执行 `tools/uninstall-bridge.ps1 -Root $game`，再做 Clean 核验并记录 `0/0/0`。卸载输出的 `RETAINED` 路径需要逐项确认。第三方文件测试应记录预置文件的哈希，与原始游戏基线的 `0/0/0` 核验分别留证。
5. 对旧标记，在游戏关闭后将 Win64 下的 `ue4ss` 目录和 `dwmapi.dll` 原样移动到游戏目录外的独立备份。先运行 Clean 核验，再安装 1.0.0。只把独立确认归属的第三方文件恢复到空闲路径。回退时先卸载 1.0.0，确认两个目标均空闲后再还原原备份。对同版残缺安装，先卸载清单中哈希仍匹配的文件，核对 `RETAINED`，将阻塞重装的自有文件另行备份后再装。
6. 遇到未知 EXE，记录新构建身份和 SHA-256，重采干净资产基线，复核原生入口与读回，在隔离档做回归，新增发布契约，再重建和冻结制品。单独重采基线不会开放写入。

## 冻结制品实机核验

RC3 的源码提交为 `2b28b159ccbbdb1903035a40800ea180ef63dbc3`。Steam 本体的安装文件逐项匹配发布清单。命名管道握手、MCP 服务以及 `game_status` 均报告 `1.0.0`，桥接协议号为 1。关闭隔离会话、归档生成文件和卸载后，基线为 0 变更、0 缺失、0 新增，EXE 哈希与安装前相同。第三方保留使用受控离线目录的独立夹具验证。[制品清单](rc3/manifest.json) · [安装核验](rc3/installed.txt) · [桥接握手](rc3/bridge-hello.json) · [MCP 回执](rc3/receipts.jsonl) · [干净基线](rc3/clean-after.txt)

RC4 在源码 `18245945cdfcb92e2a47f711c4cee89d20a0882d` 重跑安装、握手与卸载。安装文件再度逐项匹配清单，版本仍为 `1.0.0`、协议 1，EXE 哈希一致，关闭会话后无游戏进程和管道，干净基线为 0/0/0。[制品复核](rc4/source-check.txt) · [安装核验](rc4/installed.txt) · [握手](rc4/bridge-hello.json) · [MCP 回执](rc4/receipts.jsonl) · [干净基线](rc4/clean-after.txt)
