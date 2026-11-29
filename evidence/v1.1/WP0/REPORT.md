# v1.1 WP0 发布契约与离线验证

WP0 第 2–5 步及执行方离线验证已完成。Steam build 26976905 / `MapLevel05` 的两个接口已列入 v1.1 发布契约，发布声明以 WP7 冻结制品实机验收为准。工作树为 `v1.1/wp0`，基线 `01658e2`，包含主持方完成的合并 `49d7a58`。

## 发布契约

| 接口 | v1.0.0 发布 | 49d7a58 合并后的 WP0 起点 | WP0 按 U14 确认的发布契约 |
|---|---|---|---|
| `road_connect` | 未开放。原生连接为涡轮试验候选 | 已出现在构建登记的 `features` 及导出的 schema | Steam build 26976905 / `MapLevel05` 的发布写入工具 |
| `road_diverge.destination` | `road_diverge` 已开放。目的端参数在涡轮试验候选中加入 | 已进入现有 `road_diverge` 的可选参数 schema，使用同一构建能力门禁 | 随 `road_diverge` 发布。回执用 `requested_destination_road_id` 和读到时的 `native_destination_station_m` 核对结果 |

`src/bridge/build-contracts.json` 已在合并中把 `road_connect` 登记到目标 EXE 哈希和 `MapLevel05`。保留这条登记。目的端是 `road_diverge` 参数，沿用现有方法声明。协议和用户手册补齐 29 项矩阵与回执语义。生成的 schema 补充中文参数说明。模拟桥接沿用真实构建登记，并可提交连接段、按端点读回。现有一致性测试逐项比较 schema、构建特性、`tools/list` 和 `game_status.capabilities`，并经模拟管道从写前保存走到连接段读回。[构建契约](../../../src/bridge/build-contracts.json) · [协议](../../../docs/PROTOCOL.md) · [使用手册](../../../docs/USER-GUIDE.md) · [涡轮实机试验](../../v1.0/Turbine/REPORT.md)

### 公开工具清单

清单对应构建和关卡命中、写入开启、交通读取可用。正式版 v1.0.0 有 28 项。合入试验后已有 29 项，WP0 确认公开范围并同步其他声明。

- v1.0.0（28 项）  
  `camera_focus`、`camera_get`、`camera_move`、`camera_orbit`、`camera_set`、`camera_zoom`、`cross_section_apply`、`cross_section_get`、`cross_section_select`、`cross_section_templates`、`design_review`、`edit_undo`、`feedback_ack`、`game_reload_checkpoint`、`game_save`、`game_status`、`operation_get`、`road_create`、`road_delete`、`road_diverge`、`road_evaluate`、`road_get`、`road_list`、`road_merge`、`terrain_sample`、`traffic_verify`、`vehicle_trial_get`、`view_screenshot`
- WP0 按 U14 确认（29 项）  
  `camera_focus`、`camera_get`、`camera_move`、`camera_orbit`、`camera_set`、`camera_zoom`、`cross_section_apply`、`cross_section_get`、`cross_section_select`、`cross_section_templates`、`design_review`、`edit_undo`、`feedback_ack`、`game_reload_checkpoint`、`game_save`、`game_status`、`operation_get`、`road_connect`、`road_create`、`road_delete`、`road_diverge`、`road_evaluate`、`road_get`、`road_list`、`road_merge`、`terrain_sample`、`traffic_verify`、`vehicle_trial_get`、`view_screenshot`

## 版本号

`VERSION` 为 `1.1.0-dev`。合法格式为 `X.Y.Z` 或 `X.Y.Z-dev`，三个数字段沿用原有前导零规则。MCP 版本注入、桥接 CMake、安装及生成清单共用的 `Get-ProductVersion`、`Read-Ownership`、`Read-ReleaseManifest` 均接受这两种格式，拒绝 `-rc1`、`-alpha`、`+build` 和大写 `-DEV`。冻结发布候选和打标签使用无后缀版本，由 G2 主持方执行。

| 对外位置 | 读取与注入 | 本次结果 |
|---|---|---|
| MCP `serverInfo.version` | 根 `VERSION` → `scripts/product-version.mjs` → `dist/product-version.json` → `src/product-version.ts` → `src/index.ts` | 完整构建后 MCP 客户端读回 `1.1.0-dev` |
| `bridge.hello.product_version` 和 `bridge_version` | 根 `VERSION` → 桥接 `CMakeLists.txt` → `ALIGNMENT_PRODUCT_VERSION` → `native.cpp` | 编译定义和新 DLL 均核对到 `1.1.0-dev`。模拟握手读回 `1.1.0-dev` 和 `protocol_version: 1` |
| `game_status.product_version` | 原生 `native.cpp` 用同一编译定义填充，MCP 转发。模拟桥接读同一份 `dist/product-version.json` | MCP 客户端通过模拟管道读回 `1.1.0-dev` |
| 安装清单的 `version` | `install-bridge.ps1` 通过 `Get-ProductVersion` 读取根 `VERSION`，写入 `.alignment-bridge-install.json`。`release-manifest.ps1` 使用同一读取函数生成 `manifest.json` | 安装夹具和制品生成夹具原样写入 `1.1.0-dev`。制品清单仍使用 `version` 字段 |

开发版与数字版沿用同一安装流程。同版、同配置且哈希匹配时重复安装无改动。升级 `1.0.0` → `1.1.0-dev` 和回退均要求先卸载当前版本，再安装目标制品。安装夹具核验异版覆盖被拒时文件未变，并核验卸载后回到干净基线。

## verification

| 命令或定向检查 | 结果 |
|---|---|
| `pwsh -NoProfile -File tools/dev-env.ps1 -Offline` | `1.1.0-dev` 完整离线构建成功，桥接 **17/17**、RoadKit **1/1**、MCP **68/68**。本次构建和测试来自同一工作树和版本源。MCP 注入与 CMake 测试覆盖数字版、开发版及其他后缀拒绝 |
| `pwsh -NoProfile -File tools/test-install-bridge.ps1` | 通过。覆盖根版本读取、所有权清单和制品清单的两种合法格式及其他后缀拒绝，并核验开发版安装、同版重装、异版拒绝、卸载与回退 |
| 在临时夹具运行 `release-manifest.ps1 -Offline` 和 `-Check` | 生成和校验均通过，`build/release/1.1.0-dev/manifest.json` 原样记录开发版本。本次额外检查使用完整离线构建产出的 DLL、MCP 和缓存 UE4SS 文件，核对记录的 DLL 及 MCP 版本产物哈希与本地文件一致。仅在夹具中代入 Git 源提交和已完成的构建，原脚本的干净检出要求保留 |
| PATH 移除 `pwsh` 后运行 `npm.cmd test -- tests/wp7-relay.test.ts` | 1/1 通过，relay 通过 WindowsApps 下的 PowerShell 7 启动。再隐藏常见安装位置时，Vitest 跳过 1 项，并打印「找不到可运行的 PowerShell 7，Windows PowerShell 5.1 无法编译 Wp7Relay.cs」。原回归断言保留 |
| 定向比较 `build_contract_test.exe` 输出、发布 schema、两份 Markdown 能力矩阵和构建产物版本 | 验证契约、原生离线能力与 MCP 模拟管道声明的 29 项工具一致，`destination` 随分流开放，协议号为 1。另确认本次 DLL 和 MCP 构建产物均含 `1.1.0-dev` |
| `powershell -NoProfile -ExecutionPolicy Bypass -File tools/check-links.ps1` 和 `git diff --check` | 检查 1,340 个本地链接，0 个失效，差异无空白错误 |

## 工作树盘点

共 31 个工作树和 37 个本地分支。删除候选为 5 个工作树和 1 个本地分支。以下 24 个工作树的目录在文档或证据中有引用，含旧盘点的文字引用，均保留。[逐项盘点](inventory.md)

- 根工作树
- `build/phase3-checkpoints`、`build/phase3-integration`、`build/phase3-wp2`、`build/phase3-wp3`、`build/phase3-wp4`、`build/phase3-wp5`、`build/phase3-wp6`、`build/phase3-wp8`
- `build/v1.0-rc3`、`build/v1.0-rc4`、`build/v1.0-wp2`、`build/v1.0-wp3`、`build/v1.0-wp4`、`build/v1.0-wp5`
- `build/wp1`、`build/wp2`、`build/wp3`、`build/wp4`、`build/wp5`、`build/wp6`、`build/wp7`、`build/wp7-apply`、`build/wp8`

RC4 的发布报告明确引用 `build/v1.0-rc4/build/release/1.0.0/manifest.json`。[RC4 发布记录](../../../docs/v1.0/RELEASE-REPORT.md)

## 待后续验收

- WP7 冻结制品实机验收仍待执行。本次验证使用离线构建、模拟管道和安装夹具。`partial`、`not_evaluated`、`issues: []` 和原生可达均不足以确认交付审查通过。
- 工作树保留未提交改动。制品清单生成与校验已在临时夹具验证，绑定真实提交的清单须从干净检出生成。

## decision_requests

无。
