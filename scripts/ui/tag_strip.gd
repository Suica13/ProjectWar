extends Control
var labels: Array = []
var terrain := false
func _ready() -> void:
 custom_minimum_size.y=18;clip_contents=true;mouse_filter=Control.MOUSE_FILTER_IGNORE
func _draw() -> void:
 var font:=ThemeDB.fallback_font
 var x:=0.0
 for index in range(labels.size()):
  var text:=str(labels[index]);var width:=font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,10).x+8
  if x+width>size.x:break
  var color:=Color("1b3f4d")
  if terrain:color=Color("99612f") if index==0 else Color("73487a")
  elif index==0:color=Color("293f59") if "联邦" in text or "联合" in text else Color("733f49")
  draw_rect(Rect2(x,1,width,15),color);draw_rect(Rect2(x,1,width,15),Color("698897"),false)
  draw_string(font,Vector2(x+4,12),text,HORIZONTAL_ALIGNMENT_LEFT,-1,10,Color("c4e4ed"));x+=width+3
