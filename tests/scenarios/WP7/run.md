# WP7 新会话验收

在 Windows 上用 PowerShell 7 和已构建的 MCP 服务运行。游戏本体须已装入与该 MCP 协议配套的桥接。先正常退出游戏，运行期间将游戏窗口置于前台。每次启动都会创建新的测试用户目录。

```powershell
Set-Location src/mcp-server
npm ci
npm run build
npm test
node dist/write-scenario.js --read-only
```

只读模式验证菜单状态，按「开始 → MapLevel05 → 自由建造」进入新关卡，通过 MCP 确认关卡路径，再读镜头、道路、模板、地形、交通和截图。每次进入地图或载入存档后先在 `(0,0)` 探测地形，只有游戏返回 `E_GAME_STATE` 和原文“地形未就绪”时才继续轮询，限时约 45 秒。MCP 截图固定为 960×540。空地图会记录道路详情缺少目标。只读模式本身不提交编辑或手动存档；游戏自行产生的存档也会列入清单。

### 定向复现匝道拒绝

```powershell
node dist/write-scenario.js --ramp-rejection
```

在单独的新 MapLevel05 中依次创建六车道主线、右侧单向匝道，随后对该匝道请求主线的 `EXPWY_6L_34.5m`。主线从 `(0,-180,15)` 至 `(0,180,15)`，鼻端里程 100 m，两个匝道控制点为 `(0,-80,14)` 和 `(-100,160,15)`。编号取自创建回执，匝道另经主线的 `ramp_connections` 和 `cross_section_get` 确认。几何来自同构建的 [WP6 主线回执](../../../evidence/mcp/WP6/trial-writes.jsonl)及[匝道回执](../../../evidence/mcp/WP6/trial-ramp.jsonl)。

需要游戏和 MCP 都公布 `cross_section_apply`，该进程的能力契约和写开关允许调用。WP5 在原生编辑器空闲时自行准备并核对选区。遇到已选目标不合适时，脚本只在测试游戏窗口释放旧选择，必要时将镜头对准路身、点击一次，再做针对该 ID 的 `dry_run`。选择失败直接记录错误。通过预检后只提交一次。

脚本要求 MCP 的 `E_GAME_REJECTED` 原文逐字等于“匝道不能单向切换双向”，并核对 MCP 文本、来源记录、匝道车道参数和主线连接。PID 绑定的 `PrintWindow` 从提交前首帧开始，以 250 ms 为目标间隔持续 6 秒，期间不发出窗口输入。原始 JPG 位于 `build/wp7-runs/run-*/tip-*/`。本机 Windows 中文 OCR 最多复制两张命中回执原文的帧至证据目录，帧名、原始目录及回执以同一捕获编号关联。没有可识别帧时保留原始序列和 MCP 结果，屏幕原文验证记为待复核。

### 完整写入与重载

```powershell
node dist/write-scenario.js --write
node dist/write-scenario.js --write --cases C:\path\to\additional-cases.json
```

创建匝道后原生保存可能短暂不可用。写入前的 `dry_run` 仅在返回 `E_GAME_STATE` 且原文为“当前关卡不能原生保存”时轮询，间隔约 650 ms，限时 45 秒。实际写入只发送一次。每个派生目录只复制本次一个已核对 SHA-256 的手动槽和本次配置。以下槽位预算计入带入的存档及写前备份。

| 配置 | 操作 | 默认最多使用的手动槽 |
|---|---|---:|
| `user` | 保存空图、建六车道主线、保存主线检查点。在尚无匝道时应用 `EXPWY_4L_26m_100`，核对目标 ID、前后模板键、车道参数、几何与备份回执，再保存四车道状态。 | 5 |
| `network-user` | 载入六车道检查点，按 WP6 几何创建匝道并保存路网。另在该配置验证活动模板切换。 | 5 |
| `extras-user` | 成功换模板时载入并读回四车道状态，另建临时路测试撤销与删除。可选 `--cases` 在这里执行。 | 5，另计可选用例 |
| `reload-user` | 载入保存的六车道路网，核对主线、匝道连接及横断面。最后运行上述单向匝道拒绝。 | 2 |

重载先在空白地图确认目标道路还未出现，再进入暂停菜单的读档页，点击手动槽行中部 `x=.500`，等待后保存 `selected-slot` 截图，点击该行的载入箭头 `x=.651`。最多等待 60 秒让目标道路重新出现。道路端点、长度、匝道里程允许 5 cm 误差，中间控制点允许 20 cm。

`--cases` 的 JSON 对象可提供 `rejections` 数组，每项为工具名 `tool` 和参数对象 `args`。允许的额外工具为 `road_create`、`road_diverge`、`cross_section_select`。道路目标写作 `"$road"`。最终的匝道拒绝始终使用独立配置，一项可选试验失败会保留其错误。

### 结果与退出码

每次运行的证据在 `evidence/mcp/WP7/run-*/`。`summary.json` 分别列出成功调用、跳过原因和失败项；`receipts.jsonl` 记录参数、MCP 回执、存档名和哈希。PNG 来自 MCP，JPG 来自测试窗口。实际存档仅在 `build/wp7-runs/run-*/`。

退出码 0 表示所请求的只读采集、定向拒绝或完整场景通过。退出码 2 表示采集出错或写入验收仍有缺项。参数、EXE 哈希或独占锁检查在运行开始前失败时返回 1。启动器异常退出留下的用户临时目录锁文件 `alignment-wp7-session.lock` 内含场景进程 PID；确认该进程和测试游戏均已退出后，可移除残留锁并启动全新会话。
