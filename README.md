# ProjectWar 0.1.53

Windows and Android clients with a host-authoritative relay server (protocol 10). Use Settings → Language to switch between Simplified Chinese, English and Japanese.

Windows / Android 双平台项目，玩法与资源参照 `ProjectWar_Old 0.3.40`。运行时不依赖旧项目的 JavaScript、浏览器或服务器。支持离线战斗，以及采用房主权威的联网战斗与 AI 原型。

多人大厅使用说明见 [服务端原型](server/README.md)，可在本机或局域网运行。主要服务器为 `162.211.183.98:13450`；测试服务器暂未配置。

## 运行与操作

使用 **Godot 4.7.2 .NET** 打开 `project.godot`。桌面项目目标为 .NET 8，Android 导出目标为 .NET 9。首次运行前在编辑器中生成 C# 项目，或在仓库根目录执行以下命令。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\build_managed.ps1
```

如果旧编辑器已经加载过 WarKernel 扩展，请保存编辑内容并重启编辑器。战斗模块、测试命令与性能数据见 [C# 战斗迁移记录](docs/battle-managed.md)。

按 F5 开始游戏。进入「基地 → 编组」配置四个出击槽，在「整备」更换主副武器、预留槽和盾牌；进入「大厅 → 开始战斗 → 创建离线房间」，调整房间后由房主直接开始作战。地图决定席位：小型 9v9、中型 18v18、大型 25v25，空席可由 AI 填充。四个编组槽是驾驶员的轮换出击机体，不是同时跟随的僚机。

在「设置 → 电脑操作按钮」中点击要更改的键位，再按键盘或鼠标按键。重复键位会互换，Esc 取消输入。滚轮只支持单次触发的操作。Esc、训练场 O 和触控预览 F9 保留原功能。

在「设置 → 手机操作按钮 → 修改自定义按键」中点选或从列表选择触控按钮，拖动定位，调整尺寸与不透明度。点击「保存布局」应用到本机，也可以单独重置一个按钮或全部重置。

积分榜按队伍分别排名。手机点击顶部「积分榜」，直接上下滑动各队列表。手柄按方向键左打开，LB / RB 选择队伍，用方向键上下或右摇杆滚动，按 B 关闭。

| 操作 | Windows 默认按键 |
|---|---|
| 移动 / 瞄准 | WASD / 鼠标 |
| 主武器攻击 / 独立副武器 | 左键 / Q |
| 武器槽选择 / 副武器轮换 | 1–6 / C |
| 当前副武器平射、曲射切换（支持双模式的加农炮） | X |
| 主武器轮盘 / 副武器轮盘 | 按住 Tab / 按住 C |
| 积分榜 | 按住 I 查看，松开关闭 |
| 装填 / 防御 | R / 空格 |
| 冲撞 / 紧急归投 | E / Z |
| 互动 / 聊天 | G / Enter |
| 下机 / 登机 | 长按 V / 轻按 V |
| 推进 / 紧急回避 | Shift / 有对应能力时双击 Shift |
| 锁定 / 狙击镜 | 右键，依当前武器 |
| 系统 / 推进系统 | 长按 F（1 秒），依单位能力 |
| 飞行 / 变形 | T，依单位能力 |
| 战术地图 / 缩放 | M / 鼠标滚轮 |
| 炮击 | 使用炮击武器后，在战术地图中选择射程内地点 |
| 设置 / 触屏布局预览 | Esc / F9 |

Android 使用双摇杆和独立攻击、回避、防御、装填、副武器及能力按钮。按返回键或切到后台会暂停。设置支持触屏显示方式、横屏锁定、音量分类、画质、帧率、阴影、特效和降低世界渲染分辨率。降低世界分辨率保留 HUD 清晰度和相同视野。

存档位于 Godot `user://offline_profile_v2.json`，设置位于 `user://settings.json`。设置页可导入、导出编组存档。

本次更新记录见 [CHANGELOG.md](CHANGELOG.md)，性能实测与限制见 [优化报告](docs/optimization-2026-12-10.md)。

## 本轮接通的内容

- 0079T1 共 167 个单位条目、262 个玩家套件及 39 个额外 AI 预设；使用独立 `UnitDefinition` 资源、原作分层贴图与动作数据。**其中 144 个条目在原作就标为 WIP**，列表保留标记，AI 只从其余 23 个单位中编组。导入并不表示每台 WIP 单位已经完成手工校准。
- 四槽编组、单位搜索与筛选、真实装备替换与依赖、盾牌、COST、机动惩罚、主副武器列表；更改会实际影响出击。
- 原生离线房间场景、100 席名单、准备状态、人数／时长／单位 COST／编组 COST／阵营限制。
- 新都市 60 块原始地形、105 个原始景物、87 处可破坏建筑碰撞，另按原作规则生成六座 HQ。占领、再部署地点、基地静止维修、攻击敌方 HQ 扣除战力均已接入。
- 首次选择与滑行空降、落地、战斗、死亡转场、四槽再部署、COST/5 冷却、结算、返回房间。AI 也持有四槽编组并遵守冷却。
- 主副武器独立控制、半自动／自动、连射、弹匣、备用弹药与装填、热量、蓄力、导弹锁定与拦截、榴弹、炮击选点与落弹预警、空投炸弹、喷火器、热鞭、近战连段、拼刀与反击。
- 连续弹道碰撞、实体盾牌、直击与爆炸内外圈、混合伤害抗性、背击、防御、DP 硬直／倒地／恢复保护、电击、燃烧、独立推进热量及能力系统。
- 战斗 HUD、武器状态、战术地图、重新部署 UI、屏幕受击反馈、狙击镜、系统滤镜、破裂／静电死亡转场；原作子弹贴图、爆炸、保护罩、燃烧、蓄力、近战刀光和伸缩热鞭。
- 菜单／战斗音乐、武器音效、分类音量、空间声源、脚步／履带／推进声音。Windows 原生音频总线已验证有实际输出。

尚未达到全项目逐像素／逐操作 1:1：设施、宿舍、仓库的完整经营与成长流程仍未移植；这些页仅保留入口／基础展示。设施卡片、信息／升级弹窗与原作一致，升级仍未开放；编组支持命名、新建、切换和删除。客制化包含基础雷达、性能、加成和装备详情，WIP 编辑工具栏不移植。所有机体与武器还没有逐个完成玩家手工对照试玩，部分细节仍需继续校准。Android APK、真机触控和真机 100 单位性能未验证。

## 为什么以前在场景里看不到 UI

旧实现主要在脚本 `_ready()` 中创建控件，所以编辑器的本地场景树没有对应节点，运行后才出现。现在主要 UI 已保存为原生场景：

- `scenes/main_menu/menu.tscn`：菜单框架、主导航、侧栏与页面容器。
- `scenes/main_menu/pages/base/`：设施、编组、客制化。
- `scenes/main_menu/pages/lobby/`：离线房间；`pages/catalog/`：单位列表；`components/`：列表行等共用组件。
- `scenes/shared/settings.tscn`：菜单与战斗共用设置窗口。
- `scenes/battle/battle_screen.tscn`：世界 SubViewport、CanvasLayer 与战斗页面组合。
- `scenes/battle/pages/battle_hud.tscn`、`deployment.tscn`、`tactical_map.tscn`：战斗、再部署和地图 UI。

主菜单的分页内容按需实例化；打开对应 `.tscn` 可以在编辑器修改布局。单位列表的行和战斗单位按数据生成，运行时可在 **Remote** 场景树检查。地图和 HUD 分属不同视口；特效位于独立前景层，避免被地形盖住。

## 架构与性能

`battle_world.gd` 由本地或联机房主运行；玩家和 AI 统一提交意图。`scripts/network/online_battle.gd` 负责联网权威适配、部署、快照与插值；`LobbyClient` 和独立大厅服务端负责房间控制与转发。

单位由机动、武器、生命状态、能力、表现组件组成。模拟采用固定物理步进；AI 分摊到每帧最多 34 个决策，寻路每帧最多 4 次，使用共享空间索引和弹道威胁索引。动作采样缓存，炮口与盾牌逻辑姿态不要求刷新整机贴图；屏幕外单位保留战斗逻辑。投射物池上限 2400，拖尾和特效有容量限制；音频使用 48 个效果声源与 12 个推进声源。

桌面 headless 的 100 单位、60 秒持续战斗验证已通过；具体数据见 `artifacts/verification/stress-100.json`。这是 **CPU 模拟测量，不是 Android 或 GPU 帧率承诺**。

## 验证与导出

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -BattleOnly
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/verify.ps1 -Stress
```

检查资源 SHA-256、四种分辨率的菜单、战斗与再部署、特殊武器、客制化／接口／视野、11 个系统／3 个变形／2 个飞行能力、167 单位的 301 套配置与全部可触发武器，以及 100 单位持续模拟。Windows 原生画面脚本为 `tests/capture.gd`、`tests/capture_effects.gd`，音频检测为 `tests/audio_native.gd`。

Windows 客户端、服务器可分别执行以下测试构建，产物写入 `Tester`。请连同导出目录中的数据文件和 .NET 依赖一起分发。Android 发布包还需要匹配的导出模板、SDK、JDK 和签名配置。

```powershell
python tools/build_clients.py --test --windows-only
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/build_windows_server.ps1 -TestBuild
```

## 可重复导入

新单位的基础耐久取 MOD 的 `maxHp`，缺失时取 `sourceStats.hp`。将原值乘以 1.5 再加 10,000，四舍五入到最接近的 500。已有单位沿用本项目保存的耐久，本轮在旧值上一次性增加 9,000。重新移植、编辑器保存和进入战斗均不重复加值，盾牌和炮塔单独计值。

导入工具读取 `F:/ProjectWar/public/assets` 和原项目数据编译函数，写入本项目资源；按顺序运行：

```powershell
node tools/import-catalog.mjs
node tools/import-forms.mjs
node tools/import-loadouts.mjs
node tools/import-motion.mjs
node tools/import-menu-reference.mjs
node tools/import-city.mjs
node tools/verify-assets.mjs
```

`data/import-manifest.json` 记录原始文件哈希；导入、变形、装备的 missing 清单应为空。旧的 `import-assets.mjs` 是最初单机体阶段的工具，不应再用于覆盖当前目录。MOD 与 Unity 项目仅作为用户授权的参考来源，本轮主要复用原项目已整理的资源、MOD 参数和 Unity 动作，不需要安装它们才能运行游戏。
## ?????????

????????????????????????????????????????????? 6?18?25?50????????????? AI?????????? AI??????? 50 ? 50???? AI ????????????????????????????

??????? `data/factions.json` ???????????????????????????????????????????? AI ???????????????????? members????????? 0079T1???????????????

??????????????????????????????????????????????????????????????????????????????????????????`tests/room_revision.gd`??????`tests/capture_room_revision.gd`?

## ??????????2026-12-05?

?? HUD ??????????????????????????EN???????????????????????????????????????????????????????????????????????????????????????????????????

?????? 1024 ??????????????????????? 516 ?????? 2 ?????????????????????????? NEWCITY_MAP??? 115 ??????87 ??????2 ? tile ????????? 10 ?????????????????????????????????????AI ??????????????

MapCache ????????????? 1 Hz ?????????????????????????????????????????????????????

???????????????????????????????????????????? DP ?????????? 1.5 Hz ??????????????????????????????????????????????????????AI ????????????????

????? 20?30 Hz ??? 60 Hz????????????????????????????? Godot ??????????????????????????????????????????????????????????????????????????????????

?????`tests/combat_revision.gd`??????`tests/capture_combat_revision.gd`??? 100 ?? 60 ? headless ??????? CPU ??? 14.8 ms?P95 ? 21.0 ms???????????????? Windows GPU ??????????


## 水域、高度与地图接入（2026-12-05）

房间作战设置的地图下拉框可切换原项目正式目录的四张地图：新都市、密林地带、库库鲁斯多安之岛、碎星战线。保留各图原始尺寸、基地、据点编号和贴图；基地数分别为每队 3、1、2、3。AI 出生、维修目标、相机边界、雷达和重新部署地图均读取当前地图。

水域使用原始逐 tile 掩码。单位以 30 的重力加速度下沉、下降速度上限 35，水底高度为 -15；飞行升高速度 45、下降上限 80。水面转换播放原始四帧水花和音效。水中推进产生气泡，水面产生泡沫尾流，地面保留起步与落地双扇形粒子，宇宙不产生地面尘土。跨水面只显示黑色单位剪影，不绘制其阴影和状态条。高度 30 以上启用原版风格的世界空间缓存云层，地面观察高空单位显示剪影。

水下画面仅处理战斗视口，HUD 保持清晰；世界音效经 Environment 总线，以 0.12 秒平滑切换至 850 Hz 低通，音乐不经过该滤镜。高度改变镜头倍率并补偿玩家机体显示尺寸。地形适性速度读取原单位数据，宇宙 AI 候选按原版要求筛选空间适性至少 90 的单位。

原始地图导入：`node tools/import-maps.mjs`。新增验证：`tests/environment_revision.gd`（26 项），原生画面：`tests/capture_environment.gd`，输出位于 `artifacts/verification/environment-*.png`。本轮战斗 31 项、集成 17 项、房间、技能与部署流程回归通过；2024 个原资源哈希通过。多安岛 100 单位 / 60 秒 headless 模拟无运行错误，结果见 `artifacts/verification/stress-100-DOANS_ISLAND.json`。这不是安卓或 Windows GPU 帧率保证，安卓实机画面与音频听感尚未验收。


## EXAM / HADES 与系统技能

已接通当前 0079T1 数据中的 EXAM、HADES、超限喷射和全力推进。长按 F 一秒启动当前机体的技能或推进系统，触屏有对应按钮。地面型苍白骑士暂时只配备 HADES。

EXAM/HADES 保留各机体原始速度、伤害加成、25% 耐久恢复、持续耗血、10% 耐久强制结束及结束硬直；兹达的 15 秒自爆倒计时独立于显示状态和格斗压制。完整接入原版启动音效、Common_System_A 动作、机体变色、中央启动序列、12 帧屏幕滤镜、上下层持续红光和底部计时条。AI 启动时会留出连续蓄力窗口。

`tests/system_revision.gd` 验证系统生命周期、实际 AI 启动与按钮布局；`tests/capture_systems.gd` 生成 EXAM、HADES、超限喷射和全力推进原生截图。Windows 本机画面及逻辑已检查，安卓触屏按钮已接线，但安卓实机演出和音频听感未验收。

### 联网战斗原型

多人房间统一由房主运行战斗和 AI，支持补满 AI 和房主离线移交。中心服务器按视野转发状态。详见 [服务端与网络边界](server/README.md)。

## 0.1.5 输入与补给

手机触控在右半屏空白处按下即可呼出浮动瞄准摇杆。松手后准星随机体平移，保持原来的相对位置。右侧青色「主射」和金色「副射」分别使用主副武器，可同时移动、瞄准和开火。左侧移动摇杆内圈步行，外圈推进。快速连拉只会推进，紧急回避使用摇杆旁的专用按钮。点击小地图打开战术地图。

对局聊天记录显示在左侧单位信息上方。电脑按 Enter 打开和发送消息，按 Esc 收起，按 Z 紧急归投。手机点小地图右侧的「聊天」或「紧急归投」。

手柄使用左摇杆移动、右摇杆瞄准；RT 主攻击、LT 防御、LB 推进（双击紧急回避）、RB 副武器；X 装填、LT+X 副武器装填、Y 切换主武器、B 锁定、R3 冲撞、L3 切换副武器。方向键上启动系统，右切换飞行或变形，左打开积分榜，Menu/Start 打开设置，View/Back 打开战术地图。界面使用方向键或左摇杆导航、A 确认、B 返回；部署时 LB/RB 切换基地，迫击炮地图使用左摇杆移动目标、A 确认。鼠标移动会切回键鼠，拔出手柄会清除其按键状态。

光束枪/喷枪弹匣 30 发、光束霰弹枪 15 发、光束步枪 20 发。普通武器备弹为五轮、迫击炮为三轮；基地补给每五秒恢复备弹上限的五分之一，零头累计，不会超出上限。战斗时隐藏系统鼠标，打开设置、聊天或地图等界面时显示。


## Unit data and runtime resources

`data/units/*.json` contains unit attributes, texture/bone/layer placement, equipment slots, and references to the resources the unit uses. `originalMod` records the original unit once. Global sound events and presentation defaults live in `data/catalog.json`; unit documents only need genuine overrides. Unused import timing, old unlock/refit/action graphs, old weapon declaration tables, and unused runtime-animation copies are not runtime unit data.

Resources are separate JSON files under `data/library/animations`, `motions`, `weapons`, `effects`, `audio`, `presentation`, `skills`, and `abilities`. A `$resource` points to one resource; filenames use readable names and numeric suffixes for distinct configurations; content comparison reuses identical resources without overwriting different configurations. Global audio configuration is not repeated in unit files. Equipment variants after the first use `$variant: 0` plus `overrides`; arrays replace the base array and `$delete: true` removes an inherited field. The loader returns private mutable copies so editing one unit does not modify another.

Use the in-game developer editor to edit and save runtime definitions. Import tools use `readUnit` / `writeUnit` in `tools/unit-resources.mjs`; Godot uses `scripts/core/unit_resources.gd`. Both preserve the separated resource format. Do not directly parse a compact unit document and assume its variants are expanded.

- `node tools/split-unit-resources.mjs`: migrate/repack unit data and verify the roundtrip.
- `node tests/unit_resources.mjs`: compare retained runtime data with HEAD and verify roundtrip/idempotence.
- `node tools/prune-unit-resources.mjs`: check unreachable library JSON files; add `--apply` to remove them after validating all data references.

Exports already include `*.json`, including the resource library. Changes to library resources require a catalog reload or game restart to refresh the resolved cache.

Weapon held/holstered visuals are `$visual` references to `data/library/weapons/<weapon-id>/visuals/`. Each file owns its texture path, default bone, order, offset, rotation, scale and visibility rules. `data/weapon_visuals.json` indexes defaults; a unit only records `overrides` for its different placement or rules. Loading restores the unit material bindings for the renderer. Body geometry remains authored in the unit document.

Loadout slot lists use weapon IDs instead of numeric array offsets. `library.<equipment>.weapon` names its weapon; `default_main` / `default_secondary` list defaults in slot order, and each inner array in `main_options` / `secondary_options` lists the allowed weapons for that slot. Repeated IDs within a variant use `#1`, `#2`, etc. (including empty `none` entries) to distinguish configurations without merging them. Short scalar arrays stay on one line. Both loaders accept legacy numeric indices and expand named references after variant inheritance; gameplay APIs still receive indices.

Procedural propulsion uses `propulsion_effects.gd` and the jet/particle shaders. Legacy Boost sprite layers, their unused texture bindings, and the unused variant-level `exhausts` copies are stripped on import and editor save. Current vehicle nozzle overrides remain in `unit.vehicleController.exhausts`; `Boost_Start` remains a live ignition sprite effect. Resource filenames contain no content fingerprints. Import-only source aliases live in `tools/asset-paths.json`; checksum fields in the import manifest still verify file integrity. Godot-generated caches under `.godot` are managed by the engine.

Movement attributes use `mobility.units = "mod_panel"`. Import converts the original MOD's movement, boost and turn rates to panel points by multiplying by 100. Units tagged `MS` receive 5 extra movement points, 45 extra boost points and 25 extra points for both turn rates once during conversion. RX-78-2 has base values of 70 / 200 / 225. Reopening or reimporting converted panel values preserves manual edits. The importer prefers original INI values and falls back to `sourceStats`. In `mobility_units.gd`, 100 speed points map to 240 world units per second and 100 turn points map to one radian per second. Only the equipped shield and the selected kit affect equipment mobility. Set signed panel points on the kit with `boostSpeedDelta` and `turnSpeedDelta`. Bazooka and cannon kits default to -15 boost and -30 for both turn rates. Other kits default to zero. These modifiers apply once per kit, regardless of secondary weapons. Legacy weapon penalties are ignored.

New test profiles start with 50 hangar slots and one copy of every non-WIP unit. Every eligible formation slot earns 1000 XP for a win or 500 for a loss, including repeated models. Training and draws award no XP. Model-wide level thresholds are 1000, 2000, 4000 and 8000 total XP. Painting unlocks at level 5. Editor play defaults to full mastery for access checks. Match rewards use the stored XP even in the editor.

Weapons share one definition per ID. A weapon reference may include `overrides` for unit-specific muzzle placement, required parts, animation bindings or explicit tuning. Loading merges those overrides into a private copy; changing one unit cannot mutate other users of the weapon.

Weapon packages now live together under `data/library/weapons/<id>/`: `weapon.json` holds combat configuration and `visuals/` holds reusable held/holstered model definitions. Two unmatched attachment definitions live under `_attachments/visuals`. Import/save omit legacy unused fields and unrelated parameter-panel defaults. `parameters` retains only runtime kind plus applicable beam-heat and charge fallbacks. Explosion radii are world distances (`explosionRadius`, `explosionInnerRadius`); `weapon_distances.gd` centralizes legacy conversion and avoids the former double scaling. Sub-nanopixel muzzle rotation residue becomes zero; genuine local coordinates and fractional durations/modifiers retain their precision.

### Shadow and hover runtime budget

Unit shadows retain the animated silhouette in one shared, transparent half-resolution viewport, refreshed at most 30 times per second. The mask uses one quarter of the parent viewport pixel count and is faded only after layer compositing. Captured shadows remain world-anchored between updates; disabled shadows and dedicated servers submit no mask updates. This reduces mask resolution and submission rate, not a measured promise of overall FPS gain.

Boost launch adds 50 panel points to cruise speed. Forced injection adds another 25 points. Ground hover units keep their existing inertia and skip the launch impulse. Original MOD speed differences remain linear: 0.1 source units = 10 panel points = 24 world units/s before equipment and terrain modifiers. This is not a claim of exact Rusted Warfare engine physics parity.

### HQ strength and contribution scoring

HQ durability uses the map-authored value, falling back to 50000 times the larger team size per base. Independently, all HQs together account for 50% of initial team strength, divided equally by HQ count. Effective damage deducts half of each HQ's share in proportion to lost HP. Destruction deducts the remaining half once. Fractional losses accumulate across both stages. Existing HQ 50% damage reduction and unit-loss strength costs remain in effect. Losing every HQ sets remaining strength to zero and ends the battle.

Damage scoring is cumulative per actor and per enemy HQ: each full 1% of maximum HQ health awards 100 points. At destruction, every contributor with at least 10% earns an additional 2000 points, including the final attacker when eligible. Only effective damage counts, with overkill capped at remaining health. Contribution, fractional-loss and payout ledgers travel with authority recovery snapshots; the final destruction bonuses are awarded before match results are saved.
