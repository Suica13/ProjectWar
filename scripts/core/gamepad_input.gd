extends Node
# Event-driven state also works on Android; a disconnected device cannot leave held controls behind.
var active := false
var device := -1
var axes: Dictionary = {}
var buttons: Dictionary = {}
var aim := Vector2.RIGHT
var ui_enabled := true
const DEADZONE := 0.20
func _ready() -> void:
 Input.joy_connection_changed.connect(func(id,connected):
  if id==device and not connected:reset())
func reset() -> void:
 axes.clear();buttons.clear();active=false;device=-1
func stick(x:int,y:int) -> Vector2:
 var value:=Vector2(float(axes.get(x,0.0)),float(axes.get(y,0.0)))
 var strength:=value.length()
 return Vector2.ZERO if strength<=DEADZONE else value.normalized()*clampf((strength-DEADZONE)/(1.0-DEADZONE),0,1)
func held(button:int) -> bool:return active and buttons.get(button,false)
func trigger(axis:int) -> bool:return active and float(axes.get(axis,0.0))>0.25
func _input(event:InputEvent) -> void:
 capture(event)

func capture(event:InputEvent) -> void:
 if event is InputEventJoypadMotion or event is InputEventJoypadButton:
  if device!=event.device:axes.clear();buttons.clear();device=event.device
  if event is InputEventJoypadMotion:
   axes[event.axis]=event.axis_value
   if absf(event.axis_value)>DEADZONE:active=true
   var right:=stick(JOY_AXIS_RIGHT_X,JOY_AXIS_RIGHT_Y)
   if right.length_squared()>0.01:aim=right.normalized()
  else:
   buttons[event.button_index]=event.pressed
   if event.pressed:active=true
  if active and ui_enabled and get_viewport().gui_get_focus_owner()==null:
   focus_first(get_tree().root)
 elif event is InputEventKey and event.pressed or event is InputEventMouseButton and event.pressed or event is InputEventScreenTouch and event.pressed:
  active=false
 elif event is InputEventMouseMotion and event.relative.length_squared()>4:active=false
func focus_first(node:Node) -> bool:
 for child in node.get_children():
  if child is Control and not child.is_visible_in_tree():continue
  if child is BaseButton and child.focus_mode!=Control.FOCUS_NONE and not child.disabled:
   child.grab_focus();return true
  if focus_first(child):return true
 return false
