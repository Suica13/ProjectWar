extends Node2D

const Rules = preload("res://scripts/core/weapon_modules.gd")
const Fields = preload("res://scripts/components/warhead_fields.gd")
var fields := Fields.new()
var groups: Array[Dictionary] = []
var textures := {}
var detached := {}
var wires := false

func _ready() -> void:
	add_child(fields)

func busy(actor, id: String) -> bool:
	for group in groups:
		if group.owner == actor and group.weapon.id == id: return true
	return false

func launch(actor, origin: Vector2, direction: Vector2, weapon: Dictionary) -> void:
	var world = get_parent().world
	if not world.is_authority: return
	var mode := Rules.kind(weapon)
	var spec: Dictionary = weapon.delivery
	var target = weapon.get("guidance_target")
	if mode == "bits" and (busy(actor,weapon.id) or not Rules.valid_lock(actor,target,weapon)): return
	var axis := direction.normalized() if not direction.is_zero_approx() else Vector2.from_angle(actor.facing)
	if mode in ["scan","sonar","flash"]:
		var point: Vector2 = actor.position
		if spec.get("aimed",false): point += (actor.order_target - point).limit_length(float(weapon.tuning.range))
		fields.spawn(actor,weapon,point,spec,false)
		return
	if mode == "chain":
		fields.launch_chain(actor,weapon,-Vector2.from_angle(actor.facing))
		return
	if mode == "mine":
		var last: Vector2 = actor.position
		for i in clampi(int(spec.get("count",4)),1,16):
			var next: Vector2 = last + axis * float(spec.get("spacing",90))
			if not world.line_clear(last,next): break
			fields.spawn(actor,weapon,next,spec,false,i * 0.13)
			last = next
		return
	var group := {"owner":actor,"weapon":weapon,"target":target,"origin":origin,"axis":axis,"age":0.0,"fired":0,"return_at":-1.0,"pivot":origin}
	if mode=="pod":
		var reach := float(spec.get("radius",260))
		if spec.get("reverse",false):
			reach = clampf(origin.distance_to(actor.order_target)+300.0,350.0,maxf(350,reach))
		group.pivot = origin + axis*reach
	elif is_instance_valid(target): group.pivot = target.position
	groups.append(group)
	_hide_mounts(group)
	queue_redraw()

func _hide_mounts(g: Dictionary) -> void:
	for key in g.weapon.delivery.get("layers",[]):
		var sprite = g.owner.visual.sprites.get(key)
		if is_instance_valid(sprite):
			if not detached.has(sprite): detached[sprite] = sprite.self_modulate.a
			sprite.self_modulate.a = 0.0

func _restore_mounts() -> void:
	for sprite in detached:
		if is_instance_valid(sprite): sprite.self_modulate.a = detached[sprite]
	detached.clear()

func _exit_tree() -> void:
	_restore_mounts()

func _mount(g: Dictionary, i: int) -> Vector2:
	var layers: Array = g.weapon.delivery.get("layers",[])
	if i < layers.size():
		var sprite = g.owner.visual.sprites.get(layers[i])
		if is_instance_valid(sprite): return sprite.global_position + Vector2.DOWN * g.owner.elevation
	return g.owner.position

func _position(g: Dictionary, i: int) -> Vector2:
	var spec: Dictionary = g.weapon.delivery
	var n := clampi(int(spec.get("count",2)),1,16)
	var trip := maxf(0.1,float(spec.get("travel",0.8)))
	var t := smoothstep(0.0,trip,g.age)
	var side := -1.0 if i%2 == 0 else 1.0
	var axis: Vector2 = g.axis
	var reach := float(spec.get("radius",220))
	if spec.kind == "pod":
		return g.origin.lerp(g.pivot,t) + axis.orthogonal() * (i-(n-1)*0.5)*115.0*t
	var phase := TAU * float(i) / n + axis.angle() + PI*0.62 + minf(g.age,g.return_at if g.return_at>=0 else g.age) * 0.6
	var offset := Vector2.from_angle(phase) * reach
	if spec.get("wired",false):
		var extent := float(g.weapon.tuning.range) * 0.9
		offset = axis.orthogonal()*side*reach*(0.8 + 0.2*sin(phase)) - axis*reach*(0.45+0.6*int(i/2))
		var desired: Vector2 = g.pivot + offset - g.owner.position
		offset = g.owner.position + desired.limit_length(extent) - g.pivot
	var pos: Vector2 = _mount(g,i).lerp(g.pivot+offset,t) + axis.orthogonal()*sin(t*PI)*reach*side
	if g.return_at >= 0:
		pos = pos.lerp(_mount(g,i),smoothstep(0.0,trip,g.age-g.return_at))
	return pos

func _shoot(g: Dictionary, number: int) -> void:
	var spec: Dictionary = g.weapon.delivery
	var point := _position(g,number % clampi(int(spec.get("count",2)),1,16))
	var shot: Dictionary = g.weapon.duplicate()
	for key in ["delivery","owner_event","client_authoritative","guidance_target","volley","burst"]:
		shot.erase(key)
	shot.module_child = true
	var aim: Vector2 = g.axis
	if is_instance_valid(g.target) and g.target.hp > 0:
		aim = point.direction_to(g.target.position)
		if spec.kind == "pod": shot.guidance_target = g.target
	if spec.kind == "pod":
		shot.projectile = shot.projectile.duplicate()
		shot.projectile.erase("container")
		var reverse: bool = spec.get("reverse",false)
		var fan := deg_to_rad(float(spec.get("spread",35)))
		var shots := clampi(int(spec.get("shots",8)),1,128)
		var phase := float(number)/maxi(1,shots-1) if shots<=3 else fmod(0.5+number*0.618034,1.0)
		aim = Vector2(g.axis).rotated((PI if reverse else 0.0)+fan*(phase-0.5))
	get_parent().fire(g.owner,point,aim,shot)

func step(delta: float) -> void:
	fields.step(delta)
	var refresh := wires or not groups.is_empty()
	if wires:
		wires = false
		for p in get_parent().active:
			if p.weapon.has("delivery") and Rules.kind(p.weapon) == "wire":
				wires = true
				break
	if refresh or wires: queue_redraw()
	var changed := false
	for j in range(groups.size()-1,-1,-1):
		var g := groups[j]
		var actor = g.owner
		var spec: Dictionary = g.weapon.delivery
		var trip := maxf(0.1,float(spec.get("travel",0.8)))
		var slot: int = actor.weapon_ids.find(g.weapon.id) if is_instance_valid(actor) else -1
		if slot < 0 or actor.hp <= 0 or actor.awaiting_deployment or actor.arsenal.damage_blocked(slot):
			groups.remove_at(j)
			changed = true
			continue
		g.age += delta
		if g.return_at >= 0:
			if g.age - g.return_at >= trip:
				groups.remove_at(j)
				changed = true
			continue
		if spec.kind == "bits":
			if not is_instance_valid(g.target) or g.target.hp <= 0 or g.target.team == actor.team or g.target.awaiting_deployment or actor.position.distance_to(g.target.position) > float(g.weapon.tuning.range)*1.25:
				g.return_at = g.age
				continue
			g.pivot = g.pivot.move_toward(g.target.position, delta*900.0)
		if not get_parent().world.is_authority: continue
		var total := clampi(int(spec.get("shots",8)),1,128)
		var spacing := maxf(0.03,float(spec.get("interval",0.13)))
		while g.fired < total and g.age >= trip + spacing*g.fired:
			_shoot(g,g.fired)
			g.fired += 1
		if g.fired == total:
			if spec.kind == "bits": g.return_at = g.age
			else:
				groups.remove_at(j)
				changed = true
	if changed:
		_restore_mounts()
		for g in groups: _hide_mounts(g)

func _texture(path: String):
	if path == "": return null
	if not textures.has(path): textures[path] = load(path) if ResourceLoader.exists(path) else null
	return textures[path]

func _draw_pod(g: Dictionary, spec: Dictionary, point: Vector2) -> void:
	var art: Dictionary = g.weapon.projectile.get("container",{})
	var trip := float(spec.get("travel",0.8))
	var opening := smoothstep(trip-0.17,trip,g.age)
	var sheet: Texture2D = _texture(art.get("openTexture" if g.age>=trip else "closedTexture",""))
	var basis := Transform2D(Vector2(g.axis).angle()+PI/2, Vector2.ONE * float(spec.get("scale",1)), 0, point)
	draw_set_transform_matrix(basis)
	if sheet == null:
		draw_colored_polygon(PackedVector2Array([Vector2(0,-10),Vector2(6,6),Vector2(0,3),Vector2(-6,6)]),Color("b6c6d3"))
		return
	# The pack carries its own three-frame exhaust atlas. Keep the plume aft
	# even when the missiles launch in the direction opposite to its travel.
	var flame: Texture2D = _texture(art.get("thrustTexture",""))
	if flame != null:
		var frames := maxi(1,int(art.get("thrustFrames",1)))
		var cell := Vector2(floorf(flame.get_width()/float(frames)),flame.get_height())
		var src := Rect2(Vector2(cell.x*(int(g.age*24)%frames),0),cell)
		var height := 42.0-opening*12.0
		var vent := Vector2(1.5,sheet.get_height()*.25)
		draw_texture_rect_region(flame,Rect2(vent-Vector2(12,height*.5),Vector2(24,height)),src)
		draw_texture_rect_region(flame,Rect2(vent-Vector2(8,height*.37),Vector2(16,height*.74)),src)
	draw_texture(sheet,-sheet.get_size()*0.5)
	# GP03D's open frame only paints the narrow striped hinge rails. Fold
	# the outer skins away from the exposed tube, keeping the rails visible.
	if opening <= 0 or art.get("closedTexture","").get_file() != "GP_03D_MSL_AMS_0.png": return
	for side in [-1.0,1.0]:
		var pivot := Vector2(1.5+side*4,-10)
		var flap := Transform2D(-side*opening*1.29,pivot)
		draw_set_transform_matrix(basis*flap)
		draw_rect(Rect2(-2.8,-1,5.6,20),Color("171d2b"))
		draw_rect(Rect2(-2,0,4,18),Color("9da8bc"))
		draw_rect(Rect2(-1.7,0,3.2,16),Color("dedfed"))
		draw_rect(Rect2(-1,2,2,1),Color("8392a8"))
		draw_rect(Rect2(-1.7,13,3.2,1),Color("a7abbf"))
		draw_rect(Rect2(-1,16,2,1),Color("f6d478"))

func _draw() -> void:
	if wires:
		for p in get_parent().active:
			if Rules.kind(p.weapon) != "wire" or not is_instance_valid(p.owner) or p.owner.hp <= 0: continue
			var slot: int = p.owner.weapon_ids.find(p.weapon.id)
			if slot < 0 or p.owner.arsenal.damage_blocked(slot): continue
			var origin: Vector2 = p.owner.visual.muzzle_position(slot,int(p.weapon.get("wire_barrel",0))) - Vector2.DOWN*p.owner.elevation
			draw_line(origin,p.position-Vector2.DOWN*p.elevation,Color("aab4bdba"),1.0)
	for g in groups:
		var spec: Dictionary = g.weapon.delivery
		var paths: Array = spec.get("textures",[])
		for i in clampi(int(spec.get("count",2)),1,16):
			var point: Vector2 = _position(g,i) - Vector2.DOWN*g.owner.elevation
			if spec.kind == "pod":
				_draw_pod(g,spec,point)
				draw_set_transform(Vector2.ZERO)
				continue
			var mount: Vector2 = _mount(g,i) - Vector2.DOWN*g.owner.elevation
			if spec.get("wired",false):
				draw_line(mount,point,Color("141c27"),2.2)
				draw_line(mount,point,Color("9eabb8"),1.0)
			var path: String = paths[i%paths.size()] if not paths.is_empty() else ""
			var tex = _texture(path)
			var aim: Vector2 = point.direction_to(mount if g.return_at>=0 else g.pivot)
			draw_set_transform(point,aim.angle()+PI/2,Vector2.ONE * float(spec.get("scale",1)))
			if tex:
				draw_texture(tex,-tex.get_size()*0.5)
			else:
				draw_colored_polygon(PackedVector2Array([Vector2(0,-10),Vector2(6,6),Vector2(0,3),Vector2(-6,6)]),Color("b6c6d3"))
			draw_circle(Vector2(0,5),3,Color("83e7ff99"))
			draw_set_transform(Vector2.ZERO)

# One compact row per extraction. Projectiles are carried by the regular flight stream.
func snapshot() -> Array:
	var rows := fields.snapshot()
	for g in groups:
		rows.append([g.owner.actor_id,g.weapon.id,g.origin,g.age,g.axis,g.target.actor_id if is_instance_valid(g.target) else -1,g.fired,g.return_at,g.pivot])
	return rows

func restore(rows: Array) -> void:
	if rows.is_empty() and groups.is_empty() and fields.zones.is_empty(): return
	_restore_mounts()
	groups.clear()
	fields.zones.clear()
	var world = get_parent().world
	for row in rows:
		if int(row[0])<0 or int(row[0])>=world.actors.size(): continue
		var owner = world.actors[int(row[0])]
		var slot: int = owner.weapon_ids.find(row[1])
		if slot < 0: continue
		var w: Dictionary = owner.weapon_data(slot)
		if row.size()!=9:
			fields.restore(owner,w,row)
			continue
		if Rules.kind(w) not in ["bits","pod"]: continue
		var target = world.actors[int(row[5])] if int(row[5])>=0 and int(row[5])<world.actors.size() else null
		groups.append({"owner":owner,"weapon":w,"origin":row[2],"age":row[3],"axis":row[4],"target":target,"fired":row[6],"return_at":row[7],"pivot":row[8]})
		_hide_mounts(groups.back())
	queue_redraw()
	fields.queue_redraw()
