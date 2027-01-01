extends SceneTree

var failures := 0
var checks := 0
var pulses := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func feedback(_actor, event, _details) -> void:
	if event == "burn": pulses += 1

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	world.audio_enabled = false
	var a = world.player
	a.configure(session.default_config("RGM_79"))
	a.set_deployment_pending(false)
	a.entry_remaining = 0.0
	a.feedback.connect(feedback)
	check(not a.state_kernel.field_active, "ordinary hull has no field callback")

	# A live form change must refresh both recovery coefficients, even when
	# the actor keeps its physical body, weapons and damage between forms.
	var replacement: Dictionary = a.model.duplicate(true)
	replacement.unit.duel.merge({"dpRecoverySpeed":150.0,
		"staggerRecoveryProtectionDuration":4.125}, true)
	a.apply_runtime_model(replacement)
	a.dp = 500.0
	a.health.dp_delay = 0.125
	a.tick(0.0625)
	check(a.dp == 500.0 and a.health.dp_delay == 0.0625, "delay before recovery")
	a.tick(0.25)
	check(a.dp == 462.5, "new form DP rate on the live turn")
	a.stun_remaining = 0.125
	a.health.knocked_down = true
	a.visual.state_clip = "Common_Stagger"
	a.tick(0.125)
	check(a.dp == 0 and a.health.protection == 4.125 and not a.health.knocked_down,
		"new form knockdown protection on the live turn")
	check(a.visual.state_clip.is_empty(), "stun clip cleared at boundary")

	var hp: float = a.hp
	a.invulnerable = 1.0
	a.health.ignite(0.5, null, {})
	check(a.burn_remaining == 0, "spawn protection prevents ignition")
	a.invulnerable = 0.0
	a.health.ignite(0.5, null, {})
	check(a.burn_remaining == 0.5, "ignition accepted after protection ends")
	world.is_authority = false
	a.health.step(0.125)
	check(a.hp == hp and a.burn_remaining == 0.375 and pulses == 0,
		"replica consumes duration only")
	world.is_authority = true
	a.tick(0.125)
	check(a.health.burn_tick == 0.125 and a.hp == hp and pulses == 0,
		"authority accumulates only its elapsed slice")
	a.tick(0.125)
	check(a.hp == hp - 50.0 and pulses == 1, "one authoritative quarter-second pulse")
	a.health.step(1.0)
	check(a.hp == hp - 75.0 and a.health.burn_tick == 0 and pulses == 2,
		"partial final pulse shared by direct and replicated turns")

	a.configure(session.default_config("RX_78GP03D"))
	check(a.state_kernel.field_active and a.state_kernel.recovery_field == a.health.field,
		"equipped field bound to live state")
	a.health.field.set_charge(0)
	a.set_deployment_pending(false)
	a.entry_remaining = 0.0
	a.tick(0.25)
	check(a.health.field.charge == 125.0, "field-only live turn")
	a.configure(session.default_config("RGM_79"))
	check(not a.state_kernel.field_active and a.state_kernel.recovery_field == null,
		"new deployment unbinds previous field")
	world.free()
	print("health_recovery_revision checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
