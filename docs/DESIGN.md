# ALIGNMENT Demo 优化项目：设计方案

> 版本 v1.1 · 2026-11-27 · 作者 Claude（claude-opus-5-5）。v1.1 整合了多模型讨论中经核实的观点
> 配套文档：[DELIVERABLES.md](DELIVERABLES.md)（分阶段交付包与验收标准）、[../recon/REPORT.md](../recon/REPORT.md)（只读技术侦察，本方案的事实依据）

> WP1 已核实 D21 §5.8.3 规定 `N_C = N_F + N_E − 1`。下文的原始分流提案与初步判据保留作设计记录。实现以已核实的规则表为准，Demo 原生分流选用 `3→3+1`。 [开发与验收报告](DEVELOPMENT-REPORT-phase1.md) · [规范依据](../standards/SOURCES.md)

## 0. 摘要

- **目标**：在不改动游戏原文件和美术资源的前提下，给《ALIGNMENT》Demo（UE 5.8.4 Shipping）补两块能力：
  1. **道路功能**：一是**直接分流**，即同一来向的 3 车道直接分成 2 车道主线和 1 车道匝道；二是**横断面编辑与车道缩减**，即沿里程改变车道组成，并用符合国标的渐变段引导合流。
  2. **AI 控制接口**：一个 MCP server，让 AI 能读取游戏状态、控制镜头、截图、查询和生成道路。
- **路线**：游戏内放一个 **UE4SS C++ mod `AlignmentBridge`**，作为唯一宿主；游戏外放一个 **MCP server `alignment-mcp`**（Node/TypeScript，stdio）。两者通过**本机命名管道**通信，协议是 JSON-RPC 2.0。
- **核心原则**：
  - **不自造道路**。新功能先由与引擎无关的几何和规范库 `roadkit` 算好、校验好，再翻译成游戏的原生对象，例如道路、匝道、横断面段、交叉口拓扑，最后走原生提交路径。这样网格、标线、交通连通、撤销、存档都由游戏自己维护。
  - **国标优先**。所有限值来自带条文出处的规范数据表 `standards/cn-road-standards.json`。不合规的请求直接拒绝，并返回条文号、限值和实际值。
- **先探针，后实现**。最大的未知点只能在运行时回答：UE4SS 能否在 5.8.4 Shipping 上工作，以及建路入口是否可以通过反射调用。所以第 0 阶段是**运行时探针**，后续包按探针结论走"主路线"或"退路"（见 §6）。
- 不依赖游戏、能先做的部分有三块：规范数据表、`roadkit` 库、MCP server 加模拟 bridge。它们可以和探针并行。

## 1. 事实基础（摘自侦察报告）

| 事实 | 对设计的影响 |
|---|---|
| UE 5.8.4，Win64 Shipping；Pak v12 + IoStore，未加密、未签名；没有 PDB | 反射元数据还在，可以通过 UObject/UFunction 反射调用；非反射的 C++ 只能靠特征码，脆弱 |
| 游戏 C++ 全在 `DSGame-Win64-Shipping.exe`；另有 `dll.dll` 导出 `CClothoid::Build` | 线形计算是原生的，我们不重写缓和曲线 |
| `ARoadBuildingActor`、`GenerateRoad`、`RoadBuilding_CreateParams`、`UCloRoadLib` | 建路入口候选 |
| `RoadSectionLaneParam`、`LaneType`、`LaneWidth`、`m_CrossSectionKey`、`GetCrossSections`、`laneSection`、UI `UI_03_RoadCrossSection` | 游戏已有"横断面模板 + 车道参数"概念，可能还不支持按里程变化 |
| `StaticGenerateRamp`、`ARoadRampObject`、`InGradientLen`、`OutGradientLen`、`GradientInitWid`、`taperThrough`、`taperRamp`、`missing_ramp_nose_gateway` | 游戏已有匝道渐变、鼻端和主线渐变的概念，直接分流应优先复用 |
| `CommitJunctionPlan`、`AddJunctionManualIntent`、`JunctionGateway`、"OpenDRIVE lane-section … successor/predecessor after Relink" | 交叉口层面有车道级连接，可作为分流的拓扑载体 |
| `DT_RoadDesignStandard`、`GetRoadDesignStandard`；历史日志里有 `JTG_D20_MOTORWAY_120` | 游戏内置了按 JTG D20 的设计标准表，我们的规范表要与它对齐，冲突时取更严者 |
| **游戏内嵌 esmini OpenDRIVE 库**：EXE 有 `D:\DSGame\Source\DSGame\Functions\OpenDrive\RoadManager\RoadManager.cpp` @ `0x9813ce0`、55 处 `roadmanager::*` 符号（如 `roadmanager::Road::GetZAndPitchByS` @ `0x9814760`）、`Log esmini lane list + junction laneLink gaps. Usage: Traffic.DumpXodrNetwork` @ `0x980fbe0`、`Expected direct junction linkedRoad …` @ `0x9815710` | **道路在游戏内部就是 OpenDRIVE 表示**：车道段（laneSection）、宽度多项式、车道连接、direct junction 都是现成概念。我们的数据模型与它同构，"按里程分段的横断面"很可能可以直接落到原生数据上 |
| `ADualRoadGeom`、`RoadRampNoseData`、`MI_RampNose`、`RAMP_1L_9.25m`、`RouteConstraintProfileRow`、`WidthTransitionFactor`、`LaneLinkIntent`、`m_UniqueRoadID`、`RoadQualityInfo` | 鼻端、宽度过渡、约束表和道路质量信息都有原生对应物，是 P0 的重点跟踪对象 |
| `ERoadType::ROADTYPE_MOTORWAY`、`ERoadType::ROADTYPE_TOWN_MAIN` 等 | 游戏同时有公路和城市道路类型，规范覆盖范围要用户定（§8 D2） |
| `IA_Road_Undo`（输入资产）、`RequestRebuildNavGraph`、`OnSaveGamePreBP`、`Traffic.DumpRoadLanes`、`Traffic.DumpStuck` | 原生撤销入口、导航图重建入口、存档前回调，以及可用于自动验收的交通诊断命令 |
| `ADSPawnGameLevel`、`SetCameraArmLength`、`DSInput_*`、`IMC_LevelMove` | 镜头控制的反射入口候选；退路是模拟输入 |
| 存档 `.dsarchive` 是自定义容器 + LZ4 + UE 属性序列化 | 不走改存档路线；存档一致性靠原生保存 |

## 2. 总体架构

```
┌─────────────── AI 客户端（Claude 等）───────────────┐
│               MCP（stdio, JSON-RPC）                │
└──────────────────────┬──────────────────────────────┘
                       │
        ┌──────────────▼──────────────┐    游戏外进程
        │  alignment-mcp (Node/TS)    │  · MCP tool 定义与参数 schema 校验
        │                             │  · 单位/坐标换算、结果整形
        │                             │  · 连接管理、超时、重连
        └──────────────┬──────────────┘
                       │ \\.\pipe\alignment-bridge-v1
                       │ JSON-RPC 2.0，按行分隔（NDJSON）
┌──────────────────────▼───────────────────────────────────────┐
│ DSGame-Win64-Shipping.exe                                    │
│  ┌────────────────────────────────────────────────────────┐  │
│  │ UE4SS  →  AlignmentBridge（C++ mod）                    │  │
│  │   PipeServer（工作线程）→ CommandQueue → GameThread 执行 │  │
│  │   Commands: game.* camera.* view.* road.* edit.*        │  │
│  │   NativeAdapter：反射封装（找对象、调 UFunction、读写属性）│  │
│  │   roadkit（静态链接）：横断面/渐变/分流计算 + 规范校验   │  │
│  └────────────────────────────────────────────────────────┘  │
│  游戏原生：ARoadBuildingActor / RampManager / JunctionManager │
│           / DSProceduralMesh / Traffic / Save                │
└──────────────────────────────────────────────────────────────┘
```

### 2.1 组件与仓库布局

```
E:\Codex-bulid\Alignment_Demo_optimizing\
├─ docs\                    设计、交付、协议文档
├─ recon\                   只读侦察结果（已完成）
├─ standards\
│   └─ cn-road-standards.json   规范数据表（每条带条文出处）
├─ src\
│   ├─ roadkit\             C++17，与引擎无关的几何/规范库 + 单元测试
│   ├─ bridge\              UE4SS C++ mod：AlignmentBridge
│   └─ mcp-server\          Node 20+/TypeScript：alignment-mcp（含 mock bridge）
├─ probe\                   第 0 阶段探针脚本（UE4SS Lua）与探针报告
├─ tools\                   安装/卸载脚本、游戏目录完整性校验
└─ tests\scenarios\         游戏内端到端场景脚本（经 MCP 驱动）
```

### 2.2 为什么选这条路线

| 路线 | 结论 | 理由 |
|---|---|---|
| **A. UE4SS C++ mod（主路线）** | 采用 | 能反射调用原生 UFunction、读写 UPROPERTY，所以能走原生提交路径，不碰原文件；一个宿主同时承载道路功能和 MCP 端点 |
| **B. 预编译 UE4SS + Lua 反射胶水 + 独立 Win32 DLL**（`alignment_native.dll`，Lua C API 扩展，承载命名管道和 roadkit） | **构建门槛退路** | 编译 UE4SS C++ mod 需要 MSVC ≥ 14.43、Rust ≥ 1.73、CMake ≥ 3.22，并且 **GitHub 账号要关联 Epic 账号**才能拉取 Unreal 伪源码子模块（见下方出处）。这些条件不满足时用 B：对外的 MCP 协议、roadkit 都不变，只换游戏内宿主。代价是 Lua 处理大数组和嵌套结构体较弱，ImGui 面板难做 |
| C. 自写 `dwmapi.dll` 代理 + 特征码定位 `GUObjectArray`、`ProcessEvent` | 最后退路，不排期 | UE4SS 在本构建上补签名后仍无法加载时才考虑；工作量大，每次游戏更新都要自己维护 |
| UE4SS Lua（单独使用） | 只用于第 0 阶段探针 | 迭代快，适合摸接口；但做命名管道、JSON 和几何计算不合适，不作最终形态 |
| 附加 pak 覆盖蓝图 | 不作主路线，留作可选 UI 补充 | IoStore 下覆盖蓝图需要同版本 UE 5.8.4 编辑器重新 cook，门槛高；也不能单独实现 MCP |
| 外部输入模拟 | **退路**（只用于镜头和截图） | 不依赖注入，但造不出车道级数据，实现不了新道路能力 |
| 改存档 | 不采用 | 格式未知（LZ4 + 自定义容器），且做不到实时 |

### 2.3 UE4SS 的加载方式（需要用户拍板，见 §8 D1）

| 方式 | 安装目录变化 | 说明 |
|---|---|---|
| **A. 代理 DLL**（UE4SS 默认） | 在 `DSGame\Binaries\Win64\` 新增 `dwmapi.dll` 和 `ue4ss\` 目录；**不修改、不覆盖**任何原文件 | 最省事；删除这两项即可还原。EXE 本身导入了 `dwmapi.dll`，代理加载的前提成立（recon §2） |
| **B. 外部注入启动器** | 安装目录零新增 | 由 `tools\launch.ps1` 启动游戏后注入 UE4SS.dll；UE4SS 能否在注入模式下从非游戏目录读配置，需第 0 阶段验证；可能被杀软误报 |

两种方式都要配套 `tools\verify-install.ps1`：对安装目录原有文件做 SHA-256 清单比对，证明原文件一字节未变。

**UE4SS 版本现状**（2026-11-27 已上网核实）：
- [RE-UE4SS v4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0)（发布于 11 月 12 日，标记为 Latest）的发布说明写有 "Added support for UE Version 5.8"。同一版本把 UE4SS 的全部文件挪到可执行文件旁的 `ue4ss` 子目录，Win64 目录里只留代理 `dwmapi.dll`。它还新增了 `.jmap` 反射图导出器和"内存精确的 C++ SDK 头文件生成器"。
- [README](https://github.com/UE4SS-RE/RE-UE4SS) 写的支持范围是 "From 4.7 To 5.8"。但没有逐个构建的兼容表，所以 5.8.4 CL 58902052 能否直接加载，仍要 P0 验证。
- `experimental-latest` 预发布版列出了 #1501 的修复（UE 5.7+ 下 `UScriptStruct` 拷贝和 `DataTable:AddRow` 失败）。但页面上的发布日期是 12 月 29 日、没写年份，又写着"此后 main 上有 1004 个提交"，很可能早于 v4.0.0。**P0 先用 v4.0.0 正式版**，遇到具体问题再评估 experimental 版。
- 编译 C++ mod 的前提见 [创建 C++ mod 指南](https://docs.ue4ss.com/guides/creating-a-c++-mod.html)：要 "Make an Epic account and link it to your GitHub account"。

## 3. 道路功能设计

### 3.1 术语（统一用词，执行模型照用）

| 术语 | 含义 |
|---|---|
| 参考线（reference line） | 道路平面线形中线或游戏定义的基准线，里程 `station` 沿它计，单位 m |
| 车道段（lane section） | 一段里程区间内车道组成不变的横断面，对应 OpenDRIVE `<laneSection>` |
| 横断面模板（profile） | 一组有序车道规格：类型 + 宽度。游戏已有模板（`m_CrossSectionKey`），我们另有自定义模板 |
| 过渡段（transition） | 两个车道段之间宽度连续变化的区间，包括渐变段 |
| 直接分流（lane-drop diverge） | 分流前 N 条车道，在鼻端处分为主线 Nc 条和匝道 Ne 条，且 Nc + Ne = N，即"外侧车道直接变成匝道车道"。注意这和规范里"直接式 / 平行式减速车道"是两个维度，后者讲减速车道的几何形式，两者可以组合 |
| 车道缩减（lane drop） | 同一道路上车道数减少，被取消的车道经渐变段并入相邻车道 |

### 3.2 数据模型（`roadkit`，C++，与引擎无关）

```cpp
namespace roadkit {

enum class RoadClass  { Expressway, Class1, Class2, Class3, Class4, UrbanExpressway, UrbanArterial /* 先实现前两项，其余预留 */ };
enum class LaneType   { Driving, Auxiliary, Ramp, HardShoulder, SoftShoulder, Median, Curb };
enum class Side       { Left, Right };          // 相对行车方向
enum class TaperShape { Linear, SCurve };        // SCurve = 三次多项式平顺过渡（端点斜率为 0）
enum class ExitForm   { Direct, Parallel };      // 减速车道形式：直接式 / 平行式

struct LaneSpec      { std::string id; LaneType type; double width_m; };
struct CrossSection  { std::vector<LaneSpec> left, right; };          // 由参考线向外排序
struct LaneSection   { double s_start_m; double s_end_m; CrossSection xs; };

struct WidthPoly     { double s0_m; double a, b, c, d; };              // w(ds) = a + b·ds + c·ds² + d·ds³（OpenDRIVE 同构）
struct LaneLink      { std::string from_lane, to_lane; };              // 跨段连接

struct LaneDropSpec {                 // 车道缩减
  double s_start_m;                   // 渐变起点
  std::string dropped_lane_id;        // 被取消的车道；默认最外侧行车道
  TaperShape shape = TaperShape::Linear;
  std::optional<double> taper_length_m;  // 缺省时按规范表最小值取整到 5 m
};

struct DivergeSpec {                  // 直接分流
  double s_nose_m;                    // 分流鼻端里程
  int n_before, n_main_after, n_ramp; // 例：3, 2, 1
  Side side = Side::Right;
  ExitForm exit_form = ExitForm::Direct;
  double ramp_design_speed_kmh;
  std::vector<Vec3> ramp_control_points;  // 匝道平面控制点（世界坐标，m）
};

struct Violation { std::string rule_id, clause, message; double limit, actual; };

struct RoadPlan {                      // roadkit 的输出，交给 NativeAdapter 翻译
  std::vector<LaneSection> sections;
  std::vector<WidthPoly>   width_polys;   // 每条变宽车道一组
  std::vector<LaneLink>    links;
  std::vector<Violation>   violations;    // 非空即拒绝提交
};

RoadPlan plan_lane_drop(const RoadContext&, const LaneDropSpec&, const Standards&);
RoadPlan plan_diverge  (const RoadContext&, const DivergeSpec&,  const Standards&);
std::vector<Violation> validate(const RoadContext&, const RoadPlan&, const Standards&);
std::string to_opendrive_lanes(const RoadPlan&);   // 便于调试和与游戏 OpenDRIVE 导出对照
}
```

`RoadContext` 包含道路等级、设计速度、参考线长度和已有车道段，由 NativeAdapter 从游戏读出，测试时手工构造。

### 3.3 直接分流（3 → 2 + 1）

**几何构成**（右侧出口，`exit_form = Direct`）：

```
  里程 →        s_taper_start           s_nose
  ───────────────────┬──────────────────────┬──────────────────────── 主线 2 车道
  车道1 ─────────────┼──────────────────────┼────────────────────────
  车道2 ─────────────┼──────────────────────┼────────────────────────
  车道3 ─────────────╲ 外侧车道沿渐变线偏出   ╲ 鼻端 ── 匝道 1 车道 ─────
                      ╲─────────────────────────────────────────╲
                       |←  分流渐变段 L_t  →|
```

1. 鼻端前主线仍是 3 条车道；在 `[s_nose − L_t, s_nose]` 区间，车道 3 的外边线按渐变线偏离主线，内边线逐渐与主线行车道边线分离，形成分流三角区。
2. 鼻端之后，主线车道段变成 2 车道（加路肩），车道 3 通过 `LaneLink` 接到匝道道路的车道 1。
3. `Parallel` 形式则是在渐变段之后另加一段等宽的平行减速车道，再到鼻端。这适用于"3 + 辅助车道 → 3 + 1"一类场景，本期一起支持，参数不同而已。

**规范校验**（条文号和数值以 `standards` 表为准，下列只给规则含义）：

| 规则 ID | 含义 | 3→2+1 的结果 |
|---|---|---|
| `LB-DIV-1` 车道平衡 | 分流前车道数 N 应满足 `N ≥ Nc + Ne − 1` | 3 ≥ 2 + 1 − 1 = 2，满足 |
| `LB-DIV-2` 车道平衡（上限） | `N ≤ Nc + Ne`，即不能凭空丢车道 | 3 ≤ 3，满足 |
| `BL-CONT` 基本车道数连续 | 主线基本车道数在分流处不宜减少；若减少，被减的车道应被视为辅助车道或满足规范规定的条件 | 需要按道路等级判断：在高速公路上，若 3 是基本车道数，则要么报违规，要么要求把车道 3 标成辅助车道（自动转换并给出提示）。**具体条件待 WP1 从规范原文核实** |
| `EXIT-TAPER` 出口渐变段 | 分流渐变段长度或渐变率不小于规范表值（按主线设计速度、出口形式） | 查表 |
| `EXIT-DECEL` 减速车道 | Parallel 形式时减速车道长度不小于表值 | 查表 |
| `RAMP-SPEED` 匝道设计速度 | 匝道设计速度与主线等级相容；匝道平曲线最小半径等由游戏原生线形约束和规范表共同校验 | 查表 |
| `NOSE-OFFSET` 鼻端偏置 | 分流鼻端偏置值、楔形端圆角半径 | 查表 |

> 我在内部评估中曾怀疑"3→2+1 不满足车道平衡"，按上式复核后结论相反：它满足车道平衡，真正要核对的是**基本车道数连续**（`BL-CONT`）。这是本方案最需要规范原文确认的点。

**映射到游戏**：按 §6 的 G2 决策点三选一。
- **S1 原生匝道复用（首选）**：把车道 3 的分离用游戏的 `ARoadRampObject` / `StaticGenerateRamp` 表达，用 `GradientInitWid`、`OutGradientLen` 等原生渐变参数设置渐变段，再把主线在鼻端处的横断面切换到 2 车道模板。
- **S2 原生 OpenDRIVE 车道段**：游戏内嵌 esmini `roadmanager`（§1），道路数据本身很可能就是 OpenDRIVE 的 laneSection 加宽度多项式。若 P0 证实 `CloRoad` 能保存多个 laneSection，就把 `RoadPlan.sections`、`width_polys` 直接写入原生数据，再触发原生的网格、标线重建和 `RequestRebuildNavGraph`。匝道作为新道路，用 OpenDRIVE direct junction 或 `JunctionGateway` 连接。
  - **持久化退路**：如果原生没有能落盘的分段字段，就把"变断面元数据"写进存档旁的伴生文件 `<存档名>.dsext.json`，按 `m_UniqueRoadID` 关联，挂在 `OnSaveGamePreBP` 和读档完成事件上读写。**不改 `.dsarchive` 二进制格式**，卸载 mod 后原版仍能打开存档（只是变断面退化为原生模板）。是否接受这种方式，见 §8 D10。
- **S3 交叉口拓扑拼接（退路）**：主线 A（3 车道）在鼻端断开，接主线 B（2 车道）和匝道 C（1 车道）。用 `AddJunctionManualIntent`、`LaneLinkIntent` + `CommitJunctionPlan` 写明车道级连接：A1→B1，A2→B2，A3→C1。渐变由交叉口几何生成。

P0 还要确认 `SeparateRoad` / `CloRoad_SeparateManager` 的真实语义：它是"整体式双幅路拆成分离式"，还是"同向车道分叉"。如果是后者，它可能就是现成的直接分流入口。

### 3.4 横断面编辑与车道缩减（3 → 2）

```
  ─────────────────────────────────────────────────────────── 车道1
  ─────────────────────────────────────────────────────────── 车道2
  ──────────────╲                                              车道3（被取消）
                 ╲________________________________________
  |← 3 车道段 →|←── 渐变段 L_t（车道3宽度 3.75→0）──→|← 2 车道段 →
```

1. 玩家或 AI 选定道路和起点里程，选择"减少一条车道"或直接编辑目标横断面（例如从 `D6` 模板换到 `D4`）。
2. `roadkit::plan_lane_drop` 生成三段：原横断面段、渐变段、新横断面段。被取消车道的宽度函数从全宽过渡到 0。`Linear` 是规范常用的直线渐变；`SCurve` 在 Linear 合规的前提下让线形更顺，端点斜率为 0。
3. 校验规则：
   - `LD-TAPER`：渐变率或渐变长度满足规范最小值。
   - `LD-POS`：缩减位置与上下游出入口、交叉口和平曲线小半径段的最小间距。
   - `LD-SIDE`：从哪一侧取消车道。默认取消外侧（右侧）行车道，依据待 WP1 核实。
   - `LD-SIGHT`：渐变起点前的识别视距。
   - `LD-MARK`：标线和预告的设置按 GB 5768.3，本期只校验位置，不生成标志牌。
4. 也支持增加车道（2 → 3），规则对称（`LA-TAPER`）。
5. **横断面编辑器**：先做一个 MCP 能力（`road.set_cross_section`），游戏内 UI 放在可选交付 WP9。编辑粒度包括车道增删、类型、宽度，宽度要满足规范表中按设计速度的车道宽度。

### 3.5 一致性要求（所有道路写操作必须满足）

1. **走原生提交**：只用游戏自己的建造和提交入口，不直接写网格组件，也不直接改交通数据。
2. **写前自动存档**：每次写操作前调用原生保存，生成 `Manual_AlignmentBridge_<时间>`；如果原生不支持命名保存，就记录最近存档。
3. **可撤销**：优先接入原生撤销（输入资产 `IA_Road_Undo` 背后的历史栈）。原生栈不能插入自定义项时，bridge 自己记录"创建了哪些对象"，作为一个事务整体回滚；`edit_undo` 只撤销 bridge 的事务。
4. **交通连通**：提交后触发 `RequestRebuildNavGraph`，再用 `Traffic.DumpRoadLanes`、`Traffic.DumpXodrNetwork`（会报告 junction laneLink 缺口）、`Traffic.DumpStuck` 或等价的反射入口，确认新车道已被交通拓扑收录、没有断链，也没有车辆卡死。
5. **存档重载**：保存、重载后 `road.get` 的结果与提交时相等（车道数、宽度、连接）。

## 4. 规范数据（`standards/cn-road-standards.json`）

```jsonc
{
  "schema_version": 1,
  "sources": [
    { "id": "JTG-D20-2017", "title": "公路路线设计规范", "edition": "2017" },
    { "id": "JTG-T-D21-2014", "title": "公路立体交叉设计细则", "edition": "2014" },
    { "id": "GB-5768.3", "title": "道路交通标志和标线 第3部分：道路交通标线", "edition": "待核实" }
  ],
  "rules": [
    {
      "id": "LANE-WIDTH",
      "source": "JTG-D20-2017", "clause": "待核实",
      "applies": { "road_class": ["Expressway","Class1"], "design_speed_kmh": [120,100,80] },
      "value": { "min_lane_width_m": 3.75 },
      "verified": false,
      "note": "执行方须从规范原文抄录条文号与数值，并把 verified 改为 true"
    }
  ]
}
```

规则：

- 每条规则必须有 `source`、`clause` 和 `verified`。`verified: false` 的规则照样参与校验，但违规信息里要带"条文待核实"，验收报告里列出全部未核实条目。
- 与游戏 `DT_RoadDesignStandard` 冲突时，**取更严者**，并在 `roadkit` 的违规信息里注明两边的值。
- 本期覆盖范围：高速公路和一级公路（JTG）。城市道路（CJJ 37 等）是否纳入，待用户决定（§8 D2）。
- 规范原文要靠用户提供或执行方在网上查到权威来源。**不得凭记忆填数值。**

## 5. MCP 接口设计

### 5.1 进程与传输

- `alignment-mcp`：Node 20+ / TypeScript，使用官方 MCP TypeScript SDK，通过 stdio 对接 AI 客户端。
- 管道：`\\.\pipe\alignment-bridge-v1`。**ACL 只允许当前登录用户**；同一时间只接受 1 个客户端。
- 协议：JSON-RPC 2.0，按行分隔（NDJSON），单条消息不超过 4 MiB。连接建立后先做握手 `bridge.hello`，交换 `protocol_version`、`bridge_version`、`game_build`（`5.8.4-58902052`）、`capabilities[]`。
- 线程：管道收发在工作线程；所有涉及 UObject 的操作投递到**游戏线程**执行。具体机制（UE4SS 提供的游戏线程执行接口，或挂钩引擎 tick 后在回调里取队列）由 P0 确认。每条命令带超时，默认 5 s，建路 30 s。
- 开关：bridge 读取 `ue4ss\Mods\AlignmentBridge\config.json`。`enabled` 默认 `true`；`allow_write` 默认 **`false`**，写道路要用户显式打开；`log_level` 控制日志级别。
- 版本保护：`game_build` 与 bridge 编译时登记的版本不符时，只开放只读和镜头命令，写命令返回 `E_VERSION_MISMATCH`。

### 5.2 坐标与单位

- 对外一律用**米、度、秒**。世界坐标沿用 UE 轴向（X 前、Y 右、Z 上，左手系），在协议里声明为 `UE_LEFT_HANDED_Z_UP_METERS`。
- **换算只在一处**：UE（左手系，cm）与 OpenDRIVE（右手系，m）之间的换算，全部收口到 `roadkit\coords.hpp`，并用往返测试锁定，防止道路左右镜像、航向反向或尺度差 100 倍。bridge 和 MCP server 都不自己做换算。
- 道路上的位置用 `{road_id, station_m, offset_m}` 表示，`offset_m` 向右为正。
- 角度：`yaw` 是绕 Z 轴的转角，`pitch` 向下为负，与 UE 一致。

### 5.3 工具清单

| Tool | 参数（要点） | 返回 | 写操作 |
|---|---|---|---|
| `game_status` | — | 版本、当前关卡、模式、bridge 能力、`allow_write` | 否 |
| `camera_get` | — | `location`、`yaw`、`pitch`、`arm_length_m`、`fov` | 否 |
| `camera_set` | 上述字段任选 | 实际生效值（被游戏限幅后的） | 否 |
| `camera_move` | `dx_m`、`dy_m`、`dz_m`、`frame: "world"\|"view"` | 新位姿 | 否 |
| `camera_orbit` | `dyaw_deg`、`dpitch_deg` | 新位姿 | 否 |
| `camera_zoom` | `arm_length_m` 或 `factor` | 新位姿 | 否 |
| `camera_focus` | `point` 或 `{road_id, station_m}`，`arm_length_m?` | 新位姿 | 否 |
| `view_screenshot` | `width?`、`height?`、`hide_ui?` | 本地 PNG 路径 + MCP image 内容 | 否 |
| `road_list` | `bbox?`、`limit?` | 道路摘要：id、等级、设计速度、长度、车道数范围 | 否 |
| `road_get` | `road_id` | 线形摘要、车道段、宽度函数、连接 | 否 |
| `standards_get` | `road_class`、`design_speed_kmh` | 适用规则和值（含 verified 标志） | 否 |
| `cross_section_templates` | — | 游戏原生横断面模板列表（key、车道组成、总宽） | 否 |
| `terrain_sample` | `points[]`（x、y，单位 m） | 每点地面高程 z | 否 |
| `traffic_verify` | `road_ids?` | 车道断链、junction laneLink 缺口、卡死车辆数（来自原生交通诊断） | 否 |
| `road_validate` | 同 `road_create`、`road_diverge`、`road_lane_drop` 的参数 | `violations[]`（只算不写） | 否 |
| `road_create` | `control_points[]`、`road_class`、`design_speed_kmh`、`cross_section`（模板 key 或自定义）、`dry_run?` | `road_id` 或 violations | **是** |
| `road_diverge` | `road_id` + `DivergeSpec` 字段、`dry_run?` | 主线和匝道的 id、violations | **是** |
| `road_lane_drop` | `road_id` + `LaneDropSpec` 字段、`dry_run?` | violations 或新车道段 | **是** |
| `road_set_cross_section` | `road_id`、`s_start_m`、`s_end_m?`、`cross_section`、`transition` | 同上 | **是** |
| `road_delete` | `road_id` | ok | **是** |
| `edit_undo` | — | 撤销的操作摘要 | **是** |
| `game_save` | `name?` | 存档名 | **是** |

- 所有写工具都支持 `dry_run: true`：只做 `roadkit` 规划和校验，返回将要生成的车道段和违规列表，不提交。
- MCP tool 描述里写清"写操作需要 `allow_write`"，便于 AI 先检查 `game_status`。

### 5.4 错误模型

```json
{ "code": "E_STANDARD_VIOLATION",
  "message": "车道缩减渐变段长度不足",
  "data": { "violations": [ { "rule_id": "LD-TAPER", "clause": "JTG …", "limit": 0, "actual": 0, "verified": false } ] } }
```

错误码：`E_NOT_CONNECTED`、`E_VERSION_MISMATCH`、`E_WRITE_DISABLED`、`E_BAD_PARAMS`、`E_NOT_FOUND`、`E_STANDARD_VIOLATION`、`E_NATIVE_REJECTED`（游戏原生校验失败，`data.native_message` 带原文）、`E_TIMEOUT`、`E_GAME_STATE`（例如当前不在建造关卡）、`E_INTERNAL`。

## 6. 决策点与退路

| 决策点 | 时机 | 判据 | 结果 |
|---|---|---|---|
| **G0** | 第 0 阶段之前 | 用户同意启动游戏，并选定 UE4SS 加载方式（§2.3） | 不同意时，只做不依赖游戏的 WP1–WP3 |
| **G1** | 探针完成 | UE4SS 能加载；能枚举 `/Script/DSGame` 的 UClass/UFunction；能在游戏线程调用一个只读 UFunction 并拿到正确结果 | 通过：按 §8 D7 的构建条件走路线 A 或 B。UE4SS 补签名后仍加载不了：评估路线 C，同时 MCP 降级为"外部输入模拟 + 截图"，只做镜头和截图；道路功能暂停，并建议联系开发者获取官方 mod 接口 |
| **G2** | 探针完成 | 玩家手动建一条匝道、改一次横断面时，ProcessEvent 跟踪到的调用链和参数结构 | 选 S1、S2 或 S3（§3.3）。判据依次是：能否用反射完成整个提交链；提交后交通拓扑是否收录；存档重载后是否保持 |
| **G3** | WP6 完成 | `road_create` 的原生提交在 5 个场景下都满足 §3.5 | 不满足时，先修 NativeAdapter，不进入 WP7 |

## 7. 风险

| 风险 | 影响 | 应对 |
|---|---|---|
| UE4SS 不支持 5.8.4 Shipping，或需要自定义特征码 | 主路线失效 | G1 判定；探针包里预留"补特征码"的子任务；退路见 G1 |
| 建路入口依赖 UI 状态（工具模式、预览 Actor），直接调用导致半初始化或崩溃 | 写操作不稳定 | P0 记录玩家操作的完整调用链，NativeAdapter 照链重放；写前自动存档 |
| 关键逻辑在非反射 C++ 里 | 只能靠特征码调用，游戏更新就失效 | 优先选择全反射的 S 策略；特征码集中在一个文件里，带版本表 |
| Steam 更新 Demo | 版本不符 | 版本保护（§5.1），更新后重跑探针脚本 |
| 规范数值录入错误 | 违反"严格按国标" | 每条带条文号和 `verified`；WP1 由人复核 |
| AI 批量写入造成性能问题或存档损坏 | 用户存档受损 | `allow_write` 默认关闭；写前存档；每秒写命令限流（默认 2 条） |
| 杀软误报（注入方式 B） | 用户困扰 | 默认用方式 A |

## 8. 需要用户拍板

| # | 事项 | 建议 |
|---|---|---|
| D1 | UE4SS 加载方式：A 代理 DLL（向 Win64 目录新增 `dwmapi.dll` 和 `ue4ss\`，原文件不动），还是 B 外部注入（安装目录零新增） | A，配完整性校验和一键卸载 |
| D2 | 规范覆盖范围：只做公路（JTG，高速和一级），还是也做城市道路（CJJ） | 先做 JTG，CJJ 留到二期 |
| D3 | 规范原文：能否提供 JTG D20-2017、JTG/T D21-2014、GB 5768.3 的原文（PDF）给执行模型核对 | 提供；否则相关规则一律 `verified: false` |
| D4 | 3→2+1 的车道 3 在主线上原本是基本车道时（违反 `BL-CONT`）：拒绝生成，还是自动把车道 3 改标为辅助车道后生成并提示 | 自动改标并提示：更符合"按规范生成" |
| D5 | MCP 写操作是否另外要求人工确认（例如每次写都弹出游戏内确认） | 不弹窗；靠 `allow_write` 开关 + 写前自动存档 |
| D6 | 第 0 阶段需要启动游戏并安装 UE4SS，是否同意；由谁操作（你手动，还是授权 Claude 用 computer use） | 你手动操作，按 DELIVERABLES 的 P0 步骤执行 |
| D7 | 构建环境：本机是否有 MSVC ≥ 14.43（VS ≥ 17.13）、Rust ≥ 1.73、CMake ≥ 3.22，GitHub 账号是否已关联 Epic 账号 | 都具备就走路线 A；缺 Epic 关联就走路线 B |
| D8 | 规范里"宜"（should）级的条款，例如出入口最小净距、竖曲线顶部避让，在 Demo 地图尺度下可能建不出来时：也硬性拒绝，还是降为警告？"应"（shall）级一律硬性拒绝 | 按你"严格按照国标"的要求，默认两级都拒绝；是否允许把"宜"级改成警告，由你决定 |
| D9 | 直接分流首期范围：只做右侧外侧车道 N → (N−1) + 1（重点 3→2+1），还是同时做左侧分流和多车道分流（如 4→2+2） | 首期只做右侧 N → (N−1) + 1 |
| D10 | 原生字段存不下按里程分段的横断面时，是否接受伴生文件 `<存档名>.dsext.json`（不改原版存档格式） | 接受 |

## 附：本方案的形成过程

- 依据：`recon/REPORT.md`（foreman run `20261127-222354-ou03`，gpt-6.2-sol 执行，Claude 抽查 8 处原始字节偏移，全部一致）。
- 多模型讨论（foreman plan `20261127-223919-1j3z`，complex 级）**只完成了一部分**：两个 Codex 席（gpt-6.2-sol、gpt-6.2-astra）因 API key 认证失败（401），没有产出；Gemini 席（gemini-4-neon）给出了完整方案。v1 初稿由 Claude 独立写成，之后逐条核实了 Gemini 的观点：引用的游戏字串在 `recon\strings_*.txt` 里查原文，UE4SS 的说法打开官方发布页核对，核实通过的整合进本版。逐条去留见 [decisions/discuss-design-1127.md](decisions/discuss-design-1127.md)。
- 由于缺少 GPT 系的独立意见，**建议在执行 P0 之前**，用 foreman 的 review（`--target claims`）对本文 §2、§3 和 §6 做一次审查。
