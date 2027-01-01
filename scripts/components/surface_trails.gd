extends Node2D
## Local, world-anchored contact marks. Two fixed batches, no network state.
const SAMPLE_INTERVAL := 1.0 / 24.0
const FADE_PERIOD := 16.0
const TYPES := ["none","tire"]
var snow := 0.0
var rain := 0.0
var accumulated := 0.0
var contacts := {}
var _previous := {}
var grid: RefCounted
const NO_TRAIL := {}
var ground: Batch
var water: Batch

class Batch extends MultiMeshInstance2D:
	var born := PackedFloat64Array()
	var first := 0
	var count := 0
	var lifetime: float
	var ink := ShaderMaterial.new()

	func _init(capacity: int, seconds: float, foam: bool):
		lifetime = seconds
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		born.resize(capacity)
		multimesh = MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_2D
		multimesh.use_custom_data = true
		multimesh.use_colors = foam
		multimesh.mesh = QuadMesh.new()
		multimesh.instance_count = capacity
		multimesh.visible_instance_count = 0
		multimesh.custom_aabb = AABB(Vector3(-256,-256,-1), Vector3(Session.city.width+512,Session.city.height+512,2))
		ink.shader = preload("res://shaders/surface_trails.gdshader")
		ink.set_shader_parameter("lifetime",seconds)
		ink.set_shader_parameter("foam",foam)
		material = ink

	func reset() -> void:
		first = 0
		count = 0
		multimesh.visible_instance_count = 0

	func retire(now: float) -> void:
		if count == 0: return
		while count > 0 and now-born[first] >= lifetime:
			multimesh.set_instance_transform_2d(first,Transform2D(Vector2.ZERO,Vector2.ZERO,Vector2.ZERO))
			first = (first+1) % born.size()
			count -= 1
		if count == 0: reset()
		else: ink.set_shader_parameter("clock",fmod(now,FADE_PERIOD))

	func add_segment(start: Vector2, end: Vector2, width: float, now: float, phase: float, style: float, previous := Vector2.ZERO, elapsed := 0.0) -> void:
		var delta := end-start
		var length := delta.length()
		if length < 0.5: return
		var slot := (first+count) % born.size()
		if count == born.size(): first = (first+1) % born.size()
		else: count += 1
		var axis := delta/length
		var pose := Transform2D(axis*length,axis.orthogonal()*width,(start+end)*0.5)
		if elapsed > 0:
			# Reuse the previous end cross-section, including its age, at this start.
			var normal := previous if previous.dot(axis)>0.5 else axis
			var shift := normal.orthogonal().dot(axis)*width/length
			multimesh.set_instance_color(slot, Color(0.5+shift/32.0,normal.dot(axis),elapsed*4.0,1.0))
		multimesh.set_instance_transform_2d(slot,pose)
		multimesh.set_instance_custom_data(slot,Color(fmod(now,FADE_PERIOD),phase,length,style))
		born[slot] = now
		if slot >= multimesh.visible_instance_count: multimesh.visible_instance_count = slot+1
		if count == 1: ink.set_shader_parameter("clock",fmod(now,FADE_PERIOD))

# Author offsets in rig pixels, independent of battle zoom or preview scale.
static func profile(unit: Dictionary) -> Dictionary:
	var value: Dictionary = unit.get("surfaceTrail",{})
	var preset := {"type":"none","leftX":-7.0,"leftY":0.0,"rightX":7.0,"rightY":0.0,"width":5.0}
	if value.get("type") == "tire": preset.merge(value,true)
	return preset

static func anchor(config: Dictionary, side: String) -> Vector2:
	return Vector2(config[side+"Y"],config[side+"X"])

class Contact:
	var unit: Dictionary
	var wet: bool
	var center: Vector2
	var at := 0.0
	var phase := 0.0
	var water_axis := Vector2.ZERO
	var anchors := PackedVector2Array()
	var positions := PackedVector2Array()
	var remainder := PackedFloat32Array([0,0])
	var width: float

func _new_contact(actor: WarCombatActor) -> Contact:
	var contact := Contact.new()
	contact.unit = actor.model.unit
	contact.wet = actor.over_water
	contact.center = actor.position
	if not contact.wet:
		var config := profile(contact.unit)
		var pixel_scale: float = actor.visual.world_scale
		for side in ["left","right"]:
			var local := anchor(config,side) * pixel_scale
			contact.anchors.append(local)
			contact.positions.append(contact.center + local.rotated(actor.facing))
		contact.width = clampf(config.width,0.5,48)*pixel_scale
	return contact

func _ready():
	z_as_relative = false
	z_index = -99 # Above ground (-100), below tree canopies (-98) and objective coverage.
	water = Batch.new(768,1.25,true)
	add_child(water)

func step(actors: Array, delta: float, now: float, enabled: bool, roster := false):
	if not enabled:
		if ground and ground.count: ground.reset()
		if water.count: water.reset()
		contacts.clear()
		_previous.clear()
		return
	if ground: ground.retire(now)
	water.retire(now)
	accumulated += delta
	if accumulated < SAMPLE_INTERVAL: return
	accumulated = fmod(accumulated,SAMPLE_INTERVAL)
	# Keep contacts from consecutive samples only. A vehicle reappearing
	# after a gap must not draw a line through the skipped region.
	if grid == null: grid = preload("res://scripts/core/battle_backend.gd").required("WarBattleGrid")
	var weather := snow > 0 or rain > 0
	var candidates: PackedInt32Array = grid.contact_emitters(weather) if roster else grid.contact_subset(weather, actors)
	if candidates[0] == 0:
		if not contacts.is_empty(): contacts.clear()
		return
	var swap := _previous
	_previous = contacts
	contacts = swap
	contacts.clear()
	for index in candidates[0]:
		var actor: WarCombatActor = actors[candidates[index+1]]
		if actor.motor.airborne_vehicle or actor.on_foot(): continue
		var wet := actor.over_water
		var unit: Dictionary = actor.model.unit
		if not wet and (actor.motor.hover or unit.get("surfaceTrail",NO_TRAIL).get("type") != "tire"): continue
		var id := actor.actor_id
		var last: Contact = _previous.get(id)
		if last == null or last.wet != wet or not is_same(last.unit,unit) or now-last.at > 0.3 or last.center.distance_squared_to(actor.position) > 64*64:
			last = _new_contact(actor)
			last.at = now
		else:
			_sample(actor,last,now)
		contacts[id] = last
	_previous.clear()

func _sample(actor: WarCombatActor, last: Contact, now: float):
	var pos := actor.position
	if last.wet:
		var displacement := pos-last.center
		if displacement.length_squared() < 25: return
		var breadth := 148.0 if actor.motor.vehicle_type == "ship" else 78.0
		var intensity := clampf(actor.velocity.length()/170.0,0.4,1.0)
		if actor.submerged: intensity *= 0.7
		water.add_segment(last.center,pos,breadth,now,last.phase,intensity,last.water_axis,clampf(now-last.at,0.001,0.24))
		last.phase = fmod(last.phase+displacement.length(),64.0)
		last.water_axis = displacement.normalized()
	else:
		for i in 2:
			var end := pos+last.anchors[i].rotated(actor.facing)
			_roll(last,i,end,now)
			last.positions[i] = end
	last.center = pos
	last.at = now

func _roll(last: Contact, i: int, end: Vector2, now: float) -> void:
	var start := last.positions[i]
	var travel := end-start
	var length := travel.length()
	if length < 0.01: return
	var axis := travel/length
	var pitch := clampf(last.width*0.62,4.0,12.0)
	var distance := pitch-last.remainder[i]
	if ground == null:
		ground = Batch.new(4096,11.0,false)
		add_child(ground)
	while distance <= length:
		var center := start+axis*(distance-pitch*0.5)
		var half := axis*pitch*0.5
		ground.add_segment(center-half,center+half,last.width,now,snow,rain)
		distance += pitch
	last.remainder[i] = length + pitch - distance
