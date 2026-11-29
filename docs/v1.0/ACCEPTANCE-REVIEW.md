# v1.0 验收审查

> 2026-11-29 · 审查人 Claude（claude-opus-5-5）· 审查对象 `main` de075d3、标签 `v1.0.0`（`1824594`）· 依据 [v1.0 开发计划](MCP-PLAN.md)、[开发与验收报告](RELEASE-REPORT.md)、[涡轮立交实机报告](../../evidence/v1.0/Turbine/REPORT.md)

## 结论

**v1.0.0 通过验收。** G2 冻结的 RC4 制品满足 G3 全部硬门槛，没有发现推翻发布结论的问题。下面七项发现都不影响已打标签的制品，转入 [v1.1 开发计划](../v1.1/MCP-PLAN.md)处理。

G3 之后的四向涡轮立交只能算**连通性试验，不能算立交成果**：八个转向在原生车道图上可达，但几何形态不像涡轮立交，原生审查仍有四条待处理提示，匝道间有堆叠的填方边坡和相互遮挡（见“涡轮立交试验评价”）。

## 本次复核

| 项目 | 结果 | 说明 |
|---|---|---|
| 标签 | `v1.0.0` → `1824594`，与 G2 记录的冻结源码一致 | `git tag -n` |
| `main` 与标签的差距 | 标签后 15 个提交，代码改动只有视口预检修复（`22c04de`，`road_edit.lua` 与两项桥接测试） | `git diff --stat v1.0.0 main -- src tools tests` |
| 链接检查 | 1,230 个本地路径，0 个失效 | `tools/check-links.ps1` |
| MCP 离线测试（`main`） | 62/63。唯一失败是 `wp7-relay.test.ts` 的 `spawn pwsh ENOENT`。本机 SSH 会话的 PATH 里没有 PowerShell 7（只有 WindowsApps 别名），属于环境依赖，不是代码回归。G2 记录为 63/63 | `src/mcp-server` 下 `npm test` |
| 桥接与 RoadKit 离线测试 | 本次未重建，采信 G2 同次干净构建的 15/15、1/1 | [离线构建记录](../../evidence/v1.0/G2/rc4/offline-build.txt) |
| 实机 | 本次未启动游戏。审查时无游戏进程 | — |
| 未合入分支 | `v1.0/turbine-test`、`v1.0/turbine-native-connect`、`v1.0/turbine-destination-contract` | `git branch --no-merged main` |

## 发现

| # | 发现 | 依据 | 处理 |
|---|---|---|---|
| A1 | **报告描述的能力不在 `main`。** 涡轮试验依赖的 `road_connect`、`road_diverge` 目的端契约、原生直连读取（`direct_connect_read.cpp`）和连接预览后的选区清理（`466cc6d`）都只在未合入的 `v1.0/turbine-test` 上（20 个提交）。`main` 的 [RELEASE-REPORT](RELEASE-REPORT.md) 却写着“候选制品通过 16/16、67/67”，并链接了这批代码产出的证据。按 `main` 构建复现不了这批结果 | `git diff --stat main...v1.0/turbine-test` | v1.1 WP0 经审查集成，或明确保留为候选 |
| A2 | `main` 已超出 `v1.0.0`（视口修复），`CHANGELOG.md` 没有“未发布”条目，`VERSION` 仍是 `1.0.0`。按 `main` 构建的制品与标签制品同号不同码 | `CHANGELOG.md`、`VERSION` | 本次补“未发布”条目；v1.1 WP0 处理版本号 |
| A3 | 全互通存档的 `design_review` 为 `E_DESIGN_REVIEW_PENDING`，`acceptance.json` 中 `review.verdict` 为 `"issues"`，四条“缓和曲线构建失败”未处理。按 §1 和 `Agents.md`，这是没过交付门禁，不是“无报错” | [全互通核验](../../evidence/v1.0/Turbine/turbine-lower-south-feeder/acceptance.json) | v1.1 WP1 查触发条件，WP6 基准要求清零 |
| A4 | 试验中游戏原生崩溃一次（`EXCEPTION_ACCESS_VIOLATION`，西到北入口写入后），留下 121 个地形缓存文件，只做了收尾，没有复现或定位 | [崩溃摘要](../../evidence/v1.0/Turbine/turbine-short-offramps/crash-summary.json) | v1.1 WP1 限时复现；能复现就加防护 |
| A5 | 现有 MCP 无法控制纵断面和结构物：`road_create` 只有 `elevation_mode: Terrain | LinearProfile`，没有变坡点、竖曲线、控制标高，也没有桥梁、隧道区段。游戏本体有原生桥隧管理（包内 `BriderTunnelManager`、`T_BridgeSplitting`、`MI_RoadBedRange_Bridge`、`T_RoadMetric_Bridge`），MCP 尚未侦察 | `src/mcp-server/src/tools.ts:44-48`、`recon/strings_road.txt` | v1.1 WP1–WP3 |
| A6 | 调用方看不到立体交叉的几何事实（交叉点、两路标高、该处结构物、路基边坡占地是否重叠）。游戏原生只在部分情况给出“封闭式道路禁止设置平面交叉路口”，填方边坡互相压占没有观察到原生提示 | Turbine REPORT 各轮回执 | v1.1 WP4（需用户决定 U11） |
| A7 | 工作区有 29 个工作树（含根目录）和 35 个本地分支。U10 规定只盘点不删除，现在 v1.0 已打标签，盘点表需要按新状态刷新 | `git worktree list` | v1.1 WP0 刷新盘点；删除另经用户确认 |

## 涡轮立交试验评价

**这次做到了什么：** 公开 MCP 从空地建出两条双向六车道主线和八个转向，原生车道图逐段可达，重载拓扑 `verified`，安装卸载资产 0/0/0。这证明 MCP 的写入、连接、存档和核验链路能撑住一个 50 条道路的复杂场景，也找出了视口越界、选区残留两个真实缺陷，并已修复。

**几何上不成立的地方**（对照用户提供的俯视截图和 [acceptance.json](../../evidence/v1.0/Turbine/turbine-lower-south-feeder/acceptance.json)）：

1. **形态不是涡轮立交。** 真实的涡轮立交，四条左转匝道围绕中心呈风车状螺旋，每条依次跨过两条主线，曲率连续；右转匝道是象限内的单条直连匝道。试验里的左转是“短分流 + 独立跨线段 + 多次端点连接”拼出来的，四条左转在主线之间分别经过 7、7、11、11 段匝道道路（3–5 次端点连接），右转各 3 段。中心形成一圈平行于主线的近似矩形环，外侧右转有 S 形回弯。整个立交用了 50 条道路。
2. **竖向没有设计。** 两条主线在交叉处的参考线标高分别约为 12.74 m 和 34.38 m，相差约 21.6 m。这是地形跟随的结果，不是按层设计的；南到西跨线段靠临时降低末端标高（28.56 m → 18.75 m）才与西到北错开。
3. **结构物没有设计。** 抬高路段由游戏按路基生成填方边坡，匝道相互跨越或靠近处的边坡、挡墙互相压占，跨线处没有明确的桥梁区段。
4. **原生审查没清零。** 见 A3。

**原因：** MCP 能力和调用方知识都缺一块。能力上，MCP 没有纵断面、桥隧和交叉几何的读写（A5、A6），调用方只能用平面控制点加地形标高去“试出”连通。知识上，执行的 agent 没有立交布局方法，把“原生图可达”当成了完成标准。游戏的原生判定本来就不覆盖这些形态问题，按项目规则 MCP 也不该自己去判合规（§1.2），所以这个缺口需要通过 v1.1 的新能力和项目技能补上。

## 后续

见 [v1.1 开发计划](../v1.1/MCP-PLAN.md)。v1.0 的计划和报告到此冻结，不再修改。
