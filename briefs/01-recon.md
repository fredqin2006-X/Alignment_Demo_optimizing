# 目标
为《ALIGNMENT》Demo（虚幻引擎游戏，道路建设类）做一次**只读技术侦察**，产出一份侦察报告。主持方会根据这份报告写两个功能的设计方案：(1) 道路"直接分流"（例如3车道直接分成2车道主线+1车道匝道）与"横断面编辑/渐变缩减车道"；(2) 一个可供 AI 操控游戏的 MCP 接口（调整视角、移动镜头、直接生成道路等）。本任务**不实现任何功能**，只摸清楚"游戏是怎么做的、能从哪里下手改"。

# 范围
- 游戏安装目录（只读）：F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo （DSGame.exe、DSGame\、Engine\）
- 也可只读查看：%LOCALAPPDATA%\DSGame\ 或 Saved 目录下的配置/存档/日志（如存在）
- 允许写入：只能写 E:\Codex-bulid\Alignment_Demo_optimizing\recon\ 目录（新建）
- 工作目录 E:\Codex-bulid\Alignment_Demo_optimizing 已是 git 仓库（只有 Agents.md 和 briefs\）；游戏目录在工作目录之外，只读访问
- 不要碰：游戏安装目录里的任何文件（不改、不删、不新建、不解包到原地）；不要启动游戏；不要联网下载任何工具

# 规模
一份 Markdown 报告 + 若干辅助文本（文件清单、字符串摘录）。不写 mod 代码，不做原型。

# 要查清的问题（逐项回答，查不到写"未能确认"并说明原因）
1. 引擎与打包：UE 具体版本（从 exe 版本信息、Engine 目录、pak/utoc 头等判断）；资源是 .pak 还是 IoStore(.utoc/.ucas)；pak 是否加密（看 pak footer 的加密标志/索引）；是否有 .sig 签名校验；是否 Shipping 构建；有无 PDB。
2. 现有模组生态痕迹：是否已有 UE4SS、dwmapi.dll/xinput 代理 dll、Mods 目录、~mods 目录；游戏是否带有 Lua/Python 脚本支持或开发者控制台的痕迹。
3. 游戏主模块：DSGame 的 C++ 代码在 exe 里还是独立 dll（列出 Binaries\Win64 下所有文件及大小）。
4. 道路系统线索：在 exe / dll / pak 索引（文件名列表，可用 strings 类方法或解析 pak 索引的纯文本部分）里搜索与道路相关的类名、资产路径、函数名，关键词至少包括：Road, Lane, Spline, Junction, Intersection, Ramp, Merge, Diverge, Split, Taper, CrossSection, Section, Width, Shoulder, Median, Curve, Alignment, Clothoid, Spiral, Superelevation, Gradient, Vertical, Node, Segment, Edge, Build, Tool, Brush, Camera, Pawn, Spectator, Save, Serializ, Json, Mesh, Procedural, Dynamic, Traffic, Vehicle。按主题归类列出命中的类名/路径（去重，每类最多 60 条，标注出处文件）。重点判断：道路是用 USplineComponent / ProceduralMesh / DynamicMesh 生成的吗？车道数、车道宽、横断面是如何表示的（看是否有 LaneCount、LaneWidth、Profile、Section 这类字段名）？交叉口/匝道现有实现到什么程度？
5. 相机与输入：相机 Pawn/控制器的类名、Enhanced Input 资产名（IA_* / IMC_*）、视角相关字段（ZoomSpeed、ArmLength、Pitch 等）。
6. 存档与数据格式：存档位置、格式（.sav GVAS / JSON / 自定义），是否能从存档里看出道路的数据结构（只读打开头部看，不修改）。
7. 可行的注入路线评估：结合以上事实，给出对以下路线的可行性判断（事实依据+风险）：
   a) UE4SS（Lua / C++ mod）挂钩 UFunction、读写 UObject 属性
   b) 打 pak/IoStore 补丁 mod（~mods 覆盖蓝图）
   c) 外部进程（内存读写 / 模拟输入）
   d) 外部改存档后让游戏加载
   请说明哪条路线最适合实现"新增分流/横断面功能"，哪条最适合实现"MCP 控制接口（游戏内开 localhost 端口或命名管道）"。

# 允许的适配
- 可以在 recon\ 目录下写临时的 PowerShell/Python/Node 脚本来读文件头、抽字符串、解析 pak 索引；只读打开游戏文件。
- 本机已装的工具（如 strings、7z、python）可以用；没装的就用脚本自己实现，不要安装。
- 文件很大时可以只读前后若干 MB 或按需扫描。
- pak 很大时，优先解析 footer/索引来拿文件名列表，不需要完整解压内容。
- 如果沙箱不允许读取 F: 盘的游戏目录，停下来在报告的 decision_requests 里说明（附报错原文），不要尝试绕过沙箱。

# 禁止事项
- 不写入、不移动、不重命名游戏目录里任何文件；不启动 DSGame.exe。
- 不联网，不下载工具或 mod。
- 不猜测：每个结论都写清依据（文件名+偏移/字符串原文/命令输出）。推测的内容必须标"推测"。

# 完成标准
- 执行方验证：recon\REPORT.md 存在，1–7 每节都有内容，每条结论有出处；recon\files.txt 列出游戏目录完整文件清单（路径+大小）。
- 最终验证：主持方抽查报告里的若干条出处（重新跑命令核对）。

# 交付
- recon\REPORT.md（中文撰写，类名/路径保留原文）
- recon\files.txt、recon\strings_road.txt（道路相关命中原始摘录）、recon\strings_camera.txt
- 报告开头给一段 10 行以内的摘要：引擎版本、打包方式、是否加密、推荐的修改路线、最大的未知点。
