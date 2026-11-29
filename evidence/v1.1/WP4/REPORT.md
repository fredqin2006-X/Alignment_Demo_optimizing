# WP4 交叉几何事实验收

`road_crossings` 用两条原生道路边线的横向偏移恢复参考线采样，在相邻采样点之间求交点和各自里程，从原生纵断面分段系数计算标高。两条道路均需在交点处继续延伸。输出原生结构物类型及分侧，坡脚多边形和面积为 `unavailable`。`design_review` 仍使用游戏原生证据，只在覆盖说明中给出几何工具名。两份实机样本使用同一开发候选，桥接 DLL 的 SHA-256 为 `b18af0ae19a3655d0f1d6f0a4c06caa8d8533394d02aedad2c59a1f6bcd8a382`。[协议](../../../docs/PROTOCOL.md#单位与参数) · [离线夹具](../../../src/bridge/tests/road_crossings.lua)

## WP3 桥梁样本

以只读安装启动百里坦途隔离档，复制 WP3 槽 2 并按原 SHA-256 核对。道路集合 `0,1,2` 和交点附近的范围框均返回一个交点 `(651.278, −299.701) m`。道路 0 在 K194.796，参考线标高 27 m，左右侧均为原生桥梁。道路 1 在 K190.370，参考线标高 13 m，左右侧均为原生路基。按返回顺序，高差为 −14 m。俯视图中的交点与斜视图中下层匝道穿过桥下的位置一致。[道路集合回执](bridge-live/receipts.jsonl#L18) · [范围框回执](bridge-live/receipts.jsonl#L21) · [原生审查覆盖](bridge-live/receipts.jsonl#L20)

截图保存在 `build/v1.1-wp4/build/wp4-runs/bridge/`。`001-view_screenshot.png` 是俯视图，SHA-256 为 `a88941bb263752b738a72fabd3579077e1a865ceb0b4fcb2daf411a6574fb774`。`002-view_screenshot.png` 是斜视图，SHA-256 为 `78d3d7f71d2f74bf044c7ecef5c67e7215dab070e604f5de245d82fd1ba9c5f1`。[截图回执](bridge-live/receipts.jsonl#L23) · [隔离档案和散列](bridge-live/profile.json)

## v1.0 全互通样本

将 `turbine-lower-south-feeder` 的槽 6 复制到新隔离档，以只读安装打开。源档和副本的 SHA-256 均为 `be31f0503c65a34aa613701577ea1207e93116bcf001aed005c8fbd086fb0e88`，读取前后哈希一致。查询加载后的 50 条道路，返回 27 处交点，`unavailable_roads: []`。[原档记录](../../v1.0/Turbine/turbine-lower-south-feeder/acceptance.json) · [复制散列](turbine-live/receipts.jsonl#L2) · [道路列表](turbine-live/receipts.jsonl#L17) · [交点回执](turbine-live/receipts.jsonl#L18)

按返回点位逐处重定位镜头并复核 27 张俯视细图。各点均落在对应道路的可见交会位置。主线 12/13 在 `(141.74, 1.34) m`，高差为 −21.64 m，本轮原生读回道路 12 两侧桥梁、道路 13 两侧路基。27 个点中有 6 个读到了上层原生桥梁行，其余 21 个的上层读回为路基。道路 2/28 的参考线标高差为约 0.04 m。俯视核对覆盖位置，结构类型取原生记录，实际坡脚重叠面积无读回。各点道路号、坐标、截图文件和散列见索引。[逐点截图索引](turbine-live/crossing-frames.jsonl) · [原生结果](turbine-live/receipts.jsonl#L18)

原始截图位于 `build/v1.1-wp4/build/wp4-runs/turbine/`。总览 `001-view_screenshot.png` 的 SHA-256 为 `a7f2739865937988d4ab41fa8bce4291c94712194bacd2fe56ce4bc82dc9a43d`。`qa-01.jpg`、`qa-10.jpg`、`qa-19.jpg` 对照各张原图，圆环标示镜头中心附近。截图索引中的坐标以 MCP 回执为准。[运行样本档案](turbine-live/profile.json) · [截图归档](runtime-archive.txt)

## 离线测试

桥接 19/19、RoadKit 1/1、MCP 69/69。夹具覆盖折线分段点处去重、相交、不相交、端点相接、多路与缺失数据。安装前和卸载后各为 0 变更、0 缺失、0 新增。EXE 散列一致。[全量离线日志](offline.txt) · [前基线](clean-before.txt) · [后基线](clean-after.txt)
