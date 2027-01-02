extends Node2D
## The battle authority owns both teams' support budgets and deadlines.
const RULES := {
	"bombing": {"cost":500, "cooldown":30},
	"field": {"cost":1000, "cooldown":180},
	"device": {"cost":1500, "cooldown":180},
}
const POINTS_PER_SECOND := 10.0
const DEFICIT_BONUS := 2.5
var _rules = preload("res://scripts/core/battle_backend.gd").required("WarStrategicSupport")
var training := false
var ready_at := [{}, {}]
var paid_second: int:
	get: return _rules.paid_second
	set(value): _rules.paid_second = value
const Device = preload("res://scripts/training/strategic_device.gd")
const FIELD_RADIUS := 3000.0
const FIELD_SECONDS := 60.0
const BLAST_RADIUS := 1500.0
const DIRECT_DAMAGE := 100000.0
const REACH := 155.0
const PLACE_TIME := 0.48
const HOLD_TIME := 1.0
const COUNTDOWN := 5.0
const AirRaid = preload("res://scripts/training/bombing_run.gd")
var raids := AirRaid.new()
var world
var devices: Array = []
# Negative IDs below -1 leave actor IDs and the "no target" sentinel intact.
var next_id := -2
var bursts: Array = []
var field: Vector2:
	get: return _rules.field
	set(value): _rules.field = value
var remaining: float:
	get: return _rules.remaining
	set(value): _rules.remaining = value
# A team cannot launch another field until its previous one has expired.
# The newest field always expires last.
var previous_field: Vector2:
	get: return _rules.previous_field
	set(value): _rules.previous_field = value
var previous_remaining: float:
	get: return _rules.previous_remaining
	set(value): _rules.previous_remaining = value
var was_inside: bool:
	get: return _rules.was_inside
	set(value): _rules.was_inside = value
# Local range prop. Keep it outside the target, blast and network device lists.
var training_crate: Device
var nuclear: Texture2D
# The wave travels for one second. Each point is exposed for ten 100 ms pulses.
const PULSE := 0.1
const TRAVEL_STEPS := 10
const EXPOSURE := 10
const ACTIVE_SECONDS := (TRAVEL_STEPS+EXPOSURE)*PULSE

func _init():
	_rules.configure(RULES, POINTS_PER_SECOND, DEFICIT_BONUS, FIELD_RADIUS, BLAST_RADIUS,
		DIRECT_DAMAGE, TRAVEL_STEPS, EXPOSURE, PULSE)

func _ready():
	world = get_parent()
	training = Session.room.get("training",false) and LobbyClient.battle.is_empty()
	raids.world = world
	add_child(raids)
	# Above mortar shells (450), below the HUD and unit plates (512).
	z_index = 480

func jam_at(center: Vector2, keep_active := false):
	_rules.jam(center, keep_active, FIELD_SECONDS, world.player.position)
	refresh_map()

func jammed(point: Vector2) -> bool:
	return _rules.jammed(point)

func crosses_field(start: Vector2, end: Vector2) -> bool:
	return _rules.crosses(start, end)

func refresh_map():
	var cache = get_node("/root/MapCache")
	if cache.world == world: cache.refresh()

func income(team:int) -> float:
	return _rules.income(Session.room.get("variant") == "breakthrough", world.gauge[team], world.gauge[1-team])

func _pay_teams():
	_rules.pay(world.elapsed, Session.room.get("variant") == "breakthrough", world.gauge, world.economy.tactical_points)

func cooldown(team:int, kind:String) -> float:
	return _rules.cooldown(ready_at[team], kind, world.elapsed)

func available(actor, kind:String) -> bool:
	return actor != null and _rules.available(actor.state_kernel, kind, training,
		world.ended or world.suspended, world.elapsed, ready_at, world.economy.tactical_points)

func device_position(center:Vector2, team:int) -> Vector2:
	var bounds := Rect2(0,0,Session.city.width,Session.city.height).grow(-Device.RADIUS)
	for base in world.recall_bases(team):
		var origin := Vector2(base.x,base.y)
		if origin.distance_squared_to(center) > 1.0: continue
		var front := Vector2.RIGHT if team == 0 else Vector2.LEFT
		for radius in range(220, 621, 50):
			for i in 16:
				var point := origin + front.rotated(TAU*i/16.0) * radius
				if not bounds.has_point(point) or world.city.grid.is_point_solid(world.city.cell_for(point)): continue
				if world.city.nearby_buildings(point,Device.RADIUS*2).any(func(b):return b.hp>0 and b.wall.grow(Device.RADIUS).has_point(point)): continue
				if devices.any(func(d):return d.position.distance_to(point) < Device.RADIUS*2): continue
				return point
	return Vector2.INF

func deploy(kind,point:Vector2,requester=null) -> bool:
	if not world.is_authority or not kind is String or not point.is_finite() or not Rect2(0,0,Session.city.width,Session.city.height).has_point(point): return false
	var actor = requester if requester != null else world.player
	if not available(actor,kind): return false
	var team:int = actor.team
	if kind == "device":
		point = device_position(point,team)
		if not point.is_finite(): return false
	if not training:
		_rules.purchase(team, kind, world.elapsed, ready_at[team], world.economy.tactical_points)
	if kind == "bombing":
		raids.request(actor,point,next_id)
		next_id -= 1
	elif kind == "field":
		jam_at(point,not training)
	elif kind == "device":
		spawn(point)
	return true

func find_device(id:int):
	for d in devices:
		if d.actor_id == id: return d
	return null

func spawn(point: Vector2, replica_id:int = -1):
	var d := Device.new()
	d.actor_id = replica_id if replica_id < -1 else next_id
	if replica_id == -1: next_id -= 1
	d.position = point
	d.support = self
	add_child(d)
	devices.append(d)
	refresh_map()
	return d

func freight_position(a) -> Vector2:
	var bounds := Rect2(0,0,Session.city.width,Session.city.height).grow(-Device.RADIUS)
	var forward := Vector2.from_angle(a.facing)
	for angle in [0.0,0.48,-0.48,0.96,-0.96]:
		for reach in [100.0,134.0]:
			var point: Vector2 = a.position + forward.rotated(angle)*reach
			if not bounds.has_point(point) or world.city.grid.is_point_solid(world.city.cell_for(point)): continue
			if not world.line_clear(a.position,point): continue
			if world.city.nearby_buildings(point,Device.RADIUS*2).any(func(b):return b.hp>0 and b.wall.grow(Device.RADIUS).has_point(point)): continue
			if devices.any(func(d):return d.position.distance_to(point) < Device.RADIUS*2): continue
			return point
	return Vector2.INF

func spawn_crate() -> bool:
	if not training or not world.is_authority or world.player.cargo != null or world.player.hp <= 0: return false
	var point := freight_position(world.player)
	if not point.is_finite(): return false
	if training_crate == null:
		training_crate = Device.new()
		training_crate.freight = true
		training_crate.support = self
		add_child(training_crate)
	training_crate.position = point
	return true

func eligible(a, deploying:=false) -> bool:
	var u: Dictionary = a.model.unit
	# Claw rigs also have weapon sockets, but cannot grip the carrying handle.
	return _rules.eligible(a.state_kernel, deploying, a.on_foot(), a.UnitEnvironment.airborne(a),
		u.get("hasHands",u.id not in ["MSM_03","MSM_04"]), "MS" in u.get("unitTags",[]),
		u.id in preload("res://scripts/core/humanoid_rig_adapter.gd").SPECIAL_CHASSIS,
		u.skeleton.has("RightArm") and (u.skeleton.has("RightWeapon") or u.skeleton.has("ArmR_WeaponRoot")))

func nearby(a):
	if a.cargo != null or not eligible(a) or not a.can_emergency_return(): return null
	var best := REACH
	var found = null
	if training_crate != null and training_crate.carrier == null:
		var distance: float = training_crate.position.distance_to(a.position)
		if distance <= best and world.line_clear(a.position,training_crate.position):
			best = distance
			found = training_crate
	for d in devices:
		if d.carrier != null or d.fuse >= 0 or d.hp <= 0: continue
		var dist: float = d.position.distance_to(a.position)
		if dist <= best and world.line_clear(a.position,d.position):
			best = dist
			found = d
	return found

func handle(a, input: Dictionary) -> Dictionary:
	if world.is_authority and a.cargo == null and input.get("interact",false):
		var d = nearby(a)
		if d != null: d.pickup(a)
	if a.cargo == null: return input
	var item = a.cargo
	item.pressed = not item.freight and input.get("fire",false)
	var put_down: bool = item.freight and (input.get("interact",false) or input.get("fire",false))
	if world.is_authority and (put_down or input.get("drop_device",false) or input.get("secondary",false)):
		item.place(false)
	var free: bool = item.action == "" and not item.pressed and item.local_hold < HOLD_TIME
	return {"aim":input.get("aim",Vector2.from_angle(a.facing)) if item.action == "" else Vector2.from_angle(a.facing),
		"move":input.get("move",Vector2.ZERO) if free else Vector2.ZERO, "boost":free and input.get("boost",false)}

# Both the replica and authority resolve the interaction ray on the physics clock.
var focused_item

func update_focus() -> void:
	focused_item = nearby(world.player) if training_crate != null or not devices.is_empty() else null
	if training_crate != null: training_crate.highlight = training_crate == focused_item
	for d in devices: d.highlight = d == focused_item

func step(delta: float):
	if not world.is_authority or world.suspended or world.ended: return
	if not training: _pay_teams()
	raids.step(delta)
	if remaining > 0 and _rules.advance_field(delta, world.player.position):
		refresh_map()
	update_focus()
	if training_crate == null and devices.is_empty() and bursts.is_empty(): return
	if training_crate != null: training_crate.step(delta)
	for d in devices.duplicate():
		if d.hp <= 0: continue
		d.step(delta)
	for b in bursts:
		var previous: float = b.age
		b.age += delta
		if previous < ACTIVE_SECONDS: _advance_damage(b)
		if previous < ACTIVE_SECONDS and b.age >= ACTIVE_SECONDS: refresh_map()
	if not bursts.is_empty():
		bursts = bursts.filter(func(b):return b.age < 50.0/9)
		queue_redraw()

func reset():
	raids.restore([])
	if training_crate != null: training_crate.retire()
	for d in devices.duplicate(): d.retire()
	remaining = 0
	previous_remaining = 0
	was_inside = false
	bursts.clear()
	queue_redraw()
	refresh_map()

func detonate(d):
	show_burst(d.actor_id,d.position,0.0,d.operator.actor_id if is_instance_valid(d.operator) else -1)
	d.retire()

func show_burst(id:int, center:Vector2, age:float, owner:int=-1):
	if nuclear == null: nuclear = load("res://assets/effects/textures/Nuke_Hit_1.png")
	bursts.append({"id":id,"center":center,"age":age,"owner":owner,"next_tick":0,"hits":{}})
	if age < 0.6:
		GameAudio.play_global("res://assets/sounds/NukeWeapon_Hit_1.ogg")

# Per-target cap prevents riding the wave outwards for extra damage.
# The pulse cursor and counts also travel with host-migration checkpoints.
func _advance_damage(b:Dictionary):
	if not world.is_authority: return
	var source = world.actors[b.owner] if b.owner >= 0 and b.owner < world.actors.size() else null
	var last: int = _rules.last_tick(b.age)
	while b.next_tick <= last:
		var tick: int = b.next_tick
		b.next_tick += 1
		for a in world.actors:
			if a.hp <= 0 or a.awaiting_deployment: continue
			var amount := _pulse_damage(b,a,tick)
			if amount <= 0: continue
			var payload := {"id":"strategic_device","name":"战略兵器","category":"shell","damageComponents":{"shell":amount},
				"damage":amount,"trueDamage":amount,"areaDamage":true}
			a.apply_weapon_hit(payload,b.center,source)
		for other in devices.duplicate():
			var amount := _pulse_damage(b,other,tick)
			if amount > 0: other.hit(amount)

func _pulse_damage(b:Dictionary,target,tick:int) -> float:
	return _rules.pulse(b.hits, target.actor_id, target.position, b.center, tick)

func visible_signal(point:Vector2) -> bool:
	return not jammed(world.player.position) and not jammed(point)

func _draw():
	for b in bursts:
		if b.age >= 50.0/9: continue
		var frame := mini(49,int(b.age*9))
		# The 150 px MOD frame has a visible peak radius of about 68 px.
		var progress := clampf(b.age/(PULSE*TRAVEL_STEPS),0.0,1.0)
		var side := BLAST_RADIUS*150.0/68.0*maxf(progress,0.06)
		draw_texture_rect_region(nuclear,Rect2(b.center-Vector2.ONE*side/2,Vector2.ONE*side),Rect2(frame*150,0,150,150),Color(1,1,1,0.89))
		if progress < 1:
			draw_arc(b.center,BLAST_RADIUS*progress,0,TAU,160,Color(1,0.76,0.48,0.75),8,true)

func ray(start: Vector2, direction: Vector2, distance: float):
	var nearest = null
	for d in devices:
		if d.hp <= 0 or d.carrier != null: continue
		var t: float = _rules.ray(start, direction, d.position, Device.RADIUS)
		if t < distance:
			distance = t
			nearest = d
	return [nearest,distance]

func melee(a, direction: Vector2, reach: float, hits: Dictionary, weapon: Dictionary):
	var half_arc := float(weapon.get("spin_half_arc",-1.0))
	for d in devices.duplicate():
		if d.carrier != null or hits.has(d.get_instance_id()) or d.position.distance_to(a.position)>reach+Device.RADIUS: continue
		if half_arc >= 0:
			if not world.projectile_system.native_query.flame_overlap(d.position-a.position,direction.angle(),half_arc,Device.RADIUS): continue
		elif direction.dot(a.position.direction_to(d.position)) < cos(1.2): continue
		if not world.line_clear(a.position,d.position): continue
		hits[d.get_instance_id()] = true
		d.strike(a,weapon)

func splash(center: Vector2, inner: float, outer: float, weapon: Dictionary):
	for d in devices.duplicate():
		if d.carrier != null: continue
		var dist: float = center.distance_to(d.position)
		if dist > outer: continue
		var factor := preload("res://scripts/core/developer_weapon_rules.gd").falloff(weapon,dist,inner,outer)
		d.hit(float(weapon.get("explosionDamage",weapon.get("damage",0)))*factor)
