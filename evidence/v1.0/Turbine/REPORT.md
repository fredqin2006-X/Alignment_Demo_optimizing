# 百里坦途四向涡轮立交实机测试

## 范围

实测在 `v1.0.0` 通过 G3 并打本地标签后开始。第一组试验使用该标签对应的 RC4 冻结制品和百里坦途新档。道路操作、交通图读取和存档均通过公开 MCP。后续开发试验绑定各自记录的 DLL、Lua 和 MCP 哈希。全部试验使用隔离 `-UserDir`，驾驶和车辆试验启停未进入测试流程。[发布决定](../../../docs/v1.0/RELEASE-REPORT.md#发布门禁)

## 实机结果

| 轮次 | 结果 |
|---|---|
| `turbine1`，v1.0.0 | 首条高速已建成。游戏把请求的 3,400 m 镜头臂长收至约 1,023 m，第二主线的控制点在可用视口之外。下一轮按道路轴向旋转镜头并扩大视场。[回执](turbine1/receipts.jsonl) |
| `turbine2`，v1.0.0 | 两条双向六车道高速建成并保存。原生 OpenDRIVE 读取与道路几何共同确认四个直行方向连续，垂直交叉处两条参考线按端点插值分别约为 13.64 m 和 34.38 m。匝道后续控制点越界后，原生编辑器遗留待同步道路 0，后续写入和保存被门禁拦截。[路网检查](turbine2/network-summary.json) · [回执](turbine2/receipts.jsonl) |
| `turbine3`，v1.0.0 | 逐条取景后，西侧来车的右转匝道命中另一条既有主线，发布制品的单主线范围守卫在提交前拦截。[回执](turbine3/receipts.jsonl) |
| `dev1`，双主线范围候选 | 游戏提交一条约 157 m 的原生出口，原生物理记录和主线、匝道各自的核心记录相互印证。游戏返回“缓和曲线构建失败”，没有目的端入口和可达路径，回执为 `partial`。局部状态保存至隔离档槽 2。[路网检查](dev1/network-summary.json) · [回执](dev1/receipts.jsonl) · [存档 SHA-256](dev1/profile.json) |
| `dev2`，双主线范围候选 | 只给两个端点也复现“缓和曲线构建失败”。回执记录 `submitted: false`，后续清单仅有两条主线。[路网检查](dev2/network-summary.json) · [回执](dev2/receipts.jsonl) |
| `viewport-dev`，视口修复回归 | 故意把第三个控制点放在可用视口外。桥接返回 `viewport_preflight`、`point_index: 3`、`first_click_sent: false`、`submitted: false`。两条原主线保持可读，随后新增道路 2 成功，下一次保存使用预期的槽 2。[回归摘要](viewport-dev/viewport-check.json) · [回执](viewport-dev/receipts.jsonl) |
| `dev3`，交角调整 | 把主线交角从约 90° 改为约 60°，使用 40 km/h 模板和两个端点。道路 0 出现待同步状态，`submitted: false`，未读到新匝道。[回执](dev3/receipts.jsonl) |
| `dev4`，反向入口手势 | 从目的主线向上游反向布点。游戏提示“缓和曲线构建失败”和“匝道类型错误”，回执为 `submitted: false`，道路清单保持两条主线。试验改动留存于 `build/turbine-reverse-probe.patch`。[回执](dev4/receipts.jsonl) |
| `stubs1`，v1.0.0 | 同轮以公开 `road_diverge` 建成西侧出口道路 2，以 `road_merge` 建成南侧入口道路 3。两端均返回 `verified`，两个单车道段使用相同原生 `URAMP_1L_8.5m_40` 模板，没有原生告警。开放端相距约 219.58 m，两段保存在槽 2。[几何和回执摘要](stubs1/stub-summary.json) · [完整回执](stubs1/receipts.jsonl) · [隔离档](stubs1/profile.json) |

## 原生曲线提示

在与验收相同哈希的 Steam EXE 中，只读定位到“缓和曲线构建失败”的原生文本 `RB_Fail_2_2`。注册文本的 RVA 为 `0x46eddb3`，匝道构建过程引用该键的位置为 `0x57d0cf9`。静态引用不能定位某一局首先失配的控制点，具体失败仍以实机会话的预览提示和道路读回为准。RE 工具的全量字符串搜索超时，地址通过读取 PE 字节与局部反汇编验证。[历史匝道流程证据](../../mcp/WP6/showtip-reachability.md#road-divergence) · [实机部分写入记录](dev1/receipts.jsonl)
