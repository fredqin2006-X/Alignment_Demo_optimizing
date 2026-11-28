# v1.0 WP4 离线开发报告

## 撤销边界

- 分流、合流及已确认的整路换模板完成后，桥接登记最近一笔编辑的撤销限制。缺少原生历史记录或匝道完整连接读回时也保留限制。`edit_undo` 的真实请求和 `dry_run` 均返回 `E_GAME_STATE` 并指向编辑前的检查点。拒绝发生在存档槽检查和原生撤销、删除之前。
- 建路仍可走原生撤销或已有的隔离删除回退。已进入执行阶段的历史撤销仍可返回 `effect: "partial"`、恢复字段和当前读回。工具描述提示分流、合流及整路换模板前调用 `game_save`，确认 `checkpoint.available` 为 `true`。

## 离线验证

- Lua 桥接夹具覆盖分流、合流、具有及缺少原生历史的整路模板编辑。带 `backup: "slot"` 的真实和预检撤销都被拒绝。原生道路对象、连接、模板和槽位保持原样。建路撤销及历史部分恢复仍通过。[匝道读回夹具](../../../src/bridge/tests/ramp_readback.lua) · [模板夹具](../../../src/bridge/tests/apply_template.lua) · [建路撤销夹具](../../../src/bridge/tests/scoped_undo.lua)
- `road_create` 和 `road_diverge` 的合成拒绝在 Lua 中经真实预览清理和原生消息采集逻辑，在 MCP 中经内存传输进入正式工具处理器。夹具检查前后道路读回、空槽、结构化回执、文本与原始空白和换行。旧的部分撤销场景检查拒绝后的主线、匝道及待处理反馈，另用已进入执行阶段的回执夹具覆盖部分效果报告。[Lua 拒绝夹具](../../../src/bridge/tests/missing_preview.lua) · [MCP 内存夹具](../../../src/mcp-server/tests/wp4.test.ts)
- 原生桥接构建和 TypeScript 编译通过。CTest **15/15**，无命名管道的 Vitest **41/41**。[离线输出](offline-tests.txt)

## WP2 集成发现

- 本分支基线 `f24d575` 的提交版 `docs/protocol-schemas.json` 与运行时 schema 有差异，涉及 `game_status.available_save_slots`、写回执 `checkpoint`、`game_save.saved` 及检查点重载和操作查询的拓扑字段。主持方后来在 `main` 的 `2f3fc67` 提交了重新生成的检查点快照。
- 早期严格校验拒绝了 Lua 差异项中的 `ramp_road_id`、`expected` 和 `observed`。集成时已对齐三项并增加回执断言。[Lua 差异生成](../../../src/bridge/lua/road_edit.lua) · [TypeScript 差异校验](../../../src/mcp-server/src/tools.ts)

## 实机复验

百里坦途新档中，分流、合流、整路换模板后的 `edit_undo` 在 dry-run 和正式调用均返回 `E_GAME_STATE`。使用 `backup: "slot"` 复验，前后道路及横断面快照相同，空槽数量无变化。独立建路后撤销恢复了写前道路快照。[同一会话回执](live/receipts.jsonl)

原生提示与 MCP 文本逐字核对了短出口“匝道长度不足”、短入口“前方长度不足：110.096 - 98.563”和横断面拒绝“匝道不能单向切换双向”。两个匝道的写入已生效，审查报告待处理。横断面操作为 `E_GAME_REJECTED`，道路与横断面前后保持一致。建路及分流的拒绝覆盖限于离线夹具。[原生事件](live/native-events.jsonl) · [隔离档及窗口截图哈希](live/profile.json) · [共用安装收尾](../WP3/clean-after-a.txt)
