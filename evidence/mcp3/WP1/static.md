# WP1 第 9 项与 D9 静态核验

2026-11-28，Steam 构建 `7ead11e2`。**第 9 项：现有证据不支持用求解器开关替代前台建路，也不支持从两个约束结构体开放原生评估。D9：需要修订计划 §2 的分支判断。** 游戏把“匝道的长度不够”登记为查找名，其中文显示文本是“匝道长度不足”。三个长度检查点共用这条提示。旧回执确认匝道和连接已生效，无法据显示文本确定当次执行了哪一个检查点。[WP1 与 D9 原条目](../../../docs/phase3/MCP-PLAN-v2.0.md) · [同构建短匝道回执](../../mcp/WP4/run-9ppre9/receipts.jsonl)

## 第 9 项 · 约束结果与规则表

从类型名反查到 EXE 的反射注册函数，再查注册函数、结构描述和类型缓存的直接引用。地址均为 RVA。表中的指针槽给出的是指针所在地址。

| 对象 | 类型名与交叉引用 | 注册与缓存 |
|---|---|---|
| `FRouteConstraintCheckResult` | 窄字符串 `0x98e45e0` 由描述表槽 `0xae2d288` 指向。宽字符串 `0x98e46c0` 由指令 `0x552371d` 和表槽 `0x98e47d0` 引用。 | 注册函数 `0x5523700`，描述 `0xae2d270`，缓存 `0xb278a20/28`。注册函数取自身地址，并出现在表槽 `0x98e47c0`。 |
| `FRouteConstraintProfileRow` | 窄字符串 `0x98df7d0` 由描述表槽 `0xae2d218` 指向。宽字符串 `0x98dfb48` 由指令 `0x55233ed` 和表槽 `0x98e4780` 引用。 | 注册函数 `0x55233d0`，描述 `0xae2d200`，缓存 `0xb278810/18`。注册函数取自身地址，并出现在表槽 `0x98e4770`。 |

两个注册函数分别在 `0x5523756`、`0x5523426` 调用同一结构构造例程 `0x1660c80`。这四个缓存地址的直接代码引用都落在各自注册函数内。按类型全名和 ScriptStruct 对象地址复查 ObjectDump，第 127059–127068 行是结果类型及其字段，第 127019–127051 行是表行及其字段。未找到引用任一类型的反射操作参数、返回值或外部属性。先前活动关卡的表排查也没有定位到使用该行型的 DataTable。ObjectDump（见下表） · 结构布局（见下表） · [既有表排查](../../../probe/REPORT.md)

**G2 结论：原生评估入口未证实。** `Severity`、`RuleId`、`Message` 等字段和 `Assist = 1` 的枚举定义可核实，哪种操作会产出 `Assist` 仍未知。此次查的是此 EXE 的直接引用和一份已加载对象快照。间接反射、未加载蓝图以及内联后仅按字段偏移访问的代码仍可能使用这些类型。原生枚举（见下表）

## 第 9 项 · Alignment Lab 与 D7

| 对象 | 原生默认值与用途 | EXE / dump 证据 |
|---|---|---|
| `AAlignmentLabActor` | 原生构造时 `bLabActive = true`，`RoadCrossSectionKey = CL4_2L_7.5m`，`LabDualRoadId = 90001`。有独立的路线、编辑工具和道路生成入口，例如 `AddNewMainlineRoute`、`SetToolPolyline`、`GenerateRealRoad`。 | 构造 `0x564a0c0`，`0x564a0f2` 写 `[this+0x2b0]=1`，`0x564a100` 取模板名，`0x564a10d` 写道路 ID。`GenerateRealRoad` 的反射包装在 `0x551225e` 调用 `0x567c070`。ObjectDump 第 149852 行记录的是类默认对象；按该原生类名只找到这个实例条目，不能据此认定关卡中已启用 Lab。 |
| `ARoadBuildingActor` | 原生构造时 `bUseAlignmentLabSolver = false`。编辑器有自己的 `UAlignmentLabRoadEditComponent`。有效开关为成员为真或控制台变量 `ds.Road.UseAlignmentLab` 非零，后者注册默认值为 0。 | `0x57b2222` 写 `[this+0xd98]=0`；`0x57b2fa1` 取子对象名 `AlignmentLabEdit`，`0x57b2fd8` 定位成员 `+0xd90`。控制台变量名在 `0x9950b80`，帮助文本在 `0x9950ad0`，注册处 `0x120498b–0x12049ad`。有效值读取 `0x57eb7ee–0x57eb81b`。 |
| `SetUseAlignmentLabSolver(bool bEnable)` | 写编辑器开关。有效值为真时即可返回；关闭时还会按当前组件状态处理编辑数据。求解器选择出现在几何编辑和接续路径。 | 包装 `0x5560a51` 调到 `0x57fe980`，`0x57fe9a0` 写布尔值，`0x57fe9ae` 重读有效值，`0x57fe9b8` 为真跳到退出处。沿 `EditGeo_Started` 可见有效值检查 `0x57da296`；沿 `ConsecutiveGeo` 可见 `0x57cc69f`、`0x57cdc34`，随后访问编辑组件。 |

**前台输入与精度。** 原生点击处理在 `0x57ed625` 调 `TryValidHit`；通过命中检查后，建路分支在 `0x57ed7fc` 调 `CreateGeo(true)`。首点分支 `0x582b579 → 0x582b680` 在 `0x582b7d1/0x582b7df` 从编辑器 `m_Hit` 内读取三个坐标分量，在 `0x582c1bb–0x582c1d4` 设置 `bFirst_Click` 并写入 `m_CreateParams.Point_First`。setter 只接收布尔参数，已查首点路径仍消费命中数据。开启开关本身不能给这条路径提供世界坐标。上述默认值取自原生构造和注册，关卡实例或运行时覆盖值未知。命中和首点字段（见下表） · [点击分派指令](../../mcp/WP6/showtip-witnesses.tsv)

在同一构建上，既有 `run-xpUMyU` 第 37 行记载直接调用后的结果为 `matching_preview:false`、`submitted:false`、`messages:[]`。D7 的 `run-9ppre9` 第 18、20 行给出首点请求 `(140, −160)`、读回 `(140.884662, −161.016713)`，平面偏差 **1.348 m**，末点为 **0.160 m**。两份记录都没有同组坐标下切换求解器的对照值。**无前台点击建路、减少端点偏差均未证实**，当前不能把该开关作为 D7 修复。[直接调用回执](../../mcp/WP7/run-xpUMyU/receipts.jsonl) · [调用方式记录](../../mcp/WP6/REPORT.md) · [坐标读回](../../mcp/WP4/run-9ppre9/receipts.jsonl)

## D9 · 匝道长度提示的来源与阶段

**同一条本地化记录。** `0x46f0395–0x46f03af` 以命名空间 `FDSLanguageModule`、键 `Ramp_002`、中文源文本“匝道长度不足”构造显示文本。紧接着 `0x46f03b4–0x46f03d3` 以 UTF-8 字面量“匝道的长度不够”构造查找名，并与刚生成的文本一并登记。提示路径调用 `0x46f1830` 查文本；该函数的初始化路径在 `0x46f198f` 调用含上述登记代码的例程，随后按传入名查表。用两种编码搜索整个 EXE 并回查指令，前一句显示文案的直接引用落在登记处，后一查找名另有下列三个生成路径引用。

| `UpdataRoadRamp` 内可达的检查 | 长度不足时的查找名引用 → 显示调用（RVA） |
|---|---|
| 先检查子路长度标量。有效道路查找之后，`0x58cf933–0x58cf948` 比较子路 `[rax+0x30]` 与 `m_ConnetData.SubStopLaneLenth + 10.0`。子路值较小时进入提示路径。 | `0x58cf94a → 0x58d06df` 查文本 → `0x58d06ef` 调 `ShowTip`，随后返回 false。 |
| 后续分支，`m_bIsLeftInOut` 为真。`0x58d053c → 0x589b9b0`，再由 `0x589ba6f` 进入 `0x58ae940`。 | `0x58aea0c/10` 比较并分支，`0x58aea12 → 0x58aea2d → 0x58aea3d`。 |
| 后续分支，`m_bIsLeftInOut` 为假且前置计算成功。`0x58d0591` 进入 `0x58af050`。 | `0x58af10c/110` 比较并分支，`0x58af112 → 0x58af133 → 0x58af143`。 |

后两处都将站距差 `[rax+0x30] − [rax+0x28]` 与 `[rdi+0x538] + [rdi+0x710] + 10.0` 作比较。长度不足时都查同一个名并调同一个 `ShowTip`，三个调用点的时长参数均来自 `0x883bb3c`（float 2.5）。`+0x538` 可由 `m_ConnetData + SubStopLaneLenth` 对上反射布局；`+0x710` 的字段名未确认。这些比较仅用于辨认原生分支。连接和匝道对象字段（见下表）

**可确证的阶段是提交进入应用后的匝道对象生成。** `SubmitDualRoads` 在 `0x5805638` 调应用例程，经 `0x57dcbdb` 进入匝道处理，在 `0x580813f` 调 `StaticGenerateRamp`。已有对象和新对象路径分别在 `0x58cd9f0/0x58cdb49` 调 `UpdataRoadRamp`（`0x58cf7f0`）。在这个提交调用点，生成调用返回后直接继续循环，未按其布尔返回值回滚整笔建路。更新函数本身也有独立的原生反射入口（`0x5561985` 调同一函数）。因此能证明提交中的生成路径可发出该提示；不能由文本或时长反推出某一次的调用栈。[旧 WP6 调用链](../../mcp/WP6/showtip-reachability.md) · [已复核的指令账本](../../mcp/WP6/showtip-witnesses.tsv)

**历史样本的归属。** `run-9ppre9` 第 22 行在主线 0 右侧 160 m 请求分流，端点 `(113, 15)`，成功回执记录 `source=show_tip`、原文“匝道长度不足”、时长 2.5。第 24 行读回匝道 1，长 30.074250876776 m；第 25 行读回主线 0 连至匝道 1，里程 159.31407449651 m。操作已生效。旧回执未分段记录预览、提交和同步，也没有调用点、同次 `DSTools:Warning/Error` 的 `Message/Type` 或原生等级。历史样本的精确分支与阶段仍未知，`native_severity: null`。D9 应按共用本地化文本记录；WP1 第 4 项的实时钩子验收仍需独立证据。[历史回执，第 22、24、25 行](../../mcp/WP4/run-9ppre9/receipts.jsonl) · [同次截图](../../mcp/WP4/run-9ppre9/img_short_ramp_warning.jpg)

## 离线复核

- 游戏文件为 `F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo/DSGame/Binaries/Win64/DSGame-Win64-Shipping.exe`。SHA-256 为 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`。REA `open_binary` 识别为 x86-64 PE。`inspect_pe_resources` 的制品身份证据 ID 为 `ev_fb9e314d785596def1b3257c0930157f06b94b76bd2eac63d0cb914867663e92`。指令使用工作区 GNU objdump 直接读取磁盘文件。
- PE 首选基址为 `0x140000000`。对本文所有代码和字符串锚点，静态 VA 为该基址加 RVA，文件偏移为 RVA 减 `0xa00`。例如在文件偏移 `0x94482e0/0x94482f0/0x9448308` 依次读取 UTF-16LE 显示文本、UTF-16LE 本地化键和 UTF-8 查找名。在 `0x46ef995` 反汇编登记调用，在 `0x58cef4a/0x58ae012/0x58ae712` 可复查三个指向同一查找名的 RIP 相对 LEA。直接引用搜索覆盖 PE 的 `.text` 节，候选位移逐处对照指令；数据引用按文件内首选 VA 的 64 位小端指针搜索。WP6 原账本 **101 行**的文件偏移、字节及标为直接 call 的目标已逐行复核。
- UFunction 包装地址用未挂钩 JMap 的 `func − image_base_address`（该次转储基址 `0x7ff623b20000`）还原为 RVA。JMap SHA-256 为 `e4b0b2a7744aada9c11acc86a8ac4a4cd0d0d89cdb40ffe672fd1fdb633ca3a4`，ObjectDump 为 `beeb202f76878aff278effba0a0164c3a6dc6e5924181361be55c09ff50095f8`，短匝道回执为 `e50f46d04ce097c18963d1098f6266c75f9c740f0af6da87b735b681eb38d741`。本次核验仅读取文件，无新建测试存档。未挂钩 JMap（见下表）

下列开发机原始转储由路径与 SHA-256 标识。仓库保留上面的逐项观测与行号。

| 本地路径（相对项目根目录） | SHA-256 |
|---|---|
| `probe/dumps/7ead11e2/UE4SS_ObjectDump.txt` | `beeb202f76878aff278effba0a0164c3a6dc6e5924181361be55c09ff50095f8` |
| `probe/dumps/7ead11e2/DSGame.hpp` | `78eed97c7cdc792b46b03f4d90129717fdba9e4b51fd889104722c9a31a4c400` |
| `probe/dumps/7ead11e2/DSGame_enums.hpp` | `92fd2eb54b8194f57cb23730c40c6ea1fb028a7cc47a5a839622e1ee9d6516fe` |
| `probe/dumps/7ead11e2/unhooked/DSGame-5.8.4-58902052+++UE5+Release-5.8-30afe5ff.jmap` | `e4b0b2a7744aada9c11acc86a8ac4a4cd0d0d89cdb40ffe672fd1fdb633ca3a4` |
