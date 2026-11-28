# AlignmentBridge

AlignmentBridge 通过可卸载的 UE4SS 模组访问游戏。原生 DLL 提供本机命名管道，Lua 在游戏线程上执行原生操作；MCP 服务通过协议 v1 调用桥接。游戏 EXE 的 SHA-256 用于识别构建，同一 UE 版本字符串可以对应多个构建。

写入默认关闭。`dry_run` 使用与提交相同的接入前提，成功时仅返回就绪状态。游戏提示由桥接采集，MCP 按原文传递；新版构建的实际采集入口和写入能力分别由 WP4 和 WP3/WP6 验证。 [接口协议](../../docs/PROTOCOL.md) · [开发计划](../../docs/MCP-PLAN.md)
