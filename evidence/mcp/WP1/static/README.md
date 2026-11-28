# WP1 静态复核与 WP3 交通读取契约

2026-11-28，`mcp/wp1`。先核对了根目录 Agents.md、MCP-PLAN §1、§5 和安装目录中的 Shipping EXE。PE32+ AMD64，194,619,904 字节，SHA-256 为 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`，与 §2.1 相符。REA 的 open_binary 与 Get-FileHash 得到相同摘要。REA inspect_artifact 父记录为 `ev_2c93dfe3f1ea3f126ef054a44d8ca3d1ab2c97c1bf8029e6cad2cf829a036a36`。下列具体地址来自同一磁盘文件的 PE 节映射和 Capstone x86-64 反汇编。表内均为 RVA。原始字节和可复验的指令已入库。[指令与字面量](instructions.tsv) · [复核结果](offline-results.txt)

## WP1 第 6 项

**上午分析的 EXE 哈希未达成确认。** 当前分支的计划 §2.4 记录了变更特征，其引用的旧计划删除提交为 `9f62437`。检查该提交的父版本 `docs/PHASE2-PLAN.md` 及可达 Git 历史，找到九个地址的复核任务，没有找到能把上午分析绑定到完整摘要的原始记录。因此重新从 11:49 版的三个控制台命令注册点追踪回调。九个新目标均与旧读取器不同。[注册表引用、回调及相对调用](instructions.tsv)

| 读取器用途 | 旧 RVA | 本版 RVA | 本版直接调用点 |
|---|---:|---:|---:|
| 当前世界 | 495a600 | 4a183c0 | 4a0c0bf、59ee644 |
| 世界的交通子系统 | 4948840 | 49fd7d0 | 4a0c0cc、59ee651 |
| 生成拥堵报告 | 494dac0 | 4a05eb0 | 59ee66f |
| 析构字符串元素 | 12b7b20 | 12b9aa0 | 59ee67e |
| 释放引擎分配的内存 | 1323050 | 1324fd0 | 59ee68e、4a0c12a |
| 烘焙 OpenDRIVE 单例 getter | 58c8d30 | 5a117a0 | 59ee6f2 |
| 按方向找道路链接 | 58c8120 | 5a10b90 | 59ee981、59ee98e |
| 解析车道标签 | 495b240 | 4a19a80 | 4a0c0f2、4a0c103 |
| 原生寻路 | 47bf8c0 | 486fda0 | 4a0c116 |

`Traffic.FindPath` 在 `4a11518` 安装回调 `4a0c0b0`。回调在 `4a0c0db` 执行 `mov rdi,[rax+0xf8]` 并检查空值，随后用该指针分别解析两个相隔 16 字节的字符串。寻路调用依次传入输出地址、图地址、32 位起点和终点。返回对象的成功标志在 +0，八字节数值在 +8，车道数组的指针、数量和容量分别在 +0x10、+0x18、+0x1c。相同起终点有直接成功分支，所以读取器须先确认节点存在。[FindPath 和两个输入节点的查询](instructions.tsv)

| 相对图起点的字段 | 旧 | 本版 |
|---|---:|---:|
| 稀疏条目指针 | 0x90 | 0xe0 |
| 槽数量 | 0x98 | 0xe8 |
| 空闲槽数量 | 0xc4 | 0x114 |
| 内联桶 | 0xc8 | 0x118 |
| 外部桶指针 | 0xd0 | 0x120 |
| 桶数量 | 0xd8 | 0x128 |

六个字段均后移 0x50。寻路函数对槽数与空闲槽数判等，优先取外部桶指针，空指针时选内联桶。桶选择使用车道 ID 的低位与桶数减一做按位与。条目步长 0x70，键在 +0，下一项索引在 +0x68，-1 结束索引链。标签解析器在直接查找失败后会遍历分配位图，因此新版读取器在调用解析器之前检查桶、条目范围、链遍历上限和位图范围。运行时仍依赖游戏线程及原生子系统持有有效对象。[寻路与解析器指令](instructions.tsv) · [合成结构测试](traffic_reader_test.cpp)

`Traffic.DumpStuck` 在 `59f5795` 安装回调 `59ee640`。它将 16 字节输出清零，传给 `4a05eb0`，返回后先析构各字符串，再释放数组。该函数在 `4a05fc3` 调用使用拥堵计数格式串的辅助函数，格式串含 `pending=%d stuck>=3s=%d`。读取器使用游戏生成的计数。[回调、元素步长、清理顺序和格式串](instructions.tsv)

`Traffic.DumpXodrNetwork` 在 `59f4737` 安装回调 `59ee6a0`。本版道路和路口的指针向量起点仍为单例 +8、+0x20。道路 ID、长度、段向量分别在 +0、+0x30、+0xd0，段的车道向量在 +0x10，烘焙车道 ID 和类型在 +0x18 和 +0x24，回调筛选类型值 2。路口 ID 在 +0x48，连接向量在 +0。每个连接在 +0、+8 持有道路指针，在 +0x18 持有车道链接向量，链接中的两个有符号编号位于 +0、+4。XML 读取路径将 predecessor/successor 传为 -1/+1，并将 elementId、elementType、contactPoint 存在 +4、+8、+0xc。road/junction 对应类型 1/2，start/end 对应接触点 1/2。[DumpXodrNetwork 和 XML 读取分支](instructions.tsv)

单例 getter 带有首次构造和退出析构注册。初始化标记在 RVA `b27fd88`，0 表示尚未初始化，-1 表示初始化中。完成分支返回对象 `b27fb70`。新版读取器检查标记后直接查看已构造对象，避免读取请求触发初始化。[getter、初始化标记与返回地址](instructions.tsv)

## WP1 第 5 项

离线读取已有的旧、新版 CXX 头和新版对象转储，逐项对照 `src/bridge/lua/main.lua`、`road_edit.lua`。表中有 147 个限定路径，含计划举例的 `DualRoadGeom.m_RoadConnectionInfo`，该字段在当前两份 Lua 中没有直接引用。94 项的两份 DSGame 头声明相同，16 项的声明或布局有变化，36 项有新版快照记录但缺少可直接比较的旧 DSGame 成员声明。数据表资产的完整对象路径在该次快照中未命中。Lua 行号列按名称给出部分调用位置，所属类型、成员、转储行号、参数和属性类型在同一行。行为语义复验未达成。[逐项对照](lua-reflection.tsv)

- `DualRoadGeom.m_CrossSectionLaneParam` 由 +0x4c0 移至 +0x4c8，仍为 `TArray<FRoadSectionLaneParam>`。`m_CrossSectionKey` 仍为 FString。`GetRoadsNeedSync` 和 `SubmitDualRoads` 均有同所属类、同名记录，头文件中的数组参数声明一致。游戏什么时候刷新、提交会影响哪些道路，须由运行验收确定。[字段、输出参数及操作签名](lua-reflection.tsv)
- `GetCrossSections` 在两份头中都显示为 void，实际新版对象转储有数组 ReturnValue，元素为 RSDLElementData。`OnAnimationCloseFinished` 见于具体蓝图 UI_MessageBox_C。仅有 DSMessageWidget 基类名不足以确认某个实例支持此回调。[对象转储摘录](lua-reflection.tsv)
- 对照两个枚举头，Lua 用到的 ELaneType 1/2/3/6/9/10/11 仍分别为 DRIVING/STOP/SHOULDER/BORDER/MEDIAN/CURB/CONNECTING_RAMP。Lua 把 2、3、6 显示为 HardShoulder、SoftShoulder、Curb。原生名称及其数值可静态确认，实际道路横断面含义留待实测。烘焙交通车道使用另一套记录布局。ERoadCustomType 的道路类别 0/1/5、编辑模式 0/1/2/5、关卡操作 8 及几何类型 1 的枚举名称在新旧头中也一致。
- `SizeX/SizeY` 是 GetViewportSize 的输出参数。`get`、`IsValid`、`GetFullName`、`GetAddress`、`ForEach`、`ToString` 和数据表 FindRow 涉及 UE4SS 封装。EXE 的原生 UFunction 清单不能验证这些 Lua 方法。资产是否能在关卡中加载、模板表达式内容、枚举显示含义和编辑调用效果仍待运行验证。[函数参数及资产查找结果](lua-reflection.tsv)

快照来自项目根目录已有的 `probe/dumps/`，本次仅离线读取。新版在子目录 `7ead11e2/`。以下是此次比对的输入摘要。

| 文件 | SHA-256 |
|---|---|
| 旧 DSGame.hpp | 031a1a275eec064aaebcbe9aa0ed89a592dc113629986205bec000eaf551554f |
| 新 DSGame.hpp | 78eed97c7cdc792b46b03f4d90129717fdba9e4b51fd889104722c9a31a4c400 |
| 新 UE4SS_ObjectDump.txt | beeb202f76878aff278effba0a0164c3a6dc6e5924181361be55c09ff50095f8 |
| 旧 DSGame_enums.hpp | d5a3ad6d7062ca941228cbead6d3f837ada5c148ef00d44cba922099fe36d072 |
| 新 DSGame_enums.hpp | 92fd2eb54b8194f57cb23730c40c6ea1fb028a7cc47a5a839622e1ee9d6516fe |

## WP3 交接与离线验证

新增读取入口接受调用方实测的小写 SHA-256。对新版，`traffic_reader_available(hash)` 核对当前模块内九处相对调用、图指针指令、哈希表布局和烘焙单例访问指令。未知摘要或指令失配会在原生调用前拒绝。旧单参数入口依赖现有分发器对旧 SHA-256 的精确验证。WP3 分发器扩展哈希表时须同时改用双参数读取入口，在启动时调用自检，并将契约失败映射为 `E_GAME_STATE`。目前分发器会吞掉读取异常或省略 runtime，因此游戏端错误透传和新版游戏内验收均未达成。[读取接口](../../../../src/bridge/traffic_read.hpp) · [调用方](../../../../src/bridge/native.cpp)

离线验证通过 376 处 PE 指令或字面量、编译后读取器针对磁盘样本的契约比对、故意破坏见证时的拒绝、合成图的桶链与损坏结构测试。使用 MinGW-w64 GCC 16.2.0、CMake 3.31.12 构建了 Release 桥接 DLL。独立测试进程只用文件流读取 EXE。此次新建存档数为零。[离线回执](offline-results.txt) · [字节复验脚本](verify_static.py) · [测试源码](traffic_reader_test.cpp)

在工作树根目录、已配置的 Win64 MinGW 环境中复现：

```powershell
$pePath = 'F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo/DSGame/Binaries/Win64/DSGame-Win64-Shipping.exe'
python evidence/mcp/WP1/static/verify_static.py $pePath
New-Item -ItemType Directory -Force build/static | Out-Null
g++ -std=c++17 -Wall -Wextra -Werror -Isrc/roadkit/third_party -static evidence/mcp/WP1/static/traffic_reader_test.cpp -o build/static/traffic_reader_test.exe
& ./build/static/traffic_reader_test.exe $pePath
```
