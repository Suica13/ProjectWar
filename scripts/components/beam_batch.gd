extends Node2D
## Instanced additive shots and alpha-blended death cels. No nodes per shot.
const COLORS := {
	"Pink": Color("ff78c7"), "Yellow": Color("ffe16b"), "Blue": Color("55ccff"),
	"Green": Color("60ff97"), "Red": Color("ff4940"),
}
# These names are also the values stored by the weapon editor. The empty
# selection leaves an imported weapon's appearance intact.
const BEAM_STYLES := {"beam_gun":"光束枪", "beam_rifle":"光束步枪", "beam_sniper":"光束狙击", "beam_rocket":"光束火箭筒", "beam_magnum":"超大型光束弹"}
const SHELL_STYLES := {"machine":"机枪", "cannon":"加农炮", "shell":"榴弹炮", "rocket":"火箭筒", "missile":"导弹", "kinetic_sniper":"实弹狙击", "railgun":"磁轨炮"}
const ROTARY_FLASH := 6
const KINETIC_SNIPER := 7
const RAILGUN := 8
const MORTAR_FLASH := 9
const SHELL_IDS := {"machine":1, "cannon":2, "shell":3, "rocket":4, "missile":5, "rotary":1, "kinetic_sniper":KINETIC_SNIPER, "railgun":RAILGUN}
const SNIPER_WAKE := 320.0
const RAIL_WAKE := 360.0
const RAIL_LIGHT := Color("ffe3bd")
const ROTARY_SPACING := 0.025
const ROTARY_WAKE := 158.0
const SHELL_ART := {
	"machine":["MG_1",0.25,-10.0], "cannon":["Cannon_1",0.75,-5.0],
	"shell":["Cannon_1",1.0,-5.0], "rocket":["Bazooka_1",1.0,-5.0],
	"missile":["Missile_3",0.65,-5.0], "grenade":["Grenade_1",0.75,-5.0]
}
const STOCK := {
	"res://assets/projectiles/Beam_1.png": Color("ff78c7"),
	"res://assets/projectiles/Beam_1_Yellow.png": Color("ffe16b"),
	"res://assets/projectiles/Beam_2.png": Color("ff78c7"),
	"res://assets/projectiles/Beam_2_Yellow.png": Color("ffe16b"),
	"res://assets/projectiles/Beam_2_Blue.png": Color("55ccff"),
	"res://assets/projectiles/Beam_3.png": Color("ff78c7"),
	"res://assets/projectiles/Beam_3_Yellow.png": Color("ffe16b"),
}
const FLASH_SECONDS := 0.20
const HEAVY_FLASH_SECONDS := 0.28
const FIREBALL_SECONDS := 0.72
const HEAVY_SCALE := Vector2(1.6, 1.68)
const BLOCK_SECONDS := 0.16
const SHELL_HIT_SECONDS := 0.27
const BLAST_SECONDS := 0.62
# The stock barrel mounts were authored behind the sprite tip. Correct only
# presentation, along the barrel axis, without moving the simulated shot.
# World-space distances from authored firing points to the first opaque
# barrel row, measured at equipment scale. No texture readbacks in combat.
const BARREL_ADVANCE := {
	"EF_RX_78_1_BR": 19.24, "EF_RX_78_2_BR": 19.24,
	"EF_BeamSprayGun": 37.96, "EF_BeamGun": 26.65, "EF_BeamSprayGunF": 44.2,
	"EF_GroundTypeBeamRifle": 39.0, "EF_GroundTypeBeamRifle_Blue": 39.0,
	"EF_GroundTypeBeamRifle_LateType": 39.0, "EF_RX_77_2_BR": 0.0,
	"EF_HyperBeamRifle": 14.82, "EF_RGM_79DO_BR": 7.8,
	"ZN_MSM_03_ChestBeam": 17.0, "ZN_MSM_03_ChestBeam_L": 17.0,
	"ZN_ACT_Zaku_BR": 36.4, "ZN_MS_17_BR": 15.6,
}
const WIDTH_SCALE := 0.75
const RIFLE_STRETCH := 1.72
const SNIPER_STRETCH := 2.86
const REACH := 198.0
const LINK_LIMIT := REACH * 2.0
const HALF_HEIGHT := 24.0

# All flash, streak and contact instances share one ordered upload. A caller
# inspecting the mesh before finish (e.g. an editor preview) sees current rows.
const INSTANCE_FLOATS := 16
var _batch := MultiMesh.new()
var _rows := PackedFloat32Array()
var _capacity := 0
var _uploaded := 0
var _burst_limit := 0
var uploads := 0
var batch: MultiMesh:
	get:
		_publish()
		return _batch
var count := 0
var bursts := MultiMesh.new()
var burst_count := 0
var death_cells: Array[Vector2] = []

# Only the strongest visible pulses cast local light. All shots still render
# their own unshaded core and bloom regardless of the lighting budget.
var darkness := 0.0
var lights: Array[PointLight2D] = []
var lights_used := 0
# Compare candidate energies on the CPU. Only winners touch the light nodes,
# avoiding repeated canvas invalidation and engine property reads on volleys.
var light_power := PackedFloat32Array()
var light_tint := PackedColorArray()
var light_pose: Array[Transform2D] = []
var light_beam: Array[bool] = []
var weakest := -1
var lights_shown := 0
const FIRE := Color("ffab57")
const ROUND_LIGHT := preload("res://shaders/combat_falloff.tres")
static var beam_light: ImageTexture

# Bake one soft line with rounded ends. Share it across all batches and
# stretch the middle along the shot instead of stacking lights per projectile.
static func _prepare_beam_light() -> void:
	if beam_light == null:
		var image := Image.create(128, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			var dy := (y - 31.5) / 31.5
			for x in 128:
				var dx := maxf(absf(x - 63.5) - 40.0, 0.0) / 23.5
				var falloff := maxf(0.0, 1.0 - dx * dx - dy * dy)
				image.set_pixel(x, y, Color(1, 1, 1, falloff * falloff * falloff))
		beam_light = ImageTexture.create_from_image(image)

func set_darkness(amount: float, limit: int) -> void:
	darkness = amount
	if amount <= 0.0:
		lights_used = 0
		lights_shown = 0
		for light in lights: light.hide()
		return
	if not lights.is_empty() or DisplayServer.get_name() == "headless": return
	_prepare_beam_light()
	light_power.resize(limit)
	light_tint.resize(limit)
	light_pose.resize(limit)
	light_beam.resize(limit)
	for i in limit:
		var light := PointLight2D.new()
		light.texture = ROUND_LIGHT
		light.hide()
		add_child(light)
		lights.append(light)

func cast_glow(point: Vector2, tint: Color, radius: float, strength: float,
		axis := Vector2.RIGHT, span := 0.0) -> void:
	var power := strength * darkness * tint.a
	if power < 0.025 or lights.is_empty(): return
	var slot := lights_used
	if slot == lights.size():
		if weakest < 0:
			weakest = 0
			for i in range(1, lights_used):
				if light_power[i] < light_power[weakest]: weakest = i
		if power <= light_power[weakest]: return
		slot = weakest
		weakest = -1
	else:
		lights_used += 1
	light_power[slot] = power
	light_tint[slot] = Color(tint, 1.0)
	light_beam[slot] = span > 0.0
	if span > 0.0:
		light_pose[slot] = Transform2D(axis * ((span + radius * 1.2) / 128.0),
			Vector2(-axis.y, axis.x) * (radius / 32.0), point)
	else:
		light_pose[slot] = Transform2D(0.0, point).scaled_local(Vector2.ONE * (radius / 64.0))

static func shot_style(weapon: Dictionary) -> String:
	# Filtered multiplayer snapshots keep projectile data but omit launcher settings.
	if weapon.has("visualFx"): return weapon.visualFx.get("shot","")
	if weapon.get("projectile") is Dictionary: return weapon.projectile.get("fxStyle","")
	return ""

static func charged_rail(weapon: Dictionary) -> bool:
	# Owner hit confirmations can reference the pre-launch spec. Filtered
	# spectators have only the compact projectile definition.
	return weapon.get("visualFx",{}).get("railCharged",false) or weapon.get("projectile",{}).get("railCharged",false)

static func prepare_shot(weapon: Dictionary) -> Dictionary:
	var style := shot_style(weapon)
	if style.is_empty(): return weapon
	# Never mutate the shared template or change flight, collision or damage.
	var result := weapon.duplicate()
	var data: Dictionary = weapon.projectile.duplicate()
	result.projectile = data
	data.fxStyle = style
	if style in ["rotary","kinetic_sniper","railgun"]:
		# One physical round and one instanced wake, also on filtered guests.
		data.erase("trail")
		data.erase("tracer")
		data.texture = "res://assets/projectiles/MG_1.png" if style == "rotary" else "res://assets/projectiles/RailShell_1.png"
		if style == "railgun" and charged_rail(weapon):
			data.railCharged = true
		data.forwardOffset = 0.0
		data.clipAtMuzzle = true
		return result
	# MG rounds already include their streak. Keep the weapon's calibre,
	# muzzle offset and tracer rather than stacking a fixed line on it.
	if style == "machine" and data.get("texture","") == "res://assets/projectiles/MG_1.png":
		return result
	# Some projectiles have a dedicated airframe or a separate ballistic renderer.
	# Preserve the model while replacing the old flash, exhaust and impact.
	var category: String = weapon.get("category","")
	if (style == "missile" and category == "nuke") or (style == "cannon" and (category == "sniper" or weapon.id == "EF_Railgun_79_D_RG" or "Harpoon" in str(data.get("texture","")))) or (style == "machine" and weapon.id == "ZN_MA_06_Leader"):
		data.erase("trail")
		return result
	if SHELL_ART.has(style):
		var art: Array = SHELL_ART[style]
		var texture_path: String = "res://assets/projectiles/" + art[0] + ".png"
		# A stock bazooka round already carries the scale used to place its
		# motor in reduced network snapshots. Only rescale replacement art.
		if style != "rocket" or data.get("texture","") != texture_path: data.scale = art[1]
		data.texture = texture_path
		# Body-mounted cannons already set their offset in UnitWeaponMounts.
		# Applying the stock -5 here puts the round 13 world units behind its flash.
		if weapon.get("calibratedMuzzle",false):
			data.forwardOffset = 0.0
		elif not (style in ["shell","cannon"] and data.get("clipAtMuzzle",false)):
			data.forwardOffset = art[2]
		data.frames = 1
		data.rotation = 0.0
		data.tracer = style == "machine"
		data.spinDegreesPerSecond = 0.0
		data.erase("trail")
		data.erase("lengthScale")
		if style in ["cannon","shell"] and not weapon.has("mortar"): data.clipAtMuzzle = true
	elif BEAM_STYLES.has(style):
		data.erase("sequence")
		var fx: Dictionary = weapon.get("visualFx",{})
		data.scale = float(fx.get("boltScale",1.60 if style=="beam_magnum" else 1.0))
		if fx.has("lengthScale"): data.lengthScale = fx.lengthScale
		elif style == "beam_magnum": data.lengthScale = 1.12
		else: data.erase("lengthScale")
	return result

static func resolved_style(weapon: Dictionary) -> String:
	var style := shot_style(weapon)
	if not style.is_empty(): return style
	if bolt_color(weapon).a > 0:
		if heavy_beam(weapon): return "beam_rocket"
		return "beam_rifle" if long_pulse(weapon) else "beam_gun"
	if weapon.get("category") == "grenade": return "grenade"
	var profile := shell_profile(weapon)
	return str(SHELL_IDS.find_key(profile)) if profile > 0 else ""

# Prefer explicit profiles, then recognise other beam weapons with a blast radius.
static func heavy_beam(weapon: Dictionary) -> bool:
	var style := shot_style(weapon)
	if not style.is_empty(): return style in ["beam_rocket","beam_magnum"]
	if weapon.get("template", "") == "beam_bazooka" or weapon.get("id", "") in ["ZN_BeamBazooka", "AEUG_HML"]:
		return true
	if str(weapon.get("hitEffect", "")).begins_with("Beam_Exp_"): return true
	return weapon.get("type", "") == "beam" and preload("res://scripts/core/weapon_distances.gd").outer(weapon) > 0

static func bolt_color(weapon: Dictionary) -> Color:
	var style := shot_style(weapon)
	if not style.is_empty() and not BEAM_STYLES.has(style): return Color.TRANSPARENT
	var data: Dictionary = weapon.get("projectile", {})
	var path: String = data.get("texture", "")
	var trail: Dictionary = data.get("trail", {})
	if style.is_empty():
		if weapon.get("category", "") not in ["beam_rifle", "beam_gun", "beam_spray", "beam_shotgun", "sniper", "cannon", "bazooka"] and not heavy_beam(weapon):
			return Color.TRANSPARENT
		if not STOCK.has(path) or data.has("tether") or data.get("groundTarget", false): return Color.TRANSPARENT
		if not trail.is_empty() and trail.get("kind", "") != "beam": return Color.TRANSPARENT
	elif trail.get("kind","") != "beam":
		trail = {}
	# Some green/red variants reuse the uncoloured stock projectile.
	var base: Color = STOCK.get(path,COLORS.Pink)
	if path.ends_with("Beam_1.png") or path.ends_with("Beam_2.png") or path.ends_with("Beam_3.png"):
		var hit := str(weapon.get("hitEffect", ""))
		if hit.begins_with("Beam_Hit_") or hit.begins_with("Beam_Exp_"):
			base = COLORS.get(hit.get_slice("_", hit.get_slice_count("_") - 1), base)
		if base == COLORS.Pink:
			for effect in weapon.get("muzzleEffects", []):
				if str(effect).begins_with("Beam_Fire_1_"):
					base = COLORS.get(str(effect).get_slice("_", 3), base)
					break
	var tint := Color.from_string(trail.get("color", ""), base)
	if tint == COLORS.Pink and base != COLORS.Pink: tint = base
	tint = COLORS.get(weapon.get("beamColor", ""), tint)
	return Color(tint, float(data.get("alpha", 1.0)))

static func muzzle_tip(mount: Vector2, angle: float, id: String, category: String = "beam_gun", calibrated: bool = false) -> Vector2:
	if calibrated: return mount
	var fallback := 17.0 if category in ["beam_gun", "beam_rifle"] else 0.0
	return mount + Vector2.from_angle(angle) * float(BARREL_ADVANCE.get(id, fallback))

static func long_pulse(weapon: Dictionary) -> bool:
	var style := shot_style(weapon)
	if not style.is_empty(): return style in ["beam_rifle","beam_sniper","beam_rocket","beam_magnum"]
	return weapon.get("category", "") in ["beam_rifle", "sniper", "cannon", "bazooka"]

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_batch.transform_format = MultiMesh.TRANSFORM_2D
	_batch.use_colors = true
	_batch.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_batch.mesh = quad
	_batch.custom_aabb = AABB(Vector3(-256, -256, -1), Vector3(Session.city.width + 512, Session.city.height + 512, 2))
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/beam_bolt.gdshader")
	mat.set_shader_parameter("magnum_sheet",preload("res://assets/effects/textures/Beam_Magnum_Discharge.png"))
	material = mat

	# Preserve the authored alpha of the explosion sheets, including dark smoke.
	bursts.transform_format = MultiMesh.TRANSFORM_2D
	bursts.use_custom_data = true
	bursts.mesh = quad
	bursts.custom_aabb = _batch.custom_aabb
	var layer := MultiMeshInstance2D.new()
	layer.multimesh = bursts
	layer.material = destruction_material(death_cells)
	layer.show_behind_parent = true
	add_child(layer)

static func destruction_material(cells: Array[Vector2]) -> ShaderMaterial:
	var cel_material := ShaderMaterial.new()
	cel_material.shader = preload("res://shaders/unit_destruction.gdshader")
	for medium in DEATH_ASSETS.size():
		var data: Dictionary = Catalog.effects[DEATH_ASSETS[medium]]
		var sheet: Texture2D = load(data.texture)
		cel_material.set_shader_parameter(DEATH_UNIFORMS[medium], sheet)
		cells.append(Vector2(sheet.get_width() / int(data.frames), sheet.get_height()))
	return cel_material

func _draw() -> void:
	draw_multimesh(_batch, null)

func begin(maximum: int) -> void:
	lights_used = 0
	weakest = -1
	count = 0
	burst_count = 0
	_uploaded = 0
	_burst_limit = maximum

func finish() -> void:
	for i in lights_used:
		var light := lights[i]
		var sheet: Texture2D = beam_light if light_beam[i] else ROUND_LIGHT
		if light.texture != sheet: light.texture = sheet
		light.transform = light_pose[i]
		light.color = light_tint[i]
		light.energy = light_power[i]
		if i >= lights_shown: light.show()
	for i in range(lights_used, lights_shown): lights[i].hide()
	lights_shown = lights_used
	if burst_count != bursts.visible_instance_count:
		bursts.visible_instance_count = burst_count
	_publish()
	if count != _batch.visible_instance_count:
		_batch.visible_instance_count = count

func _publish() -> void:
	if count == _uploaded: return
	if _capacity != _batch.instance_count:
		_batch.visible_instance_count = -1
		_batch.instance_count = _capacity
		_batch.visible_instance_count = 0
		queue_redraw()
	_batch.buffer = _rows
	_uploaded = count
	uploads += 1

# Match Godot's padded 2D basis, RGBA and custom data. Grow with the
# number actually seen, not four times the entire battle roster.
func _instance(pose: Transform2D, tint: Color, state: Color) -> void:
	if count == _capacity:
		_capacity = maxi(16,_capacity*2)
		_rows.resize(_capacity*INSTANCE_FLOATS)
	var i := count*INSTANCE_FLOATS
	_rows[i] = pose.x.x
	_rows[i+1] = pose.y.x
	_rows[i+2] = 0.0
	_rows[i+3] = pose.origin.x
	_rows[i+4] = pose.x.y
	_rows[i+5] = pose.y.y
	_rows[i+6] = 0.0
	_rows[i+7] = pose.origin.y
	_rows[i+8] = tint.r
	_rows[i+9] = tint.g
	_rows[i+10] = tint.b
	_rows[i+11] = tint.a
	_rows[i+12] = state.r
	_rows[i+13] = state.g
	_rows[i+14] = state.b
	_rows[i+15] = state.a
	count += 1

func _emit(center: Vector2, axis: Vector2, size: Vector2, tint: Color, state: Color) -> void:
	var side := Vector2(-axis.y, axis.x)
	_instance(Transform2D(axis * size.x, side * size.y, center),tint,state)

# A short persistence in seconds keeps the same fade timing at different
# muzzle velocities. All distances here are local to the scaled beam.
const WAKE_SECONDS := 0.085
const IMPACT_SECONDS := 0.34
const MAGNUM_IMPACT_SECONDS := 0.50

static func wake_length(speed: float, stretch: float) -> float:
	return minf(REACH, speed * WAKE_SECONDS / stretch)

func bolt(head: Vector2, origin: Vector2, age: float, scale_factor: Vector2, tint: Color,
		particles: bool, speed: float, stopped_for: float = 0.0, heavy: bool = false, magnum: bool = false, sniper: bool = false) -> void:
	var delta := head - origin
	var distance := delta.length()
	if distance < 0.01: return
	var span := distance / scale_factor.x
	# Until release, the tail stays at the muzzle. Once stopped, advance only
	# the tail, leaving a fading trace of the section that has just passed.
	var length := minf(span, REACH)
	var velocity := speed / scale_factor.x
	var shrink := stopped_for * velocity
	var body := maxf(0.0, length - shrink)
	var wake := wake_length(speed, scale_factor.x) if particles else 0.0
	var trail_end := minf(span, length + wake - shrink)
	if trail_end <= 0.0: return
	var direction := delta / distance
	var size := Vector2(trail_end + 18.0, HALF_HEIGHT * 2.0) * scale_factor
	var center := head + direction * ((18.0 - trail_end) * 0.5 * scale_factor.x)
	# Once the tail reaches the target the last trace must also lose intensity.
	if shrink > length:
		tint.a *= 1.0 - (shrink - length) / wake
	if darkness > 0 and body > 0:
		var lit_span := body * scale_factor.x
		var radius := clampf(80.0 * scale_factor.y, 32.0, 105.0)
		cast_glow(head - direction * (lit_span * 0.5), tint, radius,
			(0.88 if heavy else 0.58) * minf(1.0, body / 32.0), direction, lit_span)
	if sniper:
		_emit(center, direction, size, tint, Color(age if particles else -1.0, body, trail_end, 36))
		return
	# Negative extent selects the heavy profile, also with particles disabled.
	_emit(center, direction, size, tint, Color(-1.0-age if magnum else age, body, -trail_end if heavy else trail_end, -wake))

static func impact_duration(data: Dictionary) -> float:
	var burst := IMPACT_SECONDS
	if data.contact:
		if data.get("arc_impact",false): burst = MAGNUM_IMPACT_SECONDS
		elif data.has("fireball"): burst = FIREBALL_SECONDS
	return maxf(burst, data.drain + WAKE_SECONDS)

func impact(point: Vector2, angle: float, age: float, data: Dictionary, particles: bool) -> void:
	var tint: Color = data.tint
	var scale_factor: Vector2 = data.size
	var head := point - Vector2(0, data.elevation)
	if data.stop:
		bolt(head, data.beam_end, data.age + age, scale_factor, tint, particles, data.speed, age, data.get("heavy_body",data.has("fireball")),data.get("magnum_body",false),data.get("sniper_body",false))
	if not data.contact: return
	if data.get("arc_impact",false):
		if age < MAGNUM_IMPACT_SECONDS:
			var t := age / MAGNUM_IMPACT_SECONDS
			if darkness > 0 and t < 0.56:
				cast_glow(head,tint,236,2.45*(1.0-smoothstep(0,0.56,t)))
			# Static phase per contact, independent of frame rate and camera.
			var phase := fposmod(point.x * 0.17 + point.y * 0.31, TAU)
			_emit(head, Vector2.from_angle(angle), Vector2(360,360), tint,
				Color(t, phase, float(particles), 25.0))
		return
	if data.has("fireball"):
		if age < FIREBALL_SECONDS:
			if darkness > 0: cast_glow(head,tint,clampf(data.fireball*1.8,165,390),2.1*(1.0-smoothstep(0.05,0.62,age)))
			_emit(head, Vector2.from_angle(angle), Vector2.ONE * float(data.fireball) * 2.0, tint,
				Color(age / FIREBALL_SECONDS, data.drain / FIREBALL_SECONDS, float(particles), 4.0))
		return
	if age >= IMPACT_SECONDS: return
	if data.get("sniper_impact",false):
		if darkness > 0: cast_glow(head,tint,156,1.98*(1.0-smoothstep(0,0.22,age)))
		_emit(head, Vector2.from_angle(angle), Vector2(212,246) * scale_factor.y / WIDTH_SCALE, tint,
			Color(age / IMPACT_SECONDS, data.drain / IMPACT_SECONDS, float(particles), 37))
		return
	var rifle: bool = data.get("rifle_impact", false)
	if darkness > 0: cast_glow(head,tint,164 if rifle else 121,1.65*(1.0-smoothstep(0,IMPACT_SECONDS,age)))
	var size := (Vector2(216, 204) if rifle else Vector2(152, 144)) * scale_factor.y / WIDTH_SCALE
	_emit(head, Vector2.from_angle(angle), size, tint,
		Color(age / IMPACT_SECONDS, data.drain / IMPACT_SECONDS, float(particles), 22.0 if rifle else 3.0))

func stream_impact(point: Vector2, axis: Vector2, tint: Color, size: float, t: float, major: bool, first: bool, particles: bool) -> void:
	# A brief compressed shock at contact, followed by expanding turbulent plasma.
	# The stream supplies its own core, so leave some headroom in the additive pass.
	if first and t < 0.50:
		_emit(point, axis, Vector2(1.55,1.9)*size, Color(tint*0.62,1.0), Color(t/0.50,0.05,float(particles),22.0))
		if darkness > 0: cast_glow(point,tint,size*1.45,1.7*(1.0-smoothstep(0.0,0.65,t)))
	var energy := 0.73 if major else 0.55
	_emit(point,axis,Vector2(size*0.85,size),Color(tint*energy,1.0),Color(t,0.04,float(particles),4.0))

func flash(point: Vector2, angle: float, age: float, tint: Color, small: bool, particles: bool, heavy: bool = false) -> void:
	scratch.flash(point, angle, tint, small, heavy)
	submit_pulse(scratch, age, particles)

# Physical rounds share the existing instanced effects layer. Profile 1 is
# a compact discharge, 2 a cannon jet, 3 a paired howitzer and 4 a rocket tube.
const ROCKET := 4
const MISSILE := 5
const ROCKET_FLASH_SECONDS := 0.26
const ROCKET_SMOKE_SECONDS := 0.49
const CANNON_FLASH_SECONDS := 0.22
const MG_FLASH_ADVANCE := 4.0
# Stock sprite tip and old authored Y. Respect any user-edited barrel point.
const ROCKET_TIPS := {
	"EF_BalzacBazooka": Vector3(0.5, -28, -11.7647),
	"EF_GroundTypeBazooka": Vector3(0, -35, -11.7647),
	"EF_HypeBazooka": Vector3(-0.5, -33, -12.5),
	"ZN_270mmBazooka": Vector3(1, -27, -15.78947),
	"ZN_270mmBazookaEarly": Vector3(1, -27, -16.66667),
	"ZN_380mmBazooka": Vector3(0.5, -30, -16.66667),
}

static func rocket_flash_point(visual, weapon: Dictionary, fallback: Vector2) -> Vector2:
	if weapon.get("calibratedMuzzle", false): return fallback
	var key := str(weapon.id).trim_suffix("_Lv2").trim_suffix("_ACE")
	if not ROCKET_TIPS.has(key) or visual == null: return fallback
	var muzzle: Dictionary = weapon.get("muzzle", {})
	if not muzzle.get("mounts", []).is_empty(): muzzle = muzzle.mounts[0]
	var tip: Vector3 = ROCKET_TIPS[key]
	if absf(float(muzzle.get("point", {}).get("y", 0)) - tip.z) > 0.01: return fallback
	var layer: String = visual.muzzle_layer(weapon, muzzle)
	if not visual.sprites.has(layer): return fallback
	return visual.sprites[layer].to_global(Vector2(tip.x, tip.y))

static func shell_profile(weapon: Dictionary) -> int:
	var style := shot_style(weapon)
	if not style.is_empty(): return 2 if style == "grenade" else int(SHELL_IDS.get(style,0))
	if weapon.get("type") != "shell": return 0
	match weapon.get("category", ""):
		"machine_gun", "he_machine_gun", "shell_shotgun", "sniper": return 1
		"cannon": return 3 if weapon.get("parameters", {}).get("kind") == "shoulder_cannon" else 2
		"mortar": return 3
		"bazooka": return ROCKET
		"missile": return MISSILE
		"grenade", "bomb": return 2
		"other": return 1
	return 0

static func small_muzzle(weapon: Dictionary, effect: String) -> bool:
	return effect.ends_with("_S") or weapon.get("parameters", {}).get("kind") == "head_vulcan" \
		or weapon.get("template") == "head_vulcan_burst" or str(weapon.get("id", "")).contains("Vulcan")

static func shell_duration(data: Dictionary) -> float:
	if data.has("shell_flash"):
		if data.shell_flash == KINETIC_SNIPER: return 0.24
		if data.shell_flash == RAILGUN: return 0.30 if data.get("rail_charged",false) else 0.23
		if data.shell_flash == ROTARY_FLASH: return ROTARY_SPACING * 3.0
		if data.shell_flash == ROCKET: return ROCKET_SMOKE_SECONDS
		if data.shell_flash == MISSILE: return 0.15
		if data.shell_flash == MORTAR_FLASH: return CANNON_FLASH_SECONDS * 2.5
		if data.shell_flash == 2 or data.shell_flash == 3: return CANNON_FLASH_SECONDS * 2.0
		return 0.165 if data.shell_flash == 1 else 0.22
	if data.get("shell_hit") == KINETIC_SNIPER: return 0.36
	if data.get("shell_hit") == RAILGUN: return 0.54 if data.get("blast_size",0.0) > 0 else 0.42
	if data.get("blast_size", 0.0) <= 0: return SHELL_HIT_SECONDS
	return BLAST_SECONDS * 1.25 if data.get("shell_hit") == ROCKET else BLAST_SECONDS

# Fixed shots keep their local drawing plan in the pooled world effect.
# Network events only carry the original attachment, never rendering state.
class Pulse:
	# The simulation records immutable parameters. Resolve the basis and
	# transformed culling bounds once, when a frame actually needs them.
	var _point: Vector2
	var _size: Vector2
	var _angle: float
	var _pending := false
	var _unculled := false
	var transform: Transform2D:
		get:
			if _pending:
				transform = Transform2D(_angle,_size,0.0,_point)
				_pending = false
			return transform
	var bounds: Rect2:
		get:
			if _unculled:
				bounds = transform * Rect2(-0.5,-0.5,1,1)
				_unculled = false
			return bounds
	var kind: int
	var profile: float
	var tint: Color
	var seconds: float

	func configure(point: Vector2, angle: float, size: Vector2, mode: int, variant: float, duration: float, color: Color = Color.WHITE) -> void:
		_point = point
		_size = size
		_angle = angle
		_pending = true
		_unculled = true
		kind = mode
		profile = variant
		seconds = duration
		tint = color

	func shell(point: Vector2, angle: float, data: Dictionary, duration: float) -> void:
		if data.has("shell_flash"):
			if data.shell_flash == KINETIC_SNIPER:
				configure(point, angle, Vector2(320,204), 28, 0, duration)
				return
			if data.shell_flash == RAILGUN:
				var full: bool = data.get("rail_charged",false)
				# The torus is projected in barrel space by rail_launch.
				configure(point, angle, Vector2.ONE * (202.0 if full else 156.0), 31, float(full), duration)
				return
			if data.shell_flash == ROTARY_FLASH:
				configure(point, angle, Vector2(226, 146), 26, 0, duration)
				return
			var size := Vector2(158, 130) if data.shell_flash == 1 else Vector2(296, 242)
			if data.get("small_muzzle", false): size *= 0.52
			if data.shell_flash == ROCKET: size = Vector2(186, 150)
			if data.shell_flash == MISSILE: size = Vector2(92, 68)
			configure(point, angle, size, 8, data.shell_flash, duration)
		elif data.shell_hit == KINETIC_SNIPER:
			configure(point, angle, Vector2(242,208), 30, 0, duration)
		elif data.shell_hit == RAILGUN:
			var radius := float(data.get("blast_size",0.0))
			var full: bool = data.get("rail_charged",false)
			var extent := radius * 2.0 if radius > 0 else (304.0 if full else 238.0)
			configure(point, angle, Vector2.ONE * extent, 33, 2.0 if radius > 0 else float(full), duration)
		elif data.get("blast_size", 0.0) > 0:
			configure(point, angle, Vector2.ONE * float(data.blast_size) * 2.0, 10, data.shell_hit, duration)
		else:
			var size := Vector2(210, 184) if data.get("cannon_contact", false) else Vector2(144, 124)
			configure(point, angle, size, 9, data.shell_hit, duration)

	func flash(point: Vector2, angle: float, color: Color, small: bool, heavy: bool) -> void:
		if heavy:
			configure(point, angle, Vector2(364, 298), 5, 0, HEAVY_FLASH_SECONDS, color)
		else:
			configure(point, angle, Vector2(245, 192) * (0.68 if small else 1.0), 1, 0, FLASH_SECONDS, color)

var scratch := Pulse.new()

static func prepare_pulse(item: Dictionary) -> void:
	var data: Dictionary = item.attachment
	var pulse: Pulse = item.get("pulse")
	if pulse != null: pulse.kind = 0
	# Attached strikes, multi-pass shield contacts and shrinking beams need live poses.
	if data.is_empty() or data.has("shield_block") or data.has("actor") or data.has("beam_end"): return
	if not (data.has("melee_contact") or data.has("tackle_contact") or data.has("shell_flash") or data.has("shell_hit") or data.has("destruction") or data.has("bolt_tint")): return
	if pulse == null:
		pulse = Pulse.new()
		item.pulse = pulse
	if data.has("melee_contact"):
		pulse.configure(item.position, item.angle - 0.72, Vector2(225, 190), 21, 0, item.duration)
	elif data.has("tackle_contact"):
		pulse.configure(item.position, item.angle, Vector2(222, 202), 20, 0, item.duration)
	elif data.has("destruction"):
		# Conservative bounds include the largest authored frame at its initial scale.
		pulse.configure(item.position, 0, Vector2(600, 930), DEATH_KIND, data.destruction, item.duration)
	elif data.has("bolt_tint"):
		if data.get("sniper_flash",false):
			pulse.configure(item.position,item.angle,Vector2(196,164),35,0,FLASH_SECONDS,data.bolt_tint)
		elif data.get("magnum",false):
			pulse.configure(item.position,item.angle,Vector2(368,344),24,0,HEAVY_FLASH_SECONDS,data.bolt_tint)
		elif data.get("charged_rifle",false):
			pulse.configure(item.position,item.angle,Vector2(246,206),38,0,FLASH_SECONDS,data.bolt_tint)
		else:
			pulse.flash(item.position, item.angle, data.bolt_tint, item.asset.ends_with("_S"), data.get("heavy", false))
	else:
		pulse.shell(item.position - Vector2(0, data.get("elevation", 0)), item.angle, data, item.duration)

func submit_pulse(pulse: Pulse, age: float, particles: bool) -> void:
	if age < 0 or age >= pulse.seconds: return
	var t := age / pulse.seconds
	var pose := pulse.transform
	if pulse.kind == DEATH_KIND:
		destruction(pose.origin, t, int(pulse.profile), particles)
		return
	if pulse.kind == 8 and pulse.profile == ROCKET:
		if particles:
			_instance(pose,Color.WHITE,Color(t,0,0,13))
		if age >= ROCKET_FLASH_SECONDS: return
		t = age / ROCKET_FLASH_SECONDS
	# Exhaust remains visible after the flame has stopped lighting the scene.
	var hot := t
	if pulse.kind == 8 and (pulse.profile == 2 or pulse.profile == 3 or pulse.profile == MORTAR_FLASH):
		hot = minf(1.0,age/CANNON_FLASH_SECONDS)
		if hot >= 1.0 and not particles: return
	if darkness > 0:
		var fade := (1.0-hot)*(1.0-hot)
		var point := pose.origin
		var width := pose.x.length()
		match pulse.kind:
			1, 5, 35, 38: cast_glow(point,pulse.tint,width*0.80,2.0*fade)
			24: cast_glow(point,pulse.tint,width*0.92,2.65*(1.0-smoothstep(0.02,0.80,t)))
			8: cast_glow(point,FIRE,width*0.85,1.6*fade)
			26: cast_glow(point,FIRE,148.0,1.9-1.05*fmod(t*3.0,1.0))
			28, 30: cast_glow(point,FIRE,width*0.68,1.85*fade)
			31, 33: cast_glow(point,RAIL_LIGHT,width*0.83,2.24*fade)
			9: cast_glow(point,FIRE,width*0.67,1.15*fade)
			10: cast_glow(point,FIRE,clampf(width*0.95,145,360),2.45*fade)
			20, 21: cast_glow(point,FIRE,106,fade)
	_instance(pose,pulse.tint,Color(t,pulse.profile,float(particles),pulse.kind))

func shell(point: Vector2, angle: float, age: float, data: Dictionary, particles: bool) -> void:
	scratch.shell(point, angle, data, shell_duration(data))
	submit_pulse(scratch, age, particles)

func tracer(center: Vector2, axis: Vector2, length: float, intensity: float) -> void:
	if darkness <= 0: return
	var tint := Color(FIRE,intensity*darkness)
	_emit(center,axis,Vector2(length+35,32),tint,Color(0,0,0,23))
	cast_glow(center,FIRE,58,0.40*intensity)

# In the same batch slot as the original round. Its nose stops at the real
# hit point and the trailing streaks cannot reach behind the firing position.
func rotary(head: Vector2, axis: Vector2, travel: float, speed: float, underwater: bool) -> void:
	var spacing := minf(64.0, speed * ROTARY_SPACING)
	var span := minf(travel, ROTARY_WAKE + spacing * 2.0)
	if span < 0.1: return
	var strength := 0.47 if underwater else 1.0
	var separation := 3.6 + minf(15.0, travel * 0.032)
	var center := head - axis * (span * 0.5)
	_emit(center, axis, Vector2(span, 60), Color(1,1,1,strength), Color(span, spacing, separation, 27))
	if darkness > 0: cast_glow(center, FIRE, 54.0, 0.44 * strength, axis, span)

func kinetic_round(head: Vector2, axis: Vector2, travel: float, rail: bool, full: bool, underwater: bool) -> void:
	var span := minf(travel, (RAIL_WAKE if full else 244.0) if rail else SNIPER_WAKE)
	if span < 0.1: return
	var center := head - axis * (span * 0.5)
	var strength := 0.47 if underwater else 1.0
	var state := Color(span, travel, float(Session.settings.particles) + (2.0 if full else 0.0), 32 if rail else 29)
	_emit(center, axis, Vector2(span, 56 if rail else 42), Color(1,1,1,strength), state)
	if darkness > 0:
		cast_glow(head-axis*16.0, RAIL_LIGHT if rail else FIRE, 69 if rail else 45, strength*0.72, axis, minf(span,92.0))

func rocket_jet(nozzle: Vector2, axis: Vector2, age: float) -> void:
	var span := 74.0 * smoothstep(0.0, 0.055, age)
	if span > 0.01:
		if darkness > 0: cast_glow(nozzle,FIRE,83,0.65*span/74)
		_emit(nozzle - axis * span * 0.36, axis, Vector2(span, 41), Color.WHITE, Color(age, 0, 0, 16))

const DEATH_KIND := 17
const DEATH_ASSETS := ["Explosion_Ground_1", "Explosion_Water_1", "Explosion_Space_1"]
const DEATH_UNIFORMS := ["ground_sheet", "water_sheet", "space_sheet"]
const REACTION_SECONDS := {"daze":0.32, "stagger":0.55, "stun":0.24}

func destruction(point: Vector2, t: float, medium: int, _particles: bool, secondary := false, angle := 0.0) -> void:
	if t < 0.0 or t >= 1.0: return
	# Resizing clears transforms. Reserve before the first submission only.
	if burst_count == 0 and bursts.instance_count < _burst_limit:
		bursts.instance_count = maxi(16,nearest_po2(_burst_limit))
	medium = clampi(medium, 0, DEATH_ASSETS.size() - 1)
	if darkness > 0:
		var tint := Color("ff85bd") if medium == 2 else Color("96dfff") if medium == 1 else FIRE
		cast_glow(point,tint,185 if secondary else 315,1.9*(1.0-smoothstep(0.10,0.65,t)))
	write_destruction(bursts,burst_count,death_cells[medium],point,t,medium,angle,secondary)
	burst_count += 1

# Ejections use the same interpolated blast sheets in a layer under the escape craft.
static func write_destruction(target: MultiMesh, index: int, cell: Vector2, point: Vector2, t: float, medium: int, angle: float, secondary: bool, factor := 1.0) -> void:
	var data: Dictionary = Catalog.effects[DEATH_ASSETS[medium]]
	var frame: float = float(data.startFrame) + t * (data.endFrame - data.startFrame + 1)
	var opacity := float(data.alpha) * minf(1.0, data.endFrame + 1.0 - frame)
	var size := 3.0 - t if secondary else lerpf(data.scaleFrom, data.scaleTo, t)
	var dimensions := cell * size * 2.6 * factor
	var pose := Transform2D(angle + deg_to_rad(data.rotation + 90.0), dimensions, 0, point)
	target.set_instance_transform_2d(index, pose)
	target.set_instance_custom_data(index, Color(minf(frame, data.endFrame), 3 if secondary else medium, data.frames, opacity))

func electrical(point: Vector2, clock: float, dying: bool, particles: bool, backpack := false) -> void:
	var diameter := 84 if backpack else (176 if dying else 144)
	_emit(point, Vector2.RIGHT, Vector2.ONE * diameter, Color.WHITE, Color(clock, float(dying), float(particles), 18))

func reaction(point: Vector2, t: float, event: String, particles: bool) -> void:
	var strength := 2 if event == "stagger" else 1 if event == "daze" else 0
	_emit(point, Vector2.RIGHT, Vector2.ONE * (154 + 53 * strength), Color.WHITE, Color(t, strength, float(particles), 19))

func tackle(point: Vector2, angle: float, remaining: float, particles: bool) -> void:
	var duration := preload("res://scripts/components/melee_interactions.gd").TACKLE_DURATION
	var axis := Vector2.from_angle(angle)
	_emit(point, axis, Vector2(252, 204), Color.WHITE,
		Color(1.0 - remaining/duration, 0, float(particles), 14.0))

func clash(point: Vector2, angle: float, elapsed: float, particles: bool) -> void:
	_emit(point, Vector2.from_angle(angle), Vector2.ONE * lerpf(212.0,128.0,smoothstep(0.10,0.34,elapsed)), Color.WHITE,
		Color(elapsed, 0, float(particles), 15.0))

func spill(point: Vector2, age: float) -> void:
	if age < 0 or age >= FLASH_SECONDS: return
	_emit(point, Vector2.RIGHT, Vector2(192, 192), Color.WHITE, Color(age / FLASH_SECONDS, 0, 0, 12.0))

func block(point: Vector2, angle: float, age: float, particles: bool) -> void:
	if age < 0 or age >= BLOCK_SECONDS: return
	if darkness > 0: cast_glow(point,FIRE,86,1.0-age/BLOCK_SECONDS)
	_emit(point, Vector2.from_angle(angle), Vector2(126, 116), Color.WHITE,
		Color(age / BLOCK_SECONDS, 0.0, float(particles), 11.0))

func gather(actor: WarCombatActor) -> void:
	# Local jobs have precise timing. Remote presentation jobs only carry locks,
	# so derive the same windup from the replicated attack animation there.
	var job: Dictionary = actor.arsenal.first_pending()
	if job.is_empty(): return
	var slot := int(job.get("slot", actor.slot))
	var weapon: Dictionary = job.payload if job.has("slot") else actor.weapon_data(slot)
	if job.get("charge_elapsed", 0.0) > 0:
		charge(actor, slot, job.charge_elapsed, weapon)
		return
	var tint := bolt_color(weapon)
	if tint.a <= 0: return
	var windup := float(weapon.get("tuning", {}).get("windup", 0))
	if windup <= 0: return
	if not job.has("remaining") and actor.visual.attack_clip != weapon.get("clip", ""): return
	# Queued rounds use real seconds. Remote attack_time uses clip seconds.
	var rate := preload("res://scripts/core/launcher_rules.gd").shooting_speed(weapon)
	windup /= rate
	var remaining := float(job.get("remaining", windup - actor.visual.attack_time / rate))
	var progress := 1.0 - remaining / minf(0.24, windup)
	if progress < 0 or progress >= 1: return
	if slot == actor.arsenal.charge_slot or slot == actor.arsenal.secondary_charge_slot: return
	if heavy_beam(weapon):
		_at_barrel(actor, slot, weapon, Vector2(172, 172), tint, Color(progress * 0.24, progress, float(Session.settings.particles), 6.0))
	else:
		_at_barrel(actor, slot, weapon, Vector2(112, 112), tint, Color(progress, 0.0, float(Session.settings.particles), 2.0))

func charge(actor: WarCombatActor, slot: int, elapsed: float, weapon: Dictionary) -> bool:
	var seconds := maxf(0.01, float(weapon.get("chargeSeconds", 0)))
	var progress := clampf(elapsed / seconds, 0, 1)
	if shot_style(weapon) == "railgun":
		var phase := elapsed - seconds if progress >= 1.0 else elapsed
		_at_barrel(actor, slot, weapon, Vector2(164,116), Color("b0d9ed"), Color(phase,progress,float(Session.settings.particles),34))
		return true
	var tint := bolt_color(weapon)
	if tint.a <= 0: return false
	# Elapsed time continues beyond the ready threshold. No new emitter on loop.
	var size := Vector2.ONE * (196.0 if heavy_beam(weapon) else 144.0)
	_at_barrel(actor, slot, weapon, size, tint, Color(elapsed, progress, float(Session.settings.particles), 7.0 if progress < 1.0 else 6.0))
	return true

# A linked salvo charges all its ports together. Alternating mounts still
# follow the controller's current barrel, just like the eventual shot.
static func charge_ports(weapon: Dictionary) -> int:
	if not weapon.get("simultaneousMounts", false) or weapon.get("symmetricWrist", false) or weapon.has("irradiation"): return 1
	return maxi(1, weapon.get("muzzle", {}).get("mounts", []).size())

func _at_barrel(actor: WarCombatActor, slot: int, weapon: Dictionary, size: Vector2, tint: Color, state: Color) -> void:
	var barrel := int(actor.arsenal.barrels[slot])
	if weapon.get("symmetricWrist",false):
		barrel = int(weapon.get("wrist_barrel",int(actor.broken_parts.has("leftArm"))))
	var ports := charge_ports(weapon)
	for i in ports:
		var origin := actor.visual.displayed_muzzle(actor.visual.muzzle_position(slot, barrel + i))
		var angle := actor.arsenal.launch_bearing(origin, weapon, barrel + i)
		var mount := origin - Vector2(0, actor.elevation)
		var tip := muzzle_tip(mount, angle, weapon.id, weapon.category, weapon.get("calibratedMuzzle", false))
		if darkness > 0: cast_glow(tip,tint,size.x*0.62,0.68*(state.r if state.a == 2 else state.g)/ports)
		_emit(tip, Vector2.from_angle(angle), size, tint, state)
