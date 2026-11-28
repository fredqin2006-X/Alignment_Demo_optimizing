# WP2 实机验收 · 2026-11-28

在独立工作树 `build/phase3-wp2` 使用本分支的 NativeDll、Lua 和 MCP。计划所列的三项场景均已取证。另有一项带短匝道原生提示的存档连接未通过，详情见下文。游戏、桥接和本次中继均已退出。[最终进程及 EXE 核验](final-idle.json) · [最终卸载核验](final-clean.txt)

| 验收项 | 实机读回 |
| --- | --- |
| 连续默认写入 | 新档连续 22 笔，9 次建路、8 次删除、2 次整路换模板、2 次选择模板、1 次分流。每笔回执的 `backup` 都为 null，22 次操作 ID 均可重查，手动槽逐笔为 0。[逐笔核对](test-user-7037f502-3140-4846-83db-ea60784b3024/checks.jsonl) |
| 两份新档 | 下表两档各完成保存、重载、逐种道路写工具续写、另存、再重载。每档两次显式保存均产生新文件。 |
| 超时不重放 | 在真实 stdio MCP 和桥接间，将一笔非预演建路的客户端等待缩至 250 ms。调用返回 `E_TIMEOUT / effect: unknown`。以原 ID `op-ED594C1A-1AFF-470B-8FD4-4BDF6B375D6E-9` 查询得到 `applied`、道路 2。道路集合从 0、1 变为 0、1、2，既有道路与手动槽哈希一致，只发过一次建路。[逐笔核对](test-user-7037f502-3140-4846-83db-ea60784b3024/checks.jsonl) · [请求与读回全文](test-user-7037f502-3140-4846-83db-ea60784b3024/receipts.jsonl.gz) |
| 七槽边界 | 第二份验收档另存后已有 2 槽。5 次显式备份分别新增槽 3–7，旧槽哈希逐次一致。满槽默认选择模板成功。随后显式备份返回 `E_GAME_STATE`、`submitted: false` 和「原生写入所需的空存档槽不足」，按 ID 查回同一错误，7 个文件和两条道路保持一致。[逐笔核对](test-user-9306ee17-c732-4129-b50f-f4187082dc4b/checks.jsonl) |

## 两份独立验收档

| §5 新建目录与证据 | 首次载入 | 另存及再次载入 |
| --- | --- | --- |
| [4c444612，PID 19204](test-user-4c444612-e467-4ee8-85af-6d2943559aa0/checks.jsonl) | [选择 Manual_1](test-user-4c444612-e467-4ee8-85af-6d2943559aa0/load-manual-1.jpg)，道路 0 | [选择 Manual_2](test-user-4c444612-e467-4ee8-85af-6d2943559aa0/load-manual-2.jpg)，恢复道路 0、1 |
| [9306ee17，PID 25796](test-user-9306ee17-c732-4129-b50f-f4187082dc4b/checks.jsonl) | [选择 Manual_1](test-user-9306ee17-c732-4129-b50f-f4187082dc4b/load-manual-1.jpg)，道路 0 | [选择 Manual_2](test-user-9306ee17-c732-4129-b50f-f4187082dc4b/load-manual-2.jpg)，恢复道路 0、1 |

两档都只建一条独立六车道主线后保存，随即从原生菜单载入该槽。首次载入后先将道路 0 改为四车道、再改回六车道，逐次核对目标模板、回执和实际车道数组。随后选择四、六车道模板，建独立道路 1 后撤销，再建道路 1 后删除。这四次建路及移除都逐笔保留道路 0 的几何、车道与连接。分流后新匝道使用 ID 1，两档主路连接里程均为 99.665559376059 m。另存前后读回一致。额外建道路 2 后从槽 2 重载，道路 2 消失，主路、匝道、连接里程及横断面均与另存前一致。读取在载入期间曾报「原生道路未提供 OpenDRIVE 快照」，仅读取等待就绪。几何比较沿用项目 harness 的长度与端点 0.05 m、控制点 0.20 m 容差。横断面数组逐项比较。[第一档完整请求](test-user-4c444612-e467-4ee8-85af-6d2943559aa0/receipts.jsonl.gz) · [第二档完整请求](test-user-9306ee17-c732-4129-b50f-f4187082dc4b/receipts.jsonl.gz)

## 原生反馈、范围与未达项

- 确认框原文「是否切换横断面」「本次删除会影响关联道路，需要更新并提交」。短匝道分流回执同时含 `applied` 和 `show_tip` 原文「匝道长度不足」，原生等级未知。较长几何分流的两份回执中，`game_messages` 为空。[短匝道与确认框记录](test-user-7037f502-3140-4846-83db-ea60784b3024/checks.jsonl) · [长匝道记录](test-user-4c444612-e467-4ee8-85af-6d2943559aa0/checks.jsonl)
- **短匝道存档连接一致性未达成。** 混合写入档首次分流读到 0→1（159.31407449651 m），首次保存后的读取已为空。第二次分流读到 2→3（159.27260393311 m），另存后仍可读。再次载入后道路 0–3 都在，2 的连接为空。原始读回无法判定连接在存档、原生对象重建或桥接枚举的哪一环消失。该档未计入两份合格档。[时序摘录](test-user-7037f502-3140-4846-83db-ea60784b3024/short-ramp-history.json) · [原始请求](test-user-7037f502-3140-4846-83db-ea60784b3024/receipts.jsonl.gz)
- 范围守卫维持原判。三条路时对道路 2 换模板，`OverlapManager.Map_Passing` 有 3 条、所有者 0。另一档虽只剩路 0，`JunctionManager.Map_RoadPassing` 仍有 2 条、含所有者 1。两次均取消原生确认框并返回 `E_GAME_STATE / submitted: false`。[多路读回](test-user-7037f502-3140-4846-83db-ea60784b3024/checks.jsonl) · [残留条目读回](test-user-4a3c105c-6ba1-4202-be30-05ce8765c736/checks.jsonl)
- 修复前两次实机预览停在提交前。第二次读到关卡选区 `BP_CloRoad_C` 与编辑器属于同一 world，预览 ID 为 0。现在用当前编辑器的 `GetCloRoadAnchor(id)`、核心编辑 ID、对象身份及所属 world 核对该选区。在 UE4SS 枚举回调外报告读回不一致，以保留结构化错误。双编辑器并存时的静态入口证据来自 WP1。WP2 两份验收档未逐帧计数。人为更换选区、世界、编辑器或核心几何的拒绝由离线夹具覆盖。[首次阻点](test-user-8df07c59-5e10-4ff1-b146-3e0835c9b0d3/checks.jsonl) · [同世界选区原始取证](test-user-59f4a649-9112-4202-a896-f3b3d69f0b7b/receipts.jsonl.gz) · [生产 Lua 夹具](../../../../src/bridge/tests/scoped_undo.lua)

## 环境与复核

安装前 Shipping EXE 的 SHA-256 为 `7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D`，收尾复核相同。三次脚本安装各为 0 改动、0 缺失、26 新增，对应 DLL 与 Lua 均与工作树逐文件一致。两次诊断换版及最终卸载均核验为 0/0/0。[入场基线](before.txt) · [初装](installed.txt) · [初装文件](loaded-files.json) · [诊断前卸载](selection-clean.txt) · [诊断安装](selection-installed.txt) · [诊断文件](selection-files.json) · [修复前卸载](anchor-clean.txt) · [修复安装](anchor-installed.txt) · [修复文件](anchor-files.json) · [收尾基线](final-clean.txt)

六个 `dev-env.ps1 -StartGame` 隔离用户目录共生成 13 个手动地图存档，其中 7 个来自显式保存、6 个来自显式备份。清单逐个列出原生名称、相对路径、字节数和 SHA-256，同时列出游戏初始化的任务记录。二进制存档留在各自的 `build/test-user-*`。每份 `checks.jsonl` 保留写入及断言摘要，相邻的 `receipts.jsonl.gz` 是完整调用日志的无损压缩。[全部存档清单](archive-manifest.json)

驱动使用既有 WP7 的单 PID 中继、UI 和道路比较器。在脚本安装并核验后，`tools/wp2-session.ps1 -Action start` 建立新隔离会话，`node tools/wp2-live.mjs init create:140 save load:1 panel apply:0,4 apply:0,6 select:4 select:6 create:-100 undo:1 create:-100 delete:1 longramp:0 save create:-100 load:2` 执行完整验收档场景。`tools/wp2-session.ps1 -Action close` 关闭并检查空闲。超时场景通过 `timeout:-100` 单独启动测试进程。[会话脚本](../../../../tools/wp2-session.ps1) · [场景驱动](../../../../tools/wp2-live.mjs) · [测试用短超时入口](../../../../tools/wp2-timeout-server.mjs)

离线回归共 55 项，桥接 11 项、RoadKit 1 项、MCP 43 项，均通过。[桥接](bridge-tests.txt) · [RoadKit](roadkit-tests.txt) · [MCP](mcp-tests.txt)
