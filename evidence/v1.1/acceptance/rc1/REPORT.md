# ALIGNMENT Demo v1.1 rc1 验收报告

**G3 未达成。** 涡轮立交门禁未完成，同进程长会话发生崩溃，卸载后基线有 79 项新增。

- 候选 `rc1`，冻结提交 `043111dc676f5344390f35b4c3f97e561349dede`，产品 `1.1.0`。清单 SHA-256 `85f463f12ba1753afbbd7e3d28c4ff54adfea1b3b98666d37a9a7e25738c3b96`。[交接单](../../G2/HANDOFF.md)
- 会话 `01a226f8-5b26-7361-9615-915d799156c1`。委托执行环境为 OpenAI Codex（GPT-6，具体服务端变体未暴露）。验收自 2026-11-29 19:02:54 至 19:42:08（UTC+08:00）。交互桌面会话 `1`，Steam build `26976905`。两次运行都使用百里坦途自由建造和新建隔离用户目录。[安装与环境](INSTALL.md)

## 条目结论

| 条目 | 结论 | 实测与证据 |
|---|---|---|
| A0 全新安装 | 达成 | 安装前基线 `0/0/0`，安装后逐文件符合发布清单，实机 `product_version: 1.1.0`。[安装与环境](INSTALL.md) |
| A1 工具矩阵 | 未达成 | 三处清单一致，34/34 公开工具均实测。按计划逐项执行写入预检时，11 项返回 `ready:true`，`game_reload_checkpoint` 返回 `E_BAD_PARAMS` 并明确拒绝 `dry_run`。正式重载已核验。[矩阵](A1-MATRIX.md) |
| A2 涡轮基准 | 未达成 | 两条六车道主线及一条可逐段追踪的右转保存在阶段档。完整四向涡轮、无待处理原生反馈及占地事实均未达成。[细项与路线](A2-VISUAL.md) |
| A3 长会话与恢复 | 未达成 | 同进程约 16 分 09 秒后崩溃。合并 A2 和 A3 为 37 次正式写入调用，含纵断面、桥梁及 2 次核验重载。达到 60 分钟、80 笔、4 次核验重载和跨越 64 条回执边界的条件之前进程退出。[末次状态](mcp-receipts.jsonl#L242) · [过程](a3-events.jsonl) |
| A4 第二座互通 | 未要求 | 本轮范围为 A0–A3 和 A5。 |
| A5 卸载与收尾 | 未达成 | 已归档、卸载，EXE 散列一致，已核验无游戏、报告器进程或桥接管道。文件基线为 `0 变更 / 0 缺失 / 79 新增`，隔离档及散列均已保留。[基线核验](cleanup-console.txt#L95) · [卸载后状态](post-uninstall.json) · [散列](artifacts.sha256) |

## A2 三栏

| 栏 | 结论 | 实际结果 |
|---|---|---|
| 原生 | 未达成 | 槽 6 重载 `topology: verified`。`design_review` 返回 `verdict: issues`，有三个待处理项。现有右转分段 `0 → 4 → 6 → 5 → 1` 在重载后可达，连接段 6 的正式回执为 `partial`。左转只有出口、入口残段，另外六个转向未建成。两条主线各核对 18 条局部后继，四个直行方向的逐段路径证明仍缺。[重载](mcp-receipts.jsonl#L175) · [原生审查](mcp-receipts.jsonl#L178) · [逐段路径](mcp-receipts.jsonl#L184) |
| 几何事实 | 未达成 | 主线 0 原生纵断面已加点，主线 1 已加点、移点并读回。阶段档只有一处路线内部交点，主线 0 的 K842.069 标高 16 m，主线 1 的 K852.145 标高 34.133 m，参考线高差 18.133 m。主线 1 在该里程左右两侧均读到原生桥梁，所在段 K97.5–K1347.5。占地多边形和面积为 `unavailable`，其余匝道交叉事实因未成路缺失。[交叉](mcp-receipts.jsonl#L180) · [主线 0 纵断](mcp-receipts.jsonl#L185) · [主线 1 纵断](mcp-receipts.jsonl#L186) · [结构段](mcp-receipts.jsonl#L187) |
| 外观 | 未达成，待用户确认 | 阶段档共 7 段道路、1 段端点连接。两条主线已分层，一个象限有右转，四条风车形左转未形成。已对同轮截图逐项自查并与本机外观目标对照。[俯视、斜视与 V1–V8 自查](A2-VISUAL.md) |

A2 共 23 次正式写入调用，`applied` 17、`partial` 2、错误 4，含模板选择、保存与重载。单计道路、纵断面、结构和连接操作为 14 次，分别 8、2、4。原参数重试 0 次，调整建造方案 1 次，代表性左转的原生直连无候选后改试六控制点中间弧。两个代表性转向分别取证。[A2 开始](mcp-receipts.jsonl#L102) · [直连](mcp-receipts.jsonl#L151) · [改用长弧](mcp-receipts.jsonl#L159) · [阶段档](mcp-receipts.jsonl#L174)

A2 捕获的原生提示全文为「封闭式道路禁止设置平面交叉路口」「交通仿真路网重建失败：未能采样可通行车道」「无效位置」，等级均未知。重载后审查前两条分别以 1 条和 2 条待处理项出现。另有 3 条同文的迟到路网提示，归属未确定。[提示与归属](mcp-receipts.jsonl#L128) · [桥梁预览](mcp-receipts.jsonl#L132) · [重载后审查](mcp-receipts.jsonl#L178)

阶段存档为百里坦途手动槽 6，`build/v1.1-rc1/build/test-user-0f208773-cd3d-47ba-b5f8-62019ec5f9bf/Saved/DSRecord/Archive/Level_5/Manual_6.dsarchive`。SHA-256 `bba7e5ce22600ee4aae4fad36600c64d5d4d56b6619ef0db7481ce0eaad3259e`。槽 7 单独保留 A3 临时建路检查点。A1 与 A2/A3 分别保留 6 和 7 个手动隔离档。[完整散列清单](artifacts.sha256)

## 问题清单

1. **A3 游戏崩溃（待主持方判断）。** 从槽 6 恢复后，在另一处地块连续做三次独立建路与删除，每次读回道路集合。第三轮建路参数和删除道路 `7` 见第 238、240 行，第 241 行确认已回到 0–6。约 1.9 秒后原生崩溃上下文写出 `Unhandled Exception: EXCEPTION_ACCESS_VIOLATION reading address 0x0000000000000028`。PID `22884`，栈记录在 Shipping 模块，下一次探测返回 `E_NOT_CONNECTED`。崩溃根因待定位。[建路回执](mcp-receipts.jsonl#L238) · [删除回执](mcp-receipts.jsonl#L240) · [断线回执](mcp-receipts.jsonl#L242) · [原生上下文](../../../../build/v1.1-rc1/build/test-user-0f208773-cd3d-47ba-b5f8-62019ec5f9bf/Saved/Crashes/UECC-Windows-75A8D7F043766072A2A489BDE99B9DE5_0000/CrashContext.runtime-xml) · [转储散列](artifacts.sha256)
2. **A5 Steam 目录残留地形缓存（待主持方判断）。** 按交接单归档和卸载，项目的 29 个文件及安装标记已移除。`-UserDir` 已隔离，收尾仍在 Steam 的百里坦途 `PlayTemp/CacheCur` 查到 79 个 `.Elevations`。最早创建时间为 19:31:48，位于 A3 桥梁写入和重载区间。新文件原样保留并记录散列。[桥梁回执](mcp-receipts.jsonl#L215) · [清理结果](cleanup-console.txt#L95) · [文件散列](terrain-cache.sha256)
3. **A2 多控制点建路限制（桥接或 MCP 缺陷，兼有文档缺项）。** 六控制点和 `LinearProfile` 的扫掠弧请求通过格式校验并得到 `dry_run` 就绪，正式调用返回 `E_GAME_STATE`「桥接未适配该控制点数量或接续高程模式」。协议 schema 定义控制点数组 2–4096 项，公开文件缺少该场景的实际可用组合。[预检](mcp-receipts.jsonl#L158) · [正式提交](mcp-receipts.jsonl#L159)
4. **A2 代表性左转无法接端（待主持方判断）。** 先建出口 2 和入口 3，再调用 `road_connect(2.tail, 3.head)`。预检就绪，实机预览没有生成匹配候选，`submitted:false`，`cleanup_verified:true`。随后读回仍为两条未连接的自由端。[预检](mcp-receipts.jsonl#L150) · [正式提交](mcp-receipts.jsonl#L151) · [道路读回](mcp-receipts.jsonl#L152)
5. **A2 交通读取就绪与连接回执（待主持方判断）。** 两条分层主线编辑后曾返回「原生交通读取未就绪」，代表性右转连接只由原生可见道路核实，报告 `partial`。同档核验重载后，右转原生分段路径可读，审查仍保留原生未处理项。[交通读取](mcp-receipts.jsonl#L154) · [连接回执](mcp-receipts.jsonl#L172) · [审查](mcp-receipts.jsonl#L178) · [路径](mcp-receipts.jsonl#L184)
6. **A2 占地事实缺项（文档缺陷）。** 向 `road_crossings` 传两条主线 ID 或覆盖全部道路的框，交叉及结构类型可读，`footprint_overlap` 的多边形和面积都为 `unavailable`。发布手册已注明限制，验收计划仍要求据此核对连接处以外的占地。[两路交叉](mcp-receipts.jsonl#L126) · [全区交叉](mcp-receipts.jsonl#L180)
7. **A1 重载预检要求（文档缺陷）。** 对有效检查点提交含 `dry_run:true` 的请求返回 `E_BAD_PARAMS`，去掉该字段后正式重载为 `verified`。公开发布 schema 只定义 `save_operation_id`。[实测](mcp-receipts.jsonl#L43) · [正式重载](mcp-receipts.jsonl#L44)
8. **A3 保存就绪的暂态差异（待主持方判断）。** 写入临时路后立即带 `name` 保存返回 `E_GAME_STATE`「当前关卡不能原生保存」及 `saved:false`。余量仍为 1，预检就绪。约两分钟后省略名字再次调用，槽 7 保存成功并可恢复。等待时间和调用参数同时变化。[保存失败](mcp-receipts.jsonl#L200) · [预检](mcp-receipts.jsonl#L202) · [成功保存](mcp-receipts.jsonl#L207)

A3 已覆盖一次真实原生预览失败「无效位置」和随后的成功写入。A3 单独执行 14 次正式写入调用，其中 9 次 `applied`、3 次 `partial`、2 次报错。合并 A2 后总计 37 次，其中 26 次 `applied`、5 次 `partial`、6 次报错。另一次重载设置了 350 ms 客户端期限，收到迟到回执后断开 stdio 客户端，重连以原 `operation_id` 查到 `topology: verified`。该方法覆盖客户端期限及原回执追查，桥接 `E_TIMEOUT` 写入回执未覆盖。三轮临时建删均读回对应的道路集合，未发现请求重放或意外占槽，64 条边界及持续稳定性仍待复验。[预览失败](mcp-receipts.jsonl#L195) · [成功写入](mcp-receipts.jsonl#L198) · [恢复事件](a3-events.jsonl) · [重查回执](mcp-receipts.jsonl#L221)

## 技能反馈

[skill-feedback.md](skill-feedback.md) 记录多控制点与高程模式、模板和桥梁预设映射、复杂节点检查点安排、桥位与路网就绪，以及保存时机。
