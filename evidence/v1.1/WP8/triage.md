# WP8 离线分诊：目的端分流失败后的锁死

主持方 2026-11-29 离线分诊，没有启动游戏。依据 WP5 无技能试建的 MCP 回执 `build/v1.1-wp5b/build/wp5-runs/claude-baseline-r1/mcp.jsonl`（SHA-256 `b7459f661796f39771a2eec9a237ed9bcd04f0e9277d0240c2e858612b15c6a4`，下文“行”指该文件行号）和 `main` `1fd2f31` 的源码。结论都需要 WP8 实机确认。[WP5 评测](../WP5/eval.md)

## 时间线

| 行 | 操作 | 结果 |
|---|---|---|
| 205 | `-100` `road_diverge`，出发道路 0，`side: Left`，目的道路 1 | `partial`；`connection_status: opposite_direction`，请求出口、原生读回为入口（`m_RoadOut: false`） |
| 207 | `-101` 重载检查点 `-43` | `applied`，`topology: verified`，道路 0、1 |
| 209 | `-102` `road_diverge`，出发道路 0，`side: Right`，目的道路 1 | `E_GAME_STATE`「请求范围外的道路已变化」，`road_id: "1"`，`submitted: false`，`effect: unknown`；预览阶段有「匝道类型错误」 |
| 215 | `-105` 再次重载 `-43` | `E_BAD_PARAMS`「此检查点已请求重载，请用 operation_get 查询」，`reload_operation_id: -101` |
| 221 | `-108` 重载检查点 `-29` | `E_GAME_STATE`「重载后道路编号、几何或模板读回不一致」，`load_attempted: false` |
| 227–235 及以后 | `game_save`、`edit_undo`、`road_create`、`road_profile_set`、`cross_section_apply`、`cross_section_select`、重载 `-8` | 全部同一错误，直到人工停止 |

## `-108` 的不一致数据（道路 1）

| 项 | 编辑器核心 | 可见线形（左侧边线，T=0） |
|---|---|---|
| 起点 | (9058.04, 493.69) cm | (13995.95, −42060.25) cm |
| 终点 | (14524.43, 42014.53) cm | (14524.43, 42014.53) cm |
| 终点里程 | 89380.31 cm = 893.80 m | 840.76 m |
| 模板 | `EXPWY_4L_26m_100` | `EXPWY_4L_26m_100` |

道路 1 按 (140, −420) m 到 (140, 420) m 建成，可见线形与之吻合。核心起点 (90.58, 4.94) m 落在 `-102` 匝道控制点首点 (96, 6) m 附近。合理推断：`-102` 的目的端预览改写了道路 1 的核心，失败清理没有改回来，可见线形仍是旧的。

## 源码对应

- **D1 清理与报错**：`src/bridge/lua/road_edit.lua` 失败分支中，未提交预览的回滚只做 `Undo`（预览步骤属于出发道路时）和 `CancelOperate`，回滚结果只核对出发道路（扩展时）。之后 `unchanged_preview` 调用 `check_scope(state, actors)`，不排除出发道路和目的道路，所以目的道路未恢复被报成“请求范围外”，原始预览失败被替换。
- **D2 守卫挡住恢复**：同文件 `M.begin` 在 `count > 1 or same_world_reload_scope(...)` 时对所有写入方法先调用 `verify_reloaded_core`，未排除 `game.reload_checkpoint`。核心不一致时重载在载入前失败（`load_attempted: false`），`checkpoint.hpp` 随即还原该检查点的状态。
- **D3 检查点被锁**：`src/bridge/checkpoint.hpp` 的 `reload` 在 `reload_id` 非空且 `retry_allowed` 为假时拒绝；`retry_allowed` 只在重载结果 `topology` 非 `verified`、另一检查点载入，或 `observe_edit` 看到 `changed_roads(op)` 时置真。`-102` 未计为改动，所以 `-43` 在 `-101` 之后一直不能再载入。

## 待查（D4）

七次目的端分流全部 `partial`。`-100` 的方向相反可能来自对双向道路左侧的理解；`-56`（行 117）等在预览阶段收到「缓和曲线构建失败」「匝道类型错误」。v1.0 涡轮试验中同类分流成功过（`evidence/v1.0/Turbine/`）。需要实机重放区分调用方参数、桥接退化与游戏行为。
