# 议题：《ALIGNMENT》Demo 道路功能扩展与 AI 控制接口的技术路线与分阶段交付

## 背景
《ALIGNMENT》Demo 是一款 UE5 道路建设游戏（Steam 版，安装在 `F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo`，玩家没有源码）。本项目要在**不破坏游戏本体内容和美术资源**的前提下补两块功能，产出一份设计方案和分阶段交付目标，之后交给别的执行模型实现：

1. **道路功能**
   - **直接分流**：一条 3 车道道路直接分出 2 车道主线和 1 车道连接匝道（车道数守恒，不额外加辅助车道的那种分流）。
   - **横断面编辑与车道缩减**：例如 3 车道道路需要减为 2 车道时，玩家能编辑横断面，游戏用合理的渐变线形引导车流合流。
2. **AI 控制接口（MCP）**：一个 MCP server，让 AI 能通过程序操作这个游戏：调整视角、移动镜头、直接生成道路等。

## 约束（已定，不讨论）
- 不改、不删游戏安装目录里的原文件和美术资源；新增内容以可移除的附加形式存在（比如 mod 目录、外部进程、附加 pak）。
- 道路生成严格遵守中国道路国标的规范和限制。适用哪些规范（例如 JTG D20《公路路线设计规范》、JTG/T D21《公路立体交叉设计细则》、城市道路的 CJJ 系列），作为问题之一由你提出并说明依据；引用的条文和数值要附出处，查不到原文的标"待核实"。
- 未经用户在会话中允许，不用 computer use 接管用户电脑。启动游戏做运行时验证需要先征得用户同意，可以作为设计里的一个阶段提出。
- 实现由其他执行模型（Codex 等）完成，所以方案要能拆成边界清楚、可独立验收的交付包。

## 已知事实
完整证据见项目里的 `recon/REPORT.md`，原始摘录在 `recon/strings_road.txt`、`recon/strings_camera.txt`、`recon/package_index.txt`、`recon/evidence.txt`。要点如下（偏移指游戏 EXE `DSGame\Binaries\Win64\DSGame-Win64-Shipping.exe` 的文件偏移，已经抽查核实过）：
- **引擎与打包**：UE 5.8.4（CL 58902052），Win64 Shipping。资源用 Pak v12 + IoStore TOC v8，未加密，未签名，没有 PDB 文件。游戏 C++ 都在 Shipping EXE 里，另有 `dll.dll`，导出 `CClothoid::Build` 和三角剖分函数。
- **模组痕迹**：没有 UE4SS、代理 DLL 或 `~mods`。EXE 导入了 `dwmapi.dll`、`XINPUT1_4.dll`（延迟导入）。有 Python 插件描述符，但 Shipping 版是否启用未知。EXE 里有 `ConsoleClass`、`ConsoleKeys`，以及 `Traffic.DumpJunctionTopology`、`Traffic.RebuildJunctionTopology`、`Traffic.ExportJunctionTopology` 三个控制台命令字串，运行时是否可用未知。
- **道路系统**（均为 EXE 字串或 TOC 资产名，签名、调用关系和是否反射都未确认）：
  - 建造：`ARoadBuildingActor`、`GenerateRoad`、`RoadBuilding_CreateParams`、`UCloRoadLib`、`ARoadGeoEditActor`、`BP_RoadBuidling`、`BP_CloRoad`。
  - 线形：`CloRoadGeometry`、`ERoadGeometryType::{ParamPoly3, OpenDrive, LineElementMethod}`、`EClothoidType`、`RoadElevationPoint`、`GetMaxGradient`、`MaxSuperelevation`、`GetRoadDesignStandard`、`DT_RoadDesignStandard`。历史日志里出现过 `Key=JTG_D20_MOTORWAY_120 Country=CN Std=JTG_D20`。
  - 横断面：`RoadSectionLaneParam`、`RoadSectionLaneMarkParam`、`LaneType`、`LaneWidth`、`Road_LaneCount`、`GetRoadLaneCount`、`m_CrossSectionLaneParam`、`m_CrossSectionKey`、`OnCrossSectionKeyChanged`、`GetCrossSections`、`laneSection`，UI 资产 `UI_03_RoadCrossSection`，模板图 `T_Expressway_D6`、`T_Ramp_S1`。
  - 匝道与渐变：`bAllowCreateRamp`、`RampOut_RoadId`、`RampIn_RoadId`、`InGradientLen`、`OutGradientLen`、`GradientInitWid`、`StaticGenerateRamp`、`ARoadRampObject`、`CloRoad_RampManager`、`AdjustRampPointDir`；诊断字串 `taperThrough`、`taperRamp`、`taper_start_station_mismatch`、`missing_ramp_nose_gateway`。
  - 交叉口与分离：`CommitJunctionPlan`、`AddJunctionManualIntent`、`UJunctionTopologyBlueprintLibrary`、`JunctionGateway`、`JunctionTopologyPlan`、`SeparateRoad`、`ERoadBuildingOperateType::SeparateHead/SeparateTail`、`CloRoad_SeparateManager`；诊断文字 `Materialize Plan into OpenDRIVE junction.`、`OpenDRIVE lane-section types, successor/predecessor after Relink`。
  - 网格：`UDSProceduralMeshComponent`、`DSProceduralMeshSectionData`、`RoadMeshUtils::CalculateSingleRoadMesh_Global`、`m_RoadMarkMeshComponent`。
  - 交通：`UDSTrafficIntegration`、`UDSTrafficMassWorldSubsystem`、`DSTrafficLaneAdjacency`。
- **相机与输入**：`ADSPawnGameLevel`、`BP_PW_GameLevel`、`ADSPlayerControllerBase`、`CameraArmLength`、`SetCameraArmLength`、`GetCameraArmLength`、`CameraZoomWheelSpeed`、`Range_Pitch`、`DSInput_Move`、`DSInput_Rotator`、`DSInput_SpringArmZoom`、`DSInput_JumpToCursor`，Enhanced Input 资产 `IMC_LevelMove`、`IMC_RoadBuilding`、`IA_LM_*`。
- **存档**：`%LOCALAPPDATA%\DSGame\Saved\DSRecord\Archive\Level_N\*.dsarchive`，自定义容器，内含 LZ4 封装的 UE 属性序列化（`SavedActorRecords`、`/Script/DSGame`），不是 GVAS 也不是 JSON。
- **最大未知点**：UE4SS 能否在 5.8.4 Shipping 上加载并枚举反射；以上函数哪些是可调用的 UFunction、参数是什么；现有匝道和交叉口逻辑能否表达并提交"3 → 2+1"、存档重载后拓扑是否保留。这些只能靠运行时验证。
- Steam 版 Demo 会更新，任何依赖偏移、签名或特定版本的做法都可能在更新后失效。

## 要回答的问题
1. **技术路线**：游戏侧用什么方式注入或扩展（UE4SS C++、UE4SS Lua、自写 DLL 注入或代理 DLL、附加 pak 覆盖蓝图、外部输入模拟、改存档，或者它们的组合）？两个功能分别怎么选？如果首选路线在运行时验证失败，退路是什么？请评估 UE4SS 支持 UE 5.8 的现实情况，引用的外部信息附链接。
2. **道路功能设计**：
   - "直接分流"和"横断面编辑或车道缩减"应该复用游戏现有的哪些机制（匝道、渐变、横断面模板、交叉口拓扑、OpenDRIVE lane section），哪些必须新写？数据模型怎么表示（按里程分段的车道段、宽度函数、车道连接关系）？
   - 适用哪些中国规范、哪些条文？至少说明分流鼻端和分流区的车道平衡、渐变段长度或渐变率、车道宽度、合流（车道缩减）的设置位置和过渡方式的约束来源。哪些数值应该由设计写死，哪些读游戏的 `DT_RoadDesignStandard`？
   - 如何保证新道路的网格、标线、交通可行驶连通、撤销、存档和重载都与游戏原生道路一致？
3. **MCP 接口设计**：
   - 进程边界和传输方式：游戏内 bridge 和外部 MCP server 怎么通信（命名管道、localhost 端口、其他）？游戏线程调度怎么做？安全怎么保证（只限本机、鉴权、默认关闭）？
   - 工具清单：给出建议的 MCP tool 名、参数和返回值，至少覆盖镜头（读取和设置位置、朝向、臂长，移动、聚焦）、查询（道路列表和详情、标准等级）、建路（按控制点建路、分流、改横断面）、撤销和保存、截图或状态反馈。
   - 坐标和单位约定，以及失败时如何把游戏原生的校验错误（例如超出标准的坡度或半径）返回给 AI。
4. **分阶段交付**：给出阶段划分（包括运行时探针阶段），每个阶段的交付物、验收标准（可自动化的优先）和依赖关系。哪些阶段需要用户启动游戏配合？
5. **最大风险及应对**：包括游戏更新、反射接口不足、原生逻辑只在非反射 C++ 里、遵守国标与游戏自身规则冲突等。

请按 schema 输出：`position` 写核心结论，`options` 列出你考虑过的方案组合（路线、数据模型、MCP 架构都可以作为方案的组成部分），`risks`、`open_questions` 写清楚，需要用户拍板的事项放进 `open_questions`。
