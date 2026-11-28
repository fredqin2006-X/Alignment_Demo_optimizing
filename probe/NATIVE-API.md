# Steam Build 26976905 原生道路接口

本次在已安装的 0.1.11.5003 上取证。EXE SHA-256 为 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`。测试进程使用独立的 `-UserDir`。转储在本机 `probe/dumps/7ead11e2/`，其中 `unhooked/` 保留注册探针前的 JMAP。[EXE 记录](../evidence/mcp/WP1/exe.txt) · [游戏主菜单](../evidence/mcp/WP1/img_menu.jpg) · [反射差异与范围](../evidence/mcp/WP1/reflection.md)

| 操作 | 入口、参数与观测 |
|---|---|
| 列举模板 | `ResourceManage:GetCrossSections()` 返回原生行。此次建造关卡读得 86 行。新版模板提供宽度、类别、速度、断面表达式、说明、价格等字段。[原生读取回执](../evidence/mcp/WP1/reads.jsonl) · [字段](../evidence/mcp/WP5/reflected-fields.txt) |
| 打开面板、选择类型与模板 | 打开道路面板后观察到 `RoadBuildingActor:OnCrossSectionTypeChanged(TypeExpressway)`。点选模板触发 `OnCrossSectionKeyChanged(InKey)`，分别录得六车道和四车道的游戏键。界面以 `UI_03_RoadCrossSection` 和 `UI_RoadSectionDetails` 显示当前模板。[事件及参数](../evidence/mcp/WP1/trace.txt) · [原生选择界面](../evidence/mcp/WP1/img_second_template.jpg) · [转储片段](../evidence/mcp/WP1/section-reflection.txt) |
| 建路与提交 | 游戏接受视口中的控制点和原生 `SubmitDualRoads` 提交标记。测试道路 0 读回长度 1,095.245 m，键为 `EXPWY_6L_34.5m`。空闲编辑器再次选择 `EXPWY_4L_26m_100` 后，道路 0 保持原键。[提交前后事件](../evidence/mcp/WP1/trace.txt) · [原路](../evidence/mcp/WP1/road-before.jsonl) · [切换后读回](../evidence/mcp/WP1/road-after-select.jsonl) |
| 读取已建道路横断面 | `DualRoadGeom.m_CrossSectionKey`、`m_CrossSectionLaneParam` 描述道路 Actor，原生车道内含编号、类型、宽高、护栏、标线和绿化带。已烘焙的 OpenDRIVE 另由 `road_get` 返回里程段。当前反射样本未确立按起止里程提交模板的入口。[逐项反射表](../evidence/mcp/WP1/static/lua-reflection.tsv) · [道路读回](../evidence/mcp/WP1/road-before.jsonl) |
| 保存与重载 | 原生手动保存事件为 `SaveGameArchive(false,true,slot,...)`。从新建空白地图起保存至槽 0，再将有路状态保存至槽 1，通过游戏载入第二槽并读回六车道模板与长度。[保存、加载事件](../evidence/mcp/WP1/trace.txt) · [新建存档 SHA-256](../evidence/mcp/WP1/saves.json) · [重载读回](../evidence/mcp/WP1/road-reload.jsonl) |
| 撤销 | `RoadBuildingActor:Undo` 成功挂钩。从本轮观察中尚不能确定游戏历史栈覆盖对既有道路的换模板操作。独立建路撤销的 MCP 回执见 WP6。[钩子](../evidence/mcp/WP1/hooks.txt) · [独立建路撤销](../evidence/mcp/WP6/trial-create-undo.jsonl) |

游戏消息框接受 `Title: FText`、`Message: FText` 和 `OKCancel: bool`。实际警告函数为 `DSTools:Warning(Message,Type)`。WP1 首次尝试挂接 `DSTipsWidget:Warning` 失败，后续探针已在正确的类上成功注册。钩子安装成功只证明入口存在。三种真实道路操作拒绝的屏幕原文与请求关联结果以 Phase 2 报告为准。[首次挂钩](../evidence/mcp/WP1/hooks.txt) · [修正后日志](../evidence/mcp/WP6/trial-trace.txt)

交通读取在这份实测 EXE 上重新定位了九个 RVA，图指针及六处哈希表字段偏移均经静态复核。运行时用哈希、指令签名以及图数据边界检查匹配 ABI；新版地图上的实际读取包含原生运行数据。[定位与反汇编证据](../evidence/mcp/WP1/static/README.md) · [交通和镜头等实机回执](../evidence/mcp/WP3/live-reads.jsonl)

## 已选道路与新建模板的区别

在未挂钩的本构建转储上复核了 383 处机器指令、注册项、名称和常量。模板面板调用同一个 `OnCrossSectionKeyChanged(InKey)`。没有编辑目标时，原生函数更新新建模板。存在编辑目标时，它从 `m_Core.EditRoadId` 重新查找道路，验证新模板，随后显示确认框或通过游戏提示返回失败。确认回调还会处理相关道路和快照，因此不能简单地给 Actor 的模板字段赋值。[可重放的静态记录](../evidence/mcp/WP1/static/g1-cross-section/replay.txt) · [分支、回调和提示来源](../evidence/mcp/WP1/static/g1-cross-section/native.tsv)

该代码路径包含“是否切换横断面”“该道路无法切换横断面”“匝道不能单向切换双向”“主线左侧存在匝道”等文本。它们是指定版本可执行文件中的字面量。是否能由 MCP 请求实际触发、界面最终显示什么文字、道路能否在重载后维持变更，分别以实机回执和截图为准。当前没有定位到接收起止里程并直接套用模板的入口。[复核脚本](../evidence/mcp/WP1/static/g1-cross-section/check_evidence.py) · [阶段实机结果](../docs/DEVELOPMENT-REPORT-phase2.md)
