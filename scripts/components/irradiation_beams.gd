extends Node2D

# One stream per emitter. Only the authority applies pulses. Clients reconstruct
# the moving contact from the same slot and replicated aim, without shot spam.
const BeamFX = preload("res://scripts/components/beam_batch.gd")
const SHEATH := preload("res://shaders/irradiation_sheath.tres")
const RELEASE := 0.31
const STREAM_BLUE := Color("499ff3")
const MAX_SPARKS := 52

# Each sample keeps its own launch transform for its entire flight. Half-tick
# samples smooth the ribbon without changing the number of damaging pulses.
class Pulse:
	var born: float
	var damaging: bool
	var origin: Vector2
	var start: Vector2
	var axis: Vector2
	var limit: float
	var ground: bool
	var height: float
	var distance := 0.0
	var point: Vector2
	var ended := -1.0
	var hit := false

# One continuous stretch between impacts. Render and shed particles in
# world space, including when a nearer blocker splits the stream in two.
class Ribbon:
	var points := PackedVector2Array()
	var lengths := PackedFloat32Array()
	var length := 0.0
	var attached := false
	var contact := false

	func append(point: Vector2) -> void:
		if not points.is_empty():
			var gap := points[-1].distance_to(point)
			if gap < 0.05: return
			length += gap
		points.append(point)
		lengths.append(length)

	func at(distance: float) -> Vector2:
		if distance <= 0.0: return points[0]
		if distance >= length: return points[-1]
		var i := lengths.bsearch(distance)
		return points[i-1].lerp(points[i],(distance-lengths[i-1])/(lengths[i]-lengths[i-1]))

# World-space afterglow. A sweep leaves the shed particles behind.
class Spark:
	var start: Vector2
	var travel: Vector2
	var birth: float
	var life: float
	var size: float
	var point: Vector2
	var trail: Vector2
	var light: float

var streams: Array[Dictionary] = []
var candidates: Array[WarCombatActor] = []

func _ready() -> void:
	var glow := CanvasItemMaterial.new()
	glow.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	glow.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = glow
	z_index = 345

func start(actor: WarCombatActor, origin: Vector2, direction: Vector2, weapon: Dictionary) -> void:
	var slot := int(weapon.get("runtime_slot", actor.weapon_ids.find(weapon.id)))
	if slot < 0 or direction.is_zero_approx(): return
	for beam in streams:
		if beam.actor == actor and beam.age < beam.stop and beam.fade <= 0: return
	var clip = weapon.get("clip")
	if clip is String and not clip.is_empty() and actor.visual.model.animations.has(clip):
		actor.visual.play_attack(clip)
		actor.visual.pose_valid = false
	else:
		clip = ""
	var spec: Dictionary = weapon.irradiation
	var angles: Array = spec.get("angles",[])
	# One trigger, one heat debit and one network event. Each emitter has its
	# own blocker, pulse history and origin, including those behind the hull.
	if angles.is_empty():
		# Keep the selected alternating barrel through the warning and recoil.
		var selected := 0
		var nearest := INF
		var mounts: Array = weapon.get("muzzle",{}).get("mounts",[])
		if spec.get("short",false) and mounts.size()>1:
			for index in mounts.size():
				var d := origin.distance_squared_to(actor.visual.muzzle_position(slot,index))
				if d < nearest:
					selected = index
					nearest = d
		_open(actor,slot,origin,direction.angle(),weapon,clip,selected)
	else:
		for barrel in angles.size():
			var muzzle := actor.visual.muzzle_position(slot,barrel)
			_open(actor,slot,muzzle,actor.facing+deg_to_rad(angles[barrel]),weapon,clip,barrel)

func _open(actor: WarCombatActor, slot: int, origin: Vector2, angle: float, weapon: Dictionary, clip: String, barrel: int) -> void:
	var spec: Dictionary = weapon.irradiation
	var warning := maxf(0.0,spec.get("warningSeconds",0.5))
	var color_key: String = weapon.get("beamColor","Pink")
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([actor.actor_id,slot,origin,actor.visual.clock])
	actor.arsenal.stream_heading = actor.facing
	streams.append({"actor":actor, "slot":slot, "weapon":weapon, "angle":angle, "barrel":barrel,
		"primary":barrel == 0 or spec.get("angles",[]).is_empty(),
		"convergence":angle_difference(angle,actor.facing), "clip":clip,
		"age":-warning, "warning":warning, "speed":maxf(1,weapon.tuning.speed),
		"width":maxf(1,spec.width), "count":0, "fade":0.0, "origin":origin, "tip":origin,
		"guide":origin, "pulses":[], "paths":[], "emitted":0, "front":0.0,
		"spacing":float(spec.duration)/(2*spec.ticks), "stop":spec.duration,
		"muzzle":origin, "contact":false, "bursts":[], "burst_at":0.0, "lit":false, "tail":0.0,
		"sparks":[], "spark_next":0, "spark_credit":0.0, "rng":rng,
		"color":STREAM_BLUE if color_key=="Blue" else BeamFX.COLORS.get(color_key,BeamFX.COLORS.Pink)})

func _release(beam: Dictionary) -> void:
	if not beam.primary: return
	var actor: WarCombatActor = beam.actor
	if not is_instance_valid(actor): return
	actor.arsenal.stream_heading = INF
	if not beam.clip.is_empty() and actor.visual.attack_clip == beam.clip:
		actor.visual.attack_clip = ""
		actor.visual.pose_valid = false

func step(delta: float) -> void:
	if streams.is_empty(): return
	for i in range(streams.size()-1,-1,-1):
		var beam := streams[i]
		if beam.fade > 0:
			beam.fade += delta
			if beam.fade >= RELEASE: streams.remove_at(i)
			continue
		var actor: WarCombatActor = beam.actor
		if not is_instance_valid(actor):
			beam.fade = 0.001
			continue
		var spec: Dictionary = beam.weapon.irradiation
		var previous: float = beam.age
		var old_muzzle: Vector2 = beam.muzzle
		var old_origin: Vector2 = beam.origin
		var old_angle: float = beam.angle
		if previous < beam.stop and _interrupted(actor,beam):
			_release(beam)
			beam.stop = previous
			if not beam.lit:
				beam.fade = 0.001
				continue
		beam.age += delta
		if previous < beam.stop:
			beam.muzzle = actor.visual.muzzle_position(beam.slot,beam.barrel)
			beam.origin = actor.visual.displayed_muzzle(beam.muzzle)-Vector2.DOWN*actor.elevation
			var slew_time := clampf(beam.age,0,beam.stop)-maxf(previous,0)
			if slew_time > 0 and spec.turnRate > 0 and actor.order_target != Vector2.ZERO:
				beam.angle = rotate_toward(beam.angle, beam.muzzle.angle_to_point(actor.order_target), deg_to_rad(spec.turnRate)*slew_time)
			if beam.primary: actor.arsenal.stream_heading = beam.angle+beam.convergence
			if beam.age >= beam.stop: _release(beam)
			else: _guide(beam,actor)
		if beam.age < 0: continue
		if not beam.lit:
			beam.lit = true
			var world = get_parent().world
			if beam.primary:
				GameAudio.play_at(beam.weapon.get("sound",""),beam.muzzle,world.player.position,"Sfx",1.0,actor == world.player)
		# Reconstruct launches between updates even at low simulation rates.
		# The final, cosmetic sample closes the tail at the end of emission.
		var spacing: float = beam.spacing
		while beam.emitted <= 2*spec.ticks:
			var born: float = beam.emitted*spacing
			if born > minf(beam.age,beam.stop)+0.000001: break
			var f := clampf((born-previous)/maxf(delta,0.000001),0,1) if previous>=0 else 1.0
			var turn := clampf((born-maxf(previous,0))/maxf(0.000001,minf(beam.age,beam.stop)-maxf(previous,0)),0,1)
			var p := Pulse.new()
			p.born = born
			p.damaging = beam.emitted%2==0 and beam.emitted<2*spec.ticks
			p.origin = old_muzzle.lerp(beam.muzzle,f)
			p.start = old_origin.lerp(beam.origin,f)
			p.axis = Vector2.from_angle(lerp_angle(old_angle,beam.angle,turn))
			p.point = p.start
			p.ground = actor.relief != null and not actor.UnitEnvironment.airborne(actor)
			p.height = actor.relief.combat_height(actor) if p.ground else 0.0
			p.limit = _reach(actor,p.origin,p.axis,beam.weapon.tuning.range)
			beam.pulses.append(p)
			beam.emitted += 1
		_advance_pulses(beam,actor,delta)
	queue_redraw()

func _interrupted(actor: WarCombatActor, beam: Dictionary) -> bool:
	if actor.hp <= 0 or actor.awaiting_deployment: return true
	if actor.stun_remaining > 0 or actor.guarding or not actor.clash.is_empty(): return true
	if not is_finite(actor.arsenal.stream_heading) or beam.slot not in [actor.slot,actor.secondary_slot]: return true
	return actor.weapon_data(beam.slot).id != beam.weapon.id or actor.arsenal.damage_blocked(beam.slot)

func _reach(actor: WarCombatActor, start: Vector2, axis: Vector2, distance: float) -> float:
	if actor.relief == null or actor.UnitEnvironment.airborne(actor): return distance
	var aim_z := actor.aim_altitude if is_finite(actor.aim_altitude) else actor.relief.ground(actor.order_target)
	return actor.relief.shot_range(start,axis,distance,actor.relief.combat_height(actor),aim_z)

func _guide(beam: Dictionary, actor: WarCombatActor) -> void:
	# The prediction corridor follows the gun. It never steers live energy.
	var axis := Vector2.from_angle(beam.angle)
	var reach := _reach(actor,beam.muzzle,axis,beam.weapon.tuning.range)
	var height: float = actor.relief.combat_height(actor) if actor.relief != null and not actor.UnitEnvironment.airborne(actor) else INF
	var result := _contact(actor,beam.muzzle,axis,reach,beam.width,height,reach)
	beam.guide = beam.origin+axis*float(result.get("distance",reach))
	if beam.age < 0: beam.tip = beam.guide

func _contact(actor: WarCombatActor, origin: Vector2, axis: Vector2, distance: float, width: float, height: float, remaining := INF) -> Dictionary:
	if distance <= 0.00001: return {}
	var system = get_parent()
	var world = system.world
	var end := origin+axis*distance
	var terrain := get_world_2d().direct_space_state.intersect_ray(system.terrain_query(actor,actor.team,origin,end))
	var best := origin.distance_to(terrain.position) if not terrain.is_empty() else distance+1.0
	var victim: WarCombatActor
	var shield := false
	for field in system.i_fields:
		if field.actor.team == actor.team: continue
		var stop: float = field.intercept(origin,axis,distance,remaining,width)
		if stop < best:
			if is_finite(height) and actor.relief != null and not field.actor.UnitEnvironment.airborne(field.actor):
				if not actor.relief.clear(origin,field.actor.position,height,actor.relief.combat_height(field.actor)): continue
			best = stop
			victim = field.actor
	var reach := minf(distance,best)
	world.spatial.query_into(candidates,origin+axis*reach*0.5,reach*0.5+100+width*0.5,true)
	for target in candidates:
		if target.team == actor.team or target.exploded or target.hp <= 0 or target.awaiting_deployment: continue
		var offset := target.position-origin
		var along := offset.dot(axis)
		var radius := sqrt(target.hit_radius_squared)+width*0.5
		var lateral := offset.cross(axis)
		if along < -radius-40 or along-radius-40 >= best or absf(lateral) > radius+40: continue
		if is_finite(height) and actor.relief != null and not target.UnitEnvironment.airborne(target):
			if not actor.relief.clear(origin,target.position,height,actor.relief.combat_height(target)): continue
		if target.shield_hp > 0:
			var hit: float = system.shield_ray(target,origin,end)*distance
			if hit <= distance and hit < best:
				victim = target
				best = hit
				shield = true
				if hit <= along: continue
		if absf(lateral) > radius: continue
		var half := sqrt(maxf(0,radius*radius-lateral*lateral))
		if along+half<0: continue
		var entry := maxf(0,along-half)
		if entry < best and entry <= distance:
			victim = target
			best = entry
			shield = false
	if world.strategic != null and not world.strategic.devices.is_empty():
		var collision: Array = world.strategic.ray(origin,axis,minf(best,distance))
		if collision[0] != null: return {"distance":collision[1],"device":collision[0]}
	if victim != null: return {"distance":best,"target":victim,"shield":shield}
	if not terrain.is_empty(): return {"distance":best,"building":terrain.collider}
	return {}

func _fly(beam: Dictionary, actor: WarCombatActor, p: Pulse) -> void:
	var world = get_parent().world
	var next := clampf((beam.age-p.born)*beam.speed,0,p.limit)
	var start := p.origin+p.axis*p.distance
	var hit := _contact(actor,start,p.axis,next-p.distance,beam.width,p.height if p.ground else INF,p.limit-p.distance)
	p.distance += float(hit.get("distance",next-p.distance))
	p.point = p.start+p.axis*p.distance
	if hit.is_empty() and next < p.limit: return
	p.ended = p.born+p.distance/beam.speed
	if p.damaging: beam.count += 1
	if hit.is_empty(): return
	p.hit = true
	var victim: WarCombatActor = hit.get("target")
	if victim != null:
		# Put the blast on the hull, allowing for the expanded hit radius.
		p.point.y += p.origin.y-p.start.y-victim.elevation
		if not hit.shield and (victim.health.field == null or victim.health.field.charge <= 0):
			var depth := (victim.position-p.origin).dot(p.axis)-p.distance
			var inset := minf(p.limit-p.distance,12.0+0.5*float(beam.width))
			p.point += p.axis*clampf(depth*0.72,0.0,inset)
	if not world.headless_worker and beam.age >= beam.burst_at:
		_add_burst(beam,p.point,p.axis,not beam.contact)
		beam.burst_at = beam.age+0.092
	if not p.damaging or not world.is_authority: return
	var damage: Dictionary = beam.weapon
	if damage.irradiation.get("short",false):
		damage = _short_pulse(beam,p)
	damage = get_parent().modules.fields.attenuate(damage,p.origin,p.point)
	if victim != null:
		victim.apply_weapon_hit(damage,p.point if victim.health.field != null else p.origin,actor,hit.shield and victim.shield_hp>0)
	elif hit.has("device"):
		hit.device.strike(actor,damage)
	elif is_instance_valid(hit.get("building")):
		world.city.damage_building(hit.building,damage,actor)

# Short cannons store the total damage per discharge. Split each component
# by cumulative rounding so even non-divisible totals survive a full hit.
func _short_pulse(beam: Dictionary, pulse: Pulse) -> Dictionary:
	var src: Dictionary = beam.weapon
	var ticks := int(src.irradiation.ticks)
	var i := clampi(roundi(pulse.born / (2.0 * beam.spacing)),0,ticks-1)
	var result := src.duplicate()
	var parts: Dictionary = src.get("damageComponents",{"beam":src.get("damage",0)}).duplicate()
	var total := 0.0
	for key in parts:
		var amount := float(parts[key])/ticks
		parts[key] = roundf(amount*(i+1)) - roundf(amount*i)
		total += float(parts[key])
	result.damageComponents = parts
	result.damage = total
	result.damagePerShot = total
	result.damageProfile = src.get("damageProfile",{}).duplicate()
	var direct: Dictionary = result.damageProfile.get("direct",{}).duplicate()
	direct.components = parts
	var dp := float(direct.get("dp",src.get("nativePayload",{}).get("DpDamage",0)))/ticks
	direct.dp = roundf(dp*(i+1))-roundf(dp*i)
	result.damageProfile.direct = direct
	return result

func _advance_pulses(beam: Dictionary, actor: WarCombatActor, dt: float) -> void:
	var world = get_parent().world
	var pulses: Array = beam.pulses
	# Advance in emission order so a destroyed obstacle exposes later pulses.
	for p: Pulse in pulses:
		if p.ended < 0: _fly(beam,actor,p)
	beam.paths.clear()
	beam.contact = false
	beam.tail = maxf(0,beam.age-beam.stop)*beam.speed
	var path := Ribbon.new()
	path.attached = beam.age<beam.stop
	if path.attached: path.append(beam.origin)
	var active := false
	var newer := INF
	for i in range(pulses.size()-1,-1,-1):
		var p: Pulse = pulses[i]
		if p.ended>=0 and beam.age-p.ended>=beam.spacing+0.00001:
			pulses.remove_at(i)
			continue
		# A missing sample hit something. Never bridge that gap back to an
		# older volley which had already passed the blocker.
		if is_finite(newer) and newer-p.born>beam.spacing*1.5 and not path.points.is_empty():
			if path.length>0.1: beam.paths.append(path)
			path = Ribbon.new()
		newer = p.born
		if p.ended<0: active = true
		if p.hit: beam.contact = true
		beam.front = p.distance
		beam.tip = p.point
		path.append(p.point)
		if p.ended>=0:
			path.contact = p.hit
			if path.length>0.1: beam.paths.append(path)
			path = Ribbon.new()
	if path.length>0.1: beam.paths.append(path)
	if not world.headless_worker and Session.settings.particles:
		for ribbon: Ribbon in beam.paths:
			if ribbon.length>40.0: _shed_sparks(beam,ribbon,dt)
	if not active and beam.age>=beam.stop: beam.fade = 0.001

func _glow(point: Vector2, radius: float, color: Color) -> void:
	var extent := Vector2.ONE*radius
	draw_texture_rect(BeamFX.ROUND_LIGHT,Rect2(point-extent,extent*2),false,color)

func _shed_sparks(beam: Dictionary, ribbon: Ribbon, dt: float) -> void:
	var base := ribbon.points[0]
	var span := ribbon.length
	var w: float = beam.width
	if not get_parent().world.presentation_contains(base.lerp(ribbon.points[-1],0.5),span*0.5+w+120.0): return
	# Fixed-size recycling per stream. No particle nodes or simulation RNG.
	var rate := minf(165.0,span*(0.13+0.0019*w))
	if beam.weapon.irradiation.get("short",false): rate = minf(rate,30.0)
	var credit: float = beam.spark_credit+rate*minf(dt,0.1)
	beam.spark_credit = credit-floorf(credit)
	var rng: RandomNumberGenerator = beam.rng
	var sparks: Array = beam.sparks
	for i in floori(credit):
		var index: int = beam.spark_next
		if index == sparks.size(): sparks.append(Spark.new())
		var spark: Spark = sparks[index]
		beam.spark_next = (index+1)%MAX_SPARKS
		var along := rng.randf_range(0.03,0.96)*span
		var forward := minf(span-along,rng.randf_range(29.0,146.0))
		var start := ribbon.at(along)
		var tangent := ribbon.at(along+forward)-start
		var side := tangent.orthogonal().normalized()*(-1.0 if rng.randf()<0.5 else 1.0)
		spark.start = start+side*w*rng.randf_range(0.24,0.47)
		spark.travel = tangent+side*rng.randf_range(12.0,50.0+w*0.75)
		spark.birth = beam.age-(credit-1.0-i)/rate
		spark.life = rng.randf_range(0.16,0.30)
		spark.size = rng.randf_range(0.72,1.65)

func _draw_sparks(beam: Dictionary) -> void:
	var now: float = beam.age+beam.fade
	var color: Color = beam.color
	var hot := color.lerp(Color.WHITE,0.68)
	var sparks: Array = beam.sparks
	# Group glows and streaks so the renderer can batch like draw commands.
	for spark: Spark in sparks:
		var age := (now-spark.birth)/spark.life
		spark.light = smoothstep(0.0,0.12,age)*(1.0-smoothstep(0.22,1.0,age))
		if spark.light < 0.01: continue
		spark.point = spark.start+spark.travel*(age*(1.6-0.6*age))
		spark.trail = spark.travel*(0.16-0.13*age)
		_glow(spark.point,spark.size*6.4,Color(color,spark.light*0.57))
	for spark: Spark in sparks:
		if spark.light < 0.01: continue
		_stroke(spark.point-spark.trail,spark.point+spark.trail*0.14,spark.size,Color(hot,spark.light))

func _warning(beam: Dictionary, axis: Vector2, fade: float) -> void:
	var a: Vector2 = beam.origin
	var b: Vector2 = beam.guide
	var t := minf(1.0,1.0+float(beam.age)/maxf(beam.warning,0.001))
	var normal := axis.orthogonal()
	var w: float = beam.width
	if beam.weapon.irradiation.get("short",false):
		# Fourteen full-width guide corridors would hide the action.
		draw_line(a,b,Color(1,0.39,0.10,fade*(0.24 if beam.lit else 0.42+0.22*t)),1.35,true)
		if not beam.lit:
			_glow(a,w*(1.12+t*1.56),Color(beam.color,t*fade))
			var pulse := t*t*fade
			_stroke(a-normal*w*t,a+normal*w*t,w*0.10,Color(Color.WHITE,pulse))
			_stroke(a,a+axis*w*(1.0+2.5*t),w*0.17,Color(beam.color,pulse))
		return
	var warning_color := Color(1,0.22+0.35*t,0.08,fade*(0.64+0.25*sin(22*t)))
	# During discharge the dashed corridor remains straight and readable
	# ahead of the moving front. Omit the fill and charge flare over the core.
	if not beam.lit:
		draw_line(a,b,Color(warning_color,fade*(0.04+0.12*t)),w)
		draw_line(a,b,Color(warning_color,fade*0.5),1.8,true)
	else:
		warning_color.a = fade*0.47
	for side in [-1,1]:
		var edge: Vector2 = normal*w*side*0.5
		draw_dashed_line(a+edge,b+edge,warning_color,2.5,18,true,true)
		if beam.lit: continue
		for j in range(1,ceili(a.distance_to(b)/120.0)):
			var pos := a+axis*(120*j-38*(1-t))
			draw_line(pos+edge*0.42-axis*13,pos,warning_color,2,true)
	if beam.lit: return
	var size := (1.05-0.65*t)*w
	_glow(a,2.3*w,Color(beam.color,fade*t))
	for i in 6:
		draw_arc(a,size,i*TAU/6+t*2,i*TAU/6+t*2+0.7,10,warning_color,2.5,true)
		var dir := Vector2.from_angle(i*TAU/6-t)
		draw_line(a+dir*size,a+dir*size*1.4,Color(beam.color,fade*0.92),2.4,true)
	_glow(a,w*(0.18+0.58*t),Color(Color.WHITE,fade))

const MAX_BURSTS := 4

func _add_burst(beam: Dictionary, point: Vector2, axis: Vector2, first: bool) -> void:
	var bursts: Array = beam.bursts
	if bursts.size() == MAX_BURSTS: bursts.pop_front()
	var index: int = 0 if first else beam.get("burst_index",0)
	beam.burst_index = index+1
	var major := index%4==0
	var phase := index*2.4
	if index>0:
		point += (axis.orthogonal()*sin(phase)*0.52 + axis*cos(phase)*0.18)*beam.width
	var size: float = (beam.width*7.5 if beam.weapon.irradiation.get("short",false) else clampf(beam.width*2.3,112,232))*(1.0 if major else 0.55+0.08*cos(phase))
	bursts.append({"point":point,"start":beam.age,"axis":axis.rotated(sin(phase)*0.42),"size":size,"major":major,"first":first})

func impact_capacity() -> int:
	# A major impact uses an extra shock layer. Reacquisition can restart it.
	return streams.size()*MAX_BURSTS*2

func submit_impacts(batch: BeamFX) -> void:
	var world = get_parent().world
	for beam in streams:
		for burst in beam.bursts:
			var t: float = (beam.age+beam.fade-burst.start)/RELEASE
			if t >= 1.0 or not world.presentation_contains(burst.point,burst.size): continue
			batch.stream_impact(burst.point,burst.axis,beam.color,burst.size,t,burst.major,burst.first,Session.settings.particles)

func _draw() -> void:
	for beam in streams:
		var axis := Vector2.from_angle(beam.angle)
		var fade: float = 1.0-float(beam.fade)/RELEASE
		if beam.age < beam.stop and beam.fade <= 0:
			_warning(beam,axis,fade)
		if not beam.lit: continue
		for ribbon: Ribbon in beam.paths:
			if beam.weapon.irradiation.get("short",false): _short_column(beam,ribbon,fade)
			else: _draw_column(beam,ribbon,fade)
		if Session.settings.particles: _draw_sparks(beam)
		# Light flecks remain near the emitter after the pulse train separates.
		var release_time: float = float(beam.age)-beam.stop+beam.fade
		if release_time > 0 and release_time < 0.27:
			var residue := 1.0-release_time/0.27
			var w: float = beam.width
			_glow(beam.origin,w*0.93,Color(beam.color,residue*0.7))
			for i in (4 if beam.weapon.irradiation.get("short",false) else 11):
				var p: Vector2 = beam.origin+axis.rotated(sin(i*17.2)*0.91)*w*(1.0-residue)*(0.45+i*0.14)
				draw_line(p,p-axis*w*residue*0.28,Color(beam.color,residue),1.9,true)

# Frame silhouettes sampled from the MOD's start, middle and end strips.
# Loop the live section so changing the projectile speed never retimes damage.
const MEGA_BODY := [29,28,30,31,30,30,25,28]
const MEGA_CORE := [10,11,12,13,13,11,9,12]
const MEGA_HEAD := [29,35,26,32,34,34,39,37]
const RIFLE_BODY := [81,52,56,47]
const RIFLE_CORE := [14,6,8,7]
const RIFLE_HEAD := [66,46,42,47]
const STRIP_UV := [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN]

# A hand-drawn taper. Both tips end at the original stroke's centre line.
func _stroke(p: Vector2, q: Vector2, thickness: float, color: Color) -> void:
	if p.distance_squared_to(q)<0.09: return
	var n := p.direction_to(q).orthogonal()*thickness
	var middle := p.lerp(q,0.38)
	draw_primitive(PackedVector2Array([p,middle+n,q,middle-n]),PackedColorArray([color,color,color,color]),PackedVector2Array())

func _flare(center: Vector2, axis: Vector2, radius: float, alpha: float, tint: Color, phase: float) -> void:
	var normal := axis.orthogonal()
	for j in 2:
		var points := PackedVector2Array()
		for i in 19:
			var theta := phase + j*PI + i*0.157
			points.append(center+(axis*cos(theta)*0.43+normal*sin(theta))*radius)
		draw_polyline(points,Color(tint,alpha*0.62),maxf(1.0,radius*0.12),true)
		draw_polyline(points,Color(Color.WHITE,alpha),maxf(1.0,radius*0.037),true)

func _stream_wave(a: Vector2, axis: Vector2, w: float, t: float, fade: float, color: Color) -> void:
	# Run from emission time, never from the warning. Successive collars
	# peel off the throat of a sustained beam and fade into the column.
	var age := fmod(t,0.42)/0.42
	var opening := t<0.42
	var progress := age*(2.0-age)
	var size := clampf(w,28.0,88.0)
	var radius := size*(0.14+progress*(1.9 if opening else 1.33))
	var center := a+axis*size*(0.12+age*1.42)
	var opacity := fade*(0.42 if opening else 0.22)*smoothstep(0.0,0.12,age)*(1.0-smoothstep(0.21,1.0,age))
	var normal := axis.orthogonal()
	var fringe := PackedColorArray()
	var edge := PackedColorArray()
	var highlight := color.lerp(Color.WHITE,0.24)
	for i in 17:
		var alpha := opacity*sin(i*PI/16.0)
		fringe.append(Color(color,alpha*0.31))
		edge.append(Color(highlight,alpha))
	for j in 2:
		var points := PackedVector2Array()
		for i in 17:
			var angle := j*PI+0.12+age*0.42+i*0.154
			points.append(center+(axis*cos(angle)*0.29+normal*sin(angle))*radius)
		draw_polyline_colors(points,fringe,size*0.13,true)
		draw_polyline_colors(points,edge,maxf(1.0,size*0.028),true)
	if opening and Session.settings.particles:
		for i in 10:
			var direction := axis.rotated(1.05+float(i%5)*0.31+PI*(i/5))
			var speed := 0.84+0.48*fmod(i*0.618,1.0)
			var head := center+direction*radius*speed
			_stroke(head-direction*size*(0.24-0.2*age),head,1.1,Color(highlight,opacity*1.7))

func _muzzle(a: Vector2, axis: Vector2, w: float, t: float, fade: float, color: Color, fast: bool, phase: float, charged: bool) -> void:
	var opening := clampf(t/0.21,0,1)
	var surge := (1.0-opening)*(1.0-opening)
	var collar := a+axis*w*(0.24+0.22*opening)
	_glow(a,w*(1.45+0.65*surge),Color(color,fade*(0.52+0.36*surge)))
	_glow(a,w*(0.45+0.18*surge),Color(Color.WHITE,fade))
	if charged:
		_stream_wave(a,axis,w,t,fade,color)
	else:
		var radius := w*(0.67+0.035*sin(phase))
		_flare(collar,axis,radius,fade*(0.21 if fast else 0.32),color,t*1.25)
		if opening < 1:
			_flare(a+axis*w*0.13,axis,w*(0.25+opening*1.35),fade*(1.0-opening),color,-1.8*t)
	for i in (3 if fast else 6):
		var side := -1.0 if i%2 else 1.0
		var out := axis.rotated(side*(0.34+i*0.16+0.13*sin(phase+i)))
		var size := w*(0.66+0.42*surge+0.23*cos(phase+i*2.74))
		_stroke(a,out*size+a,w*0.017,Color(color.lerp(Color.WHITE,0.45),fade*(0.44+0.4*surge)))

# HighBeamRifle Fast opens wide for one frame. A narrower waist and a
# splintered leading edge travel with the real front, including during a turn.
func _short_column(beam: Dictionary, ribbon: Ribbon, fade: float) -> void:
	if ribbon.length<0.5: return
	var a := ribbon.points[0]
	var b := ribbon.points[-1]
	if not get_parent().world.presentation_contains(a.lerp(b,0.5),ribbon.length*0.5+beam.width*6.0): return
	var axis := a.direction_to(ribbon.points[1])
	var front := ribbon.points[-2].direction_to(b)
	var t: float = beam.age
	var phase: float = t*65.0+beam.barrel*2.4
	var surge := 1.0-smoothstep(0.018,0.136,t)
	var tint: Color = beam.color
	var edge := Color(tint*tint,fade*0.88)
	var w: float = beam.width * (1.32+0.85*surge+0.11*sin(phase))
	var hot := Color(tint.lerp(Color.WHITE,0.84),fade)
	var n := front.orthogonal()
	# Width follows distance from the emitter, not screen X. Reuse the
	# simulation knots so the two layers share corners and stop at blockers.
	var prev := a
	var side := axis.orthogonal()
	var start := 1.36 if ribbon.attached else 0.02
	var outer := side*w*start*1.48
	var inner := side*w*start*0.165
	var uvs := PackedVector2Array(STRIP_UV)
	for k in range(1,ribbon.points.size()):
		var point := ribbon.points[k]
		var progress := ribbon.lengths[k]/ribbon.length
		var normal := prev.direction_to(ribbon.points[mini(k+1,ribbon.points.size()-1)]).orthogonal()
		var radius := w*(0.64+0.45*(1.0-progress)+0.22*cos(phase-progress*7.0))
		if k==ribbon.points.size()-1: radius=w*1.08
		var rim := normal*radius*1.48
		var core := normal*maxf(1.04,radius*(0.14+0.046*surge))
		draw_primitive(PackedVector2Array([prev-outer,point-rim,point+rim,prev+outer]),PackedColorArray([edge,edge,edge,edge]),uvs,SHEATH)
		draw_primitive(PackedVector2Array([prev-inner,point-core,point+core,prev+inner]),PackedColorArray([hot,hot,hot,hot]),PackedVector2Array())
		outer = rim
		inner = core
		prev = point
	if ribbon.attached:
		_glow(a,w*1.88,Color(tint,fade*0.8))
		_glow(a,w*0.68,hot)
		if t<0.125:
			_flare(a+axis*beam.width*0.46,axis,beam.width*(0.65+t*11.0),fade*surge,tint,phase*0.13)
	# Fragments are swept backwards off the advancing front.
	_glow(b,w*1.95,Color(tint,fade))
	_glow(b,w*0.72,hot)
	if not Session.settings.particles: return
	for i in 5:
		var f := phase+2.39*i
		var reach := minf(ribbon.length,w*(1.53+0.71*cos(f)))
		var fin := ribbon.at(ribbon.length-reach)+n*w*(0.48+0.32*sin(f))*(1.0 if i%2 else -1.0)
		_stroke(b,fin,w*0.14,Color(tint,fade*0.78))
		_stroke(b,fin,w*0.048,hot)

func _draw_column(beam: Dictionary, ribbon: Ribbon, fade: float) -> void:
	var a := ribbon.points[0]
	var b := ribbon.points[-1]
	var length := ribbon.length
	var axis := a.direction_to(ribbon.points[1])
	var n := ribbon.points[-2].direction_to(b).orthogonal()
	var t: float = beam.age
	var spec: Dictionary = beam.weapon.irradiation
	var fast: bool = spec.get("animation","")=="HighBeamRifle_Fast"
	var frames := t*(12.0 if fast else 15.0)
	var count := 4 if fast else 8
	var frame := floori(frames)%count
	var next := (frame+1)%count
	var progress := smoothstep(0.0,1.0,frames-floorf(frames))
	var phase := frames*1.74
	var sides := RIFLE_BODY if fast else MEGA_BODY
	var cores := RIFLE_CORE if fast else MEGA_CORE
	var tips := RIFLE_HEAD if fast else MEGA_HEAD
	var body := lerpf(sides[frame],sides[next],progress)
	var ratio := lerpf(cores[frame],cores[next],progress)/body
	var head := lerpf(tips[frame],tips[next],progress)
	var scale_factor := lerpf(1.0,body/(60.0 if fast else 29.0),0.65)
	# Tighten into a thin thread before the last energy leaves the barrel.
	var firing := clampf((spec.duration-t)/0.16,0,1)
	var neck := 0.36+0.64*firing
	var tail_width := clampf(length/maxf(1.0,beam.width*2.3),0.08,1.0) if not ribbon.attached else 1.0
	var w := float(beam.width)*scale_factor*fade*(0.56+0.44*minf(t/0.085,1))*sqrt(tail_width)
	var color: Color = beam.color
	var tint := Color(color*color,fade*0.88)
	var clear := Color(tint,0)
	var feather := minf(w*(1.35 if not ribbon.attached else 0.48),length*0.4)
	var span := minf(length*0.55,w*2.6)
	var end_width := w*head/body
	# Join adjacent launch samples with shared normals. The same world-space
	# polyline drives the sheath, core, leading flare and escaping particles.
	var path := PackedVector2Array([a if not ribbon.attached else a-axis*w*0.14])
	path.append(ribbon.at(feather))
	for i in range(1,ribbon.points.size()-1):
		if ribbon.lengths[i]>feather+0.2 and ribbon.lengths[i]<length-feather-0.2:
			path.append(ribbon.points[i])
	path.append(ribbon.at(length-feather))
	var last_axis := ribbon.points[-2].direction_to(b)
	path.append(b+last_axis*0.15*w)
	var normals := PackedVector2Array()
	for i in path.size():
		normals.append(path[maxi(0,i-1)].direction_to(path[mini(path.size()-1,i+1)]).orthogonal())
	var uvs := PackedVector2Array(STRIP_UV)
	for k in path.size()-1:
		var x := path[k]
		var y := path[k+1]
		var root := normals[k]*w*1.5
		var edge := normals[k+1]*w*1.5
		var c0 := clear if k==0 else tint
		var c1 := clear if k==path.size()-2 else tint
		draw_primitive(PackedVector2Array([x-root,y-edge,y+edge,x+root]),PackedColorArray([c0,c1,c1,c0]),uvs,SHEATH)
	var core := w*ratio
	var start_size := core*neck*(1.0 if ribbon.attached else 0.025)
	path[0] = a
	path[-1] = b
	for layer in 2:
		var half := 0.68 if layer==0 else 0.38
		var root := normals[0]*start_size*half
		var light := Color(color,fade*0.32) if layer==0 else Color(Color.WHITE,fade*0.96)
		var colors := PackedColorArray([light,light,light,light])
		for k in path.size()-1:
			var x := path[k]
			var y := path[k+1]
			var edge := normals[k+1]*core*half
			draw_primitive(PackedVector2Array([x-root,y-edge,y+edge,x+root]),colors,PackedVector2Array())
			root = edge
	if ribbon.attached:
		_muzzle(a,axis,beam.width,t,fade,color,fast,phase,beam.weapon.get("chargeSeconds",0.0)>0.0)
	# The MOD's end sheet has several asymmetric streaks converging on the tip.
	for i in (3 if fast else 5):
		var side := 1.0 if i%2 else -1.0
		var reach := span*(0.53+0.4*sin(phase+4*i))
		var fan := n*side*end_width*(0.37+0.22*cos(phase+2*i))
		var offset := minf(length,0.08*w*i)
		var p := ribbon.at(length-reach)+fan
		var q := ribbon.at(length-offset)
		_stroke(p,q,w*0.045,Color(color,fade*0.42))
		_stroke(p,q,w*0.013,Color(Color.WHITE,fade*0.62))
	_glow(b,1.3*w,Color(color,fade*(0.23 if ribbon.contact else 0.43)))
	_glow(b,0.41*w,Color(Color.WHITE,fade*(0.4 if beam.contact else 1.0)))
