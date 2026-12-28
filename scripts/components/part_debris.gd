extends Node2D

# Store the visible, painted animation frames, never the live rig or its colliders.
# Keep held equipment with its arm. Shields only emit a destruction effect.
const LIMIT := 384
const LIFETIME := 4.0
const FADE := 2.0
const EnergySaber = preload("res://scripts/rendering/energy_saber.gd")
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
		var frame := {"texture":art.texture, "source":source, "rect":art.get_rect(),
			"pose":pose, "alpha":art.modulate.a, "z":sprite.z_index, "name":name_key, "part":owner_part}
		if visual.energy_sabers.has(name_key):
			# Keep the painted sheet and its shader animation, never the actor's pose or charge nodes.
			var weapon := Sprite2D.new()
			weapon.texture = art.texture
			weapon.hframes = art.hframes
			weapon.vframes = art.vframes
			weapon.frame = art.frame
			add_child(weapon)
			var blade := EnergySaber.new(weapon,0.0,visual.last_texture_paths[name_key])
			blade.sample(EnergySaber.EXTEND_TIME,false,true)
			frame.emitter = weapon
			frame.replaces_art = true
		elif owner_part != "head" and visual.sensor_leds.has(name_key):
			# Death hides the live LEDs. Reuse the baked mask for this frame, including its paint.
			var source_led: Sprite2D = visual.sensor_leds[name_key]
			if source_led.texture != null:
				var led := Sprite2D.new()
				led.texture = source_led.texture
				led.texture_filter = source_led.texture_filter
				led.material = source_led.material
				add_child(led)
				frame.emitter = led
		group.append(frame)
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
	while pieces.size() > LIMIT: _remove_piece(0)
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
	var piece := {"frames":frames, "age":0.0, "start":pivot, "velocity":Vector2.from_angle(angle) * speed,
		"travel":INF if space else (0.25 if heavy else 0.5), "spin":spin, "spin_time":INF if space else 0.25}
	pieces.append(piece)
	_place(piece)

func _remove_piece(index: int) -> void:
	for frame in pieces[index].frames:
		if frame.has("emitter"): frame.emitter.queue_free()
	pieces.remove_at(index)

func clear() -> void:
	for i in range(pieces.size()-1,-1,-1): _remove_piece(i)
	set_process(false)
	queue_redraw()

func _place(piece: Dictionary) -> void:
	var age: float = piece.age
	var center: Vector2 = piece.start + piece.velocity * minf(age, piece.travel)
	var scale_factor := lerpf(1.0, 0.75, age / (LIFETIME + FADE))
	piece.motion = Transform2D(piece.spin * minf(age, piece.spin_time), Vector2.ONE * scale_factor, 0.0, center)
	piece.opacity = clampf((LIFETIME + FADE - age) / FADE, 0.0, 1.0)
	for frame in piece.frames:
		if not frame.has("emitter"): continue
		var emitter: Sprite2D = frame.emitter
		emitter.transform = piece.motion * frame.pose
		emitter.modulate.a = piece.opacity * frame.alpha

func _process(delta: float) -> void:
	for i in range(pieces.size() - 1, -1, -1):
		pieces[i].age += delta
		if pieces[i].age >= LIFETIME + FADE: _remove_piece(i)
		else: _place(pieces[i])
	if pieces.is_empty(): set_process(false)
	queue_redraw()

func _draw() -> void:
	for piece in pieces:
		for frame in piece.frames:
			if frame.has("replaces_art"): continue
			draw_set_transform_matrix(piece.motion * frame.pose)
			draw_texture_rect_region(frame.texture, frame.rect, frame.source, Color(Color.WHITE, piece.opacity * frame.alpha))
