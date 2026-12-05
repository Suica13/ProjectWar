# UI 分辨率与分页管理

主菜单与战斗共用 `scripts/ui/ui_layout.gd`。窗口参考分辨率为 **1920×1080 / 16:9**，使用 Godot `canvas_items`、`expand` 和 1.5 倍 UI 密度。现有控件的逻辑坐标保持兼容：1280×720 逻辑单位对应 1920×1080 参考像素。文字与 Canvas 控件按实际分辨率绘制，不把整个 UI 渲染到低分辨率纹理后拉伸。

更宽的屏幕扩展横向空间，4:3 等屏幕扩展纵向空间，不非等比拉伸。Android 保持横屏，主菜单与战斗共用安全区边距换算；真实刘海、系统导航条仍需设备验收。原始预览 SubViewport 与战场分辨率策略独立。

## 分页

- `scenes/main_menu/pages/lobby`：大厅、创建对战、连接服务器、房间列表、共用房间。
- `scenes/main_menu/pages/base`：设施、编组、客制化、宿舍、仓库。
- `scenes/main_menu/pages/catalog`：单位图鉴、武器总览。
- `scenes/battle/pages`：HUD、部署、战术地图。
- `scenes/shared`：设置及共用组件。

`menu_page_registry.gd` 集中持有 PackedScene。常规分页首次打开后保留原节点，切换时隐藏并停用处理，不重新挂载整棵节点树。客制化以槽位与装备配置判断缓存有效性，武器页以单位 ID 判断；编组变化会刷新卡片。联网房间与连接页按当前连接状态重新进入。进入战斗时暂停菜单处理。

单位列表复用已经建立的卡片，首次创建按每帧约 3ms 预算分批完成（单张卡片的资源载入可能超出预算）。隐藏分页暂停构建，重新进入继续。筛选取消旧待建队列，保持新的列表顺序。首次模型读取不是后台线程加载；不能把缓存切页耗时当作冷启动或手机实测性能。

## 验证与构建目录

`tests/ui_resolution.gd` 覆盖十种窗口尺寸和所有菜单分页，并检查战斗 HUD、部署、触控区域和缓存生命周期。`tests/capture_responsive.gd` 提供 2400×1080 实际渲染截图。

中间导出工程、导出配置与测试包统一放 `Tester/`，该目录通过 `.gdignore` 排除 Godot 扫描，并由 Git 忽略。正式发布包仍放 `build/`；已有 Android 签名凭据位置保持不变，以免改变 APK 身份。

- 测试客户端：`python tools/build_clients.py --test`
- 测试服务端：`powershell -File tools/build_windows_server.ps1 -TestBuild`
- 正式发布：使用上述脚本但不加测试参数。

## 在 Godot 编辑器中修改 UI

场景是布局的来源。不要再通过 `battle_screen._layout()` 修改血条、武器槽的位置；该函数仅处理设备安全区和触控输入区域。

1. 打开 `scenes/main_menu/menu.tscn`，选择根节点 Menu，在 Inspector 的 **Editor Page** 切换分页预览。**Editor Canvas Size** 默认 1280×720，对应现有 1.5 倍密度下的 1920×1080。预览不会连接服务器、初始化战斗或改写存档。
2. 修改分页本体时，打开 `scenes/main_menu/pages` 下对应 `.tscn`。每页已有 1100×580 的独立设计矩形和共享 Theme；放入主菜单后尺寸仍由父容器分配。
3. 战斗 HUD 打开 `scenes/battle/pages/battle_hud.tscn`。底部各组通过水平居中、底部锚点定位，可直接修改 Layout 的 Offset 和尺寸。子控件受 Container 管理时，改最小尺寸、伸缩比例、间距；不要用拖动坐标对抗容器布局。
4. 武器槽共用 `scenes/battle/components/weapon_card.tscn`；修改一次会应用到主武器和副武器。`Card/Top/Icon` 是图标、`ID` 是武器名称、`Card/Ammo` 是弹药文本。`HeatFill` 为运行时更新的热量层。
5. 设置页直接编辑 `scenes/shared/settings.tscn`。行列、开关区、说明滚动区和页脚均为真实节点。十格音量条在 `scenes/shared/volume_steps.tscn`，`Setting` 指定音量类别。
6. 全局颜色、字体与按钮样式编辑 `assets/ui/themes/project_war.tres`；编组卡、费用标签、阵营面板等使用命名 Theme Type Variation。单个控件可用 Theme Overrides 覆盖。
7. 血条支持编辑器绘制，选中 HP / DP 可以直接调 **Fill Color / Outline Color**。单位预览显示编辑器专用占位，可在 **Editor Portrait** 指定参考贴图；运行时依然使用实际机体模型。

主菜单预览中的分页是未保存的只读组合预览。实际结构修改应在对应分页场景中完成，类似打开嵌套 Prefab 编辑。运行时列表、房间成员、武器属性和结算数据仍由数据填充；数据数量不固定的部分不保存玩家快照到场景。编辑器中不需要启动游戏来调整其父容器。

`tests/editor_layout_revision.gd` 验证未运行场景已有布局与组件，并验证手工修改的 HUD 偏移不会被运行时代码覆盖。测试与截图均放在 `Tester/`。

### 其他可复用组件

- `scenes/main_menu/components/equipment_card.tscn`：客制化武器、技能和替换项卡片。
- `scenes/shared/stat_card.tscn`：属性标题与数值卡片。
- `scenes/main_menu/components/navigation_button.tscn`：侧边分页按钮。
- `scenes/battle/components/battle_chat.tscn`：战斗聊天面板；开关按钮在 HUD 场景中。
- `scenes/battle/pages/result.tscn`：胜负 CUTIN 与结算面板，编辑时默认显示结算面板；在场景树切换 Cutin/Panel 的可见性来编辑演出层。
- `scenes/battle/components/result_row.tscn`：结算列表中的玩家行。

这些组件的静态节点不会在 `_ready()` 中被重建。结算时只填充队伍数据和玩家行，动画只修改透明度与显示状态。

### 手机战斗操作与击杀信息

- `scenes/battle/components/mobile_controls.tscn` 独立管理手机触控布局，电脑 HUD 不使用此组件。圆形按键和摇杆的尺寸、位置、文字均可在编辑器中预览修改。
- `move`、`aim` 的节点半径就是摇杆行程。按下位置成为浮动中心；行程达到 72% 进入推进/射击阶段，退回 64% 以下退出，避免边界抖动。松手立即解除输入。
- 主武器卡片点击循环主武器，副武器卡片点击循环副武器；右侧独立副武器按钮控制发射。`Skills` 位于推进器槽上方，仅显示当前可用的变形、飞行、系统按钮。
- `kill_feed_row.tscn` 管理击杀行，普通 Label 显示队伍色玩家 ID，TextureRect 显示致命武器图标。致命武器身份随联网死亡事件同步，不依赖击杀者当前持握武器。
- 原版参考：`F:/ProjectWar/public/effects.js` 的 `boostStart -> Boost_Start`。起步喷发独立于脚下火花与持续程序尾焰，在宇宙、水下以及关闭装饰粒子时仍保留；飞机、舰船、履带车辆沿用原项目的例外。
