extends RefCounted
## A beacon owns one launch queue. Once airborne the rider owns the platform,
## so destroying the beacon cannot despawn a flight already in progress.
const CALL_SECONDS := 3.0
const COOLDOWN := 10.0
# Release builds omit WIP units from Catalog. Bind the two transport resources
# directly without making either aircraft available as a player loadout.
const PLATFORMS := [
	preload("res://resources/units/FFB_7Bst.tres"),
	preload("res://resources/units/DodaiYS.tres")
]
const RANGE := 220.0
const MOUNT := preload("res://scripts/components/sfs_mount.gd")
var field
var calls := {} # site ID -> [actor ID, launch time]
var cooldowns := {} # site ID -> ready time
var riders := {} # actor ID -> remaining platform HP

func _init(engineering):
	field = engineering

func _model(team:int) -> Dictionary:
	return PLATFORMS[team].variant("standard").unit

func can_ride(a:WarCombatActor) -> bool:
	if a.in_space or not a.sfs_unit.is_empty() or a.cargo != null or not a.can_emergency_return(): return false
	if a.exit_remaining > 0 or a.visual.attack_clip == "EnterPilot" or a.abilities.transformed or a.abilities.evasion > 0 or a.cliff_fall: return false
	if a.UnitEnvironment.airborne(a) or a.motor.tank or not a.motor.vehicle.is_empty(): return false
	return "CanUseSFS" in a.model.unit.get("transport",{}).get("loadTags",[])

func _in_range(a:WarCombatActor, b:Dictionary) -> bool:
	if b.kind != "sfs" or not b.online or b.hp <= 0 or b.owner != a.team: return false
	var p:Vector2 = b.body.position
	if a.position.distance_squared_to(p)>RANGE*RANGE: return false
	if a.relief != null and absf(a.relief.ground(a.position)-a.relief.ground(p))>10: return false
	return field.world.line_clear(a.position,field.world.city.building_contact(b,a.position).move_toward(a.position,3))

func nearest(a:WarCombatActor) -> String:
	if field.sites.is_empty() or not can_ride(a): return ""
	var best := INF
	var selected := ""
	for id in field.sites:
		var b:Dictionary = field.sites[id]
		if not _in_range(a,b): continue
		if calls.has(id) and calls[id][0] == a.actor_id: return id
		var d := a.position.distance_squared_to(b.body.position)
		if calls.has(id) or cooldowns.has(id): d += RANGE*RANGE
		if d < best:
			best = d
			selected = id
	return selected

func request(a:WarCombatActor, id:String) -> bool:
	var world = field.world
	if not world.is_authority or world.ended or world.suspended or not field.sites.has(id): return false
	if calls.has(id) or cooldowns.get(id,0.0) > world.elapsed or not can_ride(a) or not _in_range(a,field.sites[id]): return false
	for pending in calls.values():
		if pending[0] == a.actor_id: return false
	calls[id] = [a.actor_id,world.elapsed+CALL_SECONDS]
	return true

func remove_site(id:String) -> void:
	calls.erase(id)
	cooldowns.erase(id)

func step() -> void:
	var world = field.world
	if not world.is_authority: return
	if not cooldowns.is_empty():
		for id in cooldowns.keys():
			if world.elapsed >= cooldowns[id]: cooldowns.erase(id)
	if not calls.is_empty():
		for id in calls.keys():
			var pending:Array = calls[id]
			var a:WarCombatActor = world.actors[pending[0]]
			if not field.sites.has(id) or not can_ride(a) or not _in_range(a,field.sites[id]):
				calls.erase(id)
			elif world.elapsed + 0.00001 >= pending[1]:
				calls.erase(id)
				cooldowns[id] = world.elapsed + COOLDOWN
				_mount(a,float(_model(a.team).stats.hp))
	if not riders.is_empty():
		for index in riders.keys():
			var a:WarCombatActor = world.actors[index]
			if a.hp <= 0 or a.awaiting_deployment or a.sfs_unit.is_empty():
				_detach(a)

func _change_platform(a:WarCombatActor, platform:Dictionary) -> void:
	a.sfs_unit = platform
	var mounted := not platform.is_empty()
	a.visual.rotation = a.body_facing()
	a.visual.z_index = a.UnitEnvironment.SFS_RIDER_Z if mounted else 0
	if not a.awaiting_deployment and not a.exploded:
		# A ground body must not collide with an SFS in either direction.
		a.collision_layer = a.UnitEnvironment.SFS_BODY if mounted else a.UnitEnvironment.GROUND_BODY
		if field.world.is_authority or a == field.world.player:
			a.collision_mask = a.UnitEnvironment.SFS_BODY if mounted else 3
	a.drive_axes = false
	a.abilities.last_boost_tap = -10.0
	a.visual.strafe_weight = 0.0
	a.visual.pose_valid = false
	a.motor.configure(a.model)
	# Break the old nozzle trail and invalidate in-flight owner inputs now,
	# even if the next periodic snapshot is still several ticks away.
	if field.world.propulsion_fx != null: field.world.propulsion_fx.last.erase(a.actor_id)
	if field.world.is_authority and field.world.network != null and a.owner_peer > 0:
		field.world.network.owners.refresh_consequences(a)

func _mount(a:WarCombatActor, hp:float) -> void:
	riders[a.actor_id] = hp
	if not a.sfs_unit.is_empty(): return
	_change_platform(a,_model(a.team))
	a.arsenal.interrupt_artillery()
	a.abilities.evasion = 0.0
	a.tackle_remaining = 0.0
	a.velocity = a.velocity.project(Vector2.from_angle(a.facing))
	a.cliff_fall = false
	a.vertical_speed = 0
	if not field.world.headless_worker:
		var mount := MOUNT.new()
		mount.name = "SfsMount"
		a.add_child(mount)

func _detach(a:WarCombatActor) -> void:
	riders.erase(a.actor_id)
	var sprite := a.get_node_or_null("SfsMount")
	if sprite != null:
		a.remove_child(sprite)
		sprite.queue_free()
	if a.sfs_unit.is_empty(): return
	_change_platform(a,{})

func dismount(a:WarCombatActor) -> void:
	if not field.world.is_authority or a.sfs_unit.is_empty() or a.hp<=0: return
	if a.stun_remaining > 0 or not a.clash.is_empty() or a.tackle_remaining > 0: return
	# Never drop through the roof of a solid building.
	if not clear_below(a): return
	_detach(a)

func clear_below(a:WarCombatActor) -> bool:
	var radius := sqrt(a.hit_radius_squared)
	for b in field.world.city.nearby_buildings(a.position,radius):
		if b.hp>0 and b.wall.grow(radius).has_point(a.position): return false
	return true

func hit(a:WarCombatActor, hull_damage:float) -> void:
	if not field.world.is_authority: return
	for id in calls:
		if calls[id][0] == a.actor_id:
			calls.erase(id)
			break
	if not riders.has(a.actor_id) or hull_damage <= 0: return
	riders[a.actor_id] -= hull_damage
	if riders[a.actor_id] > 0: return
	field.world.asset_effect("Explosion_Hit_1",a.position,a.facing,false,true,{"elevation":a.elevation})
	if a.hp > 0 and not clear_below(a):
		a.position = field.world.city.open_position(a.position)
	_detach(a)

func reset() -> void:
	for index in riders.keys(): _detach(field.world.actors[index])
	calls.clear()
	cooldowns.clear()

func snapshot() -> Dictionary:
	if calls.is_empty() and cooldowns.is_empty() and riders.is_empty(): return {}
	return {"calls":calls.duplicate(true),"cooldowns":cooldowns.duplicate(),"riders":riders.duplicate()}

func restore(data:Dictionary) -> void:
	if data.is_empty() and calls.is_empty() and cooldowns.is_empty() and riders.is_empty(): return
	calls = data.get("calls",{}).duplicate(true)
	cooldowns = data.get("cooldowns",{}).duplicate()
	var remote:Dictionary = data.get("riders",{})
	var actors:Array = field.world.actors
	for index in riders.keys():
		if not remote.has(index): _detach(actors[index])
	for index in remote:
		if index is int and index >= 0 and index < actors.size(): _mount(actors[index],remote[index])
