# Project War 界面编辑

## 在 Godot 中编辑

- 打开 `scenes/main_menu/menu.tscn`。在根节点的检查器中切换 `Editor Page` 预览导航和选中的页面。`Editor Canvas Size` 为逻辑尺寸，默认 1280 × 720。预览实例只在编辑器内创建，直接编辑对应的子场景即可保存布局。
- `scenes/main_menu/pages/` 下的 `lobby`、`base`、`contact`、`catalog` 分别包含大厅与联机、基地、联络、图鉴。场景映射见 `scripts/ui/menu_page_registry.gd`。新建房间窗口、房间行、编组行和武器摘要在 `scenes/main_menu/components/`。房间人数、科技树、物品和武器数据在运行时填入。
- 加载、部署、战斗 HUD、战术地图见 `scenes/battle/pages/`。`battle_loading.tscn` 的 `Screen/Row` 是玩家行模板。`battle_hud.tscn` 中的 `Spectator` 默认隐藏，编辑时可临时显示。实时加分文字由 `scripts/ui/score_popup.gd` 绘制。
- `assets/ui/themes/project_war.tres` 通过 `StyleBoxTexture` 引用 `assets/ui/bridge/frames.svg` 和 `details.svg`。每个图集包含四个 48 × 48 区域，九宫格边距 10。修改纹理边距会影响边框拉伸，内容边距控制内侧留白。大厅背景使用 `orbital_gallery.png`，战斗加载使用 `command_center.png`。保持文字和交互控件独立。
- 本地化字符串在 `data/client_translations.json`。修改后检查中、英、日三种语言以及横屏下按钮的最小尺寸。

## 联机加载

本机按资源加载、部队初始化和部署同步阶段报告进度。客户端在场景就绪并经过一帧后发送完成确认。可靠控制连接传递阶段进度，普通进度上限 99%，服务端仅在收到当前对局的完成确认后标为 100%。所有仍在线的真人都完成后才放行，AI 不计入。超过原有的 60 秒等待上限会退回房间。

服务端和客户端一起更新才能看到完整的队友进度。旧客户端不会收到新的进度事件。连接旧服务端时沿用房主通知和客机倒计时快照。`tests/battle_loading_revision.gd` 检查慢客户端、玩家退出、连续对局和进度确认。`tools/test_network_battle.py --capacity 18` 运行两个独立客户端与本地中继。
