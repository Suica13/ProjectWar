extends ScrollContainer
const W = preload("res://scripts/ui/menu_widgets.gd")
const Art = preload("res://scripts/ui/facility_art.gd")
const INFO = [["hq", "HQ", "其他设施等级上限 1"], ["factory", "工厂", "单位格纳库 60 格"], ["giantFactory", "巨型工厂", "舰船格纳库 6 格 · 当前无舰船"], ["beacon", "信标", "驾驶员招募未开放"], ["academy", "士官学院", "驾驶员培养未开放"]]
func _ready():
 for i in range(INFO.size()):
  var card = $Cards.get_child(i)
  card.get_node("Column/Actions/Info").pressed.connect(func(): open_info(i, false))
  card.get_node("Column/Actions/Upgrade").pressed.connect(func(): open_info(i, true))
 resized.connect(_layout); _layout()
func _layout(): $Cards.columns = clampi(int(size.x / 235), 1, 4)
func open_info(index: int, upgrade: bool):
 var dialog := AcceptDialog.new(); dialog.title = INFO[index][1] + (" · 升级" if upgrade else " · 信息"); dialog.min_size = Vector2i(400, 400)
 var column := VBoxContainer.new(); dialog.add_child(column)
 var art := Art.new(); art.facility_id = INFO[index][0]; art.custom_minimum_size = Vector2(300, 200); column.add_child(art)
 column.add_child(W.label("当前等级  1 级\n目标等级  2 级\n等级上限  5 级\n升级状态  未开放" if upgrade else "等级  1 级\n功能  " + INFO[index][2]))
 add_child(dialog); dialog.close_requested.connect(dialog.queue_free); dialog.confirmed.connect(dialog.queue_free); dialog.popup_centered()
