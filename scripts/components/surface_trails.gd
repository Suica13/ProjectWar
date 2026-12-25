extends Node2D
## Local, world-anchored contact marks. Two fixed batches, no network state.
const SAMPLE_INTERVAL := 1.0 / 24.0
const FADE_PERIOD := 16.0
const OFF := 0
const TRACK := 1
const TIRE := 2
const FOOT := 3
const FOAM := 4
const TYPES := ["none","track","tire","foot"]
var snow := 0.0
var rain := 0.0
var accumulated := 0.0
var contacts := {}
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
	var tracked: bool = unit.get("vehicleController",{}).get("type","") == "tank" or unit.get("presentation",{}).get("movement","") == "tank"
	var preset := {"type":"track" if tracked else "foot","leftX":-7.0,"leftY":0.0,"rightX":7.0,"rightY":0.0,"width":5.0}
	preset.merge(value,true)
	return preset

static func anchor(config: Dictionary, side: String) -> Vector2:
	return Vector2(config[side+"Y"],config[side+"X"])

class Contact:
	var unit: Dictionary
	var mode: int
	var style := -1
	var center: Vector2
	var at := 0.0
	var phase := 0.0
	var water_axis := Vector2.ZERO
	var walk_time := 0.0
	var anchors := PackedVector2Array()
	var positions := PackedVector2Array()
	var remainder := PackedFloat32Array([0,0])
	var width: float

	func _init(actor: WarCombatActor, config: Dictionary, left: Vector2, right: Vector2):
		unit = actor.model.unit
		mode = TYPES.find(config.type)
		var scale: float = actor.visual.world_scale
		anchors = PackedVector2Array([left*scale,right*scale])
		positions.resize(2)
		width = clampf(config.width,0.5,48)*scale

func _ready():
	z_as_relative = false
	z_index = -99 # Above ground (-100), below tree canopies (-98) and objective coverage.
	ground = Batch.new(4096,11.0,false)
	water = Batch.new(768,1.25,true)
	add_child(ground)
	add_child(water)

func step(actors: Array, delta: float, now: float, enabled: bool):
	if not enabled:
		if ground.count: ground.reset()
		if water.count: water.reset()
		contacts.clear()
		return
	ground.retire(now)
	water.retire(now)
	accumulated += delta
	if accumulated < SAMPLE_INTERVAL: return
	accumulated = fmod(accumulated,SAMPLE_INTERVAL)
	for actor: WarCombatActor in actors:
		if not actor.presentation_active or actor.hp <= 0 or actor.in_space or actor.awaiting_deployment or actor.entry_remaining > 0 or actor.cliff_fall or actor.abilities.flying or actor.motor.airborne_vehicle or actor.on_foot():
			contacts.erase(actor.actor_id)
			continue
		var contact: Contact = contacts.get(actor.actor_id)
		if contact == null or not is_same(contact.unit,actor.model.unit):
			var config := profile(actor.model.unit)
			contact = Contact.new(actor,config,anchor(config,"left"),anchor(config,"right"))
			contacts[actor.actor_id] = contact
		var style := contact.mode
		if actor.over_water:
			style = FOAM if actor.elevation <= 8.0 else OFF
		elif actor.elevation > 2 or actor.motor.hover or (style == TIRE and rain <= 0 and snow <= 0):
			style = OFF
		elif style == FOOT and (not actor.visual.moving or actor.boosting or actor.parts.boost_pose or actor.guarding or actor.stun_remaining > 0 or not actor.visual.strike_limbs.has("LeftFoot")):
			style = OFF
		if style <= OFF:
			contact.style = OFF
			continue
		_sample(actor,contact,style,now)

func _sample(actor: WarCombatActor, last: Contact, style: int, now: float):
	var pos := actor.position
	var reset := last.style != style or now-last.at > 0.3 or last.center.distance_squared_to(pos) > 64*64
	if reset:
		last.style = style
		last.water_axis = Vector2.ZERO
		last.remainder.fill(0)
		last.walk_time = actor.visual.clock
	if style == FOOT:
		_footfall(actor,last,now)
	elif style == FOAM:
		var displacement := pos-last.center
		if not reset and displacement.length_squared() < 25: return
		if not reset:
			var breadth := 148.0 if actor.motor.vehicle_type == "ship" else 78.0
			var intensity := clampf(actor.velocity.length()/170.0,0.4,1.0)
			if actor.submerged: intensity *= 0.7
			water.add_segment(last.center,pos,breadth,now,last.phase,intensity,last.water_axis,clampf(now-last.at,0.001,0.24))
			last.phase = fmod(last.phase+displacement.length(),64.0)
			last.water_axis = displacement.normalized()
	else:
		for i in 2:
			var end := pos+last.anchors[i].rotated(actor.facing)
			if not reset: _roll(last,i,end,now)
			last.positions[i] = end
	last.center = pos
	last.at = now

func _roll(last: Contact, i: int, end: Vector2, now: float) -> void:
	var start := last.positions[i]
	var travel := end-start
	var length := travel.length()
	if length < 0.01: return
	var axis := travel/length
	# Pitch follows each track independently, including reverse and pivot turns.
	var tire := last.style == TIRE
	var pitch := clampf(last.width*0.62,4.0,12.0)
	var distance := pitch-last.remainder[i]
	var style := (2.0 if tire else 0.0)+rain
	while distance <= length:
		var center := start+axis*(distance-pitch*0.5)
		var half := axis*pitch*0.5
		ground.add_segment(center-half,center+half,last.width,now,snow,style)
		distance += pitch
	last.remainder[i] = length + pitch - distance

func _footfall(actor: WarCombatActor, last: Contact, now: float) -> void:
	# The replicated visual clock also runs for remote actors, unlike local motor audio.
	var clock: float = actor.visual.clock
	var previous := last.walk_time
	last.walk_time = clock
	if clock <= previous or clock-previous > 0.25 or actor.velocity.length_squared() < 4: return
	var cycle: float = actor.motor.foot_cycle
	if cycle <= 0: return
	for i in actor.motor.foot_contacts.size():
		var contact := float(actor.motor.foot_contacts[i])
		if floori((clock-contact)/cycle) <= floori((previous-contact)/cycle): continue
		var bone := "RightFoot" if i%2 == 0 else "LeftFoot"
		for foot: Sprite2D in actor.visual.strike_limbs.get(bone,[]):
			if not foot.visible: continue
			var center := foot.to_global(foot.get_rect().get_center())
			var scale: float = actor.visual.world_scale
			var toe := Vector2.from_angle(actor.facing)*scale*5.5
			ground.add_segment(center-toe,center+toe,scale*6.0,now,snow,4.0+rain)
			break
