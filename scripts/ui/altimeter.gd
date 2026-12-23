extends Control
## Compact tape on the left of the weapon strip. One major tick = one walkable step.
var height := 0
var floor_z := 0
var can_fire_down := false
const INK := Color("d5edf6")
const CYAN := Color("58e3ed")

func refresh(actor) -> void:
	var z := roundi(actor.relief.altitude(actor) if actor.relief != null else actor.elevation - 1.0)
	var ground := roundi(actor.relief.ground(actor.position) if actor.relief != null else (actor.UnitEnvironment.SHALLOW if actor.over_water else 0.0))
	var edge:bool = actor.relief != null and actor.relief.at_edge(actor.position,actor.order_aim)
	if height == z and floor_z == ground and can_fire_down == edge: return
	height = z
	floor_z = ground
	can_fire_down = edge
	queue_redraw()

func _draw() -> void:
	var font := get_theme_default_font()
	var accent := Color("ffcb74") if can_fire_down else CYAN
	draw_rect(Rect2(Vector2.ZERO,size),Color("081721b3"))
	draw_rect(Rect2(Vector2.ZERO,size),Color("7193a288"),false)
	draw_string(font,Vector2(8,16),"ALT",HORIZONTAL_ALIGNMENT_LEFT,40,11,accent)
	draw_string(font,Vector2(7,37),"%+03d" % height,HORIZONTAL_ALIGNMENT_LEFT,53,18,Color.WHITE)
	for z in range(height-20,height+21):
		if z%5 != 0:continue
		var y := roundf(22.0-(z-height)*0.90)
		var major := z%10 == 0
		draw_line(Vector2(77 if major else 83,y),Vector2(90,y),INK if major else Color("74929d"),1.0)
		if major and y>4 and y<39:
			draw_string(font,Vector2(46,y+4),str(z),HORIZONTAL_ALIGNMENT_RIGHT,28,10,INK)
	draw_colored_polygon(PackedVector2Array([Vector2(98,17),Vector2(91,22),Vector2(98,27)]),accent)
	if can_fire_down: draw_line(Vector2(33,10),Vector2(42,17),accent,2)
