# WP3 原生桥隧读写验收

候选运行于 Steam build 26976905 的百里坦途 (`MapLevel05`) 隔离新档。Shipping EXE 的 SHA-256 为 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`。命中的开发版工具从 WP2 的 31 项增至 33 项。新增 `road_structure_get` 和 `road_structure_set`。工具枚举与同次运行的 `game_status.capabilities` 一致。候选 `alignment_native.dll` 的 SHA-256 为 `2D7D1FE52A8930CD0B6017CCE69F3C18EB37B992D14F3D1D7AE34BC3130822D7`，其余制品校验值见回执首行。[协议](../../../docs/PROTOCOL.md#单位与参数) · [schema](../../../docs/protocol-schemas.json) · [同轮制品和工具枚举](write-live/receipts.jsonl#L1)

## 原生事务与读回

`road_structure_get` 从已注册原生道路对象取左右分侧路基、桥梁和全路隧道。样本里程单位是 m。桥梁键保留 `None` 或实际预设，隧道保留类型和洞门类型，样本值均可为零。桥梁行带 `IsCulvert` 时可辨识涵洞。专用 `DataRows_Culvert` 的分侧和区段尚未取得实机证据。原生数组读取失败时列出来源，其他可用数组照常返回。[WP1 原生样本](../WP1/live/REPORT.md#桥隧分层与占地) · [结构读取夹具](../../../src/bridge/tests/road_structure.lua)

新建道路提交中观察到的行标为 `native_auto`。经正式桥隧事务生成并读回的行标为 `native_manual`。已核实的本会话检查点重载保留区段来源。无法归因的行保留 `unavailable`。

`road_structure_set` 打开原生面板，使用当前建造视口按两处里程布点，并校对原生预览及提交后的道路范围。桥梁首点由原生起点桩号控件读回，隧道首点由原生预览网格读回。开发探针中直接调用管理器点击事件未落地，经游戏窗口布点后可以提交。正式候选未安装开发探针。

## 桥梁外观和里程

上层匝道的布置目标约为 K95–K308，连接两端路基并跨过下层匝道。`BRG_RAMP_STD` 在道路两侧均生成桥梁行。先前请求 K95–K308 时，原生返回约 K90.015–K312.597。最终候选按 K100–K303 布点，原生返回 K95.066–K307.933，两个端点相对布置目标均相差约 0.07 m。此次写入回执为 `partial`，记录了实际区段与调用里程的差异。下层匝道和挖方样本道路保持原区段。[首次写入](write-live/first-bridge.jsonl) · [最终候选桥梁写入与读回](write-live/receipts.jsonl#L41)

同轮设桥前后的俯视对照显示中心连续填方在桥梁区段退开。桥后斜视图显示下层路面在交叉处延续。可见的边坡区段位于两端桥头。文件位于 `build/v1.1-wp3/build/wp3-candidate-run/`。[截图回执与文件名](write-live/receipts.jsonl#L31) · [归档 SHA-256](write-live/runtime-archive.txt)

| 游戏截图 | SHA-256 |
| --- | --- |
| `top-view_screenshot.png` | `ff98dd9137fb35bd1c893d3e98c454dd7f5dfc338bee6c13cee32e7eac0d4c65` |
| `top-after-view_screenshot.png` | `4438d0900f87ecd11edcf487c06598bc952284e3ece06d3002b746f0e461960a` |
| `oblique-view_screenshot.png` | `fb501f7ccb997a498a66e257de70c2ba56250893e0bd8cd2d44bb4ec30186520` |

## 隧道与原生拒绝

挖方样本道路 2 请求 K78–K159。原生读回 K78.030–K158.717、类型 `0`、洞门 `0`，回执为 `applied`。对道路 0 的低挖方位置请求隧道时，游戏在预览阶段显示「仅能在挖方超过10米的段落布设隧道」。MCP 原样返回 `E_GAME_REJECTED`，原生等级未知，三条道路区段均保持原样。[隧道写入](write-live/receipts.jsonl#L65) · [原生拒绝](write-live/receipts.jsonl#L77)

## 撤销和检查点

检查点核对每条道路的原生结构物类型、分侧、数组、里程和可读预设。`edit_undo` 预检提示载入写前检查点。槽 2 重载 `topology: verified`，三条道路的结构读回逐项相同。槽 1 重载同样 `verified`，桥梁和隧道均恢复到写前状态。隔离档路径和存档散列见运行档案。[撤销预检](write-live/receipts.jsonl#L84) · [槽 2 重载](write-live/receipts.jsonl#L92) · [槽 1 恢复](write-live/receipts.jsonl#L100) · [隔离档案](write-live/profile.json) · [检查点夹具](../../../src/bridge/tests/reload_checkpoint.lua)

桥接 18/18、RoadKit 1/1、MCP 69/69。离线覆盖读取缺失、自动区段、部分生效回执和重载差异。安装前与卸载后均为 0 变更、0 缺失、0 新增。收尾核对 EXE SHA-256，游戏及桥接管道均已退出。[桥接](bridge-final.txt) · [RoadKit](roadkit-final.txt) · [MCP](mcp-final.txt) · [测试前基线](write-live/clean-before.txt) · [测试后基线](write-live/clean-after.txt)
