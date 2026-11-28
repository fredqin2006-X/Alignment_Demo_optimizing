# WP6 原生建路场景

测试运行于隔离副本 `MapLevel05`。报告的验收档和试验数据目录分别为 `build/p0-user` 与 `build/p0-write-retest`。

| 场景 | 读回与结果 |
|---|---|
| 120 km/h 高速直线 1 km | 道路 3，原生模板 `EXPWY_6L_34.5m`，999.058 m。目标长度 1,000 m，原生视口投影带来 0.942 m 差值。 |
| 包含圆曲线 | 三点输入生成 802.934 m 道路。原生几何读回依次为直线、回旋线和圆曲线。半径尚未取得独立验收值。 |
| 包含纵坡 | 通过 `LinearProfile` 自动新建 320.721 m 的直路。道路 1 原生绘制高程为 13.000 m 至 17.800 m，纵坡 1.497%。保存后及重启重载均读回相同的原生 OpenDRIVE 高程。 |
| 与既有道路相接 | 同等级独立直路从末端原生接续。道路 0 从 524.110 m 增至 872.847 m，存档和重载后保留原道路编号、原模板和六条车道。偏离直线的终点请求返回 `E_NATIVE_REJECTED` 和 `rolled_back: true`，道路列表不变。原生匝道连接见 WP7。 |
| 违规预览与提交 | 5% 纵坡预览返回 `GRADE-MAX`。同样的实际请求返回 `E_STANDARD_VIOLATION`，调用前后道路列表相同。 |
| 删除与撤销 | 撤销最近一次新建弯道恢复原道路集合。删除独立道路 1 后原生存档继续保留主线 0 和匝道 2。另测撤销一次全长横断面换模板，恢复原模板和车道数。 |

![约 1 公里的原生自动直路](../../evidence/phase1/images/img_alignment_1km.png)

![三点输入生成的原生弯道](../../evidence/phase1/images/img_alignment_curve.png)

![指定纵坡道路的重载视口](../../evidence/phase1/images/img_alignment_linear_profile_reloaded.png)

![同等级高速接续完的原生视口](../../evidence/phase1/images/img_alignment_extend_road_reloaded.png)

[千米直线读回](../../evidence/phase1/write-1km.txt) · [弯道读回](../../evidence/phase1/write-curve.txt) · [官方 MCP SDK 原生场景回执](../../evidence/phase1/write-scenario.txt) · [纵坡写入](../../evidence/phase1/linear-profile-acceptance.txt) · [纵坡重载](../../evidence/phase1/linear-profile-reloaded.txt) · [接续写入](../../evidence/phase1/extension-acceptance.txt) · [接续重载](../../evidence/phase1/extension-reloaded.txt)
