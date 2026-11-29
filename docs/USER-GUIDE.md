# AlignmentBridge 使用手册

以下步骤使用 Windows x64、PowerShell 7 和本机 stdio MCP 客户端。桥接装在 Steam 游戏本体的 Win64 目录，测试存档放在仓库的独立用户目录。下列 PowerShell 示例在同一窗口、从仓库根目录运行。

## 构建和安装

安装 Node.js 20.19 或更高版本（含 npm）、Python 3，并准备好 Windows 的 `curl.exe` 和 `tar.exe`。首次构建会下载固定版本的 UE4SS、编译工具和 npm 依赖。仓库位置不同的机器应替换第一行。

安装正式版时检出发布标签，例如 `git switch --detach v1.1.0`。发布候选验收使用 G2 交接单记录的冻结提交。制品清单要求干净检出。`$release` 取 `./build/release/<VERSION>/manifest.json`，开发构建为 `1.1.0-dev`。

```powershell
Set-Location E:/Codex-bulid/Alignment_Demo_optimizing
$game = 'F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo'
$manifest = './tools/baseline/game-manifest.txt'
$release = './build/release/1.1.0/manifest.json'
./tools/release-manifest.ps1
```

构建成功后应有 `build/bridge/alignment_native.dll`、已解压的 `build/downloads/ue4ss/` 和 `src/mcp-server/dist/index.js`。退出游戏。首次安装在干净的游戏目录执行以下步骤，每次核验退出码应为 0。

```powershell
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Clean
if ($LASTEXITCODE) { throw '游戏目录与基线不符，请核对上面的差异' }
./tools/install-bridge.ps1 -Root $game -UE4SS ./build/downloads/ue4ss -NativeDll ./build/bridge/alignment_native.dll -ReleaseManifest $release
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Installed -ReleaseManifest $release
```

安装器在 `DSGame/Binaries/Win64/` 添加代理 DLL、UE4SS 和 `.alignment-bridge-install.json`。清单记录版本、读写模式、逐文件哈希与安装前已有的 UE4SS 路径。安装命令遇到外来的同名文件、残缺安装或不同版本和模式时停止并列出差异。`Installed` 模式核对游戏基线与安装清单，对指定的发布清单逐文件比对。

**需要道路写入时**，首次安装加 `-AllowWrite`。同版、同配置且文件哈希一致时重复运行会报告已安装。切换模式、升级或回退时先退出游戏并卸载，再安装目标制品并核验。

```powershell
./tools/install-bridge.ps1 -Root $game -UE4SS ./build/downloads/ue4ss -NativeDll ./build/bridge/alignment_native.dll -ReleaseManifest $release -AllowWrite
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Installed -ReleaseManifest $release
```

## 配置 MCP 客户端

在支持 `mcpServers` 的客户端中添加以下配置。对于分别填写传输、命令、参数和环境变量的客户端，选择 **stdio**，使用同样的值。若客户端无法从 PATH 找到 `node`，将 `command` 改为 `node.exe` 的绝对路径。两个绝对路径分别对应源码构建位置和实际安装游戏的位置。

```json
{
  "mcpServers": {
    "alignment": {
      "command": "node",
      "args": ["E:/Codex-bulid/Alignment_Demo_optimizing/src/mcp-server/dist/index.js"],
      "env": {
        "ALIGNMENT_SCREENSHOT_ROOT": "F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo/DSGame/Binaries/Win64/ue4ss/Mods/AlignmentBridge/screenshots"
      }
    }
  }
}
```

保存配置并重新加载该服务。客户端负责启动 Node，Node 以当前 Windows 用户连接游戏内的本机管道 `\\.\pipe\alignment-bridge-v1`。同一时间使用一个客户端会话。工具列表在游戏关闭时也可显示，实际连接以 `game_status {}` 的回执为准。

## 用新存档连接

```powershell
./tools/dev-env.ps1 -StartGame -GameRoot $game
```

1. 记下终端输出的 `Fresh test user directory`。该命令直接启动 Steam 安装目录内的 Shipping EXE，传入全新的 `-UserDir`（仓库下的 `build/test-user-<GUID>/`）。每次运行都会另建目录。
2. 到主菜单后调用 `game_status {}`，应返回 `mode: "menu"`。在游戏中选「开始」，新建「百里坦途」自由建造游戏。再次调用应返回 `mode: "level"` 和 `level: "/Game/Maps/Levels/MapLevel05"`。
3. 先调用 `camera_get {}`、`road_list {}` 和 `view_screenshot {}`。新地图的道路数组可以为空。需要横断面时调用 `cross_section_templates {}` 枚举原生目录。已有道路时，从 `road_list` 取字符串编号，例如以 `{"road_id":"0"}` 调用 `road_get` 或 `cross_section_get`。截图回执含路径，MCP 客户端还会收到 PNG 图像。
4. 写入前确认 `product_version` 与手上的制品一致，正式版 `v1.1.0` 返回 `1.1.0`（`v1.0.0` 返回 `1.0.0`），开发构建返回带 `-dev` 后缀的版本。同时确认 `contract_hit: true`、`level_supported: true` 和 `allow_write: true`。已连接时 `tools/list` 与当前 `capabilities` 一致。Steam 更新后，安装器和隔离启动脚本在未知 EXE 上返回 `E_VERSION_MISMATCH`。[版本契约](../src/bridge/build-contracts.json)

## v1.1 能力矩阵

Steam build 26976905 的百里坦途自由建造（`MapLevel05`）在写入开启、运行时交通读取可用时公开 34 项工具。`road_diverge.destination` 为实验性，其余限制见[已知限制](#已知限制)。正式版 v1.0.0 的工具清单见其发布记录。[协议能力矩阵](PROTOCOL.md#发布能力矩阵) · [v1.0 发布报告](v1.0/RELEASE-REPORT.md)

| 能力组 | 公开工具 |
|---|---|
| 基础能力（14） | `game_status`、`operation_get`、`camera_get`、`camera_set`、`camera_move`、`camera_orbit`、`camera_zoom`、`camera_focus`、`view_screenshot`、`road_list`、`road_get`、`terrain_sample`、`cross_section_templates`、`cross_section_get` |
| 契约扩展（8） | `design_review`、`feedback_ack`、`traffic_verify`、`road_evaluate`、`road_profile_get`、`road_structure_get`、`road_crossings`、`vehicle_trial_get` |
| 写入（12） | `cross_section_select`、`cross_section_apply`、`road_create`、`road_diverge`（`destination` 为实验性）、`road_merge`、`road_connect`、`road_delete`、`road_profile_set`、`road_structure_set`、`edit_undo`、`game_save`、`game_reload_checkpoint` |

## 在测试地图操作道路

先打开道路面板，选中原生模板，等待编辑器空闲，并使游戏窗口位于前台。调用 `game_save {}` 后，`saved` 表示原生存盘是否完成，`checkpoint.available` 表示能否通过 MCP 恢复。记下 `checkpoint.checkpoint_id`、游戏实际存档名（读到时）和槽号。手动档位于隔离用户目录的 `Saved/DSRecord/Archive/Level_5/Manual_<slot>.dsarchive`。

- **建路与编辑。** 从模板目录取真实的键、道路等级和设计速度，在当前可见建造区选择控制点，坐标使用米。先以 `dry_run: true` 调用 `road_create`，准备提交时移除该字段。预检只检查接入前提。G2 关闭严格预览，`dry_run` 只接受布尔值。提交后用回执中的 `road_id` 读取结果。分流、删除及撤销也按 `capabilities` 和各自的请求 schema 调用。[工具参数](PROTOCOL.md)
- **纵断面读回。** 在当前道路编辑已完成后调用 `road_profile_get {"road_id":"0"}`。点和段使用原生厘米坐标，段的坡度与系数单位见协议。保存重载后核对 `topology` 和 `topology_differences`，纵断面变动显示为 `longitudinal_profile`。[纵断面单位与字段](PROTOCOL.md#单位与参数)
- **纵断面写入。** 先保存可用检查点并取景，再调用 `road_profile_set`。例如以 `{"road_id":"0","action":"move","point_index":1,"elevation_m":32}` 修改第一个中间变坡点的标高。核对回执中的实际标高、里程和原生反馈。需要撤销时载入写前检查点。[原生编辑动作](PROTOCOL.md#单位与参数)
- **桥梁与隧道。** 调用 `road_structure_get` 查看路基和桥隧区段的原生里程、分侧与预设。保存可用检查点，将目标区段置于前台游戏建造视口后调用 `road_structure_set`。核对目标道路、原生反馈和实际区段。需要撤销时载入写前检查点。[结构物参数](PROTOCOL.md#单位与参数)
- **交叉几何。** 用 `road_crossings {"road_ids":["0","1"]}` 读取两条道路的平面交点、两路里程、参考线标高和原生结构物类型。也可传入世界坐标范围 `bbox`。参考线高差的方向按回执中两路顺序读取。结合俯视、斜视图复核桥下空间和坡脚占地。[几何事实字段](PROTOCOL.md#单位与参数)
- **横断面。** `cross_section_get` 返回已建道路当前模板键及原生车道数组。`cross_section_select` 选择随后新建道路使用的活动模板。例如，若目录含该键且状态开放该能力，可先传 `{"template_key":"EXPWY_4L_26m_100","dry_run":true}`。提交后的回执给出 `selected_key`、`previous_key` 和可选的备份名。第二阶段 WP1 在原生界面切换模板后，道路 0 在存档重载后仍为 `EXPWY_6L_34.5m`。[界面调用记录](../evidence/mcp/WP1/trace.txt) · [重载读回](../evidence/mcp/WP1/road-reload.jsonl)
- **给已有道路换模板。** 从 `cross_section_templates` 取游戏键，从 `road_list` 取目标 ID。对一条独立道路调用 `cross_section_apply`，例如 `{"road_id":"0","template_key":"EXPWY_4L_26m_100","dry_run":true}`。就绪后移除 `dry_run` 提交，从 `road`、`cross_section.lanes`、`previous_key` 和 `backup` 核对整路改动。若原生关联表中仍有其他道路的条目，范围守卫会取消确认并返回 `E_GAME_STATE`，删除其他道路后也可能遇到此情况。当前工具仅支持整路换模板。[成功回执](../evidence/mcp/WP5/run-KwE6Gv/receipts.jsonl) · [重载换模板与范围守卫实测](../evidence/mcp3/WP2/live/REPORT.md)
- **备份与读回。** 默认 `backup: "none"`，普通编辑返回 `backup: null`。需要保留写前版本时，在该次请求里传 `backup: "slot"`。七个手动槽都满时，显式备份会在提交前报错，默认编辑仍可进行。用 `road_get` 和 `cross_section_get` 核对目标道路及相邻道路。[七槽实测](../evidence/mcp3/WP2/live/REPORT.md)
- **恢复本次会话的检查点。** 将 `checkpoint_id` 作为 `save_operation_id` 传给 `game_reload_checkpoint`。`reloaded: true` 表示载入已发生。`topology: "verified"` 才允许续写。其他结果附逐项差异，通过 `operation_get` 确认读回，或在明确收到未验证结果后重载。在分流、合流和整路换模板前先建可恢复检查点，这三种操作的 `edit_undo` 会在修改前返回 `E_GAME_STATE`。
- **断线或超时。** 保留错误数据里的 `operation_id`。重新连接后将它传给 `operation_get`。先读 `receipt` 看原操作的结果，再读 `current_readback` 核对当前道路。实机测试的一次建路在客户端超时后已生效，重查可定位新道路，避免重复提交。[超时与重连记录](../evidence/mcp3/WP2/live/REPORT.md)
- **入口匝道与逐路评估。** `road_merge` 创建入口匝道。提交后从 `road_get` 核对驶入方向、主路和匝道编号及原生里程。用 `road_evaluate {"road_id":"0"}` 查看道路版本、UTC 读数时刻、原生质量、工程量和设计日志。`vehicle_trial_get` 为原生试验的只读状态工具，发布契约关闭试验启停。[评估接口](PROTOCOL.md)

## 连接两条道路的端点

1. 确认 `game_status.capabilities` 有 `road_connect`。调用 `game_save {}`，确认 `checkpoint.available: true`，记下 `checkpoint.checkpoint_id`。
2. 用 `road_get` 核对源、目标道路 ID 和两端。`head` 是参考线起点，`tail` 是终点。原生候选的源、目标 ID 和各自头尾标记必须精确匹配。可先加 `dry_run: true` 预检，随后去掉该字段提交。预检只确认提交前提，原生候选在实际调用时生成。

```json
{"name":"road_connect","arguments":{"from_road_id":"2","from_end":"tail","to_road_id":"3","to_end":"head"}}
```

3. 无匹配候选时，在错误的 `structuredContent.data` 查看 `submitted: false`。`cleanup_verified: true` 表示已核验原生选区清理和道路未变。值为 `false` 时先检查编辑器状态，必要时恢复写前检查点。
4. 提交后用回执的 `road_id` 读取连接段。有原生记录或车道路径时，`verification` 记录读回依据。只有连接段写入、车道路径缺失且无匹配原生连接记录时，按 `effect: "partial"` 处理。`verification: "native_road_visible"` 和连接段 ID 表明局部写入发生，回执保留捕获到的原生告警。先核对原生交通图、反馈和写前检查点，再决定如何继续。

`road_diverge` 的可选 `destination` 为**实验性**（U17）：至今没有两端连接均核实的样本，回执多为 `partial`。要连到另一条主线时，分别用 `road_diverge` 建出口、`road_merge` 建入口，再用 `road_connect` 接剩余路端。做实验时，`destination` 指定另一条目的主线，传其 `road_id`、鼻端里程 `s_nose_m` 和 `side`（`Left` 或 `Right`）。核对回执的 `requested_destination_road_id`、`connection_status`，并在读到目的端连接时核对 `native_destination_station_m`。预览失败时记录原生提示及 `cleanup_verified`。清理未核实会阻止续写，按 `data.recovery.save_operation_ids` 选择写前检查点调用 `game_reload_checkpoint`。重载核验为 `verified` 后重新读取道路并继续。没有新的编辑时重复重载返回 `E_GAME_STATE`，用 `data.reload_operation_id` 查询原操作。超时后同样查询原操作。[涡轮试验回执与检查点](../evidence/v1.0/Turbine/REPORT.md)

双向主线的 `side` 指原生侧别，两侧实际行车方向可能相反。检查原生 `m_RoadOut`、`outIsSubHead` 及 `direction`，收到 `opposite_direction` 时先读回已提交的匝道。

## 写入后审查游戏反馈

交付前调用 `design_review`。先从道路写入成功回执的 `structuredContent` 取 `effect`、`operation_id`、`affected_road_ids` 和 `feedback`。每条反馈有独立的 `feedback_id`。用 `road_get` 和 `cross_section_get` 核对涉及的道路，再按反馈决定如何修正。原生确认框只记录操作经过。可归属的界面告警即使没有等级也会进入待处理，`native_severity` 和 `native_type` 保留游戏给出的值或 `null`。[反馈字段及来源](PROTOCOL.md)

下面是 MCP `tools/call` 的 `params`。第一例重查 WP3 的原分流操作，第二例审查该次主路和匝道。实际调用时使用自己回执中的 ID，并在同一游戏会话中查询。

```json
{"name":"operation_get","arguments":{"operation_id":"op-AA30432C-D69C-4429-A40C-C3556F9B6A67-25"}}
```

```json
{"name":"design_review","arguments":{"road_ids":["0","1"]}}
```

该次 `road_diverge` 成功返回 `effect: "applied"`、`review_state: "pending"`，文本以「游戏反馈（已生效，待处理）：」开头，原文为「匝道长度不足」。`design_review` 每次重读请求范围的原生设计日志，省略 `road_ids` 时覆盖本会话改动及连接的道路。新读到的非空日志进入审查。同来源读取失败时，`coverage.native_reads` 标记 `unavailable`，先前的日志问题仍保留。示例中两路读到的都是空数组，原界面告警仍在。此时 `isError: true`，`structuredContent.code` 为 `E_DESIGN_REVIEW_PENDING`，`structuredContent.data` 内有 `verdict: "issues"`、`issues`、`accepted_by_caller` 和 `coverage`。[原回执与重连审查](../evidence/mcp3/WP3/integrated-snapshot.json)

若调用方决定接受某条反馈，传入**当前版本**的反馈 ID 和非空理由。下面的 ID 来自同档恢复后第二次分流。随后再审查，`accepted_by_caller` 保留游戏原文、涉及的道路版本和确认理由。该次 `issues` 为空，缺少对应版本的正向原生证据，`verdict` 为 `not_evaluated`。[确认与随后审查](../evidence/mcp3/WP3/integrated-snapshot.json)

```json
{"name":"feedback_ack","arguments":{"feedback_id":"op-62167E14-6A5D-4B46-B7D3-FC18887FC8C9-11/1","reason":"WP3 隔离档验证调用方接受记录"}}
```

短匝道修正从写前检查点恢复。写后范围无法核对时回执可为 `unknown`，用原操作 ID 查询并核对主路、匝道和连接。`partial` 只确认局部生效，`not_evaluated` 表示缺少正向原生评估证据，`issues: []` 表示当前没有待处理项，“原生可达”只确认已查路线的连通性。这四种结果都未确认交付审查通过。

## 第二阶段实机回执

| 工作包 | 此次记录 |
| --- | --- |
| WP3 读取 | 在 MapLevel05 成功调用六个镜头工具、截图、地形采样、道路列表和交通读取。模板目录返回 86 项。[调用回执](../evidence/mcp/WP3/live-reads.jsonl) · [视口 PNG](../evidence/mcp/WP3/img_view.png) |
| WP6 道路与保存 | 保存到手动槽 1，创建并读回道路 0。分流回执给出主线 0、匝道 1、原生连接里程约 100.27 m。另一轮创建道路 2 后撤销，再次列出道路只剩 0。删除测试也返回成功。[保存与建路](../evidence/mcp/WP6/trial-writes.jsonl) · [分流](../evidence/mcp/WP6/trial-ramp.jsonl) · [建路撤销](../evidence/mcp/WP6/trial-create-undo.jsonl) · [删除](../evidence/mcp/WP6/trial-delete.jsonl) |
| WP5 横断面工具 | 已验证目录、道路车道明细、新建模板选择及独立整路换模板。原生拒绝的同次截图和回执见[Phase 2 报告](phase2/DEVELOPMENT-REPORT.md)。[WP5 交付记录](../evidence/mcp/WP5/REPORT.md)。 |

## 已知限制

以下各项在 v1.1 范围内不解决。每项写明当前行为和替代做法。[开发计划 §6 U16、U17](v1.1/MCP-PLAN.md)

| 范围 | 当前行为 | 替代做法 |
|---|---|---|
| 目的端分流 `road_diverge.destination` | 实验性。至今 14 次实测没有两端连接均核实的样本：目的端缺失、方向相反或原生拒绝（U17） | 出口用 `road_diverge`，入口用 `road_merge`，剩余路端用 `road_connect` |
| 撤销 | 纵断面、结构物、分流、合流和整路换模板的 `edit_undo` 在修改前返回 `E_GAME_STATE`。桥隧专用的原生撤销未经实机验证 | 写入前 `game_save`，需要撤销时载入写前检查点，等 `topology: "verified"` 后续写 |
| 预览失败后的清理 | 目的端预览失败且 `cleanup_verified: false` 时，其他写入被阻止。不经重载直接续写尚未证实 | 按 `data.recovery.save_operation_ids` 载入检查点 |
| 涵洞 | `road_structure_get` 能读出可辨识的涵洞，专用涵洞数组的分侧和里程未经实机校准。`road_structure_set` 只支持 `bridge` 和 `tunnel` | 涵洞只作读回参考 |
| 占地与坡脚 | 坡脚多边形及其道路归属未证实，`road_crossings` 的 `footprint_overlap` 为 `unavailable` | 结合俯视、斜视截图复核桥下空间和填方 |
| 原生提示 | 「缓和曲线构建失败」的触发条件未定位；`GradeDeny_Overlap` 等若干重叠、净空提示的显示阶段未实测。游戏没给等级的提示记为等级未知 | 以回执原文和 `design_review` 为准，不自行推断等级 |
| 交付审查 | `design_review` 只有 `issues` 和 `not_evaluated` 两种结论；`passed` 需要当前道路版本的正向原生证据，现有构建读不到 | `issues: []`、`not_evaluated` 和“原生可达”都不等于审查通过 |
| 稳定性 | v1.0 涡轮试验中游戏原生崩溃过一次（`EXCEPTION_ACCESS_VIOLATION`），之后未复现 | 长时间建造时定期 `game_save` |
| 车辆试验 | `vehicle_trial_get` 只读，`vehicle_trial_start` 与 `vehicle_trial_abort` 不在发布契约内 | 试验启停不经 MCP，只读状态 |
| 范围 | 只适配 Steam build 26976905 的百里坦途自由建造（`MapLevel05`）；同一时间一个客户端会话 | 未知构建只读，Steam 更新后按“旧版迁移与游戏更新”重新适配 |

本版推迟：目的端分流的两端连接、其他关卡开放、跨构建写入、平面交叉口编辑、多级撤销、检查点覆槽、车辆试验写入。

## 排查与卸载

| 回执 | 操作 |
| --- | --- |
| `E_NOT_CONNECTED` | 核对游戏已启动、安装核验通过、客户端与游戏属于同一 Windows 用户，其他客户端已释放桥接。 |
| `E_WRITE_DISABLED` / `E_VERSION_MISMATCH` | 前者检查安装时的 `-AllowWrite`。后者比较实际 EXE 哈希与契约，Steam 更新后重新核对构建。 |
| `E_GAME_STATE` | 检查关卡、前台窗口和编辑器状态。保存或显式请求备份时还需核对空槽。若读档后出现“当前世界的原生编辑对象有歧义”，本次写入已停止，可用 `road_get` 与 `cross_section_get` 核对读档结果。原生交通读取还要求相应构建的 ABI 检查通过。 |
| `E_GAME_REJECTED` / `E_NOT_APPLIED` | `E_GAME_REJECTED` 的唯一文本块是游戏原文，例如「匝道不能单向切换双向」。`E_NOT_APPLIED` 可从 `data` 查看前后读回。[原生拒绝实例](../evidence/mcp3/WP3/test-user-51ef5798-9855-42d1-a2f9-44e8798cf208/snapshot.json) |
| 截图返回 `E_INTERNAL` | 核对客户端的 `ALIGNMENT_SCREENSHOT_ROOT` 指向当前安装的 screenshots 目录。PNG 超过 4 MiB 时可指定较小的宽高重试。 |

结束测试后退出 MCP 会话，正常关闭游戏。卸载删除所有权清单中哈希仍然匹配的文件，列出保留的第三方文件、用户修改和运行输出。测试档与游戏截图保存在各自目录。独占测试会话可在卸载前用以下命令归档已知的桥接运行输出。

```powershell
./tools/live/archive-runtime.ps1 -Root $game -Run 'guide-session'
./tools/uninstall-bridge.ps1 -Root $game
./tools/verify-install.ps1 -Root $game -Manifest $manifest -State Clean
```

干净基线的预期末行为 `CHANGED 0 MISSING 0 ADDED 0`。第三方内容与用户修改保留时，按核验输出逐项确认来源。

### 旧版迁移与游戏更新

发现旧 `0.1.0` 标记时，退出游戏，将原来的 Win64 `ue4ss` 目录和 `dwmapi.dll` 原样移入游戏目录外的备份，运行干净基线核验后再装 v1.0。回退时先按清单卸载 v1.0，确认两个目标路径均空闲后还原备份。修复残缺的 v1.0 安装时，先卸载哈希匹配的已拥有文件，再核对和备份阻塞重装的保留项。

Steam 更新后先记录新构建标识及 Shipping EXE 的 SHA-256，再采集干净游戏基线。逐项复核原生编辑入口、道路读回和存档身份，在隔离档完成读写及重载回归，然后新增构建契约并重新生成发布制品。游戏资产完整性核验和写入白名单分别执行。未知构建的只读能力在另轮适配后确认。
