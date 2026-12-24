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
	var weapon: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/library/weapons/EF_100mmMG/weapon.json"))
	weapon.tuning.interval = INTERVAL
	weapon.damage = SHELL_DAMAGE
	weapon.damagePerShot = SHELL_DAMAGE
	weapon.damageComponents.shell = SHELL_DAMAGE
	weapon.damageProfile.direct.components.shell = SHELL_DAMAGE
	weapon.damageProfile.direct.dp = DP_DAMAGE
	weapon.nativePayload.ShellDamage = SHELL_DAMAGE
	weapon.nativePayload.DpDamage = DP_DAMAGE
	return weapon

func ready_to_fire(s: Dictionary, delta: float) -> bool:
	s.scan -= delta
	if s.scan <= 0:
		s.scan = 0.15
		s.target = null
		var best := INF
		world.spatial.query_into(candidates,s.center,s.weapon.tuning.range)
		for actor in candidates:
			if not valid_target(s,actor): continue
			var distance := actor.position.distance_squared_to(s.center)
			if distance < best and clear_path(s,s.center,actor.position):
				s.target = actor
				best = distance
	s.wait = maxf(0.0,s.wait-delta)
	var aiming := valid_target(s,s.target)
	var bearing: float = s.rest
	if aiming:
		var lead: Vector2 = s.target.position + s.target.velocity * (s.center.distance_to(s.target.position)/s.weapon.tuning.speed)
		bearing = s.center.angle_to_point(lead)
	s.yaw = rotate_toward(s.yaw,bearing,delta*PI*1.5)
	if s.gun: s.gun.rotation = s.yaw + PI/2
	if not world.is_authority or not aiming or s.wait > 0.00001: return false
	if absf(angle_difference(s.yaw,bearing)) > 0.06: return false
	return true

func setup(battle, bases: Array) -> void:
	world = battle
	z_index = 4
	for base in bases:
		if not base.has("ship"): continue
		var model: String = base.ship
		var key := "hq-"+str(base.id)
		var unit: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/units/"+model+".json")).variants[0].unit
		var aa: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/library/weapons/"+model+"_Turret_AA/weapon.json"))
		var weapon := base_weapon()
		# Keep the ship's own range, flight speed and visual assets.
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
				"team":base.owner,"weapon":weapon,"target":null,"side":2.0,"scan":guns.size()*INTERVAL/4.0,"wait":0.0})
		ships.append({"key":key,"center":center,"team":base.owner,"guns":guns,"weapon":weapon,"mount_scale":scale_unit})

func valid_target(s: Dictionary, a) -> bool:
	return is_instance_valid(a) and a.team!=s.team and a.hp>0 and not a.awaiting_deployment and a.entry_remaining<=0 and a.invulnerable<=0 and a.position.distance_squared_to(s.center)<=s.weapon.tuning.range**2

func clear_path(s: Dictionary, start: Vector2, end: Vector2) -> bool:
	ray.from=start
	ray.to=end
	ray.collision_mask=1
	ray.exclude=world.city.friendly_base_rids(s.team)
	return get_world_2d().direct_space_state.intersect_ray(ray).is_empty()

func tick(delta: float) -> void:
	for s in ships:
		if world.city.buildings[s.key].hp<=0:
			for mount in s.guns:
				if mount.gun: mount.gun.modulate = Color(0.49,0.53,0.58)
				mount.target = null
			continue
		for mount in s.guns:
			if not ready_to_fire(mount,delta): continue
			# Both ship INIs specify barrelY=6, barrelX=2, odd-shot offset=-4.
			var origin: Vector2 = mount.center + Vector2(6,mount.side).rotated(mount.yaw)*s.mount_scale
			if not clear_path(s,origin,mount.target.position): continue
			mount.side = -mount.side
			var aim: float = mount.yaw+deg_to_rad(randf_range(-0.5,0.5)*s.weapon.projectile.spreadDegrees)
			world.asset_effect(s.weapon.muzzleEffects[0],origin,aim,false,true,{"base_aa":int(s.team)})
			mount.wait = INTERVAL
	if rounds.is_empty(): return
	for i in range(rounds.size()-1,-1,-1):
		var shot: Dictionary = rounds[i]
		var step := minf(shot.left,shot.ship.weapon.tuning.speed*delta)
		var start: Vector2 = shot.point
		shot.point+=shot.dir*step
		shot.left-=step
		if shot.left<=0 or not clear_path(shot.ship,start,shot.point) or (world.is_authority and contact(shot,start)):
			rounds.remove_at(i)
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
	for actor in nearby_units:
		if actor.team==s.team or actor.hp<=0 or actor.awaiting_deployment or actor.entry_remaining>0: continue
		var nearest := Geometry2D.get_closest_point_to_segment(actor.position,start,shot.point)
		var distance: float = nearest.distance_squared_to(actor.position)
		if distance>14400.0: continue
		var shielded: bool = world.projectile_system.shield_ray(actor,start,shot.point)<=1
		if not shielded and distance>actor.hit_radius_squared: continue
		if not world.is_authority: return true
		actor.cancel_emergency_return()
		actor.apply_weapon_hit(s.weapon,start,null,shielded)
		if s.has("tower"):
			world.weapon_impact(s.weapon,nearest,shot.dir.angle(),false,{"shell_hit":1,"shield_block":shielded,"elevation":0.0})
		else:
			world.asset_effect(s.weapon.hitEffect,nearest,shot.dir.angle(),false,true,{"shield_block":shielded})
		return true
	return false

func _draw() -> void:
	for shot in rounds:
		var tail: Vector2 = shot.point-shot.dir*32
		draw_line(tail,shot.point,Color(1,0.57,0.19,0.42),6.0)
		draw_line(tail,shot.point,Color(1,0.93,0.64),2.5)
