# 同屏交战的帧预算

实测要分别看模拟频率、绘制频率和帧时间分布。以 120 Hz 显示为例，每帧有 8.33 毫秒。若连续绘制两帧，其中一帧不含物理步，另一帧耗时 13 毫秒，即使平均超过 120 FPS，玩家仍会看到间隔不匀。

## Windows 实测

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
