extends Node2D

# Area simulation is host-only. Peers animate the same age and impact point.
var zones: Array[Dictionary] = []
const Burning = preload("res://scripts/rendering/burning_fx.gd")
var flames := Burning.new()
const CHAIN_STEP := 0.058
const CHAIN_FADE := 0.38
const COLORS := {"fire":Color("ff8d37"),"barrage":Color("ffc17a"),"electric":Color("79cfff"),
	"diffusion":Color("a3d3eb"),"mine":Color("fa7854"),"chain":Color("ffb781"),
	"flash":Color("fff7d8"),"scan":Color("72ffc2"),"sonar":Color("76c2ff")}

func _ready() -> void:
	flames.z_index = -12
	add_child(flames)

func spawn(owner, weapon: Dictionary, point: Vector2, spec: Dictionary, ground: bool, delay := 0.0) -> void:
	var kind: String = spec.get("kind","")
	if not COLORS.has(kind): return
	if zones.size()>=192: zones.pop_front()
	var zone := {"owner":owner,"team":owner.team,"id":weapon.id,"weapon":weapon,"point":point,
		"spec":spec,"ground":ground,"age":-delay,"next":float(spec.get("arming",0)),"burst":false}
	zones.append(zone)
	if delay<=0 and zone.next<=0 and get_parent().get_parent().world.is_authority: _pulse(zone)
	queue_redraw()

func _cable(origin: Vector2, axis: Vector2, s: Dictionary, segments: int = -1) -> PackedVector2Array:
	var length := float(s.get("spacing",90))*clampi(int(s.get("count",8)),2,16)
	var points := PackedVector2Array([origin])
	for i in range(1,33 if segments<0 else segments+1):
		var t := i/32.0
		var point := origin + axis*length*t + axis.orthogonal()*length*0.16*sin(t*TAU*0.92)*sin(t*PI)
		if segments<0 and not get_parent().get_parent().world.line_clear(points[-1],point): break
		points.append(point)
	return points

func launch_chain(actor, weapon: Dictionary, axis: Vector2) -> void:
	var s: Dictionary = weapon.delivery
	var origin: Vector2 = actor.position + axis*60.0
	var points := _cable(origin,axis,s)
	if points.size()<2: return
	if zones.size()>=192: zones.pop_front()
	zones.append({"owner":actor,"team":actor.team,"id":weapon.id,"weapon":weapon,"point":origin,
		"spec":s,"ground":false,"age":0.0,"next":maxf(0.25,float(s.get("arming",1.0))),
		"burst":false,"axis":axis,"cable":points,"hit":[]})
	queue_redraw()

func _chain_point(z: Dictionary, u: float, age: float) -> Vector2:
	var path: PackedVector2Array = z.cable
	var at := clampf(u,0,1)*(path.size()-1)
	var idx := mini(floori(at),path.size()-2)
	var p := path[idx].lerp(path[idx+1],at-idx)
	var normal := (path[1]-path[0]).normalized().orthogonal()
	var t := clampf(age/maxf(0.25,float(z.spec.arming)),0,1)
	return p+normal*65.0*sin(9*u-8*t)*sin(PI*t)*u

func _chain_step(z: Dictionary, world) -> bool:
	var count := clampi(int(z.spec.count),2,16)
	var fuse := maxf(0.25,float(z.spec.arming))
	if world.is_authority:
		# The detonation follows the cable, with a single hit per victim.
		while z.age>=z.next and z.next<fuse+CHAIN_STEP*(count-0.5):
			var i := roundi((z.next-fuse)/CHAIN_STEP)
			z.next += CHAIN_STEP
			var center := _chain_point(z,(i+0.5)/count,fuse)
			var radius := float(z.spec.radius)
			for victim in world.spatial.nearby_damage(center,radius):
				if victim.team==z.team or victim.hp<=0 or victim.actor_id in z.hit: continue
				if center.distance_to(victim.position)>radius or not world.line_clear(center,victim.position):continue
				z.hit.append(victim.actor_id)
				victim.apply_weapon_hit({"id":z.id,"name":z.weapon.name,"icon":z.weapon.icon,"type":"shell","category":"other","areaDamage":true,"damage":float(z.spec.damage)},center,z.owner)
	return z.age >= fuse+CHAIN_STEP*count+CHAIN_FADE

func _draw_chain(z: Dictionary) -> void:
	var count := clampi(int(z.spec.count),2,16)
	var fuse := maxf(0.25,float(z.spec.arming))
	var t := clampf(z.age/(fuse*0.8),0,1)
	var end := 1.0-pow(1.0-t,2)
	var start := clampf((z.age-fuse)/(CHAIN_STEP*count),0,1)
	if end>start:
		var cable := PackedVector2Array()
		for i in 33: cable.append(_chain_point(z,lerpf(start,end,i/32.0),z.age))
		draw_polyline(cable,Color("56f78d40"),9)
		draw_polyline(cable,Color("47e675"),3.5)
		draw_polyline(cable,Color("d3ffb2"),1)
		draw_circle(cable[-1],5,Color("bcffcf"))
	for i in count:
		var age: float = (z.age-fuse-i*CHAIN_STEP)/CHAIN_FADE
		if age<0 or age>=1:continue
		var point := _chain_point(z,(i+0.5)/count,fuse)
		var reach := float(z.spec.radius)*sqrt(age)
		draw_arc(point,reach,0,TAU,40,Color(1,0.72,0.48,0.72*(1-age)),3)
		for j in 6:
			var p := point + Vector2.from_angle(j*TAU/6+i)*reach*0.36
			draw_circle(p,reach*0.35,Color(1,0.34,0.15,0.6*(1-age)))
			draw_circle(p,reach*0.23,Color(1,0.92,0.66,1-age))

func _pulse(z: Dictionary) -> void:
	var world = get_parent().get_parent().world
	var s: Dictionary = z.spec
	var mode: String = s.kind
	z.next += maxf(0.1,float(s.get("interval",0.5)))
	if mode in ["scan","sonar","diffusion"]: return
	var reach := maxf(1,float(s.get("radius",150)))
	var victims: Array = []
	var triggered := mode != "mine"
	for other in world.spatial.nearby_damage(z.point,reach):
		if other.team==z.team or other.hp<=0 or other.awaiting_deployment: continue
		if z.ground and other.UnitEnvironment.airborne(other): continue
		if z.point.distance_squared_to(other.position)>reach*reach or not world.line_clear(z.point,other.position): continue
		if mode=="mine" and z.point.distance_to(other.position)<=float(s.get("proximity",70)): triggered = true
		victims.append(other)
	if not triggered: return
	if mode in ["mine","flash"]:
		z.burst = true
		z.age = 0.0
		if mode != "flash":
			world.asset_effect("MG_Hit_1",z.point,0,false,false)
	var hit := {"id":z.id,"name":z.weapon.get("name",""),"icon":z.weapon.get("icon",""),"category":z.weapon.get("category","other"),
		"type":"shell","areaDamage":true,"damage":float(s.get("damage",0)),"statusStun":float(s.get("stunSeconds",0))}
	for victim in victims:
		if mode=="fire":
			victim.health.ignite(float(s.get("burnSeconds",3.0)),z.owner,z.weapon)
		else:
			victim.apply_weapon_hit(hit,z.point,z.owner)

func step(delta: float) -> void:
	if zones.is_empty(): return
	var world = get_parent().get_parent().world
	for i in range(zones.size()-1,-1,-1):
		var z := zones[i]
		z.age += delta
		if z.has("cable"):
			if _chain_step(z,world): zones.remove_at(i)
			continue
		var end := maxf(0.1,float(z.spec.get("duration",3.0)))
		if world.is_authority and is_instance_valid(z.owner):
			while not z.burst and z.next < end and z.next <= z.age: _pulse(z)
		if not is_instance_valid(z.owner) or z.age >= (0.35 if z.burst else end): zones.remove_at(i)
	queue_redraw()

func detects(team: int, victim) -> bool:
	for z in zones:
		if z.team != team or z.age<0 or z.spec.kind not in ["scan","sonar"]: continue
		if z.spec.kind=="sonar" and not (victim.over_water or victim.submerged): continue
		if z.point.distance_to(victim.position)<=float(z.spec.get("radius",900)): return true
	return false

func attenuate(w: Dictionary, start: Vector2, end: Vector2) -> Dictionary:
	if zones.is_empty() or w.get("type")!="beam": return w
	var factor := 1.0
	for z in zones:
		if z.spec.kind!="diffusion" or z.age<0: continue
		var nearest := Geometry2D.get_closest_point_to_segment(z.point,start,end)
		if nearest.distance_to(z.point)<=float(z.spec.get("radius",450)):
			factor = minf(factor,clampf(float(z.spec.get("multiplier",0.5)),0,1))
	if factor >= 1: return w
	var shot := w.duplicate()
	shot.penetrationFalloff = factor
	return preload("res://scripts/core/developer_weapon_rules.gd").attenuate(shot,1)

func _draw() -> void:
	flames.begin(zones.size() * (1 + Burning.FIELD_EMBERS))
	var view := (get_viewport().get_canvas_transform().affine_inverse()*get_viewport_rect()).grow(80)
	for z in zones:
		var age: float = z.age
		if age<0: continue
		if z.has("cable"):
			_draw_chain(z)
			continue
		var s: Dictionary = z.spec
		var center: Vector2 = z.point
		var r := float(s.get("radius",150))
		if not view.grow(r).has_point(center):continue
		var c: Color = COLORS[s.kind]
		if s.kind=="fire":
			flames.ground(center,r,age,float(s.duration),Session.settings.particles)
			continue
		if z.burst:
			var t := clampf(age/0.35,0,1)
			draw_circle(center,r*sqrt(t),Color(c,0.38*(1-t)))
			draw_arc(center,r*sqrt(t),0,TAU,48,Color(c,1-t),3)
			for i in 12:
				var ray := Vector2.from_angle(i*TAU/12)*r*t
				draw_line(center+ray*0.4,center+ray,Color(c,1-t),2)
			continue
		if s.kind=="mine":
			draw_circle(center,8,Color("172127"))
			draw_arc(center,6,0,TAU,12,Color("9babae"),2)
			draw_circle(center,3,Color(c,0.6+sin(age*12)*0.35))
			continue
		if s.kind in ["scan","sonar"]:
			if get_parent().get_parent().world.player.team != z.team: continue
			draw_arc(center,r*fmod(age,1.0),0,TAU,72,Color(c,0.65*(1-fmod(age,1.0))),2)
			continue
		draw_circle(center,r,Color(c,0.07))
		draw_arc(center,r,0,TAU,48,Color(c,0.32),1.5)
		for i in 24:
			var phase := fmod(i*0.618+age*(2.0 if s.kind!="diffusion" else 0.5),1.0)
			var ray := Vector2.from_angle(i*2.4+center.x)
			var pos := center+ray*r*sqrt((i+1)/25.0)
			match s.kind:
				"barrage":
					draw_line(pos-ray*phase*26,pos,Color(c,1-phase),2)
					draw_circle(pos,10*phase,Color(c,0.7*(1-phase)))
				"electric":
					draw_polyline(PackedVector2Array([center,(center+pos)/2+ray.orthogonal()*sin(age*37+i)*16,pos]),Color(c,0.22+phase*0.5),1.5)
				"diffusion":
					draw_circle(pos,22+phase*30,Color(c,0.11*(1-phase)))
	flames.finish()

func snapshot() -> Array:
	var rows := []
	for z in zones:
		rows.append([z.owner.actor_id,z.id,z.point,z.age,z.next,z.ground,z.burst,z.team])
		# Transmit the direction and the authoritative terrain cut, not every vertex.
		if z.has("cable"): rows.back().append_array([z.axis,z.cable.size()-1,z.hit.duplicate()])
	return rows

func restore(owner, w: Dictionary, row: Array) -> void:
	var spec: Dictionary = w.get("delivery",{})
	if not COLORS.has(spec.get("kind","")): spec = w.get("warhead",{})
	if not COLORS.has(spec.get("kind","")): return
	zones.append({"owner":owner,"team":row[7],"id":w.id,"weapon":w,"point":row[2],"spec":spec,"age":row[3],"next":row[4],"ground":row[5],"burst":row[6]})
	if row.size()==11:
		zones.back().axis=row[8]
		zones.back().cable=_cable(row[2],row[8],spec,clampi(int(row[9]),1,32))
		zones.back().hit=row[10].duplicate()
