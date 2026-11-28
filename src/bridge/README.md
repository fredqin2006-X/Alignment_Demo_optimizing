# AlignmentBridge 开发与复测

`src/mcp-server` 的 Node 进程通过 stdio 服务 MCP 客户端，并用协议 v1 连接 Win64 DLL 的本地命名管道。DLL 识别 EXE 哈希、分发请求并实施功能门禁。Lua 在游戏线程上访问反射对象、调用原生操作、捕获提示并读回结果。[接口协议](../../docs/PROTOCOL.md) · [安装、启动和客户端配置](../../docs/USER-GUIDE.md)

## 从干净检出构建

在 Windows x64 的 PowerShell 7 中，从当前检出的仓库根目录执行。需要 Node.js 20.19+、npm、Python 3、`curl.exe` 和 `tar.exe`。首次运行需要网络。脚本在 `build/toolchain/` 安装便携 CMake 和 MinGW，并在 `build/ue4ss-source/LuaRaw/` 准备与 UE4SS v4.0.0 匹配的 Lua 源码。

```powershell
./tools/dev-env.ps1
./tools/check-links.ps1
```

`dev-env.ps1` 无参数时依次构建桥接、roadkit 和 TypeScript 服务，运行两组 CTest 与 MCP 的离线测试。需要限制编译并行度时可传 `-Jobs 4`。安装输入为 `build/bridge/alignment_native.dll` 和 `build/downloads/ue4ss/`，客户端入口为 `src/mcp-server/dist/index.js`。[构建脚本](../../tools/dev-env.ps1)

只改 TypeScript 时，已有依赖的检出可单独运行以下命令。若修改了工具定义，运行导出命令并核对 `docs/protocol-schemas.json` 的差异。

```powershell
Push-Location src/mcp-server
try {
    npm.cmd run build
    if ($LASTEXITCODE) { throw 'TypeScript 构建失败' }
    node dist/protocol-schema.js
    if ($LASTEXITCODE) { throw '协议导出失败' }
    npm.cmd test
    if ($LASTEXITCODE) { throw 'MCP 测试失败' }
} finally {
    Pop-Location
}
```

## 调试单次模拟调用

从仓库根目录开启模拟桥接。下面的管道名与真实游戏管道分开，截图写入仓库的开发目录。

```powershell
$env:ALIGNMENT_PIPE = '\\.\pipe\alignment-dev-mock'
$env:ALIGNMENT_SCREENSHOT_ROOT = (New-Item -ItemType Directory -Force ./build/mock-shots).FullName
$env:ALIGNMENT_MOCK_EXE_SHA256 = '7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d'
node ./src/mcp-server/dist/mock/index.js --allow-write
```

客户端仍以 `node` 启动 `src/mcp-server/dist/index.js`，在其环境中填写与上方相同的 `ALIGNMENT_PIPE` 和截图绝对路径。用 `game_status {}` 验证 `mode` 为 `mock`。模拟实例可用 `--unverified-build` 测试表外哈希，或用 `--outside-level` 测试关卡门禁。结束调试时关闭该模拟进程，真实客户端使用手册中的配置。[模拟入口](../mcp-server/src/mock/index.ts)

## 修改契约与实机复测

`build-contracts.json` 的键是小写 EXE SHA-256，每项分别列出 `features` 和 `levels`。CMake 将该文件嵌入 DLL，改表后重新构建并安装同一检出的 DLL 和 Lua。检查运行时 `game_status.contract_features` 与 `capabilities`。后者还考虑当前关卡、写入开关，以及原生交通读取的 ABI 自检。[构建契约](build-contracts.json) · [契约离线测试](tests/build_contract_test.cpp)

交互式检查用 `./tools/dev-env.ps1 -StartGame` 创建全新测试用户。需要自动验收时，先关闭交互式会话，由 WP7 场景启动并独占自己的游戏实例、管道和用户目录。按需选择只读采集或写入、保存、重载场景。[开发者实机场景与退出码](../../tests/scenarios/WP7/run.md)
