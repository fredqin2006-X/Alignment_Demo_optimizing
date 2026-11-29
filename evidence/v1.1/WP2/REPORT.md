# WP2 纵断面接入

当前已在百里坦途实机验证 `road_profile_get` 和重载后的纵断面核对。纵断面写入事务与其撤销仍待验证。开发工作树为 `build/v1.1-wp2`。实机使用 `1.1.0-dev`，游戏构建 `5.8.4-58902052`，桥接 DLL SHA-256 为 `0464BD3316162E0653EBF9E2C2E9B23E8980647E3189BE448E4466826B89BD90`，实际部署的 Lua、MCP 服务端和 EXE 哈希见本轮握手证据。[制品哈希](receipts.jsonl#L1) · [构建状态](receipts.jsonl#L4)

- 发布契约和实机 `tools/list` 从 29 项增至 30 项，新增 `road_profile_get`。实机列表逐项匹配 `game_status.capabilities`。读取只在已适配的 EXE 和 MapLevel05 开放。[实机工具列表](receipts.jsonl#L5) · [协议](../../../docs/PROTOCOL.md#单位与参数)
- 隔离新档道路 0 以现有 `road_create` 原生建路路径创建。两端标高读得 2000 和 2800 cm，实际长度 60494.6372 cm，单段坡比 0.013224312710637。查询不存在的道路返回 `E_NOT_FOUND`。样本的独立半径读回标为 `unavailable`。[建路与读取](receipts.jsonl#L17) · [截图](001-view_screenshot.png)
- 槽 1 保存并重载，得到 `topology: verified`，纵断面点列、切线、段系数及插值模式逐值相同。离线夹具单独改动纵断面切线时识别 `longitudinal_profile` 差异，缺少原生模式字段时报告该项不可用。[重载与再读](receipts.jsonl#L21) · [存档哈希](profile.json) · [夹具](../../../src/bridge/tests/reload_checkpoint.lua)
- 离线桥接 17/17、RoadKit 1/1、MCP 68/68。实机验证后卸载开发版，安装前后基线均为 0/0/0，EXE SHA-256 一致，游戏与项目管道均已关闭。[离线结果](profile-read-offline.txt) · [卸载后基线](clean-after.txt) · [终态](final-state.json)

## 原生新增变坡点试验

在五次隔离新档试验中，前三次分别用程序设置道路选区、进入模式 13、先在游戏界面选路后进入模式 13，原生 `CanOperate(14)` 都返回 `false`，试验在加点前停止。第四次通过游戏原生按钮进入模式 14，`CanOperate(14)` 仍返回 `false`，但 `AddElevationPoint(false)` 预览、`AddElevationPoint(true)` 加点与原生提交均成功。该函数的返回值不足以判定加点能力。[前四次原生样本](native-add-trials.jsonl#L1)

第五次在游戏界面选中道路 0 后，由桥接探针切换模式 13、14，调整游戏视口指针并调用原生加点和提交。点列从 2 个变成 3 个，新增点读回为 K301.5538、Z23.9878 m。同步标记仅含道路 0，提交后标记清空并退出选区。槽 2 重载返回 `topology: verified`，点列和系数逐值一致。原生模式切换、加点、提交及重载这条路径已经实测。起始选路仍经游戏界面，接入正式工具前还需验证自动选路，以及移动变坡点、调整半径、删除和撤销的完整事务。[第五次原生及 MCP 复核](native-add-trials.jsonl#L5) · [最后一次收尾](native-add-final-state.json)

WP2 正式写入验收仍未达成。已证实的加点从既有纵断面取初始高程。对已有主线交叉段改高程还依赖原生控件的轴向拖动。WP1 确认了同一控件的开始与结束回调，独立证据复核确认截图和事件未记录可靠的拖动输入及捕获状态。反向分析工具已核对当次 EXE 身份，三处符号引用查询在客户端 300 秒期限内均未返回。当前公开能力以 `road_profile_get` 为准。[WP1 事件证据](../WP1/live/observations.jsonl#L107)
