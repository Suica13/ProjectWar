# 独立 C# 批量战斗实验

用同一场交火对照不同的骨骼预算，分别看每帧开销和模拟能否跟上 60 Hz。要测完整的角色、技能和 AI，请使用[原千机测试场](../README.md)。

这里没有修改主场景、房间上限或协议的开关。目录带有 `.gdignore`，正式的 `ProjectWar.csproj` 只编译 `scripts/**/*.cs`。图形测试把地图、脚本和资源复制到忽略提交的 `Tester/Thousand/batch_work`，只在副本中换启动场景、编译测试程序集。游戏与测试使用独立存档路径。

## 首次运行

命令都在项目根目录执行。只跑逻辑需要 .NET 8 或可构建 net8.0 的 SDK 及其运行时。图形测试另需 Windows、PowerShell、Python 3.9+、Godot 4.7.2 .NET 的控制台程序和对应导出模板。先在主项目完成一次导入、还原 NuGet 包。可设置 `GODOT_BIN` 或传入 `-Godot` 覆盖引擎路径。

```powershell
# 单线程和最多 4 线程各跑 36、100、200、300、500、1000 台
dotnet run --project tests/thousand/batch/Batch.csproj -c Release -- 6000

# 首次单独导出实验程序。在后台跑 5 档，保留截图
.\tools\benchmark_batch.ps1 -Seconds 6 -Cover -Capture

# 用同一份实验程序在 2400×1080 的 Windows ANGLE 下复测
.\tools\benchmark_batch.ps1 -Reuse -Counts '100,300,1000' -Profile Angle -Seconds 6 -Cover -Capture

# 亲自操纵一台。WASD 移动，Shift 推进，鼠标瞄准，左键射击，R 换弹，Esc 退出
.\tools\benchmark_batch.ps1 -Reuse -Play -Counts 1000 -Cover

# 后台长测。每 30 秒输出一次存活且在场内的数量、步速、帧率和弹丸统计
.\tools\benchmark_batch.ps1 -Reuse -Counts 1000 -Seconds 1470 -Cover -Cap 120 -Capture
```

每次输出到 `Tester/Thousand/batch-配置-时间戳/`。打开 `report.html` 选择样本，或读取 `batch.json`、`stdout.log`。截图保存在同一目录。改代码或资源后，第一次测试省略 `-Reuse`。复用时不会编译变更，勿在旧实验进程运行时覆盖同一个可执行文件。

## 隔离显示成本

```powershell
# 每个渲染帧严格前进一个模拟步。暖机 30 步，统计 180 步
$fixed = @{Reuse=$true; Counts='100,300,1000'; Seconds=0; Frames=180; Capture=$true}
.\tools\benchmark_batch.ps1 @fixed -Rigs 1000 -Stride 1
.\tools\benchmark_batch.ps1 @fixed -Rigs 32 -Stride 2
.\tools\benchmark_batch.ps1 @fixed -Rigs 0

# 在仅运行上述三次后，汇总最新三组并自动对照相同负载的事件总数
$runs = @(Get-ChildItem Tester/Thousand/batch-*/batch.json | Sort-Object LastWriteTime -Descending | Select-Object -First 3 -ExpandProperty DirectoryName)
python -B tests/thousand/batch/report.py @runs --compare --capture -o Tester/Thousand/comparison.html
```

- `Rigs` 是玩家之外的分件骨骼预算。设 0 仍保留玩家。每队分别选离玩家近的单位，每秒重排 5 次。已入选者的距离平方乘 0.8，避免边缘机体反复切换。
- `Stride` 仅控制非玩家的分件姿态更新间隔。位置和朝向照常更新，开火、破盾、切入近景会刷新姿态。超出预算的机体用入场时从当前模型烘焙的姿态图集。每队 8×8 格，按待机、移动、推进、射击及盾牌状态分行。逐格检查透明边距。机体、阴影、弹丸和火花按图层批量提交。
- `--compare` 以机体数、预热步数、采样步数、掩体设置分组，核对开火、命中、在途弹丸、接触、AI 决策、换弹、推进和玩家射击计数。任意不一致会报错。只在相同实验版本和固定步模式下进行这种对照。
- 后台实时模式允许空渲染帧或追帧。看 FPS 的同时检查 `ticks_s`。固定步模式只比较毫秒数。短测窗口可能包含预热时已经在途的子弹。墙钟时间不含加载和读回截图，`prep_ms` 记录场景创建后准备部分。各项计时有父子关系，不能直接相加。

## 数据流和边界

1. 玩家使用 `WarCombatActor` 原有移动、骨骼和持枪控制，枪口回调把开火交给同一个 C# 弹丸池。自动测试给玩家固定的移动和开火指令。其余机体只在 C# 数组中保存状态，使用两套训练用机枪配置。近景骨骼只是视图。
2. 每步由一个线程调度。AI 分 5 批交错索敌，每台每秒约 12 次。移动、推进、弹匣、连射和弹丸连续碰撞每秒 60 次。空间网格限制近邻查询。大批次由常驻线程分段写入，主线程参与。发射顺序、命中结算和弹丸压缩固定，工作线程不调用 Godot API。
3. `-Cover` 启用三段静态掩体，检查移动、视线和弹道。地形为平面，身体用圆、盾牌用固定局部矩形。为保持负荷，耐久较低时补回，20 秒补一次备弹。未覆盖死亡再出击、完整部位破坏、不同武器技能、地图目标、复杂寻路和迷雾。
4. `Replica` 仅在本地重放中使用。覆盖延迟、乱序、丢包、短时断流和重新接管。没有改动线上同步、真人权威或远程客户端的控制逻辑。图形测试没有真实网络负荷，Windows ANGLE 的结果不能当作手机数据。
5. 逻辑程序先跑网格、线程调度、移动、武器、碰撞及副本回放检查，再以不同线程数重放固定步。每 30 步及末步对机体状态、弹药、盾牌与在途弹丸做摘要对照。摘要用于发现同机同程序的线程差异，不保证跨设备浮点结果相同。

[本轮实测和限制](RESULTS.md)
