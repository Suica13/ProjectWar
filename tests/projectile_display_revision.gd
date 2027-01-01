extends SceneTree

# Check the presentation boundary independently of simulation load and FPS.
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _body_mask(world,actor) -> int:
	var fx = world.combat_fx
	var flags: PackedInt32Array = world.spatial.native_grid.body_emitters(fx.bodies,fx.systems)
	var index: int = fx.bodies.find(actor)
	return flags[index] if index >= 0 else 0

func _check_channels() -> void:
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_process(false)
	world.set_physics_process(false)
	var actor = world.player
	actor.presentation_active = true
	actor.awaiting_deployment = false
	actor.entry_remaining = 0
	actor.silhouette = false
	actor.hp = actor.attributes.hp
	actor.invulnerable = 1.0
	actor.burn_remaining = 1.0
	actor.tackle_remaining = 0.2
	actor.boost_exhausted = true
	actor.stun_remaining = 0.3
	actor.visual.state_clip = "Common_Stun"
	world.spatial.rebuild(world.actors)
	var visible := _body_mask(world,actor)
	var Bits = world.combat_fx.Body
	var active: int = Bits.PROTECTION | Bits.FIRE | Bits.TACKLE | Bits.EXHAUSTED | Bits.STUN
	_check((visible & active) == active,"preserve simultaneous attached effects")
	actor.silhouette = true
	var hidden := _body_mask(world,actor)
	_check((hidden & (Bits.TACKLE | Bits.FIRE)) == 0,"silhouette suppresses attached fire and tackle")
	actor.silhouette = false
	actor.emergency_return_remaining = -1
	actor.hp = 0
	actor.exploded = false
	_check(_body_mask(world,actor) == Bits.DYING,"wreck only emits its death effect")
	actor.exploded = true
	_check(_body_mask(world,actor) == 0,"retired wreck no longer emits")
	world.queue_free()

func _run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	_check_channels()
	var Batch = load("res://scripts/components/beam_batch.gd")
	var layer = Batch.new()
	root.add_child(layer)
	var sample := {"position":Vector2(2,7),"angle":0.25,"duration":0.2,"attachment":{"shell_flash":1}}
	Batch.prepare_pulse(sample)
	var pulse = sample.pulse
	_check(pulse._pending and pulse._unculled,"simulation should not build culling geometry")
	_check(pulse.bounds.has_point(sample.position) and not pulse._pending,"first display builds the transform")
	var old: Transform2D = pulse.transform
	sample.position = Vector2(320,240)
	sample.angle = 1.0
	sample.attachment = {"shell_hit":1,"elevation":10.0}
	Batch.prepare_pulse(sample)
	_check(pulse == sample.pulse and pulse.transform.origin == Vector2(320,230) and pulse.transform != old,
			"reused effect restores the new contact, not the old flash")
	layer.begin(4000)
	for i in 91:
		layer.submit_pulse(pulse,0.1,true)
	_check(layer.count == 91 and layer.uploads == 0,"no GPU calls per flash")
	layer.finish()
	var mesh: MultiMesh = layer.batch
	_check(mesh.visible_instance_count == 91 and mesh.instance_count == 128 and layer.uploads == 1,
			"one upload sized for the live prefix")
	var graphics := DisplayServer.get_name() != "headless"
	if graphics:
		_check(mesh.get_instance_transform_2d(90).is_equal_approx(pulse.transform),"unaltered basis and origin")
		_check(mesh.get_instance_custom_data(90).is_equal_approx(Color(0.5,1,1,9)),"contact shader state")
	layer.begin(3)
	layer.shell(Vector2.ONE,0,0.05,{"shell_flash":Batch.ROCKET},true)
	_check(layer.count == 2 and layer.batch == mesh and layer.uploads == 2,"preview mesh available before finish")
	layer.finish()
	_check(layer.uploads == 2 and mesh.visible_instance_count == 2,"finish does not resend an unchanged preview")
	if graphics:
		_check(mesh.get_instance_custom_data(0).a == 13 and mesh.get_instance_custom_data(1).a == 8,
				"smoke stays behind the rocket flash")
	layer.begin(0)
	layer.finish()
	_check(mesh.visible_instance_count == 0 and layer.uploads == 2,"empty frame retires all instances")
	layer.queue_free()
	print("PROJECTILE DISPLAY ",failures," failures; graphics=",graphics)
	quit(0 if failures == 0 else 1)
