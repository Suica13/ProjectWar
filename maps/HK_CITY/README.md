# 新都市 · 香港

游戏内修改从[地图编辑器](../../scenes/map_editor/README.md)的「新建」开始。编辑器只保存本地草稿。三张正式地图共用 [HK_CITY.tmx](HK_CITY.tmx) 和 gameplay.json。新都市沿用 NEWCITY_01。新都市[圣诞夜] 使用 HK_XMAS，固定夜晚降雪。新都市[新年] 使用 HK_NEWYEAR，固定晴夜，路灯、支持新年的建筑附带红灯笼和金色灯串。

## 调整发布版

用 Tiled 打开 HK_CITY.tmx。源图为 240×150 格，单格 10 px，1 px 等于 4 世界单位。Terrain 铺满底层，Roads 覆盖地面。Decorations 的点表示 459 个可移动的街灯和交通信号、77 块招牌。Buildings、Gameplay 的对象名对应 gameplay.json 的建筑、基地和据点 ID。移动原有对象时保留名称，树木按原顺序读取。增加或删除实体建筑要同步维护 gameplay.json 的 sprites 和 obstacles。地面层使用未压缩 CSV。

从项目根目录依次运行以下命令。godot 指本项目使用的 Godot .NET 可执行文件。

```
python tools/convert_hk.py
godot --headless --path . --script res://tools/bake_hk.gd
python tools/audit_tilemaps.py
```

第一步生成三版地图与默认地图副本，并更新地图列表中对应的条目。第二步把共用地形烘焙成四块，灯光、节庆和建筑独立绘制。更改 PNG 后等 Godot 导入完成，再运行以下测试。

```
godot --path . --resolution 1600x900 --audio-driver Dummy --script res://tests/map_editor_hk.gd
```

原 MOD 的一次性提取选项 --extract 仅供首次迁移。已有本地 TMX 时禁止重复提取，以免覆盖编辑结果。圣诞树位置和楼型节日许可在 tools/convert_hk.py 中维护。三版均在南北两侧各设一座己方基地。保留西侧 A、C 和东侧 X、Z 的对象 ID。A 和 X 为默认出生点。选图后确定节日，不依赖客户端本地日期。

## 窗灯和店招

七种楼型沿用原图的玻璃色差和门头字形，夜间自动点亮部分窗格。同一位置的亮窗分布固定。可在建筑制作器里关闭「夜间窗灯」。

地图编辑器中选择「街景与灯光」下的六款招牌，放在外墙边。点选后可以改灯色、照射半径、亮度和节日条件。招牌使用原图集左右两侧对应的像素，位置以招牌中心为准。中心距外墙不超过 32 世界单位且在楼层高度内时，自动按左右墙面匹配方向，楼体损毁时招牌一起消失。移到空地则作为独立装饰物。移动楼体后要重新摆放招牌。招牌不产生碰撞。

正式地图在 Tiled 的 Decorations 对象层添加点，名称用 sign_violet、sign_rose、sign_red、sign_blue、sign_gold 或 sign_pink。位置换算仍为 4 倍。1、2、7 号楼的左右外墙各内缩 5 个原图像素。新增点后运行转换脚本，无需重新烘焙地面。

## 街景性能

街景按 800×800 世界单位分块。灯芯和光晕共用一张渐变纹理，夜间层用加法混合，静态灯不参与实时光照计算。建筑被破坏时只重绘关联街区和自定义常亮、警示层。交通信号换相时单独更新。

用相同分辨率在非 headless 模式运行下列命令。它会依次显示、隐藏、再显示圣诞夜街景，沿同一路线移动镜头。该测试不生成作战单位。

```
godot --path . --resolution 1600x900 --disable-vsync --audio-driver Dummy --script res://tests/hk_street_perf.gd
```
