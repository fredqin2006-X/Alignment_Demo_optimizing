# 第一阶段验收结论与交付质量审查

> 2026-11-28 · foreman review plan `20261128-093619-lxyy`（claims · normal 级）
> 审查对象：[第一阶段验收报告](../DEVELOPMENT-REPORT-phase1.md) 的结论 C1–C11 及相关代码、证据
> 审查方：Claude Code（claude-opus-5-5，run `20261128-093840-oiep`）、gpt-6.2-astra high（Codex CLI，run `20261128-093858-yb3d`，系统沙箱只读）、gemini-4-neon high（Opencode CLI，run `20261128-093901-jzh4`，工具只读）。各方都没有写入文件。
> 只读审查：没有启动游戏，没有重跑测试。

## 结论

第一阶段做成了一个**AI 驱动的原型**，原生调用链的探明和若干正式写入是真实的。但报告有几处说过头：玩家实际用不了；当前 Steam 版本上不能运行；"不合规直接拒绝"只对部分路径成立；分段失败"随后已恢复"缺少证据；原 WP7 场景 A 没有达成。

## 已核实的问题

"核实"一栏写主持方怎样确认：**代码**＝对照源码确认；**证据**＝对照回执文件确认；**部分**＝问题成立，但影响范围或数值还要实验确认。

| # | 严重度 | 问题 | 位置 | 提出方 | 核实 |
|---|---|---|---|---|---|
| 1 | 高 | 玩家没有不经 MCP 的入口；报告"玩家如何操作"一节写的是 AI 客户端步骤；WP9 未做 | 验收报告；DELIVERABLES WP9 | 三方 | 证据 |
| 2 | 高 | 版本保护钉死旧 EXE 哈希；Steam 更新后（版本字符串不变）bridge 拒绝写入、安装脚本拒绝安装；`traffic_read.cpp` 另有 9 个硬编码 RVA | `native.cpp:31`、`install-bridge.ps1`、`traffic_read.cpp:27-36` | 三方 | 代码 |
| 3 | 高 | 分流正式提交不调用 `plan_diverge`/`validate`；渐变和按里程减道只查 `LD-TAPER`，`LD-POS`、`LD-SIGHT`、`LD-MARK` 写成 warnings 后返回 `violations: []` | `native.cpp:313-349`；`road_edit.lua:334-360` | Gemini、astra | 代码 |
| 4 | 高 | 分段失败恢复以窗口在前台为前提，失焦时直接返回、不回滚 | `road_edit.lua:1288` | 三方 | 代码 |
| 5 | 高 | 报告 C3 说"随后单独只读查询已恢复"，但同次运行的 stdout 为 0 字节；两份"恢复成功"回执内容相同且早于这次失败；场景脚本在 `rolled_back: false` 时先断言退出，不会执行后续读回 | `build/split-rollback-level.*`、`build/split-recovery-verification.json`、`write-scenario.ts:83-92` | astra、Gemini | 部分（文件大小已确认，哈希比较未复核） |
| 6 | 高 | 全长换模板提交后若车道数核对失败，不再提交旧模板，失败回执不代表路网未变；匝道分支也有"已生成、未确认连接"的错误路径 | `road_edit.lua:805-817` | astra | 代码 |
| 7 | 高 | `game_save` 传 `dry_run: true` 绕过 `allow_write`，并真实落盘，占用一个手动槽 | `native.cpp:228、584`；`tools.ts:163` | Gemini、astra | 代码 |
| 8 | 高 | 原 WP7 场景 A（1 km 主线、600 m 鼻端、`3→2+1`、主线 2 车道、全局 laneLink 缺口 0）未达成：实测 524 m 主线、276 m 鼻端、`3→3+1`，全局缺口字段为 null，"11 条后继"只是单路内部检查 | `build/final-readback.txt` | 三方 | 证据 |
| 9 | 中 | 写前备份和撤销占用 0–6 号手动槽，从不回收；一次分段 + 撤销用 3 个槽 | `road_edit.lua:476-490` | 三方 | 代码 |
| 10 | 中 | 双向 6→4 渐变中分隔带半宽同步由 1.5 m 收到 1.0 m，外缘净偏移 4.25 m，按路面边缘计最大局部渐变率约 1/45.8，超过 1/50；按被取消车道计则是报告的 1/51.91。对向实为 2→3 加车道，而 `LA-TAPER` 未核实 | `build/taper-reloaded.txt` 的 `width_polys` | Gemini | 部分（系数已确认，合规与否取决于规范对渐变率的定义，交 WP2-1） |
| 11 | 中 | 规范表 44 条中 41 条 `quote` 为空；三份规范 PDF 是扫描件，`.txt` 只有换页符，"42 条对应原文"没有可审计材料；`LD-POS`、`BL-ONE` 把"宜"级混成 `shall`；roadkit 不使用 `strength` 字段 | `standards/cn-road-standards.json`；`standards/sources/` | Gemini、astra | 代码 |
| 12 | 中 | `LANE-COUNT` 把高速和一级公路、四档速度合成"至少 4 车道"；审查方称 B01 表 4.0.3 对 120 km/h 高速要求至少 6 车道 | `cn-road-standards.json`；`plan.cpp:385-388` | astra | 未核实（交 WP2-1） |
| 13 | 中 | `EXIT-TAPER` 漏了表 10.2.5 注 1（单车道出口按长度控制），规划器统一取长度与渐变率的较大者 | `plan.cpp:259-266` | astra | 部分 |
| 14 | 中 | 按里程减道只支持一对模板 `EXPWY_3L_SR_34.5m_120 → EXPWY_2L_SR`；原生写入只支持 `MapLevel05` | `native.cpp:276`；`road_edit.lua:551` | Gemini | 代码 |
| 15 | 中 | MCP 测试只在 mock 上各调用一次；mock 不接 roadkit，接受真实 bridge 会拒绝的 `3→2+1`；Lua 写入内核没有测试；原 WP2 必测用例被更换 | `mcp.test.ts`；`mock/state.ts`；`plan_tests.cpp` | 三方 | 代码 |
| 16 | 中 | 分段撤销靠整档重载，撤销前只比较道路编号、模板、前后继和端点，可能连带回退非道路进度 | `road_edit.lua:362-394、646-659` | astra | 部分（静态分析） |
| 17 | 中 | 卸载脚本递归删除整个 `ue4ss` 目录，不按文件清单；用户后加的其他模组也会被删 | `tools/uninstall-bridge.ps1` | astra | 代码 |
| 18 | 中 | 第一阶段代码、文档、规范均未提交；证据全在被忽略的 `build/`；4 处链接指向不存在的 `docs/DEVELOPMENT-REPORT.md`；`WP7/results.md` 相对路径多跳一级；README 和 WP7 结果页仍说任意里程只走规划 | `git status`；`.gitignore`；README | 三方 | 代码 |
| 19 | 低 | 设计要求的写入限流（每秒 2 条）未实现 | `native.cpp` | Gemini、astra | 代码 |
| 20 | 低 | 重复安装检测到标记直接退出，不会更新改过的文件；分段几何控制点高程写成起点高程；截图尺寸上限 MCP 与 Lua 不一致 | `install-bridge.ps1:24-31`；`road_edit.lua:692-701`；`tools.ts:99` | Gemini | 部分（第一项已确认） |

## 没有覆盖的部分

- 规范 PDF 原文逐条比对（扫描件，没有 OCR）。
- 截图与回执数值的逐张核对；120 s 采样中实际进入匝道的车辆数。
- 动态复现：上表 5、6、16、17 的触发路径来自静态分析，需要在可丢弃的隔离副本上实验。
- `traffic_read.cpp` 硬编码地址的反汇编复核。

## 对第二阶段的处理

> 2026-11-28 更新：游戏更新了原生横断面系统，项目改为 MCP 接入，原第二阶段计划已作废并删除，下列去向仅作历史记录。

每条问题在原第二阶段计划里的去向：1 → WP2-5/6/7；2 → P2-A、WP2-3；3、11、12、13 → WP2-1、WP2-2；4、5、6、9、16、19 → WP2-4；7、14 → WP2-4；8 → D12、WP2-7；10 → WP2-1 第 3 题；15 → WP2-8；17、20 → WP2-9；18 → WP2-0。
