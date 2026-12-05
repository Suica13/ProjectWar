extends HBoxContainer
@export var setting := "master"
var cells: Array[Button] = []
func _ready() -> void:
 for i in range(10):
  var cell: Button = get_node("Step%d" % (i+1))
  cell.pressed.connect(func(): set_volume((i+1)/10.0)); cells.append(cell)
 $Mute.pressed.connect(func():set_volume(0))
 refresh()
func set_volume(value: float) -> void:
 Session.set_setting(setting,value); refresh()
func refresh() -> void:
 var count := clampi(roundi(float(Session.settings[setting])*10),0,10)
 for i in range(cells.size()):
  cells[i].add_theme_stylebox_override("normal",preload("res://scripts/ui/menu_widgets.gd").style("39a9bd" if i<count else "12212b","7ccbd7" if i<count else "395561"))
