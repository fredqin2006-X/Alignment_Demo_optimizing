# WP6 冻结制品验收

## RC4 稳定性与全工具回归

本轮源码为 `18245945cdfcb92e2a47f711c4cee89d20a0882d`，制品清单 SHA-256 为 `259cc2ea8501a83aa0bb60dd4857f85b5411dabc8aa86ba8434d6d62668663e1`。安装文件匹配清单。本轮通过 WP6 的最终制品门槛，与下文两家独立运行绑定同一制品。[源和制品复核](rc4/source-check.txt) · [安装核验](rc4/installed.txt)

| 验收项 | 实测 |
|---|---|
| 公开能力 | 百里坦途自由建造可写，实际调用全部 28 项公开工具。驾驶及车辆试验启停不可用。 |
| 原生反馈 | 短出口和短入口保留原生告警，横断面拒绝逐字返回“匝道不能单向切换双向”。 |
| 工程量 | 挖方和填方均提供 `m³` 和 `same_road_ui`，可与逐路游戏界面读数对应。 |
| 稳定性 | 同一会话 3,600.060 秒，40 次新增和 40 次删除，全部操作 ID 唯一。 |
| 检查点 | 四次实际重载为 `verified`。原回执重查与重载核验一致，始终只占用一个手动槽。 |
| 超时与重连 | 测试中继扣留一次真实建路回执，客户端收到 `E_TIMEOUT` 和原操作 ID。断线重连后按原 ID 查得已生效建路，未重放。 |
| 道路清单与审查 | 全部循环只保留主线 0，无崩溃、重复写入、误报恢复或意外占槽。最终 `not_evaluated`，`issues` 为空。 |
| 卸载 | 游戏、管道和会话中继全部关闭，EXE 哈希一致，资产核验 0 变更、0 缺失、0 新增。 |

[主机复核摘要](rc4/acceptance.json) · [完整回执](rc4/receipts.jsonl) · [隔离档](rc4/profile.json) · [视口截图](rc4/001-view_screenshot.png) · [卸载基线](rc4/clean-after.txt)

## RC3 稳定性与全工具回归

本轮为 RC3，源码 `2b28b159ccbbdb1903035a40800ea180ef63dbc3`，清单 SHA-256 `54c22b888639181ff5edbd2aa81a73bc9f31cdd5fb45c9e1a8ec5c6f139302d7`。先按清单安装并逐文件核对，再从全新隔离档运行百里坦途。[源与制品校验](rc3-run2/source-check.txt) · [安装文件核验](rc3-run2/installed.txt) · [隔离存档与截图哈希](rc3-run2/profile.json)

| 验收项 | 实测 |
|---|---|
| 公开能力 | 构建和关卡允许写入，SDK 实际列出并调用 28 项。关闭的试验启停返回预期拒绝，没有启动驾驶。 |
| 游戏原文 | 短出口与短入口保留原生告警，横断面拒绝逐字返回“匝道不能单向切换双向”。 |
| 逐路工程量 | 冻结制品的挖方、填方标注 `m³` 与 `same_road_ui`。 |
| 长会话 | 同一进程 3,600.072 秒。循环包含 40 次创建与 40 次删除，80 个操作 ID 均不同。 |
| 检查点 | 四次原生重载均为 `verified`，`operation_get` 重查了原回执和同一套拓扑读回。 |
| 断线及超时 | 独立测试中继扣留一条真实建路回执。MCP 返回原操作 ID，重新连接后查询到已生效结果，未重放。 |
| 写入和存档 | 循环结束时只剩预期主路，保留一个显式手动槽存档，空槽始终为 6。未观察到崩溃、重复写入、误报恢复或额外占槽。 |
| 交付审查 | `verdict: "not_evaluated"`，`issues: []`，记录了道路版本和缺少的原生通过证据。 |

原始数据包括开始和结束时间、全部工具调用、重载证据、断线和原操作 ID。[完整回执](rc3-run2/receipts.jsonl) · [视口截图](rc3-run2/001-view_screenshot.png)

首次尝试在测试辅助脚本初始化时停止，因为脚本在取得工具声明之前调用了镜头设置。修正脚本后重新开档复跑，冻结制品哈希一致。[首次尝试](rc3/receipts.jsonl)

卸载后无游戏进程、原生管道或会话中继，资产基线为 0 变更、0 缺失、0 新增。[保存的运行输出](rc3-run2/runtime-archive.txt) · [收尾基线](rc3-run2/clean-after.txt)

## 独立模型验收

RC3 上的 Foreman 首次派发因请求档位不含所选模型而未执行独立任务。第二次由 OpenAI `gpt-6.2-sol` 完成短匝道告警、修正、保存和原生重载。道路清单有一条四车道高速主线、右侧入口和右侧出口，最终 `design_review` 为 `not_evaluated` 且无待处理项。重载三路存档时两组匝道物理连接读回重复，回执为 `unverified`，模型停止续写。该轮未通过独立验收。[模型结果](rc3-openai-sol/foreman.txt) · [模型回执](rc3-openai-sol/agent-receipts.jsonl) · [最终道路](rc3-openai-sol/host-road-list.json) · [最终审查](rc3-openai-sol/host-design-review.json) · [清理](rc3-openai-sol/clean-after.txt)

同世界重复原生记录的修复已通过开发复验。修改涉及发布桥接，需在新候选上重跑本包。[问题与复验](../WP2/REPORT.md#实机发现与改动)

RC4 的第一次 OpenAI 运行反复取得 `topology: verified`，含两条匝道的存档也已验证。模型把重载后续写理解为接长已有道路。主线和匝道均触发已有匝道连接的接续限制，模型只更改了当前模板，未取得实际建路回执。验收提示随后明确重载后用 `road_create` 新建独立道路。首次 CodeBuddy 派发因为该执行器需要默认改动快照而在调用模型前停止，重试使用默认快照。两处调整均在验收驱动。[OpenAI 回执](rc4-openai/agent-receipts.jsonl) · [CodeBuddy 调度](rc4-deepseek/foreman.txt)

### RC4 独立场景

| 提供方 / 模型 | 核对结果 | 证据 |
|---|---|---|
| DeepSeek `deepseek-v4.1-flash` | Foreman `20261129-013829-d1mh`。50 次公开调用，记录原生“匝道长度不足”，修正后的右侧出口、入口读回均为 `verified`。两条匝道同档保存并重载，随后实际新增道路 3。道路 0、1、2、3 均复评，最后 `not_evaluated` 且待处理项为空。宿主收到地形未就绪后重读，缺失道路的工具调用返回 `E_NOT_FOUND`。 | [任务说明](rc4-deepseek2/CASE.md) · [模型汇报](rc4-deepseek2/foreman.txt) · [原始回执](rc4-deepseek2/agent-receipts.jsonl) · [主机复核](rc4-deepseek2/acceptance.json) · [卸载结果](rc4-deepseek2/clean-after.txt) |
| OpenAI `gpt-6.2-sol` | Foreman `20261129-014820-blit`。44 次公开调用，记录原生“匝道长度不足”和审查工具 `E_DESIGN_REVIEW_PENDING`。修正右侧出口并建成入口后，重载两条匝道同存的检查点，原生拓扑为 `verified`。接着在同档新增道路 3 并逐路评估，最终集合 0、1、2、3，审查为 `not_evaluated` 且待处理项为空。 | [任务说明](rc4-openai2/CASE.md) · [模型汇报](rc4-openai2/foreman.txt) · [原始回执](rc4-openai2/agent-receipts.jsonl) · [主机复核](rc4-openai2/acceptance.json) · [卸载结果](rc4-openai2/clean-after.txt) |

RC4 调整了 WP6 内的复验顺序，两个提供方先独立复验，再启动单会话一小时回归，以便在稳定性计时前验证 RC3 的实机缺陷确已修正。两次独立运行使用同一清单和各自新档，期间均未遇到超时。超时处理由同一制品的长会话单独覆盖。
