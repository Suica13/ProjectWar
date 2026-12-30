extends "res://scripts/maps/carrier_defense.gd"
## Headquarters and field guns share acquisition and muzzle-event replication.
const Plans = preload("res://scripts/maps/field_structures.gd")
const Batch = preload("res://scripts/components/beam_batch.gd")
const GUN_SCALE := 2.5 * preload("res://scripts/core/map_rules.gd").FORTRESS_SCALE
const Emplacement = preload("res://scripts/maps/emplacement_weapon.gd")
var interceptors: Array[Dictionary] = []
var intercept_streaks: Array[Dictionary] = []
var towers: Array[Dictionary] = []
var weapon: Dictionary
var profiles := {}
var splash_targets: Array[WarCombatActor] = []

func setup(battle, sites: Array) -> void:
	world = battle
	weapon = base_weapon()
	profiles.tower = weapon
	for site in sites:
		add_tower(site)

func turret_weapon(kind:String) -> Dictionary:
	if profiles.has(kind): return profiles[kind]
	var spec:Array = Plans.TOWERS[kind]
	var family:String = spec[1].trim_prefix("Space_")
	if family=="BCN": family = "BM"
	var reach:float = spec[6] if family=="AA" else spec[6]*2.5
	var speed:float = spec[7]*(15.0 if family=="MS" else 24.0)
	var w := Emplacement.make(family,spec[3],spec[4],spec[5],reach,speed)
	w.id = "Tower_"+kind
	if family=="BM":
		w.beamColor = spec[8]
		w.tower_tint = Batch.COLORS[w.beamColor]
		w.muzzleEffects = ["Beam_Fire_1_"+w.beamColor]
		w.hitEffect = "Beam_Hit_1_S_"+w.beamColor
	profiles[kind] = w
	return w

# Local pixel centres relative to each rotating turret head. Cache a small
# unshaded additive draw list per gun, sharing the falloff texture and material.
const LAMP_CENTRES := {
	"MG":[Vector2(0,-7)], "AA":[Vector2(0,-4.5)], "BM":[Vector2(0,-4)],
	"MS":[Vector2(-1,1.5)], "CN":[Vector2(-8.5,-10.5),Vector2(8.5,-10.5),Vector2(-17.5,12.5),Vector2(17.5,12.5)],
	"Space_MG":[Vector2(0,-0.5)], "Space_CN":[Vector2(0,-0.5)],
	"Space_BCN":[Vector2(0,-0.5)], "Space_MS":[Vector2(-1,1.5)]
}
var led_halo: GradientTexture2D
var led_material: CanvasItemMaterial

func attach_lamps(gun: Sprite2D, model: String, building: Dictionary) -> void:
	if not LAMP_CENTRES.has(model): return
	if led_material == null:
		led_material = CanvasItemMaterial.new()
		led_material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		led_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		led_halo = GradientTexture2D.new()
		led_halo.width = 32
		led_halo.height = 32
		led_halo.gradient = Gradient.new()
		led_halo.gradient.offsets = PackedFloat32Array([0,0.26,0.6,1])
		led_halo.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0.58),Color(1,1,1,0.14),Color(1,1,1,0)])
		led_halo.fill = GradientTexture2D.FILL_RADIAL
		led_halo.fill_from = Vector2(0.5,0.5)
		led_halo.fill_to = Vector2(1,0.5)
	var leds := Node2D.new()
	leds.name = "StatusLED"
	leds.material = led_material
	leds.texture_filter = TEXTURE_FILTER_LINEAR
	leds.draw.connect(_draw_lamps.bind(leds,model))
	gun.add_child(leds)
	leds.visible = building.hp > 0 and building.get("online",true)
	building.lamps = leds

func _draw_lamps(leds:Node2D, model:String) -> void:
	var strip := model in ["MG","AA","BM"]
	var radius := Vector2(8,6.5) if strip else Vector2(5,5)
	var core := Vector2(3,1) if strip else Vector2.ONE
	for point: Vector2 in LAMP_CENTRES[model]:
		leds.draw_texture_rect(led_halo,Rect2(point-radius,radius*2),false,Color(0.08,1,0.52,0.52))
		leds.draw_rect(Rect2(point-core/2,core),Color(0.34,1,0.65,0.96))

func add_tower(site:Dictionary):
	var hp: Dictionary = world.city.buildings[site.id]
	var center := Vector2(site.x,site.y)
	var kind:String = site.get("kind","tower")
	var model:String = Plans.TOWERS[kind][1]
	var art:Array = Plans.MOUNTS[model]
	var scale_factor := float(site.get("mountScale",GUN_SCALE))
	var gun: Sprite2D
	if not world.headless_worker:
		var base := Sprite2D.new()
		base.texture = art[0]
		base.offset = Plans.pad_offset(model)
		base.texture_filter = TEXTURE_FILTER_NEAREST
		base.position = center
		base.scale = Vector2.ONE * scale_factor * Plans.pad_ratio(model)
		world.city.add_child(base)
		world.city.outlines.attach(base)
		gun = Sprite2D.new()
		gun.texture = art[1]
		gun.scale = Vector2.ONE * scale_factor / base.scale
		gun.rotation = site.rest + PI/2
		base.add_child(gun)
		if art.size()>3:
			var barrel := Sprite2D.new()
			barrel.texture = art[3]
			gun.add_child(barrel)
		attach_lamps(gun,model,hp)
		hp.mount = base
	var w := turret_weapon(kind)
	# A profile is shared by all guns of this kind. Attribute only this emplacement.
	if hp.has("builder_id"):
		w = w.duplicate()
		w.tower_builder = hp.builder_id
	towers.append({"tower":site.get("serial",towers.size()),"team":site.owner,"center":center,"weapon":w,
		"building":hp,"gun":gun,"yaw":site.rest,"rest":site.rest,"barrel":0,"tip":art[2]*scale_factor,
		"aa":model=="AA","profile":Batch.shell_profile(w),"volley":0,
		"bullet":null if world.headless_worker else load(w.projectile.texture),
		"scan":0.025*(towers.size()%6),"wait":0.0,"target":null})

	if model=="AA": interceptors.append(towers.back())

func remove_field_tower(id:int):
	towers = towers.filter(func(t):return t.tower!=id)
	interceptors = interceptors.filter(func(t):return t.tower!=id)

func muzzle(tower: Dictionary) -> Vector2:
	var offset:Vector2 = tower.tip
	if tower.barrel==0: offset.y = -offset.y
	return tower.center + offset.rotated(tower.yaw)

func tick(delta: float) -> void:
	for s in towers:
		if s.building.hp <= 0 or not s.building.get("online",true): continue
		if s.aa:
			s.wait = maxf(0.0,s.wait-delta)
			continue
		if not ready_to_fire(s,delta): continue
		var origin := muzzle(s)
		if not clear_path(s,origin,s.target.position): continue
		var w:Dictionary = s.weapon
		var spread := deg_to_rad(float(w.projectile.spreadAngle))*0.5
		var angle: float = s.yaw + randf_range(-spread,spread)
		var flash := {"tower_shot":s.tower}
		if w.has("tower_tint"): flash.bolt_tint = w.tower_tint
		else: flash.shell_flash = s.profile
		s.wait = w.tuning.interval
		if s.profile==Batch.MISSILE:
			flash.tower_target = s.target.actor_id
			s.volley = (s.volley+1)%4
			if s.volley==0: s.wait = 5.0
		world.asset_effect(w.muzzleEffects[0],origin,angle,false,false,flash)
		s.barrel ^= 1
	if not intercept_streaks.is_empty():
		for i in range(intercept_streaks.size()-1,-1,-1):
			intercept_streaks[i].time -= delta
			if intercept_streaks[i].time<=0: intercept_streaks.remove_at(i)
		world.projectile_system.queue_redraw()
	if rounds.is_empty(): return
	for i in range(rounds.size()-1,-1,-1):
		var shot: Dictionary = rounds[i]
		var w:Dictionary = shot.ship.weapon
		var distance := minf(shot.left,w.tuning.speed*delta)
		var start: Vector2 = shot.point
		if shot.target != null: guide(shot,delta)
		shot.age += delta
		shot.point += shot.dir*distance
		shot.left -= distance
		if not clear_path(shot.ship,start,shot.point):
			if world.is_authority: impact(shot,shot.point,null,false)
			rounds.remove_at(i)
		elif contact(shot,start) or shot.left <= 0:
			rounds.remove_at(i)
	world.projectile_system.queue_redraw()

# Resolve the ground track against the coverage disk, but aim and draw at the
# projected shell. The authority consumes the round before its landing damage.
func intercept_mortar(p, previous:Vector2, previous_visual:Vector2) -> bool:
	if not world.is_authority: return false
	for s in interceptors:
		if s.team==p.owner.team or not s.building.online or s.building.hp<=0 or s.wait>0: continue
		var nearest:Vector2 = previous if previous==p.position else Geometry2D.get_closest_point_to_segment(s.center,previous,p.position)
		if nearest.distance_squared_to(s.center)>Plans.INTERCEPT_RADIUS**2: continue
		var ratio := clampf(previous.distance_to(nearest)/maxf(0.001,previous.distance_to(p.position)),0,1)
		var hit := previous_visual.lerp(p.position-Vector2(0,p.elevation),ratio)
		s.yaw = s.center.angle_to_point(hit)
		s.wait = s.weapon.tuning.interval
		var tip := muzzle(s)
		s.barrel ^= 1
		world.asset_effect(s.weapon.muzzleEffects[0],tip,s.yaw,false,false,
			{"shell_flash":1,"small_muzzle":true,"tower_shot":s.tower,"intercept_at":hit})
		world.weapon_impact(s.weapon,hit,s.yaw,false,{"shell_hit":1,"elevation":0.0})
		return true
	return false

func play_intercept(index:int, tip:Vector2, angle:float, hit:Vector2):
	for s in interceptors:
		if s.tower!=index: continue
		s.yaw = angle
		if s.gun: s.gun.rotation = angle+PI/2
		if not world.headless_worker:
			GameAudio.play_at(s.weapon.sound,tip,world.player.position,"Sfx",1.0,false)
			intercept_streaks.append({"start":tip,"end":hit,"time":0.11})
			world.projectile_system.queue_redraw()
		return

func guide(shot:Dictionary,delta:float):
	var p:Dictionary = shot.ship.weapon.projectile
	var target = shot.target
	if not is_instance_valid(target) or target.hp<=0 or target.awaiting_deployment or target.team==shot.ship.team or shot.age>=p.trackingSeconds:
		shot.target = null
		return
	var field = world.strategic
	if field!=null and (field.jammed(shot.point) or field.jammed(target.position)):
		shot.target = null
		return
	shot.dir = Vector2.from_angle(rotate_toward(shot.dir.angle(),shot.point.angle_to_point(target.position),p.homingTurnRate*delta))

func launch(index: int, origin: Vector2, angle: float, target_id:=-1) -> void:
	if index >= towers.size():
		index = towers.find_custom(func(entry):return entry.tower == index)
	if index < 0:return
	var tower := towers[index]
	var w:Dictionary = tower.weapon
	if not world.is_authority:
		var radial: float = tower.center.angle_to_point(origin)
		var offset := signf(angle_difference(angle,radial)) * atan2(tower.tip.y,tower.tip.x)
		tower.yaw = radial - offset
		if tower.gun: tower.gun.rotation = tower.yaw+PI/2
	if not world.headless_worker:
		GameAudio.play_at(w.sound,origin,world.player.position,"Sfx",1.0,false)
	rounds.append({"ship":tower,"origin":origin,"age":0.0,"point":origin,"dir":Vector2.from_angle(angle),
		"left":float(w.tuning.range),"target":world.actors[target_id] if target_id>=0 and target_id<world.actors.size() else null})

func impact(shot:Dictionary, point:Vector2, victim, shielded:bool):
	var s:Dictionary = shot.ship
	var w:Dictionary = s.weapon
	var blast:float = w.get("explosionRadius",0.0)
	var fx := {"shell_hit":s.profile,"blast_size":blast,"elevation":0.0}
	if w.has("tower_tint"):
		fx = {"beam_end":shot.origin,"tint":w.tower_tint,"size":Vector2.ONE,"elevation":0.0,
			"speed":w.tuning.speed,"age":shot.age,"stop":true,"contact":true,
			"drain":minf(shot.age,Batch.REACH/w.tuning.speed)}
	elif s.profile==2 and victim!=null: fx.cannon_contact = true
	if shielded: fx.shield_block = true
	world.weapon_impact(w,point,shot.dir.angle(),false,fx)
	if blast<=0: return
	world.spatial.query_into(splash_targets,point,blast)
	for a in splash_targets:
		if a==victim or a.team==s.team or a.hp<=0 or a.awaiting_deployment or a.entry_remaining>0: continue
		var distance := a.position.distance_to(point)
		if distance>blast or not clear_path(s,point,a.position): continue
		var falloff := 1.0-0.5*smoothstep(blast*0.5,blast,distance)
		var area:Dictionary = world.projectile_system.scaled_splash(w,falloff,w.damageProfile.direct.dp)
		area.areaDamage = true
		a.cancel_emergency_return()
		a.apply_weapon_hit(area,point,null,world.projectile_system.shield_ray(a,point,a.position)<=1)

func paint_rounds(canvas: Node2D, bolts) -> void:
	for streak in intercept_streaks:
		var opacity:float = streak.time/0.11
		canvas.draw_line(streak.start,streak.end,Color(1,0.62,0.2,opacity*0.54),4)
		canvas.draw_line(streak.start,streak.end,Color(1,0.93,0.68,opacity),1.5)
	for shot in rounds:
		if not world.presentation_contains(shot.point,200):continue
		var s:Dictionary = shot.ship
		var w:Dictionary = s.weapon
		if w.has("tower_tint") and bolts:
			bolts.bolt(shot.point,shot.origin,shot.age,Vector2.ONE,w.tower_tint,true,w.tuning.speed)
			continue
		var extent:Vector2 = s.bullet.get_size()*float(w.projectile.scale)
		var center:Vector2 = shot.point + shot.dir*float(w.projectile.forwardOffset)
		if s.profile==Batch.MISSILE:
			extent *= 2.6
			if bolts: bolts.rocket_jet(center-shot.dir*extent.y*0.5,shot.dir,shot.age)
		elif bolts: bolts.tracer(center,shot.dir,extent.y,1.0)
		canvas.draw_set_transform(center,shot.dir.angle()+PI/2)
		canvas.draw_texture_rect(s.bullet,Rect2(-extent/2,extent),false)
	canvas.draw_set_transform(Vector2.ZERO)
