# 新旧构建反射对照

对照 714f966 的 Lua 与 e501c9a 的 WP2/WP3 Lua。读取本地磁盘上的 Steam EXE 得到 SHA-256 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`。

- 逐项比较 `DSGame.hpp` 和 `DSGame_enums.hpp` 的类型、成员、函数签名、枚举、偏移和大小。新头文件增加 307 项，移除 29 项，10 项声明变化，339 项仅布局变化。索引按声明类型、所属类型和名称匹配，重复的相同声明合并。缺失项和新增项保留各自的名字，重命名关系需要独立证据。[完整差异](header-diff.tsv)
- 两版 Lua 共使用 135 个不同的成员拼写。按接收对象类型展开后，109 项可在两版 DSGame 头文件中配对，94 项声明与布局均相同，15 项保留名称和类型但偏移或大小变化。另有 26 项在新版对象转储中定位，7 项由 UE4SS 的 Lua 包装提供。表中给出新旧声明、源行及两版 Lua 使用同一拼写的位置。相同拼写可在多个接收类型出现。WP2 删除的规范表读取仍可在基线列追溯。[Lua 字段覆盖](lua-coverage.tsv)
- 原生横断面键 `ADualRoadGeom.m_CrossSectionKey` 的偏移从 `0x04D8` 移至 `0x04E0`，车道数组 `m_CrossSectionLaneParam` 从 `0x04C0` 移至 `0x04C8`。两者仍支持按原名称进行反射查找。`FRoadSectionLaneParam` 的车道编号、类型和宽度声明保留。`m_RoadConnectionInfo` 从 `0x08A0` 移至 `0x0968`。[道路及横断面声明](reflection-anchors.tsv)
- `GetCrossSections`、`GetCrossSection`、`OnCrossSectionKeyChanged`、`OnCrossSectionTypeChanged`、`GetCrossSectionKey`、`GetRoadsNeedSync` 和 `SubmitDualRoads` 在两版头文件中均可定位。CXX 转储把若干函数打印成 `void`。新版对象转储第 53127、53131、53362 行分别记录模板列表、单模板和道路模板键的 ArrayProperty、StructProperty、StrProperty 返回值。[接口索引](reflection-anchors.tsv)
- 两种连接提示属性的所属类是 `URoadGeoEditComponent`。新版保留 `m_DirectConnectTips`，移除 `m_SeparateConnectTips`、`m_SelectedSeparateConnectTip` 和类型 `FSeparateConnectTipData`。`ARoadBuildingActor.SeparateRoad` 消失，出现 `LaneOffsetRoad(bool bClicked, bool bHead)`。枚举槽位 7、8 从 SeparateHead/Tail 变为 LaneOffsetHead/Tail。仅静态证据无法确认两个函数行为等价。[编辑器差异](header-diff.tsv)
- Lua 检查的建造操作数值 0、1、2、5 和关卡操作数值 8 在对应枚举中保留。新增车道类型 `LANE_TYPE_INTERSECT_EDGE = 22`。WP2 的 `native_cross_section` 只映射七个编号，会跳过 22。调用方如需完整的原生枚举，应使用 WP5 的原生字段读回。[枚举对照](reflection-anchors.tsv)
- `UDSMessageWidget.ShowMessageBox` 和 `UDSTipsWidget.Warning` 保留原参数。Lua 用于关闭弹窗的 `OnAnimationCloseFinished` 在新版对象转储中属于蓝图 `UI_MessageBox_C`。本次离线对照能确认声明和命名，调用效果、提示触发和存档语义仍需运行时证据。[提示声明](reflection-anchors.tsv) · [蓝图及调用位置](lua-coverage.tsv)

## 原始转储指纹

文件相对于主工作树的 `probe/dumps/`。表中 source 行号从 1 开始。

| 文件 | SHA-256 |
| --- | --- |
| DSGame.hpp | `031a1a275eec064aaebcbe9aa0ed89a592dc113629986205bec000eaf551554f` |
| DSGame_enums.hpp | `d5a3ad6d7062ca941228cbead6d3f837ada5c148ef00d44cba922099fe36d072` |
| 7ead11e2/DSGame.hpp | `78eed97c7cdc792b46b03f4d90129717fdba9e4b51fd889104722c9a31a4c400` |
| 7ead11e2/DSGame_enums.hpp | `92fd2eb54b8194f57cb23730c40c6ea1fb028a7cc47a5a839622e1ee9d6516fe` |
| 7ead11e2/UE4SS_ObjectDump.txt | `beeb202f76878aff278effba0a0164c3a6dc6e5924181361be55c09ff50095f8` |
