# WP2 纵断面接入

WP2 已实机验证 `road_profile_get` 和 `road_profile_set`。开发工作树为 `build/v1.1-wp2`。实机使用 `1.1.0-dev`，游戏构建 `5.8.4-58902052`。读取首轮 DLL SHA-256 为 `0464BD3316162E0653EBF9E2C2E9B23E8980647E3189BE448E4466826B89BD90`。下文的正式写入验收使用后续制品，两个制品及其运行分别由各自的首条握手记录绑定。[读取首轮](receipts.jsonl#L1) · [读写验收制品](write-live/receipts.jsonl#L1)

- 发布契约和实机 `tools/list` 从 29 项增至 30 项，新增 `road_profile_get`。实机列表逐项匹配 `game_status.capabilities`。读取只在已适配的 EXE 和 MapLevel05 开放。[实机工具列表](receipts.jsonl#L5) · [协议](../../../docs/PROTOCOL.md#单位与参数)
- 隔离新档道路 0 以现有 `road_create` 原生建路路径创建。两端标高读得 2000 和 2800 cm，实际长度 60494.6372 cm，单段坡比 0.013224312710637。查询不存在的道路返回 `E_NOT_FOUND`。样本的独立半径读回标为 `unavailable`。[建路与读取](receipts.jsonl#L17) · [截图](001-view_screenshot.png)
- 槽 1 保存并重载，得到 `topology: verified`，纵断面点列、切线、段系数及插值模式逐值相同。离线夹具单独改动纵断面切线时识别 `longitudinal_profile` 差异，缺少原生模式字段时报告该项不可用。[重载与再读](receipts.jsonl#L21) · [存档哈希](profile.json) · [夹具](../../../src/bridge/tests/reload_checkpoint.lua)
- 离线桥接 17/17、RoadKit 1/1、MCP 68/68。实机验证后卸载开发版，安装前后基线均为 0/0/0，EXE SHA-256 一致，游戏与项目管道均已关闭。[离线结果](profile-read-offline.txt) · [卸载后基线](clean-after.txt) · [终态](final-state.json)

## 原生新增变坡点试验

在五次隔离新档试验中，前三次分别用程序设置道路选区、进入模式 13、先在游戏界面选路后进入模式 13，原生 `CanOperate(14)` 都返回 `false`，试验在加点前停止。第四次通过游戏原生按钮进入模式 14，`CanOperate(14)` 仍返回 `false`，但 `AddElevationPoint(false)` 预览、`AddElevationPoint(true)` 加点与原生提交均成功。该函数的返回值不足以判定加点能力。[前四次原生样本](native-add-trials.jsonl#L1)

第五次在游戏界面选中道路 0 后，由桥接探针切换模式 13、14，调整游戏视口指针并调用原生加点和提交。点列从 2 个变成 3 个，新增点读回为 K301.5538、Z23.9878 m。同步标记仅含道路 0，提交后标记清空并退出选区。槽 2 重载返回 `topology: verified`，点列和系数逐值一致。原生模式切换、加点、提交及重载这条路径已经实测。起始选路仍经游戏界面，接入正式工具前还需验证自动选路，以及移动变坡点、调整半径、删除和撤销的完整事务。[第五次原生及 MCP 复核](native-add-trials.jsonl#L5) · [最后一次收尾](native-add-final-state.json)

加点从既有纵断面取初始高程。后续试验证实，桥接可在游戏线程选择道路、进入纵断面模式、匹配现有变坡点控件，并通过原生开始、拖动、结束回调更新高程。当前 `move` 动作修改标高，变坡点里程保持不变。改变里程可用删点和按新里程加点，再设置标高与半径。[原生回调起点](../WP1/live/observations.jsonl#L107)

## 正式写入验收

两个相交主线均在隔离新档创建。桥接工具列表从 30 项增加至 31 项，实机 `tools/list` 与 `game_status.capabilities` 逐项一致。槽 1 为写前检查点。道路 0 的中间变坡点由正式 MCP 工具创建、抬高、调整半径，随后在一次保存重载后通过同一工具删除。下层道路 1 的纵断面在上层编辑后逐值一致。[实机工具清单](write-live/receipts.jsonl#L5) · [写前检查点](write-live/receipts.jsonl#L22) · [交叉示意](write-live/after-reload.jpg)

| 写入 | MCP 请求及结果 |
|---|---|
| 加点 | 目标 K302.4732 m，原生读回 K302.4045 m、Z23.9991 m，`applied` [回执](write-live/receipts.jsonl#L26) |
| 抬高 | 目标 Z31.9991 m，原生读回 Z31.8005 m，净增约 7.80 m，原生点里程保持 K302.4045 m，`applied` [回执](write-live/receipts.jsonl#L30) |
| 半径 | 请求 2491 m，原生读回 249100 cm，点列与标高保持，`applied` [回执](write-live/receipts.jsonl#L34) |
| 撤销预检 | 返回 `E_GAME_STATE`，原文为「最近的道路编辑无法完整撤销，请载入编辑前的检查点」 [回执](write-live/receipts.jsonl#L36) |
| 保存重载 | 槽 2 返回 `topology: verified`，点、段、插值模式及半径逐值相同 [回执](write-live/receipts.jsonl#L40) |
| 删除与恢复 | 删除中间点后回到 2 点，随后重载槽 2 恢复到 3 点以及 2491 m 半径，`topology: verified` [删除](write-live/receipts.jsonl#L58) · [恢复与逐值校验](write-live/receipts.jsonl#L60) |

诊断轮曾因服务端 schema 漏收 `backup: null` 而报回执格式错误。已用原操作 ID 取到成功加点回执并修复 schema。该轮首次抬高存在约 0.34 m 偏差并返回 `partial`。修订后通过原生指针位置反馈在提交前校准，实机验收各动作生效。删除使用原生变坡点控件回调。槽 2 初次重载后，测试脚本再次切换道路栏把它收起，删除预检拒绝。重新打开原生道路栏后删除和恢复均按预期完成。[诊断原始回执](write-live/diagnostic-receipts.jsonl) · [最终轮预检及恢复](write-live/receipts.jsonl#L47)

完整离线桥接 17/17、RoadKit 1/1、MCP 68/68。夹具覆盖纵断面读回缺失、检查点差异及原生提示原文。最终实机前后 Steam 安装基线 0/0/0，EXE 哈希一致，测试游戏及管道均已关闭。[最终离线结果](profile-write-final-offline.txt) · [部署收尾](write-live/final-state.json) · [清洁基线](write-live/clean-after.txt)
