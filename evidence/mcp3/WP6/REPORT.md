# WP6 负向取证与实机告警

三种已生效告警已实机逐字核对。建路和分流的真实拒绝各缺一例。入场时 Shipping EXE 的 SHA-256 与计划完全一致。离线工作最初在 `mcp3/wp6` 上进行，实机使用整合后的候选构建。[入场记录](start.json) · [WP6 完成标准](../../../docs/phase3/MCP-PLAN-v2.0.md#wp6-负向取证补齐需要游戏)

## 已验收 WP3 的离线集成

WP6 在 `9bfc9b0` 合入 WP3 最终提交 `f2be2c9`（含 `f62601f`）。与合并前的 `fd7dca0` 比对，WP6 取证工具、探针和窗口截帧脚本逐文件一致。重编译后，桥接 12 项、RoadKit 1 项、MCP 44 项及 WP6 专项 4 项测试全部通过。重新导出的协议 schema 与已验收 WP3 的 Git blob 相同。[离线验证记录](final-wp3-offline.txt)

离线读取 WP3 最终档的两次短出口回执，均与 WP6 的 `short-exit` 输入一致（省略的 backup 使用默认 none）。两次都在 submit 阶段记录「匝道长度不足」，原生等级为 null，原生连接里程为 159.32676148685 m。该证据来自 WP3；WP6 本轮实机验收仍待排期。[WP3 最终档快照](../WP3/test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/snapshot.json)

## 可复核的候选

离线准备提交为 `cad4333`。独立分支已在 `8e84dfc` 合入指定的 WP3 `2cdf44c`。集成后的 Win64 桥接 12 项、RoadKit 1 项、MCP 44 项测试全部通过，另有 4 项 WP6 用例检查通过。用编译得到的 `protocol-schema.js` 重新导出公开 schema，与 WP3 的 Git blob 完全一致，SHA-256 为 `3f3a938e0526017a49719a992648158d94cc4b786a715ed11ed5a7e0e5c0251e`（UTF-8/LF）。两项拒绝和两项非合流告警的候选输入通过该版本公开输入 schema；合流仍待 WP5。历史索引复核覆盖 22 份文件和 7 组提交至提示的时间差。[实际集成构建及测试日志](integrated-build.txt)

下表中的时间和截图均来自既有运行。物理行引用 O 属于 WP1 原始观察日志，A 属于其 actions.jsonl。索引固定到 G2 提交，按 Git 原始 blob 字节计算 SHA-256，可在不同换行设置的检出中复算。[来源、原文与时间索引](historical-sources.json)

| 用例 ID | 触发条件与历史证据 | 本轮需要核实 |
| --- | --- | --- |
| `forbidden-crossing` | 活动 editor 的 `bEnforceForbidArea=true`，玩家在同一世界看得见具名禁区，草稿跨越其边界。原生格式串为「道路穿过禁区{0}」。 | 记录实际区域名、GUID、两端世界坐标、命中区域和可提交草稿。核对 submit 钩子、显示后的完整原文、拒绝回执及世界未生效。 |
| `protected-endpoint` | 合法出口鼻端在可编辑主线上，第二次落点命中另一条已注册道路，其 `PrimaryData.bAllowModify` 或 `bAllowCreateRamp` 为 false。原文候选「该道路不允许创建匝道」。 | 核对父路与目标 ID、原生权限、目标画面和落点。首点由桥接按鼻端桩号计算。需有真实提示、提交前拒绝和完整读回。 |
| `short-exit` | 六车道主线 x=140，y 从 −160 到 160；右出口 160 m，终点 (113, 15)。次轮 O77→78，16 ms，「匝道长度不足」。WP2 两次回执为 applied，主线 0→1 的一次原生里程为 159.31407449651 m。 | 取即时父子连接、延迟读回与 WP3 反馈。WP2 短匝道另存或重载时曾丢连接。[历史画面](../../mcp/WP4/run-9ppre9/img_short_ramp_warning.jpg) · [存档时序](../WP2/live/test-user-7037f502-3140-4846-83db-ea60784b3024/short-ramp-history.json) |
| `closed-intersection` | WP1 首轮提交 O1632 后 16 ms 出现「封闭式道路禁止设置平面交叉路口」，297 ms 出现「交通仿真路网重建失败：未能采样可通行车道」。A6 确认道路 4 已生成，长 313.828 m，连接为空。 | 按主路、短出口、纵坡路、弯道重建背景，再以 A6 实际端点近似界面请求。MCP 输入是重构候选；优先核对第一条原文，第二条独立留档。[历史双提示画面](../WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/img_intersection_feedback.jpg) · [A6](../WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/actions.jsonl) |
| `short-entry` | 同一主线与短出口，110 m 处向上游布点 (103, −196)。首轮「前方长度不足：110.066 - 98.577」；次轮 O93→94，16 ms，「前方长度不足：110.083 - 98.589」。首轮 A9 路 5 仍在、连接已消失。 | 等 WP5 `road_merge`，核对本次显示的两个数、submit 后的 RampIn 或原生对象方向，再查延迟连接。本轮只计一类合流距离提示。[历史画面](../WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/img_entry_feedback.jpg) · [次轮原生记录](../WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl) |

WP1 在纵坡和弯道上取得工程量和指标数值，未取得可归属的原生警告等级，故未把这两次写入计作告警样本。静态查找名「匝道的长度不够」对应显示文案「匝道长度不足」，具体命中哪个检查点尚未证实。此前 0.2 m 点距与折返均建成了路，回到同一主路的出口缺预览、未提交、消息为空。[WP1 复核](../../../probe/PHASE3-RECON.md) · [Phase 2 拒绝分支与反例](../../mcp/WP6/showtip-reachability.md)

## 地图范围

**备用地图的必要性尚未证实。** Map05 旧隔离档的空覆盖表仅表示当时没有已序列化的覆盖关系。旧匝道档的权限 flags 全为 true，仅描述其中的道路。先在本轮新 Map05 查活动 editor、执行开关、同世界禁区实例、覆盖关系、道路权限和原生几何。探针输出的 actor 原点及 BP/EP 坐标单位为 cm；MCP 世界坐标单位为 m。actor 原点不能确定边界，需玩家视野里的区域轮廓和实际投影落点。[原生字段探针](../../../probe/lua/Phase3Probe/scripts/wp6_survey.lua)

如其中一种拒绝在 Map05 确无所需对象，保留该次完整普查、关卡截图及找过的道路/区域。获得另一个具名关卡的只读对照、具体对象和可达落点后，再记录选图理由。可在新隔离档用 `WP6_SURVEY_MAP=MapLevelNN` 指定只读探针观察的**一个**地图，用原生界面选图。Map05 的 MCP 场景驱动限定了地图身份。

当前构建契约的 `levels` 和 `features` 都在构建级。直接添加一个 level 会给该关开放整个既有写工具集，与 §4 的单关卡范围冲突。若确需第二图，届时只对该哈希、准确包路径、已归属 PID/隔离 UserDir、目标用例和必要写方法设测试专用契约；目标准备所需其他动作须有依据。原生 dispatch 和 capability 声明应同时限域，其他写方法和普通启动继续拒绝。此轮未扩展关卡、未改生产契约。[契约](../../../src/bridge/build-contracts.json) · [能力生成](../../../src/bridge/build_contract.cpp)

## 调度与复现

离线检查从本工作树根目录执行：

```powershell
python -X utf8 tools/wp6-evidence.py history
node --test tools/wp6-offline.test.mjs
```

实机步骤供获得独占时段后使用：

1. 集成并构建当时批准的 WP3/WP5 版本，先核对 EXE 哈希、空闲进程和管道。按 §5 用项目脚本安装 `-Phase3Probe -AllowWrite`，留存安装前、后及卸载后的基线核验。校对 DLL、桥接 Lua 与 MCP dist；场景会归档实际文件哈希与 Git revision。清除 WP1_EXERCISE，设置 `$env:WP6_SURVEY_MAP='MapLevel05'`。用本工作树的 `tools/wp2-session.ps1 -Action start` 取得 dev-env 新 UserDir 和单 PID 中继。
2. 在原生菜单运行 `node tools/wp6-capture.mjs --live prepare`。保存空档清单、Map05 道路和 survey。对三个反馈用例各用独立新档运行一次 `node tools/wp6-capture.mjs --live CASE`。前置道路由脚本按历史顺序创建，所有道路写入的 backup 为 none。当前版本须对外提供 WP3 的 design_review，合流用例还须提供 road_merge。
3. 拒绝用例先依据同档普查选择落点，按需要在隔离测试档准备一条可编辑主路。用 `tools/wp7-session.ps1 -Action capture -UserDir <userDir> -GamePid <pid>` 留下该次目标画面。将本次测得的绑定存为 UTF-8 JSON 后执行 `node tools/wp6-capture.mjs --live CASE target.json`。公共字段为 `user`（test-user-UUID 目录名）、`pid`、`map`（完整包路径）及 `frame`（该档的 game-*.jpg 文件名）。建路另填 `area_guid, control_points`。分流另填字符串 `parent_road_id, protected_road_id`、数值 `s_nose_m`、`ramp_control_points`。两组 points 各为两个含 x、y、z 的米制对象。若默认镜头覆盖不到目标，先原生定位或用 camera_set，保留投影截图。拒绝用例不采用编造的坐标。
4. 一次真实写前完成布尔 dry_run、逐路及横断面读回、手动槽核对和截帧 READY。原始 MCP text、structuredContent、operation_get、设计审查、前后及延迟世界读回分别归档。截帧周期 250 ms，覆盖提交及后续提示；JPEG 文件名来自 UTC ticks。原生片段按准确字节范围无损压缩，保留 UTC、tick_ms 和原文。超时、目标消失或部分生效保留失败包，依据操作 ID 查询，禁止重放写入。
5. 逐帧看本轮原图，逐字抄下实际文本，运行 `python -X utf8 tools/wp6-evidence.py review <case-dir> <frame-UTCticks.jpg> "<逐字抄录>"`。工具核对帧哈希、显示时间窗、原生提示、提交先后和 MCP 回执；合流另查父子 ID 与方向。已核对的无损原帧及视觉复核记录置于用例目录。原生等级未知保留 null，阶段不清时保留 null 和原始时间。原图无法辨认、时序不明或缺回执时保留未达。每一类计一个独立操作，同次操作的重建提示不充作第三种独立样本。
6. 每档用 `tools/wp2-session.ps1 -Action close` 释放 PID。结尾核对所有隔离档名和哈希。大文件留在对应 build/test-user-*，原始截图、压缩片段和清单保留在 evidence/mcp3/WP6。

## 三份隔离档的告警

三项均为独立操作，回执为 `applied / pending`。来源均为原生 `ShowTip`，阶段为 `submit`，原生等级为 `null`。每份档的游戏界面、同次原生事件和 MCP 回执逐字一致，并查询原操作及当前道路。本轮三个场景均无新存档槽。

| 场景 | 游戏原文与读回 |
|---|---|
| 短出口 | 「匝道长度不足」。匝道 1 已写入，原生连接里程 159.32893124292 m。[逐字核对](test-user-121228dc-9d84-4899-8dd8-8e8048266b73/short-exit/visual-review.json) · [截图](test-user-121228dc-9d84-4899-8dd8-8e8048266b73/short-exit/displayed.jpg) |
| 封闭式道路平交 | 「封闭式道路禁止设置平面交叉路口」。道路 4 已写入。后续另有交通路网重建提示，未重复计数。[逐字核对](test-user-9c56e62d-0c0d-40c6-93a3-551864e35072/closed-intersection/visual-review.json) · [截图](test-user-9c56e62d-0c0d-40c6-93a3-551864e35072/closed-intersection/displayed.jpg) |
| 短入口 | 「前方长度不足：110.096 - 98.563」。匝道 2 已写入，原生连接为驶入，里程 110.09588106941 m。[逐字核对](test-user-7d66ca4c-95c2-4574-a073-93f3591f3358/short-entry/visual-review.json) · [截图](test-user-7d66ca4c-95c2-4574-a073-93f3591f3358/short-entry/displayed.jpg) |

三个 MapLevel05 测试档的禁区执行开关为 true，均未发现活动禁区实例或覆盖、穿越记录。三个档中观测的测试道路均允许修改与创建匝道。[建路场景普查](test-user-9c56e62d-0c0d-40c6-93a3-551864e35072/closed-intersection/survey-after.json) · [入口场景普查](test-user-7d66ca4c-95c2-4574-a073-93f3591f3358/short-entry/survey-after.json)

备用地图「初见安芸」的实际入口是「启动工程」。前几轮遇到启动动画、按钮样式和前台确认问题。用户恢复前台后，用只读安装成功进入 `/Game/Maps/Levels/MapLevel04`。探针读到四个原生禁区实例，四个 GUID 都同时出现在活动编辑器覆盖表中。两条已观测核心道路的 `bAllowModify` 和 `bAllowCreateRamp` 均为 true，公开道路列表返回已注册道路 0。本轮没有道路写入、没有新生成的存档。[原生任务入口](map04-survey/img_foreground_retry_selection.jpg) · [关卡和道路读回](map04-survey/foreground-retry-mcp.json) · [四个禁区及道路权限](map04-survey/foreground-retry-survey.jsonl)

另用独立 MapLevel04 候选构建开启建路和交付审查。禁区 `fc97a72b-4f213680-e05325a3-95dd6215` 的原生包围盒中心为 (183.78, −38.24, 141.97) m。已测候选控制点的地形高度，尚未操作原生草稿验证实际边界穿越。游戏推进到「找到当前需求点 0/1」后，取消选择前后的两次 `road_create` 预检均返回 `E_GAME_STATE`，阶段 `preflight`，活动道路 2，模态框计数 0。前后均只登记道路 0，未提交建路，隔离存档清单为空。两类原生拒绝均未达成。建路缺原生提交和拒绝原文，分流缺禁止创建匝道的可验证目标。[候选契约](map04-survey/forbidden-crossing-contract.json) · [原生区域与道路调查](map04-survey/candidate-observations.json) · [首次预检和地形](map04-survey/candidate-preflight.json) · [再次预检和道路读回](map04-survey/candidate-release-check.json) · [教学画面](map04-survey/img_candidate_tutorial.jpg)
