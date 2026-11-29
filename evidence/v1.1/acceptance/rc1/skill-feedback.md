# rc1 `alignment-mcp` 技能反馈

1. **多控制点和高程模式的可用组合。** 在涡轮左转中，直接端点连接未生成匹配候选。随后六点 `LinearProfile` 长弧在 `dry_run` 返回 `ready:true`，正式调用被桥接拦截，原文为「桥接未适配该控制点数量或接续高程模式」。技能要求画连续长弧，却缺少对可用组合、同档验证顺序和原生连接候选边界的说明。[直接连接尝试](mcp-receipts.jsonl#L151) · [六点长弧预检](mcp-receipts.jsonl#L158) · [正式回执](mcp-receipts.jsonl#L159)
2. **模板值到请求字段的映射。** 原生目录提供数字 `native_class:0`，`road_create.road_class` 要求字符串。此轮实际用 `Expressway` 与 `EXPWY_6L_33.5m` 成功，技能缺少把目录行转换成该字段的可复制示例。同一目录的 `BridgeElementKey: BRG_EXPWY_STD` 也可用于查找主线桥梁预设，技能常规流程只举了匝道预设。[模板目录](mcp-receipts.jsonl#L11) · [成功建路](mcp-receipts.jsonl#L31) · [主线桥梁写入](mcp-receipts.jsonl#L57)
3. **完整节点的检查点安排。** 技能对单笔分流、合流、端点连接、纵断面及桥隧均要求写前检查点，也规定每档只有七个空槽。A2 的八个转向仅出口、入口与连接就需至少 24 笔。技能缺少何时可把一组编辑纳入同一个可恢复检查点的操作说明。本轮明确按主线和代表性转向分组，槽 6 保留 7 段道路。[主线检查点](mcp-receipts.jsonl#L113) · [代表性连接前](mcp-receipts.jsonl#L147) · [阶段档](mcp-receipts.jsonl#L174)
4. **已有桥位及车道图重建。** 已有原生桥梁区段内再放桥，预检就绪后实机返回「无效位置」及 `submitted:false`。再读仍能定位原生桥梁。右转端点连接在路网重建提示后返回 `partial`，槽 6 重载后同一个转向可逐段读回。技能可补充这两种有实际样本的状态和读回步骤。[桥位预览](mcp-receipts.jsonl#L132) · [已有桥位](mcp-receipts.jsonl#L133) · [右转提交](mcp-receipts.jsonl#L172) · [重载后路径](mcp-receipts.jsonl#L184)
5. **写入或重载后的保存就绪。** A3 恢复测试中，原生预览失败后的建路已 `applied`，随后保存返回「当前关卡不能原生保存」。空槽余量仍为 1，`dry_run` 返回就绪。稍后同一隔离档省略名字重试，正式保存占用槽 7 并返回可用检查点。等待和参数同时变化，不能区分原因。[首个保存](mcp-receipts.jsonl#L200) · [就绪探测](mcp-receipts.jsonl#L202) · [成功保存](mcp-receipts.jsonl#L207)
