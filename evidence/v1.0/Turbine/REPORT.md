# 百里坦途四向涡轮立交实机测试

## 范围

实测在 `v1.0.0` 通过 G3 并打本地标签后开始。第一组试验使用该标签对应的 RC4 冻结制品和百里坦途新档。道路操作、交通图读取和存档均通过公开 MCP。后续开发试验绑定各自记录的 DLL、Lua 和 MCP 哈希。全部试验使用隔离 `-UserDir`，驾驶和车辆试验启停未进入测试流程。[发布决定](../../../docs/v1.0/RELEASE-REPORT.md#发布门禁)

## 实机结果

| 轮次 | 结果 |
|---|---|
| `turbine1`，v1.0.0 | 首条高速已建成。游戏把请求的 3,400 m 镜头臂长收至约 1,023 m，第二主线的控制点在可用视口之外。下一轮按道路轴向旋转镜头并扩大视场。[回执](turbine1/receipts.jsonl) |
| `turbine2`，v1.0.0 | 两条双向六车道高速建成并保存。原生 OpenDRIVE 读取与道路几何共同确认四个直行方向连续，垂直交叉处两条参考线按端点插值分别约为 13.64 m 和 34.38 m。匝道后续控制点越界后，原生编辑器遗留待同步道路 0，后续写入和保存被门禁拦截。[路网检查](turbine2/network-summary.json) · [回执](turbine2/receipts.jsonl) |
| `turbine3`，v1.0.0 | 逐条取景后，西侧来车的右转匝道命中另一条既有主线，发布制品的单主线范围守卫在提交前拦截。[回执](turbine3/receipts.jsonl) |
| `dev1`，双主线范围候选 | 游戏提交一条约 157 m 的原生出口，原生物理记录和主线、匝道各自的核心记录相互印证。游戏返回“缓和曲线构建失败”，没有目的端入口和可达路径，回执为 `partial`。局部状态保存至隔离档槽 2。[路网检查](dev1/network-summary.json) · [回执](dev1/receipts.jsonl) · [存档 SHA-256](dev1/profile.json) |
| `dev2`，双主线范围候选 | 只给两个端点也复现“缓和曲线构建失败”。回执记录 `submitted: false`，后续清单仅有两条主线。[路网检查](dev2/network-summary.json) · [回执](dev2/receipts.jsonl) |
| `viewport-dev`，视口修复回归 | 故意把第三个控制点放在可用视口外。桥接返回 `viewport_preflight`、`point_index: 3`、`first_click_sent: false`、`submitted: false`。两条原主线保持可读，随后新增道路 2 成功，下一次保存使用预期的槽 2。[回归摘要](viewport-dev/viewport-check.json) · [回执](viewport-dev/receipts.jsonl) |
| `dev3`，交角调整 | 把主线交角从约 90° 改为约 60°，使用 40 km/h 模板和两个端点。道路 0 出现待同步状态，`submitted: false`，未读到新匝道。[回执](dev3/receipts.jsonl) |
| `dev4`，反向入口手势 | 从目的主线向上游反向布点。游戏提示“缓和曲线构建失败”和“匝道类型错误”，回执为 `submitted: false`，道路清单保持两条主线。试验改动留存于 `build/turbine-reverse-probe.patch`。[回执](dev4/receipts.jsonl) |
| `stubs1`，v1.0.0 | 同轮以公开 `road_diverge` 建成西侧出口道路 2，以 `road_merge` 建成南侧入口道路 3。两端均返回 `verified`，两个单车道段使用相同原生 `URAMP_1L_8.5m_40` 模板，没有原生告警。开放端相距约 219.58 m，两段保存在槽 2。[几何和回执摘要](stubs1/stub-summary.json) · [完整回执](stubs1/receipts.jsonl) · [隔离档](stubs1/profile.json) |
| `stubs8b`，v1.0.0 | 错开入口和出口里程后，同档四组右转的出口段和入口段均建成，共八个原生匝道段。西侧另建一段左转出口，左转入口未吸附。试验状态保存至槽 2。[几何和回执摘要](stubs8b/stub-summary.json) · [隔离档](stubs8b/profile.json) |
| `connect-dev3`，原生连接候选 | 桥接按原生候选按钮核对道路 2 尾端和道路 3 头端，经原生编辑器提交连接段 4。原生交通图的完整路径为 1 → 2 → 4 → 3 → 0，各段均可达。桥接在当时只读一处原生连接记录，误报核验失败，随后修正读回路径。[回执](connect-dev3/receipts.jsonl) · [完整路径和存档](connect-dev3/stub-summary.json) |
| `connect-all1`，原生连接候选 | 核验后的桥接回执因 SDK schema 缺少通用 `backup` 字段被误报为协议错误。候选 schema 已改用现有的带备份回执类型。[回执](connect-all1/receipts.jsonl) |
| `connect-all3`，原生连接候选 | 西到南、北到西、东到北、南到东的连接段分别为 4、7、10、13。每个右转均通过原生交通图的逐段和完整路线核对，四右转成果保存至槽 2。左转入口未吸附在请求的主线位置。[四组路径和存档](connect-all3/stub-summary.json) · [回执](connect-all3/receipts.jsonl) · [隔离档](connect-all3/profile.json) |
| `connect-left-first`，原生连接候选 | 把左转放在右转之前。西侧来车的左转出口可用，目的主线的入口仍返回 `first_click: true`、`create_ramp: false`、`edit_road_id: -1`，提交前停下。[回执](connect-left-first/receipts.jsonl) |
| `connected-right`，原生连接候选 | 四个右转同档保存至槽 2，重载为 `verified`，从独立 MCP 连接复查四条完整路线及逐段路径均可达。两条主线的原生车道段共检查 78 条后继，缺口为 0。逐路评估后审查为 `not_evaluated`，待处理项为空。[重载与路径回执](connected-right/receipts.jsonl) · [存档](connected-right/profile.json) · [基线](connected-right/clean-after.txt) |
| `connect-left-golden`，原生连接候选 | 使用已吸附成功的入口取景后，两端匝道都建成。连接跨到下层主线时得到游戏原文“封闭式道路禁止设置平面交叉路口”和“交通仿真路网重建失败：未能采样可通行车道”。[回执](connect-left-golden/receipts.jsonl) |
| `left-grade1`、`left-grade2`，原生连接候选 | 创建抬高中段时仍出现原生平面交叉提示。两条连接段随后只提示原生路网重建失败，均有实际道路读回并保存，回执为 `partial`。[分层后原生回执](left-grade2/receipts.jsonl) · [道路和存档](left-grade2/stub-summary.json) |
| `left-grade-reload`，原生连接候选 | 抬高中段在下层路建成后创建。保存重载回执为 `verified`，七组寻路端点仍均未解析。原生审查保留平面交叉和路网重建提示。[回执](left-grade-reload/receipts.jsonl) |
| `left-deck-first`，原生连接候选 | 先建抬高中段，再建主线。两条连接段均返回 `applied` 和 `native_lane_paths`，西到北全段与逐段寻路均可达。存档槽 2 重载为 `verified`，复查七组路径仍可达。原生审查保留预览阶段的“缓和曲线构建失败”。[道路和路径](left-deck-first/stub-summary.json) · [重载与审查](left-deck-first/receipts.jsonl) |
| `turbine-full2`，原生连接候选 | 同档建成并核验四个左转。新增西到南入口后，原生提示“连续分合流位置过近，请调整鼻端间距”。随后按方向错开两组鼻端。[回执](turbine-full2/receipts.jsonl) |
| `turbine-full6`，原生连接候选 | 同档从四个左转续建西到南右转，五条转向在原生图中逐段通行，保存在槽 3。下一条北到西右转的连接段已生成，但原生提示“交通仿真路网重建失败：未能采样可通行车道”，连接段两端均未得到车道路径。[逐向检查](turbine-full6/stub-summary.json) · [回执](turbine-full6/receipts.jsonl) · [存档 SHA-256](turbine-full6/profile.json) |
| `turbine-outer`，原生连接候选 | 加宽布置并先建四个右转，四条路径均逐段通行。西到北左转的入口控制点随即命中既有右转匝道，原生工具未能完成入口。[逐向检查](turbine-outer/stub-summary.json) · [回执](turbine-outer/receipts.jsonl) |
| `turbine-north-last`，原生连接候选 | 同档完成四个左转和西到南、东到北两个右转。南到东连接段保留道路记录，但原生车道采样失败。重载此前的槽 4，拓扑为 `verified`，从新 MCP 连接复查六条转向，两个主线共检查 120 条车道后继，缺口为 0。审查为 `E_DESIGN_REVIEW_PENDING`，保留七条预览阶段的“缓和曲线构建失败”，原生等级未知。[复查结果和存档](turbine-north-last/acceptance.json) · [回执](turbine-north-last/receipts.jsonl) |
| `turbine-staggered-landings`，原生连接候选 | 调整东西向主线的入口先后顺序后，北到东左转入口的目标点比合流鼻端地面高约 12.4 m。改变里程后仍复现“缓和曲线构建失败”，预览未提交，路表和既有匝道连接记录均与操作前一致。[原生回执](turbine-staggered-landings/receipts.jsonl) |
| `turbine-wide-landings`，原生连接候选 | 保留较低的入口目标点，以加长主线容纳错开的鼻端。北到东的出口和入口均建成，连接段仍返回 `partial`，原生反馈为“封闭式道路禁止设置平面交叉路口”和“交通仿真路网重建失败：未能采样可通行车道”。[原生回执](turbine-wide-landings/receipts.jsonl) |
| `turbine-extra-decks`，原生连接候选 | 为北到东、南到西的左转另建抬高中段，四个左转和两个右转均通行。南到东仍复现原生车道采样失败。重载槽 4 得到 `verified`，六条转向仍可达，本轮未达成全互通。[重载核对](turbine-extra-decks/acceptance.json) · [原生回执](turbine-extra-decks/receipts.jsonl) · [卸载后资产核验](turbine-extra-decks/clean-after.txt) |
| `turbine-southeast-isolated`，原生连接候选 | 仅建两条主线和南到东短右转。原生生成约 200 m 的连接段，连接回执为 `partial`。三段匝道均有 OpenDRIVE 车道声明，原生寻路仍无法解析入口车道。[实机回执](turbine-southeast-isolated/receipts.jsonl) |
| `turbine-level-site`，原生连接候选 | 在百里坦途比较 13 个位置的地形采样后，把中心沿南北轴移到 `(140, 1600)`，降低上层主线标高。三个左转成功，南到西连接段生成后提示“封闭式道路禁止设置平面交叉路口”和“交通仿真路网重建失败：未能采样可通行车道”。[地形、接续与路网回执](turbine-level-site/receipts.jsonl) |
| `turbine-separated-outer`，原生连接候选 | 保留四条长右转，把左转入口向外错开。西到北的出口、入口和第一连接段均建成，后段端点在平面上相距约 426 m，原生编辑器未生成匹配候选。取消后仍遗留源道路选区，存档和重载预检被拦截。[连接与存档回执](turbine-separated-outer/receipts.jsonl) |
| `turbine-outer-approach-spans`，原生连接候选 | 为外侧入口增加过渡段，把西到北的接续分为三段。四条长右转加西到北左转在同档槽 3 重载后均通过原生车道核验。北到东左转的出口预览反复返回“缓和曲线构建失败”。[重载及五条路径](turbine-outer-approach-spans/acceptance.json) · [回执](turbine-outer-approach-spans/receipts.jsonl) |
| `turbine-connect-cleanup`，候选修复初次复验 | 无匹配连接候选时，游戏取消连接仍保留关卡层的选中对象，单独恢复编辑器选区后，原生保存预检仍失败。[回执](turbine-connect-cleanup/receipts.jsonl) |
| `turbine-connect-cleanup-verified`，候选修复复验 | `466cc6d` 调用原生清除选区，核对关卡和编辑器状态。用相距约 610 m 的两个匝道端点复现无匹配候选，回执为 `submitted: false`、`cleanup_verified: true`，道路清单一致。保存预检通过，重载拓扑为 `verified`，新 MCP 连接随后建成一条道路并写入预期的槽 2。重编后的候选桥接离线回归通过 16/16。[验证摘要](turbine-connect-cleanup-verified/cleanup-check.json) · [原生回执](turbine-connect-cleanup-verified/receipts.jsonl) |
| `turbine-fitted-outer-exits` 及其重试，原生连接候选 | 首轮原生快照保存暂未就绪，回执 `saved: false`。重试中同档核验四条长右转和西到北、东到南两个左转。北到东的新出口在下层主线北侧终止，下一连接段从约 `(91, -35, 14.1)` 延到 `(175, 142, 21)`，游戏报告平面交叉和路网采样失败。重载此前的槽 4 后六个转向均可达。[首轮回执](turbine-fitted-outer-exits/receipts.jsonl) · [连接回执](turbine-fitted-outer-exits-retry/receipts.jsonl) · [六条路径与存档](turbine-fitted-outer-exits-retry/acceptance.json) |
| `turbine-across-main-exits`，原生连接候选 | 北到东的出口延过下层主线后，三个匝道间连接均返回 `applied`。两处出口鼻端的原生读回里程相差约 243 m，游戏在写入左转出口时提示“连续分合流位置过近，请调整鼻端间距”。原生交通图能读到左转入口接入东向主线，北侧来车所在主线到左转出口仍不可达。[逐端回执](turbine-across-main-exits/receipts.jsonl) · [道路与拓扑摘要](turbine-across-main-exits/stub-summary.json) |
| `turbine-separated-noses`，原生连接候选 | 把南、北侧右转出口向中心移动后，两条右转仍可通行。北侧两出口鼻端的原生读回里程相差约 339 m，北到东仍提示“连续分合流位置过近，请调整鼻端间距”，三个主线驾驶车道均未找到该左转出口的路径。重载此前的槽 4 后，四个右转、西到北和东到南均通行。[逐端回执](turbine-separated-noses/receipts.jsonl) · [六条路径与存档](turbine-separated-noses/acceptance.json) |
| `turbine-wider-noses-100`，原生连接候选 | 使用游戏的 100 km/h 双向六车道模板建南北线，同时再次扩大出口间隔。南到东连接段已生成，原生车道读回仍不足，返回 `partial`。[回执](turbine-wider-noses-100/receipts.jsonl) |
| `turbine-short-offramps`，原生连接候选 | 加入两组独立跨线匝道，四个右转均通过路径核验。西到北入口写入回执后，游戏进程出现 `EXCEPTION_ACCESS_VIOLATION`，后续道路读取返回 `E_NOT_CONNECTED`。卸载后验收发现崩溃留下 121 个本轮生成的地形缓存，核对生成时间与基线差异后移入工作区隔离目录。再次核验得到 0 变更、0 缺失、0 新增。[回执](turbine-short-offramps/receipts.jsonl) · [原生崩溃摘要](turbine-short-offramps/crash-summary.json) · [缓存收尾](turbine-short-offramps/cache-recovery.json) · [恢复后基线](turbine-short-offramps/clean-after-recovery.txt) |
| `turbine-short-offramps-retest`，原生连接候选 | 提交匝道后延迟读回，复测中游戏正常退出。四条右转和西到北、东到南、北到东三个左转在重载槽 5 后均经原生车道图逐段核验。最后的南到西在第三段接续触发采样失败，原生道路仍可读。场景保留槽 5 的七转向检查点。[七条路径与存档](turbine-short-offramps-retest/acceptance.json) · [原生回执](turbine-short-offramps-retest/receipts.jsonl) |
| `turbine-lower-south-feeder`，原生连接候选 | 北、南出口采用短分流，再接独立跨线匝道。南到西的跨线段由等高改为从约 28.56 m 降到 18.75 m，错开西到北匝道的高度。南到西五个匝道连接均返回 `applied`。槽 6 重载为 `verified`，重连后八个转向逐段可达。[全互通核验与存档](turbine-lower-south-feeder/acceptance.json) · [原生回执](turbine-lower-south-feeder/receipts.jsonl) |

## 交付存档与结论

百里坦途 `turbine-lower-south-feeder` 槽 6 是全互通试验存档。两条设计时速 120 km/h 的双向六车道高速主线分别沿东西、南北架设。交叉处的参考线估算高度为 12.74 m 和 34.38 m。存档重载通过拓扑核验，重连 MCP 后读取 50 条唯一道路。两条主线共查到 156 条车道后继，缺口为 0，四个直行方向连续。四条右转和四条左转的原生寻路结果均连续经过各自的出口、匝道和入口。核对记录内含隔离 `-UserDir`、槽号和存档 SHA-256。[全互通存档索引](turbine-lower-south-feeder/acceptance.json) · [七转向对照存档](turbine-short-offramps-retest/acceptance.json)

全互通试验的 `design_review` 为 `E_DESIGN_REVIEW_PENDING`，保留四条等级未知的原生预览提示“缓和曲线构建失败”。本轮道路构建、连通检验和存档均经 MCP 完成，车辆试验状态只读。游戏正常关闭并卸载测试扩展后，EXE 哈希一致，Steam 文件核验为 0 变更、0 缺失、0 新增。[审查回执](turbine-lower-south-feeder/receipts.jsonl) · [收尾基线](turbine-lower-south-feeder/clean-after.txt)

## 原生曲线提示

在与验收相同哈希的 Steam EXE 中，只读定位到“缓和曲线构建失败”的原生文本 `RB_Fail_2_2`。注册文本的 RVA 为 `0x46eddb3`，匝道构建过程引用该键的位置为 `0x57d0cf9`。静态引用不能定位某一局首先失配的控制点，具体失败仍以实机会话的预览提示和道路读回为准。RE 工具的全量字符串搜索超时，地址通过读取 PE 字节与局部反汇编验证。[历史匝道流程证据](../../mcp/WP6/showtip-reachability.md#road-divergence) · [实机部分写入记录](dev1/receipts.jsonl)

“连续分合流位置过近，请调整鼻端间距”对应同一 EXE 的键 `Ramp_014`，注册点 RVA 为 `0x46f06ae`。八处匝道分支在返回该提示前调用 RVA `0x5a06a90`，该函数遍历道路分段并比较传入的两个里程端点。试验随后缩短由主线分流工具生成的出口段，把跨线几何交给另建的高架匝道。最终连通状态仍由游戏原生交通图逐段核实。[鼻端间距与原生反馈](turbine-separated-noses/receipts.jsonl)

端点连接候选复用游戏原生连接按钮、预览和提交，要求按钮的源和目标 ID、头尾标记、组件和当前实例精确匹配。提交限于两段匝道与新的连接段。西到南实测后，按实际烘焙车道路径校准了写后核验。连接道路已写入而车道路径缺失时，回执明确保留 `partial`、原生告警及连接段 ID。只读入口的静态证据见 `6b932b0` 中的 `probe/DIRECT-CONNECT-READER.md`。候选分支 `v1.0/turbine-test` 通过桥接 16/16、RoadKit 1/1、MCP 67/67。单次调用直接连接两条主线的双道路范围试验仍留在候选分支，已有样本仅成功生成出口或停在预览。[原生连接写入证据](connect-all3/receipts.jsonl)
