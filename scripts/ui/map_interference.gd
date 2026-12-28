extends Control
## Use the standard canvas path. First contact on a guest must not compile a
## new shader variant in the middle of the battle.
const SIDE := 96
static var noise: ImageTexture
var painter := Node2D.new()
var centers := PackedVector2Array()
var radius := 0.0
var blind := false
var frame := -1

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	if noise == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 719
		var image := Image.create(SIDE,SIDE,false,Image.FORMAT_RGBA8)
		for y in SIDE:
			for x in SIDE:
				var n := rng.randf()
				image.set_pixel(x,y,Color(0.08+0.55*n,0.18+0.76*n,0.25+0.75*n,0.42 if n>0.78 else 0.08))
		noise = ImageTexture.create_from_image(image)
	painter.texture_filter = TEXTURE_FILTER_NEAREST
	painter.texture_repeat = TEXTURE_REPEAT_ENABLED
	add_child(painter)
	painter.draw.connect(_paint)

func display(area:Rect2, first:Vector2, second:Vector2, both:bool, range_px:float, jammed:bool) -> void:
	var tick := floori(Time.get_ticks_msec()*0.014)
	if visible and frame == tick and position == area.position and size == area.size and radius == range_px \
			and blind == jammed and centers.size() == (2 if both else 1) and centers[0] == first and (not both or centers[1] == second):
		return
	position = area.position
	size = area.size
	frame = tick
	radius = range_px
	blind = jammed
	centers = PackedVector2Array([first,second]) if both else PackedVector2Array([first])
	show()
	painter.queue_redraw()

func _static_patch(points:PackedVector2Array, opacity:float) -> void:
	var shift := Vector2((frame*37)%SIDE,(frame*61)%SIDE)
	var uv := PackedVector2Array()
	for point in points: uv.append((point*0.55+shift)/SIDE)
	painter.draw_colored_polygon(points,Color(1,1,1,opacity),uv,noise)

func _paint() -> void:
	if blind:
		_static_patch(PackedVector2Array([Vector2.ZERO,Vector2(size.x,0),size,Vector2(0,size.y)]),0.58)
	for center in centers:
		if not Rect2(Vector2.ZERO,size).grow(radius+2).has_point(center): continue
		var disk := PackedVector2Array()
		for i in 80: disk.append(center+Vector2.from_angle(i*TAU/80.0)*radius)
		_static_patch(disk,0.5 if blind else 1.0)
		painter.draw_arc(center,radius,0,TAU,81,Color(0.49,0.85,0.95,0.52),1.6,true)
