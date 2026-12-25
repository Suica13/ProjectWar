extends Node2D
## Non-persistent overlay in the editor's existing unit preview.
const Trails = preload("res://scripts/components/surface_trails.gd")
var config: Dictionary
var editor
var controls: VBoxContainer
var show_anchors: CheckBox

func build(host, parent, unit: Dictionary):
	editor = host
	config = Trails.profile(unit)
	name = "SurfaceTrailOverlay"
	z_index = 600
	host.preview.visual.add_child(self)
	host.label(parent,"地面印迹",17)
	var picker := OptionButton.new()
	picker.name = "SurfaceTrailType"
	for title in ["无","履带","轮胎 · 雨雪","脚印 · 步行"]:
		picker.add_item(title)
	parent.add_child(picker)
	picker.select(maxi(0,Trails.TYPES.find(config.type)))
	controls = host.box(parent)
	show_anchors = CheckBox.new()
	show_anchors.text = "预览锚点和印宽"
	controls.add_child(show_anchors)
	show_anchors.toggled.connect(func(_enabled): _refresh())
	for field in [["leftX","左锚点 · 横向"],["leftY","左锚点 · 前后"],["rightX","右锚点 · 横向"],["rightY","右锚点 · 前后"],["width","单侧印宽"]]:
		var key: String = field[0]
		var input: SpinBox = host.number(controls,field[1],config[key],func(value): _change(key,value))
		input.name = "Trail_"+key
		input.min_value = 0.5 if key == "width" else -128.0
		input.max_value = 48.0 if key == "width" else 128.0
		input.tooltip_text = "骨架像素 · 横向右为正，前后向前为正"
	picker.item_selected.connect(func(index): _change("type",Trails.TYPES[index]))
	_refresh()

func _change(key: String, value):
	config[key] = value
	for variant in editor.session.documents[editor.session.current_unit].variants:
		variant.unit.surfaceTrail = config.duplicate()
	editor.session.touch_unit()
	show_anchors.set_pressed_no_signal(true)
	_refresh()

func _refresh():
	controls.visible = config.type in ["track","tire"]
	visible = controls.visible and show_anchors.button_pressed
	queue_redraw()
	editor.preview.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _draw():
	for side in ["left","right"]:
		var pos: Vector2 = Trails.anchor(config,side)
		var tint := Color("55e9ff") if side == "left" else Color("ffcb57")
		var size := Vector2(14,config.width)
		var bounds := Rect2(pos-size*0.5,size)
		draw_rect(bounds,Color(tint,0.3))
		draw_rect(bounds,tint,false,0.42)
		draw_line(pos-Vector2(2,0),pos+Vector2(2,0),tint,0.5)
		draw_line(pos-Vector2(0,2),pos+Vector2(0,2),tint,0.5)
