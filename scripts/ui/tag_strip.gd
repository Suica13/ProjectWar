extends Control
var labels: Array = []
var terrain := false
var terrain_values: Array = []
func _ready() -> void:
 custom_minimum_size.y=18;clip_contents=true;mouse_filter=Control.MOUSE_FILTER_IGNORE
func _draw() -> void:
 var font:=ThemeDB.fallback_font
 var x:=0.0
 for index in range(labels.size()):
  var source:=str(labels[index]);var text:=tr(source);var width:=font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,10).x+8
  if x+width>size.x:break
  var color:=Color("1b3f4d")
  if terrain:
   color=Color("99612f") if index==0 else Color("73487a")
   var quality:float=float(terrain_values[index]) if index<terrain_values.size() else 100.0
   color.a=0.25 if quality<=0 else (0.38 if quality<90 else 1.0)
  elif index==0:color=Color("293f59") if "联邦" in source or "联合" in source else Color("733f49")
  draw_rect(Rect2(x,1,width,15),color);draw_rect(Rect2(x,1,width,15),Color("698897"),false)
  var text_color:=Color("c4e4ed")
  if terrain and index<terrain_values.size() and float(terrain_values[index])<90:text_color=Color("82929a")
  draw_string(font,Vector2(x+4,12),text,HORIZONTAL_ALIGNMENT_LEFT,-1,10,text_color);x+=width+3

func _notification(what: int) -> void:
 if what == NOTIFICATION_TRANSLATION_CHANGED: queue_redraw()
