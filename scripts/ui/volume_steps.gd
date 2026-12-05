extends HBoxContainer
var setting := "master"
var cells: Array[Button] = []
func _ready() -> void:
 size_flags_horizontal = Control.SIZE_EXPAND_FILL
 add_theme_constant_override("separation", 4)
 for i in range(10):
  var cell := Button.new(); cell.name = "Step%d" % (i+1)
  cell.custom_minimum_size = Vector2(24,32); cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  cell.tooltip_text = "%d%%" % ((i+1)*10)
  cell.pressed.connect(func(): set_volume((i+1)/10.0))
  add_child(cell); cells.append(cell)
 var mute := Button.new(); mute.name="Mute"; mute.text="禁用"; mute.custom_minimum_size=Vector2(62,32)
 mute.pressed.connect(func():set_volume(0)); add_child(mute)
 refresh()
func set_volume(value: float) -> void:
 Session.set_setting(setting,value); refresh()
func refresh() -> void:
 var count := clampi(roundi(float(Session.settings[setting])*10),0,10)
 for i in range(cells.size()):
  cells[i].add_theme_stylebox_override("normal",preload("res://scripts/ui/menu_widgets.gd").style("39a9bd" if i<count else "12212b","7ccbd7" if i<count else "395561"))
