# 战斗模块迁移与本地交战复测

2026-12-19 · ProjectWar 0.1.26 · Windows 编辑器 · 测试构建使用升版前的 0.1.25 版本号

## 运行

项目自研的五个 WarKernel 模块已从 Windows C++ 扩展迁入 `scripts/battle_cs/`。第三方 WebRTC 插件继续负责网络传输。已有编辑器如果加载过不可热重载的 v022，请保存后重启。旧版测量记录见 [迁移前的测试](battle-performance-2026-12-19.md)。

使用 Godot 4.7.2 .NET 和匹配的 GodotSharp 包。桌面目标为 net8.0，Android 导出目标为 net9.0。本机验证使用 SDK 10.0.300。首次使用时执行以下命令，或在 .NET 编辑器中生成项目。可用 `-Godot` 指定控制台可执行文件的位置。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/build_managed.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -BattleOnly
```

`ProjectWar.csproj` 只编译 `scripts/**/*.cs`。构建脚本从编辑器旁的 `GodotSharp/Tools/nupkgs` 还原依赖，临时配置写在项目的 `.godot/mono/`。客户端与服务器使用同一份战斗代码。发布时需要匹配的 .NET 导出模板，Windows 导出目录应整体复制。

## 分工与回退

| C# 文件 | 职责 | 单模块切回脚本 |
| --- | --- | --- |
| WarUnitState.cs | 伤害、DP、硬直保护、燃烧、系统技能、冲撞、入场与死亡倒计时。 | `--script-unit-state` |
| WarWeaponController.cs | 主副武器输入、连射、独立炮位、蓄力、格斗阶段、实际发射消耗、装填和补给。 | `--script-weapons` |
| WarMotorKernel.cs | 推进、行走、载具、炮塔和碰撞。配置时缓存机动参数，每步传入输入标志。 | `--script-motor` |
| WarPoseSolver.cs | 解算未烘焙的动作及混合骨骼。按骨骼偏移打包通道，沿用引擎的旋转基向量。 | `--script-rigs` |
| WarLayerBatch.cs | 绑定当前装备的贴图层，缓存不可变姿势数值，只写发生变化的变换。阴影的帧矩形由各实例独立持有。 | `--script-layers` 或仅 `--script-shadows` |
| WarProjectileQuery.cs | 空间网格粗筛、静态地形排除和空弹道检测。名单或顺序改变时重新绑定。普通直击更新相关单位的接触数据，范围及特殊命中仍清空整批缓存。 | `--script-projectiles` |
| WarTrailBuffer.cs | 固定容量的轨迹池，按样式批量提交，回收后保持透明图层顺序。 | `--script-trails` |
| WarBattleGrid.cs | 空间索引、近邻、导弹锁定、平地选敌和编队避让。保留原先跨格重排和等距顺序。 | `--script-grid`，仅关闭选敌和避让用 `--script-steering` |
| WarMotionSpace.cs | 房主与本地战斗的移动预检。只在整段路径确定无接触时直接平移。 | `--engine-motion` |
| WarThreatField.cs | 维护 AI 来弹和落点索引，批量接收实时位置和寿命，分别返回危险标志和躲避方向。 | `--script-threats` |
| WarVisibilityPass.cs | 平面地图的视野、友军接力与遮挡重试。保留原始订阅、干扰和观战规则。 | `--script-fog` |
| WarBladeRibbons.cs | 在每场战斗内复用刀轨、曲线采样与三角形提交缓冲。 | `--script-ribbons` |
| WarExhaustStreams.cs | 喷口变换、轨迹环形队列、三个渲染层的喷焰批量提交。 | `--script-exhaust` |

将参数放在 Godot 命令的 `--` 之后。`--script-battle` 一次切回全部脚本实现。实际加载结果看基准 JSON 中的 `battle_backend`。为兼容历史测试，部分字段仍使用 `native_` 前缀，不能据此判断加载的是哪种语言。

单位状态直接读取当步的生命值、DP 和计时器。受击反馈、击破归属、切换形态和节点生命周期仍由场景执行。每个单位独立复用数值返回缓冲，Godot 复制为 `PackedFloat64Array`，下一次调用不会覆盖脚本已收到的结果。

武器在换装和重置时编译各槽位的固定参数、齐射时间表和格斗阶段。C# 控制器绑定原有的弹药、热量、冷却等数组。收到快照整体换列时重新绑定，原地修改的数值直接可见。仍由场景按原顺序提交射击事件、生成弹体并处理地形限制。武器计时的简单递减在脚本侧按列执行，跳过未启用、无弹匣或不发热的槽位。装填完成时按原槽位顺序触发回调。普通导弹首选目标受遮挡时，在平地按距离和原遍历顺序筛选备选目标，逐个检查视线直到命中。高差地图和浮游武器保留专用判断。

`tests/managed_unit_state_revision.gd` 与 `tests/managed_weapons_revision.gd` 在同一场景对比两条执行路径，覆盖受击与事件顺序、替换快照数组、充能、格斗、补给和遮挡锁定。两项均需要 .NET 构建，已纳入 `tools/verify.ps1 -BattleOnly`。只比较本轮模块时使用 `-- --script-unit-state --script-weapons`，其余批量模块保持启用。

`projectile_system.gd` 用可复用的类型化弹体保存飞行状态。在线快照与命中事件在边界转换为原有数据格式。动画继续优先读 `data/presentation/battle_motion.bin`，骨架或动作变化时动态计算。没有更改战斗物理频率、地图像素上限或默认特效设置。

同屏人数分档、优先显示条件、移动返回值及逐步核对命令见[千机测试场](../tests/thousand/README.md)。

## 同屏战斗的计算顺序与验证

2026-12-31 更新。以下模块沿用原来的物理频率、武器数据、战斗指令和联机快照。每个战场分别创建并持有自己的缓存。需要访问场景树、物理空间和渲染对象的操作留在主线程。

1. 每个物理步先按当前名单重建索引。只有 AI 决策阶段可以复用位置、存活状态和目标压力。决策结束后，移动跨格立即更新索引，命中查询读取实时属性。
2. 来弹分区按原来的 0.1 秒周期刷新。两次刷新之间仍更新弹体位置、方向、阵营和寿命。回收并重新发射的弹体沿用原来脚本的引用语义。
3. 移动预检使用物理服务器中的圆形碰撞体位置。未知碰撞体、几何变化、瞬移、可能碰墙或接触其他单位时，交回引擎原来的 `move_and_slide`。当步检查少于 64 次时，直接移动比例低于 75% 就暂停预检 30 步。检查达 64 次时，直接移动比例低于 25% 才暂停 8 步，让拥堵前线之外的单位仍有机会直接移动。验证时加 `--verify-motion`，对能直接平移的每一步执行引擎移动，对比位置、速度和接触结果。此开关会改变耗时。
4. 视线穿过的所有地形格均为空时可略过物理射线。碰到可能有建筑的格子仍做原始检测。加入额外实体障碍时关闭静态捷径。地形起伏图沿用原来的视野判定。弹幕筛选保留盾牌等特殊命中判定，每次撞击使上一轮候选缓存失效。
5. 刀轨、推进尾迹和喷焰只处理表现。关闭粒子、停止推进或离开画面会中断轨迹连接。驾驶员、机体和 SFS 各自提交到原有图层。

### 复现百机压力测试

先构建 C#，使用独立的测试存档目录。以下第一条运行实时战斗，第二条每绘制一帧只计算一个物理步，第三条检查脚本回退。第二条输出的步数吞吐不能用作实时 FPS。

```powershell
$godot = 'F:\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe'
& $godot --path . --disable-vsync --audio-driver Dummy --script res://tests/rts_battle_profile.gd -- --side=50 --cluster --rounds=5 --seconds=23 --mute-audio
& $godot --path . --disable-vsync --audio-driver Dummy --fixed-fps 60 --script res://tests/rts_battle_profile.gd -- --side=50 --cluster --rounds=3 --fixed-steps=540 --verify-motion --mute-audio
& $godot --headless --path . --fixed-fps 60 --script res://tests/managed_battle_revision.gd -- --script-battle --mute-audio
```

在相同工作区关闭本次新增路径时，将下列开关一同放到 `--` 之后。保留已有的 C# 移动、骨骼、弹道和贴图模块。测试回退时去掉 `--verify-motion`。

```text
--engine-motion --script-ribbons --script-grid --engine-sight --script-fog --legacy-volleys --script-exhaust --script-threats
```

`tools/verify.ps1 -BattleOnly` 包含五组新对照。还可用真实渲染器单独运行 `tests/managed_exhaust_revision.gd` 核对每个实例的变换、颜色和自定义数据。无界面模式只验证队列和实例数量。桌面上启用 `--touch-profile` 能验证触控 HUD 和宽屏视口，手机帧率与发热需要单独真机验证。

## 开战前预加载

`scripts/rendering/battle_art.gd` 以本局出击名单、玩家与 AI 编组、双方阵营机为范围，补齐驾驶员、变形、爆甲与弹射后的可达形态。渲染端复用同一份特效图集参数和运行时弹体贴图。落在已有共享图集中的部件仍复用图集，世界销毁时释放本局额外持有的引用。现有机体缓存、图集页数与音频解码预算保持不变。

常规开局在场景冻结期间按每批约 4 毫秒的预算准备弹体池、常用动作和各武器动作起始帧，达到 1 秒等待上限后转回原来的开局分帧路径。中途加入和重连直接走后者。单个资源解码或采样不会在中途强行中断。仅为验证使用 `--defer-battle-warmup` 可退回本轮扩展前的资源范围与开局后预热时机。专用转发端不做渲染预热。

`tests/rts_battle_profile.gd` 输出的 `ROSTER READY` 将场景初始化和分帧准备分开计时。加 `--fixed-fps 60` 并在 `--` 后传 `--fixed-steps=280` 可查看 `INITIAL STEPS` 中从部署调用到首个物理帧及后续 179 步的耗时。固定物理步吞吐量不能当作实时 FPS。测量开局时应分别启动新进程，交错开关顺序。对比战斗状态记录时应保证两边的场景冻结方式及等待帧数相同。

## 武器状态开销

固定场景用同一份 `tests/weapon_state_profile.gd` 对照 v022 和迁移后版本。每个进程每项执行五次，每次 6,000 步，取中位数。每版启动三次，交错顺序，表中为三轮中位数，单位为微秒/次控制器更新。八项抽样状态签名逐轮一致。该测试断开了射击和反馈监听，不含弹道、绘制或整场 AI 耗时。

| 活动槽位 | 待机 | 计时与装填 | 连射 | 蓄力 |
| --- | --- | --- | --- | --- |
| 4 | 4.72 → 2.77 | 5.80 → 4.09 | 11.55 → 7.69 | 6.89 → 3.58 |
| 8 | 7.14 → 3.97 | 8.76 → 5.47 | 14.39 → 8.39 | 8.27 → 5.08 |

## 弹幕开销

同一工作负载下，每版各运行三轮，交替启动。地面和带盾空中场景分别检查 64、256、640 发峰值，六组弹道与伤害抽样签名在所有轮次均匹配。下表取峰值 640 发时的中位数，每轮共回收 2,560 发，累计 134,545 次飞行更新。

| 场景 | 单发生成，微秒 | 单发单步更新，微秒 |
| --- | --- | --- |
| 地面 | 7.21 → 5.43 | 4.84 → 4.86 |
| 空中带盾 | 8.34 → 5.99 | 6.60 → 6.28 |

## 复测命令

```powershell
$godot = 'F:\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe'
& $godot --headless --path . --fixed-fps 60 --script tests/weapon_state_profile.gd
& $godot --headless --path . --fixed-fps 60 --script tests/projectile_flow_profile.gd
& $godot --headless --path . --fixed-fps 60 --script tests/projectile_flow_profile.gd -- --airborne --shields
& $godot --headless --path . --fixed-fps 60 --script tests/managed_battle_revision.gd -- --script-battle
& $godot --headless --path . --script tools/bake_battle_motion.gd -- --verify
```

在编辑器运行参数中传入以下用户参数可以复测 15 单位交战。其他人数修改两队人数之和。只有测试场景固定了鼠标瞄准，防止测试过程中指针移动改变 AI 交战轨迹。

```text
-- --battle-benchmark --benchmark-view=contact --benchmark-width=1920 --benchmark-height=1080 --benchmark-team-size=8 --benchmark-enemies=7 --benchmark-seed=1818 --benchmark-fps=0 --benchmark-seconds=24 --benchmark-frames=0 --benchmark-output=res://Tester/managed-15
```

## Windows 实时交战

[查看 32 场独立样本](battle-managed-samples.csv)，包含帧耗时、物理步数、分段开销、弹体峰值和击破数。

Ryzen 7 5700G、RTX 3060 Ti、Godot 4.7.2 .NET、D3D12 Mobile。对照为同机迁移前的 Windows WarKernel v022，双方采用相同的固定瞄准测试脚本。均连接本机 Godot 编辑器调试器，游戏在未切换到前台的独立 Windows 桌面绘制。每场核查调试连接、渲染后端、活动状态及窗口所属桌面。曾有一轮测试窗口在普通桌面取得焦点，监控立即中止。以下两组共 32 场全部在独立桌面重新执行。结果不能等同于在当前编辑器中前台嵌入运行。

场景为新都市 NEWCITY_01，单玩家加本地 AI 集中交战，单位数包含双方。窗口 1920×1080，世界视口 1280×720，特效及阴影开启，关闭垂直同步。预热 180 个物理帧，每场剔除开头两秒的帧耗时。实时 FPS 等于采样总帧数除以采样总秒数。P95 列为每场第 95 百分位帧耗时的中位数。慢帧列给出超过 1/60 秒的帧数、样本量和占比。

### 不限帧

每个规模、每个版本三场，每场 24 秒。随机种子 1818、1311、7766。交替两版启动顺序。

| 单位 | v022 FPS | v022 P95 毫秒 | v022 超过 16.67 毫秒 | C# FPS | C# P95 毫秒 | C# 超过 16.67 毫秒 |
| --- | --- | --- | --- | --- | --- | --- |
| 15 | 595.7 | 4.93 | 0/39326 (0.00%) | 606.5 | 5.33 | 0/40039 (0.00%) |
| 30 | 404.0 | 8.13 | 3/26670 (0.01%) | 395.9 | 8.00 | 7/26140 (0.03%) |
| 50 | 301.1 | 9.98 | 41/19886 (0.21%) | 265.4 | 11.44 | 81/17531 (0.46%) |
| 100 | 143.2 | 18.16 | 646/9480 (6.81%) | 134.5 | 19.82 | 720/8890 (8.10%) |

### 上限 120 FPS

每个规模、每个版本一场，35 秒，随机种子 9381。单场结果对后台负载、调试器与帧调度敏感。

| 单位 | v022 FPS | v022 P95 毫秒 | v022 超过 16.67 毫秒 | C# FPS | C# P95 毫秒 | C# 超过 16.67 毫秒 |
| --- | --- | --- | --- | --- | --- | --- |
| 15 | 120.0 | 13.23 | 4/3961 (0.10%) | 120.0 | 14.30 | 40/3961 (1.01%) |
| 30 | 119.8 | 15.22 | 78/3955 (1.97%) | 119.5 | 15.88 | 121/3944 (3.07%) |
| 50 | 118.1 | 16.66 | 195/3901 (5.00%) | 115.9 | 17.41 | 273/3828 (7.13%) |
| 100 | 84.5 | 26.13 | 538/2800 (19.21%) | 77.3 | 25.02 | 564/2559 (22.04%) |

武器更新提速没有转化为普遍的整场提速。不限帧的 50 单位场景中，AI 分段均值从 0.638 降到 0.579 毫秒，机体更新从 2.134 升到 2.498 毫秒，弹道从 0.475 升到 0.539 毫秒。100 单位时两版都有多次物理步堆积。以种子 1818 的新版为例，一帧内补算 6 步，战斗逻辑累计约 104 毫秒，同场 GPU 单帧最高约 2.34 毫秒。平均帧率高于 120 仍可能卡顿。

下一步优先测量整批机体的运动状态交换和角色移动回调，再评估能否降低每次物理步的峰值。该轮没有达到稳定 120 帧或整场帧率翻倍。

## 正确性与导出

- `tools/verify.ps1 -BattleOnly` 全部 20 项通过。包含移动对照 4,805 项、批处理 8,148 项、武器状态 28 项、所有权复制 29 项、网络状态 39 项。C# 选择和脚本回退各 33 项通过。脚本回退下也通过了武器状态、所有权复制、网络状态与适用的 1,607 项批处理检查。另测训练场 29 项、客户端近战权限、服务端权限、刀刃范围缓存与音效缓存。
- 按同一逻辑帧记录每台机体的位置、速度、朝向、血量、盾牌、弹药、储备、热量、武器计时、输入，以及在场弹体的状态签名。种子 1818 的 50 单位图形测试连续 1,250 帧与 v022 一致。实时测量中种子 1311 的 30 和 50 单位各相差一次击破，改用固定时间步复查，两组各 1,440 个物理帧的签名都相同。上限 120 FPS 时，种子 9381 的 50 和 100 单位各相差两次击破，固定步长复测的两组各 2,100 个物理帧签名均一致。实时差异的具体来源未确定。抽样签名不能证明所有场景完全一致。
- `tools/bake_battle_motion.gd -- --verify` 对照 239 套配置、241 条轨道、10,295 帧，结果一致。动态姿势对照 3,760 项通过。四张阴影及遮罩截图分别与脚本路径逐文件一致。弹道轨迹 8 帧绘制对照、地图绘制与联机涂装测试通过。
- 原 `stress_100.gd` 使用地图默认人数且没有完成出击，实际 36 台都停在同一个场外坐标。现显式安排 50 对 50 并恢复出生位置，保留原通过条件。新都市 3,600 步有 100 个独立出生位置，100 台移动超过 100 像素，116 次击破，弹体峰值 153。另以纯脚本和 C# 分别复跑，人数、出生位置数、移动数、击破数、弹体峰值、AI 更新数与寻路次数一致。
- 连续四场各 100 单位，每场运行 60 秒。依次为新都市、密林、杜安岛、三据点宇宙图。每次释放后节点数均回到 73。引擎静态内存依次约 338、343、345、343 MiB，不含完整 CLR 堆与显存。迁移早期一轮测试在释放托管对象时异常退出，后续改用数值通道及固定图层绑定。最终 32 场对照及四图切换未复现。短时测试不能排除长时间运行问题。
- 使用独立的空 NuGet 缓存构建成功。Windows 导出客户端在新都市实际交战，五个后端都报告 C#。Windows 服务器测试包在 `127.0.0.1:38471` 输出就绪。未做跨机器实战。Android 仅导出未签名测试 APK 并检查压缩包内容，arm64 和 arm32 均有 ProjectWar.dll。WebRTC 插件缺少 arm32 库。没有 Android 真机结果。三个压缩包均通过 CRC 检查，Windows 两个 ZIP 的 SHA-256 与清单相符。客户端导出时编辑器退出阶段仍报告 `export/android/shutdown_adb_on_exit` 设置错误。
- 完整资源校验在 `ui/abilities/EmergencyEvasionController.png` 停止，迁移前后相同，文件和清单的 SHA-256 前缀分别为 `c55dac208cf2` 与 `42af55807585`。没有重写资源清单。
- 旧版对照也失败的独立测试有 `weapon_authoring_revision`、`combat_feedback_revision`、`online_parity_revision`、`battle_feedback_revision`、`release_014`、`release_015`、`release_017`、`combat_smoke`、`boost_facing_revision`、`boost_acceleration_revision`。涉及界面节点、EN、武器反馈、预览、补给、AI 撤退与推进断言。未放宽断言，完整套件未通过。
