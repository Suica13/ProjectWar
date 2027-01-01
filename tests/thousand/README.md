# 千机同屏测试场

这里用正式战斗场景验证性能。早期双机枪模拟器已移除，保留[历史结果](batch/RESULTS.md)。它的负载比完整战斗轻，不能直接比较帧率。

在 Godot .NET 里打开 `tests/thousand/arena.tscn`，按 F6。检查器可以设置数量、层级、预热步数、实时采样秒数和截图。默认每档实时采样至少 3 秒和 10 帧。结束后会自动退出，输出位于 `user://thousand/measurements.json`。用浏览器打开测试场源码目录中的 [report.html](report.html) 并选取该 JSON 即可查看。

测试场从训练场创建独立世界，不进大厅或网络。扩容和等频 AI 压测只发生在测试场。调度器与正式战斗共用。每档都重建世界，使用相同随机种子和开局布局，避免沿用上个阶段的命中、弹药、AI 记忆或特效。正式房间人数、模拟频率、技能、伤害、武器射速和联机协议均不改动。

首轮硬件、结果与限制见 [基线记录](BASELINE.md)，后续实测与限制见[首轮重构](CROWD.md)。开启截图时可从每档明细打开对应 PNG，移动报告时保留图片的相对路径。

调度流程见[统一战斗模拟器验证](UNIFIED.md)。绘制批次见[跨机体批量绘制](BATCH_DRAW.md)。[行动、碰撞与画面提交](ROSTER.md)记录上一轮数据。当前入口和实测见[批量模拟与实战验收](RTS.md)。

100 台同屏、200 台坦克的复测命令及分工见[同屏交战帧预算](FRAME_BUDGET.md)。

## 分区交战录像

在检查器中打开 `Fronts`，或在命令行加 `-Fronts`。沿用训练场的高耐久设置，给两队 12 个分散的交战区。AI 按各自的巡逻路线移动，照常选择目标、射击和规避。中央两排从基地内侧出发，外侧两排有更长的接敌距离。单次最多 200 台，仅用于 `ai` 和 `equal_ai`。保留原来密集编队作为默认压力测试。

```powershell
./tools/benchmark_thousand.ps1 -Fronts -Roster ms -Warm 120 -LiveSeconds 15 -Capture
./tools/benchmark_thousand.ps1 -Fronts -Roster tanks -Warm 120 -LiveSeconds 15 -Capture
```

检查建造后弹道开销时，给百机分区测试加 `-FieldWall`，让测试在弹道系统初始化后、各交战区之外添加一面墙。对照组再加 `-FullRays` 关闭弹道和视线的空格跳过判定。两组保留相同的移动碰撞加速。比较 `per_tick_ms.projectiles`、`p95_ms` 和 `late_120_by_steps`，同时核对移动扫描数与首尾在屏数。独立弹群测试 `tests/projectile_flow_profile.gd` 也接受 `--field-wall`。

如需录制，使用 Godot 的电影制作模式，设为 60 FPS。场景输出 `FRONTS START` 和 `FRONTS END` 对应的起止帧，便于裁掉加载画面。固定步录制速度受写盘和编码影响，不能与实时测量比较。分区交战的镜头范围和索敌密度也与密集编队不同。

## 分项计时

```powershell
./tools/benchmark_thousand.ps1 -Counts '100,200,300,500,1000' -Stages equal_ai -Warm 24 -Frames 60 -Sections
./tools/benchmark_thousand.ps1 -Counts '100,200,300,500,1000' -Stages equal_ai -Warm 12 -LiveSeconds 2 -Sections
```

参数 `-Sections` 对应测试场的 `--sections`。第一行每画面前进一个物理步，用来对齐相同的交火窗口。第二行让引擎按实际时间追帧。工具使用编辑器 Debug 程序，记录中的 Release 数值来自独立导出的测试场，比较时须使用相同构建类型。要复核探针本身的开销，去掉 `-Sections` 再测一遍。不要同时启用逐帧轨迹校验。

在 [交互报告](report.html) 中选取测量文件，点击任意档位查看各项的毫秒数和占比。JSON 的 `sections_ms.physics`、`sections_ms.display` 和 `sections_ms.outside` 都是每个绘制帧的平均墙钟毫秒。物理项乘以 `frames / ticks` 可还原每个模拟步的开销。比例以总帧时为分母，不能把各项当作可以相加的 FPS。武器事件、格斗拦截、弹丸命中和图层提交已从父项扣除。现有测试场的交火由武器调度触发，若新增独立弹幕或额外伤害来源，需一并检查父项归属。差额包括引擎物理、其余节点、渲染调度和等待。GPU 时间可能与之重叠。

查看 [模拟步与渲染帧耗时](FRAME_BUDGET.md) 可以按每帧包含的模拟步数拆分排查。从不同进程对照时，固定步轨迹会先对齐引擎时钟，等待时间不计入样本。

## 正式战斗的维护入口

- 每个战场只有一个 [WarBattleSimulation](../../scripts/battle_cs/WarBattleSimulation.cs)。它调度 AI 决策，依次提交机体行动和位置。按名册顺序处理是为了让后面的机体立即看到前一次受击、碰撞和换人结果。
- [战斗场景](../../scripts/battle_world.gd) 在本地和房主端调用 `advance`，客机调用 `predict`。两者共用同一套 `Systems`，先处理指令和登机换人，再确认控制权。房主只对客机持有的机体推进权威端应负责的状态，以免重复移动和开火。
- 修改行动顺序和生命周期看 [WarUnitState.Turn.cs](../../scripts/battle_cs/WarUnitState.Turn.cs)，修改输入看 `WarUnitState.Input.cs`。耐久与硬直恢复看 `WarUnitState.Health.cs`，技能与回避看 `WarUnitState.Actions.cs`，水面、高差、屋顶豁免和飞行分层看 `WarUnitState.Surface.cs`。场景和网络通过 [机体节点](../../scripts/combat_actor.gd) 读写同一份状态。
- 连续数组和场景字段映射分别在 [WarUnitState.Storage.cs](../../scripts/battle_cs/WarUnitState.Storage.cs) 和 [WarWeaponController.Storage.cs](../../scripts/battle_cs/WarWeaponController.Storage.cs)。在 `bind_roster` 时绑定。新增字段请在这里定义，避免在场景里另存一份。
- 机体由 `_submit_roster` 进入 `WarBattleSimulation.submit_view`，动画时间和采样由 `WarRigClock.cs` 管理。移动状态切换仍在发射前生效，保证推进期间的连射能取到本步枪口位置。
- 移动与碰撞看 `WarMotorKernel.cs` 和 `WarMotionSpace.cs`。主副武器调度、蓄力、格斗在 `WarWeaponController.Step.cs`，弹药、过热、冷却在 `WarWeaponController.cs`。索敌、避让和弹道查询分别看 `WarBattleGrid.cs`、`WarThreatField.cs` 和 `WarProjectileQuery.cs`。这些都在 [battle_cs](../../scripts/battle_cs/) 下。
- 高层 AI 任务与寻路、特殊武器发射、场景表现、目标结算和网络收发仍有 GDScript。编辑器继续读写原有套件、武器与机体数据。战斗需要 Godot .NET 和当前程序集，没有备用的脚本模拟器。
- `measurements.json` 中的 `simulation_steps` 统计含预热的状态、移动和武器更新次数。空闲武器可跳过计时。进入移动层级后，测试会检查机体更新与位置提交次数，防止空跑。
- `tools/check_ai_simulation.ps1` 录制并复跑 100 台单位 120 步的逐帧数据。传 `-Reference 文件路径` 可只读对照迁移前记录。此场景关闭单位间碰撞以避免接触顺序波动，另用 `tests/ai_crowd_revision.gd` 检查正常碰撞和复杂 AI。同平台、同机型数据可传入 `--expect-digest=数字` 对照之前的采样摘要。
- `python -B tools/test_network_battle.py --hot-join` 会用本机中继与两个客户端检查 9 对 9 中途加入、重新连接及伤害归属。实射阶段会暂停 AI 决策和基地炮塔，避免其他来源的伤害干扰结果。

## 可复现的 Windows 测试

需要完成项目首次导入并在 Godot .NET 中构建 C#。使用 PowerShell，在项目根目录执行。可用 `-Godot` 指定控制台版程序的完整路径，或设置 `GODOT_BIN`。

```powershell
# 固定 60 Hz，每帧恰好一步，预热 30 步，测量 90 帧
.\tools\benchmark_thousand.ps1 -Capture

# 兼容渲染器，Windows ANGLE，2400×1080
.\tools\benchmark_thousand.ps1 -Profile Angle -Capture

# 实时追帧，查看渲染帧率与实际物理步速
.\tools\benchmark_thousand.ps1 -Stages 'equal_ai' -LiveSeconds 4 -Capture
.\tools\benchmark_thousand.ps1 -Profile Angle -Stages 'equal_ai' -LiveSeconds 4 -Capture

# 独立组件采样，计时本身有开销
.\tools\benchmark_thousand.ps1 -Counts '300,1000' -Stages 'fire,equal_ai' -Probe -Capture
```

脚本会在 `Tester/Thousand/` 下新建时间戳目录，将配置、日志和输出隔离。每档写入一次 JSON，完整运行后会再生成 CSV 和单文件 HTML。打开 HTML 可切换指标、查看各档分项或追加其他 JSON 对照。建议串行跑各组，使用同一设备、渲染器、分辨率、引擎与构建类型，并重复测量。移动端优先用真机。ANGLE 只覆盖 PC 兼容渲染器，不能推算手机帧率。

## 各档包含的工作

| 参数 | 启用内容 |
| --- | --- |
| baked | 两台真实预览各渲染一次，按阵营用两批 MultiMesh 绘制静态合图。保留非活动角色和同一张地图，衡量绘制下限。 |
| rig | 实际分件和骨架静止显示，冻结姿态与名牌更新。 |
| pose | 播放移动姿态，启用原有远近更新策略和头顶信息，机体位置固定。 |
| motion | 正式战斗世界步进，含移动、碰撞、状态、武器空转、阴影、目标和环境效果，不做 AI 决策。 |
| fire | 在移动档基础上持续互射，使用各自弹匣、冷却、命中和硬直规则。 |
| ai | 一台本机按固定方向前进，其余由正式 AI 自行决策。保留全局调度预算。 |
| equal_ai | 仅补足高密度下被总预算裁减的调度机会，每机每模拟秒约 12 次调用。性格决策间隔、路径预算和武器冷却保持原值。 |

最后两档的射量由 AI 决定，不能用它们与持续互射的帧时之差代表 AI 独立成本。观察 `per_tick_ms.ai` 和实际决策数。环境为训练场白天平地，关闭战争迷雾、联网和完整操作 HUD。吉姆和扎古各半，提高耐久防止测试减员。缩放随阵列大小适配，因此不同规模下每台机体的像素面积不同。

## 读数与边界

- 固定步模式用墙钟记录连续两次绘制结束之间的时间。60 Hz 下每步预算为 16.67 ms。固定步吞吐量不能当成实时 FPS。实时模式保留引擎的追帧机制，同时看 `ticks_per_second / physics_hz`，以免把战斗慢放当成流畅。
- 首尾检查存活、可见、机体中心位于镜头内的数量。不会把遮挡重合的像素误当成缺少机体，也不能保证每个像素在整个采样内都无遮挡。检查开火事件、动画推进、位移或决策是否真实发生，无效样本会中止。
- `tick_ms` 包含测试世界在物理步回调内的工作，姿态提交、渲染提交、引擎物理和其他节点还有额外耗时。GPU、视口 CPU、世界各段和包含关系计时不可直接相加。ANGLE 上 GPU 计时可能缺失。静态内存读数不代表整机内存或显存。
- `ai_calls_hz` 统计每个 AI 的调度次数，`ai_hz` 通过决策冷却更新时间统计实际决策次数。两者都按模拟时间折算。`fired` 为采样期开火事件，不代表弹丸成功创建数。峰值和触及 2,400 枚弹丸上限的事件统计包含预热。
- `-Probe` 仅给额外生成的 N−2 台机体装上委托给原方法的计时子类。发射计时覆盖所有机体，与武器更新有重叠。姿态提交与名牌按帧统计，其余组件按物理步统计。用非计时组衡量绝对帧时。
- 长时间实时运行可能有单位移出镜头，此时该档标为无效。调整测量秒数或预热步数。正式场景的城市场景、寻路、配装多样性、真机发热和联机同步须另测。

## 大规模战斗的更新边界

密集战斗的对照、适用范围与实测记录见 [DENSE.md](DENSE.md)。

控制、AI、武器连发、技能、碰撞、动画时间轴和网络仍走原物理步。屏幕姿态只决定何时把骨骼结果送到显示层。[WarUnitState.View.cs](../../scripts/battle_cs/WarUnitState.View.cs) 批量计算采样间隔，锁定和状态动画在显示层优先刷新。局内和联机客机均用当前视野里的存活人数分档。

| 同屏人数 | 原远景采样间隔 | C# 分档后外围普通单位的间隔 |
| --- | --- | --- |
| 48–95 | 3 步 | 3 步 |
| 96–179 | 4 步 | 6 步 |
| 180–399 | 5 步 | 8 步 |
| 400–799 | 6 步 | 10 步 |
| 800 以上 | 8 步 | 10 步 |

表中按 60 Hz 物理时钟计算。镜头倍率低于 0.7 时，C# 每 0.2 秒按镜头中心距离排序，优先保留最近 24 台的原采样频率，原先入选者按距离平方的 80% 参与下一次排序。镜头移动超过 240 个世界单位会提前重排。镜头中心 210 像素内的机体保留原频率。远景仍使用机体自身的骨架、涂装与武器。

- 同屏达到 48 台时，远处机体的 LED 在父零件上方一层集中绘制。原本十层一档的零件顺序不变。
- 每台机体移动后直接更新空间索引。中途换人、击退或网络纠正位置时也使用同一个索引。输出的 `committed_moves` 是整个用例含预热累计提交的位置条数。
- `-NoRigBudget -LocalLeds` 关闭远景姿态预算与集中绘制灯光，供显示层对照。它们不切换战斗算法。

### 验证方法

```powershell
.\tools\check_thousand_trace.ps1
.\tools\benchmark_thousand.ps1 -Stages 'pose,motion,fire,ai,equal_ai' -Capture
.\tools\benchmark_thousand.ps1 -Stages equal_ai -LiveSeconds 4 -Profile Angle
```

`check_thousand_trace.ps1` 依次运行两次同一构建，切换姿态预算和灯光绘制。它比较 100 和 200 台的平行移动及双向交火，按步记录位置与速度、输入、武器列、受击状态、弹丸轨迹的摘要及开火、AI 调度计数。平行路线避开相向碰撞时物理接触顺序的波动。摘要相同不能证明所有场景一致，仍需运行密集接触、AI 和网络回放测试。

`-Trace` 用于排查分叉，会引入逐步散列和文件 I/O，勿用于性能比较。`-Lanes` 仅改变 motion 和 fire 的移动方向。`-Control` 只切换显示层的姿态与灯光优化。跨版本对照请使用相同环境和参数下的独立样本。
