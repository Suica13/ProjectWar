extends Node2D
## Fixed installations share the headquarters HP and never enter the player roster.
## Shared fortress and carrier turret fire control. Each mount tracks its own target.
const INTERVAL := 0.15
const SHELL_DAMAGE := 800
const DP_DAMAGE := 25
var candidates: Array[WarCombatActor] = []
var world
var ships: Array = []
var rounds: Array = []
var nearby_units: Array[WarCombatActor] = []
var ray := PhysicsRayQueryParameters2D.new()

static func base_weapon() -> Dictionary:
	return preload("res://scripts/maps/emplacement_weapon.gd").make("MG",SHELL_DAMAGE,DP_DAMAGE,INTERVAL,1500,1800)

# Scene sampling and event publication surround two numerical batches.
# Preserve existing dictionaries for construction, live editing and replay.
var _mounted: Array[Dictionary] = []
const MOUNT_STRIDE := 8
const SHELL_STRIDE := 6

func _mounts(delta: float, ground: bool) -> PackedFloat64Array:
	var solver = world.projectile_system.native_query
	solver.begin_defense(_mounted.size(),delta,true,world.is_authority)
	for s in _mounted:
		var interceptor: bool = ground and s.aa
		if not interceptor and s.scan <= delta:
			s.target = null
			world.spatial.native_grid.turret_targets(candidates, s.center, s.weapon.tuning.range, s.team)
			for actor in candidates:
				if clear_path(s, s.center, actor.position):
					s.target = actor
					break
		var tip: Vector2 = s.tip if ground else Vector2(6,s.side)
		if ground and s.barrel == 0: tip.y = -tip.y
		var tuning: Dictionary = s.weapon.tuning
		solver.queue_mount(s.center,tip,1.0 if ground else s.mount_scale,tuning.speed,tuning.range,
			tuning.interval,s.yaw,s.rest,s.wait,s.scan,s.team,s.volley if ground else 0,
			ground and s.weapon.category=="missile",interceptor,
			s.target.state_kernel if is_instance_valid(s.target) else null)
	return solver.evaluate_defense(true)

func _drive_gun(s: Dictionary, result: PackedFloat64Array, offset: int) -> Vector2:
	s.wait = result[offset]
	if s.get("aa",false): return Vector2.INF
	s.scan = result[offset+1]
	s.yaw = result[offset+2]
	if s.gun: s.gun.rotation = s.yaw + PI/2
	if result[offset+3] == 0: return Vector2.INF
	var origin := Vector2(result[offset+4],result[offset+5])
	if not clear_path(s,origin,s.target.position): return Vector2.INF
	s.wait = result[offset+6]
	return origin

func _advance_rounds(delta: float, ground: bool) -> void:
	var solver = world.projectile_system.native_query
	solver.begin_defense(rounds.size(),delta,false,world.is_authority)
	for shot: Dictionary in rounds:
		var t = shot.get("target")
		var tracked := is_instance_valid(t)
		var jammed: bool = tracked and world.strategic != null and (world.strategic.jammed(shot.point) or world.strategic.jammed(t.position))
		var w: Dictionary = shot.ship.weapon
		solver.queue_tower_shot(shot.point,shot.dir,shot.get("age",0.0),shot.left,w.tuning.speed,
			w.projectile.trackingSeconds if tracked else 0.0,w.projectile.homingTurnRate if tracked else 0.0,
			shot.ship.team,t.state_kernel if tracked else null,jammed)
	var result: PackedFloat64Array = solver.evaluate_defense(false)
	var changed := false
	for i in range(rounds.size()-1,-1,-1):
		var shot: Dictionary = rounds[i]
		var start: Vector2 = shot.point
		var sample := result
		var offset := i * SHELL_STRIDE
		if ground:
			if changed and shot.target != null:
				sample = solver.verify_guide(i,shot.target.state_kernel if is_instance_valid(shot.target) else null)
				offset = 0
			if sample[offset+5] == 0: shot.target = null
			shot.age += delta
		shot.point = Vector2(sample[offset],sample[offset+1])
		shot.dir = Vector2(sample[offset+2],sample[offset+3])
		shot.left = sample[offset+4]
		# Carrier shells expire before collision. Ground fire still checks
		# the last segment and can detonate against an obstruction.
		if not ground and shot.left <= 0:
			rounds.remove_at(i)
		elif not clear_path(shot.ship,start,shot.point):
			if ground and world.is_authority:
				impact(shot,shot.point,null,false)
				changed = true
			rounds.remove_at(i)
		elif (ground or world.is_authority) and contact(shot,start):
			rounds.remove_at(i)
			changed = true
		elif shot.left <= 0:
			rounds.remove_at(i)

func setup(battle, bases: Array) -> void:
	world = battle
	z_index = 4
	for base in bases:
		if not base.has("ship"): continue
		var model: String = base.ship
		var key := "hq-"+str(base.id)
		var unit: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/units/"+model+".json")).variants[0].unit
		var aa := preload("res://scripts/maps/emplacement_weapon.gd").make("AA",SHELL_DAMAGE,DP_DAMAGE,INTERVAL,1350,1800)
		var weapon := base_weapon()
		# Carrier point defense uses the small tracer profile.
		weapon.tuning.range = aa.tuning.range
		weapon.tuning.speed = aa.tuning.speed
		weapon.muzzleEffects = aa.muzzleEffects
		weapon.hitEffect = aa.hitEffect
		weapon.projectile = aa.projectile
		var hull: Sprite2D = world.city.building_sprites[key].sprite if world.city.building_sprites.has(key) else null
		var guns := []
		var center := Vector2(base.x,base.y)
		var scale_unit: float = base.mountScale
		var layers := {}
		for layer in unit.layers: layers[layer.name] = layer
		for mount in unit.vehicleController.turrets:
			var offset := Vector2(mount.x,-mount.y)*scale_unit
			var angle := float(base.angle)+deg_to_rad(mount.idleDir)
			var node: Sprite2D
			if hull:
				node = Sprite2D.new()
				node.texture = load(unit.materials.textures[layers[mount.id].texture])
				node.texture_filter = TEXTURE_FILTER_NEAREST
				node.scale = Vector2.ONE * scale_unit * float(layers[mount.id].scale)
				node.position = center+offset.rotated(base.spriteAngle)
				node.rotation = angle+PI/2
				world.city.add_child(node)
			guns.append({"center":center+offset.rotated(base.spriteAngle),"yaw":angle,"rest":angle,"gun":node,
				"team":base.owner,"weapon":weapon,"target":null,"side":2.0,"mount_scale":scale_unit,"scan":guns.size()*INTERVAL/4.0,"wait":0.0})
		ships.append({"key":key,"center":center,"team":base.owner,"guns":guns,"weapon":weapon,"mount_scale":scale_unit})

func clear_path(s: Dictionary, start: Vector2, end: Vector2) -> bool:
	# Use the projectile system's conservative mask only to prove empty space.
	# In occupied cells the physics ray still excludes this team's live base.
	var shots = world.projectile_system
	if shots.probe_sight and shots.native_query.clear_corridor(start, end): return true
	ray.from=start
	ray.to=end
	ray.collision_mask=1
	ray.exclude=world.city.friendly_base_rids(s.team)
	return get_world_2d().direct_space_state.intersect_ray(ray).is_empty()

func tick(delta: float) -> void:
	_mounted.clear()
	for ship in ships:
		if world.city.buildings[ship.key].hp <= 0:
			for mount in ship.guns:
				if mount.gun: mount.gun.modulate = Color(0.49,0.53,0.58)
				mount.target = null
		else:
			_mounted.append_array(ship.guns)
	if not _mounted.is_empty():
		var result := _mounts(delta,false)
		for i in _mounted.size():
			var mount := _mounted[i]
			var origin := _drive_gun(mount,result,i*MOUNT_STRIDE)
			if not origin.is_finite(): continue
			mount.side = -mount.side
			var aim: float = mount.yaw+deg_to_rad(randf_range(-0.5,0.5)*mount.weapon.projectile.spreadDegrees)
			world.asset_effect(mount.weapon.muzzleEffects[0],origin,aim,false,true,{"base_aa":int(mount.team)})
	if rounds.is_empty(): return
	_advance_rounds(delta,false)
	queue_redraw()

# Replayed through the existing shot effect event on remote clients.
func launch(team: int, origin: Vector2, angle: float) -> void:
	# The replicated event carries team and muzzle position. Find the actual
	# firing ship, including shots still in flight after a ship was destroyed.
	var source: Dictionary = {}
	var nearest := INF
	for ship in ships:
		if ship.team != team: continue
		var d := origin.distance_squared_to(ship.center)
		if d < nearest:
			source = ship
			nearest = d
	if not source.is_empty():
		rounds.append({"ship":source,"point":origin,"dir":Vector2.from_angle(angle),"left":source.weapon.tuning.range})

func contact(shot: Dictionary, start: Vector2) -> bool:
	var s: Dictionary = shot.ship
	world.spatial.query_into(nearby_units,start.lerp(shot.point,0.5),120.0+start.distance_to(shot.point)*0.5)
	var solver = world.projectile_system.native_query
	for actor in nearby_units:
		var nearest: Vector2 = solver.turret_contact(actor.state_kernel,s.team,start,shot.point)
		if not nearest.is_finite(): continue
		var shielded: bool = solver.event_shield
		if not world.is_authority: return true
		actor.cancel_emergency_return()
		actor.apply_weapon_hit(s.weapon,start,null,shielded)
		impact(shot,nearest,actor,shielded)
		return true
	return false

func impact(shot:Dictionary, point:Vector2, _victim, shielded:bool):
	world.asset_effect(shot.ship.weapon.hitEffect,point,shot.dir.angle(),false,true,{"shield_block":shielded})

func _draw() -> void:
	for shot in rounds:
		var tail: Vector2 = shot.point-shot.dir*32
		draw_line(tail,shot.point,Color(1,0.57,0.19,0.42),6.0)
		draw_line(tail,shot.point,Color(1,0.93,0.64),2.5)
