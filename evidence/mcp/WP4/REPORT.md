# WP4 原生游戏提示

离线实现与回归测试通过。游戏内验收未达成。本次仅在 `mcp/wp4` 工作树构建和测试，未启动或连接游戏，未安装桥接，未创建存档。

## 构建与来源

- 工程基于 `9c36792`，包含 WP2 的 `cf12cc8` 和已合入的 WP3 版本契约。已测 Shipping EXE SHA-256 为 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`。另记录了 Win64 Release DLL、提示模块、WP1 对象转储和钩子日志的哈希。[SHA-256 清单](SHA256SUMS.txt) · [编译输出](bridge-build.txt)
- WP1 对象转储给出了 `DSMessageWidget:ShowMessageBox(FText, FText, bool)`、`DSTools:Warning(FString, FString)`、`OnUserConfirmed(bool)` 和蓝图关闭回调。WP1 日志给出了消息框钩子注册成功、旧警告路径查找失败的记录。该日志没有正确警告入口的回调实参。[转储和日志摘录](hook-evidence.txt)

## 回执与弹窗

真实提交从游戏线程开始处理时开启捕获，跨编辑帧保留。读取、预检、过期请求和请求之间的提示不触发弹窗处理。成功返回 `game_messages`。失败时以最后一条警告或单按钮消息框作为拒绝候选，保留原文、来源和原始字段。确认问题保留在历史里。已观察到未生效的保存、删除、起点或接续读回附 `before` 和 `after`；状态未知的超时保留超时语义。单按钮消息框和警告在真实游戏中的拒绝语义仍需实测。[提示模块](../../../src/bridge/lua/game_messages.lua) · [原生读回](../../../src/bridge/lua/road_edit.lua)

单按钮框调用游戏的确认和关闭回调。双按钮框只有在一次同步 `RemoveElement` 产生唯一的新框、当前可见实例匹配且编辑器仍指向请求道路时才确认。其余捕获到的双按钮框取消。已被玩家处理、已失效或无法识别的框不会被追认。每次自动答复在对应提示的 `dialog_action` 中记录。[弹窗与请求隔离测试](../../../src/bridge/tests/game_messages.lua)

在管道输出处按完整 JSON-RPC 帧计算 4 MiB，包括请求 ID 和 JSON 转义。超过限制时优先保留拒绝文本与来源，历史保留最新部分，按 UTF-8 字符边界取前缀，并标记 `data.truncated`。[原生帧测试](../../../src/bridge/tests/response_frame.cpp) · [协议](../../../docs/PROTOCOL.md)

## 验证

| 检查 | 结果 |
|---|---|
| 桥接 CTest，含真实 Lua 派发器、异步保存、静默读回、下一请求、弹窗所有权和完整帧大小 | 6/6 通过。[测试输出](bridge-tests.txt) |
| MCP 输出 schema、模拟管道、拒绝原文与 structuredContent | 10/10 通过。测试字符串用于验证序列化。[测试输出](mcp-tests.txt) |
| roadkit CTest | 1/1 通过。[测试输出](roadkit-tests.txt) |
| 三种真实游戏拒绝逐字对照、截图与回执，真实静默未生效和处理弹窗后的下一次写入 | 未达成。由用户负责实机验证，尚缺这些回执。该分支纳入的版本契约对上述 EXE 开放的写能力列表为空。[版本契约](../../../src/bridge/build-contracts.json) |
| 文档链接 | 历史报告中两处链接仍指向 WP2 删除的 standards/SOURCES.md。[链接检查](links.txt) |

## 选中道路与警告关联复验

在集成基线 `be40452` 上，带原生警告的拒绝路径现在要求同一代请求中出现逐字节相同的新界面正文，并有未生效的读回或明确的原生保存失败。错误保留读回、备份、原始警告类型、界面来源和标题，按观察顺序附已配对的警告和所有保留的可见提示。成功、超时、确认问题、跨请求提示、预先显示的提示以及只有日志的警告均不触发提升。[捕获与判定](../../../src/bridge/lua/game_messages.lua) · [模板选择集成测试](../../../src/bridge/tests/select_template.lua)

指定道路的原生换断面调用可通过 `scoped_operation(road_id, target_matches, visible_dialog, invoke)` 授权唯一的新确认框。调用前和确认时分别核对选区。已定位的三条 ShowTip 分支允许通过经验证的调用范围、实际显示正文、同一道路未变的模板键来关联。字符串仅用于比较，错误正文取自控件。[静态证据](../WP1/static/g1-cross-section/native.tsv) · [作用域回归](../../../src/bridge/tests/game_messages.lua)

离线结果为桥接 CTest 10/10、MCP 29/29。此次未连接或启动游戏。真实语言、实际拒绝界面与回执仍待实机逐字对照；WP5 负责 apply 工具的集成测试。新提示若在采样间隔内消失且未触发可用回调，可能漏采。超过 4 MiB 关联预算、已被逐出或无法完整解码的警告不能佐证拒绝。重复同文事件按出现顺序一对一配对，游戏没有提供跨钩子的事件标识。[桥接测试](rejection-tests.txt) · [MCP 测试](rejection-mcp.txt)
