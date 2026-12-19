@tool
extends Control
@export var caption := "":
 set(value): caption=value; queue_redraw()
@export var icon: Texture2D
@export var joystick := false
var pressed := false
var stage_two := false
var knob := Vector2.ZERO
func _ready() -> void: mouse_filter=Control.MOUSE_FILTER_IGNORE
func _draw() -> void:
 var center := size/2
 var radius := minf(size.x,size.y)/2-2
 var tint := Color("76edf0") if pressed else Color("a4ced8")
 draw_circle(center,radius,Color(0.025,0.12,0.17,0.56 if pressed else 0.32))
 draw_arc(center,radius,0,TAU,64,tint,2,true)
 if joystick:
  draw_arc(center,radius*0.72,0,TAU,64,Color("eace70") if stage_two else Color(0.5,0.8,0.85,0.4),3 if stage_two else 1,true)
  if stage_two: draw_arc(center,radius,0,TAU,64,Color("eace70"),4,true)
  draw_circle(center+knob.limit_length()*radius*0.75,14,Color(0.55,0.9,0.95,0.65 if pressed else 0.25))
 if icon!=null:
  var side:=minf(36,radius*0.8)
  draw_texture_rect(icon,Rect2(center-Vector2(side/2,side*0.85),Vector2.ONE*side),false)
 var lines := tr(caption).split("\n")
 for i in range(lines.size()):
  var extent := get_theme_default_font().get_string_size(lines[i],HORIZONTAL_ALIGNMENT_LEFT,-1,13)
  draw_string(get_theme_default_font(),center+Vector2(-extent.x/2, (i-(lines.size()-1)*0.5)*17+4+(22 if icon!=null else 0)),lines[i],HORIZONTAL_ALIGNMENT_LEFT,-1,13,tint)

func _notification(what: int) -> void:
 if what == NOTIFICATION_TRANSLATION_CHANGED: queue_redraw()
