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

### 写入与重载

```powershell
node dist/write-scenario.js --write
# 使用已确认的游戏拒绝样例替换默认探测
node dist/write-scenario.js --write --cases C:\path\to\confirmed-cases.json
```

1. 启动器比对安装目录的 EXE 哈希，用独占锁和空目录启动新的 `-UserDir` 游戏进程。它检查该进程使用的绝对路径、独立目录下生成的游戏文件，以及命名管道服务端的 PID。每个游戏进程独占一条转发连接；断线后无法改连其他游戏。
2. 进入关卡后，脚本先记录实际读回。只有目标关卡、`executable_verified`、`allow_write` 和所需能力全部满足时才提交。脚本先在空槽生成基线，打开道路工具，选择 `EXPWY_6L_34.5m`，随后创建道路、读取建成道路的横断面、切换编辑器活动模板并选回参考模板、创建分流，核对道路与连接并保存。
3. 脚本把最终手动槽和本次配置复制到独立的 `reload-user`，校验 SHA-256，再启动新地图并确认目标道路尚未出现。脚本打开暂停菜单的读档页，按存档文件中的槽号点击一次对应行的载入箭头。最多轮询 60 秒等待目标道路出现。随后核对槽位哈希、道路编号、模板、车道数和匝道连接。道路长度、三维端点和匝道连接里程允许 5 cm 误差，中间控制点允许 20 cm，重新采样后仍需按顺序保留控制点。通过后再验证删除和撤销。
4. 每次显式保存必须返回一个此前为空的手动槽，文件出现在 `Saved/DSRecord/Archive/Level_5` 后才记录哈希。游戏报错或存档槽用尽时结束本次写入，保留现有回执。关闭游戏失败时，检查控制台报告中记录的进程，再正常退出测试游戏。

### G1 工具与原生拒绝

场景使用 `cross_section_get(road_id)` 读取已经提交的道路，`cross_section_templates` 枚举目录，`cross_section_select(template_key, dry_run)` 选择编辑器的活动模板。脚本切换到目录中的另一个模板，再选回 `EXPWY_6L_34.5m`；两次都通过 MCP 核对原道路的横断面和道路详情。最后保存的道路横断面会与重载后的读回对照。活动模板选择只按编辑器操作记入验收。

写入使用 WP3 的构建契约和 WP5 的 G1 工具。运行后的 `tools.json` 保存服务端公布的 schema，`receipts.jsonl` 记录实际能力、模板目录和选择回执。活动键通过 `cross_section_select` 回执的 `selected_key` 核对。

最后的原生拒绝用例默认尝试沿本次新建的主路重复建路，真实结果由游戏决定。若游戏接受、桥接提前拒绝，或未捕获原文，验收都记为未达成。可通过 `--cases` 提供 JSON 对象，其 `rejections` 是由 `{"tool": "road_create", "args": {...}}` 等已确认样例组成的数组。工具可选 `road_create`、`road_diverge` 或 `cross_section_select`。有道路目标的参数用字符串 `"$road"` 引用本次创建的主路。空数组表示跳过拒绝验证。

脚本要求 MCP 返回 `E_GAME_REJECTED`，核对原文和对应的来源记录，再次读取路网并保存回执。游戏意外接受时立即停止。窗口截图供人工逐字对照。

### 结果与退出码

每次运行的证据在 `evidence/mcp/WP7/run-*/`。`summary.json` 分别列出成功调用、跳过原因和失败项；`receipts.jsonl` 记录参数、MCP 回执、存档名和哈希。PNG 来自 MCP，JPG 来自测试窗口。实际存档仅在 `build/wp7-runs/run-*/`。

退出码 0 表示请求的只读采集或完整写入场景通过。退出码 2 表示采集出错或写入验收仍有缺项。参数、EXE 哈希或独占锁检查在运行开始前失败时返回 1。启动器异常退出留下的用户临时目录锁文件 `alignment-wp7-session.lock` 内含场景进程 PID；确认该进程和测试游戏均已退出后，可移除残留锁并启动全新会话。
