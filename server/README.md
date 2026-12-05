# ProjectWar 联网大厅与战斗服务端

创建多人房间时可选择 **房主权威（默认）** 或 **服务端权威**。两种模式使用同一份 `WarBattleWorld` 战斗逻辑，AI、移动碰撞、武器、命中、据点和胜负只由选定的权威端计算；其他客户端呈现同步结果。对战开始后不能切换权威模式。

| 模式 | 战斗与 AI | 大厅服务端职责 |
| --- | --- | --- |
| 房主权威（默认） | 房主客户端 | 成员与编组管理、权限校验、输入与快照转发 |
| 服务端权威 | 每房间独立 headless 子进程 | 上述职责及启动、监控、清理模拟进程 |

房主权威减少服务端模拟 CPU 消耗，仍消耗转发带宽，并需要信任房主。服务端权威目前最多同时 8 场；不同房间通过进程隔离各自的地图、Session 和 AI 状态。子进程采用随机一次性凭证连接大厅，凭证不发送给普通客户端；断开或加载超时将结束该局。

## 启动

Windows 独立包解压后双击 `ProjectWarServer.exe`（或 `StartServer.cmd`），填写端口后点击“启动服务器”。窗口显示在线玩家、房间、AI 和战斗进程数量。“停止服务器”或关闭窗口会断开玩家并终止战斗进程。`server.cfg` 配置地址、端口与服务器名称。默认 `0.0.0.0:7777`。本机客户端填写 `127.0.0.1:7777`，其他设备填写服务器电脑局域网 IP 与端口。部署机器无需安装 Godot 编辑器；系统需允许 TCP 端口入站，程序不会自动修改防火墙。

源码启动：

```powershell
powershell -ExecutionPolicy Bypass -File tools/start_server.ps1
```

指定 LAN 监听：

```powershell
powershell -ExecutionPolicy Bypass -File tools/start_server.ps1 -Bind 0.0.0.0 -Port 7777
```

生成独立 Windows 包：

```powershell
powershell -ExecutionPolicy Bypass -File tools/build_windows_server.ps1
```

构建脚本使用已安装的 Windows 导出模板，可用 `-Godot` 指定编辑器路径。输出位于 `build/`。权威模拟需要单位、地图、动画骨骼、武器等运行数据，因此新的战斗服务端包比旧的纯大厅包大。服务端控制台静音，模拟子进程仍无窗口运行。无人值守启动可用 `ProjectWarServer.console.exe --headless -- --port=7777 --bind=0.0.0.0`。

## 客户端流程

开始战斗 → 多人房间 → 自定义服务器/预设服务器 → 房间列表 → 创建房间。主要/测试服务器地址尚未确定，保持 `data/servers.json` 中的空地址，不伪造在线人数或延迟。

多人房间继续复用 `scenes/main_menu/pages/lobby/room.tscn`。房主可管理 AI、地图、时限、阵营、COST 限制与容量。非房主提交编组并准备；房主点击开始作战上传自己的当前编组并发起启动。服务器检查玩家准备状态和编组限制。所有玩家完成加载后，权威端统一倒计时并自动部署。

战斗中玩家输入按 TCP 连接身份绑定自己的机体；客户端传来的 peer/actor 身份不能覆盖该绑定。部署地点、换机时机、死亡延迟和机体再出击冷却在权威端验证。聊天继续使用房间通道。联网设置菜单只遮挡本机操作，不暂停整场模拟。

## 协议与同步

- 协议 **2**：旧的纯大厅协议 1 客户端/服务端会拒绝握手，请一同更新。
- TCP 换行 JSON 控制通道；战斗数据使用无对象的 Godot Variant 编码、DEFLATE 压缩与 Base64。解压最多 2 MiB，禁止对象反序列化。
- 输入采样 20 Hz、状态快照 10 Hz，模拟仍按物理步执行；客户端对位置插值，不重复运行 AI、碰撞伤害或据点判定。
- 快照包括机体状态、动画/武器/技能状态、子弹与牵引武器、据点、建筑破坏、比分，以及死亡、效果和结算事件。小地图继续使用已有缓存。
- 最多 128 条连接、64 个大厅房间；每队最多 50 席。原有 128 KiB 消息上限、512 KiB 发送队列、40 请求/秒约束保留。
- 普通客户端不能发送权威快照。输入序列拒绝重复/过期输入；超过 350 ms 未收到输入会清除持续操作。
- 房主模式不启动服务端模拟进程。服务端模式由大厅创建并回收自己的子进程，不会结束外部编辑器或其他进程。

## 已知边界

这是可运行的联网战斗原型。当前使用可靠 TCP 转发，尚未实现 UDP/ENet 战斗通道、客户端移动预测与回滚、分兴趣区网络裁剪、断线续战、观战中途加入、账号认证或公网运维。

任一参战真人断开会结束该局并返回房间；房主退出后移交的是大厅房主，尚不迁移正在运行的战斗。房主权威不能保证房主不作弊。现有验证为本机独立进程，尚未证明高延迟/丢包公网或 Android 真机表现。

## 验证

- `tests/lobby_revision.gd`：真实 TCP 大厅、多客户端、设置与 UI。
- `tests/network_authority_rules.gd`：默认权威模式、AI 权限、伪造身份/快照拒绝、权威断开。
- `tests/network_battle_state.gd`：伤害/盾牌、推进器/DP、弹药、死亡、换机复活、结算与副本不运行模拟。
- `tests/network_battle_client.gd`：两独立客户端实际菜单启动，支持 `--role=host/guest --mode=host/server --capacity=100 --endpoint=127.0.0.1:7777`；两端应连接同一独立服务端。附加 `--capture=res://artifacts/verification/network-battle.png` 可截图。

所有测试使用 `--mute-audio`。50v50 本机测试使用两名真人客户端与 98 台 AI，不代表 100 条真实玩家连接的公网负载或 144 FPS 保证。

实现参考：[Godot 专用服务端导出](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_dedicated_servers.html)、[PackedByteArray 压缩与有限解压](https://docs.godotengine.org/en/stable/classes/class_packedbytearray.html)。

## 短时断线重连（0.1.5）

网络意外中断时，客户端自动重试最多 45 秒，服务器保留原玩家身份与席位 60 秒；重连通过随机会话令牌校验，恢复房间、准备状态和原战斗，不重新部署或生成重复玩家。房主权威端断线时本地模拟暂停，恢复后继续；普通客户端重连后接收最新权威快照。管理员主动停止服务器会通知客户端退出，不触发重试。

目前恢复限于同一客户端进程、同一仍在运行的服务器会话；客户端退出、服务器重启、权威模拟进程终止或超过保留期会结束恢复，尚不提供跨进程持久化战斗存档。
