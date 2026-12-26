# 废弃都市 · PVP_NY_1

用 Tiled 打开同目录的 `PVP_NY_1.tmx`。当前地图为 160×100 格，图块为 32×32 像素，战斗坐标每格 80×80（地图 12800×8000）。两条斜向水道在南侧汇入海湾。两座桥沿第 74 格横向道路连接中央半岛与两岸，南端滨水路绕半岛弧形岸线闭合。当前街区有 217 栋可破坏建筑。原始建筑、地表、装饰、道路、河岸和绿化六组图集由 Gemini 生成，已按网格拆分并处理品红底。西岸保留 A、C，东岸保留 Z、X。六个据点分布在两侧桥头、北部两处路口、中央和南端半岛。

## 岸线与可复用素材

南端岸线先按连续曲线采样驳岸和沿河道路，再切为 32×32 图块并去重。waterfront 图集的 2,962 格包含道路与岸边，只有部分图块标为水域。改大弯时可先试 [半岛生成器与拼接规范](../制作规范.md)，小范围修补尽量成段拾取。建筑库中的 `PVP_NY_1_ruin.png` 是单独废墟，不可用作 Buildings 中的完整建筑。烘焙命令末尾加 `--check` 可校验尺寸、图层和建筑破坏图，不写入关卡。

## 在另一张地图里复用

在 Tiled 里打开 [PVP_NY_1.tmx](PVP_NY_1.tmx)，或从 [tilesets](tilesets/) 加载所需的外部 TSX。跨项目使用时复制整个 `tilesets` 目录即可，里面所有图像引用都是相对路径。格位和笔刷查 [PVP_NY_1_stamps.tsv](tilesets/PVP_NY_1_stamps.tsv)。同一项目内直接引用即可，无需为每张地图复制。

| Tiled 图集名和 TSX 主名 | 内容 | 本图 firstgid |
| --- | --- | --- |
| [PVP_NY_1_terrain](tilesets/PVP_NY_1_terrain.tsx) | 基础地表、草地笔刷、小装饰 | 1 |
| [PVP_NY_1_roads](tilesets/PVP_NY_1_roads.tsx) | 路网、桥面 | 57 |
| [PVP_NY_1_canal](tilesets/PVP_NY_1_canal.tsx) | 旧式合图，保留水面、岸线和透明桥栏的相对格序 | 313 |
| [PVP_NY_1_structures](tilesets/PVP_NY_1_structures.tsx) | 19 组建筑和 1 个独立废墟 | 697 |
| [PVP_NY_1_waterfront](tilesets/PVP_NY_1_waterfront.tsx) | 弧形滨水道路、河岸 | 717 |

### 新地图推荐的分层素材

直接打开 [跨河样图](tilesets/PVP_NY_1_crossing.tmx) 拾取印章。与旧 canal 图集分开，按以下顺序叠放。原图 firstgid 保持不变。

| 图层 | 独立 TSX | 用法 |
| --- | --- | --- |
| Water | [water](tilesets/PVP_NY_1_water.tsx) | 3 枚 4×4 格水纹，四边匹配，整层保留桥下水域 |
| Roads | [roads](tilesets/PVP_NY_1_roads.tsx) | 铺到岸边，过水处留空 |
| Shore | [shore](tilesets/PVP_NY_1_shore.tsx) | 16 枚单格透明岸饰。直岸画在陆侧最后一格，水依次朝北东南西。凸角按陆地角、凹角和斜岸按水面角，均从东北顺时针。桥头让开 2 格通道 |
| Deck | [deck](tilesets/PVP_NY_1_deck.tsx) | 横、纵两枚 4×4 印章，通行带 2 格。仅非透明的中央两行或两列覆盖水域判定 |
| Bridges | [bridges](tilesets/PVP_NY_1_bridges.tsx) | 第一排左、中、右，第二排上、中、下。只叠装饰，不改水域。长桥重复中跨 |

桥面、桥栏印章中的全透明小格在刷通行层时要跳过。独立样图中 Deck 只引用 2 格宽的实体带。岸饰不提供整格地材。要重新提取，执行 `godot --headless --path . --script res://tools/ny_layers.gd -- --write`，再运行 `python tools/ny_tilesets.py --write`。不传写入参数即可核验。游戏在加载时按可阻挡物件的透明轮廓缓存描边，完整建筑和损毁图都不需要画额外黑边。建筑损毁后不再显示描边。

例如 `PVP_NY_1_tower.png` 配 `PVP_NY_1_tower-ruin.png`。独立的 `PVP_NY_1_ruin.png` 仅作装饰。夜间窗灯、故障灯及损毁断电由游戏内 `ny_facade.gd` 绘制，Tiled 素材包只携带静态图和图集元数据。

**维护方式**　旧地图和本地草稿继续使用原路径。修改地块时编辑此目录下原始 city、roads、canal、waterfront 的 PNG 和 TSX。建筑原图位于 `assets/maps/PVP_NY_1`，锚点和阴影配置来自 `structures.tsx`。修改后在项目根目录运行 `python tools/ny_tilesets.py --write` 同步复用包，再执行 `python tools/ny_tilesets.py` 校验。不要手改生成的 tilesets 文件。地图摆放直接编辑主 TMX。

## 在 Tiled 里编辑

在地图自定义属性中设置浮点数 `lightAngle`，再重新烘焙。角度沿光线投射方向计量，正上方为 0°，顺时针为正。默认 −10° 表示阴影朝上略偏左。战场中的机体和建筑共用这个方向，建筑图块的 `shadowLength` 只控制长度。

| 图层 | 操作 |
| --- | --- |
| Ground | 使用 terrain 图集前两行铺设底材。地面应覆盖全图。 |
| Greenbelts | 选择 terrain 的 Grass • pavement 地形集，用地形笔刷绘制草坪边缘。地形笔刷覆盖全部 16 种顶点组合。第 3、4 行保留基础草坪和内外角，第 7 行前四格依次为右侧草、下侧草、西北与东南对角草、东北与西南对角草。后四格为低对比度草坪变体，与第 3 行第 1 格共用边缘，可在地形笔刷中混铺。草地与地砖间的窄土带和草叶已画在过渡块内。 |
| Roads | 现有路网使用 waterfront 图集，沿河道路按岸线转向。增补常规路段可用 roads 的 16×16 格图集。框选 4×4 格为一个完整路段，按出口拼接直路、弯道、丁字口和十字口。 |
| Water | waterfront 图集提供弧形与斜向河岸，可从地图取样复制。canal 提供水面和基础河岸，按 4×4 格选取。按 4×4 格模块计算，第 1 排有直岸和内外角，第 2 排有斜岸和台阶。第 5 排的前 3 个模块是外角的其余方向，第 5 排末尾和第 6 排前两个是内角的其余方向，第 6 排最后两个模块为反向直岸。优先选对应方向，避免水纹也随旋转改变。仅此图层内标为 Water 的图块计入水域。 |
| Ground 2 | 在完整的 Water 层上铺桥面。使用 roads 左上角横向直路的中间两排（4×2 格），对应桥梁模块的中间两排。延长桥面时重复这组普通路面。 |
| Bridges | 在 Ground 2 上叠放 canal 第 3 行的透明桥体。由左至右使用第 2、1、3 个 4×4 模块，分别为左桥头、中段、右桥头。加长时只重复中段。该层保留桥面通行判定。 |
| Props | 使用 terrain 第 5、6 行放置树冠、集装箱、车辆等无碰撞装饰。 |
| Buildings | 使用插入图块对象工具从 structures 选择建筑。保持左下锚点与零旋转。每个对象对应一栋原始耐久 20000 的可破坏建筑，碰撞矩形每侧向内缩 10 世界单位。可在建筑图块上设置 shadowLength（源图像素，默认 12）调整战场投影，楼房摧毁后取消黑边和高楼长投影，保留随光向变化的低矮残墙投影。游戏通过 `ny_rubble.gd` 在破口和楼脚叠加积灰、碎石，碎石没有碰撞。 |
| West HQ / East HQ | 保留 A、C 和 X、Z 四个基地。默认出生点为 A 和 X，四座机枪塔随基地自动放置。 |
| Objectives | 移动 1–6 号据点，烘焙时自动添加据点底座和灯光。 |

桥下保留连续的河岸和水纹。编辑时可以单独隐藏 Bridges 检查标线，再隐藏 Ground 2 检查底层。本图两座桥左上角的格坐标分别为 (28, 72) 和 (108, 72)，每座桥使用左桥头、四段中段和右桥头。建筑已移除统一外框地基。投影仅在战场中绘制，Tiled 编辑视图不显示投影。

保持图层名称和顺序。导出会处理所有图层，编辑器中暂时隐藏不会删除游戏内容。迁移地图时保留 TMX 和 tilesets 的相对位置。

## 更新战斗数据

在 Godot 项目根目录运行以下 PowerShell 命令。第一条使用 Tiled 自身解析 TMX 和外部 TSX，写入地图 JSON 和无损 WebP 地形分块。

```powershell
$godot = 'F:/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe'
& $godot --headless --path . --script res://tools/bake_ny.gd -- E:/TiledEditor/tiled.exe
& $godot --headless --path . --import
& $godot --headless --path . --script res://tests/twin_bridges_revision.gd
& $godot --headless --path . --script res://tests/twin_bridges_seams.gd
```

如调整地图总尺寸，还要同步更新 `data/maps/catalog.json` 和测试采样坐标。当前战斗默认地图不变，可从本地房间地图列表选择「[M]废弃都市」。

## 天气

开场镜头从左向右横移。浮点属性 `overviewY` 表示镜头中心距地图顶部的比例，默认为 0.5，废弃都市使用 0.72 以经过两座桥。

在 Tiled 地图属性里填写字符串 `weather` 和浮点数 `weatherIntensity`，保存后按上文重新烘焙。废弃都市的天气强度为 0.85。强度范围 0～1，0 关闭效果。支持 clear（晴）、rain（雨）、snow（雪）、fog（雾）、dust（沙尘）。旧图不配置时为晴天。

雨雪使用战场视口的动态着色器，独立于 HUD。雨滴落点根据水域遮罩选择水花或涟漪，桥面按陆地处理。关闭粒子会保留色调，潜水时切换为水下滤镜和环境音。宇宙地图不启用这些天气。天气不影响战斗判定。

雾天由远处的雾层、中层雾带和近处的薄雾组成。雪天在屋顶、人行道和路沿显示积雪，水域保持开放。关闭粒子只会隐藏飘雪，地面积雪仍保留。

当前地图的 weather 为 clear,fog,rain,snow。每局开始时从逗号分隔的选项中等概率选一种天气，联机各端使用相同对局种子。只填写一个选项可固定天气。

## 地图时间

每局随机决定开始时刻，每 1200 秒循环一昼夜。在 Tiled 的地图自定义属性里设置以下参数，保存后重新烘焙。

| 属性 | 类型 | 规则 |
| --- | --- | --- |
| `timeMode` | 字符串 | `fixed` 固定时刻（默认），`cycle` 循环流动 |
| `timeOfDay` | 字符串 | 开始时刻，`random` 按对局种子随机选取一天中的一分钟。支持 24 小时制如 `17:30`，也可用 `dawn`（06:00）、`day`（默认 12:00）、`dusk`（18:00）、`night`（00:00） |
| `dayLengthSeconds` | 浮点数 | 流动模式下完整一天对应的对局秒数，默认 600，最小 1 |

对局计时暂停时，地图时间也暂停。黎明在 04:00 至 08:00 渐变，黄昏在 16:00 至 20:00 渐变。开场情报显示开始时段。时段滤镜只作用于战场画面，保留原有天气、水下效果和 `lightAngle` 投影方向，不改变 HUD、视野范围或命中判定。宇宙地图忽略昼夜设置。
