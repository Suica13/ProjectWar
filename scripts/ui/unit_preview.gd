@tool
extends SubViewportContainer

@export var editor_portrait: Texture2D:
	set(value): editor_portrait = value; queue_redraw()
@export var show_terrain_badges := true
var visual
@export_enum("Formation", "Customization") var context := 0
var config: Dictionary = {}
var background: Texture2D
var hangar: Sprite2D
var viewport: SubViewport
var terrain_background := "ground"
var preview_zoom := 1.0
var preview_rotation := 0.0
var raw_kit_preview := false
var space_background: ImageTexture
const PaintRules = preload("res://scripts/network/unit_paints.gd")

func _ready() -> void:
	if Engine.is_editor_hint():
		resized.connect(queue_redraw); queue_redraw(); return
	stretch = true
	var starfield := Image.create(256, 128, false, Image.FORMAT_RGBA8)
	starfield.fill(Color("102333"))
	for y in range(0, 128, 16):
		for x in range(0, 256, 16):
			starfield.set_pixel(x, y, Color("213e50"))
	for i in range(96):
		var x := (i * 73 + 19) % 256
		var y := (i * 41 + 7) % 128
		starfield.set_pixel(x, y, Color("719bb0") if i % 5 == 0 else Color("405e70"))
	space_background = ImageTexture.create_from_image(starfield)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport = SubViewport.new()
	# Static previews must not capture an interpolated transform between layout frames.
	viewport.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	viewport.world_2d = World2D.new()
	viewport.transparent_bg = true
	viewport.size = Vector2i(400, 200)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()
	add_child(viewport)
	hangar = Sprite2D.new(); viewport.add_child(hangar)
	visual = load("res://scripts/gm_visual.gd").new()
	visual.model = Catalog.model(config if not config.is_empty() else Session.default_config()) if raw_kit_preview else Session.model(config if not config.is_empty() else Session.default_config())
	background = load(Catalog.ui["warehouse-ship-topdown.webp" if visual.model.unit.get("vehicleController", {}).get("type", "") == "ship" else "warehouse-unit-topdown.webp"])
	viewport.add_child(visual)
	visual.rotation = PI / 2
	visual.weapon_slot = int(visual.model.main_slots[mini(1, visual.model.main_slots.size() - 1)]) if not visual.model.main_slots.is_empty() else 0
	apply_preview_pose()
	_apply_saved_paint()
	resized.connect(func(): call_deferred("fit"))
	call_deferred("fit")

func configure(value: Dictionary) -> void:
	if config == value and visual != null: return
	config = value.duplicate(true)
	if visual != null:
		visual.model = Catalog.model(config) if raw_kit_preview else Session.model(config)
		background = load(Catalog.ui["warehouse-ship-topdown.webp" if visual.model.unit.get("vehicleController", {}).get("type", "") == "ship" else "warehouse-unit-topdown.webp"])
		visual.weapon_slot = int(visual.model.main_slots[mini(1, visual.model.main_slots.size() - 1)]) if not visual.model.main_slots.is_empty() else 0
		visual.clock = 0; visual.attack_clip = ""; visual.state_clip = ""
		visual.moving = false; visual.boosting = false; visual.guarding = false
		visual.build_model()
		apply_preview_pose()
		_apply_saved_paint()
		fit()

func _apply_saved_paint() -> void:
	if visual == null:
		return
	if not visual.paint_overrides.is_empty():
		visual.paint_overrides.clear()
		visual.refresh_layer_textures()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var scheme := str(config.get("paint_scheme", "default"))
	if scheme == "none":
		return
	for name in visual.sprites:
		var path := str(visual.last_texture_paths.get(name, ""))
		if path.is_empty():
			continue
		var painted: Texture2D = PaintRules.local_texture(str(config.get("unit", "")), path, scheme, str(name))
		if painted != null:
			visual.paint_overrides[PaintRules.part_key(path, str(name))] = painted
			visual.sprites[name].texture = painted

func fit() -> void:
	if visual == null or size.x < 1 or size.y < 1: return
	visual.visible = config.get("enabled", true); hangar.visible = config.get("enabled", true)
	var displayed_background: Texture2D = space_background if terrain_background == "space" and space_background != null else background
	hangar.texture = displayed_background; hangar.position = size / 2; hangar.scale = size / displayed_background.get_size()
	# The original uses a shared map-cell camera, never per-unit sprite fitting.
	var canvas := Vector2(320, 200) if context == 0 else Vector2(640, 300)
	var zoom := 1.65 if context == 0 else 1.3
	var factor := (minf(canvas.x, canvas.y) - 48.0) / 160.0 * 1.5 * zoom * float(visual.model.unit.get("presentation", {}).get("mapScale", 1))
	factor *= minf(size.x / canvas.x, size.y / canvas.y) * preview_zoom
	factor *= preload("res://scripts/core/ship_scale.gd").rig_factor(visual.model.unit)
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
	visual.rotation = PI / 2 + preview_rotation
	visual.scale = Vector2.ONE * factor
	visual.position = size / 2 - center * factor
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()

func _draw() -> void:
	if Engine.is_editor_hint():
		draw_rect(Rect2(Vector2.ZERO, size), Color("183340"))
		draw_rect(Rect2(Vector2.ONE, size-Vector2.ONE*2), Color("527687"), false)
		if editor_portrait != null:
			var fitted := editor_portrait.get_size() * minf(size.x/editor_portrait.get_width(),size.y/editor_portrait.get_height()) * 0.8
			draw_texture_rect(editor_portrait, Rect2((size-fitted)/2,fitted), false)
		else: draw_string(get_theme_default_font(),Vector2(12,size.y/2),tr("单位预览 · 运行时绑定"),HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("a6d9e7"))
		return
	if background == null or visual == null: return

	var font := ThemeDB.fallback_font
	if not config.get("enabled", true):
		draw_rect(Rect2(Vector2.ZERO, size), Color("0b1f29"))
		draw_string(font, size / 2 + Vector2(-14, 12), "+", HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color("69a9bb"))
		return
	if not show_terrain_badges: return
	var terrain: Dictionary = visual.model.unit.stats.get("adaptability", {})
	for index in range(2):
		var key := "ground" if index == 0 else "space"
		var active: bool = float(terrain.get(key, 0)) >= 90 or index == 0 and float(terrain.get("air", 0)) >= 90
		var badge_width := (60.0 if TranslationServer.get_locale().begins_with("en") else 44.0) if context == 1 else 29.0
		var rect := Rect2(size - Vector2(5 + badge_width * (2 - index) + 3 * (1 - index), 28), Vector2(badge_width, 25))
		var color := Color("9a612e") if index == 0 else Color("704775")
		color.a = 0.95 if active else 0.25
		draw_rect(rect, color); draw_rect(rect, Color("8ca8b8"), false)
		var title := ("地面" if index == 0 else "宇宙") if context == 1 else ("地" if index == 0 else "宇")
		draw_string(font, rect.position + Vector2(0, 18), tr(title), HORIZONTAL_ALIGNMENT_CENTER, badge_width, 13, Color.WHITE if active else Color("72808d"))

func apply_preview_pose() -> void:
	# Preview the authored standing pose rather than the rig binding pose.
	visual.current_pose = visual.pose_for("Common_Standing" if visual.model.animations.has("Common_Standing") else "Common_Idle", 0.0, false)
	visual.last_layer_pose.clear()
	visual.shield_visible = bool(config.get("shield", true))
	visual.apply_pose()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED: queue_redraw()
