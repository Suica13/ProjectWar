extends Node2D
## The battle authority owns both teams' support budgets and deadlines.
const RULES := {
	"bombing": {"cost":500, "cooldown":30},
	"field": {"cost":1000, "cooldown":180},
	"device": {"cost":1500, "cooldown":180},
}
const POINTS_PER_SECOND := 10.0
const DEFICIT_BONUS := 2.5
var training := false
var ready_at := [{}, {}]
var paid_second := 0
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
var field := Vector2.ZERO
var remaining := 0.0
# A team cannot launch another field until its previous one has expired.
# The newest field always expires last.
var previous_field := Vector2.ZERO
var previous_remaining := 0.0
var was_inside := false
# Local range prop. Keep it outside the target, blast and network device lists.
var training_crate: Device
var nuclear: Texture2D
# The wave travels for one second. Each point is exposed for ten 100 ms pulses.
const PULSE := 0.1
const TRAVEL_STEPS := 10
const EXPOSURE := 10
const ACTIVE_SECONDS := (TRAVEL_STEPS+EXPOSURE)*PULSE

func _ready():
	world = get_parent()
	training = Session.room.get("training",false) and LobbyClient.battle.is_empty()
	raids.world = world
	add_child(raids)
	# Above mortar shells (450), below the HUD and unit plates (512).
	z_index = 480

func jam_at(center: Vector2, keep_active := false):
	if keep_active and remaining > 0:
		previous_field = field
		previous_remaining = remaining
	else:
		previous_remaining = 0
	field = center
	remaining = FIELD_SECONDS
	was_inside = jammed(world.player.position)
	refresh_map()

func jammed(point: Vector2) -> bool:
	return (remaining > 0 and point.distance_squared_to(field) <= FIELD_RADIUS*FIELD_RADIUS) \
		or (previous_remaining > 0 and point.distance_squared_to(previous_field) <= FIELD_RADIUS*FIELD_RADIUS)

func crosses_field(start: Vector2, end: Vector2) -> bool:
	if remaining > 0 and field.distance_squared_to(Geometry2D.get_closest_point_to_segment(field,start,end)) <= FIELD_RADIUS*FIELD_RADIUS: return true
	return previous_remaining > 0 and previous_field.distance_squared_to(Geometry2D.get_closest_point_to_segment(previous_field,start,end)) <= FIELD_RADIUS*FIELD_RADIUS

func refresh_map():
	var cache = get_node("/root/MapCache")
	if cache.world == world: cache.refresh()

func income(team:int) -> float:
	if Session.room.get("variant")=="breakthrough": return POINTS_PER_SECOND
	return POINTS_PER_SECOND + (DEFICIT_BONUS if world.gauge[team] < world.gauge[1-team] else 0.0)

func _pay_teams():
	var second := floori(world.elapsed + 0.00001)
	if second <= paid_second: return
	for team in 2:
		world.economy.tactical_points[team] += (second - paid_second) * income(team)
	paid_second = second

func cooldown(team:int, kind:String) -> float:
	var seconds:float = float(ready_at[team].get(kind,0.0)) - world.elapsed
	return seconds if seconds > 0.00001 else 0.0

func available(actor, kind:String) -> bool:
	if not RULES.has(kind) or world.ended or world.suspended or actor == null or actor.hp <= 0 or actor.awaiting_deployment: return false
	var team:int = actor.team
	return team in [0,1] and (training or (cooldown(team,kind) <= 0 and world.economy.tactical_points[team] >= RULES[kind].cost))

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
		world.economy.tactical_points[team] -= RULES[kind].cost
		ready_at[team][kind] = world.elapsed + RULES[kind].cooldown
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
	if not u.get("hasHands",u.id not in ["MSM_03","MSM_04"]): return false
	return "MS" in u.get("unitTags",[]) and not u.id in preload("res://scripts/core/humanoid_rig_adapter.gd").SPECIAL_CHASSIS \
		and u.skeleton.has("RightArm") and (u.skeleton.has("RightWeapon") or u.skeleton.has("ArmR_WeaponRoot")) and (deploying or not a.broken_parts.has("rightArm")) \
		and a.hp > 0 and not a.on_foot() and not a.awaiting_deployment and a.parked_by < 0 and a.entry_remaining <= 0 \
		and not a.UnitEnvironment.airborne(a)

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

func step(delta: float):
	if not world.is_authority or world.suspended or world.ended: return
	if not training: _pay_teams()
	raids.step(delta)
	if remaining > 0:
		remaining = maxf(0,remaining-delta)
		var had_previous := previous_remaining > 0
		previous_remaining = maxf(0,previous_remaining-delta)
		var inside := jammed(world.player.position)
		if inside != was_inside or remaining == 0 or (had_previous and previous_remaining == 0):
			was_inside = inside
			refresh_map()
	if training_crate == null and devices.is_empty() and bursts.is_empty(): return
	var focus = nearby(world.player) if training_crate != null or not devices.is_empty() else null
	if training_crate != null:
		training_crate.highlight = training_crate == focus
		training_crate.step(delta)
	for d in devices.duplicate():
		if d.hp <= 0: continue
		d.highlight = d == focus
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
	var last := mini(TRAVEL_STEPS+EXPOSURE-1,floori((b.age+0.000001)/PULSE))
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
	var fraction: float = target.position.distance_to(b.center)/BLAST_RADIUS
	if fraction > 1.0: return 0
	var arrival := ceili(fraction*TRAVEL_STEPS)
	if tick < arrival or tick >= arrival+EXPOSURE: return 0
	var count := int(b.hits.get(target.actor_id,0))
	if count >= EXPOSURE: return 0
	b.hits[target.actor_id] = count+1
	return DIRECT_DAMAGE*(1.0-0.25*fraction)/EXPOSURE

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
		var delta: Vector2 = d.position-start
		var along := delta.dot(direction)
		var disc: float = Device.RADIUS*Device.RADIUS - delta.length_squared()+along*along
		if disc < 0: continue
		var half := sqrt(disc)
		var t := maxf(0,along-half)
		if along+half >= 0 and t < distance:
			distance = t
			nearest = d
	return [nearest,distance]

func melee(a, direction: Vector2, reach: float, hits: Dictionary, weapon: Dictionary):
	for d in devices.duplicate():
		if d.carrier != null or hits.has(d.get_instance_id()) or d.position.distance_to(a.position)>reach+Device.RADIUS: continue
		if direction.dot(a.position.direction_to(d.position)) < cos(1.2) or not world.line_clear(a.position,d.position): continue
		hits[d.get_instance_id()] = true
		d.strike(a,weapon)

func splash(center: Vector2, inner: float, outer: float, weapon: Dictionary):
	for d in devices.duplicate():
		if d.carrier != null: continue
		var dist: float = center.distance_to(d.position)
		if dist > outer: continue
		var factor := preload("res://scripts/core/developer_weapon_rules.gd").falloff(weapon,dist,inner,outer)
		d.hit(float(weapon.get("explosionDamage",weapon.get("damage",0)))*factor)
