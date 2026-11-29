# rc1 工具矩阵

隔离档 `test-user-99aae1a6-1608-4ffc-b986-4582833251a5`。同轮 [回执第 7 行](mcp-receipts.jsonl#L7) 的 `game_status.capabilities`、[第 8 行](mcp-receipts.jsonl#L8) 的 `tools/list` 和冻结协议的能力矩阵各有 34 个工具名。逐项集合比较无差异，实验参数 `destination` 单列。第 9 行读到空路网，初始有 7 个空槽。下表的数字都是本轮 JSONL 的实际行号。

| 工具 | 实测参数摘要 | 回执 | 与文档是否一致 |
|---|---|---|---|
| `game_status` | `{}`，主菜单和百里坦途各读一次 | `1.1.0`，`mode: level`、构建命中、`allow_write: true`、空槽 7（[5](mcp-receipts.jsonl#L5)、[7](mcp-receipts.jsonl#L7)） | 一致 |
| `operation_get` | 首条正式建路的 `operation_id` | `receipt` 与 `current_readback` 均返回（[36](mcp-receipts.jsonl#L36)） | 一致 |
| `camera_get` | `{}` | 支点、朝向、臂长、FOV（[10](mcp-receipts.jsonl#L10)） | 一致 |
| `camera_set` | `(0,0,14.25)`，`yaw:0`、`pitch:-82`、臂长 930 m | 实际位姿（[12](mcp-receipts.jsonl#L12)） | 一致 |
| `camera_move` | 世界坐标 `dx_m: 10` | 支点 `x:10`（[13](mcp-receipts.jsonl#L13)） | 一致 |
| `camera_orbit` | `dyaw_deg:3`、`dpitch_deg:-1` | 实际 yaw/pitch（[14](mcp-receipts.jsonl#L14)） | 一致 |
| `camera_zoom` | 目标臂长 850 m | 读回 850 m（[15](mcp-receipts.jsonl#L15)） | 一致 |
| `camera_focus` | `(0,0,14.25)`，臂长 900 m | 目标支点与实际臂长（[16](mcp-receipts.jsonl#L16)） | 一致 |
| `view_screenshot` | 1280×800，另传 `hide_ui:false` | PNG 路径及图像，对显式显示 UI 返回 `E_BAD_PARAMS`（[21](mcp-receipts.jsonl#L21)、[30](mcp-receipts.jsonl#L30)） | 一致，当前入口仅隐藏 UI |
| `road_list` | `{}` | 初始 `[]`，写入后有道路 0（[9](mcp-receipts.jsonl#L9)、[32](mcp-receipts.jsonl#L32)） | 一致 |
| `road_get` | 道路 0、匝道 1 | 道路几何、模板、原生连接记录（[33](mcp-receipts.jsonl#L33)、[65](mcp-receipts.jsonl#L65)） | 一致 |
| `terrain_sample` | `(-500,-350)`、`(500,-350)`、`(0,0)` | 按输入次序返回 3 个标高（[17](mcp-receipts.jsonl#L17)） | 一致 |
| `cross_section_templates` | `{}` | 原生目录、道路等级、设计速度和桥梁预设（[11](mcp-receipts.jsonl#L11)） | 一致 |
| `cross_section_get` | 道路 0 | `EXPWY_6L_33.5m` 及原生车道数组（[34](mcp-receipts.jsonl#L34)） | 一致 |
| `design_review` | 道路 0 | `issues: []`、`verdict: not_evaluated`（[38](mcp-receipts.jsonl#L38)） | 一致 |
| `feedback_ack` | 刻意不存在的反馈 ID，提供非空理由 | `E_NOT_FOUND`，当前版本没有该待处理反馈（[37](mcp-receipts.jsonl#L37)） | 与当前版本约束一致。有效反馈的人工接受未测试 |
| `traffic_verify` | 道路 0，另查匝道 1 至 2 的原生车道 `-1` | `native_lane_sections`，该路径 `reachable:true`（[52](mcp-receipts.jsonl#L52)、[76](mcp-receipts.jsonl#L76)） | 一致 |
| `road_evaluate` | 道路 0 | 道路版本、时间、质量和工程量（[35](mcp-receipts.jsonl#L35)） | 一致 |
| `road_profile_get` | 道路 0 加点前后 | `FCloRoad.Elevations`，厘米点列和曲线，半径缺项有原因（[45](mcp-receipts.jsonl#L45)、[49](mcp-receipts.jsonl#L49)） | 一致 |
| `road_structure_get` | 道路 0 桥梁放置前后 | 分侧路基、桥梁起终里程（[50](mcp-receipts.jsonl#L50)、[58](mcp-receipts.jsonl#L58)） | 一致 |
| `road_crossings` | 道路 0 周围 `bbox` | `crossings: []`，占地多边形和面积 `unavailable`（[51](mcp-receipts.jsonl#L51)） | 一致 |
| `vehicle_trial_get` | `{}`，隔离档未开启原生车辆试验 | `E_GAME_STATE`「当前世界没有试验车辆」（[18](mcp-receipts.jsonl#L18)） | 一致。已有原生试验的状态读回未测试 |
| `cross_section_select` | `EXPWY_6L_33.5m` | `ready:true`、`applied`（[23](mcp-receipts.jsonl#L23)、[24](mcp-receipts.jsonl#L24)） | 一致 |
| `cross_section_apply` | 道路 0，`EXPWY_4L_26m_100` | `ready:true`、`applied`，同路读回模板切换（[41](mcp-receipts.jsonl#L41)、[42](mcp-receipts.jsonl#L42)） | 一致 |
| `road_create` | 高速、100 km/h、六车道，双控制点 `LinearProfile` | `ready:true`，首交 `E_GAME_STATE` 视口前置检查，取景后 `applied`（[25](mcp-receipts.jsonl#L25)、[26](mcp-receipts.jsonl#L26)、[31](mcp-receipts.jsonl#L31)） | 两点一致。A2 六点 `LinearProfile` 案例的桥接限制在公开说明中缺少，见 [159](mcp-receipts.jsonl#L159) |
| `road_diverge` | 道路 0 右侧 K225，单车道直接出口，60 km/h | `ready:true`、`applied`、方向 `exit`，有等级未知的预览反馈（[62](mcp-receipts.jsonl#L62)、[63](mcp-receipts.jsonl#L63)） | 一致 |
| `road_merge` | 道路 0 右侧 K675，单车道入口，60 km/h | `ready:true`、`applied`、方向 `entry`（[67](mcp-receipts.jsonl#L67)、[68](mcp-receipts.jsonl#L68)） | 一致 |
| `road_connect` | `1.tail → 2.head` | `ready:true`、`applied`，连接段 3、`native_lane_paths`（[73](mcp-receipts.jsonl#L73)、[74](mcp-receipts.jsonl#L74)） | 一致 |
| `road_delete` | 独立临时道路 4 | `ready:true`、`applied`、`ok:true`，道路列表确认移除（[83](mcp-receipts.jsonl#L83)–[85](mcp-receipts.jsonl#L85)） | 一致 |
| `road_profile_set` | 道路 0 加点 K450，随后移动点 1 | `ready:true`、`applied`；实际加点 K449.917，实际移动至 27.793 m（[47](mcp-receipts.jsonl#L47)、[48](mcp-receipts.jsonl#L48)、[53](mcp-receipts.jsonl#L53)） | 一致 |
| `road_structure_set` | 道路 0，`BRG_EXPWY_STD`，K380–K520 | `ready:true`、`partial`；原生桥梁 K374.851–K525.342，左右两侧（[56](mcp-receipts.jsonl#L56)、[57](mcp-receipts.jsonl#L57)） | 一致 |
| `edit_undo` | 立即撤销临时建路 | `ready:true`、`applied`，道路列表确认移除（[79](mcp-receipts.jsonl#L79)–[81](mcp-receipts.jsonl#L81)） | 一致 |
| `game_save` | A1 初始路网，预检并正式保存 | `ready:true`、`applied`，槽 1、检查点可用（[39](mcp-receipts.jsonl#L39)、[40](mcp-receipts.jsonl#L40)） | 一致 |
| `game_reload_checkpoint` | 槽 1 的 `checkpoint_id`，附 `dry_run` 后正式重载 | `E_BAD_PARAMS`、`applied`，正式重载 `topology:verified`（[43](mcp-receipts.jsonl#L43)、[44](mcp-receipts.jsonl#L44)） | 与 schema 和正式契约一致。验收计划要求所有写入工具可做 `dry_run`，此项无法完成该步骤 |

`vehicle_trial_start {}` 与 `vehicle_trial_abort`（提供 `run_id`）均未列入公开能力，两项有效请求返回 `E_GAME_STATE`「桥接未适配此构建的写入操作」。先前给 `vehicle_trial_abort` 缺少 `run_id` 的调用被格式校验拒绝。证据见 [19](mcp-receipts.jsonl#L19)、[20](mcp-receipts.jsonl#L20)、[22](mcp-receipts.jsonl#L22)。跨构建和其他关卡场景在本计划限定的唯一构建与关卡之外。

实验性 `destination` 的首笔请求停在视口前置检查，换镜头及鼻端后返回 `partial`、`connection_status: missing`，并明确给出新匝道 5 和请求目的路 4。该次产生局部道路，回执没有 `cleanup_verified`，随后槽 6 重载返回 `topology: verified`，读回道路恢复为 0–4。游戏原文为「连续分合流位置过近，请调整鼻端间距」，等级未知。证据见 [89](mcp-receipts.jsonl#L89)、[94](mcp-receipts.jsonl#L94)–[96](mcp-receipts.jsonl#L96)。此实验按计划排除在 A1 达成判定之外。
