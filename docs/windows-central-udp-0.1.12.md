# Windows 中心 UDP 服务端 0.1.12 验证

协议 7。大厅 TCP、战斗 ENet/UDP，默认端口均为 13450。不需要 TURN、Docker 或 Linux。

- 正式服务端 EXE + 两个正式客户端 EXE：房主权威与服务端权威各运行一个 18 席位房间，2 名真人客户端及 16 个 AI。四次客户端检查均为 17 项通过、0 失败。
- 源码客户端 + 源码服务端：UDP 每方向 50 ms 延迟、±15 ms 抖动、3% 随机丢包；上述两模式四次检查同样通过。测试代理实际覆盖战斗 UDP，不仅是大厅 TCP。
- 检查包含部署、移动、武器、AI 唯一权威、断线重连、身份恢复、房主交接及返回房间。
- UDP 分片、乱序、缺片后新状态恢复、带宽预算：11 项通过。
- 大厅：56 项通过；本地角色复制：29 项通过；权威路由：12 项通过。格斗本地权威与武器联机一致性专项通过。
- 控制台启动、停止、重启、人数/房间统计、TCP/UDP 端口占用失败回滚通过。
- 发布 ZIP 内文件与正式 EXE/PCK 哈希一致，无 TURN 部署套件或 WebRTC 原生库。

测试静音，日志位于 Tester/central-packaged-final 和 Tester/central-udp-weak-fixed。弱网测试使用源码客户端诊断端口；发布版测试为本机正常网络。未进行实际公网多人压力测试或 Android 实机验证，不将这些检查当作 FPS 或零延迟保证。

正式产物：build/ProjectWar-0.1.12/ProjectWarServer-0.1.12-Windows-x64.zip、build/ProjectWar-0.1.12/ProjectWar-0.1.12-Windows-x64.zip。
