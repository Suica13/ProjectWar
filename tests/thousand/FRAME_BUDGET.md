# 同屏交战的帧预算

实测要分别看模拟频率、绘制频率和帧时间分布。以 120 Hz 显示为例，每帧有 8.33 毫秒。若连续绘制两帧，其中一帧不含物理步，另一帧耗时 13 毫秒，即使平均超过 120 FPS，玩家仍会看到间隔不匀。

## 0.1.63 后的显示提交改造

2027 年 1 月 1 日在同一台 Ryzen 7 5700G、RTX 3060 Ti 电脑复测。Windows Release，1600 × 900，D3D12，关闭垂直同步。对照取自这次重新导出的 `642cbf3a`，两组新版来自不同进程。等频 AI 测试各有一个本地玩家席位，其他单位每模拟秒调度约 12 次。测试场用高耐久维持全员在屏，保留弹道、伤害、硬直和碰撞，未开启迷雾或多人联机。

| 场景 | 同机对照 FPS | 新版 A / B FPS | 对照 P95 | 新版 A / B P95 |
| --- | ---: | ---: | ---: | ---: |
| 100 机，15 秒，无分项 | 164.4 | 176.0 / 186.7 | 15.41 ms | 14.40 / 14.08 ms |
| 200 坦克，6 秒，含分项 | 92.0 | 123.9 / 122.2 | 25.76 ms | 20.14 / 22.82 ms |

两组 B 的攻击事件数与原提交分别同为 7,822 和 3,796。按这些样本计算，平均 FPS 分别提高 13.6% 和 32.8%。不同实时对局的交火和碰撞次序会变化。百机近景开火初段 2 秒平均 127.6 FPS，P95 为 20.35 ms。百机远景限帧 120 测得 108.1 FPS，P95 为 17.72 ms。**未达到稳定 120 FPS**。

百机 B 的零步帧和一步帧平均 2.42 和 11.48 ms，70.2% 的帧在 8.33 ms 内完成。分项计时的 12 秒百机战斗，发布、消费各 720 步，11 步合并到其他步共用的显示帧。单步帧额外的非模拟开销约 4.02 ms，其中场景更新增加 2.25 ms，绘制前处理增加 1.10 ms。两轮坦克对应的非模拟开销约为 2.81 和 3.09 ms。分解方法见下文。

固定帧率下，原提交与新版在物理帧 120 开始记录，两个阵容各 223 步的 CSV 完全一致。1,000 机另跑 90 步检查大批处理，累计 102,579 次运动检测未发现位置偏差。该组是正确性测试，不用于推算实时 FPS。

Windows ANGLE 2400 × 1080 的百机补测中，旧的样本检查有两次报无效，未计入结果。硬直会重置动作时钟，测试现记录第一个动作时钟变化步，避免只比首尾。重测两次均有效，平均 96.5、96.8 FPS。两次交火次数与无效样本不同，不能确认先前失败的唯一原因。该项没有测试 Android 真机。

## 怎么拆出跟着模拟步增加的显示开销

启用 `--sections` 时，[frame_timing.gd](frame_timing.gd) 在测试场末尾记录物理和空闲处理的结束时刻，结合 SceneTree 和 RenderingServer 的帧信号，将每帧拆成六段。普通对局不装载该节点。按当帧的战斗步数分成零步、一步和追帧三组。固定步测试只用来检查一致性。

**额外开销 = 一步帧平均时间 − 零步帧平均时间 − 一步帧内的战斗世界时间**。不要用所有物理步的均值代替最后一项，追帧通常发生在较重的交火段。还要把 GPU 时间与墙钟时间分开看。

| 100 机诊断窗口 | 多出的一步带来的平均差值 |
| --- | ---: |
| 场景更新，含机体、推进器、特效等 | 2.50 ms |
| 绘制前处理，含 CanvasItem 绘制回调 | 1.45 ms |
| 绘制前后两个信号之间 | 0.20 ms |
| 帧起始、物理调度与其他回调 | 0.44 ms |
| 合计，按原始微秒计算 | 4.58 ms |

在一次独立的回调计时中，第一行里机体提交占 1.77 ms，第二行里战斗特效和弹丸分别占 0.97、0.14 ms。这些子项已经包含在表中。游戏没有保留逐个回调的额外探针。常驻测试字段见 `frame_phases_ms`。三个组的 `world_step`、`world_idle`、`roster` 都是嵌套时间。`sections_ms.display` 中的 `view_capture`、`view_compose` 和 `view_upload` 按每个绘制帧统计，已经从 `layers` 内扣除。

### 时钟和数据归属

- [战斗模拟](../../scripts/battle_cs/WarBattleSimulation.cs) 先记录移动前的显示根变换，按原顺序完成指令、移动、发射、接触和据点结算。只在整步完成后发布经过的时间。没有独立的简化战斗规则。
- [显示调度](../../scripts/battle_cs/WarBattleSimulation.View.cs) 与 [战斗场景](../../scripts/battle_world.gd) 在一帧内只消费一次累计时间。无模拟步的帧只更新插值及待采样的姿态。额外绘制不会推进机体时钟。联机客机仍按网络插值和本机预测取样。
- [机体批次](../../scripts/battle_cs/WarUnitBatch.cs) 交换前后缓冲，缓存挂点、图层与灯光绑定。可见性、替换装备、姿态或图层顺序改变会触发对应的刷新。场景树访问和 MultiMesh 上传仍由主线程负责。运动大批次只把已采集好的数值行交给后台任务，提交前完成同步。
- 修改动作、武器或破坏状态时，用 `view_handoff_revision.gd`、`rig_stream_revision.gd`、`batch_render_revision.gd`、`projectile_display_revision.gd` 检查重复显示、追帧、换人和弹道。固定帧率的 `--trace` 会先等待物理帧序号到达 120 的倍数，便于对齐加载速度不同的进程。比较完整 CSV，不把固定时间步的运行速度当成实战帧率。

## 早期基线与上一轮 Windows 实测

在 Ryzen 7 5700G、RTX 3060 Ti 上运行 Godot 4.7.2 .NET 的 Windows Release 测试场，1600 × 900、D3D12，关闭垂直同步。基线取自本轮共享姿态和提交调度改造前的测试导出。各组为独立进程，实时对战的开火次数会浮动。

| 同屏内容 | 采样 | 基线 FPS | 改后 FPS | 改后 P95 | 改后 P99 |
| --- | --- | ---: | ---: | ---: | ---: |
| 100 台近景，开火初段 | 2 秒，分项计时 | 79.7 | 110.1 | 29.58 ms | 51.35 ms |
| 100 台远景 | 12 秒，分项计时 | 75.1 | 147.1 | 16.37 ms | 24.62 ms |
| 100 台远景 A | 15 秒，无分项计时 | 76.3 | 141.8 | 16.85 ms | 26.81 ms |
| 100 台远景 B | 15 秒，无分项计时 | 76.1 | 147.6 | 16.16 ms | 24.16 ms |
| 100 台远景，限制 120 FPS | 15 秒，无分项计时 | — | 104.0 | 18.23 ms | 25.18 ms |
| 200 台坦克 A | 6 秒，分项计时 | 31.7 | 82.7 | 30.74 ms | 79.93 ms |
| 200 台坦克 B | 6 秒，分项计时 | — | 85.8 | 30.67 ms | 75.14 ms |

100 台远景 A 和 B 各有 59.9% 和 61.5% 的帧在 8.33 ms 内完成。B 组无模拟步的帧平均 2.79 ms，推进一步的帧平均 12.45 ms，追赶两步以上平均 30.78 ms。限帧时平均 104 FPS，**尚未达到稳定 120 FPS**。不要用限帧时包含等待的帧预算达标率比较 CPU 工作量。

坦克基线中有一台在收集图集后换装。新版先装配再收集图集。单独交替比较炮塔优化前后的 6 秒样本，绘制阶段主线程托管分配从 10.58 / 10.44 MB 降至 6.77 / 6.82 MB，平均 FPS 差异处于这几次测量的波动范围内。

Windows ANGLE 兼容渲染器 2400 × 1080 的 100 台远景 6 秒样本为 77.6 FPS，P95 为 25.56 ms。该结果只供检查渲染兼容性。Android 真机帧率、发热和持续功耗均未验证。GPU 计时缺失或无效时报告显示横线。

## 如何重测

在项目目录运行下列命令。使用 Godot .NET，先编译当前项目。脚本使用开发构建，和导出的 Release 成绩分开记录。发布构建的对照实验在隔离副本中将主场景设为 `res://tests/thousand/arena.tscn`。

```powershell
./tools/benchmark_thousand.ps1 -Counts '100' -Stages equal_ai -Warm 12 -LiveSeconds 2 -Capture -Sections
./tools/benchmark_thousand.ps1 -Counts '100' -Stages equal_ai -Warm 30 -LiveSeconds 12 -Margin 560 -Capture -Sections
./tools/benchmark_thousand.ps1 -Counts '200' -Stages equal_ai -Roster tanks -Warm 30 -LiveSeconds 6 -Margin 450 -Capture -Sections
./tools/benchmark_thousand.ps1 -Counts '100' -Stages equal_ai -Warm 30 -LiveSeconds 15 -Margin 560 -Capture
./tools/benchmark_thousand.ps1 -Counts '100' -Stages equal_ai -Warm 30 -LiveSeconds 15 -Margin 560 -FrameCap 120 -Capture
```

- 第一组保留近景，第二、四、五组为战场边缘增加 560 个世界单位的取景余量，第三组增加 450。取景不改变出生点、攻击距离或视野判定。近景不能拿来和远景算增幅。
- `-Roster tanks` 使用 61 式 A5 和马哲兰坦克各半，训练场对手也在收集图集前选择。仅压测允许读取这两台的完整配置。正式解锁、AI 编组与房间规则不受影响。
- `equal_ai` 用正式训练场战斗流程，保留一个玩家席位，其余 AI 每模拟秒调度 12 次。耐久提高到一千万，便于持续测受击、连发、硬直和移动。首尾分别核对在屏幕内的单位中心、动画和移动数量。该场景不含网络、战场迷雾、正常击破再部署和大地图地形。
- 使用同一硬件、驱动、视口、预热和构建方式。关闭其他压测再测，默认取消垂直同步和帧率上限。限帧复测使用 `-FrameCap 120` 并检查输出中的实际帧率上限。检查 `valid`、`ticks_per_second`、`late_120`、`p95_ms`、`p99_ms`。HUD 显示的瞬时 FPS 不能代替整段帧时间。计时不包含最后的截图读取。
- `frames_by_steps` 和 `total_ms_by_steps` 分别统计每个绘制帧内发生 0、1、至少 2 个物理步的帧数与耗时。用对应项相除，能区分插值帧、正常模拟帧和补步帧。分项表均摊到绘制帧，`tick_p95_ms`、`tick_p99_ms` 则按物理步计算。
- `-Sections` 开启主线程分段、最长物理步与 .NET 托管堆采样。总分配计入其他线程，分段计数只含主线程。嵌套分段不能相加，例如 `view_total` 包含 `layers`。托管统计不含 Godot 本机内存和显存。关闭探针复核实际表现。
- 固定步检查使用 `-Trace -Lanes -VerifyMotion`，按步核对运动、武器、耐久、弹丸和调度记录。只有 motion 和 fire 使用平行路线。多人挤碰时物理接触先后顺序可能不同，出现分叉时保留第一个差异步并复跑。固定步耗时不用于实时 FPS 结论。

## 维护分工

| 位置 | 唯一职责和边界 |
| --- | --- |
| `scripts/battle_cs/WarBattleSimulation.Systems.cs` | 在相同模拟时钟中调度移动、碰撞、武器和状态，保留会触发同步回调的顺序。 |
| `WarRigClock.cs` 与 `WarBattleSimulation.View.cs` | 时钟在物理步推进。绘制按重要程度取样，锁定对象和玩家优先，普通远景可以借用一次插值帧。漏掉插值帧时补采，不能重复推进时钟。 |
| `scripts/gm_visual.gd` 与 `scripts/core/unit_rig.gd` | 解析编辑器动作，按骨架、动作与姿势空间共享 60 Hz 姿态。上身射击与腿部步态可独立取样。末端炮塔在车身姿态的独立副本上应用转角，含子骨骼的炮塔沿用完整层级解算。 |
| `WarUnitBatch.Loops.cs` 与 `WarLayerBatch.cs` | 只复用合法的不可变骨骼数据。武器、断件、涂装、发光图层和插槽仍归具体实例。只读几何缓存不能成为第二份战斗状态。 |
| `WarUnitBatch.cs` 与 `WarUnitBatch.Sheets.cs` | 用 MultiMesh 提交图层。同一物理步内的本地权威帧可插值，网络副本跟随自己的插值时间。图集绑定变化后重新检查。 |
| `WarWeaponController.Pending.cs` 与 `WarProjectileQuery.Flights.cs` | 连发队列保留顺序和实时中断。直飞弹道与烟迹一次更新，影响判定的状态仍在模拟步完成。 |
| `tests/thousand` | 只组装压力场景、采集与展示数据。该目录不定义替代玩法。 |

## 参考实现

- [0 A.D. UnitAnimation](https://github.com/0ad/0ad/blob/master/source/graphics/UnitAnimation.cpp) 的动作时钟及挂件同步。
- [GPU Gems 3 · Animated Crowd Rendering](https://developer.nvidia.com/gpugems/gpugems3/part-i-geometry/chapter-2-animated-crowd-rendering) 的实例共享动画资料与不同相位。这里使用 C# 采样二维骨架矩阵，保留游戏自己的插槽和贴图。
- [Unreal Animation Budget Allocator](https://dev.epicgames.com/documentation/en-us/unreal-engine/animation-budget-allocator-in-unreal-engine) 的重要度与动态分配。
- [Spring RTS UnitHandler](https://github.com/spring/spring/blob/develop/rts/Sim/Units/UnitHandler.cpp#L312) 的分批错峰思路。本项目将可延后的表现工作分散到不同帧，战斗判定频率保持不变。
- [Godot MultiMesh](https://docs.godotengine.org/en/stable/tutorials/performance/using_multimesh.html) 的实例缓冲提交。
