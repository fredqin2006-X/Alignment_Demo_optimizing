# WP0 构建与离线验收 · 2026-11-28

交付给游戏实测的文件为仓库根目录下的 `build/bridge/alignment_native.dll` 和 `build/downloads/ue4ss/`。UE4SS 使用 v4.0.0 官方正式二进制包。bridge 是从基线提交 `714f966` 的源码编译的 Win64 Release DLL，已核对 9 个 Lua 加载入口。[构建输出](bridge-build.txt) · [PE 导出表](bridge-exports.txt) · [交付文件 SHA-256](runtime-sha256.txt)

开工时读取的游戏 EXE SHA-256 为 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`，与计划 §2.1 一致。本次只负责下载、构建和离线验收，新建存档数为零。游戏启动方式及安装验收由实测方记录。[构建机与 EXE 记录](build-host.txt)

## 依赖校验

| 输入 | 校验依据 |
| --- | --- |
| CMake 3.31.12、WinLibs GCC 16.2.0（MinGW-w64 14.0.0 UCRT r3）、UE4SS v4.0.0 | 下载文件的 SHA-256 逐项匹配各上游 GitHub 正式发布资产的摘要。[下载地址、大小和摘要](build-inputs.json) |
| LuaRaw 5.4.7 | UE4SS 官方 v4.0.0 标签指向 `30afe5fff94a94c2313e220b2002059a080da9a0`。从该提交的源码归档提取 `deps/first/LuaRaw`，67 个文件逐一匹配上游 Git blob ID，另记录每个文件的 SHA-256。[提交与目录树](build-inputs.json) · [逐文件校验值](luaraw-sha256.txt) |

## 复现

在 Windows 克隆根目录运行 `pwsh -NoProfile -File tools/dev-env.ps1`。首次运行从上游下载并校验四份归档，后续运行复核缓存。脚本优先构建 bridge，再构建 roadkit、运行 CTest，并在 MCP 服务目录执行 npm ci、build 和 test。npm 使用官方 registry 及仓库锁文件中的完整性校验值。[构建脚本](../../../tools/dev-env.ps1)

| 验收项 | 结果 |
| --- | --- |
| 工作区 roadkit 与 bridge Release 构建 | 均成功。[roadkit](roadkit-build.txt) · [bridge](bridge-build.txt) |
| 工作区 CTest | 2/2 通过，含 Python 解析 OpenDRIVE XML 的测试。[CTest 输出](ctest-baseline.txt) |
| 工作区 MCP | npm ci 和 TypeScript 构建成功，Vitest 4/4 通过。[npm 输出](mcp-baseline.txt) |
| 干净克隆 | 在含空格的路径克隆相同基线，仅复制待提交脚本，从空 build 目录和新 npm 缓存运行全套流程。[独立运行记录](clean-clone-build.txt) |
