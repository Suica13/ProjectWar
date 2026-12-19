ProjectWar Windows 服务端（图形控制台）

1. 解压完整文件夹，双击 ProjectWarServer.exe 或 StartServer.cmd。
2. 填写名称、监听地址和端口，点击“启动服务器”，默认端口 13450。
3. 窗口显示在线玩家、房间、AI、作战房间数量和房间列表。
4. 点击“停止服务器”关闭玩家连接，可修改端口重新启动。
5. 点击“关闭控制台”或右上角关闭按钮，同样停止服务。

成功启动后配置保存到同目录 server.cfg。端口占用会显示错误。
本机客户端填写 127.0.0.1:端口，其他设备填写服务器电脑 IP:端口。
无需安装 Godot，服务器管理员需开放对应 TCP 与 UDP 端口。
所有房间统一由房主运行战斗和 AI，中心服务器负责转发和房主移交。

无人值守命令（直接启动，不打开窗口）：
ProjectWarServer.console.exe --headless -- --port=13450 --bind=0.0.0.0

中心 UDP 通信版本（协议 10）需配套新客户端，旧客户端会提示协议不兼容。
大厅使用 TCP 13450，战斗使用 UDP 13450；两个都要开放。
无需 TURN、Docker 或 Linux。详细部署步骤见 WINDOWS_DEPLOYMENT.md。
