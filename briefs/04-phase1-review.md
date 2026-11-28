# 审查说明：第一阶段验收结论与交付质量

> 只读审查。不要修改项目文件，不要启动游戏。项目根目录 `E:\Codex-bulid\Alignment_Demo_optimizing`；`build/` 被 `.gitignore` 忽略，但证据文件都在里面，可以直接读。

## 目的

第一阶段（WP0–WP8，WP9 未做）已出验收报告 `docs/DEVELOPMENT-REPORT 验收报告1.md`。接下来要据此制定第二阶段计划，所以要先弄清：报告里的结论哪些有充分证据、哪些说过头，以及代码和交付物本身的质量问题。第二阶段将把"玩家可视化编辑界面"列为必交付，所以也请特别看"玩家能自己用"这一类说法是否成立。

背景文档：`docs/DESIGN.md`、`docs/DELIVERABLES.md`（原验收标准）、`probe/REPORT.md`、`docs/USER-GUIDE.md`。

## 要核对的结论（每条附证据位置）

- C1 按里程分段减道正式写入：811.678 m 单向直路在 282.000 m、563.250 m 切成三段（282.000 / 281.250 / 248.428 m），保存为 `百里坦途_05_05` 并重载，接缝 < 1 mm，交通三组路径可达、卡死 0。证据：`build/split-write-acceptance.txt`、`build/p0-split-refinement/split-geometry-audit.json`。
- C2 主动撤销：独立干净档一次撤销后 `road_list` 与道路 1 的 `road_get` 和写前逐项一致；早期复跑出现过道路编号重复。证据：`build/split-undo-level.json`、`build/split-undo-regression.stderr.txt`、`build/split-undo-final.json`、`build/split-undo-verification.json`。
- C3 分段中途失败：回执 `E_GAME_STATE`、`submitted: true`、`created_roads: 1`、`rolled_back: false`，随后只读查询显示已恢复。报告自认"同步回滚确认未通过"。证据：`build/split-rollback-level.stderr.txt`、`build/split-rollback-*.json`、`build/split-recovery-verification.*`。请判断这个缺陷对用户存档的实际风险。
- C4 双向 6→4 渐变：原生连接段 292.004 m，外侧车道 3.75 → 0，最大局部渐变率约 1/51.91，满足 1/50；280.25 m 请求被 `LD-TAPER` 拒绝；撤销恢复六车道。证据：`build/taper-write-acceptance.txt`、`build/taper-reloaded.txt`、`build/taper-undo-acceptance.txt`、`build/real-rule-checks.txt`。
- C5 单向 3→2：`road_lane_drop` 在原生连接段把车道 −3 收至 0，下游两条 3.75 m 车道，预览与读回一致，撤销恢复。证据：`build/oneway-drop-write.txt`、`build/oneway-drop-reloaded.txt`、`build/oneway-drop-undo.txt`。
- C6 原生分流 `3→3+1`：主线 0 连匝道 2，请求 276.000 m、读回 276.145 m；原生寻路 `0:-5→2:-1` 可达；13 次采样 120.02 s 卡死 0；`traffic_verify` 11 条后继缺口 0。证据：`build/final-readback.txt`、`build/traffic-observation.txt`、`build/ramp-undo-acceptance.txt`。原 DELIVERABLES 的 WP7 场景 A 要求的是 `3→2+1` 且主线 2 车道，请判断"WP7 通过"的表述是否成立。
- C7 规范数据：44 条通过 JSON Schema，42 条对应原文；D21 §5.8.3 为 `N_C = N_F + N_E − 1`，因此 `3→2+1` 触发 `LB-DIV-2`。证据：`standards/cn-road-standards.json`、`standards/SOURCES.md`、`standards/schema.json`、`standards/sources/d21.pdf`（及 b01、d20）。请抽查 `LB-DIV-*`、`BL-CONT`、`BL-ONE`、`LD-TAPER`、`LD-POS`、`EXIT-TAPER` 的数值、条文号和原文是否对得上。
- C8 测试：报告称 "4 个 Vitest 测试覆盖 22 个工具及断线、禁写、预览"，roadkit 测试通过。证据：`src/mcp-server/tests/mcp.test.ts`、`src/roadkit/tests/plan_tests.cpp`。原 DELIVERABLES WP2 列了必测用例（3→1+1 违反 `LB-DIV-1` 等），请对照。
- C9 游戏文件完整性：首轮与 Steam 原版 25,705 项基线一致；Steam 更新后 5,264 CHANGED、0 MISSING、12 ADDED；新版 EXE 被安装脚本拒绝。证据：`build/final-steam-verify.txt`、`build/transaction-steam-verify.txt`、`build/updated-executable-check.txt`、`build/final-installation-audit.txt`、`tools/*.ps1`。
- C10 违规拦截：120 km/h 提交 5% 纵坡命中 `GRADE-MAX`，在备份和建造之前返回 `E_STANDARD_VIOLATION`，前后道路列表一致。证据：`build/real-rule-checks.txt`、`src/bridge/lua/road_edit.lua`。
- C11 "玩家如何操作新道路编辑系统"一节：报告把 MCP 调用流程写成玩家操作方式。请判断第一阶段交付对不使用 AI 客户端的玩家是否可用。

## 另外请看的质量问题

- 代码：`src/bridge/lua/road_edit.lua`（写入状态机、失败与回滚路径、`mouse()` 模拟输入、关卡写死）、`src/bridge/lua/main.lua`、`src/bridge/native.cpp`（管道 ACL、消息上限、版本保护、限流）、`src/mcp-server/src/*.ts`。重点：失败时会不会留下半提交的路网、错误码是否如实、有没有会误伤用户存档的路径。
- 交付物：git 状态（第一阶段全部代码和文档未提交，`build/` 被忽略）、README 与各结果页的链接是否失效（例如 README 指向 `docs/DEVELOPMENT-REPORT.md`）、复验步骤能否被第三方照做。
- 原 DELIVERABLES 的完成标准里，哪些没有达到却被写成完成。

按 claims 类审查：看证据够不够、有没有说过头、有没有混淆因素。只为具体疑点跑定向的只读命令。
