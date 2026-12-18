extends Node2D
const LIMIT := 2400
var last_draw_clock := -INF
var had_drawables := false
var world: WarBattleWorld
var active: Array = []
var pool: Array = []
var trails: Array = []
var flames: Array = []
var tethers: Array = []
var textures: Dictionary = {}
var terrain_ray := PhysicsRayQueryParameters2D.new()
var ray_exclusions: Array[RID] = []
# Separate scratch arrays preserve nested impact / damage event queries.
var ray_candidates: Array[WarCombatActor] = []
var guidance_candidates: Array[WarCombatActor] = []
var rng := RandomNumberGenerator.new()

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
	for unused in range(count):
		var angle := direction.angle() + deg_to_rad(rng.randf_range(-float(data.get("spreadAngle", 0)), float(data.get("spreadAngle", 0))))
		var p: Dictionary = pool.pop_back() if not pool.is_empty() else {}
		var speed := float(weapon.get("tuning", {}).get("speed", 1000))
		var lifetime := float(weapon.get("tuning", {}).get("lifetime", float(weapon.tuning.get("range", 1500)) / maxf(1, speed)))
		if not weapon.get("explicitLifetime", false) and not weapon.get("charged", false): lifetime *= (1.0 if data.has("tether") or weapon.id == "ZN_MS_09_ChestBeam" else 1.25) * (1.25 if weapon.get("category", "") == "cannon" else 1.0)
		var distance := speed * lifetime
		speed *= 1 + rng.randf_range(-1, 1) * float(data.get("speedVariation", 0))
		p.assign({"position": origin, "direction": Vector2.from_angle(angle), "owner": actor,
			"speed": speed, "remaining": distance, "life": lifetime, "age": 0.0,
			"weapon": weapon, "hit_actors": {}, "hit_ordinal": 0, "id": weapon.id, "pellet_index": unused, "target": weapon.get("guidance_target", actor.arsenal.guided_target(int(weapon.get("runtime_slot", -1)))) if float(data.get("trackingSeconds", 0)) > 0 else null,
			"in_space": actor.in_space, "elevation": actor.elevation, "initial_elevation": actor.elevation, "trail_clock": 0.0, "hp": float(data.get("hp", 0))})
		var ground: bool = data.get("groundTarget", false) or weapon.has("mortar") or weapon.has("airBomb")
		p["ground"] = ground
		p["start"] = origin
		if ground:
			var target: Vector2 = weapon.get("runtime_ground_target", actor.order_target)
			if target == Vector2.ZERO: target = origin + direction * distance
			target = origin + (target - origin).limit_length(float(weapon.get("mortar", {}).get("range", weapon.tuning.get("range", 1500))))
			if weapon.has("mortar"): target += Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * float(weapon.mortar.get("radius", 225))
			p["destination"] = target
			p["flight"] = maxf(0.1, float(weapon.get("mortar", {}).get("delay", origin.distance_to(target) / maxf(1, speed))))
			# Grenade fuse is independent of touchdown; other ground shots retain impact timing.
			if weapon.get("parameters", {}).get("kind", "") != "grenade": p.life = p.flight
			if weapon.has("mortar"): p.start = target; p.position = target; p.direction = Vector2.DOWN; p.speed = 0.0; p.elevation = p.life * 700.0
		if weapon.has("airBomb"):
			var height := maxf(0, actor.elevation - 3)
			var gravity := float(weapon.airBomb.get("gravity", 50))
			p.flight = maxf(0.01, sqrt(2 * height / gravity)); p.life = p.flight
			p.destination = origin + actor.velocity * p.flight; p["bomb_height"] = height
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

func step(delta: float) -> void:
	for index in range(tethers.size() - 1, -1, -1):
		var tether: Dictionary = tethers[index]
		tether.age += delta
		var spec: Dictionary = tether.weapon.projectile.tether
		var extension := float(tether.weapon.tuning.range) / float(tether.weapon.tuning.speed)
		if tether.owner.hp <= 0 or tether.age >= extension + float(spec.hold) + float(spec.retract): tethers.remove_at(index)
	_step_flames(delta)
	if world.is_authority: _intercept(delta)
	for index in range(active.size() - 1, -1, -1):
		var p: Dictionary = active[index]
		if p.life <= 0:
			if p.weapon.get("type", "") != "melee": impact(p, null, p.position)
			active.remove_at(index); pool.append(p); continue
		var simulate_contact: bool = world.is_authority or world.network.owners.local(p.owner)
		var weapon: Dictionary = p.weapon
		var data: Dictionary = weapon.projectile
		p.age += delta; p.life -= delta
		if p.ground:
			var previous_visual := visual_position(p)
			if p.get("in_space", false) and weapon.get("parameters", {}).get("kind", "") == "grenade":
				p.position += p.direction * p.speed * 0.5 * delta
			else:
				p.position = p.start.lerp(p.destination, clampf(p.age / p.flight, 0, 1))
			if weapon.get("parameters", {}).get("kind", "") == "grenade":
				if Session.settings.particles and world.presentation_contains(p.position) and trails.size() < 1600:
					trails.append({"from":previous_visual,"to":visual_position(p),"data":{"lifetime":0.35,"alpha":0.5},"life":0.35})
			if weapon.has("mortar"): p.elevation = maxf(0, p.life * 700.0)
			if weapon.has("airBomb"): p.elevation = maxf(0, float(p.bomb_height) - 0.5 * float(weapon.airBomb.get("gravity", 50)) * p.age * p.age)
			if p.life <= 0:
				impact(p, null, p.start)
				active.remove_at(index); pool.append(p)
			continue
		if is_instance_valid(p.target) and p.target.hp > 0 and p.age < float(data.get("trackingSeconds", 0)):
			var angle := rotate_toward(p.direction.angle(), p.position.direction_to(p.target.position).angle(), float(data.get("homingTurnRate", 0)) * delta)
			p.direction = Vector2.from_angle(angle)
		p.elevation = lerpf(float(p.initial_elevation), 1, minf(1, p.age / maxf(0.2, minf(1, float(weapon.tuning.get("range", 1500)) / maxf(1, p.speed)))))
		var start: Vector2 = p.position
		var travel := minf(float(p.remaining), float(p.speed) * delta)
		var end: Vector2 = start + p.direction * travel
		var collide: bool = simulate_contact and not data.get("noCollision", false)
		var terrain: Dictionary = {}
		if collide:
			terrain_ray.from = start
			terrain_ray.to = end
			terrain_ray.collision_mask = 1
			var friendly: Array = world.city.friendly_base_rids(p.owner.team)
			if p.owner.has_meta("roof_exit"):
				ray_exclusions.assign(friendly)
				for body in p.owner.get_meta("roof_exit"): ray_exclusions.append(body.get_rid())
				terrain_ray.exclude = ray_exclusions
			else:
				terrain_ray.exclude = friendly
			terrain = world.get_world_2d().direct_space_state.intersect_ray(terrain_ray)
		var best: float = start.distance_to(terrain.position) if not terrain.is_empty() else travel + 1
		var victim = null
		p["shield_hit"] = false
		ray_candidates.clear()
		if collide: world.spatial.query_into(ray_candidates, (start + end) / 2, travel / 2 + 80, true)
		for candidate in ray_candidates:
			if candidate.team == p.owner.team or p.get("hit_actors",{}).has(candidate.actor_id): continue
			var shield_fraction: float = shield_ray(candidate, start, end)
			if shield_fraction <= 1 and shield_fraction * travel < best:
				best = shield_fraction * travel; victim = candidate; p.shield_hit = true
			var offset: Vector2 = start - candidate.position
			var b: float = offset.dot(p.direction)
			var discriminant := b * b - offset.length_squared() + 40 * 40
			if discriminant < 0: continue
			var distance := maxf(0, -b - sqrt(discriminant))
			if distance <= travel and distance < best and (offset.length_squared() <= 1600 or -b + sqrt(discriminant) >= 0):
				best = distance; victim = candidate; p.shield_hit = false
		p.position = start + p.direction * minf(best, travel)
		p.remaining -= travel
		p.trail_clock += delta
		if Session.settings.particles and data.has("trail") and p.trail_clock > 0.025 and trails.size() < 1600 and world.presentation_contains(p.position):
			p.trail_clock = 0
			trails.append({"from": start, "to": p.position, "data": data.trail, "life": float(data.trail.get("lifetime", 0.1))})
		if victim != null or not terrain.is_empty():
			if not terrain.is_empty() and victim == null:
				p["direct_building"] = terrain.collider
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
	for index in range(trails.size() - 1, -1, -1):
		trails[index].life -= delta
		if trails[index].life <= 0: trails.remove_at(index)

func remote_owner_shot(p: Dictionary) -> bool:
	return world.network != null and world.is_authority and p.owner.owner_peer > 0 and p.owner.owner_peer != LobbyClient.peer_id and not p.get("client_confirmed", false)

func impact(p: Dictionary, victim, source: Vector2) -> void:
	if not world.is_authority:
		if world.network.owners.local(p.owner): world.network.owners.queue_hit(p.owner,p,victim,p.position,p.get("shield_hit",false))
		return
	if remote_owner_shot(p): return
	var weapon: Dictionary = preload("res://scripts/core/developer_weapon_rules.gd").attenuate(p.weapon,int(p.get("hit_ordinal",0)))
	if victim != null:
		victim.apply_weapon_hit(weapon, source, p.owner, p.get("shield_hit", false))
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
			if building.hp <= 0 or building.body == p.get("direct_building") and not weapon.has("explosionDamage"): continue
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

func _draw() -> void:
	var trail_bounds := world.render_rect.grow(80)
	for trail in trails:
		if not trail_bounds.intersects(Rect2(trail.from, Vector2.ZERO).expand(trail.to).grow(1)): continue
		var data: Dictionary = trail.data
		var offset: Vector2 = trail.to - trail.from
		if offset.length_squared() < 0.1: continue
		var opacity: float = float(data.get("alpha", 0.5)) * trail.life / maxf(0.001, float(data.get("lifetime", 0.1)))
		if data.get("texture", "").is_empty():
			draw_set_transform(Vector2.ZERO); draw_line(trail.from, trail.to, Color(0.85,0.9,0.75,opacity), 2.0, true); continue
		draw_set_transform(trail.from, offset.angle())
		draw_texture_rect(texture(data.texture), Rect2(0, -float(data.get("width", 5)) / 2, offset.length(), float(data.get("width", 5))), false, Color(1, 1, 1, opacity))
	for p in active:
		if p.weapon.has("mortar"):
			var radius := float(p.weapon.mortar.get("blastRadius", 100))
			var color := Color("c9b780") if p.owner.team == world.player.team else Color("d97875")
			if not world.presentation_contains(p.destination, radius) and not world.presentation_contains(visual_position(p), 240): continue
			draw_set_transform(p.destination)
			draw_circle(Vector2.ZERO, radius, Color(color, 0.05))
			draw_arc(Vector2.ZERO, radius, 0, TAU, 32, Color(color, 0.5), 2)
			draw_arc(Vector2.ZERO, radius * 0.88, -PI/2, -PI/2 + TAU * clampf(p.age / p.flight, 0, 1), 32, color, 2)
			if p.life > 0.75: continue
		var data: Dictionary = p.weapon.projectile
		if data.get("texture", "").is_empty() or data.has("tether"): continue
		var tex := texture(data.texture)
		var frames := maxi(1, int(data.get("frames", 1)))
		var cell := Vector2(tex.get_width() / frames, tex.get_height())
		var frame := int(float(p.age) * float(data.get("frameFps", 0))) % frames
		var dimensions := cell * float(data.get("scale", 1)) * 2.6
		dimensions.y *= float(data.get("lengthScale", 1))
		var point := visual_position(p)
		if not world.presentation_contains(point, dimensions.length() / 2 + 65): continue
		draw_set_transform(point, visual_angle(p))
		if data.get("tracer", false) and not data.has("trail"): draw_line(Vector2.ZERO, Vector2(0, minf(65, p.speed * 0.035)), Color("ffe8aa"), 4)
		draw_texture_rect_region(tex, Rect2(-dimensions / 2, dimensions), Rect2(Vector2(frame * cell.x, 0), cell), projectile_tint(p))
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
func shield_ray(actor: WarCombatActor, start: Vector2, end: Vector2) -> float:
	if actor.shield_hp <= 0 or actor.exploded or actor.visual.shield_layers.is_empty(): return INF
	actor.visual.update_pose(0, false)
	var nearest := INF
	for layer in actor.visual.shield_layers:
		var sprite: Sprite2D = actor.visual.sprites[layer.name]
		if not actor.visual.layer_visible(layer): continue
		actor.visual.apply_layer_transform(layer, sprite)
		var origin: Vector2 = sprite.to_local(start - Vector2(0, actor.elevation))
		var delta: Vector2 = sprite.to_local(end - Vector2(0, actor.elevation)) - origin
		var dimensions: Dictionary = layer.get("shieldHitbox", {})
		var half := Vector2(float(dimensions.get("width", 14)), float(dimensions.get("length", 62))) / 5.2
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

func _intercept(delta: float) -> void:
	var cells := {}
	var missiles: Array = []
	for p in active:
		if p.hp > 0 and p.life > 0 and "vulcan" in p.weapon.projectile.get("interceptedBy", ["melee", "vulcan"]): missiles.append(p)
	if missiles.is_empty(): return
	for p in active:
		if "vulcan" in str(p.weapon.get("category", "")) or p.weapon.get("parameters", {}).get("kind", "") == "head_vulcan":
			var cell := Vector2i(Vector2(p.position) / 256)
			if not cells.has(cell): cells[cell] = []
			cells[cell].append(p)
	for missile in missiles:
		var cell := Vector2i(Vector2(missile.position) / 256)
		for x in range(-1, 2):
			for y in range(-1, 2):
				for bullet in cells.get(cell + Vector2i(x, y), []):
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

func visual_position(p: Dictionary) -> Vector2:
	var data: Dictionary = p.weapon.projectile
	var elevation := float(p.elevation)
	if p.weapon.has("mortar"):
		return p.destination - Vector2(0, maxf(0, float(p.life)) * 700.0)
	if p.ground and not p.get("in_space", false) and p.weapon.get("parameters", {}).get("kind", "") == "grenade" and not p.weapon.has("airBomb"):
		elevation += sin(clampf(float(p.age)/maxf(0.01,float(p.get("flight",1))),0,1)*PI)*100
		var landed_age := float(p.age) - float(p.get("flight", 1))
		if landed_age > 0 and landed_age < 0.8:
			elevation += absf(sin(landed_age * PI / 0.4)) * minf(20, float(p.get("speed",0))*0.02) * pow(1-landed_age/0.8,2)
	return p.position + p.direction * float(data.get("forwardOffset",0))*2.6 - Vector2(0,elevation)

func visual_angle(p: Dictionary) -> float:
	var data: Dictionary = p.weapon.projectile
	if p.weapon.has("mortar"): return PI + deg_to_rad(float(data.get("rotation",0)))
	return p.direction.angle()+PI/2+deg_to_rad(float(data.get("rotation",0))+float(data.get("spinDegreesPerSecond",0))*float(p.age))

func _process(_delta: float) -> void:
	var content := not active.is_empty() or not trails.is_empty() or not tethers.is_empty()
	if content != had_drawables or content and last_draw_clock != world.elapsed:
		last_draw_clock = world.elapsed
		had_drawables = content
		queue_redraw()

func projectile_tint(p: Dictionary) -> Color:
	var alpha := float(p.weapon.projectile.get("alpha", 1))
	if p.weapon.get("parameters", {}).get("kind", "") == "grenade" and p.life <= 2.0:
		var pulse := 0.5 + 0.5 * sin(float(p.age) * TAU * 4.0)
		return Color(1.0, 1.0-pulse*0.8, 1.0-pulse*0.8, alpha)
	return Color(1,1,1,alpha)
