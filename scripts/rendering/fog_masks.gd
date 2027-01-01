extends SubViewport
## All occluded units share one small alpha atlas. Redraw the poses at 12 Hz,
## then rotate and translate the cached silhouettes at the battle tick rate.
const CELL := 128
const PAD := 6.0
const INTERVAL := 1.0/12.0
var painter := Node2D.new()
var tiles: Dictionary = {}
var _age := INTERVAL
var _units: Array[WarCombatActor] = []
var _columns := 0

func _ready() -> void:
	disable_3d = true
	transparent_bg = true
	world_2d = World2D.new()
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	painter.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(painter)
	painter.draw.connect(_paint)

func capture(units: Array[WarCombatActor], delta: float) -> void:
	if units.is_empty():
		_units.clear()
		tiles.clear()
		_age = INTERVAL
		return
	_age += delta
	if _age < INTERVAL and units == _units: return
	_age = 0.0
	_units.assign(units)
	# Grow geometrically and reuse the allocation when a contact leaves sight.
	if _columns * _columns < units.size():
		_columns = maxi(ceili(sqrt(units.size())), mini(12, _columns * 2))
		size = Vector2i.ONE * (_columns * CELL)
	for unit in _units:
		if unit.presentation_active: continue
		# Dormant replicas skip the normal presentation pass. Sample their
		# current equipment without enabling the real sprite, name or shadow.
		var visual := unit.visual
		visual.weapon_slot = int(unit.clash.slot) if not unit.clash.is_empty() else unit.arsenal.combo_slot if unit.arsenal.melee_active() else unit.slot
		visual.moving = unit.velocity.length_squared() > 4
		visual.boosting = unit.boosting
		visual.guarding = unit.guarding
		visual.update_pose(0.0)
	painter.queue_redraw()
	render_target_update_mode = SubViewport.UPDATE_ONCE

func _paint() -> void:
	tiles.clear()
	for index in _units.size():
		var unit := _units[index]
		if not is_instance_valid(unit): continue
		unit.visual.sync_pose_nodes()
		var parts: Array = unit.visual.shadow_layers
		var bounds := Rect2()
		for part in parts:
			var sprite: Sprite2D = part.sprite
			if sprite.visible and sprite.texture:
				var box := sprite.transform * sprite.get_rect()
				bounds = bounds.merge(box) if bounds.has_area() else box
		if not bounds.has_area(): continue
		# Fit each hull independently, including large ships and long guns.
		var ratio := (CELL - PAD * 2.0) / maxf(bounds.size.x,bounds.size.y)
		var cell := Vector2(index % _columns, floori(float(index) / _columns)) * CELL
		var projection := Transform2D(0, Vector2.ONE * ratio, 0, cell + Vector2.ONE * PAD - bounds.position * ratio)
		var source := Rect2(cell, bounds.size * ratio + Vector2.ONE * (PAD * 2))
		tiles[unit] = [bounds.grow(PAD / ratio), source]
		for part in parts:
			var sprite: Sprite2D = part.sprite
			if not sprite.visible or not sprite.texture: continue
			var frame := sprite.texture.get_size() / Vector2(sprite.hframes,sprite.vframes)
			var uv := sprite.region_rect if sprite.region_enabled else Rect2(Vector2(sprite.frame_coords)*frame,frame)
			var rect := sprite.get_rect()
			if sprite.flip_h: rect.size.x *= -1
			if sprite.flip_v: rect.size.y *= -1
			painter.draw_set_transform_matrix(projection * sprite.transform)
			painter.draw_texture_rect_region(sprite.texture,rect,uv,Color.BLACK)
