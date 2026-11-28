> 历史版本：第二阶段计划 v1.2，取自提交 b305e65。链接已按当前目录更新，指向已删除文件的改为纯文本。

# ALIGNMENT Demo：游戏 MCP 接入开发计划

> 版本 v1.2 · 2026-11-28 · 作者 Claude（claude-opus-5-5）· 基线提交 `main` 7b9b7e3 · v1.2 按用户决定改为直接在游戏本体上用新建存档测试，不再使用游戏副本（§6）
> **本文是项目唯一的开发计划。** `docs/` 下其余文件是参考资料（协议、使用手册）或历史记录（第一阶段报告、审查），不构成任务。
> 每个工作包（WP）按任务说明的格式写，可以直接交给执行方。派出时附上 §5「执行方通用约束」。

## 0. 摘要

- **目标**：让 AI 经 MCP 读取并驱动 ALIGNMENT Demo 的原生道路编辑，重点是游戏 2026-11-28 更新的原生横断面系统。
- **核心原则**：MCP 只做游戏操作的接入，不做任何合规判定。是否合规由游戏自己的判定逻辑决定；游戏拒绝时，把游戏的提示原文返回给调用方（§1）。
- **现状**：第一阶段的桥接和 MCP 服务仍可编译、离线测试通过，但桥接钉在旧版 EXE 上，新版游戏只开放只读；桥接内还留有一套项目自己的国标校验，要拆掉；`build/` 已清空，工具链须重建（§2）。
- **顺序**：WP0 环境重建 → WP1 新版侦察（需要游戏）与 WP2 拆除合规判定（不需要游戏）并行 → 门禁 G1 → WP3 版本适配 → WP4 游戏提示透传 → WP5 原生横断面工具、WP6 既有写入工具原生化 → WP7 测试 → WP8 文档与安装（§4）。
- **用户决定**（§6）：桥接只是外加的 mod，不改游戏文件，所以直接装进游戏本体测试，不用游戏副本；测试一律用新建存档，不动已有存档。执行方可以自行启动游戏并用脚本操作。

## 1. 原则（所有工作包必须遵守）

1. **只接入游戏操作。** MCP 工具做三件事：读取游戏状态、调用游戏原生操作、读回操作结果。不自建规划器，不替游戏计算道路几何或车道布置。
2. **不做合规判定。** 桥接和 MCP 服务不按国标、项目规则或游戏数据表检查、拒绝、警告或改写请求。不再有 `violations`、`warnings`、`standard_reference` 这类规范字段，不再有 `E_STANDARD_VIOLATION`。
3. **游戏拒绝时原样返回。** 统一用错误码 `E_GAME_REJECTED`：
   - `message`：游戏提示的原文，不翻译、不改写、不拼接说明。
   - `data.source`：提示来源，取值以 WP1/WP4 实测为准，预期有 `message_box`（`DSMessageWidget::ShowMessageBox`）、`tips_warning`（`DSTipsWidget::Warning`）、`native_return`（原生函数返回的失败值或文本）。
   - `data` 里保留来源的原始字段（如 `title`、`type`、`ok_cancel`），以及同一请求期间捕获到的全部提示，按时间排序。
   - 游戏既没有提示、操作也没有生效时，返回 `E_NOT_APPLIED`，`message` 固定为“游戏未执行该操作，也没有给出提示”，`data` 附操作前后的读回差异。
4. **允许的桥接自检只有“接入正确性”一类**，不能借这些检查按规则拒绝游戏本来会接受的请求：
   - 参数类型、必填项和数值有限性（由 schema 完成）。
   - 目标存在、当前处于建造关卡、原生编辑器空闲、窗口状态满足所用输入方式。
   - 版本契约：未适配的游戏构建只开放只读能力（`E_VERSION_MISMATCH`）。
   - 单写者、超时、写前存档、操作只影响请求范围内的道路。
   - 桥接尚未适配的原生能力返回 `E_GAME_STATE`，`message` 写明“桥接未适配”，不得写成规范理由。
5. **不改动游戏资产文件**（exe、pak/ucas/utoc、美术资源、数据表等游戏自带文件）。接入只通过独立加载、可完整卸载的 UE4SS mod 和 bridge 完成。
6. **写入优先调用原生函数**（UFunction 或已定位的原生入口）。模拟鼠标和键盘只在找不到原生入口时使用，必须在 WP 报告里写明原因。

## 2. 现状（2026-11-28）

### 2.1 游戏

| 项 | 值 |
|---|---|
| 安装目录 | `F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo`（游戏自带文件不改动，桥接只添加可卸载的文件） |
| Steam appid / buildid | 4782680 / 26976905（`LastUpdated` 2026-11-28 11:51 北京时间） |
| EXE | `DSGame\Binaries\Win64\DSGame-Win64-Shipping.exe`，194,619,904 字节，修改时间 2026-11-28 11:49 |
| EXE SHA-256 | `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D` |
| 版本字符串 | `++UE5+Release-5.8-CL-58902052`（与旧版相同，不能用来区分构建） |
| 桥接已验证的旧版 EXE | SHA-256 `88f4b977…3b797402`（`src/bridge/native.cpp`），新版因此只读 |

旧版的 UE4SS 头文件转储仍在本机 `probe/dumps/`（被 git 忽略），可作为对照。其中与本计划相关的接口：

- 道路对象：`DualRoadGeom.m_CrossSectionKey`、`m_CrossSectionLaneParam`（`FRoadSectionLaneParam`）。
- 编辑器：`RoadBuildingActor:OnCrossSectionKeyChanged`、`OnCrossSectionTypeChanged`、`GetCrossSectionKey(RoadId)`、`m_DirectConnectTips`、`m_SeparateConnectTips`。
- 模板与数据表：`ResourceManage:GetCrossSections`、`GetCrossSection(SectionKey)`、`GetRoadDesignStandard`、`GetRoadDesignStandardByTemplate`。
- 游戏提示：`DSMessageWidget:ShowMessageBox(Title, Message, OKCancel)`、`DSTipsWidget:Warning(Message, Type)`。

这些都是旧版的名字，新版是否保留、新增了哪些横断面接口，由 WP1 实测确定。

### 2.2 仓库

| 组件 | 路径 | 现状 |
|---|---|---|
| MCP 服务 | `src/mcp-server` | TypeScript，20 个工具，对模拟桥接的测试 4/4 通过 |
| 原生桥接 | `src/bridge` | `alignment_native.dll`（命名管道、版本检查、分发）+ Lua（游戏线程操作），可编译 |
| roadkit | `src/roadkit` | 坐标换算、OpenDRIVE 读取、规划与国标校验，ctest 2/2 通过 |
| 规范数据 | `standards/` | 国标条文表和 schema，由 roadkit 和模拟桥接读取 |
| 安装脚本 | `tools/` | 安装、卸载、校验安装、生成清单；基线清单 `tools/baseline/game-manifest.txt` 对应旧版 |
| 参考文档 | `docs/PROTOCOL.md`、`docs/USER-GUIDE.md`、`docs/protocol-schemas.json` | 对应当前代码 |
| 历史记录 | `docs/DEVELOPMENT-REPORT-phase1.md`、`docs/reviews/`、`evidence/phase1/` | 只读参考 |

### 2.3 现有 MCP 工具的处置

| 工具 | 处置 | 工作包 |
|---|---|---|
| `game_status` | 保留，能力列表改由版本契约决定 | WP3 |
| `camera_get` `camera_set` `camera_move` `camera_orbit` `camera_zoom` `camera_focus` | 保留，复验新版 | WP3 |
| `view_screenshot` | 保留，复验新版 | WP3 |
| `road_list` `road_get` | 保留；去掉 `game_limits`；按新版补充横断面读回 | WP2、WP5 |
| `terrain_sample` | 保留，复验新版 | WP3 |
| `traffic_verify` | 保留，重新定位原生地址 | WP3 |
| `cross_section_templates` | 改为读取新版原生模板 | WP5 |
| `standards_get` | **删除**（合规判定） | WP2 |
| `road_validate` | **删除**（项目自己的规划和校验） | WP2 |
| `road_create` | 保留；删除提交前的纵坡和规范拒绝 | WP2、WP6 |
| `road_diverge` | 保留；删除 roadkit 规划、车道平衡检查和预览 | WP2、WP6 |
| `road_delete` `edit_undo` `game_save` | 保留，改走原生能力 | WP6 |

### 2.4 已知问题

1. **版本钉死**：`native.cpp` 只认旧版 EXE 哈希，`tools/install-bridge.ps1` 和基线清单也对应旧版。
2. **交通读取地址失效**：今天上午对 Steam 更新版的离线分析（记录已随旧计划删除）发现，`traffic_read.cpp` 的 9 个硬编码 RVA 全部失效；新版用 `mov rdi,[rax+0xf8]` 读取图指针，不再是 `lea` 取内嵌对象地址；`graph_contains` 用到的六个哈希表字段后移了 `0x50`。只替换 RVA 会读错内存。该分析针对的构建是否就是 11:49 的这一版，须在 WP3 复核。
3. **Lua 反射字段未复验**：`road_edit.lua` 和 `main.lua` 使用的字段与函数名（如 `m_CrossSectionKey`、`m_RoadConnectionInfo`、`SubmitDualRoads`、`GetRoadsNeedSync`）在新版可能改名或改语义。
4. **桥接里的合规判定**（WP2 拆除）：
   - `native.cpp`：`road.create` 提交前调用 roadkit 预览，按已核实违规返回 `E_STANDARD_VIOLATION`；向 Lua 传 `max_grade_pct`；`road.diverge` 和 `road.validate` 走 `plan_diverge`；`standards.get`。
   - `road_edit.lua`：`grade_limit`、`apply_linear_profile` 和 `verify_extension_grade` 里的纵坡上限检查。
   - `main.lua`：`game_limits` 读取 `DT_RoadDesignStandard` 供校验使用。
   - roadkit：`standards.cpp`、`plan.cpp`（`validate`、`plan_diverge`、`width_transition`）。
   - 模拟桥接 `mock/state.ts` 读取 `standards/cn-road-standards.json`；`mcp.test.ts` 有规范 schema 测试。
5. **环境缺失**：`build/` 已清空。便携 CMake 3.31.12 与 MinGW-w64/GCC 16.2.0、UE4SS v4.0.0 发布包和源码（`LuaRaw`）和全部验收存档都要重建。游戏不再复制，测试直接在游戏本体上进行（§6）。
6. **游戏内复跑脚本失效**：`src/mcp-server/src/write-scenario.ts` 依赖已删除的验收存档，场景内容也对应旧能力。WP7 重写。
7. **输入方式**：现有写入靠移动鼠标和广播点击驱动原生编辑器，要求游戏窗口在前台。

## 3. 目标架构

```
AI 客户端 ──MCP stdio──> alignment-mcp (TS)
                          │  只做 schema 校验和转发；错误原样转交
                          └──命名管道 v1──> alignment_native.dll
                                              │  版本契约、单写者、超时、管道安全
                                              └──游戏线程──> Lua：调用原生函数、捕获游戏提示、读回结果
```

- **MCP 服务**：工具输入输出用 zod schema 定义，`docs/protocol-schemas.json` 由同一定义导出。服务不判断请求是否合理，只拦截格式错误。
- **原生桥接**：保留管道、DACL、帧长限制、握手、版本契约和单写者。去掉 roadkit 的规划和校验依赖，roadkit 只保留坐标换算、数据模型和 OpenDRIVE 读取（供 `road_get`、`traffic_verify` 使用）。
- **Lua**：每个写请求开一个“提示捕获窗口”，用 UE4SS `RegisterHook` 挂在游戏的提示函数上（WP4），请求结束时把捕获到的提示随结果或错误返回。写入后用读回确认结果，不再用项目规则复核。
- **版本契约**：用一张表（EXE SHA-256 → 已适配能力）代替单一哈希。表外的构建只读。

### 3.1 错误码

| 错误码 | 含义 | 由谁产生 |
|---|---|---|
| `E_GAME_REJECTED` | 游戏拒绝了操作，`message` 是游戏原文 | 游戏 |
| `E_NOT_APPLIED` | 游戏没有执行，也没有提示 | 读回 |
| `E_NOT_CONNECTED` | 管道连接或握手失败 | MCP 服务 |
| `E_VERSION_MISMATCH` | 当前构建不在版本契约内，写入被关闭 | 桥接 |
| `E_WRITE_DISABLED` | `allow_write` 关闭 | 桥接 |
| `E_BAD_PARAMS` | 参数或请求帧格式无效 | MCP 服务或桥接 |
| `E_NOT_FOUND` | 目标不存在 | 桥接 |
| `E_GAME_STATE` | 不在建造关卡、编辑器忙、窗口状态不满足，或桥接未适配该能力 | 桥接 |
| `E_TIMEOUT` | 游戏线程或请求超时 | 桥接或 MCP 服务 |
| `E_INTERNAL` | 桥接内部错误或返回格式不符 | 桥接或 MCP 服务 |

删除 `E_STANDARD_VIOLATION` 和 `E_NATIVE_REJECTED`。原先归入 `E_NATIVE_REJECTED` 的情形，按实际原因改为 `E_GAME_REJECTED`、`E_NOT_APPLIED` 或 `E_GAME_STATE`。

## 4. 工作包

总览：

| WP | 名称 | 需要游戏 | 依赖 | 交付位置 |
|---|---|---|---|---|
| WP0 | 环境重建 | 是（只启动一次确认环境） | 无 | `evidence/mcp/WP0/` |
| WP1 | 新版原生接口侦察 | 是 | WP0 | `probe/NATIVE-API.md`、`evidence/mcp/WP1/` |
| WP2 | 拆除桥接侧合规判定 | 否 | 无 | 代码、`evidence/mcp/WP2/` |
| G1 | 门禁：确定工具清单 | — | WP1 | 本文 §4.WP5 更新 |
| WP3 | 新版适配与版本契约 | 是 | WP0、WP1、WP2 | 代码、`evidence/mcp/WP3/` |
| WP4 | 游戏提示捕获与错误透传 | 是 | WP3 | 代码、`evidence/mcp/WP4/` |
| WP5 | 原生横断面 MCP 工具 | 是 | G1、WP4 | 代码、`evidence/mcp/WP5/` |
| WP6 | 既有写入工具原生化 | 是 | WP4 | 代码、`evidence/mcp/WP6/` |
| WP7 | 测试与游戏内验收 | 是 | WP5、WP6 | 测试、`evidence/mcp/WP7/` |
| WP8 | 文档、安装与收尾 | 部分 | WP7 | 文档、`evidence/mcp/WP8/` |

WP1 与 WP2 可以并行。WP5 与 WP6 可以并行，但同一时间只能有一个执行方连接游戏管道（v1 只服务一个客户端）。

---

### WP0 环境重建

**目标**：恢复能编译、能测试、能在游戏本体上安装桥接并运行的环境。

**步骤**：
1. 在 `build/toolchain/` 放置便携 CMake 3.31.12 和 MinGW-w64/GCC 16.2.0（或更新的同系列版本，报告中写明版本与下载地址）。不修改系统 PATH，只在脚本内临时设置。
2. 下载 UE4SS v4.0.0 正式发布包到 `build/downloads/ue4ss/`，源码（发布提交 `30afe5fff94a94c2313e220b2002059a080da9a0`）的 `deps/first/LuaRaw` 放到 `build/ue4ss-source/LuaRaw/`。记录文件哈希。
3. 游戏关闭时，用 `tools/make-manifest.ps1` 为游戏安装目录生成新版基线清单，写入 `tools/baseline/game-manifest.txt`（旧版清单的哈希记在报告里备查）。之后每次安装、卸载桥接都用这份清单核对：安装后只多出本项目的文件，卸载后与清单完全一致。
4. 首次安装桥接前，把整个存档目录 `%LOCALAPPDATA%\DSGame\Saved` 备份到 `build/saves-backup-<日期>/`，记录文件清单和哈希。这只是保险，测试本身不使用已有存档。
5. `src/mcp-server` 执行 `npm ci`、`npm run build`、`npm test`；roadkit 和 bridge 按 `docs/USER-GUIDE.md` 的命令构建，roadkit 跑 ctest。
6. 写一个可重复使用的脚本 `tools/dev-env.ps1`：设置工具链 PATH、构建全部组件、运行全部离线测试，供后续 WP 使用。

**完成标准**：
- 三个组件在干净克隆上构建成功，离线测试全部通过，输出存入 `evidence/mcp/WP0/`。
- 基线清单生成，存档备份完成，清单和哈希存入报告。
- 用安装脚本把桥接装进游戏本体，游戏能启动到主菜单，`game_status` 能返回结果（截图和回执存证），随后卸载并与基线清单比对一致。确认启动方式（经 Steam 或直接运行 EXE）并写进 `tools/dev-env.ps1`。

---

### WP1 新版原生接口侦察（需要游戏）

**目标**：弄清新版原生横断面系统和游戏提示机制，为 G1 定工具清单。只读，不写任何道路。

**步骤**：
1. 用安装脚本在游戏本体装 UE4SS（只开 C++/Lua 转储所需功能），生成新版 CXX 头文件转储和对象转储，放到 `probe/dumps/7ead11e2/`（被 git 忽略）。与旧版 `probe/dumps/DSGame.hpp` 做差异，列出新增、改名、删除的类、结构、属性和 UFunction，重点是 `CrossSection`、`Lane`、`Section`、`RoadBuilding`、`ResourceManage`、`DualRoadGeom`、`Message`、`Tips` 相关项。
2. 新建一个测试存档，在其中用脚本（§6 已批准）走一遍原生横断面编辑：打开、选择、修改、确认、撤销、保存和读档。用只读 Lua 探针记录每一步触发的 UFunction（`RegisterHook` 计数和参数）以及道路对象的属性变化。
3. 对每个横断面操作记录：入口函数与参数、是否能脱离鼠标直接调用、作用范围（整条路或里程区间）、提交方式、对 OpenDRIVE 缓存和存档的影响、游戏原生撤销能否覆盖。
4. 找出游戏判定不合规时的反馈途径：至少触发三种不同的拒绝，记录提示走的是哪个函数、原文、标题或类型字段、弹窗是否需要确认。确认 `DSMessageWidget:ShowMessageBox`、`DSTipsWidget:Warning` 在新版是否存在，有没有别的提示途径（如 UMG 直接绑定文本、`m_DirectConnectTips`）。
5. 复核 §2.4 第 3 条：现有 Lua 使用的反射字段和函数在新版是否存在、语义是否一致，逐项列表。
6. 复核 §2.4 第 2 条：确认上午的交通地址分析对应的 EXE 哈希，不一致则对 11:49 版重新做静态定位。

**交付**：`probe/NATIVE-API.md`（入库），包括上述各项的结论；每条结论链接到 `evidence/mcp/WP1/` 下的转储片段、探针日志或截图。

**完成标准**：
- 横断面相关的每个原生操作都有入口、参数和实测效果，或明确写“未找到入口，只能经界面”。
- 至少三种游戏拒绝的提示原文和来源函数有日志证据。
- 现有 Lua 依赖字段逐项标明“未变 / 改名为 X / 已删除 / 语义变化”。

---

### WP2 拆除桥接侧合规判定（不需要游戏）

**目标**：落实 §1 第 2 条，代码里不再有项目自己的规范判定。

**步骤**：
1. MCP 服务：删除 `standards_get`、`road_validate`；从结果 schema 删除 `violations`、`warnings`、`standard_reference`、`ramp_sections`、`width_polys`（结果里的规划字段）；`dry_run` 改为“只检查接入前提（目标存在、关卡和编辑器状态、版本契约、写入开关），不提交”，返回 `{ dry_run: true, ready: true }` 或相应错误。
2. 桥接 `native.cpp`：删除 `preview()`、`standards.get`、`road.validate` 分支，删除向 Lua 传 `max_grade_pct`，删除 `E_STANDARD_VIOLATION`；`road.diverge` 只保留把请求换算成原生参数所需的几何计算（如鼻端位置）。
3. Lua：删除 `grade_limit` 以及 `apply_linear_profile`、`verify_extension_grade` 里的纵坡上限判断；删除 `game_limits` 及其调用。线性纵坡和接续的写入本身保留，是否接受交给游戏。
4. roadkit：删除 `standards.cpp/.hpp`、`plan.cpp/.hpp` 和对应测试；保留 `coords`、`model`、`opendrive`，补一个 `coords` 与 OpenDRIVE 读取的最小测试，保证 ctest 仍有效。
5. 删除 `standards/` 下的入库文件（条文表、schema、对照表、出处）；`standards/sources/`（被忽略的规范 PDF）留在磁盘上不动。更新 `README.md` 中指向 `standards/` 的链接。
6. 模拟桥接不再读取规范表；增加一个可配置的“游戏拒绝”模拟（例如特定参数返回 `E_GAME_REJECTED`，`message` 为固定中文原文、`data.source: "message_box"`），供 WP7 测试错误透传。
7. 重新导出 `docs/protocol-schemas.json`，更新 `docs/PROTOCOL.md` 的错误码表和工具说明。

**完成标准**：
- `git grep -n -E "E_STANDARD_VIOLATION|cn-road-standards|Standards|violations|GRADE-MAX|LB-DIV|plan_diverge|standards_get|road_validate" -- src docs/PROTOCOL.md` 无命中。
- 全部离线构建和测试通过，输出存入 `evidence/mcp/WP2/`。
- 文档链接检查 `tools/check-links.ps1` 通过。

---

### G1 门禁：确定横断面工具清单

由主持方（分派任务的一方）根据 WP1 报告，在本文 WP5 里写定工具名、参数和返回字段，再派 WP5。原则：

- 一个原生操作对应一个 MCP 工具，参数名尽量沿用原生参数含义，单位换成米和度。
- 能直接调用原生函数的操作才进 WP5 首批；只能经界面的操作单独列出，向用户报告后再定。
- 如果 WP1 发现原生横断面系统完全不能脱离界面驱动，或游戏拒绝时没有可捕获的提示，停下来报告用户。

---

### WP3 新版适配与版本契约（需要游戏）

**目标**：桥接在新版游戏上运行，读取类工具全部可用。

**步骤**：
1. 版本契约：`native.cpp` 改为契约表（EXE SHA-256 → 已适配能力列表），新版哈希按本 WP 的复验结果登记能力；表外构建只开放读取、镜头、截图；`game_status` 返回契约命中结果。安装脚本同样改用契约表。
2. 按 WP1 的字段对照表修正 Lua 和 `road_read.cpp`。
3. 按 WP1 第 6 步的结论修正 `traffic_read.cpp`：地址、图指针读取方式、哈希表字段偏移，三者都要改；保留启动时的契约自检，自检失败时 `traffic_verify` 返回 `E_GAME_STATE` 而不是读错内存。
4. 在游戏中（新建测试存档）逐个调用读取类工具：`game_status`、6 个镜头工具、`view_screenshot`、`road_list`、`road_get`、`terrain_sample`、`traffic_verify`、`cross_section_templates`（先保持旧语义）。

**完成标准**：
- 上述工具在新版游戏上全部返回符合 schema 的结果，回执和截图存入 `evidence/mcp/WP3/`。
- 修改 EXE 哈希（用一个不在契约表内的哈希做单元测试或模拟）时，写入能力消失、读取保留。
- 安装、卸载后 `tools/verify-install.ps1` 与基线清单一致。

---

### WP4 游戏提示捕获与错误透传（需要游戏）

**目标**：实现 §1 第 3 条。

**步骤**：
1. Lua 侧在模块加载时对 WP1 确认的提示函数注册 `RegisterHook`，把提示写入当前请求的捕获缓冲（没有进行中的请求时丢弃）。记录原文、来源、原始字段和时间。
2. 写请求结束时：
   - 操作成功：结果附 `game_messages`（本次请求期间的全部提示，可能为空）。
   - 操作失败且有提示：返回 `E_GAME_REJECTED`，`message` 取最后一条拒绝类提示的原文，`data.messages` 附全部提示。
   - 操作失败且无提示：返回 `E_NOT_APPLIED`，附读回差异。
3. 弹窗处理：拒绝类弹窗只有确定按钮时，捕获原文后按游戏自己的关闭方式关闭，避免阻塞后续操作；带确认和取消的弹窗，只有在该请求本身就是这项操作时才确认（例如删除），其余一律取消。每次自动处理都记入回执。
4. 文本原样传递：桥接内保持 UTF-8，不做截断以外的任何处理；超过 4 MiB 帧限制时截断并在 `data.truncated` 标明。
5. MCP 服务把 `E_GAME_REJECTED` 的 `message` 原样放进 MCP 错误文本和 `structuredContent`。

**完成标准**：
- 在测试存档中复现 WP1 记录的至少三种拒绝，MCP 返回的 `message` 与游戏画面上的文字逐字一致（附截图和回执）。
- 至少一种“无提示、未生效”的情形返回 `E_NOT_APPLIED`。
- 处理弹窗后，紧接着的下一个写请求能正常执行。

---

### WP5 原生横断面 MCP 工具（需要游戏）

**G1 首批清单（2026-11-28）**

| 工具 | 参数 | 原生操作及返回 |
|---|---|---|
| `cross_section_templates` | `{}` | `ResourceManage:GetCrossSections()`。按原生顺序返回模板、原生字段和表达式。 |
| `cross_section_get` | `road_id` | 从当前世界的道路 Actor 读取模板键、全部车道参数，返回 `road_id`、`template_key`、`lanes`。 |
| `cross_section_select` | `template_key`、可选 `dry_run` | 调用 `RoadBuildingActor:OnCrossSectionKeyChanged` 选择新建道路模板，返回原生键读回、前一键、写前存档和游戏提示。 |
| `cross_section_apply` | `road_id`、`template_key`、可选 `dry_run` | 调用已选道路的原生换模板分支，核对原生确认、目标范围和提交结果，返回 `road`、`cross_section`、前后键、备份和提示。 |

在新版实机上，切换至四车道模板后，已提交的六车道道路在切换前、切换后和重载后的模板键一致。此次操作验证了新建模板选择。整路替换在后续独立实验中验证。按里程区间套用模板和独立的横断面撤销仍待定位。[界面操作与原生事件](../../evidence/mcp/WP1/trace.txt) · [切换后道路](../../evidence/mcp/WP1/road-after-select.jsonl) · [重载后道路](../../evidence/mcp/WP1/road-reload.jsonl)

补充复核发现，选中既有道路后 `OnCrossSectionKeyChanged` 会进入整路换模板分支，包括游戏自己的校验、确认和快照。本轮追加并验证操作 `cross_section_apply(road_id, template_key, dry_run?)`。返回需覆盖已提交的目标道路及车道读回、备份和原生提示。已在本构建的 MapLevel05 登记。独立道路的六车道改四车道和单向匝道的原生拒绝均有[实机验收](DEVELOPMENT-REPORT.md)。里程区间写入仍缺入口。[原生分支复核](../../probe/NATIVE-API.md) · [开发与验收报告](DEVELOPMENT-REPORT.md)

**要求**：
- 写入走原生函数；提交后用 `cross_section_get` 和 `road_get` 读回，结果返回读回数据。
- 游戏拒绝的情形全部由 WP4 机制返回，工具内不加任何规则判断。
- 写前存档沿用现有机制；若游戏原生撤销可靠，优先用原生撤销。
- 更新模拟桥接、MCP 测试、`docs/PROTOCOL.md` 和 schema。

**完成标准**：
- 每个工具在测试存档中至少完成一次成功操作和一次游戏拒绝，存档重载后读回一致。
- 读回、截图、存档名存入 `evidence/mcp/WP5/`。

---

### WP6 既有写入工具原生化（需要游戏）

**目标**：`road_create`、`road_diverge`、`road_delete`、`edit_undo`、`game_save` 只保留接入逻辑。

**步骤**：
1. 去掉第一阶段为“已验证范围”加的能力限制中属于规则判断的部分（例如右侧、单车道、直接式、车道数一致的拒绝），改为把参数交给原生工具，由游戏决定；属于桥接尚未适配的部分，按 §1 第 4 条返回 `E_GAME_STATE` 并写明“桥接未适配”。
2. 能找到原生入口的，替换模拟鼠标；仍需模拟输入的，保留前台检查，在报告中写明原因。
3. `edit_undo` 优先接入游戏原生撤销（编辑器的 `Undo` / `IsCanUndo` 或新版对应接口）；只在原生撤销覆盖不到时保留桥接自己的记录。
4. 关卡限制（目前只支持 `MapLevel05`）改为按 WP1/WP3 的实测放开或保留，并写入版本契约。

**完成标准**：
- 五个工具在测试存档中各完成一次成功操作；`road_create`、`road_diverge` 各演示一次游戏拒绝并原样返回。
- 桥接代码中不存在按规则拒绝的分支（报告中逐个列出删除或改写的检查）。

---

### WP7 测试与游戏内验收（需要游戏）

**步骤**：
1. 离线测试：MCP 工具全量调用、schema 校验、错误透传（模拟拒绝）、写入关闭、断线重连；桥接的契约表和提示缓冲单元测试；roadkit 剩余部分的测试。
2. 重写 `src/mcp-server/src/write-scenario.ts`：在游戏本体上从新建的基线存档开始，依次覆盖读取、横断面工具、既有写入工具、撤销、保存重载、游戏拒绝透传。场景脚本自己创建所需的存档，存档名和哈希记入报告，不入库。
3. `tools/dev-env.ps1` 增加一键跑离线测试的入口。

**完成标准**：
- 离线测试全部通过；游戏内场景一次完整跑通，回执和截图存入 `evidence/mcp/WP7/`。
- 报告列出每个工具的验证状态（通过 / 未达成及原因）。

---

### WP8 文档、安装与收尾

**步骤**：
1. 按最终代码重写 `docs/PROTOCOL.md`、`docs/USER-GUIDE.md`、`README.md`，导出 schema。
2. 在游戏本体上复验安装、卸载脚本：安装后与基线清单的差异只有本项目添加的文件，卸载后完全一致。
3. 交付面向游戏本体的安装说明：安装、卸载、MCP 客户端配置、用新存档测试的步骤。桥接是否在开发结束后保留在游戏里，由用户决定；报告里写明当前是已安装还是已卸载。
4. 在本文 §7 状态表登记全部 WP 的结果。

**完成标准**：文档链接检查通过；新的执行方只看 `README.md`、`docs/USER-GUIDE.md` 就能完成构建、安装和 MCP 客户端配置。

## 5. 执行方通用约束

1. 先读根目录 `Agents.md` 和本文 §1。与本文冲突的旧文档、旧报告一律以本文为准。
2. 测试直接在游戏本体 `F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo` 上进行，不复制游戏。游戏目录里不修改、不删除任何游戏自带文件，只经 `tools/install-bridge.ps1` 添加、经 `tools/uninstall-bridge.ps1` 移除本项目的文件，每次安装、卸载后用 `tools/verify-install.ps1` 对照基线清单。
2a. 存档：每次测试新建存档，不读取、不覆盖、不删除已有存档。桥接的写前备份只占用空槽；空槽不够时停下报告，不腾挪已有存档。报告中列出本次新建的全部存档名。
2b. 每个 WP 开始前记录游戏 EXE 的 SHA-256。与 §2.1 不一致（Steam 又更新了），停下报告，由 WP3 的版本契约处理。
3. 不使用 computer use。按 §6，执行方可以自行启动、操作、关闭游戏，用脚本向游戏窗口注入键鼠和截图；除按 WP0 确定的方式经 Steam 启动游戏外，不操作游戏以外的程序。
4. 同一时间只有一个执行方连接游戏管道或操作游戏。开始前检查是否有其他进程占用（游戏进程、管道），有则停下报告。
5. 每个 WP 在 `main` 上开分支 `mcp/wp<N>`，完成后提交本地 commit，不 push；由主持方验收后合并进 `main`。不改写已有提交历史。
6. 证据（小文本、JSON、截图）放进 `evidence/mcp/<WP>/` 并入库；大文件（转储、存档备份）放 `build/` 或 `probe/dumps/`，只在报告里记路径和哈希。报告里的每个结论都链接到同一次运行的证据。
7. 报告措辞：没有达到完成标准的写“未达成”并说明原因，不写“通过”。
8. 不新建别的计划文档。发现本文有误或需要调整时，在报告里提出，由主持方修改本文。

## 6. 用户决定（2026-11-28）

| # | 事项 | 用户决定 |
|---|---|---|
| U1 | 执行方能否自行启动、关闭游戏，并用脚本向游戏窗口注入键鼠和截图（不是 computer use，不操作其他程序） | **允许** |
| U2 | 在哪里测试 | 桥接只是外加的 mod，不改游戏文件，**直接装进游戏本体测试，不用游戏副本**；测试用新建存档，不动已有存档（§5 第 2、2a 条） |

已无待确认事项。遇到会推翻上表前提的情况（例如必须修改或删除游戏自带文件、或必须动用已有存档才能继续），停下来报告用户。

## 7. 状态

| WP | 状态 | 分支 / 提交 | 报告 |
|---|---|---|---|
| WP0 | 通过。干净克隆构建、存档备份、主菜单连接与卸载核验完成。 | `mcp/wp0` | [环境与构建](../../evidence/mcp/WP0/offline-build.md) · [菜单回执](../../evidence/mcp/WP0/menu.jsonl) · [卸载](../../evidence/mcp/WP0/uninstall.txt) |
| WP1 | 原生接口、布局和选择分支已复核。三种原生拒绝仅取得一种实机证据，未达成。 | `mcp/wp1` · `5aad23f` | [原生接口报告](../../probe/NATIVE-API.md) |
| WP2 | 通过。已删除合规与规划分支，预检、构建和协议已更新。 | `mcp/wp2` · `cf12cc8` | [离线拆除与测试](../../evidence/mcp/WP2/mcp-report.md) |
| G1 | 通过。首批三项加上整路换模板，构建契约已登记。 | `8b7d181` | [静态复核](../../evidence/mcp/WP1/static/g1-cross-section/replay.txt) · [实机选择](../../evidence/mcp/WP5/live-select.jsonl) |
| WP3 | 通过。已验证当前构建读取、未知构建降级、安装与卸载。 | `mcp/wp3` · `49e4e9e` | [实机读取](../../evidence/mcp/WP3/live-reads.jsonl) · [道路详情](../../evidence/mcp/WP1/road-before.jsonl) · [契约测试](../../evidence/mcp/WP3/contract-test.txt) |
| WP4 | 未达成。真实拒绝已逐字核对 1/3 种，静默未执行、后续保存及成功操作附原文均已验证。 | `mcp/wp4` · `1b8810c` | [拒绝回执](../../evidence/mcp/WP4/run-rq3bXc/receipts.jsonl) · [静默未生效](../../evidence/mcp/WP7/run-xpUMyU/receipts.jsonl) |
| WP5 | 未达成逐工具拒绝标准。四个工具均实机成功，整路替换另有真实拒绝。其余三个工具缺少游戏拒绝回执。 | `mcp/wp5` · `44c63ea`，主线启用 `134d16c` | [原生工具与回执](../../evidence/mcp/WP5/REPORT.md) · [阶段报告](DEVELOPMENT-REPORT.md) |
| WP6 | 未达成建路和分流各一次原生拒绝的标准。五项写入均有成功回执。 | `mcp/wp6` · `ebd11df` | [编辑入口、范围与撤销](../../evidence/mcp/WP6/REPORT.md) · [拒绝条件与实测](../../evidence/mcp/WP6/showtip-reachability.md) |
| WP7 | 通过。离线 53 项通过，最终同一轮 21 个工具均成功，两份档案重载一致，真实拒绝原文与截图匹配。 | `mcp/wp7` · `b671e3e`，另加主菜单选图核验 | [实机结果](../../evidence/mcp/WP7/run-D0hTIm/summary.json) · [运行方法](../../tests/scenarios/WP7/run.md) · [阶段报告](DEVELOPMENT-REPORT.md) |
| WP8 | 通过。已交付协议、完整 schema、用户手册和 Phase 2 报告，安装与卸载均通过基线核验，交付时已卸载。 | `mcp/wp8` · `32f3c16`，主线完成最终核验 | [用户手册](../USER-GUIDE.md) · [卸载验收](../../evidence/mcp/WP8/uninstalled.txt) · [链接检查](../../evidence/mcp/WP8/links.txt) · [阶段报告](DEVELOPMENT-REPORT.md) |

## 8. 参考资料

- [接口协议](../PROTOCOL.md) · [使用手册](../USER-GUIDE.md) · [协议 schema](../protocol-schemas.json)
- [第一阶段开发与验收报告](../phase1/DEVELOPMENT-REPORT.md)（历史记录，其中的规范校验内容已不适用）
- [第一阶段审查](../phase1/REVIEW-1128.md)（历史记录）
- [运行时探针报告](../../probe/REPORT.md) · [只读侦察报告](../../recon/REPORT.md)
