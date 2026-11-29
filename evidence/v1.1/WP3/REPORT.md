# WP3 原生结构物读回

离线开发分支 `v1.1/wp3`。当前接通了 `road_structure_get` 的 Lua 读取、桥接路由、构建能力、MCP schema 和模拟桥接。公开工具由开发分支的 30 项增至 31 项，状态和工具列表一致。实机验收仍按计划排在 WP2 写入验收后。[协议](../../../docs/PROTOCOL.md#单位与参数) · [schema](../../../docs/protocol-schemas.json)

- 以 WP1 实机区段为样本，夹具覆盖原生左右侧的路基、桥梁、全路隧道和米制起终里程。保留桥梁预设键 `None` 和 `BRG_RAMP_STD`，保留零值隧道、洞门类型。合成夹具另覆盖桥梁行的 `IsCulvert`。专用涵洞数组的里程和分侧未校准。[WP1 原生样本](../WP1/live/REPORT.md#桥隧分层与占地) · [结构读取夹具](../../../src/bridge/tests/road_structure.lua)
- WP1 的自动与手工区段来源由具体动作确认。单独读取结构数组未取得逐行来源依据，因此 `origin` 返回 `unavailable`。空数组贡献零行，读取失败的数组及缺失字段各有对应的 `unavailable`。数组解析中断时保留成功读取的其他数组。
- 分支离线桥接 18/18、RoadKit 1/1、MCP 68/68。本包当前缺实际桥隧 MCP 读回、编辑、原生拒绝、撤销与检查点结构物差异验收。[离线结果](structure-read-offline.txt)
