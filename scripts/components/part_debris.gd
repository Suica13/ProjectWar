extends Node2D

# Store the visible, painted animation frames, never the live rig or its colliders.
# Keep held equipment with its arm. Shields only emit a destruction effect.
const LIMIT := 384
const LIFETIME := 4.0
const FADE := 2.0
var pieces: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)

func capture(actor: WarCombatActor, part: String) -> void:
	var visual := actor.visual
	visual.update_pose(0.0)
	var fragments: Array[Dictionary] = []
	var attachments: Array[Dictionary] = []
	var local_space := global_transform.affine_inverse()
	for layer in visual.active_layers:
		var owner_part: String = actor.parts.layers.get(layer.name, "")
		if actor.broken_parts.has(owner_part): continue
		if layer.name in ["Eye", "Mortar_Eye"] or layer.bone == "Eye": continue
		var shield: bool = layer.has("shieldHitbox") or layer.get("visibleWhen", {}).get("shieldVisible", false)
		if shield or layer.get("shieldMounted", false): continue
		if not part.is_empty() and owner_part != part: continue
		if part.is_empty() and not actor.parts.ejects(owner_part): continue
		var sprite: Sprite2D = visual.sprites[layer.name]
		if not sprite.visible or sprite.texture == null or "Boost" in str(layer.name): continue
		# A live head detaches in its current pose, but its sensor goes dark immediately.
		var name_key: String = layer.name
		if name_key in ["Head", "Mortar_Head"] and visual.sprites.has(name_key + "_Close"):
			name_key += "_Close"
		var art: Sprite2D = visual.sprites[name_key]
		if art.texture == null: continue
		var cell := art.texture.get_size() / Vector2(art.hframes, art.vframes)
		var source := Rect2(Vector2(art.frame_coords) * cell, cell)
		var pose := local_space * sprite.global_transform
		if sprite.flip_h: pose.x *= -1.0
		if sprite.flip_v: pose.y *= -1.0
		var separate: bool = part in ["leftLeg","rightLeg"] and layer.name in ["LeftFoot","RightFoot"]
		var group := attachments if separate else fragments
		group.append({"texture":art.texture, "source":source, "rect":art.get_rect(),
			"pose":pose, "alpha":art.modulate.a, "z":sprite.z_index, "name":name_key, "part":owner_part})
	if fragments.is_empty() and attachments.is_empty(): return
	fragments.sort_custom(func(a,b):return a.z < b.z)
	var origin := to_local(visual.global_position)
	var space := actor.in_space
	if part in ["leftArm","rightArm","leftLeg","rightLeg"]:
		# Fan out in the unit's local axes, even when a walking pose crosses the center.
		var basis := local_space * visual.global_transform
		var side := basis.y.normalized() * (-1.0 if part.begins_with("left") else 1.0)
		var forward := basis.x.normalized()
		var leg := part.ends_with("Leg")
		if not fragments.is_empty():
			_launch(fragments, origin, false, false, space, side + forward * (-0.7 if leg else 0.15))
		if not attachments.is_empty():
			_launch(attachments, origin, false, false, space, side * 0.35 - forward)
	elif not part.is_empty():
		_launch(fragments, origin, false, false, space)
	else:
		for frame in fragments:
			var chassis: bool = frame.part.is_empty() and actor.motor.tank
			var aircraft: bool = frame.name == "Body" and actor.motor.vehicle_type == "aircraft"
			_launch([frame], origin, chassis, aircraft, space)
	if pieces.size() > LIMIT: pieces = pieces.slice(pieces.size() - LIMIT)
	set_process(true)
	queue_redraw()

func _launch(frames: Array, origin: Vector2, heavy: bool, aircraft: bool, space: bool, direction := Vector2.ZERO) -> void:
	var pivot := Vector2.ZERO
	for frame in frames: pivot += frame.pose.origin
	pivot /= frames.size()
	for frame in frames: frame.pose.origin -= pivot
	var outward := pivot - origin
	var angle := outward.angle() + rng.randf_range(-1.0, 1.0) if outward.length_squared() > 4.0 else rng.randf_range(-PI, PI)
	var speed := 0.0 if aircraft and not space else 25.0 if heavy else 100.0
	if not direction.is_zero_approx():
		angle = direction.angle() + rng.randf_range(-0.12, 0.12)
		speed = 150.0
	var spin := deg_to_rad(100.0 if heavy else 60.0) * (-1 if rng.randi() & 1 else 1)
	if space: speed *= 0.6
	pieces.append({"frames":frames, "age":0.0, "start":pivot, "velocity":Vector2.from_angle(angle) * speed,
		"travel":INF if space else (0.25 if heavy else 0.5), "spin":spin, "spin_time":INF if space else 0.25})

func _process(delta: float) -> void:
	for i in range(pieces.size() - 1, -1, -1):
		pieces[i].age += delta
		if pieces[i].age >= LIFETIME + FADE: pieces.remove_at(i)
	if pieces.is_empty(): set_process(false)
	queue_redraw()

func _draw() -> void:
	for piece in pieces:
		var age: float = piece.age
		var center: Vector2 = piece.start + piece.velocity * minf(age, piece.travel)
		var scale_factor := lerpf(1.0, 0.75, age / (LIFETIME + FADE))
		var motion := Transform2D(piece.spin * minf(age, piece.spin_time), Vector2.ONE * scale_factor, 0.0, center)
		var tint := Color(1, 1, 1, clampf((LIFETIME + FADE - age) / FADE, 0.0, 1.0))
		for frame in piece.frames:
			draw_set_transform_matrix(motion * frame.pose)
			draw_texture_rect_region(frame.texture, frame.rect, frame.source, Color(tint, tint.a * frame.alpha))
