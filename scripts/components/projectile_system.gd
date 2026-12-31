extends Node2D
const LIMIT := 2400
const BeamBatch = preload("res://scripts/components/beam_batch.gd")
var bolts: BeamBatch
var i_fields: Array = []
var last_draw_clock := -INF
var had_drawables := false
const HammerThrow = preload("res://scripts/rendering/hammer_throw.gd")
var world: WarBattleWorld
var irradiation := preload("res://scripts/components/irradiation_beams.gd").new()
# Active rounds are live state. Dictionaries are only used at the network and
# event boundary, never as the per-pixel or per-tick flight representation.
class Shot:
	const EMPTY_SPEC := {}
	const DEFAULT_INTERCEPT := ["melee","vulcan"]
	var owner: WarCombatActor
	var id: String
	# Only requested by a network host. Frozen definitions may still belong to a
	# worker/anchor when this slot is recycled, so detach instead of clearing.
	var network_key := -1
	var network_spec: Dictionary = EMPTY_SPEC
	var weapon: Dictionary:
		set(value):
			network_key = -1
			if not network_spec.is_empty(): network_spec = EMPTY_SPEC
			weapon = value
			if value.is_empty():
				vulcan = false
				interceptable = false
				return
			# The weapon definition stays constant for the life of this shot,
			# including restored shots and slots reused from the pool.
			vulcan = "vulcan" in str(value.get("category", "")) or value.get("parameters", EMPTY_SPEC).get("kind", "") == "head_vulcan"
			interceptable = "vulcan" in value.get("projectile", EMPTY_SPEC).get("interceptedBy", DEFAULT_INTERCEPT)
	var vulcan := false
	var interceptable := false
	var position: Vector2
	var direction: Vector2
	var start: Vector2
	var destination: Vector2
	var speed: float
	var life: float
	var remaining: float
	var age: float
	var hp: float
	var elevation: float
	var initial_elevation: float
	# Preserve the firing stance even if the shooter moves away from the lip.
	var firing_point := Vector2.INF
	var firing_height := INF
	var fired_airborne := false
	var aim_z := INF

	func reaches(target:WarCombatActor) -> bool:
		if owner.relief == null or fired_airborne or target.UnitEnvironment.airborne(target): return true
		var point := firing_point if firing_point.is_finite() else start
		var z := firing_height if is_finite(firing_height) else maxf(0,owner.relief.ground(point))+initial_elevation-1
		var target_z := owner.relief.combat_height(target)
		if is_finite(aim_z):
			if aim_z >= owner.relief.HIGH_AIR: return false
			# A level shot across a gap must not drop onto a unit below it.
			if target_z < minf(aim_z,z)-owner.relief.STEP or target_z > maxf(aim_z,z)+owner.relief.STEP: return false
		return owner.relief.clear(point,target.position,z,target_z)

	var descent_time: float
	var bomb_height: float
	var flight: float
	var tether_flight: Dictionary
	var trail_clock: float
	var trail_anchor := Vector2.INF
	var trail_style := -1
	var trail_data: Dictionary
	var exhaust_offset := 0.0
	var ground: bool
	var ground_only: bool
	var in_space: bool
	var straight_flight: bool
	var target: Node2D  # Guided shots may also track a grounded training device.
	var pellet_index: int
	var hit_ordinal: int
	var hit_actors := {}
	var shield_hit: bool
	var direct_building: Object
	var client_confirmed: bool
	var art: ShotArt
	var bolt_tint := Color.TRANSPARENT
	var bolt_scale := Vector2.ONE
	var bolt_rifle := false
	var bolt_sniper := false
	var bolt_heavy := false
	var bolt_magnum := false
	var bolt_origin := Vector2.ZERO

	func set_bolt(tint: Color, spec: Dictionary, rifle: bool, origin: Vector2, heavy: bool = false) -> void:
		bolt_heavy = heavy
		# Owner confirmations carry the original visualFx, while reduced
		# replicas carry only the prepared projectile's fxStyle.
		var style := BeamBatch.shot_style(spec) if tint.a > 0 else ""
		bolt_magnum = style == "beam_magnum"
		bolt_sniper = style == "beam_sniper"
		bolt_origin = origin
		bolt_rifle = rifle
		bolt_tint = tint
		if tint.a <= 0: return
		var data: Dictionary = spec.projectile
		var size := maxf(0.01, float(data.get("scale", 1.0)))
		var stretch := BeamBatch.RIFLE_STRETCH if bolt_rifle else 1.0
		if bolt_sniper: stretch = BeamBatch.SNIPER_STRETCH
		bolt_scale = (BeamBatch.HEAVY_SCALE if heavy else Vector2(stretch, BeamBatch.WIDTH_SCALE)) * size
		bolt_scale.x *= maxf(0.01, float(data.get("lengthScale", 1.0)))

	func reset_optional() -> void:
		if not tether_flight.is_empty(): tether_flight = EMPTY_SPEC
		trail_anchor = Vector2.INF
		aim_z = INF
		firing_point = Vector2.INF
		firing_height = INF
		fired_airborne = false
		hit_actors.clear()
		shield_hit = false
		direct_building = null
		client_confirmed = false
		destination = Vector2.ZERO
		flight = 1.0
		bomb_height = 0.0
		descent_time = 0.0
		art = null

	# Decode only known fields. Snapshot extras must never be assigned via
	# Object.set (in particular, they can't supply a script or cached art).
	static func from_record(data: Dictionary) -> Shot:
		var p := Shot.new()
		p.owner = data.get("owner")
		p.id = data.get("id", "")
		p.weapon = data.get("weapon", {})
		p.ground_only = preload("res://scripts/core/launcher_rules.gd").ground_only(p.weapon)
		p.position = data.position
		p.direction = data.direction
		p.speed = data.get("speed", 0.0)
		p.life = data.get("life", 0.0)
		p.age = data.get("age", 0.0)
		p.elevation = data.get("elevation", 1.0)
		p.ground = data.get("ground", false)
		p.destination = data.get("destination", Vector2.ZERO)
		p.flight = data.get("flight", 1.0)
		p.in_space = data.get("in_space", false)
		p.target = data.get("target")
		p.restore_extras(data)
		return p

	func restore_extras(data: Dictionary) -> void:
		remaining = data.get("remaining", speed * life)
		hp = data.get("hp", 0.0)
		start = data.get("start", position)
		firing_point = data.get("firing_point", start)
		firing_height = data.get("firing_height", INF)
		fired_airborne = data.get("fired_airborne", false)
		aim_z = data.get("aim_z", INF)
		initial_elevation = data.get("initial_elevation", elevation)
		descent_time = data.get("descent_time", 0.0)
		bomb_height = data.get("bomb_height", 0.0)
		shield_hit = data.get("shield_hit", false)
		client_confirmed = data.get("client_confirmed", false)
		direct_building = data.get("direct_building")
		hit_ordinal = data.get("hit_ordinal", 0)
		pellet_index = data.get("pellet_index", 0)

var active: Array[Shot] = []
var pool: Array[Shot] = []
# An exceptional barrage may exceed this idle budget. Never evict live rounds.
const MAX_IDLE_SHOTS := 768

func warm_shots(roster: int, deadline: int) -> void:
	var wanted := mini(roster * 2, 160) - active.size()
	while pool.size() < wanted and Time.get_ticks_usec() < deadline:
		pool.append(Shot.new())

func recycle(p: Shot) -> void:
	if pool.size() >= MAX_IDLE_SHOTS: return
	# Drop heavy resources without touching dictionaries retained by worker
	# tasks. Node references do not own their nodes. Keep the shooter valid
	# through the current step's hit callbacks and overwrite on acquisition.
	p.art = null
	p.weapon = Shot.EMPTY_SPEC
	p.trail_data = Shot.EMPTY_SPEC
	p.tether_flight = Shot.EMPTY_SPEC
	pool.append(p)

# Trail vertices and lifetimes change at different rates. Keep immutable
# draw geometry in reusable slots, and compact only the live indices.
class TrailBuffer:
	const CAPACITY := 1600
	var order := PackedInt32Array()
	var life := PackedFloat64Array()
	var starts := PackedVector2Array()
	var ends := PackedVector2Array()
	var alpha := PackedFloat64Array()
	var duration := PackedFloat64Array()
	var angles := PackedFloat64Array()
	var rects: Array[Rect2] = []
	var bounds: Array[Rect2] = []
	var paths: Array[String] = []
	var count := 0

	func _init() -> void:
		order.resize(CAPACITY)
		life.resize(CAPACITY)
		starts.resize(CAPACITY)
		ends.resize(CAPACITY)
		alpha.resize(CAPACITY)
		duration.resize(CAPACITY)
		angles.resize(CAPACITY)
		rects.resize(CAPACITY)
		bounds.resize(CAPACITY)
		paths.resize(CAPACITY)
		for i in CAPACITY: order[i] = i

	func clear() -> void: count = 0
	func is_empty() -> bool: return count == 0
	func size() -> int: return count

	func emit(start: Vector2, end: Vector2, data: Dictionary) -> void:
		var offset := end - start
		if count >= CAPACITY or offset.length_squared() < 0.1: return
		var i := order[count]
		count += 1
		starts[i] = start
		ends[i] = end
		bounds[i] = Rect2(start, Vector2.ZERO).expand(end).grow(1)
		life[i] = float(data.get("lifetime",0.1))
		duration[i] = maxf(0.001, life[i])
		alpha[i] = float(data.get("alpha",0.5))
		paths[i] = data.get("texture","")
		if not paths[i].is_empty():
			var width := float(data.get("width",5))
			angles[i] = offset.angle()
			rects[i] = Rect2(0,-width/2,offset.length(),width)

	func step(delta: float) -> void:
		var kept := 0
		for n in count:
			var i := order[n]
			life[i] -= delta
			if life[i] <= 0: continue
			if kept != n:
				order[n] = order[kept]
				order[kept] = i
			kept += 1
		count = kept

	func start_at(index: int) -> Vector2: return starts[order[index]]

	func paint(canvas: Node2D, trail_bounds: Rect2) -> void:
		var transformed := false
		for n in count:
			var i := order[n]
			if not trail_bounds.intersects(bounds[i]): continue
			var opacity := alpha[i] * life[i] / duration[i]
			if paths[i].is_empty():
				if transformed:
					canvas.draw_set_transform(Vector2.ZERO)
					transformed = false
				canvas.draw_line(starts[i],ends[i],Color(0.85,0.9,0.75,opacity),2.0,true)
			else:
				transformed = true
				canvas.draw_set_transform(starts[i],angles[i])
				canvas.draw_texture_rect(canvas.texture(paths[i]),rects[i],false,Color(1,1,1,opacity))

const GRENADE_TRAIL := {"lifetime":0.35,"alpha":0.5}
var trails: RefCounted = TrailBuffer.new()
var native_query: RefCounted
var _query_roster: Array[WarCombatActor] = []
var managed_styles := false
var dense_shots := true
var cache_shield_shapes := false
# Data shared only inside one battle. Never retain a launcher, owner event or
# target in this cache. Scoped and edited projectile specs replace the entry.
class ShellPlan:
	var original: Dictionary
	var projectile: Dictionary
	var style: String
	var calibrated: bool
	var trail: Dictionary
	var trail_index: int
	var art: ShotArt
	var art_speed: float

var shell_plans := {}

func _shell_plan(w: Dictionary, style: String) -> ShellPlan:
	var id: String = w.id
	var calibrated: bool = w.get("calibratedMuzzle", false)
	var plan: ShellPlan = shell_plans.get(id)
	if plan != null and plan.style == style and plan.calibrated == calibrated and plan.original == w.projectile:
		return plan
	# These two presets depend on the raw projectile, id, style and muzzle
	# correction only. Leave charged, guided, indirect and beam presets alone.
	var prepared := BeamBatch.prepare_shot(w)
	plan = ShellPlan.new()
	plan.original = w.projectile.duplicate(true)
	# Decouple the immutable visual definition from later in-place editor
	# changes, including nested tracer fields shared by the source weapons.
	prepared.projectile = prepared.projectile.duplicate(true)
	plan.projectile = prepared.projectile
	plan.style = style
	plan.calibrated = calibrated
	plan.trail = _flight_trail(prepared, Color.TRANSPARENT, 0.0)
	plan.trail_index = _trail_style(plan.trail, 0.0)
	if shell_plans.size() >= 192: shell_plans.clear()
	shell_plans[id] = plan
	return plan
var grenade_style := -1
var rocket_style := -1
var trail_points := PackedVector2Array()
var trail_indices := PackedInt32Array()
var trail_room := 0
var trail_view: Rect2
var probe_terrain := false
var probe_sight := false
var advance_clear := false
var reuse_shields := false
var flames: Array = []
var tethers: Array = []
var textures: Dictionary = {}
var terrain_ray := PhysicsRayQueryParameters2D.new()
# Most shots only ignore their own headquarters. Roof exits use the scratch ray.
var team_rays := [PhysicsRayQueryParameters2D.new(), PhysicsRayQueryParameters2D.new()]
var exclusion_counts := [-1, -1]
var ray_exclusions: Array[RID] = []
# Separate scratch arrays preserve nested impact / damage event queries.
var ray_candidates: Array[WarCombatActor] = []
var guidance_candidates: Array[WarCombatActor] = []
var rng := RandomNumberGenerator.new()

# Compile the immutable map mask once. A height map takes precedence over
# tiled water, while hand-authored water regions retain their exact boundaries.
var water_mask := PackedByteArray()
var water_columns := 0
var water_rows := 0
var tile_width := 1.0
var tile_height := 1.0
var region_water := false

const Modules = preload("res://scripts/core/weapon_modules.gd")
var modules := preload("res://scripts/components/weapon_deployables.gd").new()

func _ready() -> void:
	add_child(modules)
	add_child(irradiation)
	material = preload("res://shaders/unlit_canvas.tres")
	var map: Dictionary = Session.city
	if map.has("waterTileMask"):
		water_columns = int(map.columns)
		water_rows = int(map.rows)
		tile_width = float(map.tileWidth)
		tile_height = float(map.tileHeight)
		var mask: String = map.waterTileMask
		if mask.contains("1"): water_mask = mask.to_ascii_buffer()
	else:
		region_water = not map.get("waterRegions", []).is_empty()
	if not world.headless_worker:
		mortar_layer = Node2D.new()
		mortar_layer.name = "MortarFlight"
		mortar_layer.z_index = 450 # Above units and combat effects, below nameplates.
		# Shell and smoke receive the same daylight tint as the terrain.
		mortar_layer.use_parent_material = false
		add_child(mortar_layer)
		mortar_layer.draw.connect(_draw_mortar_flight)
		bolts = BeamBatch.new()
		add_child(bolts)
	dense_shots = not "--classic-crowd" in OS.get_cmdline_user_args()
	reuse_shields = not "--uncached-shields" in OS.get_cmdline_user_args()
	const Backend = preload("res://scripts/core/battle_backend.gd")
	var managed_trails := Backend.create("WarTrailBuffer", "--script-trails")
	if managed_trails != null:
		trails = managed_trails
		managed_styles = true
		grenade_style = trails.style_index(GRENADE_TRAIL)
		rocket_style = trails.style_index(ROCKET_TRAIL)
	native_query = Backend.create("WarProjectileQuery", "--script-projectiles")
	if native_query != null:
		native_query.bind_output(ray_candidates)
		if native_query.has_method("cache_teams"): native_query.cache_teams(dense_shots)
		cache_shield_shapes = dense_shots and reuse_shields and native_query.has_method("remember_shield")
		batch_flights = not "--single-flight" in OS.get_cmdline_user_args()
		filter_volleys = batch_flights and native_query.has_method("probe_segment") and not "--legacy-volleys" in OS.get_cmdline_user_args()
		probe_terrain = native_query.has_method("probe") and not "--full-terrain-rays" in OS.get_cmdline_user_args()
		advance_clear = native_query.has_method("probe_flight") and not "--script-flight" in OS.get_cmdline_user_args()
		if probe_terrain:
			native_query.set_terrain(world.city.shot_cells, world.city.grid.region.size.x, world.city.CELL)
			probe_sight = not "--engine-sight" in OS.get_cmdline_user_args()
			get_tree().node_added.connect(_check_terrain_body)

func _check_terrain_body(node: Node) -> void:
	# The map is built before this system. Dynamic obstacles are not part of
	# the static coverage mask, so resume full ray tests for custom battles.
	if node is PhysicsBody2D and not node is WarCombatActor and node.get_world_2d() == get_world_2d():
		probe_terrain = false
		probe_sight = false
		get_tree().node_added.disconnect(_check_terrain_body)

func fire(actor, origin: Vector2, direction: Vector2, weapon: Dictionary) -> void:
	if Modules.blocked(weapon,actor): return
	var thrown := Launcher.Throws.applies(weapon)
	var item := Launcher.Throws.item(weapon)
	if item:
		# Also support unsaved editor drafts that bypass catalog normalization.
		weapon = weapon.duplicate()
		Launcher.Throws.configure(weapon)
	elif weapon.has("delivery") and Modules.kind(weapon) in Modules.LAUNCHERS:
		modules.launch(actor,origin,direction,weapon)
		return
	if weapon.has("melee_stage") or weapon.get("type", "") == "melee" and not weapon.get("projectile", {}).has("tether"):
		melee(actor, direction, weapon)
		return
	if weapon.has("irradiation"):
		irradiation.start(actor,origin,direction,weapon)
		return
	if weapon.has("flame"):
		if weapon.has("fireEffect"):world.asset_effect(str(weapon.fireEffect),origin,direction.angle(),actor==world.player,false)
		flames.append({"owner": actor, "weapon": weapon, "age": 0.0, "pulses": 0, "hits": {}, "position": origin, "direction": direction, "fx": 0.0})
		GameAudio.play_at(weapon.get("sound", ""), origin, world.player.position, "Sfx", 1.0, actor == world.player)
		return
	if active.size() >= LIMIT or not weapon.has("projectile"): return
	var plan: ShellPlan
	if weapon.has("visualFx"):
		var style_name: String = weapon.visualFx.get("shot","")
		if dense_shots and (style_name == "machine" or style_name == "rotary") \
				and not thrown and not weapon.has("mortar") and not weapon.has("airBomb") \
				and not weapon.has("delivery") and not weapon.get("charged",false) \
				and float(weapon.projectile.get("trackingSeconds",0)) <= 0:
			plan = _shell_plan(weapon, style_name)
			# The outer dictionary is mutable and belongs to this discharge only.
			weapon = weapon.duplicate()
			weapon.projectile = plan.projectile
		else:
			weapon = BeamBatch.prepare_shot(weapon)
	var data: Dictionary = weapon.projectile
	if data.has("tether"):
		var tether := {"owner": actor, "weapon": weapon, "age": 0.0, "angle": direction.angle()}
		tether.launch = origin - Vector2(0, actor.elevation)
		tether.limit = float(weapon.tuning.range)
		tethers.append(tether)
	var count := Launcher.Throws.count(weapon) if thrown else maxi(1, int(weapon.get("pellets", 1)))
	# All pellets share the launch rules, including the range before speed
	# variation. Keep the per-pellet random draws in their original order.
	var spread := float(data.get("spreadAngle", 0))
	var bearing := direction.angle()
	var variation := float(data.get("speedVariation", 0))
	var tuning: Dictionary = weapon.get("tuning", {})
	var speed := float(tuning.get("speed", 1000))
	var lifetime := preload("res://scripts/core/launcher_rules.gd").flight_lifetime(weapon)
	var distance := speed * lifetime
	var ground: bool = thrown or data.get("groundTarget", false) or weapon.has("mortar") or weapon.has("airBomb")
	var guidance = null
	if float(data.get("trackingSeconds", 0)) > 0:
		guidance = weapon.guidance_target if weapon.has("guidance_target") else actor.arsenal.guided_target(int(weapon.get("runtime_slot", -1)))
	var tint := Color.TRANSPARENT if plan != null else BeamBatch.bolt_color(weapon)
	var shell_profile := 1 if plan != null else BeamBatch.shell_profile(weapon)
	var rifle := tint.a > 0 and BeamBatch.long_pulse(weapon)
	var heavy := tint.a > 0 and BeamBatch.heavy_beam(weapon)
	var flash_origin:Vector2 = actor.visual.displayed_muzzle(origin)
	var tip := Vector2.ZERO
	if tint.a > 0:
		tip = BeamBatch.muzzle_tip(flash_origin - Vector2(0, actor.elevation), bearing, weapon.id, weapon.category, weapon.get("calibratedMuzzle", false))
	var exhaust := _exhaust_offset(data) if shell_profile == BeamBatch.ROCKET else 0.0
	var trail := plan.trail if plan != null else _flight_trail(weapon, tint, exhaust)
	var style := plan.trail_index if plan != null else _trail_style(trail, exhaust)
	var wire := Modules.kind(weapon) == "wire"
	var ground_only := thrown or weapon.has("mortar")
	var straight: bool = not ground and guidance == null and not wire
	if wire: modules.wires = true
	for unused in range(count):
		var angle := bearing + deg_to_rad(rng.randf_range(-spread, spread))
		var p: Shot = Shot.new() if pool.is_empty() else pool.pop_back()
		p.reset_optional()
		p.set_bolt(tint, weapon, rifle, tip, heavy)
		p.position = origin
		p.direction = Vector2.from_angle(angle)
		p.owner = actor
		p.speed = speed * (1 + rng.randf_range(-1, 1) * variation)
		p.remaining = distance
		p.life = lifetime
		p.age = 0.0
		p.weapon = weapon
		if data.has("tether"): p.tether_flight = tethers.back()
		p.ground_only = ground_only
		p.hit_ordinal = 0
		p.id = weapon.id
		p.pellet_index = unused
		p.target = guidance
		p.in_space = actor.in_space
		p.elevation = actor.elevation
		p.initial_elevation = actor.elevation
		if actor.relief != null:
			p.firing_point = origin if weapon.has("module_child") else actor.position
			p.firing_height = actor.relief.combat_height(actor)
			p.fired_airborne = actor.UnitEnvironment.airborne(actor)
		p.trail_clock = 0.0
		p.trail_anchor = origin - Vector2(0, actor.elevation)
		p.trail_style = style
		p.trail_data = trail
		p.exhaust_offset = exhaust
		p.hp = float(data.get("hp", 0))
		p.ground = ground
		p.straight_flight = straight
		if not ground and actor.elevation != 1.0:
			p.descent_time = maxf(0.2, minf(1, float(tuning.get("range", 1500)) / maxf(1, p.speed)))
		p.start = origin
		if ground:
			var target: Vector2 = weapon.get("runtime_ground_target", actor.order_target)
			if thrown:
				target = Launcher.Throws.destination(actor,weapon,target,unused)
			else:
				if target == Vector2.ZERO: target = origin + direction * distance
				# Aimed shells use the cursor for fuse range, not a second yaw override.
				if not Launcher.independent_landing(weapon):
					target = origin + direction * origin.distance_to(target)
				target = origin + (target - origin).limit_length(float(weapon.get("mortar", {}).get("range", weapon.tuning.get("range", 1500))))
			if weapon.has("mortar"):
				# The firing client and host must resolve the same scatter for this shell.
				var scatter := rng
				if weapon.has("owner_event"):
					scatter = RandomNumberGenerator.new()
					scatter.seed = hash([actor.actor_id, int(weapon.owner_event), unused])
				target += Vector2.from_angle(scatter.randf() * TAU) * sqrt(scatter.randf()) * float(weapon.mortar.get("radius", 225))
			p.destination = target
			p.flight = maxf(0.1, origin.distance_to(target) / maxf(1, p.speed))
			if weapon.has("mortar"):
				p.flight = Launcher.mortar_duration(weapon.mortar, p.flight)
			# Grenade fuse is independent of touchdown; other ground shots retain impact timing.
			if thrown and p.in_space: p.flight *= 2.0
			if item or weapon.get("parameters", {}).get("kind", "") != "grenade": p.life = p.flight
			elif thrown: p.life = maxf(p.life,p.flight)
			if weapon.has("mortar"):
				p.speed = origin.distance_to(target) / p.flight
				_place_mortar(p)
		if weapon.has("airBomb"):
			var height := maxf(0, actor.elevation - 3)
			var gravity := float(weapon.airBomb.get("gravity", 50))
			p.flight = maxf(0.01, sqrt(2 * height / gravity)); p.life = p.flight
			p.destination = origin + actor.velocity * p.flight; p.bomb_height = height
		# Ground-target shots travel toward the resolved destination, not the
		# independently sampled muzzle/spread bearing. Keep rendering in sync.
		if ground and not weapon.has("mortar") and p.start.distance_squared_to(p.destination) > 0.0001:
			p.direction = p.start.direction_to(p.destination)
		if data.get("explodeAtTarget",false) and not ground:
			var point:Vector2=weapon.get("runtime_ground_target",actor.order_target)
			p.direction = direction
			p.remaining = minf(distance, origin.distance_to(point))
		if actor.relief != null and p.straight_flight and not p.fired_airborne and not data.get("noCollision",false):
			p.aim_z = actor.aim_altitude if is_finite(actor.aim_altitude) else actor.relief.ground(actor.order_target)
			p.remaining = actor.relief.shot_range(origin,p.direction,p.remaining,p.firing_height,p.aim_z)
		active.append(p)
	if weapon.has("visualFx") and (tint.a > 0 or shell_profile > 0 or weapon.visualFx.get("fire","") != ""):
		_profile_flash(actor,weapon,flash_origin,bearing,tip,tint,shell_profile,heavy)
	elif weapon.has("fireEffect"):
		world.asset_effect(str(weapon.fireEffect),flash_origin,bearing,actor==world.player,false)
	else:
		for effect in weapon.get("muzzleEffects", []):
			var beam_flash: bool = tint.a > 0 and (str(effect).begins_with("Beam_Fire_1_") or heavy and str(effect).begins_with("Beam_Charge_"))
			var shell_flash: bool = shell_profile > 0 and (str(effect).begins_with("MG_Fire_") or str(effect).begins_with("BZ_Fire_") or str(effect).begins_with("Mortar_Subdued_BZ_Fire_") or effect in ["Cannon_Fire_1", "Sniper_Fire_135mm"])
			if beam_flash or shell_flash:
				_profile_flash(actor,weapon,flash_origin,bearing,tip,tint,shell_profile,heavy,effect)
			else:
				world.asset_effect(effect, flash_origin, bearing, actor == world.player)
	GameAudio.play_at(weapon.get("sound", ""), origin, world.player.position, "Sfx", 1.0, actor == world.player)

func _profile_flash(actor, weapon: Dictionary, origin: Vector2, bearing: float, tip: Vector2, tint: Color, profile: int, heavy: bool, source := "") -> void:
	# Authored events supply their original sound. Explicit presets render one
	# procedural flash and use the weapon's firing sound.
	var style: String = weapon.visualFx.get("fire","") if weapon.has("visualFx") else ""
	if style == "none": return
	var embedded := not source.is_empty()
	if tint.a > 0:
		if style in ["beam","beam_sniper","beam_rocket","beam_magnum"]: heavy = style in ["beam_rocket","beam_magnum"]
		if not embedded:
			var events: Array = weapon.get("muzzleEffects",[])
			var small: bool = weapon.get("category","") in ["remote","beam_shotgun","machine_gun"] or (not events.is_empty() and str(events[0]).ends_with("_S"))
			source = "Beam_Fire_1_Pink_S" if small and Catalog.effects.has("Beam_Fire_1_Pink_S") else "Beam_Fire_1_Pink"
		var flash_data := {"bolt_tint":tint,"heavy":heavy}
		if style=="beam_sniper" or (style.is_empty() and BeamBatch.shot_style(weapon)=="beam_sniper"):
			flash_data.sniper_flash = true
		if style=="beam_magnum" or (style.is_empty() and BeamBatch.shot_style(weapon)=="beam_magnum"):
			flash_data.magnum = true
		if weapon.get("charged",false) and not heavy and (weapon.get("category")=="beam_rifle" or BeamBatch.shot_style(weapon)=="beam_rifle"):
			flash_data.charged_rifle = true
		world.asset_effect(source,tip,bearing,actor == world.player,embedded,flash_data)
		return
	if not embedded and style.is_empty() and weapon.get("category") in ["grenade","bomb"]: return
	profile = BeamBatch.SHELL_IDS.get(style,1 if style == "small" else profile)
	var point := origin - Vector2(0,actor.elevation)
	var flash := {"shell_flash":profile}
	if profile in [2,3] and (weapon.has("mortar") or weapon.get("category")=="mortar"):
		flash.shell_flash = BeamBatch.MORTAR_FLASH
	if profile == BeamBatch.RAILGUN or profile == BeamBatch.KINETIC_SNIPER:
		# Fixed flashes don't follow the actor. Peers only need a sound lookup.
		flash.shooter = actor.actor_id
		flash.slot = int(weapon.get("runtime_slot",actor.slot))
	if profile == BeamBatch.RAILGUN and BeamBatch.charged_rail(weapon):
		flash.rail_charged = true
	if profile == 1 and (not embedded or weapon.get("category") in ["machine_gun","he_machine_gun"]):
		point += Vector2.from_angle(bearing) * float(weapon.get("flashAdvance", BeamBatch.MG_FLASH_ADVANCE))
		if style == "rotary" or style.is_empty() and BeamBatch.shot_style(weapon) == "rotary":
			flash.shell_flash = BeamBatch.ROTARY_FLASH
			flash.actor = actor.actor_id
			flash.slot = int(weapon.get("runtime_slot", actor.slot))
		elif style == "small" or style.is_empty() and BeamBatch.small_muzzle(weapon,source): flash.small_muzzle = true
	elif profile == BeamBatch.ROCKET:
		point = BeamBatch.rocket_flash_point(actor.visual,weapon,point)
	if not embedded: source = "MG_Fire_1_S" if profile == 1 else "BZ_Fire_1"
	world.asset_effect(source,point,bearing,actor == world.player,embedded,flash)

func find_target(actor, origin: Vector2, direction: Vector2):
	var target = null
	var best := INF
	world.spatial.query_into(guidance_candidates, origin, 3200)
	for candidate in guidance_candidates:
		if candidate.team == actor.team: continue
		var offset: Vector2 = candidate.position - origin
		if offset.normalized().dot(direction) < 0.6: continue
		if offset.length_squared() < best:
			best = offset.length_squared(); target = candidate
	return target

func melee_wall_contact(origin:Vector2, direction:Vector2, building:Dictionary, reach:float) -> Vector2:
	var nearest: Vector2 = world.city.building_contact(building,origin)
	if origin.distance_to(nearest) > reach: return Vector2.INF
	if origin.distance_to(nearest) > 40 and direction.dot(origin.direction_to(nearest)) < cos(1.2): return Vector2.INF
	terrain_ray.from = origin; terrain_ray.to = nearest + origin.direction_to(nearest) * 2; terrain_ray.collision_mask = 1; terrain_ray.exclude = []
	var obstruction := world.get_world_2d().direct_space_state.intersect_ray(terrain_ray)
	if not obstruction.is_empty() and obstruction.collider != building.body: return Vector2.INF
	return nearest

func melee(actor, direction: Vector2, weapon: Dictionary) -> void:
	if world.network != null and world.network.melee.remote_actor(actor):
		if not actor.arsenal.clash_finishing() or not weapon.get("clash_finisher", false): return
	var local_hit: bool = world.network != null and world.network.melee.local_actor(actor)
	actor.invulnerable = 0
	var stage: Dictionary = weapon.get("melee_stage", {})
	var hit_ids: Dictionary = weapon.get("hit_ids", {})
	var reach := (float(weapon.get("tuning", {}).get("range", 140)) * 1.35 + 32) * 0.9 * 0.90
	reach *= float(stage.get("sweepScale",1.0))
	if world.strategic != null: world.strategic.melee(actor,direction,reach,hit_ids,weapon)
	# Once the unit hit budget is spent, keep testing structures and
	# interceptable rounds without running another actor query or ray cast.
	var limit := int(stage.get("maxTargets", 2))
	var origin: Vector2 = actor.position
	var team: int = actor.team
	var shock := Modules.kind(weapon) == "shock"
	const NONE := []
	var targets: Array = world.spatial.nearby_damage(origin, reach + 40) if hit_ids.size() < limit else NONE
	for victim: WarCombatActor in targets:
		if hit_ids.size() >= limit: break
		if victim.team == team or hit_ids.has(victim.actor_id): continue
		var distance := origin.distance_to(victim.position)
		if distance > reach + 38: continue
		if not shock and distance > 81 and direction.dot(origin.direction_to(victim.position)) < cos(1.2): continue
		if not actor.UnitEnvironment.melee_contact(actor, victim) or not world.line_clear(origin, victim.position): continue
		if not weapon.get("special_finisher", false):
			if world.melee_system.try_counter(victim, actor): return
			if world.melee_system.try_clash(actor, victim): return
		hit_ids[victim.actor_id] = true
		var payload := weapon.duplicate()
		if not weapon.get("special_finisher", false):
			var components := {}
			for kind in weapon.get("damageComponents", {}): components[kind] = float(weapon.damageComponents[kind]) * float(stage.get("strikes", 1))
			payload.damageComponents = components
			payload["damageProfile"] = {"direct": {"dp": float(stage.get("dpDamage", weapon.get("nativePayload", {}).get("DpDamage", 0))) * float(stage.get("strikes", 1))}}
		if local_hit:
			world.network.melee.hit(actor, victim, payload, victim.position)
			continue
		victim.apply_weapon_hit(payload, actor.position, actor)
		if float(weapon.get("clash_knockback", 0)) > 0:
			victim.knockback = actor.position.direction_to(victim.position) * float(weapon.clash_knockback)
			if world.network != null: world.network.events.append(["impulse", victim.actor_id, victim.knockback])
		world.weapon_impact(weapon,victim.position,0.0,actor==world.player)
	for building in world.city.nearby_buildings(actor.position,reach):
		var key := "building:" + str(building.body.get_meta("building_id"))
		if building.hp <= 0 or hit_ids.has(key) or (building.owner == actor.team and world.city.protected_structure(building)): continue
		var nearest:=melee_wall_contact(actor.position,direction,building,reach)
		if not nearest.is_finite(): continue
		hit_ids[key] = true
		var payload := weapon.duplicate()
		if not weapon.get("special_finisher", false):
			var components: Dictionary = weapon.get("damageComponents", {}).duplicate()
			for kind in components: components[kind] *= float(stage.get("strikes", 1))
			payload.damageComponents = components
		if local_hit:
			world.network.melee.hit(actor, null, payload, nearest, str(building.body.get_meta("building_id")))
			continue
		world.city.damage_building(building.body, payload, actor)
		world.weapon_impact(weapon,nearest,0.0,actor==world.player)
	for projectile in active:
		if projectile.owner.team == team or projectile.position.distance_to(origin) > reach: continue
		if "melee" in projectile.weapon.projectile.get("interceptedBy", NONE): projectile.remaining = 0

# Large salvos share a broad phase. Indices remain stable while iterating
# backwards. The first impact invalidates all remaining open segments.
var open_segments: PackedByteArray
var segment_paths := PackedVector4Array()
var segment_lengths := PackedFloat64Array()
var segment_owners := PackedInt32Array()
var snapshot_valid := false
var batch_flights := true
var filter_volleys := false
var volley_active := false
var local_contacts := true

func _check_flights(delta: float) -> void:
	var count := active.size()
	segment_paths.resize(count)
	segment_lengths.resize(count)
	segment_owners.resize(count)
	for i in count:
		var p := active[i]
		segment_paths[i] = Vector4(p.position.x, p.position.y, p.direction.x, p.direction.y)
		segment_lengths[i] = p.speed * delta if p.straight_flight else 0.0
		segment_owners[i] = p.owner.actor_id
	open_segments = native_query.open_flights(segment_paths, segment_lengths, segment_owners)

# Keep mutable records in the script that owns hit, expiry and network events.
# Passing an entire Dictionary to managed code for each bullet is expensive.
func advance_flight(shot: Shot, delta: float, clear: bool = false, flat_dry := false) -> int:
	if shot.life <= delta: return 0
	var travel := float(shot.speed) * delta
	if travel <= 0 or travel >= shot.remaining: return 0
	var start: Vector2 = shot.position
	var end: Vector2 = start + shot.direction * travel
	if not clear:
		var status: int
		if volley_active and shot.tether_flight.is_empty():
			status = native_query.probe_segment(start,end,shot.direction,travel,shot.owner.team)
		else:
			status = native_query.probe_flight(start, end, travel, shot.owner.actor_id)
		if status != 1: return status
	shot.position = end
	shot.age += delta
	shot.life -= delta
	shot.remaining -= travel
	shot.trail_clock += delta
	shot.shield_hit = false
	if not flat_dry or shot.elevation != 1.0 or shot.initial_elevation > 1.0: _update_altitude(shot,delta)
	return 1

const EnvironmentRules := preload("res://scripts/components/unit_environment.gd")
# Both flight paths use the same height. XY collision and weapon ranges stay
# planar. The snapshot already carries elevation, including mid-transition.
func _surface_elevation(point:Vector2) -> float:
	if world != null and world.city != null and world.city.relief != null:
		return minf(0.0,world.city.relief.ground(point))+1.0
	if not water_mask.is_empty():
		var x := floori(point.x/tile_width)
		var y := floori(point.y/tile_height)
		if x >= 0 and y >= 0 and x < water_columns and y < water_rows and water_mask[y*water_columns+x] == 49:
			return 1.0+EnvironmentRules.SHALLOW
	elif region_water and EnvironmentRules.water_at(Session.city,point):
		return 1.0+EnvironmentRules.SHALLOW
	return 1.0

func _update_altitude(p: Shot, delta: float) -> void:
	if p.in_space: return
	if p.initial_elevation > 1.0:
		if p.descent_time <= 0.0:
			p.descent_time = maxf(0.2,minf(1,float(p.weapon.tuning.get("range",1500))/maxf(1,p.speed)))
		var t := minf(1,p.age/p.descent_time)
		if t < 1.0:
			p.elevation = lerpf(p.initial_elevation,1,t)
			return
	p.elevation = move_toward(minf(1,p.elevation),_surface_elevation(p.position),delta*160.0)

# Accumulate in emission order, including grenades. Crossing the language
# boundary once per tick avoids constructing a managed wrapper per segment.
const ROCKET_TRAIL := {"kind":"smoke", "texture":"res://assets/effects/trails/RocketTrailLine_1.png",
	"lifetime":0.55, "alpha":0.88, "width":24.0}

static func _exhaust_offset(data: Dictionary) -> float:
	# Bazooka_1 ends four texels aft of its pivot. Rail shells have no motor.
	if data.get("texture") != "res://assets/projectiles/Bazooka_1.png": return 0.0
	return (4.0 * float(data.get("scale", 1)) * float(data.get("lengthScale", 1)) - float(data.get("forwardOffset", 0))) * 2.6

# A continuous pale tracer, instead of stretching the shell sprite into
# disconnected stamps. Both trajectory modes feed the same trail buffer.
const CANNON_TRAIL := {"lifetime":0.19, "alpha":0.83}
const MISSILE_TRAIL := {"kind":"smoke","texture":"res://assets/effects/trails/RocketTrailLine_1.png",
	"lifetime":0.31,"alpha":0.54,"width":10.0}
# Thin continuous strokes keep the individual curves legible in dense pod salvos.
const AMS_TRAIL := {"kind":"smoke","texture":"res://assets/effects/trails/RocketTrailLine_1.png",
	"lifetime":0.95,"alpha":1.0,"width":4.0}
const NO_TRAIL := {}

func _flight_trail(weapon: Dictionary, tint: Color, exhaust: float) -> Dictionary:
	var data: Dictionary = weapon.projectile
	if world.headless_worker or tint.a > 0: return NO_TRAIL
	if exhaust > 0: return ROCKET_TRAIL
	var style := BeamBatch.shot_style(weapon)
	if style == "railgun" or style == "kinetic_sniper": return NO_TRAIL
	if style == "missile":
		return AMS_TRAIL if weapon.get("id","") == "EF_GP_03D_MSL_AMS" else MISSILE_TRAIL
	if style in ["shell","cannon"] and not weapon.has("mortar") and not weapon.has("airBomb"):
		return CANNON_TRAIL
	# Interest-limited snapshots omit type but carry the projectile art.
	if weapon.get("category") == "cannon" and weapon.get("type", "shell") == "shell" and not weapon.has("mortar") and not weapon.has("airBomb") and data.get("trail", {}).get("kind", "shell") == "shell":
		return CANNON_TRAIL
	return data.get("trail",NO_TRAIL)

func _trail_style(trail: Dictionary, exhaust: float) -> int:
	if not managed_styles or trail.is_empty(): return -1
	return rocket_style if exhaust > 0 else trails.style_index(trail)

func _shot_trail(p: Shot, previous: Vector2) -> void:
	var trail := p.trail_data
	var end := p.position
	if p.exhaust_offset > 0:
		var shift := p.direction * p.exhaust_offset
		end -= shift
		previous -= shift
	end.y -= p.elevation
	previous.y -= p.elevation
	if is_same(trail, CANNON_TRAIL):
		var shift := p.direction * float(p.weapon.projectile.get("forwardOffset", 0)) * 2.6
		end += shift
		previous += shift
	if trail.get("kind") == "smoke" or is_same(trail, CANNON_TRAIL):
		# Trail sampling runs slower than physics. Join consecutive samples,
		# but don't draw long lines when returning from offscreen.
		if p.trail_clock < 0.1 and p.trail_anchor.is_finite():
			previous = p.trail_anchor
		p.trail_anchor = end
	p.trail_clock = 0
	_queue_trail(previous, end, p.trail_style, trail)

func _queue_trail(start: Vector2, end: Vector2, style: int, data: Dictionary) -> void:
	if start.distance_squared_to(end) < 0.1: return
	trail_room -= 1
	if managed_styles:
		trail_points.append(start)
		trail_points.append(end)
		trail_indices.append(style)
	else:
		trails.emit(start, end, data)

func prepare_grid() -> void:
	var grid := world.spatial
	if grid.native_grid != null:
		native_query.prepare_grid(grid.native_grid)
		return
	# Array equality compares the ordered actor references in-engine.
	# Avoid marshalling the entire roster through .NET every physics tick.
	if _query_roster != grid.actors:
		_query_roster.assign(grid.actors)
		native_query.bind_actors(_query_roster)
	native_query.prepare(grid.heads, grid.next_actor, grid.columns, grid.living.size(), grid.CELL_SIZE)

# Shared by projectile simulation and AI. Consume immediately, as the rays are reused.
func terrain_query(shooter: WarCombatActor, team: int, start: Vector2, end: Vector2) -> PhysicsRayQueryParameters2D:
	var query: PhysicsRayQueryParameters2D = terrain_ray
	var friendly: Array = world.city.friendly_base_rids(team)
	if shooter.has_meta("roof_exit"):
		ray_exclusions.assign(friendly)
		for body in shooter.get_meta("roof_exit"): ray_exclusions.append(body.get_rid())
		query.exclude = ray_exclusions
	elif team == 0 or team == 1:
		query = team_rays[team]
		# HQ destruction can shorten this array during the same step.
		if exclusion_counts[team] != friendly.size():
			query.exclude = friendly
			exclusion_counts[team] = friendly.size()
	else:
		query.exclude = friendly
	query.from = start
	query.to = end
	query.collision_mask = 1
	return query

var scope_probe := Shot.new()

# Trace the nominal scoped path using the same terrain exceptions, cliff
# limits and enemy hit volumes as a straight shot. No simulation or damage.
func scope_endpoint(actor: WarCombatActor, origin: Vector2, cursor: Vector2) -> Vector2:
	var distance := origin.distance_to(cursor)
	if distance < 0.001: return cursor
	var direction := (cursor-origin)/distance
	var probe: Shot
	if actor.relief != null and not actor.UnitEnvironment.airborne(actor):
		probe = scope_probe
		probe.owner = actor
		probe.firing_point = origin
		probe.firing_height = actor.relief.combat_height(actor)
		probe.aim_z = actor.relief.ground(cursor)
		distance = actor.relief.shot_range(origin,direction,distance,probe.firing_height,probe.aim_z)
	if distance <= 0: return origin
	var end := origin + direction*distance
	var query := terrain_query(actor,actor.team,origin,end)
	var wall := world.get_world_2d().direct_space_state.intersect_ray(query)
	if not wall.is_empty():
		end = wall.position
		distance = origin.distance_to(end)
	for enemy: WarCombatActor in world.actors:
		if enemy.team == actor.team or enemy.exploded or enemy.awaiting_deployment: continue
		var offset := enemy.position-origin
		var forward := offset.dot(direction)
		var lateral := offset.cross(direction)
		if forward < -100 or forward > distance+100 or absf(lateral) > 100: continue
		if probe != null and not probe.reaches(enemy): continue
		if enemy.shield_hp > 0 and not enemy.visual.shield_layers.is_empty():
			var fraction := shield_ray(enemy,origin,end)
			if fraction <= 1: distance = minf(distance,origin.distance_to(end)*fraction)
		var chord2 := enemy.hit_radius_squared-lateral*lateral
		if chord2 < 0: continue
		var chord := sqrt(chord2)
		if forward+chord >= 0: distance = minf(distance,maxf(0,forward-chord))
	return origin+direction*distance

# z(t) = z0 + vz*t - g*t²/2. Solve vz from the authored time of flight
# so the shell lands on the confirmed point without changing salvo timing.
const Launcher = preload("res://scripts/core/launcher_rules.gd")
# Stretch time without changing the arc or the barrel's launch angle.
const MORTAR_GRAVITY := 160.0 * Launcher.MORTAR_SPEED_SCALE * Launcher.MORTAR_SPEED_SCALE

static func _mortar_height(p: Shot, seconds: float) -> float:
	if p.in_space: return p.initial_elevation
	return (p.flight - seconds) * (p.initial_elevation / p.flight + 0.5 * MORTAR_GRAVITY * seconds)

static func _place_mortar(p: Shot) -> void:
	var seconds := p.flight if p.life <= 0.0 else clampf(p.age, 0.0, p.flight)
	var span := p.destination - p.start
	p.position = p.start.lerp(p.destination, seconds / p.flight) if seconds < p.flight else p.destination
	p.elevation = _mortar_height(p, seconds)
	var vz := 0.0 if p.in_space else MORTAR_GRAVITY * (0.5 * p.flight - seconds) - p.initial_elevation / p.flight
	var tangent := span / p.flight + Vector2.UP * vz
	if not tangent.is_zero_approx(): p.direction = tangent.normalized()
	p.remaining = maxf(0.0, p.life) * p.speed

func step(delta: float) -> void:
	modules.step(delta)
	for i in range(fading_smoke.size() - 1, -1, -1):
		var remnant := fading_smoke[i]
		remnant.age += delta
		if remnant.age >= remnant.flight + SMOKE_LIFETIME:
			fading_smoke.remove_at(i)
			recycle(remnant)
	for index in range(tethers.size() - 1, -1, -1):
		var tether: Dictionary = tethers[index]
		tether.age += delta
		var spec: Dictionary = tether.weapon.projectile.tether
		var extension := float(tether.weapon.tuning.range) / float(tether.weapon.tuning.speed)
		if tether.owner.hp <= 0 or tether.age >= extension + float(spec.hold) + float(spec.retract): tethers.remove_at(index)
	_step_flames(delta)
	if world.is_authority: _intercept(delta)
	var space := get_world_2d().direct_space_state if not active.is_empty() else null
	exclusion_counts.fill(-1)
	if not irradiation.streams.is_empty(): irradiation.step(delta)
	var particles: bool = not world.headless_worker and Session.settings.particles and not active.is_empty()
	if particles:
		trail_room = TrailBuffer.CAPACITY - trails.size()
		trail_view = world.render_rect.grow(200)
	var flat_dry := water_mask.is_empty() and not region_water and world.city.relief == null
	var batch := native_query != null and active.size() >= 8
	# A guest can receive a whole volley that only needs visual flight.
	# Build the broad phase only if there is a local shot to resolve.
	if batch and not world.is_authority:
		batch = false
		for shot in active:
			if not shot.ground and world.network.owners.local(shot.owner):
				batch = true
				break
	if batch:
		prepare_grid()
	var fast: bool = batch and advance_clear and world.is_authority and (world.strategic == null or world.strategic.devices.is_empty())
	volley_active = fast and filter_volleys and probe_terrain
	snapshot_valid = fast and not volley_active and batch_flights and probe_terrain and active.size() >= 32
	if snapshot_valid: _check_flights(delta)
	for index in range(active.size() - 1, -1, -1):
		var p: Shot = active[index]
		var flight := 0
		var check_field: bool = not i_fields.is_empty() and p.weapon.get("type","")=="beam" and not p.weapon.has("trueDamage")
		if fast and probe_terrain and p.straight_flight and not check_field:
			var previous: Vector2 = p.position
			flight = advance_flight(p, delta, snapshot_valid and open_segments[index] != 0, flat_dry)
			if flight == 1:
				if particles and p.trail_clock > 0.025 and trail_room > 0 and not p.trail_data.is_empty() and trail_view.has_point(p.position):
					_shot_trail(p, previous)
				continue
		if p.life <= 0:
			var intercepted := p.hp <= 0 and float(p.weapon.projectile.get("hp",0))>0
			if intercepted and p.weapon.has("warhead"):
				if remote_owner_shot(p): world.network.owners.intercepted(p)
			elif p.weapon.get("type", "") != "melee": impact(p, null, p.position)
			active.remove_at(index); recycle(p); continue
		var shooter: WarCombatActor = p.owner
		var simulate_contact: bool = world.is_authority or world.network.owners.local(shooter)
		var weapon: Dictionary = p.weapon
		var data: Dictionary = weapon.projectile
		p.age += delta; p.life -= delta
		if p.ground:
			var previous_visual := visual_position(p)
			if weapon.has("mortar"):
				var previous_ground := p.position
				_place_mortar(p)
				var defense = world.ground_defense
				if defense!=null and not defense.interceptors.is_empty() and defense.intercept_mortar(p,previous_ground,previous_visual):
					active.remove_at(index)
					recycle(p)
					continue
			else:
				p.position = p.start.lerp(p.destination, clampf(p.age / p.flight, 0, 1))
			if not p.in_space and not weapon.has("mortar") and not weapon.has("airBomb"):
				var landing := _surface_elevation(p.destination)
				p.elevation = lerpf(p.initial_elevation,landing,clampf(p.age/maxf(p.flight,0.01),0,1))
			if Launcher.Throws.applies(weapon):
				if particles and trail_room > 0 and trail_view.has_point(p.position):
					_queue_trail(previous_visual, visual_position(p), grenade_style, GRENADE_TRAIL)
			elif particles and is_same(p.trail_data, CANNON_TRAIL) and trail_room > 0 and trail_view.has_point(p.position):
				_queue_trail(previous_visual, visual_position(p), p.trail_style, p.trail_data)
			if weapon.has("airBomb"): p.elevation = maxf(0, float(p.bomb_height) - 0.5 * float(weapon.airBomb.get("gravity", 50)) * p.age * p.age)
			if p.life <= 0:
				if weapon.has("mortar") and particles and world.presentation_contains(p.destination, 390):
					# The live Shot is pooled immediately after impact.
					var remnant: Shot = Shot.new() if pool.is_empty() else pool.pop_back()
					remnant.start = p.start
					remnant.destination = p.destination
					remnant.initial_elevation = p.initial_elevation
					remnant.in_space = p.in_space
					remnant.flight = p.flight
					remnant.age = p.age
					fading_smoke.append(remnant)
				impact(p, null, p.start)
				active.remove_at(index); recycle(p)
			continue
		if p.target != null and world.strategic != null and world.strategic.remaining > 0:
			var field = world.strategic
			var next := p.position + p.direction * minf(p.remaining,p.speed*delta)
			if field.crosses_field(p.position,next):
				p.target = null
		if weapon.has("delivery") and Modules.kind(weapon)=="wire":
			var slot := shooter.weapon_ids.find(weapon.id)
			if slot>=0 and shooter.hp>0 and not shooter.arsenal.damage_blocked(slot):
				var aim: Vector2 = p.target.position if is_instance_valid(p.target) and p.target.hp>0 else shooter.order_target
				if (aim-p.position).dot(p.direction)>0:
					p.direction = Vector2.from_angle(rotate_toward(p.direction.angle(),p.position.angle_to_point(aim),float(data.get("homingTurnRate",2.8))*delta))
		elif is_instance_valid(p.target) and p.target.hp > 0 and p.age < float(data.get("trackingSeconds", 0)):
			var angle := rotate_toward(p.direction.angle(), p.position.direction_to(p.target.position).angle(), float(data.get("homingTurnRate", 0)) * delta)
			p.direction = Vector2.from_angle(angle)
		var start: Vector2 = p.position
		var travel := minf(float(p.remaining), float(p.speed) * delta)
		var direction: Vector2 = p.direction
		var end: Vector2 = start + direction * travel
		var team := shooter.team
		var collide: bool = simulate_contact and not data.get("noCollision", false)
		const EMPTY := {}
		var terrain: Dictionary = EMPTY
		var test_terrain := collide
		if collide and flight == 2:
			# The straight-flight probe already populated ray_candidates.
			test_terrain = false
		elif collide and batch and probe_terrain:
			test_terrain = native_query.probe(ray_candidates, start, end, travel)
		elif collide and batch: native_query.nearby(ray_candidates, (start + end) / 2, travel / 2 + 80)
		elif collide: world.spatial.query_into(ray_candidates, (start + end) / 2, travel / 2 + 80, true)
		else: ray_candidates.clear()
		if test_terrain:
			var query := terrain_query(shooter, team, start, end)
			terrain = space.intersect_ray(query)
		var best: float = start.distance_to(terrain.position) if not terrain.is_empty() else travel + 1
		var victim = null
		p.shield_hit = false
		var hits: Dictionary = p.hit_actors
		if collide and check_field:
			for field in i_fields:
				var unit: WarCombatActor = field.actor
				if unit.team==team or hits.has(unit.actor_id) or not p.reaches(unit): continue
				var stop: float = field.intercept(start,direction,travel,p.remaining)
				if stop < best:
					best=stop
					victim=unit
		for candidate in ray_candidates:
			if candidate.exploded or candidate.team == team or hits.has(candidate.actor_id): continue
			if p.ground_only and candidate.UnitEnvironment.airborne(candidate): continue
			if shooter.relief != null and not p.reaches(candidate): continue
			if candidate.shield_hp > 0 and not candidate.visual.shield_layers.is_empty():
				var shield_fraction := shield_ray(candidate, start, end, reuse_shields)
				if shield_fraction <= 1 and shield_fraction * travel < best:
					best = shield_fraction * travel; victim = candidate; p.shield_hit = true
			var offset: Vector2 = start - candidate.position
			var b: float = offset.dot(direction)
			var squared := offset.length_squared()
			var radius_squared: float = candidate.hit_radius_squared
			if not p.tether_flight.is_empty():
				var factor := float(data.get("hitRadiusMultiplier", 1.0))
				radius_squared *= factor * factor
			var discriminant := b * b - squared + radius_squared
			if discriminant < 0: continue
			var chord := sqrt(discriminant)
			var distance := maxf(0, -b - chord)
			if distance <= travel and distance < best and (squared <= radius_squared or -b + chord >= 0):
				best = distance; victim = candidate; p.shield_hit = false
		var device = null
		if collide and world.strategic != null and not world.strategic.devices.is_empty():
			var contact: Array = world.strategic.ray(start,direction,minf(best,travel+0.001))
			device = contact[0]
			if device != null:
				best = contact[1]
				p.shield_hit = false
		p.position = start + direction * minf(best, travel)
		if not flat_dry or p.elevation != 1.0 or p.initial_elevation > 1.0: _update_altitude(p,delta)
		p.remaining -= travel
		p.trail_clock += delta
		if particles and p.trail_clock > 0.025 and trail_room > 0 and not p.trail_data.is_empty() and trail_view.has_point(p.position):
			_shot_trail(p, start)
		if device != null:
			if not world.is_authority:
				world.network.owners.queue_hit(shooter,p,null,p.position,false,device.actor_id)
			elif not remote_owner_shot(p):
				device.strike(shooter,weapon)
				impact(p,null,start)
			p.remaining = 0
		elif victim != null or not terrain.is_empty():
			if not terrain.is_empty() and victim == null:
				p.direct_building = terrain.collider
				if world.is_authority and not remote_owner_shot(p): world.city.damage_building(terrain.collider, weapon, p.owner)
			impact(p, victim, start)
			if victim!=null and not p.shield_hit:
				p.hit_actors[victim.actor_id]=true;p.hit_ordinal+=1
				if p.hit_ordinal<maxi(1,int(weapon.get("penetrationCount",1))):
					p.remaining+=maxf(0,travel-best);p.position+=p.direction*0.1
				else:p.remaining=0
			else:p.remaining=0
		elif (p.life <= 0 or p.remaining <= 0) and weapon.get("type", "") != "melee":
			impact(p, null, start)
		if p.remaining <= 0 or p.life <= 0:
			if not p.tether_flight.is_empty():
				p.tether_flight.limit = p.start.distance_to(p.position)
			active.remove_at(index); recycle(p)
	shield_boxes.clear()
	volley_active = false
	if batch: native_query.finish()
	if not trail_indices.is_empty():
		trails.emit_batch(trail_points, trail_indices)
		trail_points.clear()
		trail_indices.clear()
	trails.step(delta)

func restore_snapshot(data: Dictionary) -> void:
	_present_restored(Shot.from_record(data), data)

# Read the wire columns directly. Remote visuals are replaced each sample,
# so reuse the normal flight pool instead of allocating a merged Dictionary
# and a new RefCounted for every bullet on every client.
func restore_row(row: Array, owner: WarCombatActor, weapon: Dictionary, target: Node2D, in_space: bool, extra: Dictionary) -> void:
	var shot: Shot = Shot.new() if pool.is_empty() else pool.pop_back()
	shot.reset_optional()
	shot.owner = owner
	shot.id = row[1]
	shot.weapon = weapon
	if Modules.kind(weapon)=="wire": modules.wires=true
	shot.ground_only = preload("res://scripts/core/launcher_rules.gd").ground_only(weapon)
	shot.position = row[2]
	shot.direction = row[3]
	shot.speed = row[4]
	shot.age = row[5]
	shot.life = row[6]
	shot.elevation = row[7]
	shot.ground = row[8]
	shot.destination = row[9]
	shot.flight = row[10]
	shot.in_space = in_space
	shot.target = target
	shot.restore_extras(extra)
	shot.straight_flight = false
	shot.trail_clock = 0.0
	shot.exhaust_offset = 0.0
	shot.bolt_tint = Color.TRANSPARENT
	shot.bolt_scale = Vector2.ONE
	shot.bolt_heavy = false
	shot.bolt_magnum = false
	shot.bolt_sniper = false
	shot.bolt_rifle = false
	shot.bolt_origin = Vector2.ZERO
	_present_restored(shot, extra)

func _present_restored(shot: Shot, data: Dictionary) -> void:
	if shot.in_space and shot.weapon.has("mortar") and shot.flight > 0: _place_mortar(shot)
	_restore_bolt(shot, data)
	# Reduced interest snapshots omit weapon type, but retain category and art.
	var style := BeamBatch.shot_style(shot.weapon)
	if (style == "rocket" or style.is_empty() and shot.weapon.get("category") == "bazooka") and shot.bolt_tint.a <= 0:
		shot.exhaust_offset = _exhaust_offset(shot.weapon.projectile)
	shot.trail_data = _flight_trail(shot.weapon, shot.bolt_tint, shot.exhaust_offset)
	shot.trail_style = _trail_style(shot.trail_data, shot.exhaust_offset)
	active.append(shot)

func _restore_bolt(shot: Shot, data: Dictionary) -> void:
	var tint: Color = data.bolt_tint if data.has("bolt_tint") else BeamBatch.bolt_color(shot.weapon)
	if tint.a > 0:
		var tip: Vector2 = data.bolt_origin if data.has("bolt_origin") else BeamBatch.muzzle_tip(
			shot.start - Vector2(0, shot.initial_elevation), shot.direction.angle(), shot.id, shot.weapon.category, shot.weapon.get("calibratedMuzzle", false))
		shot.set_bolt(tint, shot.weapon, BeamBatch.long_pulse(shot.weapon), tip,
			data.bolt_heavy if data.has("bolt_heavy") else BeamBatch.heavy_beam(shot.weapon))

func remote_owner_shot(p: Shot) -> bool:
	return not p.weapon.has("mortar") and not p.weapon.has("module_child") and world.network != null and world.is_authority and p.owner.owner_peer > 0 and p.owner.owner_peer != LobbyClient.peer_id and not p.client_confirmed

func impact(record, victim, source: Vector2) -> void:
	snapshot_valid = false
	var p: Shot = Shot.from_record(record) if record is Dictionary else record
	if record is Dictionary: _restore_bolt(p, record)
	# Direct fire changes the shooter and target. Area effects, destruction
	# and special payloads can affect arbitrary actors: discard the entire view.
	var local_hit: bool = volley_active and local_contacts and victim != null and p.straight_flight \
		and victim.hp > 0 and victim.sfs_unit.is_empty() and victim.cargo == null \
		and not p.weapon.has("warhead") and not p.weapon.has("delivery") \
		and preload("res://scripts/core/weapon_distances.gd").outer(p.weapon) <= 0
	if local_hit:
		shield_boxes.erase(victim)
		shield_boxes.erase(p.owner)
		native_query.invalidate_contact(victim.actor_id, victim)
		native_query.invalidate_contact(p.owner.actor_id, p.owner)
	else:
		if volley_active: native_query.invalidate_volley()
		shield_boxes.clear()
	if Launcher.Throws.item(p.weapon):
		# Landing is host-authoritative. Predicted item flights never report hits.
		if world.is_authority:
			modules.fields.spawn(p.owner,p.weapon,p.destination,p.weapon.delivery,true)
		return
	if not world.is_authority:
		if not p.weapon.has("mortar") and world.network.owners.local(p.owner): world.network.owners.queue_hit(p.owner,p,victim,p.position,p.shield_hit)
		return
	if remote_owner_shot(p): return
	var weapon: Dictionary = preload("res://scripts/core/developer_weapon_rules.gd").attenuate(p.weapon,int(p.hit_ordinal))
	var ground_only := p.ground_only
	if not modules.fields.zones.is_empty(): weapon = modules.fields.attenuate(weapon,p.start,p.position)
	if weapon.has("warhead"): modules.fields.spawn(p.owner,weapon,p.position,weapon.warhead,ground_only)
	if ground_only and victim != null and victim.UnitEnvironment.airborne(victim): victim = null
	if victim != null and not p.reaches(victim): victim = null
	if victim != null:
		victim.apply_weapon_hit(weapon, source, p.owner, p.shield_hit)
		if local_hit and victim.hp <= 0:
			native_query.invalidate_volley()
			shield_boxes.clear()
	var native: Dictionary = weapon.get("nativePayload", {})
	var inner := preload("res://scripts/core/weapon_distances.gd").inner(weapon)
	var outer := preload("res://scripts/core/weapon_distances.gd").outer(weapon)
	inner=minf(float(weapon.get("explosionInnerRadius",0)) if weapon.has("explosionEdgeMultiplier") else inner,outer)
	if outer > 0:
		var splash := weapon.duplicate()
		splash["areaDamage"] = true
		splash.damageComponents = weapon.get("explosionDamageComponents", weapon.get("damageProfile",{}).get("area",{}).get("components",weapon.get("damageComponents", {})))
		var dp := float(weapon.get("explosionDp", native.get("DpDamage", 0)))
		if world.strategic != null: world.strategic.splash(p.position,inner,outer,weapon)
		for building in world.city.nearby_buildings(p.position,outer):
			if building.hp <= 0 or building.body == p.direct_building and not weapon.has("explosionDamage"): continue
			var nearest: Vector2 = world.city.building_contact(building,Vector2(p.position))
			var distance: float = nearest.distance_to(p.position)
			if distance > outer: continue
			world.city.damage_building(building.body, scaled_splash(splash, preload("res://scripts/core/developer_weapon_rules.gd").falloff(weapon,distance,inner,outer), dp), p.owner)
		for other in world.spatial.nearby_damage(p.position, outer):
			if other.team == p.owner.team or other == victim and not weapon.has("explosionDamage"): continue
			if ground_only and other.UnitEnvironment.airborne(other): continue
			if p.owner.relief != null and not p.reaches(other): continue
			var factor := preload("res://scripts/core/developer_weapon_rules.gd").falloff(weapon,other.position.distance_to(p.position),inner,outer)
			other.apply_weapon_hit(scaled_splash(splash, factor, dp), p.position, p.owner)
	play_impact(p, weapon, victim)

func play_impact(p: Shot, weapon: Dictionary, victim) -> void:
	# Capture just the visual data before the live shot goes back into the pool.
	# A piercing shot sparks on entry but keeps its body until the last hit.
	var fx := {}
	var style: String = weapon.get("visualFx",{}).get("impact","")
	if p.bolt_tint.a > 0 and (weapon.has("visualFx") or p.bolt_heavy or p.bolt_sniper or str(weapon.get("hitEffect", "")).begins_with("Beam_Hit_")):
		var head := p.position - Vector2(0, p.elevation)
		var origin := p.bolt_origin if (head - p.bolt_origin).dot(p.direction) > 0 else head
		var expired := not p.client_confirmed and (p.remaining <= 0 or p.life <= 0)
		var stop := expired or victim == null or p.shield_hit or p.hit_ordinal + 1 >= int(weapon.get("penetrationCount", 1))
		var speed := maxf(1.0, p.speed if p.speed > 0 else float(weapon.get("tuning", {}).get("speed", 1500)))
		var span := minf(head.distance_to(origin), BeamBatch.REACH * p.bolt_scale.x)
		fx = {"beam_end": origin, "tint": p.bolt_tint, "size": p.bolt_scale,
			"elevation": p.elevation, "speed": speed, "age": p.age, "stop": stop,
			"contact": victim != null or p.direct_building != null or p.shield_hit,
			"drain": span / speed if stop else 0.0}
		if not BeamBatch.BEAM_STYLES.has(style):
			var shot_style := BeamBatch.shot_style(weapon)
			if p.bolt_magnum: style = "beam_magnum"
			elif p.bolt_sniper: style = "beam_sniper"
			elif p.bolt_heavy: style = "beam_rocket"
			elif shot_style == "beam_rifle" or (shot_style.is_empty() and weapon.get("category") == "beam_rifle"): style = "beam_rifle"
			else: style = "beam_gun"
		if p.bolt_magnum: fx.magnum_body = true
		if p.bolt_sniper: fx.sniper_body = true
		if fx.contact and style == "beam_sniper": fx.sniper_impact = true
		if style == "beam_magnum": fx.arc_impact = true
		if fx.contact and style == "beam_rifle":
			fx.rifle_impact = true
		if p.bolt_heavy != (style == "beam_rocket"): fx.heavy_body = p.bolt_heavy
		if style == "beam_rocket" and stop:
			var blast := preload("res://scripts/core/weapon_distances.gd").outer(weapon)
			# Direct-only heavy beams keep a contact flare without a damage ring.
			fx.fireball = blast if blast > 0 else 150.0
			# Ranged detonations are visible only if the weapon actually splashes.
			fx.contact = fx.contact or blast > 0
	elif weapon.has("warhead") and weapon.warhead.get("kind") == "fire":
		# The field owns the flash. Retain the impact sound and shield response.
		fx.fire_ignition = true
	else:
		var profile: int = BeamBatch.SHELL_IDS.get(style,BeamBatch.shell_profile(weapon))
		var hit := str(weapon.get("hitEffect", ""))
		if profile > 0 and (weapon.has("visualFx") or hit.begins_with("MG_Hit_") or hit.begins_with("Explosion_Hit_") or hit.begins_with("Mortar_Subdued_Explosion_Hit_")):
			var blast := preload("res://scripts/core/weapon_distances.gd").outer(weapon)
			fx = {"shell_hit": profile, "blast_size": blast, "elevation": p.elevation if not p.ground or p.elevation < 0 else 0.0}
			if profile == BeamBatch.RAILGUN and BeamBatch.charged_rail(weapon):
				fx.rail_charged = true
			if victim != null and weapon.get("category") == "cannon":
				fx.cannon_contact = true
	if p.shield_hit and not weapon.has("trueDamage"):
		fx.shield_block = true
		fx.elevation = p.elevation
	world.weapon_impact(weapon, p.position, p.direction.angle(), p.owner == world.player, fx)

func texture(file: String) -> Texture2D:
	if textures.has(file): return textures[file]
	if file == "res://assets/effects/trails/RocketTrailLine_1.png":
		# Both trail backends draw horizontal segments. The stock strip is
		# vertical and repeats its dark edges along the direction of flight.
		var smoke := GradientTexture2D.new()
		smoke.width = 2
		smoke.height = 32
		smoke.fill_to = Vector2.DOWN
		smoke.gradient = Gradient.new()
		smoke.gradient.offsets = PackedFloat32Array([0, 0.25, 0.5, 0.75, 1])
		smoke.gradient.colors = PackedColorArray([Color(1,1,1,0), Color(1,1,1,0.18), Color(1,1,1,0.52), Color(1,1,1,0.18), Color(1,1,1,0)])
		textures[file] = smoke
	else:
		textures[file] = load(file)
	return textures[file]

# Immutable sheet geometry can be shared by identical rounds. Only
# gameplay fields are serialized in network snapshots.
class ShotArt:
	var sheet: Texture2D
	var frames: int
	var fps: float
	var cell: Vector2
	var rect: Rect2
	var radius: float
	var tracer: float
	var glow_length: float
	var alpha: Color
	var forward: float
	var rotation: float
	var spin: float
	var simple: bool
	var clip_at_muzzle: bool
	var round_style: String
	var full_rail: bool

	func _init(p: Shot, data: Dictionary, tex: Texture2D) -> void:
		sheet = tex
		frames = maxi(1, int(data.get("frames",1)))
		fps = float(data.get("frameFps",0))
		cell = Vector2(tex.get_width() / frames, tex.get_height())
		var dimensions := cell * float(data.get("scale",1)) * 2.6
		dimensions.y *= float(data.get("lengthScale",1))
		rect = Rect2(-dimensions/2, dimensions)
		radius = dimensions.length()/2 + 65
		match data.get("fxStyle",""):
			"rotary":
				round_style = "rotary"
				radius = BeamBatch.ROTARY_WAKE + 128.0
			"kinetic_sniper":
				round_style = "kinetic_sniper"
				radius = BeamBatch.SNIPER_WAKE
			"railgun":
				round_style = "railgun"
				full_rail = data.get("railCharged",false)
				radius = BeamBatch.RAIL_WAKE
		if data.get("tracer",false) and not data.has("trail"):
			tracer = minf(65, p.speed*0.035)
		# Some native MG and cannon sheets include the bright streak in the
		# sprite itself and intentionally omit the procedural tracer flag.
		glow_length = tracer
		if data.texture in ["res://assets/projectiles/MG_1.png","res://assets/projectiles/Cannon_1.png","res://assets/projectiles/RailShell_1.png"]:
			glow_length = maxf(tracer,clampf(dimensions.y,20,96))
		alpha = Color(1,1,1,float(data.get("alpha",1)))
		forward = float(data.get("forwardOffset",0))
		clip_at_muzzle = data.get("clipAtMuzzle", false)
		rotation = float(data.get("rotation",0))
		spin = float(data.get("spinDegreesPerSecond",0))
		simple = not p.ground and not p.weapon.has("mortar") and p.weapon.get("parameters",{}).get("kind","") != "grenade"

const MORTAR_TEXTURE := preload("res://assets/projectiles/mortar_top.png")
static var mortar_dashes := PackedVector2Array()
static var mortar_pixels: CanvasTexture
static var smoke_clouds: Array[Texture2D] = []
const SMOKE_LIFETIME := 0.95
var fading_smoke: Array[Shot] = []
var mortar_layer: Node2D
var airborne_mortars: Array[Shot] = []
var had_mortar_art := false

# Small, shared alpha stamps. A bright upper rim and cool underside give the
# plume volume over light and dark maps without a separate particle node.
static func _prepare_mortar_art() -> void:
	if mortar_pixels != null: return
	mortar_pixels = CanvasTexture.new()
	mortar_pixels.diffuse_texture = MORTAR_TEXTURE
	mortar_pixels.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for variant in 3:
		var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				var v := (Vector2(x,y) - Vector2(15.5,15.5)) / 16.0
				var a := v.angle() + variant * 1.3
				var r := v.length() + sin(5.0*a)*0.082 + sin(8.0*a+variant)*0.052
				var opacity := 1.0 - smoothstep(0.47, 0.88, r)
				var light := clampf(0.72 - v.y*0.64 - 0.26*r + 0.12*sin(v.x*11.0+variant), 0, 1)
				var shade := Color("94a2b5").lerp(Color.WHITE,light)
				image.set_pixel(x,y,Color(shade,opacity))
		smoke_clouds.append(ImageTexture.create_from_image(image))

func _draw_mortar_ground(p: Shot) -> void:
	var radius := preload("res://scripts/core/weapon_distances.gd").outer(p.weapon)
	if radius <= 0: radius = float(p.weapon.mortar.get("blastRadius", 100))
	var t := clampf(p.age / p.flight, 0, 1)
	if radius > 0 and world.presentation_contains(p.destination, radius):
		var tint := Color("ffcc74") if p.owner.team == world.player.team else Color("ff7670")
		var pulse := 0.0 if p.flight - p.age > 0.25 else sin((1.0 - (p.flight - p.age) * 4.0) * PI)
		if mortar_dashes.is_empty():
			for i in 24:
				mortar_dashes.append(Vector2.from_angle(TAU * i / 24.0))
				mortar_dashes.append(Vector2.from_angle(TAU * (i + 0.6) / 24.0))
		draw_set_transform(p.destination, 0, Vector2.ONE * radius)
		draw_circle(Vector2.ZERO, 1.0, Color(tint, 0.08 + 0.07 * pulse))
		draw_multiline(mortar_dashes, Color(tint, 0.7 + 0.3 * pulse), 2.0 / radius)
		draw_arc(Vector2.ZERO, maxf(0.01, 1.0 - t), 0, TAU, 40, Color(tint, 0.65), 1.5 / radius)
	var arc := 4.0 * t * (1.0 - t)
	if not p.in_space and world.presentation_contains(p.position, 18):
		draw_set_transform(_shadow_point(p,p.elevation), (p.destination - p.start).angle(), Vector2(14, 5))
		draw_circle(Vector2.ZERO, 1, Color(0, 0, 0, 0.45 - 0.30 * arc))

func _draw_mortar_flight() -> void:
	if airborne_mortars.is_empty() and fading_smoke.is_empty(): return
	_prepare_mortar_art()
	for remnant in fading_smoke: _draw_mortar_trail(remnant)
	for p in airborne_mortars:
		_draw_mortar_trail(p)
	for p in airborne_mortars:
		var t := clampf(p.age / p.flight, 0.0, 1.0)
		var size := 2.0 if p.in_space else 2.0 * (1.0 + 1.4 * t * (1.0 - t))
		mortar_layer.draw_set_transform(visual_position(p), p.direction.angle(), Vector2.ONE * size)
		mortar_layer.draw_texture_rect(mortar_pixels, Rect2(-8, -3.5, 16, 7), false)

# Anchor each puff to a fixed time along the ballistic path. It expands and
# drifts in place as the shell leaves it behind, including after a snapshot.
func _draw_mortar_trail(p: Shot) -> void:
	var velocity := (p.destination - p.start) / p.flight
	var speed := velocity.length()
	var duration := minf(SMOKE_LIFETIME, 310.0 / maxf(speed, 1.0))
	var spacing := maxf(duration / 36.0, 8.0 / maxf(1.0, speed + (0.0 if p.in_space else 0.22 * MORTAR_GRAVITY * p.flight)))
	var phase := p.start.x * 0.117 + p.start.y * 0.31
	var side := velocity.normalized().orthogonal()
	var first := maxi(0, ceili((p.age - duration) / spacing))
	var last := floori(minf(p.age, p.flight) / spacing)
	mortar_layer.draw_set_transform(Vector2.ZERO)
	for i in range(first, last + 1):
		var seconds := i * spacing
		var age := (p.age - seconds) / duration
		var swirl := phase + i * 1.13
		var center := p.start + velocity * seconds + Vector2.UP * _mortar_height(p, seconds)
		center += side * (sin(swirl) * 9.0 + sin(swirl * 0.42) * 13.0) * age
		if not p.in_space: center.y -= 13.0 * age * age
		var radius := (6.4 + 24.0 * sqrt(age) + 8.0 * age) * (1.0 + 0.19 * sin(swirl * 1.7))
		var alpha := (1.0 - age) * (1.0 - age) * 0.89
		var extent := Vector2(radius, radius)
		mortar_layer.draw_texture_rect(smoke_clouds[i % 3], Rect2(center - extent, extent * 2), false, Color(1, 1, 1, alpha))
		if Session.settings.particles and i % 3 == 0:
			var wisp := center + side * radius * sin(swirl + age * 2.0) * 0.84
			mortar_layer.draw_texture_rect(smoke_clouds[(i+1) % 3], Rect2(wisp - extent * 0.52, extent * 1.04), false, Color(1, 1, 1, alpha * 0.65))

func _shadow_point(p: Shot, height: float) -> Vector2:
	return p.position + world.city.shadow_direction*(7.0+maxf(0,height)*0.45)

# The additive wake cannot darken the map. Keep the penetrator itself opaque
# and draw it in the same canvas as the other physical shells.
static var rail_slug_points := PackedVector2Array([
	Vector2(0,-1.9), Vector2(-1.6,-3.1), Vector2(-16,-3.1),
	Vector2(-16,3.1), Vector2(-1.6,3.1), Vector2(0,1.9)
])

func _rail_slug(point: Vector2, direction: Vector2, travel: float, full: bool, submerged: bool) -> void:
	var size := minf(travel/16.0, 1.23 if full else 1.0)
	if size <= 0.01: return
	var opacity := 0.46 if submerged else 1.0
	draw_set_transform(point,direction.angle(),Vector2.ONE*size)
	draw_colored_polygon(rail_slug_points,Color(0.08,0.10,0.13,opacity))
	draw_line(Vector2(-14,-1.2),Vector2(-2,-1.2),Color(0.78,0.83,0.84,opacity),1.2)
	draw_set_transform(Vector2.ZERO)

func _draw() -> void:
	var defense = world.ground_defense
	var rounds: int = defense.rounds.size() if defense != null else 0
	if bolts != null: bolts.begin(active.size()+rounds)
	if rounds > 0 or defense!=null and not defense.intercept_streaks.is_empty(): defense.paint_rounds(self,bolts)
	var trail_bounds := world.render_rect.grow(80)
	if not trails.is_empty(): trails.paint(self, trail_bounds)
	airborne_mortars.clear()
	for p: Shot in active:
		if p.weapon.has("mortar"):
			_draw_mortar_ground(p)
			if world.presentation_contains(visual_position(p), 390): airborne_mortars.append(p)
			continue
		if p.bolt_tint.a > 0 and bolts != null:
			var head := p.position - Vector2(0, p.elevation)
			if world.presentation_contains(head, BeamBatch.LINK_LIMIT * p.bolt_scale.x):
				if (head - p.bolt_origin).dot(p.direction) > 0.0:
					bolts.bolt(head, p.bolt_origin, p.age, p.bolt_scale, p.bolt_tint, Session.settings.particles, p.speed, 0.0, p.bolt_heavy, p.bolt_magnum, p.bolt_sniper)
			continue
		var art: ShotArt = p.art
		if art == null:
			var data: Dictionary = p.weapon.projectile
			if data.get("texture","").is_empty() or data.has("tether"): continue
			# All geometric values are immutable except the speed-dependent
			# tracer length. Compute once per shared round, not once per pellet.
			var plan: ShellPlan = shell_plans.get(p.id) if not p.ground and not shell_plans.is_empty() else null
			if plan != null and is_same(data,plan.projectile):
				if plan.art == null or plan.art_speed != p.speed:
					plan.art = ShotArt.new(p,data,texture(data.texture))
					plan.art_speed = p.speed
				art = plan.art
			else:
				art = ShotArt.new(p,data,texture(data.texture))
			p.art = art
		var age := float(p.age)
		var point: Vector2
		var angle: float
		if art.simple:
			var direction: Vector2 = p.direction
			point = p.position + direction * art.forward * 2.6 - Vector2(0,p.elevation)
			angle = direction.angle() + PI/2 + deg_to_rad(art.rotation + art.spin * age)
		else:
			point = visual_position(p)
			angle = visual_angle(p)
		if not world.presentation_contains(point,art.radius): continue
		var height := p.position.y + p.direction.y * art.forward * 2.6 - point.y
		if not p.in_space and height >= 0.0:
			var shadow := _shadow_point(p,height)
			draw_set_transform(Vector2.ZERO)
			if not art.round_style.is_empty():
				# Only the round casts a shadow, not the luminous train behind it.
				draw_line(shadow-p.direction*9.0,shadow,Color(0.02,0.04,0.065,0.19/(1.0+height*0.009)),2.0)
			else:
				var half_extent := p.direction * clampf(art.rect.size.y*0.32,3.0,16.0)
				draw_line(shadow-half_extent,shadow+half_extent,Color(0.02,0.04,0.065,0.32/(1.0+height*0.009)),clampf(art.rect.size.x*0.55,2.0,9.0))
		if p.exhaust_offset > 0 and bolts != null:
			bolts.rocket_jet(p.position - p.direction * p.exhaust_offset - Vector2(0, p.elevation), p.direction, age)
		if not art.round_style.is_empty() and bolts != null:
			var travel := (p.position-p.start).dot(p.direction)
			if art.round_style == "rotary":
				bolts.rotary(point,p.direction,travel,p.speed,height < 0.0)
			else:
				var rail := art.round_style == "railgun"
				if rail: _rail_slug(point,p.direction,travel,art.full_rail,height < 0.0)
				bolts.kinetic_round(point,p.direction,travel,rail,art.full_rail,height < 0.0)
			continue
		var frame := int(age * art.fps) % art.frames
		draw_set_transform(point,angle)
		if art.tracer > 0:
			draw_line(Vector2.ZERO,Vector2(0,art.tracer),Color("ffe8aa"),4)
		# At most one batched instance per projectile (beam, exhaust or tracer).
		if art.glow_length > 0 and bolts != null and bolts.darkness > 0 and p.exhaust_offset <= 0:
			var axis := Vector2.from_angle(angle-PI/2)
			bolts.tracer(point-axis*art.tracer*0.5,axis,art.glow_length,0.45 if height < 0 else 1.0)
		var rect := art.rect
		var source := Rect2(Vector2(frame*art.cell.x,0),art.cell)
		if art.clip_at_muzzle:
			# The long shell sprite is centered on the projectile. Reveal its tail
			# only as it clears the original barrel, including during indirect fire.
			var muzzle := p.start - Vector2.DOWN * p.initial_elevation
			var visible_length := clampf((point - muzzle).dot(p.direction) - rect.position.y, 0.0, rect.size.y)
			source.size.y *= visible_length / rect.size.y
			rect.size.y = visible_length
		var color: Color = art.alpha if art.simple else projectile_tint(p)
		if height < 0: color *= Color.WHITE.lerp(Color(0.58,0.84,0.92,0.73),minf(1,-height/15.0))
		draw_texture_rect_region(art.sheet,rect,source,color)
	var has_mortar_art := not airborne_mortars.is_empty() or not fading_smoke.is_empty()
	if mortar_layer != null and (has_mortar_art or had_mortar_art): mortar_layer.queue_redraw()
	had_mortar_art = has_mortar_art
	if bolts != null: bolts.finish()
	for tether in tethers:
		var w: Dictionary = tether.weapon
		var data: Dictionary = w.projectile
		var spec: Dictionary = data.tether
		var extension := float(w.tuning.range) / float(w.tuning.speed)
		var reach := float(w.tuning.range) * minf(1, tether.age / extension) * minf(1, (extension + float(spec.hold) + float(spec.retract) - float(tether.age)) / maxf(0.01, float(spec.retract)))
		var slot := int(w.get("runtime_slot", tether.owner.slot))
		if not w.has("runtime_slot") or w.id == HammerThrow.ID:
			slot = tether.owner.weapon_ids.find(w.id)
			if slot < 0: continue
		var visual = tether.owner.visual
		var origin: Vector2 = visual.hammer.grip() if w.id == HammerThrow.ID and visual.hammer != null else visual.muzzle_position(slot) - Vector2(0, tether.owner.elevation)
		var direction := Vector2.from_angle(float(tether.angle))
		var point := origin + direction * reach
		var velocity_fade := 0.0
		if tether.has("launch"):
			# Keep the head on the fired ray even if the arm recoils, turns
			# or moves. The return stroke follows the live hand instead.
			var limit := float(tether.get("limit", w.tuning.range))
			var travel := float(tether.age) * float(w.tuning.speed)
			var pull := smoothstep(extension + float(spec.hold), extension + float(spec.hold) + float(spec.retract), float(tether.age))
			var launch: Vector2 = tether.get("launch", origin)
			point = (launch + direction * minf(limit, travel)).lerp(origin, pull)
			velocity_fade = 1.0 - smoothstep(limit, limit + float(w.tuning.speed)*0.09, travel)
			if pull > 0:
				velocity_fade = sin(pull * PI) * 0.5
				direction = point.direction_to(origin)
		if not world.render_rect.grow(120).intersects(Rect2(origin, Vector2.ZERO).expand(point).grow(1)): continue
		draw_set_transform(Vector2.ZERO)
		if w.id == HammerThrow.ID:
			HammerThrow.draw_flight(self, origin, point, direction, velocity_fade)
		else:
			draw_line(origin, point, Color(str(spec.get("color", "#a58b66"))), float(spec.get("width", 1)) * 2.6, true)
		var tex := texture(data.texture)
		var size := tex.get_size() * float(data.get("scale", 1)) * 2.6
		var spin := 0.0
		if w.id == HammerThrow.ID: spin = float(tether.age) * TAU * 2.8
		draw_set_transform(point, float(tether.angle) + PI / 2 + spin)
		draw_texture_rect(tex, Rect2(-size / 2, size), false)

	draw_set_transform(Vector2.ZERO)
# A spread burst often probes the same shield several times within a single
# physics step. Only cache the span between impacts. External queries (e.g.
# a melee hit in the actor loop) always solve the live pose independently.
class ShieldBox:
	var inverse: Transform2D
	var half: Vector2

var shield_boxes := {}

func shield_ray(actor: WarCombatActor, start: Vector2, end: Vector2, reuse: bool = false) -> float:
	if actor.shield_hp <= 0 or actor.exploded or actor.visual.shield_layers.is_empty(): return INF
	var boxes: Array[ShieldBox]
	if reuse and shield_boxes.has(actor):
		boxes = shield_boxes[actor]
	else:
		var visual := actor.visual
		var previous_clip := visual.attack_clip
		var previous_state := visual.state_clip
		visual.update_pose(0, false)
		for layer in visual.shield_layers:
			if not visual.layer_visible(layer): continue
			var sprite: Sprite2D = visual.sprites[layer.name]
			var basis := visual.contact_layer(layer, sprite)
			var dimensions: Dictionary = layer.get("shieldHitbox", {})
			var box := ShieldBox.new()
			box.half = Vector2(float(dimensions.get("width", 14)), float(dimensions.get("length", 62))) / 5.2
			box.inverse = (visual.combat_transform() * basis).affine_inverse()
			boxes.append(box)
		if reuse and previous_clip == visual.attack_clip and previous_state == visual.state_clip:
			shield_boxes[actor] = boxes
			if cache_shield_shapes and volley_active and boxes.size() == 1:
				var single := boxes[0]
				native_query.remember_shield(actor.actor_id, actor, single.inverse, single.half, actor.elevation)
	var nearest := INF
	var height := Vector2(0, actor.elevation)
	for box in boxes:
		var origin := box.inverse * (start - height)
		var delta := box.inverse * (end - height) - origin
		var half := box.half
		var low := 0.0; var high := 1.0
		for axis in range(2):
			if absf(delta[axis]) < 0.00001:
				if absf(origin[axis]) > half[axis]: low = INF; break
			else:
				var a: float = (-half[axis] - origin[axis]) / delta[axis]
				var b: float = (half[axis] - origin[axis]) / delta[axis]
				low = maxf(low, minf(a, b)); high = minf(high, maxf(a, b))
		if low <= high: nearest = minf(nearest, low)
	return nearest

var missiles: Array[Shot] = []
# Interceptor cells only live for one query. Keep empty buffers across bursts,
# never projectiles or actor references from the previous simulation step.
var interceptor_cells := {}
var interceptor_free: Array[Array] = []
const RETAINED_INTERCEPT_CELLS := 128

func _intercept(delta: float) -> void:
	missiles.clear()
	var has_vulcan := false
	for p: Shot in active:
		if p.life <= 0: continue
		if p.vulcan: has_vulcan = true
		if p.hp > 0 and p.interceptable: missiles.append(p)
	if missiles.is_empty() or not has_vulcan: return
	var cells := interceptor_cells
	const NO_BULLETS := []
	for p: Shot in active:
		if p.vulcan and p.life > 0:
			var cell := Vector2i(p.position / 256)
			var bucket = cells.get(cell)
			if bucket == null:
				bucket = [] if interceptor_free.is_empty() else interceptor_free.pop_back()
				cells[cell] = bucket
			bucket.append(p)
	for missile: Shot in missiles:
		var cell := Vector2i(missile.position / 256)
		var velocity := missile.direction * missile.speed
		for x in range(-1, 2):
			if missile.life <= 0: break
			for y in range(-1, 2):
				if missile.life <= 0: break
				for bullet: Shot in cells.get(cell + Vector2i(x, y), NO_BULLETS):
					if bullet.owner.team == missile.owner.team or bullet.life <= 0 or missile.life <= 0: continue
					var relative: Vector2 = bullet.position - missile.position
					var travel: Vector2 = (bullet.direction * bullet.speed - velocity) * delta
					var t := clampf(-relative.dot(travel) / maxf(0.0001, travel.length_squared()), 0, 1)
					if (relative + travel * t).length_squared() > 900: continue
					if not world.line_clear(bullet.position, missile.position): continue
					missile.hp -= float(bullet.weapon.get("damage", 0)); bullet.life = 0
					if missile.hp <= 0:
						missile.life = 0
						break
	for key in cells:
		if interceptor_free.size() == RETAINED_INTERCEPT_CELLS: break
		var bucket: Array = cells[key]
		bucket.clear()
		interceptor_free.append(bucket)
	cells.clear()

func _step_flames(delta: float) -> void:
	for index in range(flames.size() - 1, -1, -1):
		var flame: Dictionary = flames[index]
		var actor = flame.owner
		var w: Dictionary = flame.weapon
		var spec: Dictionary = w.flame
		if actor.hp <= 0 or actor.stun_remaining > 0 or actor.guarding or flame.age >= float(spec.duration):
			flames.remove_at(index); continue
		flame.age += delta; flame.fx -= delta
		flame.position = actor.visual.muzzle_position(int(w.get("runtime_slot", actor.slot)), 0)
		var bearing: float = actor.arsenal.launch_bearing(flame.position, w, 0)
		flame.direction = Vector2.from_angle(bearing)
		var count := mini(int(spec.pulses), ceili(float(flame.age) / (float(spec.duration) / float(spec.pulses))))
		while flame.pulses < count:
			flame.pulses += 1
			if not world.is_authority: continue
			for target in world.spatial.nearby_damage(flame.position, float(spec.range) + 25):
				if target.team == actor.team: continue
				var offset: Vector2 = target.position - flame.position
				if absf(wrapf(offset.angle() - bearing, -PI, PI)) > float(spec.halfAngle) + atan2(25, maxf(1, offset.length())): continue
				if not actor.UnitEnvironment.can_shoot(actor,target) or not world.line_clear(flame.position, target.position): continue
				var modifier := float(w.nativePayload.get("ProjectileAttackTimesDamageModifier", 0.5)) if flame.hits.has(target.actor_id) else 1.0
				flame.hits[target.actor_id] = true
				var payload := w.duplicate()
				payload["areaDamage"] = true
				var components := {}
				for kind in w.damageComponents: components[kind] = float(w.damageComponents[kind]) * modifier
				payload.damageComponents = components
				target.apply_weapon_hit(payload, flame.position, actor)
			for building in world.city.nearby_buildings(flame.position,float(spec.range)):
				if building.hp <= 0: continue
				var point: Vector2 = world.city.building_contact(building,Vector2(flame.position))
				var offset: Vector2 = point - flame.position
				if offset.length() <= float(spec.range) and absf(wrapf(offset.angle() - bearing, -PI, PI)) <= float(spec.halfAngle): world.city.damage_building(building.body, w, actor)

func scaled_splash(weapon: Dictionary, factor: float, dp: float) -> Dictionary:
	var result := weapon.duplicate()
	var components := {}
	for kind in weapon.damageComponents: components[kind] = float(weapon.damageComponents[kind]) * factor
	result.damageComponents = components
	result["damageProfile"] = {"direct": {"dp": dp * factor}}
	return result

func visual_position(record) -> Vector2:
	var p: Shot = Shot.from_record(record) if record is Dictionary else record
	var data: Dictionary = p.weapon.projectile
	var elevation := float(p.elevation)
	if p.weapon.has("mortar"):
		return p.position - Vector2(0, elevation)
	if p.ground and Launcher.Throws.applies(p.weapon):
		elevation += Launcher.Throws.height(clampf(float(p.age)/maxf(0.01,float(p.flight)),0,1))
		var landed_age := float(p.age) - float(p.flight)
		if not p.in_space and landed_age > 0 and landed_age < 0.8:
			elevation += absf(sin(landed_age * PI / 0.4)) * minf(20, float(p.speed)*0.02) * pow(1-landed_age/0.8,2)
		return p.position - Vector2(0,elevation)
	return p.position + p.direction * float(data.get("forwardOffset",0))*2.6 - Vector2(0,elevation)

func visual_angle(record) -> float:
	var p: Shot = Shot.from_record(record) if record is Dictionary else record
	var data: Dictionary = p.weapon.projectile
	if p.weapon.has("mortar"): return p.direction.angle()
	return p.direction.angle()+PI/2+deg_to_rad(float(data.get("rotation",0))+float(data.get("spinDegreesPerSecond",0))*float(p.age))

func _process(_delta: float) -> void:
	var content: bool = not active.is_empty() or not fading_smoke.is_empty() or not trails.is_empty() or not tethers.is_empty()
	if content != had_drawables or content and last_draw_clock != world.elapsed:
		last_draw_clock = world.elapsed
		had_drawables = content
		queue_redraw()

func projectile_tint(record) -> Color:
	var p: Shot = Shot.from_record(record) if record is Dictionary else record
	var alpha := float(p.weapon.projectile.get("alpha", 1))
	if p.weapon.get("parameters", {}).get("kind", "") == "grenade" and p.life <= 2.0:
		var pulse := 0.5 + 0.5 * sin(float(p.age) * TAU * 4.0)
		return Color(1.0, 1.0-pulse*0.8, 1.0-pulse*0.8, alpha)
	return Color(1,1,1,alpha)
