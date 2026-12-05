# ProjectWar 战斗优化记录 — 2026-12-05

目标：Windows 正常视野下 50v50 玩家/AI 混合战斗达到 144 FPS；不要求 100 台同时出现在画面内。测试全部静音，声音逻辑和通道池继续运行。最终默认 D3D12 基地视角平均约 213 FPS，已超过 144 FPS，但前线密集交火和较慢帧仍未达标，不能宣称稳定 144 FPS。

<!-- final-results -->
## 最终发布构建实测汇总

| 后端 | 分辨率 / 视角 | 时长 | 平均 FPS | P95 帧时间 | 可见峰值 |
|---|---|---:|---:|---:|---:|
| D3D12 | 1280×720 / 基地 | 60s | 212.8 | 14.181 ms | 18 |
| D3D12 | 1280×720 / 前线 | 180s | 120.1 | 18.837 ms | 38 |
| D3D12 | 1920×1080 / 基地 | 30s | 213.4 | 14.229 ms | 18 |
| OpenGL | 1280×720 / 基地 | 60s | 157.3 | 14.579 ms | 18 |
| OpenGL | 1280×720 / 前线 | 180s | 61.9 | 30.376 ms | 51 |
| OpenGL | 1920×1080 / 基地 | 60s | 137.5 | 14.819 ms | 18 |
| OpenGL | 1920×1080 / 前线 | 60s | 81.9 | 27.367 ms | 31 |

均为 100 台实际参战、全特效和倒影、测试静音；不同场次并非锁步录像，交火密度不同。默认 D3D12 基地视角超过目标均值，但前线与 P95 尚未达到稳定 144 FPS。30 秒的 1080p 检查仅作为短测，不能替代 3 分钟前线长测。原始数值归档于 [benchmarks/2026-12-05.json](benchmarks/2026-12-05.json)。

<!-- end-final-results -->

## 测试条件与口径

- Ryzen 7 5700G、GeForce RTX 3060 Ti，OpenGL 驱动报告 581.08。
- Godot 4.7.2；Windows 原生窗口，1280×720，关闭 VSync 和 FPS 上限。
- 50v50 = 100 台实际战斗单位，双方 AI 正常寻路、开火、受伤、死亡和重新部署；屏幕外也继续模拟。
- 60 Hz 权威物理更新、约 20 Hz/单位 AI 决策频率保持不变。
- 完整战斗 HUD、程序推进器、粒子、机体倒影开启。雷达标识 1 Hz，地图底图不按 1 Hz 重绘；扫描滤波连续运行。
- 普通场景测量先等待部署结束，再剔除测量窗口的前 2 秒。均值 FPS 用 `1000 / 平均帧时间(ms)` 计算；P95 是帧时间，不是平均 FPS。
- `spawn` 是玩家基地附近的正常视角；`front` 跟随实际向前线运动的 AI，镜头目标死亡后换另一个存活目标，不传送或删除单位。
- 发布版 `OS.get_static_memory_usage()` 返回 0，不能据此宣称零内存。资源/节点/贴图计数与 Windows 进程工作集另行采样。

## 已完成的结构调整

### 渲染与表现

- 最终 Windows 保留 Mobile/D3D12，Android 保留 Mobile；Compatibility/OpenGL 作为可选对照。早期 OpenGL 在基地视角表现更好，但最终 D3D12 复测更佳，且 OpenGL 前线长测出现明显退化，不能仅凭轻场景均值将它设为默认。未将电脑测试冒充安卓设备测试。
- 从原 ProjectWar 的 `skeleton.js::drawThrusters` 对照程序喷焰：白色焰芯、蓝色外焰、嵌套气流、压力亮点、脉动、倒车短焰、宇宙减弱和系统红焰。旧 MOD `Boost` 持续喷焰图层不再重复叠加。原项目仍使用的 `Boost_Start` 瞬间起步喷发资源保留；它与已改为程序绘制的持续焰火不同。
- 起步/落地火星和推进拖尾改为固定容量的 MultiMesh 环形槽。CPU 在发射时提交初始状态，GPU 计算后续运动和淡出；不再每帧逐粒重建几何。
- 推进喷焰最多 256 个喷口；拖尾 500 段；起步/落地 64 组、每组最多 48 粒。保持原来的数量预算与寿命，不靠关闭特效提升测试成绩。
- 合并机体贴图为最多 4 页、每页 2048² 的共享图集，GPU 图集容量上限 64 MiB。超大/未收录纹理回退原资源。分层动画、持械/背负关系、帧动画、盾牌和倒影保留。
- 不为未装备的整套军械库创建隐藏 Sprite2D。绘制命令按显示帧提交，避免物理追帧时重复提交；未变化的头顶 UI 复用已有命令。
- 屏幕外发射只求枪口姿态，不提交全身 Sprite 变换。
- 雷达标识与底图分开缓存；地图平移及扫描着色器继续逐帧更新。

### CPU 与内存

- 空间索引改为可复用的稠密桶头/链接索引数组；常用查询使用调用方的结果缓冲区，减少临时桶和 Array。
- 单位跨格后更新索引，子弹查询使用移动后的格子；尸体仍可进入伤害查询，存活目标查询排除尸体。
- 缓存单位运动、技能、武器静态配置；仅推进实际装备或明确激活过的武器计时。AI 不再把未装备武器的弹药算作可用补给。
- AI 编组费用只计算一次，不在每个编组槽反复扫描、序列化同一套配置。
- 本地权威 AI 保留独立意图提交入口，玩家/网络输入仍走原验证路径；不由 AI 直接改动权威战斗状态。
- 复用地形射线参数；减少重复地形采样、没有主动机制的技能空转以及高度不变时的变换提交。
- 可选 Windows GDExtension 只承担运动计算，Godot `CharacterBody2D.move_and_slide()` 仍处理碰撞。Android/缺少模块时使用完整 GDScript 分支。
- 运动原生/脚本分支通过 4,805 项对照。尝试过的原生武器计时桥接更慢，已撤回，保留更快的脚本循环。
- 动画姿态缓存上限 8,192 帧；配置缓存上限 512 项；图集、粒子和音频池有固定上限。地图切换后，旧贴图保留至替换命令完成一帧绘制，再释放引用，避免重新出现白底地图。
- 当前游戏逻辑是 GDScript。这里主要处理引用计数对象和临时容器，不存在需要调用 Unity/C# 式 `GC.Collect()` 的托管堆；没有用强制回收制造停顿。

### 音频

- 48 个一次性声音通道 + 12 个推进循环通道。
- 先按听者距离筛选，再加载声音。推进通道保留单位归属，单位距离顺序变化不会反复重播或重复解码资源。
- 循环流单独缓存，离开范围即停播；水下低通仅在截止频率确实变化时更新。
- `--mute-audio` 只静音输出，并且设置刷新不会解除测试静音。

## 已验证的中间测量

下表是早期中间测量，后端对照使用同一个 Windows 发布构建，均为 60 秒、正常基地视角、最多 18 台可见。它说明普通视角的差异，不能代替最终前线/更高分辨率结果；最终没有按这张表选择 OpenGL 为默认。

| 后端 | 平均帧时间 | 平均 FPS | P95 帧时间 | 弹丸峰值 |
|---|---:|---:|---:|---:|
| D3D12 Mobile | 9.897 ms | 101.0 | 18.743 ms | 144 |
| OpenGL Compatibility | 6.539 ms | 152.9 | 14.055 ms | 117 |

日志：`artifacts/verification/release-50-second.*` 与 `release-50-opengl.*`。战斗不是锁步录像，实际交火轨迹与峰值不同，不能把差值全部归因于单一函数。此前编辑器构建的历史基线约 57.54 ms/帧，只作为背景，不与发布构建拼成严格的倍数结论。

## 最终验证与当前限制

- 最终构建、完整主菜单主题与战斗 HUD，OpenGL 基地视角 60 秒：平均 **6.356 ms / 157.3 FPS**，P95 **14.579 ms**，100 台在场、可见峰值 18、弹丸峰值 141，112 次击破；权威模拟持续 60.02 秒，没有暂停或提前结束。
- **最终 OpenGL 180 秒前线长测：平均 16.161 ms / 61.9 FPS，P95 30.376 ms**，自然交火可见峰值 51、弹丸与全部战斗逻辑开启、414 次击破、权威模拟持续 180 秒。最终结果明显未达到 144 FPS；此前同类长测约 74 FPS，不用较好的一次替代最终测量。
- 长测后半程的 Windows 工作集约 **956–969 MiB**，私有内存约 **1196–1199 MiB**；贴图占用预热后约 154–155 MB。资源会随首次装备/特效出现而预热，不能将短测平稳解读为无限时间无泄漏。
- 三次创建、运行、销毁 100 台战场：每次节点数均回到 **71**，对象数 **2215**、资源数 **137** 保持一致。共享图集与有界缓存设计上保留，战场节点被释放。
- 目前瓶颈仍是主线程上单位状态/武器/AI、可见机体分层姿态和效果绘制的叠加。后续优先方向是整批机体姿态/变换提交、将热点状态整理成连续数组后批量交给原生内核，以及有独立碰撞/伤害语义的批量弹丸绘制；不能仅把脚本函数逐个改成 C++ 而保留高频跨语言属性桥接。本轮没有为追求均值而削减屏幕外战斗、AI 决策频率或关闭阴影/粒子。

回归结果：核心战斗 20、武器配置 1788、战斗规则 31、环境 26、系统技能 34、特殊战斗 20、反馈 39、单位表现与图集刀光 56、死亡流程 18、空间索引/音频 2408 项通过；房间布局、加农炮/AI/特效和战场释放检查通过。原生运动等价 4805 项通过。图集刀光验证覆盖多种真实贴图，避免 AtlasTexture 空路径导致不同武器共用错误端点缓存。

空降单独测量（Godot 编辑器可执行程序、Compatibility、1280×720，三轮各 4 秒，不能与发布版长测直接拼接）：

| 人数 | 空降阶段平均帧时间范围 | 落地后平均帧时间范围 | 空降最大单帧 |
|---|---:|---:|---:|
| 18v18 | 2.96–3.61 ms | 3.25–3.51 ms | 70.15 ms |
| 50v50 | 6.39–7.08 ms | 14.04–14.37 ms | 115.71 ms |

空降可见峰值分别为 7 / 18 台；屏幕外单位继续模拟。首次准备资源仍存在尖峰，100 人落地后的密集运动也未达到稳定 144 FPS。地图缓存连续切换 5 次全部通过，没有白底；视野裁剪 9 项检查通过。

Android 导出包在隔离目录中确认没有加载原生模块，36 台战斗使用 GDScript 回退正常运行。这是电脑引擎对 Android 资源包的逻辑验证，**不是 Android 真机帧率测试**。

Windows 性能验证程序位于 `artifacts/ProjectWar-benchmark.exe`。导出完成、运行验证通过；编辑器退出时仍输出 Godot 的 `export/android/shutdown_adb_on_exit` 设置读取提示，未作为游戏运行错误隐藏。该程序是测试产物，不是本轮版本发布。

密集前线后端复核：同一最终构建 D3D12 运行 180 秒，平均 **8.326 ms / 120.1 FPS**，P95 **18.837 ms**，可见峰值 38、415 次击破。与 OpenGL 的可见峰值 51 不同，不能声称严格同场景翻倍；它足以说明后端收益依赖场景，本轮没有证明一个后端在所有情况下都更快。Windows 因此保留原来的 Mobile/D3D12 默认路径，OpenGL 测量作为可选对照，**144 FPS 目标仍未全面达到**。

## 插件与 RTS 方案评估

| 方案 | 本轮决定与原因 |
|---|---|
| Godot MultiMesh、纹理图集、兴趣范围 | 采用。适合现有 2D 分层表现，保留全部战斗规则。MultiMesh 本身不会逐实例裁剪，因此发射端仍使用兴趣范围和固定容量。 |
| BlastBullets2D | 评估但未接入。批量弹丸方向有价值，但当前高度、盾牌、垂直迫击炮、火焰、牵引和伤害语义需要完整适配，直接替换风险大。 |
| godot_entity_drawer | 作为批量绘制参考，未整体引入；现有装备层、动画骨架和倒影需要保留。 |
| Glecs/ECS 整体迁移 | 未采用。移植范围大，Android 支持和现有组件整合需要独立验证。 |
| 小型自研 GDExtension | 采用运动热点，并保留脚本回退和等价测试；没有把整个游戏架构强制改为插件私有架构。 |
| SpringRTS 风格空间分区/查询缓冲 | 采用思路，自己实现稠密索引与结果复用，没有复制 Spring 的 GPL 代码。 |
| PA 流场寻路 / 全量多线程 AI | 本轮未迁移。实测寻路不是主要开销；Godot 场景树不能直接从工作线程并发修改。 |

依据：

- [Godot 渲染后端选择](https://docs.godotengine.org/en/stable/tutorials/rendering/renderers.html)
- [Godot MultiMesh 性能与裁剪限制](https://docs.godotengine.org/en/stable/tutorials/performance/using_multimesh.html)
- [Godot 线程安全限制](https://docs.godotengine.org/en/stable/tutorials/performance/thread_safe_apis.html)
- [GDScript 内存管理](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_basics.html#memory-management)
- [SpringRTS QuadField 源码](https://github.com/spring/spring/blob/develop/rts/Sim/Misc/QuadField.cpp)
- [Factorio CPU 数据访问优化](https://www.factorio.com/blog/post/fff-204)、[贴图与阴影绘制](https://www.factorio.com/blog/post/fff-227)
- [BlastBullets2D](https://github.com/nikoladevelops/godot-blast-bullets-2d)、[godot_entity_drawer](https://github.com/SimonPiCarter/godot_entity_drawer)、[Glecs](https://github.com/GsLogiMaker/godot-glecs)

## 复现

```powershell
# 启动普通项目或 Windows 发布 exe，显式进入基准；不修改存档编组。
& $godot --path . -- --battle-benchmark --mute-audio --benchmark-seconds=60 --benchmark-output=F:/GodotProject/project-war/artifacts/verification/recheck
# 前线视角、不同人数/种子：
& $game -- --battle-benchmark --mute-audio --benchmark-view=front --benchmark-team-size=50 --benchmark-seconds=180 --benchmark-seed=1818 --benchmark-output=F:/GodotProject/project-war/artifacts/verification/front
# 后端 A/B；保持同一构建和参数：
& $game --rendering-method mobile --rendering-driver d3d12 -- --battle-benchmark --mute-audio --benchmark-seconds=60
```

原生模块构建与依赖版本见 [native/README.md](../native/README.md)。没有修改项目版本号，也没有提交或推送本轮改动。
