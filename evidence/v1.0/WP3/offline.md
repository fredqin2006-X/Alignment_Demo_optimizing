# v1.0 WP3 离线验证

2026-11-28，分支 `v1.0/wp3`，从 `main` 的 `0a1cbc5` 派生。只构建与运行离线测试。

## 审查

- 按 G1/U7 锁定生产判定。原生 NearbyOd/0 试验在 0 km/h 等待到桥接超时，GeoInfo 只有显示文本，缺少道路版本与原生判定枚举。
- C++ 夹具覆盖原文告警、确认后仍为 `not_evaluated`、局部读取、读取失败时保留原反馈、迟到未归属消息、截断、检查点恢复与跨编辑器 ID 复用。显式请求包含未读到的 ID 时，`native_reads.road_version` 为 `null`，已知台账版本单列为 `tracked_road_version`。
- `coverage.missing_evidence` 逐路列出缺失的版本绑定原生通过证据，以及读取失败时缺失的规范日志。空目标、未归属反馈和截断各有单独的记录。

## 逐路读取

- Lua 回放来自[第三阶段 WP1 的原始记录](../../mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/events.jsonl)。核对七项质量的 `Unit`、`Value`、`Score` 与原生原值，并验证 UTC 读取时间及核心道路 ID 不匹配时缺少版本绑定的行为。
- `road_version` 为桥接台账版本。工程量保留原生报告，通过 `quantity_items[].field_path` 标注已读数值字段，`[]` 对应数组中的各元素。工程量接口未报告单位，字段单位标为 `null`。`coverage.quantity_source` 记录读取入口，`quantity_attribution` 为 `unknown`。
- 历史竣工画面只支持三项全图极值的对照。离线实现统一返回 `comparison_granularity: "native_read_only"`。同一路的界面对照与本轮全图对照均待实机取证。[第三阶段全图对照](../../mcp3/WP4/REPORT.md)

## 离线结果与合入

- `alignment_native` 构建成功，`ctest --test-dir build/bridge --output-on-failure` 通过 15/15。[桥接测试](offline-bridge-tests.txt)
- `npm run build` 通过，工作树内两项 WP3 专项测试通过。临时副本接入模拟器辅助函数后，公开 MCP 冒烟验证道路评估、显式请求中未读道路的覆盖，以及生产契约下车辆试验写工具不对外发现。两项 WP3 专项和两项既有反馈回归共通过 4/4。[MCP 测试](offline-mcp-tests.txt) · [模拟 MCP 回执](offline-release-mock.json)
- WP2 合入后，在 `mock/state.ts` 引入 `./assessment.js` 的 `mockReviewCoverage` 与 `mockRoadEvaluation`。`review()` 使用 `mockReviewCoverage(roads, this.versions, this.roads)`。`road.evaluate` 获取道路后使用 `mockRoadEvaluation(road, this.versions[road.road_id] ?? null)`。协议快照由父任务在合入后重新生成。
- 短出口、短入口、主路和匝道的同路界面对照仍待 WP2 后的候选制品实机验证。
