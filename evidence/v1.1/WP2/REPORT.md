# WP2 纵断面接入

当前已在百里坦途实机验证 `road_profile_get` 和重载后的纵断面核对。纵断面写入事务与其撤销仍待验证。开发工作树为 `build/v1.1-wp2`。实机使用 `1.1.0-dev`，游戏构建 `5.8.4-58902052`，桥接 DLL SHA-256 为 `0464BD3316162E0653EBF9E2C2E9B23E8980647E3189BE448E4466826B89BD90`，实际部署的 Lua、MCP 服务端和 EXE 哈希见本轮握手证据。[制品哈希](receipts.jsonl#L1) · [构建状态](receipts.jsonl#L4)

- 发布契约和实机 `tools/list` 从 29 项增至 30 项，新增 `road_profile_get`。实机列表逐项匹配 `game_status.capabilities`。读取只在已适配的 EXE 和 MapLevel05 开放。[实机工具列表](receipts.jsonl#L5) · [协议](../../../docs/PROTOCOL.md#单位与参数)
- 隔离新档道路 0 以现有 `road_create` 原生建路路径创建。两端标高读得 2000 和 2800 cm，实际长度 60494.6372 cm，单段坡比 0.013224312710637。查询不存在的道路返回 `E_NOT_FOUND`。样本的独立半径读回标为 `unavailable`。[建路与读取](receipts.jsonl#L17) · [截图](001-view_screenshot.png)
- 槽 1 保存并重载，得到 `topology: verified`，纵断面点列、切线、段系数及插值模式逐值相同。离线夹具单独改动纵断面切线时识别 `longitudinal_profile` 差异，缺少原生模式字段时报告该项不可用。[重载与再读](receipts.jsonl#L21) · [存档哈希](profile.json) · [夹具](../../../src/bridge/tests/reload_checkpoint.lua)
- 离线桥接 17/17、RoadKit 1/1、MCP 68/68。实机验证后卸载开发版，安装前后基线均为 0/0/0，EXE SHA-256 一致，游戏与项目管道均已关闭。[离线结果](profile-read-offline.txt) · [卸载后基线](clean-after.txt) · [终态](final-state.json)

WP2 的写入验收要求对已有主线通过 `road_profile_set` 改变交叉段标高，再核对保存、重载、原生拒绝和撤销预检。本轮读取样本通过建路产生，未达成该写入验收。
