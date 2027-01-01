extends Sprite2D
## One additive sprite per sensor, parented to the actual moving lens. The
## source sprite owns visibility and transforms, including native rig updates.
const Paints = preload("res://scripts/network/unit_paints.gd")
const PAD := 5
const CACHE_LIMIT := 128
static var masks := {}
var indexed := false
var sheet_path := ""
var points: Array = []

func _init() -> void:
	name = "SensorLED"
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

func bind(lens: Sprite2D, path: String, closed: String) -> void:
	if lens.texture == null or path.is_empty() or path == closed or lens.hframes != 1:
		texture = null
		return
	var paint := lens.texture as ImageTexture
	var key := path + "|" + closed
	if paint: key += "|" + str(paint.get_instance_id())
	if not masks.has(key):
		if masks.size() >= CACHE_LIMIT: masks.erase(masks.keys()[0])
		masks[key] = _bake(path,closed,paint)
	texture = masks[key]

func bind_mask(lens: Sprite2D, path: String, indices: Array) -> void:
	indexed = true
	sheet_path = path
	points = indices
	if lens.hframes > 1 and not lens.frame_changed.is_connected(_sync_frame):
		lens.frame_changed.connect(_sync_frame)
	_sync_frame()

func _sync_frame() -> void:
	if points.is_empty():
		texture = null
		return
	var lens := get_parent() as Sprite2D
	var paint := lens.texture as ImageTexture
	var key := "%s|led|%d:%d" % [sheet_path,lens.hframes,lens.frame]
	if paint: key += "|" + str(paint.get_instance_id())
	if not masks.has(key):
		if masks.size() >= CACHE_LIMIT: masks.erase(masks.keys()[0])
		masks[key] = _bake(sheet_path,"",paint,points,lens.hframes,lens.frame)
	texture = masks[key]

static func _bake(path: String, closed: String, paint: ImageTexture, indices: Array = [], frames := 1, index := 0) -> Texture2D:
	var source := Paints.original(path)
	if source == null: return null
	var off := Paints.original(closed) if not closed.is_empty() else null
	if not closed.is_empty() and (off == null or source.get_size() != off.get_size()): return null
	# Use unpainted art to identify the light, painted pixels for its color.
	var colors := paint.get_image() if paint else source
	if colors == null or colors.get_size() != source.get_size(): return null
	var w := source.get_width()
	var width := w / frames
	var left := width * index
	var size := Vector2i(width,source.get_height()) + Vector2i.ONE * PAD * 2
	var halo := Image.create(size.x,size.y,false,Image.FORMAT_RGBA8)
	var lit := false
	var marked := not indices.is_empty()
	for n in (indices if marked else range(w*source.get_height())):
		var x := int(n)%w
		var y := int(n)/w
		if x < left or x >= left+width or y < 0 or y >= source.get_height(): continue
		var raw := source.get_pixel(x,y)
		# Mono-eye sprites already include a translucent halo around the lens.
		if raw.a <= 0 or (off == null and raw.a < 0.95): continue
		var delta := raw.v - off.get_pixel(x,y).v if off else raw.v
		if not marked and delta < 0.15: continue
		var c := colors.get_pixel(x,y)
		var power := c.a * c.v * minf(1.0,delta*2.0)
		if power <= 0.01: continue
		var tint := Color.from_hsv(c.h,minf(1.0,c.s*1.5),1.0)
		var gain := power * (0.16 if marked else 0.20 if off else 0.11)
		for dy in range(-PAD,PAD+1):
			for dx in range(-PAD,PAD+1):
				var r2 := dx*dx + dy*dy
				if r2 > PAD*PAD: continue
				var weight := gain * exp(-r2*0.14)
				var px := x-left+dx+PAD
				var py := y+dy+PAD
				# Use the strongest nearby emitter, so a broad visor never stacks to white.
				if weight > halo.get_pixel(px,py).v:
					halo.set_pixel(px,py,Color(tint*weight,halo.get_pixel(px,py).a))
		# Alpha stores only the emitting core, never the surrounding painted halo.
		var center := halo.get_pixel(x-left+PAD,y+PAD)
		center.a = power
		halo.set_pixel(x-left+PAD,y+PAD,center)
		lit = true
	if not lit: return null
	# The shared batch packs the original halo without a GPU readback.
	# Keep it on this cached mask so paint and animation frames stay distinct.
	var mask := ImageTexture.create_from_image(halo)
	mask.set_meta(&"_sensor_halo_source", halo)
	return mask
