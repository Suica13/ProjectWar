extends Control
## Match header. Keep the wings mirrored so both gauges drain toward the clock.
const TEAM := [Color("52e3ff"),Color("ff736e")]
const INK := Color("061421df")
var totals:=Vector2i.ZERO
var capacity:=1
var clock_text:=""
var mission:=-1
var front: Control
var objective:=""

func sync_breakthrough(world, clock: String, show_orders: bool, mobile: bool) -> void:
	if not front:
		front = preload("res://scripts/ui/breakthrough_hud.gd").new()
		front.name = "Breakthrough"
		add_child(front)
		front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		offset_bottom = offset_top + 58
		queue_redraw()
	objective = world.breakthrough.caption(world)
	if accessibility_name != objective: accessibility_name = objective
	front.sync(world, clock, show_orders, mobile)

func occupied_height() -> float:
	if front and front.orders.visible: return front.orders.clearance()
	if front and front.focus >= 0: return 116.0 * front.display_scale
	return size.y

func sync(a:int,b:int,maximum:int,clock:String,done:=-1):
	if totals.x==a and totals.y==b and maximum==capacity and clock_text==clock and mission==done:return
	totals=Vector2i(a,b)
	capacity=maxi(1,maximum)
	clock_text=clock
	mission=done
	queue_redraw()

func text_at(value:String,x:float,y:float,width:float,px:int,color:Color,align:=HORIZONTAL_ALIGNMENT_CENTER):
	draw_string(get_theme_default_font(),Vector2(x,y),value,align,width,px,color)

func _draw():
	if front: return
	var cx:=roundf(size.x/2)
	if mission>=0:
		draw_colored_polygon(PackedVector2Array([Vector2(cx-118,0),Vector2(cx+118,0),Vector2(cx+101,35),Vector2(cx-101,35)]),INK)
		text_at(tr("行动目标  %d / 4")%mission,cx-100,21,200,17,Color.WHITE)
		for i in 4:
			draw_rect(Rect2(cx-97+i*49,27,47,4),TEAM[0] if mission>i else Color("355267"))
		return
	for i in 2:
		var sign_x:=1 if i else -1
		var color:Color=TEAM[i]
		var ratio:=clampf(float(totals[i])/capacity,0,1)
		draw_set_transform(Vector2(cx,0),0,Vector2(sign_x,1))
		var far:=cx-2.0
		var points:=PackedVector2Array([Vector2(53,3),Vector2(far-8,3),Vector2(far,11),Vector2(far-14,43),Vector2(38,43)])
		draw_colored_polygon(points,INK)
		draw_line(points[0],points[1],Color(color,0.6),1,true)
		draw_line(points[2],points[3],color,3,true)
		# A small badge and a graduated track, with an unbroken fill under the marks.
		var span:=far-109.0
		draw_rect(Rect2(60,29,span,8),Color("233747"))
		if ratio>0:
			draw_rect(Rect2(60,29,span*ratio,8),color)
			draw_rect(Rect2(60,29,span*ratio,2),Color.WHITE*Color(1,1,1,0.38))
		for t in range(1,5):
			draw_rect(Rect2(roundf(60+span*t/5),29,1,4),Color("08192f99"))
		var badge:=PackedVector2Array([Vector2(far-41,9),Vector2(far-9,9),Vector2(far-20,37),Vector2(far-41,37)])
		draw_colored_polygon(badge,color)
		draw_set_transform(Vector2.ZERO)
		text_at("B" if i else "A",cx+sign_x*(far-27)-14,30,28,18,Color("041220"))
		var label_x:=cx+60 if i else cx-60-span
		var count:=str(totals[i])
		var maximum:="/ "+str(capacity)
		var font:=get_theme_default_font()
		var px:=19 if totals[i]<100000 else 17
		var digits:=ceilf(font.get_string_size(count,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x)
		var suffix:=ceilf(font.get_string_size(maximum,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x)
		var left:=roundf(label_x+(span-digits-7-suffix)/2)
		text_at(count,left,24,digits+1,px,Color.WHITE)
		text_at(maximum,left+digits+7,23,suffix+1,13,Color("aec7d5"))
	draw_set_transform(Vector2(cx,0))
	var clock:=PackedVector2Array([Vector2(-58,0),Vector2(58,0),Vector2(42,47),Vector2(33,51),Vector2(-33,51),Vector2(-42,47)])
	draw_colored_polygon(clock,Color("041321f7"))
	draw_polyline(clock,Color("6f94ae"),1.3,true)
	draw_line(Vector2(-28,49),Vector2(28,49),Color("d8f6ff"),2,true)
	text_at(clock_text,-50,33,100,24,Color("f2fcff"))
	draw_set_transform(Vector2.ZERO)
