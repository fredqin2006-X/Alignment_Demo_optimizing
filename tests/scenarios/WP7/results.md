# WP7 分流与横断面场景

- 场景 A 的 Demo 实测采用 `3→3+1`。主线 0 原生连接匝道 2，连接里程 276.145 m。重载后原生寻路确认 `0:-5→2:-1`，两个内侧车道到同一匝道不可达。共检查了 11 条车道段后继，局部缺口为 0。13 次计数采样覆盖 120.02 s，卡死三秒以上车辆均为 0。单主线专项档的撤销流程自动保存、重载并恢复原状。原设计的同鼻端 `3→2+1` 仍在严格预览中触发 `LB-DIV-2`。 [主验收回执](../../../evidence/phase1/final-readback.txt) · [匝道撤销](../../../evidence/phase1/ramp-undo-acceptance.txt)
- 场景 B 的规划测试在 186.5 m 线性渐变时报 `LD-TAPER`，187.5 m 和 188.5 m 通过该项检查。S 形规划在 280.25 m 时报同一违规，281.25 m 和 282.25 m 通过。单向 `road_lane_drop` 提交 280.25 m 时在写前被拒。正式单向三减二使用 292.004 m 的原生连接段。 [线性长度边界](../../../evidence/phase1/real-rule-checks.txt) · [S 形边界与撤销](../../../evidence/phase1/oneway-drop-undo.txt) · [单向原生写入](../../../evidence/phase1/oneway-drop-write.txt)
- 场景 C 对两种原生连接段渐变做对照。预览和提交返回相同的下游断面，保存后的 `road_get` 核对了断面及渐变宽度。两种样例的保留车道均能贯通，缩减侧外车道可并入相邻车道。两种样例均完成原生恢复。另一次[单向直路分段实测](../../../evidence/phase1/split-write-acceptance.txt)从 282 m 开始减道。 [单向原生重载](../../../evidence/phase1/oneway-drop-reloaded.txt) · [双向原生重载](../../../evidence/phase1/taper-reloaded.txt) · [双向渐变撤销](../../../evidence/phase1/taper-undo-acceptance.txt)

![场景 A 原生出口及匝道车辆](../../../evidence/phase1/images/img_alignment_ramp_detail.png)

![场景 B 单向三车道至两车道原生渐变](../../../evidence/phase1/images/img_alignment_oneway_drop_reloaded.png)

![场景 C 重新启动游戏后的原生渐变](../../../evidence/phase1/images/img_alignment_taper_reloaded.png)

[主验收报告及前后对照](../../../docs/phase1/DEVELOPMENT-REPORT.md) · [严格规则边界回执](../../../evidence/phase1/real-rule-checks.txt)
