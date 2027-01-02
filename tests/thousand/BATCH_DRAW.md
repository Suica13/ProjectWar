# 跨机体批量绘制与千机实测

生产路径在 [WarBattleSimulation](../../scripts/battle_cs/WarBattleSimulation.cs) 中调度。C# 持有连续的机体与武器状态行，机体移动和命中仍按名册顺序生效。离线、房主和本地预测复用同一套动作。没有恢复测试场原先的简化模拟器。

## 如何维护

- [WarUnitState.View](../../scripts/battle_cs/WarUnitState.View.cs) 根据相机、操控对象、战斗状态和距离计算每台机体的骨骼采样间隔。屏幕外返回 0。锁定目标、受控机、格斗和回避仍保留即时显示。名牌仅在数值或可见条件变化时通知场景重绘。
- [WarLayerBatch](../../scripts/battle_cs/WarLayerBatch.cs) 保留真实骨骼挂点供枪口、阴影和接触查询。只屏蔽已收集部件的画布提交，不改逻辑可见性。换装、机体重建、换人、进出视野会重绑或还原。
- [WarUnitBatch](../../scripts/battle_cs/WarUnitBatch.cs) 按图集页和深度提交 MultiMesh。开局双方名册合计至少 48 台时才创建机体与灯光批次，包含 AI。镜头缩放和视野变化不会切换整场绘制方式。自机、真人、渐隐、独立材质、带子节点和不在图集内的部件仍保留场景绘制。多台机体的同层贴图互相重叠时，绘制顺序可能与逐件提交略有不同。
- [WarSensorBatch](../../scripts/battle_cs/WarSensorBatch.cs) 对远景发光遮罩按图页与层级提交三角形，共用机体插值。密集战斗中的名牌、描边、图标按层绘制。编辑器沿用普通控件。
- [WarTrailBuffer](../../scripts/battle_cs/WarTrailBuffer.cs) 接收连续机枪弹的数据流，按顺序生成阴影、曳光与弹体。混合弹种按材质切换分段提交。同纹理的长尾迹序列使用 MultiMesh。调整机枪弹参数时同步检查 [projectile_system.gd](../../scripts/components/projectile_system.gd) 中每发七个 Vector2 的字段顺序。
- 每个机体 MultiMesh 的裁剪边界覆盖整张地图。视野筛选仍按机体逐台执行。只检查提交数会漏掉镜头远离原点时整批机体消失的问题，`tests/batch_render_revision.gd` 会单独读取机体层的实际像素。
- `-NoUnitBatch` 关闭机体及随动灯光合批，保留共享图集、弹丸和名牌的绘制方式。`-IndividualDraw` 同时关闭弹丸与名牌合批。无图形设备的中继和无头测试不会创建这些战场画布。

## 测试环境

Windows 桌面，RTX 3060 Ti，Godot .NET 4.7.2，Debug 程序集，D3D12 Mobile，1600×900。训练场的 `equal_ai` 以一台本机和其余 AI 测量。每台 AI 每模拟秒有约 12 次调度机会。两种机体和机枪，提高耐久，保留碰撞、命中、硬直、AI 和运动，不叠加完整战斗 HUD、联机和战争迷雾。每个数字来自一次短采样，机器负载和接触顺序都会影响结果。

### 固定步

每绘制帧执行一个 1/60 秒物理步，预热 24 步，采样 48 帧。表中箭头为同一套新调度下的逐件绘制 → 批量绘制。时间单位为毫秒。视口 CPU 与主线程工作存在重叠。

| 同屏 | 绘制调用 | 视口 CPU | 总帧耗 | 合批后 P95 | 合批后世界步 |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 100 | 611 → 225 | 1.84 → 1.19 | 24.34 → 26.10 | 46.71 | 12.69 |
| 200 | 1106 → 267 | 2.99 → 1.49 | 46.00 → 49.32 | 80.64 | 26.48 |
| 300 | 1589 → 293 | 4.61 → 2.26 | 67.58 → 72.63 | 112.17 | 39.28 |
| 500 | 2449 → 369 | 7.78 → 3.34 | 103.05 → 105.22 | 176.94 | 57.70 |
| 1000 | 4483 → 453 | 16.31 → 6.45 | 203.25 → 201.75 | 303.94 | 103.75 |

千机最后一帧收集了 999 台 AI 的 11,486 个部件，分 10 批。1,866 个发光遮罩分 4 批，851 发机枪弹和 1,039 条尾迹各 1 批。总绘制调用还包含其他对象。世界步中机体行动约 72.43 ms、AI 调度与索引约 17.17 ms、弹道约 9.51 ms。合批减少了视口渲染工作，代价是模型收集、变换和上传。固定步的 100 至 500 台总帧耗均略有上升，不能据此宣称整体提速。

### 实时

保留引擎追帧，预热 12 步，每档至少 3 秒、10 帧。若每秒模拟步数低于 60，游戏时间也会落后于实际时间。

| 同屏 | 实时 FPS | 每秒模拟步数 |
| ---: | ---: | ---: |
| 100 | 11.26 → 10.97 | 50.98 → 50.20 |
| 300 | 2.29 → 2.15 | 18.33 → 17.23 |
| 1000 | 0.85 → 0.78 | 6.84 → 6.28 |

三档本次的实时 FPS 均下降。单帧耗时过高时，Godot 一帧内反复追赶物理步。千机实时测试每帧约追 8 步，仍远低于正常模拟速度。不能用固定步帧耗的倒数作为实际帧率。下一步建议分开测量角色移动与碰撞、每次行动的脚本回调以及骨架姿态提交，优先处理每个物理步都重复的工作。

## 验证与限制

- 100 台、120 步禁用机体互撞的基准回放与迁移前记录逐字节一致。新都市实际碰撞与复杂 AI 的 90 秒模拟包含 99 个机器人、48 种机型和 112 道指令，86,104 次决策、7 次占领、152 次击破。摘要仍为 `1197309007`。
- [尾迹画面对照](../trail_render_parity.gd) 8 轮混合效果逐像素一致。64 条同纹理尾迹一次提交，当前 D3D12 实测像素最大误差 0。[战场绘制](../batch_render_revision.gd) 12 项与[视野裁剪](../render_culling_revision.gd) 13 项通过。300 台分道持续射击的逐步追踪一致。分道的截图有文字、图标、重叠与采样边缘差异，平均每通道绝对差为 0.342 / 255。
- [战争迷雾](../managed_visibility_revision.gd) 对照直接物理射线和迁移前摘要，包含换视角与名册重排。另用迁移前的脚本在隔离环境验证了 16,160 项同场可见性和接触顺序。客机死亡界面、运动、弹道、机体状态和命中归属专项均通过。本机房主与中途加入客机分别通过 10 和 14 项，退出时仍各有 17 个 ObjectDB 实例未释放的警告。
- Windows ANGLE 2400×1080 通过 100 台等频 AI 和持续射击的绘制检查。未测 Android 真机、公网弱网和完整编辑器人工操作。
- **未解决的重复性差异**。五档固定步连跑，300 台等频 AI 档的开火事件为 819 和 810，其他四档相同。单独运行 300 台的两种绘制方式，第一轮等频 AI 的 73 步记录相同。再跑同一种逐件绘制，第 44 步也出现移动记录差异。密集正面对射有两组对照在第 28 步先出现移动差异，随后弹道与受击也分叉。临时加入第 27～29 步的 900 条逐机接触记录后，两种方式本次完全一致，未能锁定原因。分道和无互撞用例均通过，仍不能保证密集碰撞下的逐步一致性。

## 复测

在项目根目录运行。默认将日志、JSON、CSV、HTML 及可选截图写入本地 `Tester/Thousand`。截图和计时测量分开。开 `-Trace` 会增加记录开销，适合比对行为。

```powershell
dotnet build ProjectWar.csproj -c Debug --no-restore
.\tools\benchmark_thousand.ps1 -Fronts -Margin 600 -Counts '100,200' -Warm 120 -LiveSeconds 10 -Capture
.\tools\benchmark_thousand.ps1 -Fronts -Margin 600 -Counts '100,200' -Warm 120 -LiveSeconds 10 -Capture -NoUnitBatch
.\tools\benchmark_thousand.ps1 -Counts '100,200,300,500,1000' -Stages equal_ai -Warm 24 -Frames 48 -IndividualDraw
.\tools\benchmark_thousand.ps1 -Counts '100,200,300,500,1000' -Stages equal_ai -Warm 24 -Frames 48 -Capture
.\tools\benchmark_thousand.ps1 -Counts '100,300,1000' -Stages equal_ai -Warm 12 -LiveSeconds 3 -IndividualDraw
.\tools\benchmark_thousand.ps1 -Counts '100,300,1000' -Stages equal_ai -Warm 12 -LiveSeconds 3
.\tools\benchmark_thousand.ps1 -Counts '300' -Stages fire -Warm 14 -Frames 26 -Lanes -Trace -IndividualDraw
.\tools\benchmark_thousand.ps1 -Counts '300' -Stages fire -Warm 14 -Frames 26 -Lanes -Trace
.\tools\benchmark_thousand.ps1 -Profile Angle -Counts '100' -Stages 'equal_ai,fire' -Warm 15 -Frames 22 -Capture
```

本轮本地固定步记录为 `20261231-230454-518` 和 `20261231-230555-006`，实时记录为 `20261231-230658-167` 和 `20261231-230748-085`。这些本地目录未加入版本控制。
