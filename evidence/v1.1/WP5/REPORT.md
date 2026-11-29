# WP5 v0 项目技能交付报告

分支 `v1.1/wp5`，基线 `01658e2`。离线交付及执行方检查完成，主持方通读审查与合入后的独立 agent 实机试用待办。

## 交付

[alignment-mcp](../../../.claude/skills/alignment-mcp/SKILL.md) 共 158 行，正文 153 行，正文从标题开始计数。

| 起始行 | 章节 |
| ---: | --- |
| 8 | 会话开场 |
| 27 | 写入循环 |
| 68 | 回执语义 |
| 96 | 完成的定义 |
| 115 | 恢复与撤销 |
| 134 | 取景 |
| 145 | 禁止事项 |
| 153 | v1 待补 |

完成清单要求最终档审查无待处理项、所有连接 `applied`、重载 `topology: verified`，并按任务核对几何和俯视、斜视截图。涡轮试验八向可达后仍有四条待处理提示。独立验收也曾在重载未核验时停止续写，并发现选择模板无法证明已新增道路。技能将这些结果分别纳入交付核对。[涡轮试验](../../v1.0/Turbine/REPORT.md) · [独立验收](../../v1.0/WP6/REPORT.md)

## Codex 项目级技能发现

本机 PATH 中没有 `codex`。从桌面版进程定位内置 `codex.exe` 后执行 `--version` 和 `--help`，确认是 `codex-cli 0.171.0-alpha.13.2`。帮助未列出扫描目录。对同一可执行文件执行 `rg -ao` 搜索项目级目录字面量，匹配 `.agents/skills`，未匹配 `.claude/skills`。这是本机构建的静态佐证。

官方 Codex 文档明确说明 CLI 从当前工作目录向上扫描至仓库根的各级 `.agents/skills`。因此本次交付在 `.claude/skills` 的文件需要 Codex 显式读取，不能依赖项目级自动发现。建议主持方在 `Agents.md` 写明使用 ALIGNMENT MCP 前读取 `.claude/skills/alignment-mcp/SKILL.md`，共用同一个文件。本次未运行技能发现会话。[OpenAI Build skills](https://learn.chatgpt.com/docs/build-skills#where-codex-loads-local-skills)

## verification

- 预检用 `git status --short --branch` 和 `git rev-parse --short HEAD` 确认干净基线。Node v24.18.0 可用，`python -c 'import yaml; print(yaml.__version__)'` 确认 PyYAML 6.0.4。`rg --files src/mcp-server -g '*.test.ts'` 找到 8 个测试文件，本工作树无本地 Vitest 依赖。文档校验无需安装或运行 MCP 测试。
- `@'…'@ | python -X utf8 -` 用 PyYAML 解析 frontmatter，确认只有 `name` 和 `description`，并核对正文行数。脚本从 `src/mcp-server/src/tools.ts` 提取 `define` 注册键，与技能正文及描述的工具名逐个比对，24/24 存在。
- 工具匹配结果为 `camera_focus`、`camera_get`、`camera_move`、`camera_orbit`、`camera_set`、`camera_zoom`、`cross_section_apply`、`cross_section_get`、`cross_section_templates`、`design_review`、`edit_undo`、`feedback_ack`、`game_reload_checkpoint`、`game_save`、`game_status`、`operation_get`、`road_connect`、`road_create`、`road_diverge`、`road_get`、`road_list`、`road_merge`、`traffic_verify`、`view_screenshot`。`tools/list` 是 MCP 协议方法。`road_crossings` 只在 v1 待补标题出现，脚本确认当前未注册。
- 同一脚本确认技能引用的 `docs/USER-GUIDE.md`、`docs/PROTOCOL.md`、`docs/v1.1/MCP-PLAN.md` 均存在。额外运行 skill-creator 的 `quick_validate.py .claude/skills/alignment-mcp` 检查技能格式，返回 `Skill is valid!`。
- `git status --short --untracked-files=all` 仅列出两份交付文件。未启动游戏、连接游戏管道、提交或推送。

## suggestions

- 本分支的 `docs/USER-GUIDE.md` 仍按 `1.0.0` 给出写入前提，两份手册未说明 `road_connect` 和 `road_diverge.destination`。`tools.ts` 已定义两者，计划 §3.2 与 U14 明确纳入 v1.1 发布契约。技能依据现有定义和实时能力编写。WP0 合入时可复核手册与发布契约的一致性。
- `view_screenshot` 的 TypeScript 输入 schema 将宽高分别设为可选，上限为 8192。协议写明真实视口要求宽高成对，且上限为 4096×4096。两处约束处在不同层，避免根据工具 schema 推断游戏可用尺寸。技能未写自定义尺寸，沿用实际视口取景。
- `game_reload_checkpoint` 的工具描述说使用 `checkpoint_id`，请求 schema 的键是 `save_operation_id`。手册给出的映射与此一致，技能写明传本次会话的检查点 ID，并区分用于查询重载操作的 `operation_id`。
