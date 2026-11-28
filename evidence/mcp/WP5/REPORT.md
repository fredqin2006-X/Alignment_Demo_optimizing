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


## 整路模板应用候选版

游戏构建为 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`。WP1 静态记录显示，原生调用与确认回调分别在 RVA `0x57ee79b` 和 `0x57baa7d` 读取 `m_Core.EditRoadId`。备份前后用原生 getter 复核目标和空闲状态，在确认时再次验证。桥接临时写入原生选择的道路 ID 和几何下标，保留操作模式。操作结束时，仅在原世界、原编辑器、道路和几何选区仍匹配且没有拖动或弹窗时恢复临时选择。[静态指令](../WP1/static/g1-cross-section/native.tsv) · [字段与 UI 调用](../WP1/static/g1-cross-section/replay.txt)

主线实测 `run-MaIzBN` 读到唯一的道路 0，长 320.382499 m，六车道，模板为 `EXPWY_6L_34.5m`，匝道连接为空。预检通过。提交创建空槽备份“百里坦途_05_02”，游戏显示标题“切换横断面”、正文“是否切换横断面”。早期候选版取消了确认。该回执缺少触发字段，因此只能确认取消发生，不能从此次观测确定是哪条引用。相关行、原文件 SHA-256 和回执已存档。[实测节选](apply-first-live.json)

`35cf6b6` 在确认和同步前区分引用目标。对唯一已提交且唯一可见的道路，可接受本路 ID、同一 Actor 的车行方向、空管理器条目及指回本路的默认连接。另一条已提交道路、显式范围外 ID、活动匝道、非空关联或待处理队列会限制确认。新错误数据包含原生字段、actor/core ID 列表及可用的引用或条目数。游戏先行校验并显示的拒绝继续由 WP4 关联至同一请求。成功需得到目标道路的原生键、actor 车道和道路详情，并核对范围外的道路。[Lua 回归](../../../src/bridge/tests/apply_template.lua) · [WP4 捕获](../WP4/REPORT.md)

正式 `src/bridge/build-contracts.json` 保持验收前配置。测试构建使用 `-DALIGNMENT_BUILD_CONTRACTS=<临时 JSON 绝对路径>`，从正式表复制后仅向本构建的 `features` 增加 `cross_section_apply`。候选 DLL 位于本工作树 `build/apply-candidate/alignment_native.dll`，配套 Lua 位于 `src/bridge/lua`。默认及候选构建各通过 11 项 CTest，MCP 的 30 项测试通过。整路应用成功、拒绝原文和保存重载的实机验收由主线负责。[产物与来源 SHA-256](apply-hashes.txt) · [默认 CTest](apply-default-ctest.txt) · [候选 CTest](apply-candidate-ctest.txt) · [MCP 测试](apply-mcp-test.txt)

主线实机随后证实独立道路的六车道改四车道及单向匝道拒绝，正式构建契约在 `134d16c` 登记整路应用。[实际确认与结果](run-KwE6Gv/receipts.jsonl) · [拒绝原文](../WP4/run-rq3bXc/receipts.jsonl)
