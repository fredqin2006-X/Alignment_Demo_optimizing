# WP5 原生横断面接入

主持方已在游戏中成功调用三个工具。主工作树 `evidence/mcp/WP5/live.jsonl` 第 1、2 行分别读回 86 个模板、道路 0 的 17 条车道记录。`live-select.jsonl` 第 1–3 行记录预检通过、从 `EXPWY_6L_34.5m` 切换到 `EXPWY_4L_26m_100`、写前存档 `百里坦途_05_04`，以及道路 0 仍使用原模板。本分支记录了两份原始文件的 SHA-256 和逐行回执摘要。[实测回执索引](live-verification.json) · [构建和转储来源](g1-inputs.txt) · [转储字段](reflected-fields.txt)

建路提交后的连续选择曾被误判为编辑器忙，见 `live.jsonl` 第 3、4 行。修复提交 `548d51d` 接受空闲的 `EditGeo`（模式 1），只在 `Create`（模式 2）解释建路点击标志。预检、写入空槽前以及模板调用前均检查活动道路编号、拖动和弹窗，并逐道路调用 `GetRoadsNeedSync` 检查待同步项。完成备份后发现新编辑或待同步项时会中止，回执保留备份名。集成版 bridge 从头构建，CTest 9/9 通过。建路后直接选模板的实机复测由主持方在 WP7 完成。[选择回归测试](../../../src/bridge/tests/select_template.lua) · [修复后的 CTest 输出](selection-idle-ctest.txt)

| 工具 | 数据和作用范围 |
| --- | --- |
| `cross_section_templates {}` | 从引擎的 `GetCrossSections()` 返回全部模板，保留顺序、空键、重复行和隐藏行。21 个原生标量或文本字段覆盖价格、宽度、枚举、说明和护栏索引等数据。模板表达式保留原文。[协议](../../../docs/PROTOCOL.md) |
| `cross_section_get {"road_id":"0"}` | 在本地建造玩家所属世界定位道路对象，返回模板键和每条原生车道的编号、类型、宽高及护栏、标线、绿化带参数。同一世界出现同号对象时使用原生注册表消歧，仍有歧义则返回错误。[读取测试](../../../src/bridge/tests/cross_sections.lua) |
| `cross_section_select {"template_key":"EXPWY_4L_26m_100"}` | 调整新建道路的活动模板。空槽备份完成后复核编辑器空闲和原选择键，调用一次 `OnCrossSectionKeyChanged`，随后逐帧查询 `SelectedCrossSectionKey`，最多等待一秒。返回选中键、前一键、备份名和 WP4 捕获的游戏提示。可用 `dry_run: true` 检查前提。[选择测试](../../../src/bridge/tests/select_template.lua) |

WP1 记录包含 86 个模板。UI 钩子先记录 `EXPWY_6L_34.5m`，随后记录 `EXPWY_4L_26m_100`。道路 0 在第二次选择前、选择后和存档重载后均读回 `EXPWY_6L_34.5m`。已建道路替换模板和撤销替换仍缺少经验证的原生入口。[原始回执摘要及文件哈希](g1-inputs.txt)

本次为实测将 `cross_section_select` 单独登记在 `7ead11e2…` 的 `MapLevel05` 契约中，并沿用 `allow_write` 开关。若实测未通过，从该构建的 `features` 删除此项并重新构建 bridge，即可关闭此工具的原生写入。[版本契约](../../../src/bridge/build-contracts.json) · [DLL 和配套文件哈希](artifacts.txt)

Win64 Release bridge 已构建，CTest 8/8 通过。Lua 调度测试覆盖预检零写入、空槽不足、备份后编辑器变忙、成功选择、原生键未变和精确传回游戏拒绝文本。MCP 构建及 SDK/模拟桥接测试通过。SDK 会校验错误回执的结构化内容，因此工具列表的输出 schema 同时描述成功结果与错误对象，管道成功结果仍依原 schema 校验。[构建记录](bridge-build.txt) · [CTest 输出](ctest.txt) · [MCP 输出](mcp-test.txt) · [导出的协议](../../../docs/protocol-schemas.json)
