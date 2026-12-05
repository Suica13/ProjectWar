from pathlib import Path
p=Path('scripts/ui/role_badge.gd');s=p.read_text('utf-8').replace('func _ready(): custom_minimum_size = Vector2(26, 26)','var symbol_font := SystemFont.new()\nfunc _ready():\n custom_minimum_size = Vector2(26, 26)\n symbol_font.font_names = PackedStringArray(["Segoe UI Symbol", "Noto Sans Symbols 2"])')
s=s.replace(' var font := SystemFont.new(); font.font_names = PackedStringArray(["Segoe UI Symbol", "Noto Sans Symbols 2"])','').replace('draw_string(font,','draw_string(symbol_font,');p.write_text(s,encoding='utf-8')
p=Path('tests/menu_revision.gd');s=p.read_text('utf-8');start=s.index('print("RADAR native=');end=s.index('check(Stats.ratings',start);s=s[:start]+s[end:]
s=s.replace('if replacement != null: replacement.pressed.emit(); await settle()', '''if replacement != null:
  var point: Vector2 = replacement.get_global_rect().get_center()
  var motion := InputEventMouseMotion.new(); motion.position = point; Input.parse_input_event(motion)
  for pressed in [true, false]:
   var click := InputEventMouseButton.new(); click.position = point; click.button_index = MOUSE_BUTTON_LEFT; click.pressed = pressed; Input.parse_input_event(click); await process_frame
  await settle()''')
p.write_text(s,encoding='utf-8')
p=Path('tools/verify.ps1');s=p.read_text('utf-8').replace("'menu_smoke',", "'menu_smoke', 'menu_revision',");p.write_text(s,encoding='utf-8')
p=Path('README.md');s=p.read_text('utf-8').replace('node tools/import-motion.mjs\n','node tools/import-motion.mjs\nnode tools/import-menu-reference.mjs\n')
s=s.replace('- `scenes/main_menu/pages/base/formation.tscn`、`unit_browser.tscn`、`customization.tscn`、`room.tscn`、`settings.tscn`：分别编辑对应页面。','- `scenes/main_menu/pages/base/`：设施、编组、客制化。\n- `scenes/main_menu/pages/lobby/`：离线房间；`pages/catalog/`：单位列表；`components/`：列表行等共用组件。\n- `scenes/shared/settings.tscn`：菜单与战斗共用设置窗口。')
s=s.replace('所有机体与武器还没有逐个完成玩家手工对照试玩', '设施卡片、信息／升级弹窗与原作一致，升级仍未开放；编组支持命名、新建、切换和删除。客制化包含基础雷达、性能、加成和装备详情，WIP 编辑工具栏不移植。所有机体与武器还没有逐个完成玩家手工对照试玩')
p.write_text(s,encoding='utf-8')
Path('docs/menu-ui-revision-2026-12-05.md').write_text('''# 菜单 UI 修正（用户反馈 1–6）

依据用户给出的五张截图及 ProjectWar_Old 的 base-ui.js、unit-radar.js、unit-preview.js、preview-labels.js、equipment-bindings.js、unit-badge.js 校正。本轮未修改战斗规则。

1. 机体预览恢复原作统一机库标尺与模型原点，标准机体不再逐个按贴图包围盒放大。只有原作指定的大型机体采用防裁切缩放；编组和客制化分别使用原作 320×200 / 640×300 参考画布。增加地面、宇宙适应性标签。
2. 名称、装备摘要和卡片标题使用裁切的自动往返滚动控件，停顿后按恒定速度滚动，完整文字可在悬停提示中查看，不把容器撑大。
3. 编组保留四卡片与单位列表，补齐角色标识、费用、冷却、装备、驾驶员未配属状态、四零件槽、阵营／年代／属性筛选；支持具名编组新建、切换、重命名和删除，保存真实装备配置。尚未开放的驾驶员和零件库存不伪造已装备状态。
4. 客制化采用左侧预览＋单位属性、右侧装备列表＋详情＋替换卡片。基础雷达按 RX-78-2×3 原作基准计算；性能含 HP、EN、盾、DP、速度、费用、转向和推进消耗／恢复；加成含射击／格斗／光束／实弹、五类抗性与固定减伤、地形适应性。武器详情显示伤害、DP、绑定、同时开火、装备惩罚、射程、弹速、弹匣、EN、过热、蓄力、爆炸和格斗等条件字段。选择替换卡片会更新真实配置、费用、属性及预览。包括技能和四空零件槽；不包含右上角 WIP 工具。
5. 设施为 HQ、工厂、巨型工厂、信标、士官学院五张卡片，使用原作内嵌 PNG 分层资源。信息和升级按钮打开原作状态说明；升级仍标记未开放。
6. 场景按 main_menu/menu.tscn → pages/base、pages/lobby、pages/catalog 分类；列表行在 components，战斗主场景及分页在 battle，跨场景设置在 shared。project.godot、脚本、测试与工具的引用已同步。

验证入口：tests/menu_revision.gd（真实按钮点击、预览标尺、名称滚动、存档往返、雷达基准、装备变化、设施弹窗），以及 menu_smoke、port_flow、integration_contracts。原生截图位于 artifacts/verification/revised-*.png。Windows 原生窗口验证不代替 Android 实机验证。
''',encoding='utf-8')