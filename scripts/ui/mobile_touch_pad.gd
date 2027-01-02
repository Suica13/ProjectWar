@tool
extends Control
const Art = preload("res://scripts/ui/battle_touch_art.gd")
@export var caption := "":
	set(value): caption=value; queue_redraw()
@export var joystick := false
var pressed := false
var stage_two := false
var knob := Vector2.ZERO
var icon_override := "":
	set(value):
		if icon_override == value: return
		icon_override = value
		queue_redraw()

func _ready() -> void: mouse_filter=Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	if not joystick:
		Art.action(self,str(name) if icon_override.is_empty() else icon_override,caption,pressed)
		return
	var center := size/2
	var radius := minf(center.x,center.y)-3
	var tint := Art.AMBER if stage_two else Art.CYAN
	draw_circle(center,radius,Color("04192350"))
	Art.ring(self,center,radius,Art.ICE,2.2)
	for i in 4:
		draw_set_transform(center,i*PI/2)
		var x := radius-12
		Art.stroke(self,[Vector2(x-8,-8),Vector2(x,0),Vector2(x-8,8)],Art.ICE,2.6)
	draw_set_transform(Vector2.ZERO,0)
	var handle := center+knob.limit_length()*radius*0.54
	draw_circle(handle,radius*0.46,Color("072333b0"))
	Art.ring(self,handle,radius*0.46,tint,2.8)
	Art.label(self,"推进" if stage_two else caption,handle,radius*0.84,17,Art.ICE)

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED: queue_redraw()
