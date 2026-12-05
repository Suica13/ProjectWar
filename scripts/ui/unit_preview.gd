extends SubViewportContainer
const Visual = preload("res://scripts/gm_visual.gd")
var visual
@export_enum("Formation", "Customization") var context := 0
var config: Dictionary = {}
var background: Texture2D
var hangar: Sprite2D
var viewport: SubViewport

func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport = SubViewport.new()
	viewport.world_2d = World2D.new()
	viewport.transparent_bg = true
	viewport.size = Vector2i(400, 200)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()
	add_child(viewport)
	hangar = Sprite2D.new(); viewport.add_child(hangar)
	visual = Visual.new()
	visual.model = Session.model(config if not config.is_empty() else Session.default_config())
	background = load(Catalog.ui["warehouse-ship-topdown.webp" if visual.model.unit.get("vehicleController", {}).get("type", "") == "ship" else "warehouse-unit-topdown.webp"])
	viewport.add_child(visual)
	visual.rotation = PI / 2
	visual.weapon_slot = int(visual.model.main_slots[1]) if visual.model.main_slots.size() > 1 else 0
	visual.update_pose(0)
	resized.connect(fit)
	call_deferred("fit")

func configure(value: Dictionary) -> void:
	if config == value and visual != null: return
	config = value.duplicate(true)
	if visual != null:
		visual.model = Session.model(config)
		background = load(Catalog.ui["warehouse-ship-topdown.webp" if visual.model.unit.get("vehicleController", {}).get("type", "") == "ship" else "warehouse-unit-topdown.webp"])
		visual.weapon_slot = int(visual.model.main_slots[1]) if visual.model.main_slots.size() > 1 else 0
		visual.build_model()
		fit()

func fit() -> void:
	if visual == null or size.x < 1 or size.y < 1: return
	visual.visible = config.get("enabled", true); hangar.visible = config.get("enabled", true)
	hangar.texture = background; hangar.position = size / 2; hangar.scale = size / background.get_size()
	# The original uses a shared map-cell camera, never per-unit sprite fitting.
	var canvas := Vector2(320, 200) if context == 0 else Vector2(640, 300)
	var zoom := 1.65 if context == 0 else 1.3
	var factor := (minf(canvas.x, canvas.y) - 48.0) / 160.0 * 1.5 * zoom * float(visual.model.unit.get("presentation", {}).get("mapScale", 1))
	factor *= minf(size.x / canvas.x, size.y / canvas.y)
	var center := Vector2.ZERO
	var large: bool = visual.model.unit.get("vehicleController", {}).get("type", "") == "ship" or visual.model.unit.get("unitTags", []).any(func(tag): return tag in ["Ship", "MA", "Large", "LargeUnit", "Transport"])
	if large:
		var bounds := Rect2()
		var first := true
		for sprite in visual.sprites.values():
			if not sprite.visible: continue
			var rect: Rect2 = sprite.get_rect()
			for point in [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]:
				var rotated: Vector2 = (sprite.transform * point).rotated(PI / 2)
				if first: bounds = Rect2(rotated, Vector2.ZERO); first = false
				else: bounds = bounds.expand(rotated)
		center = bounds.get_center()
		factor = minf(factor, minf(size.x * 0.74 / maxf(1, bounds.size.x), size.y * 0.68 / maxf(1, bounds.size.y)))
	visual.scale = Vector2.ONE * factor
	visual.position = size / 2 - center * factor
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()

func _draw() -> void:
	if background == null or visual == null: return

	var font := ThemeDB.fallback_font
	if not config.get("enabled", true):
		draw_rect(Rect2(Vector2.ZERO, size), Color("0b1f29"))
		draw_string(font, size / 2 + Vector2(-14, 12), "+", HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color("69a9bb"))
		return
	var faction := "EFSF" if "EFSF" in visual.model.unit.tags else "ZEON"
	for pair in [[faction, 6], ["UC_0079_T1", 28]]:
		var point := Vector2(6, int(pair[1]))
		draw_rect(Rect2(point, Vector2(90, 21)), Color(0.03, 0.1, 0.15, 0.85))
		draw_string(font, point + Vector2(5, 16), str(pair[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("b6e6fc"))

	var terrain: Dictionary = visual.model.unit.stats.get("adaptability", {})
	for index in range(2):
		var key := "ground" if index == 0 else "space"
		var active: bool = float(terrain.get(key, 0)) >= 90 or index == 0 and float(terrain.get("air", 0)) >= 90
		var rect := Rect2(size - Vector2(106 - index * 52, 28), Vector2(49, 25))
		var color := Color("9a612e") if index == 0 else Color("704775")
		color.a = 0.95 if active else 0.25
		draw_rect(rect, color); draw_rect(rect, Color("8ca8b8"), false)
		draw_string(font, rect.position + Vector2(7, 18), "地面" if index == 0 else "宇宙", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE if active else Color("72808d"))
