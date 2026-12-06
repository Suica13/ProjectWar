# ProjectWar 0.1.13

- Windows 客户端、Android 客户端、Windows GUI 服务端统一输出至 `build/ProjectWar-0.1.13/`。
- TCP 大厅与 ENet/UDP 战斗通道，默认端口 13450；保留客户端即时角色控制。
- 优化多人分发：二进制压缩载荷、单分片丢失恢复、共享兴趣区筛选、减少完整快照深拷贝。
- 房主迁移保留中央 UDP 通道，避免所有玩家同时重新握手。
- 纳入此前尚未提交的武器、预览、头像与联机一致性修复及 Windows 独立服务端。
- 当前正式线路仍为中心 UDP；本版没有实现公网 P2P 自动直连/中转切换，不需要部署 TURN。
- Android versionCode 为 23，沿用现存发布签名。

## 验证

发布前执行 UDP、兴趣区、权威规则、玩家状态复制、在线逻辑一致性、格斗命中、房间及服务端界面回归。源码多人验证及限制见 `network-scaling-followup.md`。正式 Windows 客户端与服务端另做联网冒烟验证，日志位于 `Tester/release-0.1.13-packaged/`。Android 验证签名与包元数据，未执行手机实机测试。
