# [M]河岸都市

在 Tiled 打开 `PVP_RIVER_DAY.tmx`。地图为 159 × 99 格，原图每格 32 像素，游戏内每格 80 世界单位。房间使用地图 ID `PVP_RIVER_DAY`。地图属性中的 `weather`、`timeOfDay` 和 `lightAngle` 控制天气、时段与投影方向。

## 编辑

- `Ground`、`Landscaping`、`Roads`、`Quay` 分别为地面、绿化、道路和码头。道路由 UC 09 白天图集组合。复制路口时使用 3 × 3 格，直路为 3 × 1 格或 1 × 3 格。
- `Water` 决定水域。`Ground 2` 和 `Deck` 覆盖的单元格恢复为陆地。改动桥梁时同时移动桥面和 `Bridges` 护栏。护栏和 `Props` 不改变水域。
- `Rail.tsx` 为 Gemini 生成、按 UC 09 车道线对齐的过河图集。上方 29 × 11 格为中岛和引桥，下方 29 × 5 格为直桥。桥面占中间三行，岛面在 `Ground 2`，两侧桥墩和护栏在 `Bridges`。
- 每种建筑配一张同尺寸的 `原名-ruin.png`。本版 11 张废墟按原建筑图集由 Gemini 绘制，烘焙时检查文件与尺寸。
- `Buildings` 中的建筑使用图块对象，锚点在左下角，旋转为零。每个对象有独立碰撞、耐久和废墟替换。保留对象 ID 可保持建筑编号稳定。楼群以一组相邻建筑为单元。
- `West HQ` 和 `East HQ` 放置 A、B、C 和 X、Y、Z，B 和 Y 为默认出生位置。`Objectives` 中 1、2 在北侧，4、5 在南侧，3 位于中桥平台。

## 重新烘焙

在项目根目录使用 Godot 4 .NET 和 Tiled，确保 tmxrasterizer 与 tiled 位于同一目录。先保存 TMX，然后运行以下命令。替换本机的可执行文件路径即可。

```powershell
& "F:/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64.exe" --headless --path . --script res://tools/bake_river_day.gd -- E:/TiledEditor/tiled.exe
```

烘焙器用 Tiled 渲染瓦片层并单独读取对象层，生成 `assets/maps/PVP_RIVER_DAY/terrain-*.webp` 和 `data/maps/PVP_RIVER_DAY.json`。Godot 导入变更后的贴图后，可用 `--script res://tests/river_day_revision.gd` 检查房间选图、水域、据点、寻路和建筑破坏。改动桥位或河道时同步调整测试中的预期坐标，改变尺寸时同步更新地图目录。

当前地图的 weather 为 clear,fog,rain,snow。每局开始时从逗号分隔的选项中等概率选一种天气，联机各端使用相同对局种子。只填写一个选项可固定天气。

## 地图时间

每局随机决定开始时刻，每 1200 秒循环一昼夜。在 Tiled 的地图自定义属性里设置以下参数，保存后重新烘焙。

| 属性 | 类型 | 规则 |
| --- | --- | --- |
| `timeMode` | 字符串 | `fixed` 固定时刻（默认），`cycle` 循环流动 |
| `timeOfDay` | 字符串 | 开始时刻，`random` 按对局种子随机选取一天中的一分钟。支持 24 小时制如 `17:30`，也可用 `dawn`（06:00）、`day`（默认 12:00）、`dusk`（18:00）、`night`（00:00） |
| `dayLengthSeconds` | 浮点数 | 流动模式下完整一天对应的对局秒数，默认 600，最小 1 |

对局计时暂停时，地图时间也暂停。黎明在 04:00 至 08:00 渐变，黄昏在 16:00 至 20:00 渐变。开场情报显示开始时段。时段滤镜只作用于战场画面，保留原有天气、水下效果和 `lightAngle` 投影方向，不改变 HUD、视野范围或命中判定。宇宙地图忽略昼夜设置。
