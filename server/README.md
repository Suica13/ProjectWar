# ProjectWar Windows 服务端 0.1.28

当前协议 **10**：TCP 大厅 + ENet/UDP 中心战斗服务器。无需 Linux、Docker、TURN、WebRTC 插件，也不要求玩家互相建立连接。Windows 包内有运行所需的 Godot 引擎与战斗资源。

[Windows 部署说明](WINDOWS_DEPLOYMENT.md) 包含启动、停止、配置和防火墙步骤。默认 **TCP 13450 + UDP 13450**，两者都要开放。客户端必须使用相同协议的新版本。

## 权威与本地体验

- 房主权威：房主运行世界和 AI；中心服务器接收输入、分发按兴趣区裁剪的状态、保存全局恢复状态。
- 服务端权威：每个房间启动独立无窗口 Godot 子进程，运行相同 WarBattleWorld 逻辑，目前最多 8 场。
- 真人本地立即模拟移动、推进、回避、武器动作与开火，保留现有客户端命中及格斗上报机制。常规回传不会倒退本地角色的移动。
- 远端单位插值、短时外推。位置快照与可靠事件分通道，不因为旧位置重传阻塞新位置。

## 传输与负载

世界状态最高 20 Hz；每份压缩快照可独立解码，没有前一份差量包依赖。ENet 不可靠通道承载状态；1000 字节应用分片允许乱序重组，同一来源最多保留 4 份不完整快照，500 ms 超时丢弃，旧完成状态不能覆盖新状态。

操作、部署及击毁/补给/硬直等关键事件使用可靠通道。输入中的角色差量保持可靠顺序。渲染与本地操作不等待服务器确认。

按客户端摄像机兴趣区筛选单位、弹体和效果；全图标记低频更新；WorkerThreadPool 后台编码。每个接收端同一时刻最多一个编码任务；忙时跳过新状态。中心服务器为状态快照设置约 36 Mbit/s 的总有效载荷预算，按 UDP 连接分配（不含封包、可靠事件及其他进程流量）。管理员界面显示 TCP+UDP 收发与跳过快照数量。

短时 TCP 掉线保留身份 60 秒，客户端自动重连；房主离线交接给可用候选中服务器 Ping 最低者。接管使用中心保存的全局快照。UDP 通道自行重连；连接失败会提示检查 UDP 防火墙。服务器重启后的持久化恢复不在本版本范围内。

## 构建与验证

```powershell
powershell -ExecutionPolicy Bypass -File tools/build_windows_server.ps1
python tools/build_clients.py --windows-only
python tools/test_network_battle.py --capacity 18
python tools/test_network_battle.py --capacity 18 --udp-latency-ms 50 --udp-jitter-ms 15 --udp-loss 0.03
```

正式包放在 build；导入、测试日志与中间导出阶段全部放在 Tester。测试静音。

设计参考原 F:/ProjectWar/server.js 的中心拓扑、兴趣区、带宽预算和本地角色即时模拟；保持 Godot 原生架构，没有复制另一套战斗规则。旧 server/relay 目录和 RTC 脚本仅为之前的实验方案，当前默认链路与发布包不使用它们。
