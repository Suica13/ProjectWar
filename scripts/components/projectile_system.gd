extends Node2D
const LIMIT := 2400
var last_draw_clock := -INF
var had_drawables := false
var world: WarBattleWorld
# Active rounds are live state. Dictionaries are only used at the network and
# event boundary, never as the per-pixel or per-tick flight representation.
class Shot:
	var owner: WarCombatActor
	var id: String
	var weapon: Dictionary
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
	var descent_time: float
	var bomb_height: float
	var flight: float
	var trail_clock: float
	var trail_style := -1
	var ground: bool
	var in_space: bool
	var straight_flight: bool
	var target: WarCombatActor
	var pellet_index: int
	var hit_ordinal: int
	var hit_actors := {}
	var shield_hit: bool
	var direct_building: Object
	var client_confirmed: bool
	var art: ShotArt

	func reset_optional() -> void:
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
		p.position = data.position
		p.direction = data.direction
		p.speed = data.get("speed", 0.0)
		p.life = data.get("life", 0.0)
		p.age = data.get("age", 0.0)
		p.remaining = data.get("remaining", p.speed * p.life)
		p.hp = data.get("hp", 0.0)
		p.start = data.get("start", p.position)
		p.elevation = data.get("elevation", 1.0)
		p.initial_elevation = data.get("initial_elevation", p.elevation)
		p.descent_time = data.get("descent_time", 0.0)
		p.ground = data.get("ground", false)
		p.destination = data.get("destination", Vector2.ZERO)
		p.flight = data.get("flight", 1.0)
		p.bomb_height = data.get("bomb_height", 0.0)
		p.in_space = data.get("in_space", false)
		p.target = data.get("target")
		p.shield_hit = data.get("shield_hit", false)
		p.client_confirmed = data.get("client_confirmed", false)
		p.direct_building = data.get("direct_building")
		p.hit_ordinal = data.get("hit_ordinal", 0)
		p.pellet_index = data.get("pellet_index", 0)
		return p

var active: Array[Shot] = []
var pool: Array[Shot] = []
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
var grenade_style := -1
var trail_points := PackedVector2Array()
var trail_indices := PackedInt32Array()
var trail_room := 0
var trail_view: Rect2
var probe_terrain := false
var terrain_bound := false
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

func _ready() -> void:
	reuse_shields = not "--uncached-shields" in OS.get_cmdline_user_args()
	const Backend = preload("res://scripts/core/battle_backend.gd")
	var managed_trails := Backend.create("WarTrailBuffer", "--script-trails")
	if managed_trails != null:
		trails = managed_trails
		managed_styles = true
		grenade_style = trails.style_index(GRENADE_TRAIL)
	native_query = Backend.create("WarProjectileQuery", "--script-projectiles")
	if native_query != null:
		native_query.bind_output(ray_candidates)
		batch_flights = not "--single-flight" in OS.get_cmdline_user_args()
		probe_terrain = native_query.has_method("probe") and not "--full-terrain-rays" in OS.get_cmdline_user_args()
		advance_clear = native_query.has_method("probe_flight") and not "--script-flight" in OS.get_cmdline_user_args()
		if probe_terrain: get_tree().node_added.connect(_check_terrain_body)

func _check_terrain_body(node: Node) -> void:
	# The map is built before this system. Dynamic obstacles are not part of
	# the static coverage mask, so resume full ray tests for custom battles.
	if node is PhysicsBody2D and not node is WarCombatActor and node.get_world_2d() == get_world_2d():
		probe_terrain = false
		get_tree().node_added.disconnect(_check_terrain_body)

func fire(actor, origin: Vector2, direction: Vector2, weapon: Dictionary) -> void:
	if weapon.has("melee_stage") or weapon.get("type", "") == "melee" and not weapon.get("projectile", {}).has("tether"):
		melee(actor, direction, weapon)
		return
	if weapon.has("flame"):
		if weapon.has("fireEffect"):world.asset_effect(str(weapon.fireEffect),origin,direction.angle(),actor==world.player,false)
		flames.append({"owner": actor, "weapon": weapon, "age": 0.0, "pulses": 0, "hits": {}, "position": origin, "direction": direction, "fx": 0.0})
		GameAudio.play_at(weapon.get("sound", ""), origin, world.player.position, "Sfx", 1.0, actor == world.player)
		return
	if active.size() >= LIMIT or not weapon.has("projectile"): return
	var data: Dictionary = weapon.projectile
	if data.has("tether"):
		tethers.append({"owner": actor, "weapon": weapon, "age": 0.0, "angle": direction.angle()})
	var count := maxi(1, int(weapon.get("pellets", 1)))
	# All pellets share the launch rules, including the range before speed
	# variation. Keep the per-pellet random draws in their original order.
	var spread := float(data.get("spreadAngle", 0))
	var bearing := direction.angle()
	var variation := float(data.get("speedVariation", 0))
	var tuning: Dictionary = weapon.get("tuning", {})
	var speed := float(tuning.get("speed", 1000))
	var lifetime := float(tuning.get("lifetime", float(tuning.get("range", 1500)) / maxf(1, speed)))
	if not weapon.get("explicitLifetime", false) and not weapon.get("charged", false):
		lifetime *= (1.0 if data.has("tether") or weapon.id == "ZN_MS_09_ChestBeam" else 1.25) * (1.25 if weapon.get("category", "") == "cannon" else 1.0)
	var distance := speed * lifetime
	var ground: bool = data.get("groundTarget", false) or weapon.has("mortar") or weapon.has("airBomb")
	var guidance = null
	if float(data.get("trackingSeconds", 0)) > 0:
		guidance = weapon.guidance_target if weapon.has("guidance_target") else actor.arsenal.guided_target(int(weapon.get("runtime_slot", -1)))
	var style: int = trails.style_index(data.trail) if managed_styles and data.has("trail") else -1
	for unused in range(count):
		var angle := bearing + deg_to_rad(rng.randf_range(-spread, spread))
		var p: Shot = Shot.new() if pool.is_empty() else pool.pop_back()
		p.reset_optional()
		p.position = origin
		p.direction = Vector2.from_angle(angle)
		p.owner = actor
		p.speed = speed * (1 + rng.randf_range(-1, 1) * variation)
		p.remaining = distance
		p.life = lifetime
		p.age = 0.0
		p.weapon = weapon
		p.hit_ordinal = 0
		p.id = weapon.id
		p.pellet_index = unused
		p.target = guidance
		p.in_space = actor.in_space
		p.elevation = actor.elevation
		p.initial_elevation = actor.elevation
		p.trail_clock = 0.0
		p.trail_style = style
		p.hp = float(data.get("hp", 0))
		p.ground = ground
		p.straight_flight = not ground and guidance == null
		if not ground and actor.elevation != 1.0:
			p.descent_time = maxf(0.2, minf(1, float(tuning.get("range", 1500)) / maxf(1, p.speed)))
		p.start = origin
		if ground:
			var target: Vector2 = weapon.get("runtime_ground_target", actor.order_target)
			if target == Vector2.ZERO: target = origin + direction * distance
			target = origin + (target - origin).limit_length(float(weapon.get("mortar", {}).get("range", weapon.tuning.get("range", 1500))))
			if weapon.has("mortar"): target += Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * float(weapon.mortar.get("radius", 225))
			p.destination = target
			p.flight = maxf(0.1, float(weapon.get("mortar", {}).get("delay", origin.distance_to(target) / maxf(1, p.speed))))
			# Grenade fuse is independent of touchdown; other ground shots retain impact timing.
			if weapon.get("parameters", {}).get("kind", "") != "grenade": p.life = p.flight
			if weapon.has("mortar"): p.start = target; p.position = target; p.direction = Vector2.DOWN; p.speed = 0.0; p.elevation = p.life * 700.0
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
			p.direction=origin.direction_to(point);p.remaining=minf(distance,origin.distance_to(point))
		active.append(p)
	if weapon.has("fireEffect"):world.asset_effect(str(weapon.fireEffect),origin,direction.angle(),actor==world.player,false)
	else:
		for effect in weapon.get("muzzleEffects", []): world.asset_effect(effect, origin, direction.angle(), actor == world.player)
	GameAudio.play_at(weapon.get("sound", ""), origin, world.player.position, "Sfx", 1.0, actor == world.player)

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

func melee(actor, direction: Vector2, weapon: Dictionary) -> void:
	if world.network != null and world.network.melee.remote_actor(actor): return
	var local_hit: bool = world.network != null and world.network.melee.local_actor(actor)
	actor.invulnerable = 0
	var stage: Dictionary = weapon.get("melee_stage", {})
	var hit_ids: Dictionary = weapon.get("hit_ids", {})
	var reach := (float(weapon.get("tuning", {}).get("range", 140)) * 1.35 + 32) * 0.9 * 0.90
	for victim in world.spatial.nearby_damage(actor.position, reach + 40):
		if victim.team == actor.team or hit_ids.has(victim.actor_id) or actor.position.distance_to(victim.position) > reach + 40 * 0.95: continue
		if actor.position.distance_to(victim.position) > 81 and direction.dot(actor.position.direction_to(victim.position)) < cos(1.2): continue
		if not world.line_clear(actor.position, victim.position): continue
		if hit_ids.size() >= int(stage.get("maxTargets", 2)): break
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
		world.combat_event.emit(actor, "hitConfirm", {"victim": victim.actor_id})
	for building in world.city.nearby_buildings(actor.position,reach):
		var key := "building:" + str(building.body.get_meta("building_id"))
		if building.hp <= 0 or hit_ids.has(key) or (building.headquarters and building.owner == actor.team): continue
		var nearest: Vector2 = actor.position.clamp(building.wall.position, building.wall.end)
		if actor.position.distance_to(nearest) > reach: continue
		if actor.position.distance_to(nearest) > 40 and direction.dot(actor.position.direction_to(nearest)) < cos(1.2): continue
		terrain_ray.from = actor.position; terrain_ray.to = nearest + actor.position.direction_to(nearest) * 2; terrain_ray.collision_mask = 1; terrain_ray.exclude = []
		var obstruction := world.get_world_2d().direct_space_state.intersect_ray(terrain_ray)
		if not obstruction.is_empty() and obstruction.collider != building.body: continue
		hit_ids[key] = true
		var payload := weapon.duplicate(true)
		if not weapon.get("special_finisher", false):
			for kind in payload.get("damageComponents", {}): payload.damageComponents[kind] *= float(stage.get("strikes", 1))
		if local_hit:
			world.network.melee.hit(actor, null, payload, nearest, int(building.body.get_meta("building_id")))
			continue
		world.city.damage_building(building.body, payload, actor)
		world.weapon_impact(weapon,nearest,0.0,actor==world.player)
	for projectile in active:
		if projectile.owner.team == actor.team or projectile.position.distance_to(actor.position) > reach: continue
		if "melee" in projectile.weapon.projectile.get("interceptedBy", []): projectile.remaining = 0

# Large salvos share a broad phase. Indices remain stable while iterating
# backwards. The first impact invalidates all remaining open segments.
var open_segments: PackedByteArray
var segment_paths := PackedVector4Array()
var segment_lengths := PackedFloat64Array()
var segment_owners := PackedInt32Array()
var snapshot_valid := false
var batch_flights := true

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
func advance_flight(shot: Shot, delta: float, clear: bool = false) -> int:
	if shot.life <= delta: return 0
	var travel := float(shot.speed) * delta
	if travel <= 0 or travel >= shot.remaining: return 0
	var start: Vector2 = shot.position
	var end: Vector2 = start + shot.direction * travel
	if not clear:
		var status: int = native_query.probe_flight(start, end, travel, shot.owner.actor_id)
		if status != 1: return status
	shot.position = end
	shot.age += delta
	shot.life -= delta
	shot.remaining -= travel
	shot.trail_clock += delta
	shot.shield_hit = false
	if shot.descent_time > 0.0:
		shot.elevation = lerpf(shot.initial_elevation, 1, minf(1, shot.age / shot.descent_time))
	return 1

# Accumulate in emission order, including grenades. Crossing the language
# boundary once per tick avoids constructing a managed wrapper per segment.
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
	# Array equality compares the ordered actor references in-engine.
	# Avoid marshalling the entire roster through .NET every physics tick.
	if _query_roster != grid.actors:
		_query_roster.assign(grid.actors)
		native_query.bind_actors(_query_roster)
	native_query.prepare(grid.heads, grid.next_actor, grid.columns, grid.living.size(), grid.CELL_SIZE)

func step(delta: float) -> void:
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
	var particles: bool = Session.settings.particles and not active.is_empty()
	if particles:
		trail_room = TrailBuffer.CAPACITY - trails.size()
		trail_view = world.render_rect.grow(200)
	var batch := native_query != null and active.size() >= 8
	if batch:
		prepare_grid()
		if probe_terrain and not terrain_bound:
			terrain_bound = true
			native_query.set_terrain(world.city.shot_cells, world.city.grid.region.size.x, world.city.CELL)
	var fast := batch and advance_clear and world.is_authority
	snapshot_valid = fast and batch_flights and probe_terrain and active.size() >= 32
	if snapshot_valid: _check_flights(delta)
	for index in range(active.size() - 1, -1, -1):
		var p: Shot = active[index]
		var flight := 0
		if fast and probe_terrain and p.straight_flight:
			var previous: Vector2 = p.position
			flight = advance_flight(p, delta, snapshot_valid and open_segments[index] != 0)
			if flight == 1:
				if particles and p.trail_clock > 0.025 and trail_room > 0 and trail_view.has_point(p.position) and p.weapon.projectile.has("trail"):
					p.trail_clock = 0
					_queue_trail(previous, p.position, p.trail_style, p.weapon.projectile.trail)
				continue
		if p.life <= 0:
			if p.weapon.get("type", "") != "melee": impact(p, null, p.position)
			active.remove_at(index); pool.append(p); continue
		var shooter: WarCombatActor = p.owner
		var simulate_contact: bool = world.is_authority or world.network.owners.local(shooter)
		var weapon: Dictionary = p.weapon
		var data: Dictionary = weapon.projectile
		p.age += delta; p.life -= delta
		if p.ground:
			var previous_visual := visual_position(p)
			if p.in_space and weapon.get("parameters", {}).get("kind", "") == "grenade":
				p.position += p.direction * p.speed * 0.5 * delta
			else:
				p.position = p.start.lerp(p.destination, clampf(p.age / p.flight, 0, 1))
			if weapon.get("parameters", {}).get("kind", "") == "grenade":
				if particles and trail_room > 0 and trail_view.has_point(p.position):
					_queue_trail(previous_visual, visual_position(p), grenade_style, GRENADE_TRAIL)
			if weapon.has("mortar"): p.elevation = maxf(0, p.life * 700.0)
			if weapon.has("airBomb"): p.elevation = maxf(0, float(p.bomb_height) - 0.5 * float(weapon.airBomb.get("gravity", 50)) * p.age * p.age)
			if p.life <= 0:
				impact(p, null, p.start)
				active.remove_at(index); pool.append(p)
			continue
		if is_instance_valid(p.target) and p.target.hp > 0 and p.age < float(data.get("trackingSeconds", 0)):
			var angle := rotate_toward(p.direction.angle(), p.position.direction_to(p.target.position).angle(), float(data.get("homingTurnRate", 0)) * delta)
			p.direction = Vector2.from_angle(angle)
		if p.initial_elevation == 1.0:
			p.elevation = 1.0
		else:
			# Speed and range stay constant for this flight.
			if p.descent_time <= 0.0:
				p.descent_time = maxf(0.2, minf(1, float(weapon.tuning.get("range", 1500)) / maxf(1, p.speed)))
			p.elevation = lerpf(float(p.initial_elevation), 1, minf(1, p.age / p.descent_time))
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
			terrain = space.intersect_ray(query)
		var best: float = start.distance_to(terrain.position) if not terrain.is_empty() else travel + 1
		var victim = null
		p.shield_hit = false
		var hits: Dictionary = p.hit_actors
		for candidate in ray_candidates:
			if candidate.exploded or candidate.team == team or hits.has(candidate.actor_id): continue
			if candidate.shield_hp > 0 and not candidate.visual.shield_layers.is_empty():
				var shield_fraction := shield_ray(candidate, start, end, reuse_shields)
				if shield_fraction <= 1 and shield_fraction * travel < best:
					best = shield_fraction * travel; victim = candidate; p.shield_hit = true
			var offset: Vector2 = start - candidate.position
			var b: float = offset.dot(direction)
			var squared := offset.length_squared()
			var discriminant := b * b - squared + 40 * 40
			if discriminant < 0: continue
			var chord := sqrt(discriminant)
			var distance := maxf(0, -b - chord)
			if distance <= travel and distance < best and (squared <= 1600 or -b + chord >= 0):
				best = distance; victim = candidate; p.shield_hit = false
		p.position = start + direction * minf(best, travel)
		p.remaining -= travel
		p.trail_clock += delta
		if particles and p.trail_clock > 0.025 and trail_room > 0 and trail_view.has_point(p.position) and data.has("trail"):
			p.trail_clock = 0
			_queue_trail(start, p.position, p.trail_style, data.trail)
		if victim != null or not terrain.is_empty():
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
			active.remove_at(index); pool.append(p)
	shield_boxes.clear()
	if batch: native_query.finish()
	if not trail_indices.is_empty():
		trails.emit_batch(trail_points, trail_indices)
		trail_points.clear()
		trail_indices.clear()
	trails.step(delta)

func restore_snapshot(data: Dictionary) -> void:
	var shot := Shot.from_record(data)
	if managed_styles and shot.weapon.projectile.has("trail"):
		shot.trail_style = trails.style_index(shot.weapon.projectile.trail)
	active.append(shot)

func remote_owner_shot(p: Shot) -> bool:
	return world.network != null and world.is_authority and p.owner.owner_peer > 0 and p.owner.owner_peer != LobbyClient.peer_id and not p.client_confirmed

func impact(record, victim, source: Vector2) -> void:
	snapshot_valid = false
	var p: Shot = Shot.from_record(record) if record is Dictionary else record
	# Damage, splash and state changes may move or break a shield mid-volley.
	shield_boxes.clear()
	if not world.is_authority:
		if world.network.owners.local(p.owner): world.network.owners.queue_hit(p.owner,p,victim,p.position,p.shield_hit)
		return
	if remote_owner_shot(p): return
	var weapon: Dictionary = preload("res://scripts/core/developer_weapon_rules.gd").attenuate(p.weapon,int(p.hit_ordinal))
	if victim != null:
		victim.apply_weapon_hit(weapon, source, p.owner, p.shield_hit)
		world.combat_event.emit(p.owner, "hitConfirm", {"victim": victim.actor_id})
	var native: Dictionary = weapon.get("nativePayload", {})
	var inner := preload("res://scripts/core/weapon_distances.gd").inner(weapon)
	var outer := preload("res://scripts/core/weapon_distances.gd").outer(weapon)
	inner=minf(float(weapon.get("explosionInnerRadius",0)) if weapon.has("explosionEdgeMultiplier") else inner,outer)
	if outer > 0:
		var splash := weapon.duplicate()
		splash["areaDamage"] = true
		splash.damageComponents = weapon.get("explosionDamageComponents", weapon.get("damageProfile",{}).get("area",{}).get("components",weapon.get("damageComponents", {})))
		var dp := float(weapon.get("explosionDp", native.get("DpDamage", 0)))
		for building in world.city.nearby_buildings(p.position,outer):
			if building.hp <= 0 or building.body == p.direct_building and not weapon.has("explosionDamage"): continue
			var nearest: Vector2 = Vector2(p.position).clamp(building.wall.position, building.wall.end)
			var distance: float = nearest.distance_to(p.position)
			if distance > outer: continue
			world.city.damage_building(building.body, scaled_splash(splash, preload("res://scripts/core/developer_weapon_rules.gd").falloff(weapon,distance,inner,outer), dp), p.owner)
		for other in world.spatial.nearby_damage(p.position, outer):
			if other.team == p.owner.team or other == victim and not weapon.has("explosionDamage"): continue
			var factor := preload("res://scripts/core/developer_weapon_rules.gd").falloff(weapon,other.position.distance_to(p.position),inner,outer)
			other.apply_weapon_hit(scaled_splash(splash, factor, dp), p.position, p.owner)
	world.weapon_impact(weapon,p.position,p.direction.angle(),p.owner==world.player)

func texture(file: String) -> Texture2D:
	if not textures.has(file): textures[file] = load(file)
	return textures[file]

# Cache sheet geometry per flight. The pooled dictionary is replaced on
# launch, and only gameplay fields are serialized in network snapshots.
class ShotArt:
	var sheet: Texture2D
	var frames: int
	var fps: float
	var cell: Vector2
	var rect: Rect2
	var radius: float
	var tracer: float
	var alpha: Color
	var forward: float
	var rotation: float
	var spin: float
	var simple: bool

	func _init(p: Shot, data: Dictionary, tex: Texture2D) -> void:
		sheet = tex
		frames = maxi(1, int(data.get("frames",1)))
		fps = float(data.get("frameFps",0))
		cell = Vector2(tex.get_width() / frames, tex.get_height())
		var dimensions := cell * float(data.get("scale",1)) * 2.6
		dimensions.y *= float(data.get("lengthScale",1))
		rect = Rect2(-dimensions/2, dimensions)
		radius = dimensions.length()/2 + 65
		if data.get("tracer",false) and not data.has("trail"):
			tracer = minf(65, p.speed*0.035)
		alpha = Color(1,1,1,float(data.get("alpha",1)))
		forward = float(data.get("forwardOffset",0))
		rotation = float(data.get("rotation",0))
		spin = float(data.get("spinDegreesPerSecond",0))
		simple = not p.ground and not p.weapon.has("mortar") and p.weapon.get("parameters",{}).get("kind","") != "grenade"

func _draw() -> void:
	var trail_bounds := world.render_rect.grow(80)
	if not trails.is_empty(): trails.paint(self, trail_bounds)
	for p: Shot in active:
		if p.weapon.has("mortar"):
			var radius := float(p.weapon.mortar.get("blastRadius", 100))
			var color := Color("c9b780") if p.owner.team == world.player.team else Color("d97875")
			if not world.presentation_contains(p.destination, radius) and not world.presentation_contains(visual_position(p), 240): continue
			draw_set_transform(p.destination)
			draw_circle(Vector2.ZERO, radius, Color(color, 0.05))
			draw_arc(Vector2.ZERO, radius, 0, TAU, 32, Color(color, 0.5), 2)
			draw_arc(Vector2.ZERO, radius * 0.88, -PI/2, -PI/2 + TAU * clampf(p.age / p.flight, 0, 1), 32, color, 2)
			if p.life > 0.75: continue
		var art: ShotArt = p.art
		if art == null:
			var data: Dictionary = p.weapon.projectile
			if data.get("texture","").is_empty() or data.has("tether"): continue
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
		var frame := int(age * art.fps) % art.frames
		draw_set_transform(point,angle)
		if art.tracer > 0: draw_line(Vector2.ZERO,Vector2(0,art.tracer),Color("ffe8aa"),4)
		draw_texture_rect_region(art.sheet,art.rect,Rect2(Vector2(frame*art.cell.x,0),art.cell),art.alpha if art.simple else projectile_tint(p))
	for tether in tethers:
		var w: Dictionary = tether.weapon
		var data: Dictionary = w.projectile
		var spec: Dictionary = data.tether
		var extension := float(w.tuning.range) / float(w.tuning.speed)
		var reach := float(w.tuning.range) * minf(1, tether.age / extension) * minf(1, (extension + float(spec.hold) + float(spec.retract) - float(tether.age)) / maxf(0.01, float(spec.retract)))
		var origin: Vector2 = tether.owner.visual.muzzle_position(int(w.get("runtime_slot", tether.owner.slot)))
		var point := origin + Vector2.from_angle(float(tether.angle)) * reach
		if not world.render_rect.grow(120).intersects(Rect2(origin, Vector2.ZERO).expand(point).grow(1)): continue
		draw_set_transform(Vector2.ZERO)
		draw_line(origin, point, Color(str(spec.get("color", "#a58b66"))), float(spec.get("width", 1)) * 2.6, true)
		var tex := texture(data.texture)
		var size := tex.get_size() * float(data.get("scale", 1)) * 2.6
		draw_set_transform(point, float(tether.angle) + PI / 2)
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
			visual.apply_layer_transform(layer, sprite)
			var dimensions: Dictionary = layer.get("shieldHitbox", {})
			var box := ShieldBox.new()
			box.half = Vector2(float(dimensions.get("width", 14)), float(dimensions.get("length", 62))) / 5.2
			box.inverse = sprite.global_transform.affine_inverse()
			boxes.append(box)
		if reuse and previous_clip == visual.attack_clip and previous_state == visual.state_clip:
			shield_boxes[actor] = boxes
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

func _intercept(delta: float) -> void:
	missiles.clear()
	const DEFAULT_INTERCEPT := ["melee", "vulcan"]
	for p: Shot in active:
		if p.hp > 0 and p.life > 0 and "vulcan" in p.weapon.projectile.get("interceptedBy", DEFAULT_INTERCEPT): missiles.append(p)
	if missiles.is_empty(): return
	var cells := {}
	const NO_BULLETS := []
	for p: Shot in active:
		if "vulcan" in str(p.weapon.get("category", "")) or p.weapon.get("parameters", {}).get("kind", "") == "head_vulcan":
			var cell := Vector2i(Vector2(p.position) / 256)
			if not cells.has(cell): cells[cell] = []
			cells[cell].append(p)
	for missile: Shot in missiles:
		var cell := Vector2i(Vector2(missile.position) / 256)
		for x in range(-1, 2):
			for y in range(-1, 2):
				for bullet: Shot in cells.get(cell + Vector2i(x, y), NO_BULLETS):
					if bullet.owner.team == missile.owner.team or bullet.life <= 0 or missile.life <= 0: continue
					var relative: Vector2 = bullet.position - missile.position
					var travel: Vector2 = (bullet.direction * bullet.speed - missile.direction * missile.speed) * delta
					var t := clampf(-relative.dot(travel) / maxf(0.0001, travel.length_squared()), 0, 1)
					if (relative + travel * t).length_squared() > 900: continue
					if not world.line_clear(bullet.position, missile.position): continue
					missile.hp -= float(bullet.weapon.get("damage", 0)); bullet.life = 0
					if missile.hp <= 0:
						missile.life = 0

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
		flame.direction = Vector2.from_angle(actor.facing)
		var count := mini(int(spec.pulses), ceili(float(flame.age) / (float(spec.duration) / float(spec.pulses))))
		while flame.pulses < count:
			flame.pulses += 1
			if not world.is_authority: continue
			for target in world.spatial.nearby_damage(flame.position, float(spec.range) + 25):
				if target.team == actor.team: continue
				var offset: Vector2 = target.position - flame.position
				if absf(wrapf(offset.angle() - actor.facing, -PI, PI)) > float(spec.halfAngle) + atan2(25, maxf(1, offset.length())): continue
				if not world.line_clear(flame.position, target.position): continue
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
				var point: Vector2 = Vector2(flame.position).clamp(building.wall.position, building.wall.end)
				var offset: Vector2 = point - flame.position
				if offset.length() <= float(spec.range) and absf(wrapf(offset.angle() - actor.facing, -PI, PI)) <= float(spec.halfAngle): world.city.damage_building(building.body, w, actor)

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
		return p.destination - Vector2(0, maxf(0, float(p.life)) * 700.0)
	if p.ground and not p.in_space and p.weapon.get("parameters", {}).get("kind", "") == "grenade" and not p.weapon.has("airBomb"):
		elevation += sin(clampf(float(p.age)/maxf(0.01,float(p.flight)),0,1)*PI)*100
		var landed_age := float(p.age) - float(p.flight)
		if landed_age > 0 and landed_age < 0.8:
			elevation += absf(sin(landed_age * PI / 0.4)) * minf(20, float(p.speed)*0.02) * pow(1-landed_age/0.8,2)
	return p.position + p.direction * float(data.get("forwardOffset",0))*2.6 - Vector2(0,elevation)

func visual_angle(record) -> float:
	var p: Shot = Shot.from_record(record) if record is Dictionary else record
	var data: Dictionary = p.weapon.projectile
	if p.weapon.has("mortar"): return PI + deg_to_rad(float(data.get("rotation",0)))
	return p.direction.angle()+PI/2+deg_to_rad(float(data.get("rotation",0))+float(data.get("spinDegreesPerSecond",0))*float(p.age))

func _process(_delta: float) -> void:
	var content: bool = not active.is_empty() or not trails.is_empty() or not tethers.is_empty()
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
