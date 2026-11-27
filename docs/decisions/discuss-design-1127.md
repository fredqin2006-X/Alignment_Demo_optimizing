# 决策记录：道路功能扩展与 MCP 接口的技术路线

- **日期**：2026-11-27
- **foreman plan**：`20261127-223919-1j3z`（discuss · complex · 组 `design-1127`）
- **议题**：[../../briefs/02-design-discussion.md](../../briefs/02-design-discussion.md)
- **结论落地**：[../DESIGN.md](../DESIGN.md) v1.1、[../DELIVERABLES.md](../DELIVERABLES.md) v1.1

## 参与情况

| 席位 | 模型 · 推理强度 | run_id | 结果 | 用量 |
|---|---|---|---|---|
| 0 Claude Code（主持方） | claude-opus-5-5（自报） | `20261127-224003-kc7b` | 提交 | 不统计 |
| 1 | gpt-6.2-sol · xhigh（Codex CLI） | `20261127-224011-wmjh` | **失败**：401 `invalid_api_key`（Codex 直连 api.openai.com） | 0 |
| 2 | gpt-6.2-astra · high（Codex CLI） | `20261127-224013-tghd` | **失败**：同上 | 0 |
| 3 | gemini-4-neon · high（Opencode CLI） | `20261127-224021-i97p` | 完成，502 s，无越界写入 | 输入 1,688,555（缓存 66%），输出 17,734；费用 $2.16（按官方 API 价格） |

配置要求 4 个外部席，实际只启动了 3 个：glm-5.3（CodeBuddy）因本机 CodeBuddy 设置被 foreman 拒绝启动。最终只有 1 份有效的外部意见，**讨论不完整**。因为各方没有实质分歧需要交叉挑错，所以没有做第 2 轮。缺 GPT 系意见这一点，留给执行前的一次 review 补上（见 DESIGN 附录）。

## 候选方案

- **Claude Code**：UE4SS C++ 单宿主（`AlignmentBridge`）+ 外部 MCP server（命名管道）。道路功能翻译成原生对象，走原生提交。第 0 阶段先做运行时探针。规范数值放在独立的数据表里，每条带出处。
- **gemini-4-neon**：主体与上面相同，即 UE4SS C++ Mod + 离线 C++ 几何规范内核 + 外部 MCP（命名管道）+ ImGui 面板。另外补充了几样东西：
  - 游戏内嵌 esmini OpenDRIVE，所以应把数据注入原生 OpenDRIVE 管线；
  - 构建门槛高时的路线 B（Lua + Win32 DLL），以及最后退路路线 C（自写代理 DLL）；
  - MCP 闭环先于道路功能；
  - 伴生存档文件；
  - 严格国标与关卡尺度之间的冲突。

## 观点与去留

### Claude Code（自评，run `20261127-224003-kc7b`）

| # | 观点 | 去留 | 理由 |
|---|---|---|---|
| P1 | UE4SS C++ 单宿主 + 外部 MCP server，经本机命名管道通信 | ✅ 接受 | Gemini 独立得出相同结论；不改原文件，一个宿主同时承载两项功能 |
| P2 | 道路功能不自造网格和交通，翻译成原生对象后走原生提交 | ✅ 接受 | 后来核实到游戏内嵌 esmini OpenDRIVE（P9），进一步支持这一点 |
| P3 | 先做运行时探针（P0），再定接口 | ✅ 接受 | 最大的未知点只能在运行时回答 |
| P4 | 质疑"3→2+1 可能违反车道平衡" | ❌ 拒绝 | 自己复核：分流的车道平衡式 N ≥ Nc + Ne − 1 → 3 ≥ 2，满足；N ≤ Nc + Ne 也满足。真正要核实的是"基本车道数连续"（DESIGN 中的 `BL-CONT`）。Gemini 的结论同样是 3→2+1 满足平衡 |
| P5 | 规范数值放进独立数据表，每条带条文出处；与游戏表冲突时取更严者 | ✅ 接受 | Gemini 主张"基础限值优先读游戏表"，两者合并为：两边都读，取更严者 |
| P6 | UE4SS Lua 只用于探针，不作最终形态 | ⚠ 部分接受 | 作为主路线仍成立；但 Gemini 的路线 B（Lua 胶水 + Win32 DLL）是构建门槛不满足时的合理退路，已加入（P11） |

### gemini-4-neon（run `20261127-224021-i97p`）

| # | 观点 | 去留 | 理由与核实 |
|---|---|---|---|
| P7 | RE-UE4SS v4.0.0 已支持 UE 5.8；采用 `dwmapi.dll` 代理 + `ue4ss\` 子目录；有 `.jmap` 和 C++ SDK 生成器 | ✅ 接受 | 已打开 v4.0.0 发布页核实，原文为 "Added support for UE Version 5.8"，以及关于 ue4ss 子目录、SDK generator、`.jmap` dumper 的说明 |
| P8 | 使用 2026-11-18 之后的 `experimental-latest`（含 #1501 修复） | ⚠ 部分接受 | #1501 的修复属实。但该页面显示的发布日期是 12 月 29 日、没写年份，又写着此后 main 上有 1004 个提交，很可能早于 v4.0.0，"11-18 之后"的说法不成立。改为 P0 先用 v4.0.0 正式版 |
| P9 | 游戏内嵌 esmini `roadmanager`，道路就是 OpenDRIVE 表示；扩展应写入原生 OpenDRIVE 管线 | ✅ 接受 | 已在 `recon\strings_road.txt` 核实：`RoadManager.cpp` @ `0x9813ce0`、55 处 `roadmanager::*` 符号、`Traffic.DumpXodrNetwork`（"Log esmini lane list…"）、direct junction 报错串 @ `0x9815710`。DESIGN 的 S2 因此改写 |
| P10 | 几何和规范逻辑放进与 UE 无关、可离线单测的 C++ 内核 | ✅ 接受 | 与 DESIGN v1 的 `roadkit` 一致 |
| P11 | 路线 B：预编译 UE4SS + Lua 反射胶水 + 独立 Win32 DLL | ✅ 接受 | 编译 C++ mod 要把 GitHub 账号关联 Epic 账号（官方指南原文："Make an Epic account and link it to your GitHub account"），README 还要求 MSVC ≥ 14.43、Rust ≥ 1.73、CMake ≥ 3.22。门槛真实存在，退路有必要。新增 D7 |
| P12 | 路线 C：自写 `dwmapi.dll` 代理 + 特征码 | ⚠ 部分接受 | 列为最后退路，不排期，工作量和维护成本都高 |
| P13 | 先打通 MCP 闭环，再做道路新功能，便于自动化验收 | ✅ 接受 | DELIVERABLES 的顺序本来就是 WP4–WP6 在 WP7 之前，现已在 G3 和验收中明确依赖 MCP 自动化 |
| P14 | 严格国标可能与 Demo 关卡尺度冲突；区分硬性条款和间距类条款，提供告警兼容模式 | ⚠ 部分接受 | 区分"应"和"宜"（`strength` 字段）可以采纳。但用户要求"严格按照国标"，默认两级都拒绝；是否允许把"宜"级降为警告，交用户决定（新增 D8） |
| P15 | 原生字段不够时，用伴生文件 `<存档名>.dsext.json` 保存变断面数据，不改 `.dsarchive` | ✅ 接受 | 作为 S2 的持久化退路；`OnSaveGamePreBP` 在 EXE 中有原文。新增 D10 |
| P16 | 玩家 UI 用 UE4SS ImGui 悬浮面板，不用 pak 覆盖蓝图 | ✅ 接受 | 不替换原版资产，抗更新；写入 WP9 |
| P17 | 命名管道再加每会话随机 Token | ❌ 拒绝 | Token 只能放在当前用户可读的文件里，能读到它的进程也能直接连当前用户 DACL 的管道，额外隔离几乎为零，徒增复杂度。保留"当前用户 DACL + 默认不允许写"的设计 |
| P18 | UE（左手系，cm）与 OpenDRIVE（右手系，m）的换算收口到单一模块，用往返测试锁定 | ✅ 接受 | 新增 `roadkit\coords.hpp` 和往返测试 |
| P19 | 增加工具：地形高程采样、交通连通验证、模板列表、重做 | ⚠ 部分接受 | 新增 `terrain_sample`、`traffic_verify`、`cross_section_templates`；重做（redo）暂不做，原生撤销栈要等 P0 摸清 |
| P20 | 用 `Traffic.DumpRoadLanes`、`DumpXodrNetwork`、`DumpStuck` 自动验收 | ✅ 接受 | 三条命令字串都在 EXE 中核实过；已写进 WP7 验收 |
| P21 | MCP server 用 Python | ❌ 拒绝 | 没有比 TypeScript 更强的理由（Gemini 自己也写了"Python/Node"），保持 TS，与 mock bridge 和测试统一 |
| P22 | 规范数值的"常见量级"（直接式渐变率约 1/15–1/25、车道缩减约 1/50–1/70、各级车道宽度等） | ❌ 不采纳为数值 | Gemini 自己也标了"待核实"。按原则不凭记忆入库，全部交给 WP1 对照原文核实 |
| P23 | 一次分流或缩减最多减少 1 条基本车道 | ⚠ 部分接受 | 作为待核实规则 `BL-ONE` 加入 WP1，不当作已知结论 |
| P24 | P0 需确认 `SeparateRoad` 语义、`Traffic.*` 是否可调、撤销栈是否可反射、截图入口 | ✅ 接受 | 已写入 P0 的报告问题 |
| P25 | 构建环境和 Epic 账号关联需要用户确认 | ✅ 接受 | 新增 D7 |

## 最终方案（相对 Claude Code 原方案的变化）

主体与 Claude Code 原方案相同：UE4SS C++ 单宿主 + 外部 MCP + 原生提交 + 探针先行。经核实后改动如下：

1. 道路数据的落点明确为原生 OpenDRIVE 管线（S2 改写），持久化退路是 `.dsext.json`。
2. 增加路线 B（构建门槛退路）和路线 C（最后退路）。
3. P0 用 UE4SS v4.0.0 正式版，靠它的 `.jmap` 和 SDK 生成器测绘反射接口；探针问题从 6 个扩到 10 个。
4. 增加单一坐标换算模块；MCP 新增 3 个工具；WP7 验收改为可脚本化的交通诊断。
5. 自己原先关于车道平衡的质疑撤回（P4）。

> **按 foreman 要求显式标注**：最终方案的主体基本等于 Claude Code 的原方案。外部只有 1 席有效，且该席的核心结论与原方案一致，没有被驳回的外部反对意见。被拒绝的 P17、P21、P22 属于细节或数值来源问题，不是对原方案的反对。由于外部独立意见不足，建议执行前补一次 review。

## 待确认

见 DESIGN §8：D1–D10。其中 D1（UE4SS 加载方式）、D6（是否启动游戏做 P0）、D7（构建环境）是开工 P0 的前提。
