extends Control
var kind := "production"
var texture: Texture2D
var icon_path := "":
	set(value):
		if icon_path == value: return
		icon_path = value
		texture = null
		queue_redraw()
func _ready():
	custom_minimum_size = custom_minimum_size.max(Vector2(38,38))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
func _draw():
	if not icon_path.is_empty():
		if not texture and ResourceLoader.exists(icon_path): texture = load(icon_path)
		elif not texture and FileAccess.file_exists(icon_path):
			var image := Image.load_from_file(icon_path)
			if image and not image.is_empty(): texture = ImageTexture.create_from_image(image)
		if texture:
			var extent: Vector2 = texture.get_size(); var ratio := minf(size.x / extent.x,size.y / extent.y); var fitted := extent * ratio
			draw_texture_rect(texture,Rect2((size-fitted)/2,fitted),false); return
	var c := Color("9acbd7")
	draw_set_transform(Vector2.ZERO, 0, size / Vector2(38,38))
	var center := Vector2(19,19)
	draw_rect(Rect2(Vector2.ONE, Vector2(36,36)), Color("0b2935"))
	draw_rect(Rect2(Vector2.ONE, Vector2(36,36)), Color("477b8d"), false)
	if kind == "lock":
		draw_rect(Rect2(9,17,20,16), c, false, 2)
		draw_arc(Vector2(19,16), 7, PI, TAU, 20, c, 2)
		draw_line(Vector2(12,16),Vector2(12,18),c,2); draw_line(Vector2(26,16),Vector2(26,18),c,2)
		draw_circle(Vector2(19,24),2,c); draw_line(Vector2(19,24),Vector2(19,29),c,2)
	elif kind == "research":
		draw_polyline(PackedVector2Array([Vector2(14,5),Vector2(24,5),Vector2(22,5),Vector2(22,17),Vector2(32,32),Vector2(6,32),Vector2(16,17),Vector2(16,5)]),c,1.5)
		draw_line(Vector2(11,25),Vector2(27,25),c,1.5)
	elif kind == "defense":
		draw_polyline(PackedVector2Array([Vector2(19,5),Vector2(32,11),Vector2(29,27),Vector2(19,34),Vector2(9,27),Vector2(6,11),Vector2(19,5)]),c,1.5)
		draw_line(Vector2(19,12),Vector2(19,26),c,1.5); draw_line(Vector2(12,19),Vector2(26,19),c,1.5)
	elif kind == "production":
		draw_polyline(PackedVector2Array([Vector2(8,29),Vector2(8,15),Vector2(16,19),Vector2(16,12),Vector2(24,17),Vector2(24,8),Vector2(30,8),Vector2(30,29),Vector2(8,29)]),c,1.5)
		for x in [12,19,26]: draw_rect(Rect2(x,23,3,3),c)
	elif kind == "special":
		draw_arc(center, 10, 0, TAU, 32, c, 1.5)
		draw_line(center-Vector2(15,0),center+Vector2(15,0),c)
		draw_line(center-Vector2(0,15),center+Vector2(0,15),c)
	else:
		draw_polyline(PackedVector2Array([Vector2(19,5),Vector2(31,12),Vector2(29,26),Vector2(19,33),Vector2(9,26),Vector2(7,12),Vector2(19,5)]),c,1.5)
		draw_line(Vector2(19,11),Vector2(19,27),c)
		draw_line(Vector2(12,15),Vector2(19,19),c)
		draw_line(Vector2(26,15),Vector2(19,19),c)
