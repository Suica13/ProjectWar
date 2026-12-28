extends Button
const Art = preload("res://scripts/ui/battle_touch_art.gd")
@export var symbol: String
@export var caption: String
var mobile := false
var desktop_text: String
var held := false:
	set(value):
		if held != value:
			held = value
			queue_redraw()

func _ready() -> void:
	desktop_text = text
	if symbol not in ["map","settings"]: use_touch_style(true)

func use_touch_style(enabled: bool) -> void:
	if mobile == enabled: return
	mobile = enabled
	text = "" if mobile else desktop_text
	focus_mode = FOCUS_NONE if mobile else FOCUS_ALL
	for key in ["normal","hover","pressed","hover_pressed","focus","disabled"]:
		if mobile: add_theme_stylebox_override(key,StyleBoxEmpty.new())
		else: remove_theme_stylebox_override(key)
	if symbol in ["map","settings"]:
		if mobile:
			offset_left = -174 if symbol=="map" else -88
			offset_right = offset_left+76
			offset_top = 12
			offset_bottom = 90
		else:
			offset_left = -100
			offset_right = -12
			offset_top = 60 if symbol=="map" else 16
			offset_bottom = offset_top+40
	queue_redraw()

func _draw() -> void:
	if not mobile: return
	var down := held or is_pressed()
	var tint := Art.CYAN if down else Art.ICE
	match symbol:
		"chat","return","pilot","interact":
			Art.symbol(self,symbol,Vector2(24,size.y/2),31,tint)
			Art.label(self,caption,Vector2(98,size.y/2),100,19,tint,HORIZONTAL_ALIGNMENT_LEFT)
		"map","settings":
			Art.symbol(self,symbol,Vector2(size.x/2,25),33,tint)
			Art.label(self,caption,Vector2(size.x/2,56),size.x,17,tint)
		"minus","plus": Art.symbol(self,symbol,size/2,21,tint)
		_: Art.action(self,symbol,caption,down)

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED: queue_redraw()
