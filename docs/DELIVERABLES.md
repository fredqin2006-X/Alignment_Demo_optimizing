# ALIGNMENT Demo 优化项目：分阶段交付目标

> 版本 v1.1 · 2026-11-27 · 配套 [DESIGN.md](DESIGN.md)（v1.1 起整合了讨论结论，见 [decisions/discuss-design-1127.md](decisions/discuss-design-1127.md)）
> 每个交付包（WP）都按 foreman 任务说明的结构写，可以直接作为执行模型的 brief。派出时把"通用约束"一并附上。

## 通用约束（所有 WP 适用）

- **游戏安装目录** `F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo` 内的原有文件**只读**：不改、不删、不重命名、不覆盖。只有 WP4 及之后、且用户已选 D1 = A 时，才允许在 `DSGame\Binaries\Win64\` 下**新增** UE4SS 相关文件，并且必须经安装脚本完成。
- 用户存档目录 `%LOCALAPPDATA%\DSGame\Saved` 只读。只有游戏内写操作才能通过原生保存产生新存档。
- 不启动游戏，除非该 WP 标注"需要游戏"，并且用户已在会话中同意。不使用 computer use，除非用户在会话中授权。
- 规范数值不得凭记忆填写，只能来自 `standards/cn-road-standards.json`；新增条目时必须附条文出处。
- 不 commit、不 push，由主持方（Claude）验收后提交。
- 命名、目录、错误码、工具名一律照 DESIGN.md，不另起名字。
- 按规模做：只写说明要求的功能和测试，不加未要求的配置项、兼容分支或抽象层。

## 总览与依赖

```
            ┌── WP1 规范数据表 ──┐
WP0 脚手架 ─┼── WP2 roadkit ─────┼──────────────┐
            └── WP3 MCP + mock ──┘              │
                                                ▼
     G0 用户同意 → P0 运行时探针 → G1/G2 → WP4 bridge 核心 → WP5 道路读取 → WP6 原生建路 →G3→ WP7 分流/缩减 → WP8 端到端与安装
                                                                                         └→ WP9 游戏内 UI（可选）
```

| WP | 名称 | 需要游戏 | 依赖 | 建议等级 | 预计规模 |
|---|---|---|---|---|---|
| WP0 | 仓库脚手架与完整性校验工具 | 否 | — | simple | 约 300 行 |
| WP1 | 中国道路规范数据表 | 否 | WP0 | complex（研究类） | 约 40–80 条规则 |
| WP2 | `roadkit` 几何与规范库 | 否 | WP0；WP1 的 schema | complex | 约 1500–2500 行（含测试） |
| WP3 | `alignment-mcp` + mock bridge | 否 | WP0；DESIGN §5 | normal | 约 1200–1800 行（含测试） |
| P0 | 运行时探针 | **是** | G0 | complex | 探针脚本 + 报告 |
| WP4 | bridge 核心：管道、线程、状态、镜头、截图 | **是** | P0（G1 通过）、WP3 | complex | 约 1500 行 |
| WP5 | 道路读取（`road_list`、`road_get`、`standards_get`） | **是** | WP4 | normal | 约 600 行 |
| WP6 | 原生建路（`road_create`、`road_delete`、`edit_undo`、`game_save`） | **是** | WP5、G2 | complex | 约 1000 行 |
| WP7 | 直接分流与车道缩减（`road_diverge`、`road_lane_drop`、`road_set_cross_section`） | **是** | WP2、WP6、G3 | complex | 约 1500 行 |
| WP8 | 端到端场景、安装与卸载 | **是** | WP7 | normal | 场景脚本 + 安装脚本 |
| WP9 | 游戏内横断面编辑 UI（可选） | **是** | WP7 | complex | 视 P0 结论 |

WP1、WP2、WP3 互不重叠，可以并行派出；P0 可以和它们同时进行。

---

## WP0 仓库脚手架与完整性校验工具

**目标**：建立 DESIGN §2.1 的目录结构和构建入口，并提供"游戏原文件未被改动"的校验工具。后续所有 WP 都依赖这两样。

**范围**
- 允许改动：`src\`、`tools\`、`tests\`、`standards\`、根目录的 `.gitignore`、`README.md`
- 只读参考：`docs\`、`recon\files.txt`
- 不要碰：`recon\`、`briefs\`、`docs\`

**规模**：每个子项目只放能编译、能跑通的空壳，外加两个 PowerShell 脚本。不需要 CI 配置。

**要求与约束**
- `src\roadkit`：CMake 3.24+，C++17，测试框架用 doctest（单头文件，放进 `src\roadkit\third_party\`）。提供 `roadkit_tests` 目标，内含 1 个示例用例。
- `src\mcp-server`：Node 20+、TypeScript、npm。脚本有 `build`、`test`（vitest）、`start`。依赖官方 MCP TypeScript SDK。
- `src\bridge`：只放 `README.md`，说明它将是 UE4SS C++ mod，构建方式等 P0 结论出来再定。
- `tools\make-manifest.ps1 -Root <dir> -Out <file>`：对目录内全部文件生成 `相对路径<TAB>大小<TAB>SHA256` 清单，按路径排序。
- `tools\verify-install.ps1 -Root <dir> -Manifest <file>`：比对清单，输出 `CHANGED`、`MISSING`、`ADDED` 三类，有 CHANGED 或 MISSING 时退出码为 1。ADDED 只报告，不算失败，但要列出。
- `.gitignore` 忽略 `node_modules`、`build`、`dist`、`*.log`。

**允许的适配**：本机缺 CMake 或 Node 时，在报告里写明，不要安装。

**禁止事项**：对游戏目录只能读，`make-manifest` 不得写入目标目录。

**完成标准**
- 执行方验证：`cmake -S src\roadkit -B build\roadkit && cmake --build build\roadkit && ctest --test-dir build\roadkit`；在 `src\mcp-server` 下 `npm ci && npm run build && npm test`；对 `recon\` 目录跑一遍 make-manifest 和 verify-install，结果为 0 差异。
- 最终验证：主持方对游戏目录生成基线清单 `tools\baseline\game-manifest.txt`（大小约 25,705 行），立即用 verify-install 比对，结果为 0 差异。

**交付**：基线清单生成耗时；本机 CMake、Node、MSVC 的版本。

---

## WP1 中国道路规范数据表

**目标**：产出 `standards/cn-road-standards.json`，作为 `roadkit` 校验和 MCP `standards_get` 的唯一数值来源（DESIGN §4）。

**范围**
- 允许改动：`standards\cn-road-standards.json`、`standards\SOURCES.md`、`standards\schema.json`
- 只读参考：`docs\DESIGN.md` §3、§4；用户提供的规范原文（若有，放在 `standards\sources\`，不进 git）

**规模**：覆盖高速公路和一级公路，设计速度 120、100、80、60 km/h。覆盖 DESIGN §3.3 和 §3.4 列出的全部规则 ID：`LANE-WIDTH`、`LB-DIV-1`、`LB-DIV-2`、`BL-CONT`、`EXIT-TAPER`、`EXIT-DECEL`、`RAMP-SPEED`、`NOSE-OFFSET`、`LD-TAPER`、`LD-POS`、`LD-SIDE`、`LD-SIGHT`、`LD-MARK`、`LA-TAPER`，另加 `BL-ONE`（一次分流或缩减最多减少几条基本车道），以及线形基本限值：最大纵坡、最小平曲线半径（一般值、极限值）、最大超高。规范来源至少包括 JTG B01-2014《公路工程技术标准》、JTG D20-2017、JTG/T D21-2014、GB 5768.3。城市道路（CJJ 37、CJJ 129、CJJ 152）要等用户定下 DESIGN §8 D2 才做。

**要求与约束（研究类）**
- **问题**：每条规则的适用条件、条文号、数值和单位。
- **出处**：每条必须写 `source`、`clause`、`page`（若有）、`quote`（条文原文摘录，不超过 200 字）。查不到原文的写 `verified: false`，并在 `SOURCES.md` 里说明查过哪里。
- **混淆因素**：
  - 区分"一般值"与"极限值"，两者都要录。
  - 区分规范版本：JTG D20-2017，JTG/T D21-2014。
  - 区分"应"和"宜"：录入 `strength: "shall" | "should"`。
- **对照**：与游戏 `DT_RoadDesignStandard` 的对照留给 WP5 完成，本包不做。
- 写 `schema.json`（JSON Schema），用它校验数据文件。

**允许的适配**：可以上网查权威来源（标准发布机构、正式出版物），网页来源要附 URL。

**禁止事项**：不得凭记忆写数值并标 `verified: true`；论坛、博客的二手转述只能作线索，不能作为 `verified: true` 的依据。

**完成标准**
- 执行方验证：用 `schema.json` 校验数据文件通过；列出 `verified: true` 和 `verified: false` 的条数。
- 最终验证：主持方随机抽取 10 条，对照原文核对；用户（或用户指定的人）复核全部 `verified: true` 条目。

**交付**：未核实条目清单，以及"规范之间或与常识不一致"的地方。

---

## WP2 `roadkit` 几何与规范库

**目标**：实现 DESIGN §3.2 的数据模型和 `plan_lane_drop`、`plan_diverge`、`validate`、`to_opendrive_lanes`，与引擎无关，能在本机独立测试。

**范围**
- 允许改动：`src\roadkit\` 全部
- 只读参考：`docs\DESIGN.md` §3、§4；`standards\cn-road-standards.json`（若 WP1 还没完成，用 `src\roadkit\tests\fixtures\standards-fixture.json` 里的假数据，数值明显是测试值，例如 `9999`）

**规模**：头文件和实现约 1000–1500 行，测试约 500–1000 行。不需要曲线线形计算：参考线用"按里程参数化的折线"代替，平面线形由游戏原生负责。

**要求与约束**
- 公共头文件：`include\roadkit\model.hpp`（数据结构，照 DESIGN §3.2 的名字）、`include\roadkit\plan.hpp`、`include\roadkit\standards.hpp`（加载 JSON，用 nlohmann/json 单头文件）、`include\roadkit\opendrive.hpp`、`include\roadkit\coords.hpp`。
- `coords.hpp` 是全项目唯一的坐标换算模块：负责 UE（左手系，cm）、对外协议（`UE_LEFT_HANDED_Z_UP_METERS`）、OpenDRIVE（右手系，m；s/t 坐标）三者之间的换算，以及航向角的换算。
- 宽度函数：`Linear` 是 `w(ds) = w0 + (w1 − w0)·ds/L`；`SCurve` 是端点斜率为 0 的三次多项式。两种都换算成 `WidthPoly{a,b,c,d}`。
- `plan_diverge`：在 `[s_nose − L_t, s_nose]` 生成渐变段，鼻端后拆成主线段和匝道段，产出 `LaneLink`，例如 3→2+1 时 `L1→M1`、`L2→M2`、`L3→R1`。
- `validate`：逐条执行规则，返回 `Violation{rule_id, clause, message, limit, actual}`，`verified: false` 的规则在 message 末尾加"（条文待核实）"。
- D4 的行为（自动改标辅助车道还是拒绝）做成 `PlanOptions::auto_mark_auxiliary`，默认值由用户决定前先设为 `true`。

**命名与文字**
- 违规 message 用中文，模板为 `"{规则名}：要求 {比较符} {limit}{单位}，实际 {actual}{单位}"`，例如 `"车道缩减渐变段长度：要求 ≥ 150 m，实际 90 m"`（数值仅为示例格式）。

**禁止事项**：不得在代码里写死规范数值，一律从 standards 读取。

**完成标准**
- 执行方验证：`ctest --test-dir build\roadkit` 全部通过。用例至少覆盖：
  - 3→2+1 满足车道平衡；3→1+1 违反 `LB-DIV-1`；3→3+1 违反 `LB-DIV-2`。
  - 车道缩减渐变长度低于、等于、高于限值的三种情况。
  - Linear 和 SCurve 两种宽度函数，在端点处的宽度和斜率。
  - `to_opendrive_lanes` 的输出能被 XML 解析，且 laneSection 个数正确。
  - `coords` 往返测试：UE → 协议 → OpenDRIVE → 协议 → UE，误差 < 1e-6 m；右侧车道在三个坐标系里都落在行车方向右侧。
- 最终验证：主持方在干净的构建目录全量构建并跑测试。

**交付**：公共 API 摘要，以及 DESIGN §3.2 中被修改的地方（若有）和理由。

---

## WP3 `alignment-mcp` 与 mock bridge

**目标**：按 DESIGN §5 实现 MCP server 和一个内存版 mock bridge，使整套 MCP 工具在没有游戏的情况下能端到端测试。

**范围**
- 允许改动：`src\mcp-server\` 全部；`docs\PROTOCOL.md`（新建）
- 只读参考：`docs\DESIGN.md` §5

**规模**：DESIGN §5.3 中 22 个 tool 的 schema 和转发约 900 行；管道客户端约 200 行；mock bridge 约 400 行；测试约 400 行。不需要鉴权以外的安全功能，也不需要配置界面。

**要求与约束**
- `docs\PROTOCOL.md`：把 DESIGN §5.1–5.4 落成精确的协议文档，供 WP4 照着实现。内容包括每个方法的 params 和 result 的 JSON Schema、错误码表、握手、超时。
- 管道客户端：连接 `\\.\pipe\alignment-bridge-v1`，NDJSON，自动重连（指数退避，最长 10 s）。未连接时，所有 tool 返回 `E_NOT_CONNECTED`，并提示"请先启动游戏并加载 AlignmentBridge"。
- mock bridge（`src\mcp-server\src\mock\`）：独立可执行，监听同名管道（可用 `--pipe` 改名），按 PROTOCOL 实现全部方法，状态在内存里：镜头位姿、道路列表。写操作的规划部分可以只做参数校验，不需要调用 roadkit。
- `view_screenshot` 在 mock 里返回一张固定的 1×1 PNG。

**命名与文字**：tool 名、参数名、错误码照 DESIGN §5.3、§5.4。

**完成标准**
- 执行方验证：`npm test`。用例包括：
  - 先启动 mock，再用 MCP SDK 的客户端调用全部 tool 各一次。
  - 不启动 mock 时返回 `E_NOT_CONNECTED`。
  - `allow_write = false` 时，写工具返回 `E_WRITE_DISABLED`。
- 最终验证：主持方在 Claude Code 里把 `alignment-mcp` 配成 MCP server，连 mock 跑一遍镜头和建路的 dry_run。

**交付**：`docs\PROTOCOL.md`；MCP 客户端的配置示例（`claude_desktop_config.json` 或 `.mcp.json` 片段）。

---

## P0 运行时探针（需要游戏，需要 G0）

**目标**：回答 DESIGN §6 的 G1、G2 两个问题，为 WP4–WP7 定下可用的反射接口和调用链。

**范围**
- 允许改动：`probe\`；按 D1 选定的方式安装 UE4SS（方式 A 会在 `DSGame\Binaries\Win64\` 新增文件）
- 只读参考：`recon\`
- 不要碰：游戏原文件、已有存档

**步骤**（用户手动操作的部分标 👤）
1. 主持方先跑 WP0 的 make-manifest，生成基线清单。同时检查 DESIGN §8 D7 的构建环境，决定后续走路线 A 还是 B。
2. 👤 用户从 [RE-UE4SS v4.0.0 发布页](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) 下载预编译包，按 D1 安装。先用正式版，不用 experimental。
3. 👤 启动游戏，进入一个建造关卡。执行方提供的 Lua 探针（`probe\lua\ProbeMain\scripts\main.lua`）会：
   - 用 UE4SS v4 的 `.jmap` 导出器和 C++ SDK 生成器导出 `/Script/DSGame` 全部 UClass、UFunction 及其参数，写到 `probe\dumps\`。
   - 导出 `DT_RoadDesignStandard` 和 `RouteConstraintProfileRow` 的全部行（CSV）。
   - 记录 `ADSPawnGameLevel`（或实际 Pawn）上和镜头相关属性的当前值；尝试调用 `SetCameraArmLength`，记录前后值。
   - 打开 ProcessEvent 跟踪，只跟踪类名包含 `Road`、`Ramp`、`Junction`、`CrossSection`、`Separate` 的对象，写到 `probe\traces\`。
4. 👤 用户按脚本提示依次手动操作：
   - (a) 建一条 3 车道直路；
   - (b) 在它上面建一条右侧出口匝道；
   - (c) 把一段的横断面换成另一个模板；
   - (d) 撤销一次；
   - (e) 保存、退出、重新读取存档。
5. 执行方分析 dumps 和 traces，写 `probe\REPORT.md`。

**完成标准**
- `probe\REPORT.md` 回答以下问题，每条附 dump 或 trace 的出处：
  1. G1 的三项判据是否通过；
  2. 建路、匝道、横断面切换、撤销、保存各自的调用链（UFunction 名、所属类、参数结构）；
  3. S1、S2、S3（DESIGN §3.3）各自的可行性判断和推荐；
  4. 游戏线程执行机制用 UE4SS 的哪个接口；
  5. `Traffic.DumpJunctionTopology`、`Traffic.DumpRoadLanes`、`Traffic.DumpXodrNetwork`、`Traffic.DumpStuck` 能否调用，各自输出到哪里；
  6. `DT_RoadDesignStandard`、`RouteConstraintProfileRow` 的行结构和当前数值（CSV）；
  7. `CloRoad` 能否保存多个 laneSection 和宽度多项式，也就是 DESIGN §3.3 S2 的前提；如果不能，变断面数据该挂在哪个存档事件上；
  8. `SeparateRoad` / `CloRoad_SeparateManager` 的语义：拆分双幅路，还是同向车道分叉；
  9. `IA_Road_Undo` 背后的历史栈能否反射访问、能否插入自定义项；
  10. 游戏内视口截图最稳的入口，例如视口截图回调或 RenderTarget 读回。
- 主持方用 `verify-install.ps1` 比对，原文件 0 个 CHANGED 或 MISSING；ADDED 只出现 UE4SS 文件。

**交付**：G1、G2 的结论建议，交给主持方裁决。

---

## WP4 bridge 核心（需要游戏）

**目标**：实现 `AlignmentBridge` 的管道服务、游戏线程调度、握手和版本保护，以及 `game_status`、`camera_*`、`view_screenshot` 对应的 bridge 方法。

**范围**：允许改动 `src\bridge\`、`tools\install-bridge.ps1`、`tools\uninstall-bridge.ps1`；只读参考 `docs\PROTOCOL.md`、`probe\REPORT.md`。

**要求与约束**
- 构建方式按 G1 和 D7 的结论：路线 A 用 UE4SS C++ mod 模板；路线 B 用 Lua 脚本加 `alignment_native.dll`（Lua C API 扩展），对外协议完全一样。管道 ACL 只允许当前用户；单客户端；NDJSON；单条消息不超过 4 MiB。
- 所有 UObject 访问都在游戏线程。命令超时按 DESIGN §5.1。
- 版本保护：启动时比对游戏版本 `5.8.4-58902052`，不符时只开放只读和镜头命令。
- 日志写 `ue4ss\Mods\AlignmentBridge\bridge.log`，按大小滚动。

**完成标准**
- 执行方验证：用 WP3 的 MCP server 连真实游戏，`game_status` 返回正确版本；`camera_set` 改臂长后，`camera_get` 读回的值一致，误差在 1 cm 以内；`camera_focus` 到指定点；`view_screenshot` 生成 PNG。
- 最终验证（👤 用户配合启动游戏）：主持方用 Claude Code 通过 MCP 执行一遍镜头脚本 `tests\scenarios\camera.md`，并对照截图确认。
- 卸载脚本执行后，`verify-install.ps1` 的结果是 0 CHANGED、0 MISSING、0 ADDED。

---

## WP5 道路读取（需要游戏）

**目标**：`road_list`、`road_get`、`standards_get`，以及把游戏 `DT_RoadDesignStandard` 和 `standards` 表做对照。

**完成标准**
- 对 P0 中用户手建的道路，`road_get` 返回的车道数、宽度与游戏 UI 显示一致。
- 产出 `standards\game-vs-cn.md`：逐项列出游戏值与规范值，标明谁更严。

---

## WP6 原生建路（需要游戏）

**目标**：`road_create`、`road_delete`、`edit_undo`、`game_save`，按 P0 的调用链走原生提交，满足 DESIGN §3.5。

**完成标准（G3）**：5 个场景全部满足 §3.5 的 5 条：
1. 120 km/h 高速直线 1 km；
2. 含一个圆曲线；
3. 含纵坡；
4. 与已有道路相接；
5. dry_run 违规时不提交。

每个场景的结果用 `road_get` 前后对比 + 截图记录在 `tests\scenarios\WP6-results.md`。

---

## WP7 直接分流与车道缩减（需要游戏）

**目标**：`road_diverge`、`road_lane_drop`、`road_set_cross_section`，用 roadkit 规划和校验，再按 G2 选定的 S 策略翻译成原生对象并提交。

**完成标准**
- 场景 A（3→2+1）：在 1 km、3 车道、120 km/h 的高速上，于 600 m 处直接分流。之后要满足：
  - 主线 2 车道；匝道 1 车道，且与主线车道 3 连通；
  - 交通拓扑转储中可见 `L3→R1` 的连接，`traffic_verify`（底层是 `Traffic.DumpXodrNetwork`）报告的 laneLink 缺口为 0；
  - 观察 2 分钟，有车辆驶入匝道，`Traffic.DumpStuck` 的卡死数为 0；
  - 保存重载后 `road_get` 一致；
  - `edit_undo` 后恢复原状。
- 场景 B（3→2 车道缩减）：渐变段长度等于规范最小值时允许，比它短 1 m 时被拒，返回 `LD-TAPER` 违规。
- 场景 C：`dry_run` 返回的车道段与实际提交后的 `road_get` 一致。
- 截图：每个场景至少 1 张俯视截图，存放在 `tests\scenarios\WP7\`。

---

## WP8 端到端场景、安装与卸载（需要游戏）

**目标**：把所有场景整理成可重复执行的脚本，提供一键安装和卸载，写用户手册。

**完成标准**
- `tools\install-bridge.ps1` 和 `tools\uninstall-bridge.ps1` 可以幂等执行；卸载后 `verify-install.ps1` 为 0 差异。
- `docs\USER-GUIDE.md`：包括安装、开启 `allow_write`、配置 MCP 客户端、常见错误码的处理。
- 全部场景（camera、WP6、WP7）在一次干净安装后重跑通过。

## WP9 游戏内横断面编辑 UI（可选）

优先用 UE4SS 自带的 ImGui 悬浮面板：不替换任何原版资产，受游戏更新的影响也最小。附加 pak 覆盖 UMG 蓝图需要同版本编辑器重新 cook，而且一更新就容易崩，不作首选。路线 B 下 ImGui 难做，届时另行评估。目标是让玩家不经 AI 也能使用"减少车道 / 直接分流"。开工前单独评审。

---

## 主持方的验收清单（每个 WP 通用）

1. 读 diff，确认没有超出范围的改动。
2. 跑"最终验证"里的命令。
3. 需要游戏的 WP：用 `verify-install.ps1` 确认原文件没变。
4. 对照 DESIGN 检查命名、错误码和规范数值的出处。
5. 有风险的 WP（WP2、WP4、WP6、WP7）派一次外部审查。
