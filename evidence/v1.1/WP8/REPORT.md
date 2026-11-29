# WP8 目的端分流清理与检查点恢复缺陷

日期 2026-11-29，工作树 `build/v1.1-wp8`，分支 `v1.1/wp8`，父提交 `83d8bab`。执行期间使用控制台会话 1，只在 `MapLevel05` 和 `dev-env.ps1 -StartGame` 创建的隔离新档操作。未提交、推送或合并。

## 结论

D1–D3 的离线回归和同轮实机恢复链已达成。历史 `-102` 的实际原生拒绝「匝道类型错误」再次出现；清理未核实后会话给出检查点列表，同一已载入过的检查点被允许再次载入，返回 `topology: "verified"`，随后新建道路 2 返回 `applied`。

D4 重现了历史两类 `partial`，并复放一个 v1.0 的同类失败样本。历史目录未找到目的端分流两端均核实的成功回执，不能完成计划要求的成功样本回归。对七次 `partial` 的直接回执原因已分类，原生算法具体触发条件及全部可成功的参数组合未达成。

## 缺陷根因与修改

| 缺陷 | 证据层次 | 根因与修复 |
|---|---|---|
| D1 | 静态及离线夹具 | `unchanged_preview` 原先把请求中的出发路和目的路作为范围外检查。预览失败时尚未执行清理，错误覆盖了原始失败。现在排除请求涉及的道路及已知预览路来检查真正的范围外变化，调用原生撤销（仅在已有的可核实事务条件下）和 `CancelOperate`，再核对涉及道路写前戳记、连接及编辑器清理状态。先保留原生失败，清理未核实则列出涉及道路并进入需要检查点恢复的状态。 |
| D1 | 实机 | `recovery-r2` 第 71 行返回 `E_GAME_REJECTED`、原文「匝道类型错误」、`submitted: false`、`cleanup_verified: false`、`inconsistent_road_ids: ["0","1"]`。原生 `fail_info` 与 `show_tip` 同文、同阶段。第 73–74 行记录列表和原操作查询。这里的编号表示未核实恢复的道路，不能断言每条道路的某项数值均已变化。分诊仅定位目的道路 1；实机还出现道路 0 待同步，参见第一轮恢复第 77 行。 |
| D2 | 静态及离线夹具 | `M.begin` 与 `advance_reload` 的 `active_editor(state,true)` 均在实际载入前核对现存的核心与几何；它们可能把恢复需要替换的世界挡住。修复后载入前仍核对活动对象、地图、槽身份、无活动手势及弹窗，跳过旧世界核心/几何一致性和待同步检查。其余写入在恢复状态返回 `E_GAME_STATE` 和 `data.recovery.save_operation_ids`。载入后 `reload_observation` 完整核验保持原样。 |
| D2 | 实机 | 第一轮第 77 行进一步证实旧世界存在 `pending_sync_road_id: 0`，返回「道路仍有待同步的编辑」、`load_attempted: false`。补修待同步守卫后，第二轮第 77 行载入核实，第 99 行实际新建道路成功。此项超出了原分诊只描述的几何守卫，属于 WP8 的恢复路径修复。 |
| D3 | 静态及离线夹具 | `Checkpoints::observe_edit` 原先只依据已核实有受影响道路的回执解锁检查点。进入原生预览而效果未知的失败回执没有计入。现在记录 `preview_entered`，失败预览也可重新申请载入既有检查点。无新编辑的重复载入返回 `E_GAME_STATE` 并保留 `reload_operation_id`。未确认的旧载入仍要求匹配的原操作证据。 |
| D3 | 实机 | 第二轮第 50 行保存检查点 `-50`，第 58 行已成功载入它。第 71 行失败预览后列表再次包含 `-50`，第 77 行实际成功载入同一检查点。 |

`game_messages.lua` 对目的端未生成预览且明确未提交的场合，将同一预览阶段捕获的 `fail_info` 与可见 `show_tip` 对照，保留游戏原文。没有原生等级的提示均为等级未知。清理不能证实时，回执 `effect: unknown`。现有原生审查规则保持。

## 先失败、后通过

| 缺陷 | 测试 | 修复前实际结果 | 修复后 |
|---|---|---|---|
| D1 | `bridge_missing_preview`，`destination_restored` / `destination_dirty` | Lua 断言失败，原生错误没有保留 | 通过；覆盖清理前后目的道路核心、原文、恢复标记及阻止续写 |
| D2 | `bridge_reload_checkpoint`，`dirty-core` | `verify_reloaded_core` 抛出表错误，重载未能开始 | 通过；旧世界核心端点不一致且有待同步记录，仍能请求载入，替换后的核验为 `verified` |
| D3 | `bridge_build_contract`，`failed-preview` | `a failed native preview permits another checkpoint reload` 断言失败 | 通过；允许失败预览后的恢复，并验证新的重复请求使用 `E_GAME_STATE` |

MCP `checkpoints.test.ts` 新增 `destination preview failure permits checkpoint recovery (dirty/restored)` 两个用例；`mcp.test.ts` 更新重复重载及发布 schema 对照。原有超时、未知结果、槽身份、回执淘汰及重载拓扑差异用例继续通过。

## 实机恢复链

两轮均使用历史 WP5 两条主线的建路参数（第 20、42 行）和纵断面、桥梁请求（第 52、64、74 行），按实际视口调整镜头。请求参数来自归档原件，其 SHA-256 为 `B7459F661796F39771A2EEC9A237ED9BCD04F0E9277D0240C2E858612B15C6A4`，与分诊记录一致。控制点按原请求，因屏幕投影及原生操作离散化，实际读回几何有差别。

- 第一轮 [回执](recovery/receipts.jsonl) 第 50、58、71、75–77 行。原生失败已正确返回，恢复门禁返回检查点列表，但载入前的待同步检查拒绝请求。补修 D2。
- 第二轮 [回执](recovery-r2/receipts.jsonl) 第 22、29 行两条主线生效，第 50 行保存，第 58 行重载已核实。采用同一历史 `-102` 参数，第 71 行返回上述正确拒绝和清理结果。[失败后的同轮截图](recovery-r2/005-view_screenshot.png) 可见交叉处残留显示，不能凭截图确认核心一致性。
- 第二轮第 75、76 行保存干运行及正式保存均返回明确的恢复错误，列表同时列出本次会话的检查点 `-40` 和 `-50`。
- 第 77 行以 `-50` 载入，`reloaded: true`、`topology: "verified"`。第 78–92 行为地图状态及道路读回，第 99 行新建 `road_id: "2"`、`effect: "applied"`，第 101 行及以后读回道路 0、1、2。[恢复后建路截图](recovery-r2/007-view_screenshot.png)
- 本轮 `-102` 的原生清理未恢复全部核心，使用计划允许的检查点恢复路径。无需载入即可继续建路的条件在这个缺陷场景中未成立。D4 两个变体有 `cleanup_verified: true`，实验为控制变量而继续重载。

第二轮回执前缀 `op-12C6448E-5F23-4193-841C-A1A499222E16`，原失败操作 `-70`，恢复操作 `-76`，后续建路操作 `-98`。以上行号均指 JSONL 文件的实际行号，区别于操作 ID 后缀。

## D4

### WP5 七次 partial 的回执事实

| 历史操作 | 行号 | 回执原因 | 原生提示（等级未知） |
|---|---:|---|---|
| `-56` | 117 | `missing`，出发端出口存在，目的端未读到 | 缓和曲线构建失败；匝道类型错误；交通仿真路网重建失败：未能采样可通行车道 |
| `-69` | 143 | `missing`，只读到出口 | 缓和曲线构建失败；匝道类型错误 |
| `-74` | 153 | `missing`，只读到出口 | 匝道类型错误 |
| `-85` | 175 | `missing`，只读到出口 | 无捕获提示 |
| `-87` | 179 | `missing`，只读到出口 | 连续分合流位置过近，请调整鼻端间距 |
| `-97` | 199 | `opposite_direction`，读到入口 | 匝道长度不足 |
| `-100` | 205 | `opposite_direction`，读到入口 | 无捕获提示 |

### 重放与单变量比较

[D4 回执](d4-r2/receipts.jsonl)（首轮镜头过高而越界，未发送首击，参见 [首轮回执](d4/receipts.jsonl) 和 [截图](d4/001-view_screenshot.png)；续用该隔离空档调整取景）。

| 参数 | 行号 | 实机结果 | 截图 |
|---|---:|---|---|
| `-56` 原参数 | 69 | `partial/missing`，原生出口里程 245.28273696937 m；提示「缓和曲线构建失败」「匝道类型错误」 | [图](d4-r2/006-view_screenshot.png) |
| `-56` 七点变为首尾两点，其余匝道参数相同 | 93 | `E_GAME_REJECTED`「缓和曲线构建失败」，`cleanup_verified: true` | [图](d4-r2/008-view_screenshot.png) |
| `-100` 原参数 | 118 | `partial/opposite_direction`，原生入口、里程 250.11266008986 m | [图](d4-r2/011-view_screenshot.png) |
| `-100` 仅出发道路 `side` 由 `Left` 改为 `Right` | 142 | `E_GAME_REJECTED`「匝道类型错误」，`cleanup_verified: true` | [图](d4-r2/013-view_screenshot.png) |

历史目录 41 份 `receipts.jsonl` 中实际含 `destination` 请求的只有 `dev1`、`dev2`、`dev3` 三份。`dev1` 为 `partial/missing`（第 31 行），`dev2/dev3` 为错误。历史涡轮最终连通证据主要使用分开的出口、入口和 `road_connect`，见[历史报告](../../v1.0/Turbine/REPORT.md)。没有找到计划所称的成功目的端分流参数。采用 `dev1` 作为历史失败对照，在独立新档以它的主线、分流和镜头参数重放。两条新主线为 `applied`，[回执](historical/receipts.jsonl) 第 19、23 行，分流第 34 行再次返回 `partial/missing` 和「缓和曲线构建失败」。[同轮截图](historical/002-view_screenshot.png)

**结论。** 实测支持这两类失败与调用方布点/侧别及游戏原生行为有关：游戏确实只生成源端关系或生成反向关系，桥接将其读为 `partial`。改变单一参数会改变实际拒绝/提交结果。历史失败对照也复现，现有证据未定位相对 v1.0 的桥接退化。具体成功鼻端里程、侧别和控制点组合、无提示的 `-85` 深层原因、以及成功样本的跨版本正向回归 **未达成**。不增加合规校验或自行推断等级。

D4 实机时间在 1.5 小时上限内，第一段 17:50–17:54、历史补充 18:07–18:08（北京时间）；总时间窗口 18 分钟，实际 D4 用时约 5 分钟。

## 技能、协议与工具

| 原来 | 修改后 |
|---|---|
| `load_attempted: false` 导致持续拒绝时停止该会话写入与重载重试 | 清理未核实后依据 `data.recovery.save_operation_ids` 直接选择可用的写前检查点，`verified` 后重读并续写 |
| 重复重载提示没有明确状态类别 | `E_GAME_STATE`，查 `reload_operation_id`；新的原生预览即使失败也可再次有意恢复，超时仍查询原操作 |
| 目的端分流仅核对目的端与里程 | 同时明确清理、恢复字段，以及双向主线侧别与实际行车方向的区别，通过 `m_RoadOut`、`outIsSubHead` 和 `direction` 核实 |

相同语义写入 `road_diverge`、`game_reload_checkpoint` 工具说明、模拟桥接、协议、手册和生成的 schema。运行时 MCP 采用与导出文件相同的错误 schema。

## Verification

| 命令 | 结果 |
|---|---|
| `(Get-Process -Id $PID).SessionId` | `1` |
| `tools/wp7-session.ps1 -Action idle`（PowerShell 7） | 实机开始与结束均成功，无游戏进程及桥接管道占用 |
| `ctest --test-dir build/bridge -R 'bridge_(missing_preview\|reload_checkpoint\|build_contract)$' --output-on-failure` | 新夹具首次 0/3，三个缺陷分别触发上述错误；修复后 3/3 |
| `pwsh -File tools/dev-env.ps1 -Offline` | 全量桥接 19/19、RoadKit 1/1、MCP 71/71，使用现有缓存 |
| 实机补修后 `ctest --test-dir build/bridge --output-on-failure`、`ctest --test-dir build/roadkit --output-on-failure` | 最终 19/19、1/1 |
| `npm.cmd run build`、`node dist/protocol-schema.js`、`npm.cmd test`（MCP 目录） | 最终 71/71、8 文件，schema 生成与发布测试通过 |
| `node evidence/v1.1/WP8/replay.mjs d4` / `d4 resume` / `recovery` / `recovery r2` / `historical` | 前两类按上文记录，中途的视口和待同步失败均保留。最终恢复链及历史失败对照取得同轮证据 |
| `git diff --check` | 无空白错误，schema 有 Git 行尾转换提示 |
| `powershell -NoProfile -ExecutionPolicy Bypass -File tools/check-links.ps1` | 检查 1648 个本地路径，0 失效 |

## 安装、资产与证据

开始、两批安装之间及最终 `verify-install.ps1 -State Clean -Manifest tools/baseline/game-manifest.txt` 均达到 `CHANGED 0 MISSING 0 ADDED 0`。
开始及最后 Shipping EXE SHA-256 都是 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`。游戏关闭、无遗留桥接管道。期间 UE4SS 安装源的联接路径被所有权脚本拒绝，使用同一缓存实际路径只读安装。第一次卸载前遗漏运行证据归档，保留了 19 张生成截图和 2 份生成日志。根据归档白名单及基线确认这些文件是本轮新增的运行文件，逐文件移动到 `build/runtime-archives/wp8-first` 并核对 SHA-256；只清理两个已确认空的残留目录。修补后的 0/0/0 复核完成后才再次安装。最后一轮按 `tools/live/archive-runtime.ps1`、卸载、基线、idle 顺序正常收尾。

每轮 `receipts.jsonl` 第一行包含 DLL、Lua、实际服务制品全部哈希，`profile.json` 记录隔离目录、截图和存档哈希。开发制品 DLL `4481466244D54B31C3D4B3D3DABD0C86B11C42DE4B1910BF6C544E33E3642445`。D4 与第一轮恢复用 Lua `9968850DED076222CFCF2B8438C2DE450C4316BBCAA3AF9750A46939B7B5EA7F`，成功恢复与历史失败对照用 `BD8CA7040360FB277A880883206539F290D91DFF7D3978452FEE3704BD3BD6B7`。之后仅补齐其他失败分支的 `preview_entered` 保留与工具描述，其离线验证已通过；最终 Lua `D71F3040FED5CFE7822ABD8E87171A7EC947FD2C0CCEF35CFCAD9433743E69E9`，这一最后小改版没有重新安装实机。实机证据绑定实际开发制品。

全部回执、截图及归档运行文件的 [SHA-256 清单](runtime-hashes.txt) 按工作树相对路径记录。含大文件的运行归档位于 `build/runtime-archives/wp8-first` 和 `build/runtime-archives/wp8-final`，均保留在本工作树。控制台截图和隔离存档的位置及哈希见各轮 profile。实机安装与关闭只使用项目脚本，未读取玩家已有存档。

## 文件清单

- `src/bridge/lua/road_edit.lua`、`src/bridge/lua/game_messages.lua`、`src/bridge/checkpoint.hpp`、`src/bridge/native.cpp`
- `src/bridge/tests/missing_preview.lua`、`src/bridge/tests/reload_checkpoint.lua`、`src/bridge/tests/build_contract_test.cpp`
- `src/mcp-server/src/mock/state.ts`、`src/mcp-server/src/tools.ts`、`src/mcp-server/src/rpc.ts`、`src/mcp-server/src/index.ts`、`src/mcp-server/src/protocol-schema.ts`
- `src/mcp-server/tests/checkpoints.test.ts`、`src/mcp-server/tests/mcp.test.ts`
- `docs/PROTOCOL.md`、`docs/USER-GUIDE.md`、`docs/protocol-schemas.json`、`CHANGELOG.md`、`.claude/skills/alignment-mcp/SKILL.md`（只修改计划指定两节）
- `evidence/v1.1/WP8/REPORT.md`、`replay.mjs`、`runtime-hashes.txt`、`d4/`、`d4-r2/`、`recovery/`、`recovery-r2/`、`historical/`

## Open issues

- D4 跨版本成功对照未达成，当前归档只提供同类失败对照。建议主持方补充有原生目的端连接且回执 `applied` 的历史参数与可信回执，或在后续验收按实机结果评估该能力。
- `-85` 的原生未捕获提示，七次结果的缺项或方向原因已明确，但底层原生曲线生成条件未确定。
- 实机 `-102` 的原生清理未核实，已按设计采用检查点恢复。当前真实场景未证明不重载直接继续建路。
- 最后一处通用失败回执标记补齐只有离线回归，实机绑定见上文。

`decision_requests: []`。保留分支和证据，由主持方验收。
