extends Control
## Both carriers use a single camera and deployment clock. Pegasus masks
## the rig to its starboard aperture. Zanzibar covers it with the whole hull.
const Entry = preload("res://scripts/components/unit_entry.gd")
const LaunchCutin = preload("res://scripts/ui/launch_cutin.gd")
const Visual = preload("res://scripts/gm_visual.gd")
const Factions = preload("res://scripts/core/faction_rules.gd")
const ZANZIBAR = preload("res://resources/units/ZanzibarClass.tres")
const ZANZIBAR_BODY = preload("res://assets/units/ZanzibarClass/textures/ZanzibarClass_Body_1.png")
const SHIP = preload("res://resources/units/PegasusClass.tres")
const BODY = preload("res://assets/units/PegasusClass/textures/PegasusClass_Body_1.png")
const SIDES = preload("res://assets/units/PegasusClass/textures/PegasusClass_Body_2.png")
const ScaleRules = preload("res://scripts/core/ship_scale.gd")
const SHIP_SCALE := ScaleRules.HULL
const UNIT_SCALE := ScaleRules.MS
const HANGAR := Vector2(157.5, 167.0) * SHIP_SCALE
const DOOR := Vector2(157.5, 40.0) * SHIP_SCALE
const RELEASE := 1.66
# Hull texture pixels. The red surrounds and the black front lip stay fixed.
const SHUTTERS := [Rect2(87, 41, 13, 14), Rect2(151, 41, 13, 14)]
const OPEN_START := 0.82
const OPEN_END := 1.24
const CLOSE_START := RELEASE + 0.32
const CLOSE_END := CLOSE_START + (OPEN_END - OPEN_START)
const REVEAL := 0.22
# The opening extends back into the black recess, not just to the nose.
const DEPTH := (SHUTTERS[1].end.y * SHIP_SCALE - DOOR.y)
const HALF_WIDTH := SHUTTERS[1].size.x * SHIP_SCALE * 0.5
const ICE := Color("aafaff")
const BLUE := Color("4bb8ff")

var age := 0.0
var gate := Node2D.new()
var aperture := ShaderMaterial.new()
var direction := 1.0
var faction := ""
var body: Texture2D = BODY
var mouth := DOOR
var hangar := HANGAR
var rig := Visual.new()
var cutin := LaunchCutin.new()
var wash := ColorRect.new()
var camera_center := Vector2.ZERO
var zoom := 1.0
var travel := 0.0
var space := false
var fired := false
var ignition_sound
var launch_position: Vector2
var aerial: Camera2D
var field_camera: Camera2D
var battlefield: Texture2D
var bounds: Vector2
var masked_layers := {}
var under_hull := Node2D.new()
var over_hull := Node2D.new()
var door_open := 0.0

static func launch_faction(rules: Dictionary, team: int, tags: Array) -> String:
	# UC0079 sides are explicit. In mixed rooms a loan or personal
	# loadout carries its own allegiance.
	if rules.get("faction", false):
		var side := Factions.team_key(rules, team)
		if side in ["EFSF", "ZEON"]: return side
	for tag in tags:
		if tag in ["EFSF", "ZEON"]: return tag
	return ""

func setup(player) -> void:
	z_index = 500
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	texture_filter = TEXTURE_FILTER_NEAREST
	direction = 1.0 if cos(player.facing) >= 0 else -1.0
	faction = launch_faction(Session.room, player.team, player.model.unit.tags)
	add_child(under_hull)
	add_child(over_hull)
	match faction:
		"EFSF":
			name = "PegasusLaunch"
			_mount_guns(SHIP)
		"ZEON":
			name = "ZanzibarLaunch"
			body = ZANZIBAR_BODY
			hangar = body.get_size() * SHIP_SCALE * 0.5
			mouth = Vector2(hangar.x, 0)
			# Every underside and deck mount passes over the departing rig.
			under_hull.z_index = 800
			over_hull.z_index = 801
			_mount_guns(ZANZIBAR)
		_:
			name = "SortieFlyover"
	space = player.in_space
	ignition_sound = player.model.audio.get("boostStart", Catalog.audio.get("boostStart"))
	launch_position = player.position
	_begin_flyover(player.get_parent())
	gate.z_index = 500
	add_child(gate)
	rig.preview_on_land = false
	rig.model = player.visual.model
	rig.weapon_slot = player.slot
	rig.shield_visible = player.shield_hp > 0
	rig.rotation = -PI / 2
	rig.visible = false
	gate.add_child(rig)
	# Override build_model()'s battlefield scale for this camera only.
	rig.scale = Vector2.ONE * UNIT_SCALE
	rig.boosting = true
	rig.moving = true
	rig.update_pose(0)
	for layer in rig.last_texture_paths:
		var path := str(rig.last_texture_paths[layer])
		if not path.is_empty():
			rig.paint_overrides[Visual.PaintRules.part_key(path, layer)] = player.visual._layer_texture(layer, path)
	rig.refresh_layer_textures()
	if faction == "EFSF":
		aperture.shader = preload("res://scripts/ui/pegasus_aperture.gdshader")
		aperture.set_shader_parameter("opening", Vector2(DEPTH, HALF_WIDTH))
		for sprite in rig.sprites.values():
			sprite.material = aperture
	cutin.z_index = 900
	add_child(cutin)
	cutin.setup(player.model.unit, faction, direction < 0)
	wash.mouse_filter = MOUSE_FILTER_IGNORE
	wash.z_index = 1000
	add_child(wash)
	wash.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func _mount_guns(definition: Resource) -> void:
	# Access the ship definition directly. The playable catalog omits WIP
	# units in exports, but this shot still needs the authored hardpoints.
	under_hull.draw.connect(_draw_hull)
	var unit: Dictionary = definition.variant("standard").unit
	var layers := {}
	for layer in unit.layers:
		layers[layer.name] = layer
	var ratio := ScaleRules.rig_factor(unit)
	var middle := body.get_size() * SHIP_SCALE * 0.5
	for mount in unit.vehicleController.turrets:
		if not layers.has(mount.id): continue # concealed missile launchers
		var layer: Dictionary = layers[mount.id]
		var gun := Sprite2D.new()
		gun.name = mount.id
		gun.texture = load(unit.materials.textures[layer.texture])
		gun.position = middle + Vector2(mount.x, -mount.y) * ratio
		gun.rotation = deg_to_rad(mount.idleDir)
		gun.scale = Vector2.ONE * float(layer.scale) * ratio
		gun.show_behind_parent = mount.visual.belowHull
		if mount.visual.belowHull: under_hull.add_child(gun)
		else: over_hull.add_child(gun)

# Render the actual playfield through its existing SubViewport. Keep the
# gameplay camera free to follow the synchronized descent behind the flash.
func _begin_flyover(world) -> void:
	field_camera = world.camera
	battlefield = world.get_viewport().get_texture()
	bounds = Vector2(Session.city.width, Session.city.height)
	for node in world.get_children() + [world.city.coverage]:
		if node is CanvasItem and node != world.city and not (node is CanvasModulate or node is Camera2D):
			# Leave gameplay visibility (including replicated deployment state) alone.
			masked_layers[node] = node.visibility_layer
			node.visibility_layer = 0
	aerial = Camera2D.new()
	aerial.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	world.add_child(aerial)
	aerial.make_current()

func _track_field() -> void:
	if not aerial: return
	if age >= Entry.LAUNCH:
		finish_flyover()
		return
	var view := aerial.get_viewport_rect().size
	var wide := maxf(view.x / (bounds.x * 0.40), view.y / (bounds.y * 0.75))
	var half := view * 0.5 / wide + Vector2.ONE * 2
	var origin := launch_position.clamp(half, bounds - half)
	var t := age / Entry.LAUNCH
	var chase := smoothstep(RELEASE, Entry.LAUNCH, age)
	aerial.zoom = Vector2.ONE * wide * (1.0 + 0.10 * t + 0.35 * chase)
	var margin := view * 0.5 / aerial.zoom + Vector2.ONE * 2
	# Leave room for the supply ship behind the carrier's engines.
	var lead := 0.26 if space else 0.0
	var forward := Vector2(direction * half.x * (lead + 0.26 * t + 0.14 * chase), 0)
	aerial.position = (origin + forward).clamp(margin, bounds - margin)
	aerial.force_update_scroll()

func finish_flyover() -> void:
	for node in masked_layers:
		if is_instance_valid(node): node.visibility_layer = masked_layers[node]
	masked_layers.clear()
	if is_instance_valid(aerial):
		if aerial.is_inside_tree() and aerial.is_current() and is_instance_valid(field_camera) and field_camera.is_inside_tree():
			field_camera.make_current()
			field_camera.force_update_scroll()
		aerial.queue_free()
	aerial = null
	battlefield = null

func _exit_tree() -> void:
	finish_flyover()

func present(time: float) -> void:
	# Ignore small backwards corrections to the shared deployment clock.
	age = maxf(age, time)
	_track_field()
	var dt := age - RELEASE
	# The shuttle rolls the unit into the opening before the engines fire.
	var t := minf(age / RELEASE, 1.0)
	travel = (mouth.y - hangar.y) * (1.0 - t) * (1.0 + 0.24 * t)
	if dt > 0: travel = dt * (176.0 + 360.0 * dt)
	var opening := smoothstep(OPEN_START, OPEN_END, age) - smoothstep(CLOSE_START, CLOSE_END, age) if faction == "EFSF" else 0.0
	if opening != door_open:
		door_open = opening
		under_hull.queue_redraw()
	var dolly := smoothstep(0.36, 1.16, age)
	var chase := smoothstep(RELEASE, 2.08, age)
	var exit := smoothstep(2.30, Entry.LAUNCH, age)
	var middle := body.get_size() * (SHIP_SCALE * 0.5)
	# Frame both doors while they open, then follow the starboard one.
	camera_center = middle + Vector2(0, 20)
	camera_center.x = lerpf(middle.x, mouth.x, smoothstep(1.14, 1.80, age))
	camera_center.y = lerpf(camera_center.y, mouth.y - 30, dolly) - chase * (travel - 30)
	zoom = minf(size.y / 720.0, size.x / 780.0) * (0.775 + 1.65 * dolly + 0.6 * chase)
	if faction.is_empty():
		# Keep the same deployment clock for sides without a carrier.
		camera_center = mouth - Vector2(0, travel + 0.45 * size.x / zoom * (1.0 - smoothstep(0, 1.55, age)))
	camera_center.y += exit * size.x * 0.56 / zoom
	var camera := Transform2D(direction * PI * 0.5, Vector2.ONE * zoom, 0, Vector2.ZERO)
	camera.origin = size * 0.5 - camera.basis_xform(camera_center)
	under_hull.transform = camera
	under_hull.visible = not faction.is_empty() and age < Entry.LAUNCH
	over_hull.visible = under_hull.visible
	over_hull.transform = camera
	gate.transform = camera
	rig.position = mouth - Vector2(0, travel)
	rig.visible = (faction != "EFSF" or age >= OPEN_END) and age < Entry.LAUNCH
	if faction == "EFSF":
		aperture.set_shader_parameter("mouth", gate.to_global(DOOR))
		aperture.set_shader_parameter("forward_scale", direction / zoom)
	if rig.visible:
		rig.clock = age
		rig.update_pose(0)
	if not fired and travel >= 10:
		fired = true
		GameAudio.play_at(ignition_sound, launch_position, launch_position, "Propulsion", 0.85, true)
	cutin.present(age, RELEASE, fired, Entry.LAUNCH)
	var fade := smoothstep(Entry.LAUNCH - 0.27, Entry.LAUNCH, age) - smoothstep(Entry.LAUNCH, Entry.LAUNCH + REVEAL, age)
	wash.color = Color(Color("e5f6ff"), fade) if age > 0.25 else Color(Color.BLACK, 1.0 - smoothstep(0.0, 0.24, age))
	queue_redraw()

func _draw() -> void:
	# Once the flash is opaque, remove the flyover. The wash now fades over
	# the actual descent rather than revealing the catapult a second time.
	if age >= Entry.LAUNCH: return
	_background()
	draw_set_transform_matrix(gate.transform)
	if faction == "EFSF":
		for x in [83.5, 167.5]:
			_plume(Vector2(x, 297) * SHIP_SCALE, 9.3 * SHIP_SCALE, 49 * SHIP_SCALE)
	elif faction == "ZEON":
		for x in [141, 154]:
			_plume(Vector2(x, 231) * SHIP_SCALE, 6 * SHIP_SCALE, 45 * SHIP_SCALE)
		_guidance()
	_unit_exhaust()
	draw_set_transform(Vector2.ZERO)
	_streaks()

func _background() -> void:
	var frame := Rect2(Vector2.ZERO, size)
	draw_texture_rect(battlefield, frame, false)
	if not space:
		draw_rect(frame, Color(0.55, 0.70, 0.82, 0.19 - 0.08 * smoothstep(RELEASE, Entry.LAUNCH, age)))

func _draw_hull() -> void:
	var hull := Rect2(Vector2.ZERO, body.get_size() * SHIP_SCALE)
	under_hull.draw_texture_rect(body, hull, false)
	if faction != "EFSF": return
	under_hull.draw_texture_rect(SIDES, hull, false)
	if door_open <= 0: return
	for hatch: Rect2 in SHUTTERS:
		# The original seven-row leaves slide into the upper and lower
		# edges of the frame. Crop them instead of stretching the panels.
		var p := hatch.position
		var half := hatch.size.y * 0.5
		var remaining := half * (1.0 - door_open)
		under_hull.draw_rect(Rect2(p * SHIP_SCALE, hatch.size * SHIP_SCALE), Color("0b0c14"))
		under_hull.draw_rect(Rect2((p + Vector2(1, 2)) * SHIP_SCALE, Vector2(11, 12) * SHIP_SCALE), Color("1c1d2a"))
		under_hull.draw_rect(Rect2((p + Vector2(2, 3)) * SHIP_SCALE, Vector2(9, 10) * SHIP_SCALE), Color("10111b"))
		for x in [1, 11]:
			under_hull.draw_rect(Rect2((p + Vector2(x, 4)) * SHIP_SCALE, Vector2(1, 8) * SHIP_SCALE), Color("363749"))
		if remaining <= 0: continue
		var panel := Vector2(hatch.size.x, remaining)
		under_hull.draw_texture_rect_region(BODY, Rect2(p * SHIP_SCALE, panel * SHIP_SCALE),
				Rect2(p + Vector2(0, half - remaining), panel))
		under_hull.draw_texture_rect_region(BODY, Rect2((hatch.end - panel) * SHIP_SCALE, panel * SHIP_SCALE),
				Rect2(p + Vector2(0, half), panel))

func _guidance() -> void:
	var extend := smoothstep(0.68, 1.28, age)
	var alpha := extend * (1.0 - smoothstep(RELEASE, RELEASE + 0.40, age))
	if alpha <= 0: return
	# Dashes run out from beneath the nose, in the direction of launch.
	for side in [-1, 1]:
		var start := mouth + Vector2(26 * side, 20)
		var finish := start + Vector2.UP * 212 * extend
		draw_line(start, finish, Color("0b2b31", alpha * 0.65), 2.2)
		draw_line(start, finish, Color("96f7ce", alpha * 0.8), 0.96)
		for i in 7:
			var distance := fmod(age * 90, 30) + i * 30.0
			if distance + 8 > extend * 212: continue
			var p := start + Vector2.UP * distance
			draw_line(p, p + Vector2(-side * 5, -8), Color("baffdf", alpha), 2.0)

func _unit_exhaust() -> void:
	# Keep the jets behind the same bow plane until the backpack clears it.
	var clear := travel / UNIT_SCALE - 8.0 if not faction.is_empty() else 60.0
	if clear <= 0.0: return
	var power := smoothstep(0, 44, clear)
	for side in [-1, 1]:
		var jet := rig.position + Vector2(side * 3.6, 8) * UNIT_SCALE
		var radius := minf(2.3 + 1.3 * power, clear * 0.35)
		_plume(jet, radius * UNIT_SCALE, minf(clear, 12 + 45 * power) * UNIT_SCALE)

func _plume(origin: Vector2, radius: float, length: float) -> void:
	# Subpixel geometry can collapse at the bow as the backpack first clears it.
	if radius < 0.5 or length < 1.0: return
	var end := origin + Vector2.DOWN * length * (0.96 + 0.04 * sin(age * 43))
	for i in 4:
		draw_circle(origin, radius * (1.15 + 0.5 * i), Color(BLUE, 0.12))
	for i in 4:
		var width: Vector2 = Vector2.RIGHT * radius * [1.55, 1.0, 0.65, 0.35][i]
		var color: Color = [Color(BLUE, 0.25), Color(BLUE, 0.65), ICE, Color.WHITE][i]
		var tip := origin.lerp(end, 1.0 - 0.18 * i)
		var neck := origin.lerp(tip, 0.28)
		draw_polygon(PackedVector2Array([origin - width, origin + width, neck + width * 0.8, tip, neck - width * 0.8]), PackedColorArray([color, color, color, Color(color, 0), color]))

func _streaks() -> void:
	var strength := smoothstep(1.26, 2.56, age)
	if strength <= 0: return
	for i in 46:
		var y := fmod(i * 0.61803, 1.0)
		if absf(y - 0.5) < 0.14: continue
		var p := size * Vector2(fposmod(-direction * age * (1.6 + i % 3) + i * 0.347, 1.5) - 0.25, y)
		var tail := p + Vector2(direction * size.y * strength * (0.08 + 0.06 * (i % 5)), 0)
		draw_line(p, tail, Color(ICE, strength * 0.45), 1 + i % 3)
