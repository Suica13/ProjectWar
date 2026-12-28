extends MultiMeshInstance2D

# World-space release sockets. A single batch draws all vents, including
# hulls with integrated armor and no detachable sprite layers.
const LIFETIME := 0.66
const LIMIT := 32
var bursts: Array[Dictionary] = []
const Sheets = preload("res://scripts/components/beam_batch.gd")
var blasts: MultiMesh
var cells: Array[Vector2] = []

func _ready() -> void:
	z_index = 400
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/armor_release.gdshader")
	mat.set_shader_parameter("turbulence",preload("res://scripts/components/environment_effects.gd").dust_noise)
	material = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	multimesh.mesh = quad
	multimesh.instance_count = LIMIT * 5
	multimesh.visible_instance_count = 0

func _prepare_blasts() -> void:
	blasts = MultiMesh.new()
	blasts.transform_format = MultiMesh.TRANSFORM_2D
	blasts.use_custom_data = true
	blasts.mesh = multimesh.mesh
	blasts.instance_count = LIMIT * 3
	blasts.visible_instance_count = 0
	var layer := MultiMeshInstance2D.new()
	layer.multimesh = blasts
	layer.material = Sheets.destruction_material(cells)
	layer.z_index = -z_index
	add_child(layer)

func burst(actor: WarCombatActor, center: Vector2, attachment: Vector2, forward: Vector2, centers := PackedVector2Array()) -> void:
	if not centers.is_empty() and blasts == null: _prepare_blasts()
	var tank: bool = actor.model.unit.id == "MTank"
	var cargo: bool = actor.model.unit.id.ends_with("_WithBackpack")
	var side := Vector2(-forward.y,forward.x)
	var root := attachment if cargo else center
	var scale_factor := 0.76 if cargo else 0.89 if tank else 1.0
	var sockets: Array[Transform2D] = [Transform2D(forward.angle(),Vector2.ONE*110*scale_factor,0,root)]
	for sign_y in [-1,1]:
		var outward := side * float(sign_y)
		var lateral := outward * (10.0 if cargo or tank else 17.0)
		if not cargo and not tank and actor.broken_parts.has("leftArm" if sign_y<0 else "rightArm"):
			continue
		# Shoulder bolts vent slightly forward. Cargo latches face aft.
		var axis := (outward + forward * (-0.68 if cargo else 0.34)).normalized()
		sockets.append(_jet(root+lateral,axis,scale_factor))
	# Separate timing for the two rear vents. A lost arm only takes its
	# shoulder fastener with it, and cargo latches always fire as a pair.
	var delayed_from := sockets.size()
	if not cargo:
		for sign_y in [-1,1]:
			var outward := side * float(sign_y)
			var rear := (outward*0.69-forward).normalized()
			var port := center+outward*(7.2 if tank else 12.2)-forward*11
			sockets.append(_jet(port,rear,scale_factor*0.82))
	if bursts.size() >= LIMIT: bursts.pop_front()
	var medium := 2 if actor.in_space else 1 if actor.submerged else 0
	bursts.append({"time":0.0,"sockets":sockets,"delayed_from":delayed_from,"medium":medium,"seed":float(actor.actor_id)*0.73,
		"centers":centers,"size":0.78 if tank else 1.65 if actor.model.unit.id=="RX_78GP03D" else 1.0})
	advance(0.0)

func _jet(port: Vector2, axis: Vector2, size: float) -> Transform2D:
	# The origin of the nozzle is 1/5 of the way across the quad.
	return Transform2D(axis.angle(),Vector2(110,72)*size,0,port+axis*33*size)

func advance(delta: float) -> void:
	var count := 0
	var blast_count := 0
	var detail := float(Session.settings.particles)
	for index in range(bursts.size()-1,-1,-1):
		var item := bursts[index]
		item.time += delta
		if item.time >= LIFETIME:
			bursts.remove_at(index)
			continue
		# Side charges fire in succession, then the hull detonates behind the pilot.
		for i in item.centers.size():
			var delay: float = 0.08 if i == 0 else 0.035 * (i-1)
			var t: float = (item.time-delay)/(0.54 if i == 0 else 0.36)
			if t < 0 or t >= 1: continue
			var size: float = item.size * (0.52 if i == 0 else 0.24)
			Sheets.write_destruction(blasts,blast_count,cells[item.medium],item.centers[i],t,item.medium,0.0,item.medium==2,size)
			blast_count += 1
		for i in item.sockets.size():
			var age: float = item.time - (0.035 if i>=item.delayed_from else 0.0)
			if age < 0 or (i==0 and age>=0.18): continue
			multimesh.set_instance_transform_2d(count,item.sockets[i])
			multimesh.set_instance_custom_data(count,Color(age,item.seed+i*1.61,-1 if i==0 else item.medium,detail))
			count += 1
	multimesh.visible_instance_count = count
	if blasts != null: blasts.visible_instance_count = blast_count

func clear() -> void:
	bursts.clear()
	multimesh.visible_instance_count = 0
	if blasts != null: blasts.visible_instance_count = 0
