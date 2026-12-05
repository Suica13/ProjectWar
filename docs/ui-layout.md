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
