extends "res://scripts/maps/carrier_defense.gd"
## Like carrier guns, mounts are installations, not roster actors. Only the
## authority fires. Each replicated muzzle event starts the matching tracer.
const GUN_SCALE := 2.5 * preload("res://scripts/core/map_rules.gd").FORTRESS_SCALE
const GUN := preload("res://assets/maps/pvp/Turret_MG_1_B.png")
const PAD := preload("res://assets/maps/pvp/Turret_MG_1_A.png")
var towers: Array[Dictionary] = []
var weapon: Dictionary
var bullet: Texture2D

func setup(battle, sites: Array) -> void:
	world = battle
	weapon = base_weapon()
	bullet = load(weapon.projectile.texture)
	for site in sites:
		var hp: Dictionary = world.city.buildings[site.id]
		var center := Vector2(site.x,site.y)
		var gun: Sprite2D
		if not world.headless_worker:
			var base := Sprite2D.new()
			base.texture = PAD
			base.texture_filter = TEXTURE_FILTER_NEAREST
			base.position = center
			base.scale = Vector2.ONE * GUN_SCALE * 2.0
			world.city.add_child(base)
			gun = Sprite2D.new()
			gun.texture = GUN
			gun.scale = Vector2.ONE * GUN_SCALE / base.scale
			gun.rotation = site.rest + PI/2
			base.add_child(gun)
			hp.mount = base
		towers.append({"tower":towers.size(),"team":site.owner,"center":center,"weapon":weapon,
			"building":hp,"gun":gun,"yaw":site.rest,"rest":site.rest,"barrel":0,
			"scan":0.025*(towers.size()%6),"wait":0.0,"target":null})

func muzzle(tower: Dictionary) -> Vector2:
	# 51x51 sprite, barrel tips (21,4) and (29,4) around pivot (25,25).
	var offset := Vector2(21.5,-4.0 if tower.barrel == 0 else 4.0)
	return tower.center + offset.rotated(tower.yaw) * GUN_SCALE

func tick(delta: float) -> void:
	for s in towers:
		if s.building.hp <= 0: continue
		if not ready_to_fire(s,delta): continue
		var origin := muzzle(s)
		if not clear_path(s,origin,s.target.position): continue
		var spread := deg_to_rad(float(weapon.projectile.spreadAngle))*0.5
		var angle: float = s.yaw + randf_range(-spread,spread)
		world.asset_effect(weapon.muzzleEffects[0],origin,angle,false,false,{"shell_flash":1,"tower_shot":s.tower})
		s.wait = INTERVAL
		s.barrel ^= 1
	if rounds.is_empty(): return
	for i in range(rounds.size()-1,-1,-1):
		var shot: Dictionary = rounds[i]
		var distance := minf(shot.left,weapon.tuning.speed*delta)
		var start: Vector2 = shot.point
		shot.point += shot.dir*distance
		shot.left -= distance
		if not clear_path(shot.ship,start,shot.point):
			if world.is_authority:world.weapon_impact(weapon,shot.point,shot.dir.angle(),false,{"shell_hit":1})
			rounds.remove_at(i)
		elif contact(shot,start) or shot.left <= 0:
			rounds.remove_at(i)
	world.projectile_system.queue_redraw()

func launch(index: int, origin: Vector2, angle: float) -> void:
	if index < 0 or index >= towers.size():return
	var tower := towers[index]
	if not world.is_authority:
		# The tracer has spread. Recover the gun axis from the actual barrel tip.
		var radial: float = tower.center.angle_to_point(origin)
		var offset := signf(angle_difference(angle,radial)) * atan2(4.0,21.5)
		tower.yaw = radial - offset
		if tower.gun: tower.gun.rotation = tower.yaw+PI/2
	if not world.headless_worker:
		GameAudio.play_at(weapon.sound,origin,world.player.position,"Sfx",1.0,false)
	rounds.append({"ship":tower,"point":origin,"dir":Vector2.from_angle(angle),"left":float(weapon.tuning.range)})

func paint_rounds(canvas: Node2D, bolts) -> void:
	var extent := bullet.get_size()*float(weapon.projectile.scale)
	for shot in rounds:
		if not world.presentation_contains(shot.point,100):continue
		var center: Vector2 = shot.point + shot.dir*float(weapon.projectile.forwardOffset)
		if bolts:bolts.tracer(center,shot.dir,extent.y,1.0)
		canvas.draw_set_transform(center,shot.dir.angle()+PI/2)
		canvas.draw_texture_rect(bullet,Rect2(-extent/2,extent),false)
	canvas.draw_set_transform(Vector2.ZERO)
