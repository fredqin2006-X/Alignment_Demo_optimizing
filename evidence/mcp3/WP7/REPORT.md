# WP7 公开 MCP 集成回归

同一游戏安装仅由一个验收过程连接。各轮由 `dev-env.ps1 -StartGame` 建立新 `-UserDir`，通过绑定游戏 PID 的本机中继和公开 stdio MCP 调用。候选仅开放于登记哈希的 MapLevel05。[候选二进制及契约哈希](integrated-build/candidate-sha256.json) · [候选契约](integrated-build/contracts.json)

## 首轮失败及复测

最初启用探针及关闭探针的两轮各成功调用 25 个不同工具。短出口生效后有原文告警，`design_review` 返回 `E_DESIGN_REVIEW_PENDING`。两轮都在调用原生检查点重载后收到 `E_NOT_CONNECTED` 和原操作 ID，游戏退出。首轮探针记录原生 `LoadGameArchive`、新编辑器和保存时的道路核心。两次崩溃报告均记录 UE4SS 空指针异常。[启用探针回执](integrated-build/first-road-run.txt) · [关闭探针回执](integrated-build/no-probe-road-run.txt) · [原生观测](integrated-build/reload-probe-observations.jsonl.gz) · [关闭探针崩溃报告](integrated-build/reload-crash-no-probe.json)

带追踪的一轮同样崩溃。最后能记录到的验证阶段已经切换到新编辑器，仍在核对游戏内部的临时存档对象。改为按保存槽身份、活动编辑器及道路读回核对后，第四轮在相同阶段的另一路 UE4SS 对象访问中崩溃。源码可见道路反馈观察循环在切换期间仍持有原编辑器及其失败信息控件。代码已将检查点重载移出该观察链，并取消对临时存档对象的读取。修复效果以之后的实机回执为准。[Lua 追踪与静态诊断](integrated-build/reload-diagnosis.txt) · [第四轮结果](integrated-build/fix-road-run.txt)

移出观察链后的第五轮成功核对原生检查点。重载回执为 `reloaded: true`，槽号 1，切换前后编辑器地址不同，保存后的道路集合只有 0。读回核对主路线形成功。随后自动流程额外点击已加载的道路面板，合流预检看到关卡编辑模式和道路模式均为 0。该额外点击已移除。第五轮共 26 个不同工具成功，尚未覆盖合流及车辆的同一轮回归。[该轮回执](integrated-build/observer-fix-run.txt) · [实机加载文件哈希](integrated-build/observer-fix-files.txt)

## 离线回归

集成候选通过 Win64 桥接 15 项、RoadKit 1 项及 MCP 52 项；车辆试验场景 7 项、WP6 取证 4 项通过。模拟检查点覆盖原操作 ID 查询、未决超时禁止重放、预检无法解除重复保护，以及确证真实道路变动后有意再次加载相同保存槽。[桥接](integrated-build/bridge-tests.txt) · [RoadKit](integrated-build/roadkit-tests.txt) · [MCP](integrated-build/mcp-tests.txt)

## 独立代理第一轮

Sol 独立代理只通过生产 stdio MCP 使用一份空 MapLevel05 新档。首笔写入由宿主设置 250 ms 桥接等待，代理收到 `E_TIMEOUT` 后用原操作 ID 查回 `applied`，路网仅一条主线。短出口引发「匝道长度不足」和 `E_DESIGN_REVIEW_PENDING`。代理通过检查点实际改建，期间有多次带实写的有意重复加载；交付前核对 `issues: []`，未调用 `feedback_ack`。交付槽 2 重载返回 0、1、2；重载后新建并撤销辅助道路 3。最终仍只有三条道路，审查对这三条道路为 `not_evaluated`。[代理原始请求与回执](test-user-6f074903-82f0-4909-87d8-73f3b2e6e73c/agent-10ae679d-3dc0-4d49-b589-25f78b00b85f/calls.jsonl) · [验收脚本审计](test-user-6f074903-82f0-4909-87d8-73f3b2e6e73c/agent-audit.json) · [档名与哈希](test-user-6f074903-82f0-4909-87d8-73f3b2e6e73c/archives.json)

左侧出口 2 的写入返回 `partial / ambiguous`。此时物理对象称主线为左幅 ID 100000，活动编辑器的互逆索引称同一主线为标准 ID 0，均给出驶出方向。第一轮保留了该部分生效结果。修复只在两个证据都指向当前同一主线、匝道和方向、且物理候选唯一时合并展示，并保留原生物理 ID 与核心索引证据。临时出现多个物理对象时仍保留歧义。[左幅独立回执第 41、43、49、73 笔](test-user-6f074903-82f0-4909-87d8-73f3b2e6e73c/agent-10ae679d-3dc0-4d49-b589-25f78b00b85f/calls.jsonl) · [生产回放测试](../../../src/bridge/tests/ramp_readback.lua)
