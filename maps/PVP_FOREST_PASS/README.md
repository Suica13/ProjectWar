# [M]森林战线

房间沿用 PVP_FOREST_PASS。主文件为 PVP_FOREST_PASS.tmx，168 × 96 格，32 px 对应 80 世界单位。assets 内为场景图集和对象，sources 内保留道路及河岸采样条带。KIT.txt 记录格序和洞口朝向。landmarks.json 记录试拼阶段锚点，游戏内点位以 TMX 为准。

West HQ 与 East HQ 各有南北两座独立要塞，运行时加载基地、炮塔和据点图，不在底图重复绘制。保留七处占领点、两条河和十座桥。林地掩码取 Forest 覆盖率，山地掩码及高程直接来自 Hills 和 Summits 的四角地形。Water 的 Water 类型格减去 Deck 作为水面判定。本图为连续缓坡，当前不显示隧道。

## 坡地和据点

用 PVP_FOREST_PASS_slopes 的土坡笔刷在 Hills 层画连续草坡，再在坡顶内部用岩坡笔刷画 Summits。每级抬升 10，保留至少一格完整下层台面作为过渡。上坡不使用山峰对象。TrackWear 用透明碎石叠层给土路增加车辙磨损。Portals 和 BackPortals 两个对象层已隐藏，留存六个洞口的原始位置、缩放和朝向供后续复用，不参与地形烘焙或碰撞。

Objectives 的点放在场坪几何中心，1、2、6、7 使用 Aprons 层 8 × 8 场坪，3、5 使用该层的 4 × 4 场坪。4 号使用道路上方 ControlApron 层的 4 × 4 场坪。中心按格线交点计算。烘焙会检查整个场坪印章、各层坡缘拼接、最大相邻高差及所有基地、据点和桥之间的平地连通性。

基地各分区与南北野战仓库使用 PVP_FOREST_PASS_bays 的独立划线印章。中路两组双仓库放在 Foundations 层的混凝土地基上。地基随地形烘焙，摧毁建筑后仍会保留。具体定位见 KIT.txt。

Buildings 层有 68 个独立对象，其中 24 段围墙，耐久以 walls 图集定义为准。TSX 的碰撞框、完好图及 destroyedFile 对应的废墟图一起烘焙，主地形排除整层建筑。不要把其他图层中的物体重复绑定到建筑。

在项目根目录运行 `python tools/bake_forest_pass.py E:/TiledEditor/tmxrasterizer.exe`，需要 Tiled 和 Pillow。再运行 `python tools/audit_tilemaps.py`。导入资源后可以用 Godot 运行 `--headless --script res://tests/medium_maps_revision.gd` 检查选图、双方各两座基地、出击、路线、围墙与胜负逻辑。
