# ProjectWar TURN 中继部署

此目录随 Windows 服务端包提供。它是部署套件，不是 Windows 原生 coturn.exe，也不会随游戏服务器启动而自动开放端口。需要在一台有公网 IPv4 的 Linux 主机上运行 Docker Engine + Compose 插件；可以使用现有 Linux 服务器，也可以使用独立小型 Linux VPS。Windows 游戏服务器可继续照常运行，两者不必同一台机器。未安装 Docker/WSL 的 Windows 机器不能直接双击运行此套件。

## 通信结构

- 大厅 TCP 13450：登录、房间、聊天与 WebRTC 信令。
- 战斗：玩家到房主（或服务端模拟进程）的 WebRTC SCTP/DTLS/UDP DataChannel，输入与快照分为独立可靠有序通道。增量状态不直接运行在不可靠丢包流上。
- ICE 优先使用直连，不能直连时使用 TURN/UDP 候选中继。不是传统 WebSocket 中转。
- 每秒一次的房主迁移恢复检查点也通过 WebRTC 上传到大厅服务器的恢复接收端，战斗输入、快照及恢复数据均不回退到大厅 TCP。
- TURN 只转发加密数据，不运行 AI。游戏服务端长期密钥只用于签发有效期两小时的临时凭据，不分发给客户端。
- 没有 TURN 配置时，局域网直连可用，跨公网连接不保证成功。没有隐式回退到 TCP 战斗通道。

## 1. 准备配置

把本目录复制到 Linux，例如 `/opt/projectwar-relay`，进入目录。需要 Python 3、Docker Engine 和 `docker compose`。

```sh
sudo python3 configure.py --public-ip 你的中继服务器公网IPv4
```

生成 `turnserver.conf` 和 `server-turn.cfg`。不会把密钥打印到终端；重复运行会拒绝覆盖已有凭据。以 root 运行时会设置容器读取权限；若普通用户运行，按提示执行 `chgrp/chmod`。不要把生成文件提交 Git、发给玩家或放进公开下载包。

将 `server-turn.cfg` 中整个 `[turn]` 段追加到 **游戏服务端 EXE 同目录的 server.cfg**。若已经有 `[turn]` 段则替换该段，不要重复追加。GUI 保存端口时会保留该配置。然后重启游戏服务端。两个服务端的系统时间应同步。

若中继公网 IP 是云厂商 1:1 NAT，确保网关映射保持 UDP 端口号不变；复杂多网卡/NAT 环境需按 coturn 官方说明设置 `external-ip=公网IP/私网IP`、`listening-ip` 和 `relay-ip`。

## 2. 开放端口

同时检查云安全组和主机防火墙：

| 所在主机 | 端口 | 用途 |
|---|---|---|
| 游戏大厅服务器 | TCP 13450（或你设置的大厅端口） | 大厅与信令 |
| TURN 主机 | UDP 3478 | STUN/TURN 监听 |
| TURN 主机 | UDP 49160–49259 | 中继分配端口，共 100 个 |
| 游戏大厅与权威模拟服务器 | UDP 40000–40999 | WebRTC 直连端口范围 |

玩家设备需要允许游戏的 UDP 出入站。家庭 NAT 通常不需要用户手工端口转发，失败时中继兜底。此模板只启用 TURN/UDP；完全封禁 UDP 的网络无法使用，不会悄悄退回 TCP。

不要开放管理接口。此模板默认禁止内网、回环、链路本地和组播目的地址，不能拿它作为访问服务器内网的代理。

## 3. 启动、观察、停止

```sh
docker compose pull
docker compose up -d
docker compose ps
docker compose logs --tail=100 -f
# 停止中继，不影响大厅进程本身
docker compose down
```

Compose 使用 coturn/coturn:4.19.2-r0，Linux host 网络、无特权端口、只读根文件系统及资源限制。容器退出会重启。配置为最多 100 个 TURN allocations；每分配最多 1 MiB/s，总配置带宽 12.5 MB/s（入出方向分别限制），根据实际带宽调整。它不是费用保证或 DDoS 防护；监控账单和网卡流量。

## 4. 验收

先让两台不同网络的设备进入房间并开战。再使用客户端诊断参数 `-- --rtc-relay-only` 启动两个客户端，过滤直连候选，验证中继路径。测试版本的 `tests/rtc_transport_revision.gd` 也接受该参数，但必须提供两端有效 TURN 配置。

确认 TURN 日志出现认证成功、分配及流量，且战斗可移动、开火、重生。不能以“大厅能连上”当作中继成功。若没有 relay 候选，检查公网 IP、凭据、时间和 UDP 端口；401 首次认证挑战可正常出现，持续认证失败需排查密钥。

本机已验证 Windows WebRTC 直连和两种权威模式；当前开发机没有 Linux/Docker TURN 运行环境，公网 NAT、强制 Relay 和 Android 实机仍需部署后验证。

## 更新与密钥轮换

定期查看 coturn 安全公告。升级前备份配置并检查固定镜像版本，选择维护时间执行 pull/up。轮换密钥需要同时更新 coturn 与游戏 server.cfg，并让玩家重新连接；不要直接在活跃对局中删除密钥。

官方资料：
- https://github.com/coturn/coturn/tree/master/docker/coturn
- https://github.com/coturn/coturn/blob/master/README.turnserver
- https://github.com/coturn/coturn/security/advisories
- https://github.com/godotengine/webrtc-native/releases/tag/1.2.2-stable
