# [M]碎星战线

用 Tiled 打开 `ORBITAL_FRONT_3BASE.tmx`。保留旧地图 ID 以兼容已保存的房间选项。地图为 120 × 80 格，单格 32 px，3840 × 2560 像素覆盖 19200 × 12800 世界单位。每方 18 个席位、两艘固定基地舰，共五个中立据点。

## 图层与坐标

- `Deep space` 只使用 `Sky.tsx` 的 `NightSkyWide.png`，蓝黑底配稀疏星点。文件缺失时烘焙器用固定种子重建，烘焙后分为六块。缓慢闪烁的星点由运行时单独绘制。
- `Orbit` 中的物件来自 `Objects.tsx` 和 `Fleet.tsx`。中心锚点，位置和显示尺寸以 Tiled 像素为单位，角度以度为单位。斜向断开的殖民卫星外壁与远景碎片可飞越。
- 可破坏掩体需有唯一且稳定的对象名，同时配置 `hitWidth` 与 `hitHeight`，数值为世界单位，碰撞矩形与世界坐标轴平行。萨拉米斯和姆塞的残骸沿用原单位 Dead_1 的熄灯舰体和固定炮塔。
- `Bases` 放置 `ColumbusClass` 和 `PapuaClass` 各两艘。每方用整数属性 `number` 区分上路 1 和下路 2，西侧 A、B 向右出击，东侧 Z、Y 向左出击。保留舰名和碰撞尺寸属性。舰体显示尺寸按原图像素 × 舰体倍率 3 × 游戏缩放 2.6 换算，再除以 5 得到 Tiled 像素。炮塔和炮口坐标沿用 INI 的 1.25 倍基准，按 2.6 × 3 ÷ 1.25 换算。基地也使用贴图轮廓碰撞，双方共享相同的出击距离与补给半径。游戏加载时由 `scripts/maps/carrier_defense.gd` 读取单位挂点，为每舰安装四座对空炮。各炮独立索敌，与通用基地共用单发 800 实弹伤害、25 DP 和 0.15 秒射击间隔。基地舰被击破时换用同名 -wreck.png 并停止开火。
- `Points` 的五个点依次命名为 1 到 5。烘焙器从对象中心生成部署及占领坐标。上路为 1、2 号点，下路为 4、5 号点。中央缺口的 3 号点用 `flankDetour` 允许每三名 AI 中的一名多绕行至 1900 世界单位，其余沿用 700 的上限。移动时用 `tests/orbital_approach_revision.gd` 检查 AI 的首选目标、实际占领和出击航线。

## 掩体与远景

- 残舰也按原图像素 × 3 × 2.6 ÷ 5 设置 Tiled 显示尺寸。萨拉米斯与姆塞的残骸以 `-wreck.png` 结尾。烘焙器从不透明区域提取简化的多边形，分离断开的舰体，忽略小碎屑，写入障碍物的 `shipHull`。旋转、尺寸或贴图变化后需要重新烘焙。矩形仍用于粗筛。
- 实体掩体在战场中有细黑描边，击毁后同时清除碰撞和描边。地形图集里的岩块和结构件以较低的像素密度采样。
- `scripts/maps/orbital_drift.gd` 在客户端绘制微光星点与可推开的漂浮物。它们不占用碰撞层、导航格或战斗同步数据。
- `scripts/components/ship_loss.gd` 按原 MOD 的 0.2 秒间隔触发殉爆。基地和残骸分别在 9 和 6 次小爆炸后触发宇宙爆炸。单位沿用死亡时钟。

## 重新烘焙

在项目根目录运行以下命令。烘焙器会用 Tiled 与同目录的 tmxrasterizer 生成地图 JSON 与背景分块，直接修改生成的 JSON 会在下次烘焙时丢失。

```powershell
& "F:/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64.exe" --headless --path . --script res://tools/bake_orbit.gd -- E:/TiledEditor/tiled.exe
```

在 Godot 导入新贴图后，分别用 `--script res://tests/building_variants_revision.gd` 和 `--script res://tests/carrier_defense_revision.gd` 检查贴图、基地防御与通往据点的路线。用 `tests/ship_loss_revision.gd` 验证残舰碰撞和殉爆，用 `tests/orbital_drift_revision.gd` 验证漂浮物与描边。星点明暗变化的测试需图形后端。
