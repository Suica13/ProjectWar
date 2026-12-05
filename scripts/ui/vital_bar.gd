extends ProgressBar
func _ready() -> void:
 add_theme_stylebox_override("background", StyleBoxEmpty.new())
 add_theme_stylebox_override("fill", StyleBoxEmpty.new())
 value_changed.connect(func(_value): queue_redraw())
 resized.connect(queue_redraw)
func _draw() -> void:
 var h := size.y
 var tip := minf(8, h * 0.4)
 var outline := PackedVector2Array([Vector2(tip,0),Vector2(size.x,0),Vector2(size.x,h-tip),Vector2(size.x-tip,h),Vector2(0,h),Vector2(0,tip)])
 draw_colored_polygon(outline,Color("102b36"))
 var fraction := clampf((value-min_value)/maxf(1,max_value-min_value),0,1)
 var width := size.x*fraction
 var tint := Color("a66bd8") if name=="DP" else Color("42b5c8")
 if width>tip*2:
  var fill := PackedVector2Array([Vector2(tip,2),Vector2(width-1,2),Vector2(width-1,h-tip),Vector2(width-tip,h-2),Vector2(2,h-2),Vector2(2,tip)])
  draw_colored_polygon(fill,tint)
  for x in range(18,int(width)-12,22):draw_line(Vector2(x+8,3),Vector2(x,h-3),Color(0.02,0.12,0.18,0.18),1,true)
  draw_line(Vector2(tip,3),Vector2(width-3,3),tint.lightened(0.45),1)
 outline.append(outline[0]);draw_polyline(outline,Color("6995a7"),1,true)
