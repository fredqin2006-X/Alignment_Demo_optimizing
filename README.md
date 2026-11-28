# ALIGNMENT Demo 道路优化

项目通过独立 UE4SS 扩展和本机 MCP 桥接访问游戏，规范数据与 C++ 道路规划库可以独立验证。

- [开发与验收报告](docs/DEVELOPMENT-REPORT-phase1.md)
- [安装、构建与 MCP 配置](docs/USER-GUIDE.md)
- [接口协议](docs/PROTOCOL.md)
- [规范出处](standards/SOURCES.md)
- [运行时探针](probe/REPORT.md)

已在隔离游戏中验证 MCP 自动建路、指定直线纵坡、同等级直路接续、右侧单车道出口、独立道路删除和近期操作撤销。实测出口保留主线三条车道，外侧车道可进入匝道。原设计的同鼻端 `3→2+1` 在第一阶段仅做规划与规范检查。复跑方法与截图见报告。

2026-11-28 起，游戏已有原生横断面系统，项目转为 MCP 接入（见 [Agents.md](Agents.md)）。第一阶段的全长换模板、连接段渐变和按里程减道已从代码中移除，报告中的相应记录仅作历史保留。
