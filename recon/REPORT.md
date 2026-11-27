# 《ALIGNMENT》Demo 只读技术侦察

- **引擎**　当前安装为 UE **5.8.4，CL 58902052**，Win64 Shipping（§1）。
- **封装**　同时使用 **Pak v12** 和 **IoStore TOC v8**。Pak 索引及 4,681 条索引记录均未置加密标志，两个 IoStore TOC 也未置加密位。未发现散装 `.sig` 或 PDB（§1）。
- **道路**　已有原生道路、匝道、交叉口拓扑、横断面模板和车道级 OpenDRIVE 线索。建议优先评估授权的游戏内 C++ 扩展，UE4SS 是候选加载方式（§4、§7）。
- **MCP**　优先评估游戏内 C++ 桥接，经本机命名管道接外部 MCP 服务。可先验证镜头入口，再验证游戏内正式建路提交入口（§5、§7）。
- **最大未知点**　当前 Shipping 版的可调用反射接口、UE4SS 兼容性，以及既有渐变和拓扑逻辑是否能完整表达并提交「3 → 2+1」仍未能确认（§4、§7）。

下文 **EXE** 指安装目录下的 `DSGame\Binaries\Win64\DSGame-Win64-Shipping.exe`，**PAK**、**TOC** 分别指 `DSGame\Content\Paks\DSGame-Windows.pak`、`DSGame\Content\Paks\DSGame-Windows.utoc`。十六进制位置均为原始文件字节偏移。TOC 位置指目录字符串表中的文件名，完整路径由目录树和挂载根拼接。字符串证明名称或文字随包发布，具体对象、函数签名及运行调用关系需另行确认。

## 1. 引擎与打包

| 项目 | 观察与出处 |
|---|---|
| 版本 | Windows `VersionInfo` 在根目录 `DSGame.exe` 和 EXE 均读取到 `FileVersion=++UE5+Release-5.8-CL-58902052`，固定版本四段均为 `5.8.4.0`。字符串分别在 `0x5cbc0`、`0x8713468`。安装 `Engine\` 顶层有 `Binaries`、`Config`、`Content`、`Plugins`，散装清单未发现 `Build.version`。|
| 历史版本 | `%LOCALAPPDATA%\DSGame\Saved\Crashes\UECC-Windows-608DB2CB4F4F2C3ABB203EA446EF0E68_0000\CrashContext.runtime-xml` 的 `EngineVersion` 为 `5.8.3-58210709+++UE5+Release-5.8`，`BuildConfiguration` 为 `Shipping`。这是历史记录，当前版以两份 PE 版本资源为准。|
| 打包 | PAK（61,333,397 字节）魔数 `E1 12 6F 5A` @ `0x3a7dec9`，版本 12。TOC（1,629,733 字节）和 `global.utoc`（890 字节）魔数均为 `-==--==--==--==-`，版本字节 @ `0x10` 均为 8。对应 `DSGame-Windows.ucas`（2,346,431,376 字节）和 `global.ucas`（3,793,728 字节）。PAK 含 `DSGame/AssetRegistry.bin` @ `0x3a72866` 和配置等，TOC 索引列出 6,791 个文件名，例如 `BP_CloRoad.uasset` @ `0x135bbe`。全局容器目录索引长度为 0（`evidence.txt` 首段）。|
| Pak 加密 | PAK 索引加密字节 @ `0x3a7dec8` 为 0，密钥 GUID 为全零。主索引 @ `0x3a2d44a`、路径哈希索引 @ `0x3a3e33c`、完整目录索引 @ `0x3a61e9b` 的 SHA-1 均与相应元数据一致。编码条目表 @ `0x3a2d4b8` 解得 4,681/4,681 个目录条目的加密位（bit 22）为 0，其中压缩方法编号 0 有 3,062 条、1 有 1,619 条。Footer 和 TOC 的压缩方法表均出现 `Oodle`，此处只读索引。|
| IoStore 加密与签名 | 容器标志 @ `0x50`，主 TOC 为 `0x09`（Compressed、Indexed），`global.utoc` 为 `0x00`。两者的 Encrypted 位 `0x02` 和 Signed 位 `0x04` 都未设置。主目录索引 @ `0x116990` 可直接解析，两个 TOC 的加密 GUID 均为全零。|
| Pak 签名与校验 | 安装清单和两套目录索引未发现 `.sig`。前述索引 SHA-1 只验证索引内容与文件声明一致。游戏是否在运行时施加额外的 Pak 签名或挂载策略，未能确认，本次只读静态文件。|
| Shipping / PDB | 根目录引导程序的 `OriginalFilename` 为 `BootstrapPackagedGame-Win64-Shipping.exe`，EXE 的 `OriginalFilename` 为 `DSGame-Win64-Shipping.exe`。安装清单无实际 `.pdb`，PE CodeView `RSDS` 仍记录文件名，分别在引导程序 `0x1eabc`、EXE `0xa576034`、`dll.dll` `0x65bf4`（`evidence.txt`）。|

## 2. 现有模组与开发接口痕迹

| 调查项 | 观察与出处 |
|---|---|
| UE4SS、代理 DLL、Mods | 整个安装树的文件与目录 basename 检查无 `UE4SS*`、`dwmapi.dll`、`xinput*.dll`、`Mods` 或 `~mods`（`evidence.txt` 第一行），包内文件路径也未发现对应目录或 UE4SS 文件。EXE 普通导入表 @ `0xabc6d18` 含 `dwmapi.dll`，延迟导入表 @ `0xabbb6e4` 含 `XINPUT1_4.dll`。安装树无对应代理文件，运行时装载来源未能确认。|
| Lua / Python | 未发现 Lua/Python 的散装脚本、包内 `.lua/.luac/.py/.pyc/.pyd` 或 UE4SS、UnLua、LuaMachine 标记。PAK @ `0x3a64934` 有 `Engine/Plugins/Experimental/PythonScriptPlugin/PythonScriptPlugin.uplugin`，EXE @ `0xa08ec10` 有 `PythonScriptPluginPreload`，Win64 根有 `boost_python311-mt-x64.dll`，EXE 普通与延迟导入表均未列此 DLL。发现描述符与名称，Shipping 版是否启用可执行玩家脚本的解释器或接口未能确认。|
| 开发者控制台 | EXE 有 `ConsoleClass` @ `0x8a981f0`、`ConsoleKeys` @ `0x8f0f420`，以及游戏专用的 `Traffic.DumpJunctionTopology` @ `0x9810238`、`Traffic.RebuildJunctionTopology` @ `0x9810340`、`Traffic.ExportJunctionTopology` @ `0x9810468`（UTF-16LE）。PAK 有 `DSGame/Config/DefaultInput.ini` @ `0x3a728dd`。未能确认 Shipping 运行时是否注册这些命令、是否可打开控制台或有哪些绑定。本次只读配置路径与静态字串。|

## 3. DSGame 主模块与 Win64 清单

- 根目录 `DSGame.exe`（384,000 字节）版本描述为 `BootstrapPackagedGame`，内含目标路径 `DSGame\Binaries\Win64\DSGame-Win64-Shipping.exe` @ `0x5c9a8`。EXE 大小 193,339,904 字节，内有 `/Script/DSGame` @ `0x978de48`、游戏类 `ARoadBuildingActor` @ `0x97b0ba8` 和游戏源文件路径 `D:\DSGame\Source\DSGame\Functions\RoadCommon\RoadMeshUtils.cpp` @ `0x9804760`。安装树无 `DSGame.dll`，EXE 常规和延迟导入也无该模块。因此主游戏 C++ 的证据指向 Shipping EXE。
- EXE 延迟导入 `dll.dll`，后者 480,768 字节，导出表 @ `0x6db10` 有 36 个命名导出，含 `?Build@CClothoid@dll@@QEAAHNNNNNN@Z` 及 `TTriangulateio` 相关符号。可确认另有缓和曲线和三角剖分相关的原生依赖。具体建路步骤调用了其中哪些函数未能确认（`evidence.txt` 的 PE 导入和导出记录）。
- [files_win64.txt](files_win64.txt) 列出 `DSGame\Binaries\Win64` 下全部 **195** 个文件的相对路径和字节数，包含 `gdal`、`proj`、`D3D12`、`DML` 子目录。[files.txt](files.txt) 是整个安装的 **25,705** 个文件清单。

## 4. 道路系统

### 按主题列出的静态命中

每行是去重后的代表性名称。完整路径和原始摘录见 [strings_road.txt](strings_road.txt)、[strings_camera.txt](strings_camera.txt) 和 [package_index.txt](package_index.txt)。`TOC` 路径在此省略 `../../../DSGame/Content/`，目录索引保留完整原文。

| 主题 | 名称与出处 |
|---|---|
| 路网对象与建造工具 | EXE `CloRoadPrimaryData` @ `0x97297d0`、`CloRoad` @ `0x972c550`、`GenerateRoad` @ `0x97360e8`、`ARoadBuildingActor` @ `0x97b0ba8`、`UCloRoadLib` @ `0x97b94b0`、`RoadBuilding_CreateParams` @ `0x97c8060`、`ARoadGeoEditActor` @ `0x97d4dc8`、`CloRoad_BVHNode` @ `0x9773008`、`BuildNavGraphForRoad` @ `0x97c3b08`。TOC `Blueprints/Gameplay/Road/BP_CloRoad.uasset` @ `0x135bbe`、`Blueprints/Gameplay/Road/BP_RoadBuidling.uasset` @ `0x15ca32`（原拼写）、`Blueprints/Gameplay/Road/BP_RoadGeoEdit.uasset` @ `0x14de26`。|
| 平纵线形与规则 | EXE `RoadElevationPoint` @ `0x97325c0`、`ERoadGeometryType::ParamPoly3` @ `0x9745f70`、`ERoadGeometryType::OpenDrive` @ `0x9745f90`、`ERoadGeometryType::LineElementMethod` @ `0x9745ff8`、`CloRoadGeometry` @ `0x9768410`、`CloRoadControlPoint` @ `0x97d1768`、`EClothoidType` @ `0x97751e0`、`ClothoidTool` @ `0x9777180`、`GetMaxGradient` @ `0x97ab290`、`GetRoadDesignStandard` @ `0x97aea90`、`MaxSuperelevation` @ `0x97c55d8`。TOC `Blueprints/DataTables/DT_RoadDesignStandard.uasset` @ `0x1426d1`、`Blueprints/DataAsset/Road/DA_RoadGeom.uasset` @ `0x14538f`。|
| 车道与横断面 | EXE `RoadSectionLaneMarkParam` @ `0x972e430`、`LaneType` @ `0x9732698`、`LaneWidth` @ `0x97326d8`、`RoadSectionLaneParam` @ `0x9733038`、`m_RoadDataSection` @ `0x973dd08`、`Road_LaneCount` @ `0x9753f10`、`GetRoadLaneCount` @ `0x975bad0`、`CloRoad_Section` @ `0x97675b0`、`m_CrossSectionLaneParam` @ `0x9776b80`、`m_CrossSectionKey` @ `0x9776bf8`、`OnCrossSectionKeyChanged` @ `0x97a2390`、`GetCrossSections` @ `0x97adb68`、`laneSection` @ `0x9802908`。TOC `Blueprints/UI/Screens/GameLevel/03_RoadNetwork/UI_03_RoadCrossSection.uasset` @ `0x137847`、`Art/Textures/UI/Road/CrossSection/1_Expressway/T_Expressway_D6.uasset` @ `0x154028`、`Art/Textures/UI/Road/CrossSection/5_Ramp/T_Ramp_S1.uasset` @ `0x148148`。|
| 匝道与渐变 | EXE `bAllowCreateRamp` @ `0x9728e70`、`RampOut_RoadId` @ `0x9729398`、`RampIn_RoadId` @ `0x9729488`、`InGradientLen` @ `0x97434b8`、`OutGradientLen` @ `0x9743730`、`GradientInitWid` @ `0x97704c8`、`AdjustRampPointDir` @ `0x97b2a10`、`StaticGenerateRamp` @ `0x97c1258`、`ARoadRampObject` @ `0x97c6cc0`、`CloRoad_RampManager` @ `0x97cf2b0`、`taper_start_station_mismatch` @ `0x980eaf0`、`taperThrough` @ `0x980eb30`、`taperRamp` @ `0x980eb80`、`taper_end_station_mismatch` @ `0x980ebc8`、`missing_ramp_nose_gateway` @ `0x980ec18`。TOC `Blueprints/UI/Screens/GameLevel/03_RoadNetwork/RoadBuilding/UI_Screen_Ramp.uasset` @ `0x14d81b`、`Blueprints/Inputs/RoadBuilding/AdjustDirRadOnRamp/IA_AdjustDirRadOnRamp.uasset` @ `0x14c4bc`。|
| 交叉口、分离与交通 | EXE `AddJunctionManualIntent` @ `0x9729930`、`CommitJunctionPlan` @ `0x972b378`、`UJunctionTopologyBlueprintLibrary` @ `0x9732df0`、`JunctionGateway` @ `0x973bc20`、`JunctionTopologyPlan` @ `0x973ff88`、`CloRoad_JunctionManager` @ `0x976f460`、`SeparateRoad` @ `0x97a5938`、`ERoadBuildingOperateType::SeparateHead` @ `0x97aa6d0`、`ERoadBuildingOperateType::SeparateTail` @ `0x97aa6f8`、`CloRoad_SeparateManager` @ `0x97c9a30`、`UDSTrafficIntegration` @ `0x97c8f78`、`UDSTrafficMassWorldSubsystem` @ `0x940bf70`、`DSTrafficLaneAdjacency` @ `0x938cb50`。TOC `Blueprints/UI/Screens/GameLevel/03_RoadNetwork/RoadBuilding/UI_JunctionDebug.uasset` @ `0x159135`、`Blueprints/DataAsset/Traffic/DA_TrafficRoot.uasset` @ `0x15acb2`。|
| 网格与表现 | EXE `DSProceduralMeshSectionData` @ `0x973dda8`、`UDSProceduralMeshComponent` @ `0x973f768`、`m_RoadMarkMeshComponent` @ `0x97b5ca0`、`RoadMeshUtils::CalculateSingleRoadMesh_Global` @ `0x9804730`、`USplineComponent` @ `0x8c71190`、`UProceduralMeshComponent` @ `0x950aa58`、`UDynamicMeshComponent` @ `0x95bad88`。PAK `Engine/Plugins/Runtime/ProceduralMeshComponent/ProceduralMeshComponent.uplugin` @ `0x3a65a34`、`Engine/Plugins/Runtime/GeometryScripting/GeometryScripting.uplugin` @ `0x3a6563d`。|
| 相机、输入、持久化 | 见 §5 和 §6，所列名称同样标注来源。|

### 这些线索能回答什么

- **道路网格。** `RoadMeshUtils::CalculateSingleRoadMesh_Global`、`m_RoadMarkMeshComponent`、`UDSProceduralMeshComponent` 和 `DSProceduralMeshSectionData` 同时出现，支持「游戏自行生成道路网格」的推测。自定义组件与 `UProceduralMeshComponent` 的继承关系，和主路面、标线、边坡各自绑定的组件未能确认。EXE 有 `USplineComponent` 和 `UDynamicMeshComponent`，但静态命中未能建立两者与主线建路的调用关系。线形证据优先指向 `CloRoadGeometry`、缓和曲线、道路高程点和 OpenDRIVE。
- **横断面。** `m_CrossSectionKey`、`GetCrossSections`、横断面 UI 与模板图支持「有按键选取横断面模板」的推测。`RoadSectionLaneParam`、`LaneType`、`LaneWidth`、`Road_LaneCount` 和 `laneSection` 提供了继续追踪的字段。仍未能确认车道数是否由列表派生、宽度单位、宽度沿里程的表达与插值、模板和实例是否能独立编辑，以及通用 `Profile` 名称是否对应道路横断面。通用名称命中未用作道路字段依据。
- **交叉口和匝道。** 匝道有独立对象、生成名、管理器和 UI。交叉口可见 Gateway、行驶关系 Intent、提交与 OpenDRIVE 导出的诊断文本。EXE @ `0x9810380` 的文字为 `Materialize Plan into OpenDRIVE junction.`，@ `0x980fcb0` 的文字包含 `OpenDRIVE lane-section types, successor/predecessor after Relink`。这比类别图标更能说明代码涉及车道连接。渐变诊断同时区分主线、匝道和鼻端，提示已有匝道渐变路径。未能确认它是否等于玩家可操作的「同一来向三车道直接分成两车道主线和一车道匝道」，是否能保存并重载，或者 `SeparateRoad` 是否包含车道重分配。编译进来的调试文字也无法证明这些路径在当前关卡可用。
- **设计约束。** 当前包有 `DT_RoadDesignStandard` 和 `GetRoadDesignStandard`。历史 `Saved\EnhancedMarking_Debug.log` 第 2 行含 `Key=JTG_D20_MOTORWAY_120 Country=CN Std=JTG_D20`、`MaxGrade=3.0`。可确认历史运行曾选用标记为中国标准的配置。当前数据表值、覆盖工况与合规程度未能确认，后续设计仍需依据目标道路等级和适用的中国道路标准核实线形、渐变与连接约束。

## 5. 相机与输入

| 类别 | 名称与出处 |
|---|---|
| 原生 Pawn / Controller | EXE `ADSGamePawn` @ `0x972fb50`、`UDSIPawnInput` @ `0x9735610`、`ADSPawnBase` @ `0x9735668`、`UDSPawnControlDataAsset` @ `0x9739b78`、`ADSPawnGameLevel` @ `0x9756bd8`、`GetDSPlayerController` @ `0x975dac0`、`ADSPlayerControllerBase` @ `0x9760b40`。|
| Blueprint / 配置资产 | TOC `Blueprints/Core/Pawn/BP_PW_GameLevel.uasset` @ `0x13ab40`、`Blueprints/Core/Pawn/Back/BP_PW_GameLevelBack.uasset` @ `0x1381f9`、`Blueprints/Core/PlayerController/BP_PC_GameLevel.uasset` @ `0x143070`、`Blueprints/DataAsset/DA_PawnControl.uasset` @ `0x158f7f`、`Blueprints/DataAsset/DA_PawnGameLevel.uasset` @ `0x1421ae`。|
| 视角操作和字段 | EXE `CameraArmLength` @ `0x972d558`、`CameraZoomWheelSpeed` @ `0x97343f0`、`Range_Pitch` @ `0x97378b0`、`ZoomStep` @ `0x9737b48`、`TerrainZoomMaxPitchDeg` @ `0x9737eb0`、`DSInput_JumpToCursor` @ `0x97411b0`、`DSInput_Move` @ `0x9741f00`、`DSInput_Move_Drag` @ `0x9742c70`、`DSInput_Rotator` @ `0x9743b20`、`DSInput_SpringArmZoom` @ `0x9744ff0`、`GetCameraArmLength` @ `0x97487f0`、`GetCameraComponent` @ `0x9749f90`、`SetCameraArmLength` @ `0x974fee8`。|
| Enhanced Input | TOC `Blueprints/Inputs/LevelMove/` 下 `IMC_LevelMove.uasset` @ `0x134811`、`IA_LM_KeyMove.uasset` @ `0x13c083`、`IA_LM_KeyRotate.uasset` @ `0x153c5e`、`IA_LM_KeyUpDown.uasset` @ `0x153fb8`、`IA_LM_KeyZoom.uasset` @ `0x14d188`、`IA_LM_MouseXY.uasset` @ `0x13ad85`、`IA_LM_MouseZoom.uasset` @ `0x13756e`。相邻流程还有 `Blueprints/Inputs/Drive/Tool/IA_ChangeCamera.uasset` @ `0x14b096`、`Blueprints/Inputs/RoadBuilding/IMC_RoadBuilding.uasset` @ `0x15ac40`。本机另有 Enhanced Input 设置存档（§6）。|

推测 `DSPawnGameLevel` 和 `BP_PW_GameLevel` 是建造关卡镜头的首选调查对象。当前关卡和模式实际持有哪个 Pawn、蓝图的父类、输入绑定和轴单位、字段可写性，以及有无独立 Spectator 镜头，均未能从名称与索引确认。

## 6. 存档与数据格式

以下路径相对于 `%LOCALAPPDATA%\DSGame\Saved\`，字节样本见 [evidence.txt](evidence.txt) 末尾。

| 样本 | 观察 |
|---|---|
| `SaveGames\EnhancedInputUserSettings.sav` | 2,515 字节，@ `0x0` 为 `47 56 41 53`（GVAS），@ `0x1e` 为 `++UE5+Release-5.7`。文件名指向输入设置。该目录枚举仅此一个文件，样本记录的是旧版本输入设置。|
| `DSRecord\Archive\Level_4\Auto_20261123_2252_14865.dsarchive` 和 `DSRecord\Archive\Level_5\Auto_20261127_2100_50258.dsarchive` | 分别 378,211 和 1,857,120 字节，均从 `20 05 26 20 17 05 13 20` 起始，@ `0x58` 有 LZ4 frame magic `04 22 4d 18`，原始头部可见 `SavedActorRecords` @ `0x6a`、`ArrayProperty` @ `0x80`、`/Script/DSGame` @ `0xb0`、`DSTerrain` @ `0x130`、`Transform` @ `0x142`。推测为自定义二进制容器，含 LZ4 封装的 UE 属性序列化内容。两份样本头均无 GVAS 或 JSON 对象签名。归档目录另含 `Free` 下的立交命名归档，及多个关卡的 `Manual_*.dsarchive`。|
| `DSRecord\Mission\Global\Level-0-Main.record` | 146 字节，头部 @ `0x5` 为 `State`、@ `0xf` 为 `EnumProperty`、@ `0x24` 为 `EDSMissionState`。这份样本提供任务状态的二进制属性证据。|

EXE 中可复核 `DSRecord` @ `0x9801920`、`*.dsarchive` @ `0x980dbb8`、`SaveGameArchive` @ `0x9756e70`、`SaveFreeArchive` @ `0x97553e8`。本次归档只读前 384 字节，未解压负载。未能确认道路 Actor 与车道字段在归档里的记录顺序、对象引用、版本、校验或索引规则。§4 的道路类型名称不能据此当作磁盘结构。EXE 的 OpenDRIVE/.xodr 诊断痕迹也无法证明玩家归档是 XODR。

## 7. 改造路线评估

| 路线 | 可行性判断、证据和风险 |
|---|---|
| a. UE4SS（Lua / C++） | **推测，可优先验证。** `/Script/DSGame`、`UJunctionTopologyBlueprintLibrary`、游戏 Pawn 和建造 Blueprint 为反射对象与函数的调查提供起点（§3–5）。若此确切构建能枚举目标 UObject 并找到已注册的 UFunction 或属性，Lua 可用于验证调用边界，C++ 更适合补齐几何、拓扑和 IPC。首要风险是 UE 5.8.4/CL 58902052 的加载和反射兼容性未能确认，静态函数名没有参数、归属、线程和可调用性证明，关键几何可能在非反射 C++ 内。若作者有可用源码或正式扩展入口，优先走作者支持的集成方式。|
| b. Pak / IoStore 覆盖 Blueprint | **推测，适合作为资产和 UI 辅助。** 两套索引可读，目标 UI、Blueprint 和数据表确实存在（§1、§4–5）。Cooked 游戏 Blueprint 主要位于 IoStore，`~mods` 搜索路径、补丁优先级、包名和依赖解析及版本兼容未能确认。即使能覆盖资产，是否能调用或扩展原生拓扑逻辑仍取决于公开接口，直接替换模板不能据此推定会维持交通连接。|
| c. 外部进程（内存读写 / 模拟输入） | **推测，输入可作为镜头和现有 UI 的后备。** `IMC_LevelMove` 和建路 Action 提供了操作目标（§5）。模拟输入会受焦点、UI 模式、地图和选中状态影响，直接构造车道级数据的能力未能确认。内存读写缺少已确认的类型布局和对象生命周期（§1、§3–4），版本变动及绕过游戏提交过程会导致状态失配。静态文件偏移仅用于复核证据，不代表运行时地址。|
| d. 外部改存档后加载 | **推测，当前只适合格式研究。** 已有可识别的归档容器和 Actor 记录头（§6）。修改须先验证归档版本、压缩、记录索引、Actor 及车道连接的引用关系和重载后的重建过程。该路线可作为未来离线导入候选，实时镜头、实时反馈和历史撤销的适用性未能确认。|

**新增直接分流与横断面。** 在四条路线中优先验证 **a 的进程内 C++ 扩展**。先追踪 `RoadBuilding_CreateParams`、`GenerateRoad`、`StaticGenerateRamp` 与 `CommitJunctionPlan` 是否串起正规的预览、提交、交通更新和保存流程。横断面从 `m_CrossSectionKey` 到按里程的车道段追查，3 → 2+1 从匝道渐变的主线/匝道端和 Junction Gateway 的车道连接追查。设计验收应同时覆盖网格、标线、可行驶连通、撤销和存档重载。若正式提交路径只有非反射接口，或此构建没有兼容的加载方式，a 的可行性需要重新评估，b 可用于 UI 和模板。

**MCP 控制。** 在四条路线中同样优先验证 **a 的进程内 C++ 扩展**，建议游戏侧用本机命名管道，外部进程承载 MCP。命名管道可限制本机用户访问，游戏侧将已校验的请求排入游戏线程并返回可核对的结果。先验证移动、旋转和臂长，再验证调用建路正式提交能否返回道路标识及失败原因。若无法装载进程内桥接，可用 c 的输入模拟评估镜头与已有 UI 的范围。EXE 的 `WS2_32.dll` 导入 @ `0xabc6d18` 只说明现有进程链接了 Windows 网络接口，本次未发现已确认的本机控制服务。

## 方法与复核

- `py -3 -B -c "import mmap,struct,re,pathlib,hashlib; print('stdlib OK')"` 通过，解释器为 Python 3.15.2。本机无可用 `rg`，检索用 PowerShell `Select-String` 与 Python 标准库。按用户允许的适配，[recon.py](recon.py) 以 `rb` 和只读内存映射读取文件，按实际结构解析 Pak footer、三个索引及 IoStore 目录树。算法检查索引哈希、条目数量、索引范围和 TOC 目录图遍历完整性，为索引文件名提取提供可重跑的证据。
- `py -3 -X utf8 -B recon/recon.py` 通过。结果为 25,705 个安装文件、11,472 个包内路径（Pak 4,681、IoStore 6,791）、28 个 PE（根引导程序、EXE、Win64 下全部 DLL）。PE 字符串为至少 5 个可打印字符的 ASCII / UTF-16LE 串，按文件及编码保留首个匹配位置，按任务关键词筛选。引擎和插件目录的外部第三方 DLL 纳入安装清单，未纳入全文件字串扫描。包扫描限于索引，未读取或解压资产负载。
- 使用内联 `py -3 -X utf8 -B -` 做独立定向验收。检查第 1–7 节及所有交付文件，另以 `os.walk` 重新枚举安装目录，逐条比对全部 25,705 个路径和大小及 Win64 的 195 条子清单。包路径数与 39 个关键词检查通过。对 PE 版本、建路、横断面、渐变、网格、相机、Pak footer、TOC 标志和资产文件名、存档头共 12 处直接读回比对，全部一致。
- 版本资源通过 PowerShell `Get-Item` 后读取 `VersionInfo` 的 `FileVersion` 和四个数值分量复核；历史记录只提取选定的构建字段。未启动游戏、未接管电脑、未联网。所有产物写在 `recon\`。
- 抽查可用以下命令，输出应为 `b'GenerateRoad'`。对 UTF-16LE 条目用相应字符数的两倍字节并按该编码解码。

```powershell
py -3 -B -c "from pathlib import Path; p=Path(r'F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo\DSGame\Binaries\Win64\DSGame-Win64-Shipping.exe'); f=p.open('rb'); f.seek(0x97360e8); print(f.read(12))"
```

### decision_requests

无。当前只读侦察已按范围完成。未能确认的运行时问题见对应章节。

### suggestions

- 设计阶段优先把「同时提交主线、匝道及车道连接」和「写入并重载后保持拓扑」作为验证点。渐变调试文本已区分 `taperThrough` 与 `taperRamp`，可据此定位需核对的业务路径。
