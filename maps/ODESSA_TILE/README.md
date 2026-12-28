# 敖德萨矿山基地 · ODESSA_TILE

房间选择「[M]敖德萨矿山基地 [Tilemap]」。原有的 ODESSA_01 仍保留 [3D WIP] 和原来的可见范围。战场 12800 × 8000，18 对 18。Tiled 源图为 160 × 100 格，32 像素对应 80 战斗单位。

## 读图

- 普通地面高程为 0、10、20、30，相邻格高差最多 10。环绕矿坑的四段山脉高 60 和 80，借助游戏的陡坡判定阻挡步行和地面寻路。东西桥以及南北两侧的自然缺口仍能通行。
- 高山与建筑地基、据点场坪至少隔开一格，斜角也计入。山脚碎石和阴影离这些场地至少 16 个原图像素。东桥北侧的固定机库略微缩小并向西北移，南侧装载机也向西北移，地基随设施一起调整。对照预览可直接定位到「东桥机库」和「南侧矿场」。
- 北侧山口有四段隔墙，南侧有三段，每段长四格、耐久 40000。每段可单独摧毁。墙体坍塌后，原位只保留地面和散落碎块，步行和 AI 均能通过。两处隔墙与基地前的守备墙独立。
- 四座钢桥都有两格宽的连续桥面。东西两桥各长 15 格，南北两桥各长 9 格。桥和下方车辙仍共用一层通行空间。未开放地下通道。
- 保留旧图的四座基地、六个据点、出生锚点和 94 栋可破坏建筑的中心。南北大仓库耐久 50000，其余厂房 20000。窄巷使用短版厂房。中央矿坑与桥头等处的岩壁和碰撞边界已退至地基外。
- 完整建筑与废墟共用画布，固定设施属于地表装饰。混凝土向外多铺至少 14 像素。四座基地与八段防御墙由 Godot 生成，Tiled 中预留地基。游戏内据点模型加载在场坪中心。
- 交付包中的「对照预览.html」可离线打开，左右对照原图、查看高程和碰撞。定位到北墙或南墙后，点击任一墙段即可预览破口，点击废墟可恢复。对照图仅供预览，游戏无需加载旧版地图。

## 编辑

用 Tiled 打开同目录 ODESSA_TILE.tmx，保留相对路径。图集索引见 assets/ODESSA_TILE_layout.tsv。

| 图层 | 用途 |
| --- | --- |
| Ground、Minerals、Oxide、Dust、Shade | 干土、矿岩和地形明暗 |
| Hills、Summits、UpperBench | 三层递进高程，分别使用 Cut bank、Bench、High terrace 角标。高层必须落在完整的低层内 |
| Caprock、RockCuts、Cliffs | 大块山体、狭长岩脊与实际阻挡。调整时同步维护图形和矩形碰撞 |
| Ridge、Foothills | 高山与坡脚。Ridge 有图块的格子决定高山范围，周边光影由 Foothills 铺设。弧线和宽度在 rebuild/ridge.py 的 ARCS 配置 |
| WallBed、Buildings | 独立隔墙基座与七段墙体。保留 wall-N 和 wall-S 开头的名称、贴图尺寸和碰撞框。烘焙时仅靠山的一端回收一源像素，防止拆墙后清除相邻山格的寻路阻挡。调整布局时同步修改 rebuild/ridge.py 的 WALLS 和验证用坐标 |
| Roads | 矿区土路和车辙 |
| Foundations、Aprons、HQMarkings | 混凝土底板、据点环、基地标线。同一片地基覆盖的所有地块必须同高，按完整格保留平地，再从外沿起坡 |
| Abutments、Deck、Bridges | 桥座、桥面、护栏。桥跨参数在 rebuild/steel.py 的 BRIDGES |
| Props、Buildings | 装饰物与可损毁建筑。保持图块对象的左下锚点、原尺寸和零旋转 |
| West HQ、East HQ、Objectives、BridgeCenters | 游戏锚点与桥梁定位，默认隐藏 |

## 从已保存的 TMX 烘焙

安装 Tiled、Python 3、NumPy 和 Pillow。从地图源目录运行以下命令，最后一个路径换成单独的暂存目录。

```powershell
python -B rebuild/bake.py E:/TiledEditor/tmxrasterizer.exe E:/map-staging --baseline
```

脚本读取已保存的 TMX，导出 data/maps/ODESSA_TILE.json 和 assets/maps/ODESSA_TILE 下的 20 张带两像素边缘的无损 WebP、建筑状态图与预览图。复制这两部分到项目同名位置并由 Godot 导入。脚本不写房间列表。若有意调整原始点位或数量，可去掉 --baseline。图块边缘、坐标、地基高程、岩壁重叠、桥面和碰撞仍会检查。

从零重建只在副本上运行 `python -B rebuild/build.py --rebuild`。此命令会重写 TMX 和图集，手工修改会丢失。rebuild/survey.json 是随附的原始高程与物件测绘结果，常规重建无需 3D 模型。rebuild/survey.py 供保有原始 OBJ 和 Tester 数据的开发环境重新测绘。

安装到项目后可通过 Godot 的 --headless --path 项目目录 --script 指向 rebuild/verify.gd 的绝对路径，检查选图、移动、建筑破坏和本地战斗。测试使用独立用户存档名。
