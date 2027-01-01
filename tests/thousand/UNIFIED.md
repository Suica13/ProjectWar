# 统一战斗模拟器验证

本页性能数据记录合批前的调度迁移。合批后的复测见[跨机体批量绘制](BATCH_DRAW.md)与[行动、碰撞与画面提交](ROSTER.md)。

## 如何维护

1. [战场入口](../../scripts/battle_world.gd) 每场创建一个 [WarBattleSimulation](../../scripts/battle_cs/WarBattleSimulation.cs)。离线和房主用 `advance`，客机用 `predict`。两者都执行 [Systems](RTS.md)。先处理输入，再判断转移驾驶员后的控制权，防止一次输入在客机和房主重复执行。
2. [WarBattleGrid.bind_roster](../../scripts/battle_cs/WarBattleGrid.cs) 在名册变化时绑定机体和武器行。机体数不变的换人也重新绑定。单独预览和整场作战用同一类型。新增标量放进 [UnitRow](../../scripts/battle_cs/WarUnitState.Storage.cs) 或 [WeaponRow](../../scripts/battle_cs/WarWeaponController.Storage.cs)，在类型属性中读写。场景需要即时读到的值在变化时更新 `view` 或 `presentation`。禁止向这两个展示容器直接写入战斗状态。弹匣和武器槽仍按机体存放。修改字段后跑[读写与隔离检查](../managed_unit_state_revision.gd)。
3. [WarAiDrive](../../scripts/battle_cs/WarAiDrive.cs) 计算撤退、规避、刹车和推进。[WarUnitState.Turn](../../scripts/battle_cs/WarUnitState.Turn.cs) 处理进出场、死亡、硬直和行动顺序。输入和技能在同目录 Input 与 Actions 分文件。移动和主副武器时序在 [WarMotorKernel](../../scripts/battle_cs/WarMotorKernel.cs) 与 [WarWeaponController.Step](../../scripts/battle_cs/WarWeaponController.Step.cs)。每台机体移动后立即更新空间索引，后续单位可以读取本步结果。
4. [WarProjectileQuery](../../scripts/battle_cs/WarProjectileQuery.cs) 每批处理最多 32 发连续直射弹，遇到可能命中或需要特殊处理的弹丸，先处理该发再继续。批量与单发复用同一计算。战斗按既定顺序执行，未把依赖彼此的命中判定分配到并发线程。
5. 每次绘制由 `WarBattleSimulation.submit_view` 遍历名册，更新名牌、选择姿态采样间隔、提交图集批次。[WarRigClock](../../scripts/battle_cs/WarRigClock.cs) 按物理步推进动作，只在需要时更新画面姿态。补给、引擎声源和环境特效筛选分别在 `WarBattleGrid.Supply.cs`、`WarBattleGrid.Audio.cs`、`WarBattleGrid.Particles.cs`。碰撞与扣血仍在物理步即时生效。场景、骨骼和特效仍有单机体开销。GDScript 还负责高层目标选择、寻路、建造、部分技能和特殊弹道、伤害事件及据点结算等。网络与编辑器仍沿用原入口。没有第二个简化战斗模拟器。

## 行为检查

- Debug 编译 0 警告、0 错误。33 组专项测试通过，覆盖机体、推进、主副武器、弹丸、爆甲、驾驶员、战争迷雾、客机伤害及编辑器等。桌面绘制 12 项通过。
- 100 台机体、120 步与迁移前记录逐字节一致。此项关闭机体间碰撞。记录 `classic-11444.bin` 的 SHA-256 为 `b5732d102c32918b9bcd12aa806bef4c20f3dba97ddd425857b034f73b343913`。
- 新都市开启碰撞，99 台 AI、48 种机型、112 道指令、90 秒模拟。旧版与本轮均为 86,104 次决策、7 次占领、152 次击破，采样摘要均为 1197309007。此摘要每 15 步采样位置、耐久、槽位、目标和连段，不能代替每个浮点值的逐步比对。曾发现极小的转向误差，没有改变本次摘要。
- 曾在第 3170 步发现 87 号机避弹方向变化。12 号机的火神炮连射中启动推进，采样枪口时沿用了上一帧动作。现在 [WarMotorKernel](../../scripts/battle_cs/WarMotorKernel.cs) 先同步运动状态变化和脚步事件，再处理本步武器发射。更改动画时序后用下方命令检查。摘要仅适用于相同数据、平台和引擎版本。
- 本机中继 9 对 9，房主 10 项、客机 14 项通过，包含中途加入、重连、伤害和同步。退出时两端各有 17 个 ObjectDB 实例未释放，之前的本机基线也有相同警告。未验证公网弱网、真机及完整编辑器人工操作。

## 桌面同屏实测

Windows，Godot .NET 4.7.2，Debug 程序集，D3D12 Mobile，RTX 3060 Ti，1600×900。训练场 `equal_ai` 使用两种机体与机枪，提高耐久维持采样人数。每台机体每模拟秒约 12 次调度机会，固定步实际决策约 3.33 次。未叠加正式房间网络、HUD 和迷雾。单次短采样，易受机器负载影响。

### 固定步

每绘制帧只推进 1 个 1/60 秒物理步。预热 24 步，采样 48 帧。单位为毫秒，机体时间已包含在物理步中。早期基线为合并模拟器之前的正式战斗路径，上轮为已统一调度、尚未改用连续行数组的版本。

| 同屏 | 早期平均帧 | 上轮平均帧 | 本轮平均帧 | 本轮 P95 | 物理步 | 其中机体 | GPU |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 100 | 24.07 | 34.01 | 26.67 | 42.79 | 12.39 | 7.86 | 1.97 |
| 200 | 40.56 | 63.80 | 51.87 | 80.39 | 25.36 | 17.45 | 2.90 |
| 300 | 58.12 | 90.93 | 76.14 | 135.31 | 38.55 | 26.05 | 3.90 |
| 500 | 93.33 | 142.85 | 113.25 | 182.15 | 57.23 | 39.96 | 3.78 |
| 1000 | 167.50 | 266.17 | 206.97 | 316.08 | 93.15 | 63.27 | 5.21 |

五档实际可见数与目标数一致，开火数与上轮相同。千机档上轮机体时间为 126.95 毫秒，本轮减少约 50.2%。整帧仍比早期基线慢 23.6%。本轮千机档平均约 4483 次绘制调用，场景提交和机体更新仍需优化。

### 实时运行

预热 12 帧，每档至少 3 秒且至少 10 帧。引擎会追赶物理进度，因此不能用上表倒数推算帧率。

| 同屏 | 上轮 FPS | 本轮 FPS | 本轮每秒实际物理步 |
| ---: | ---: | ---: | ---: |
| 100 | 4.72 | 9.54 | 51.19 |
| 300 | 1.65 | 1.84 | 14.69 |
| 1000 | 0.59 | 0.83 | 6.67 |

三档均未稳定达到每秒 60 个物理步。千机测试只能证明运行了全部机体，未达到实时作战要求。

### 复测

```powershell
dotnet build ProjectWar.csproj -c Debug --no-restore
.\tools\check_ai_simulation.ps1
godot --headless --fixed-fps 60 --script res://tests/ai_crowd_revision.gd -- --mute-audio --map=NEWCITY_01 --seconds=90 --side=50 --orders --verify-motion --expect-digest=1197309007
.\tools\benchmark_thousand.ps1 -Counts '100,200,300,500,1000' -Stages equal_ai -Warm 24 -Frames 48
.\tools\benchmark_thousand.ps1 -Counts '100,300,1000' -Stages equal_ai -Warm 12 -LiveSeconds 3
python -B tools/test_network_battle.py --hot-join
```

本机记录在 `Tester/Thousand`，早期基线目录以 `20261231-203843-099` 与 `20261231-204001-832` 开头，上轮为 `20261231-214523-423` 与 `20261231-214632-626`，本轮为 `20261231-222911-148` 与 `20261231-223013-776`。
