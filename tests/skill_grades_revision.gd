extends SceneTree

const Grades = preload("res://scripts/core/skill_grades.gd")
const Resources = preload("res://scripts/core/unit_resources.gd")
var failures := 0
var checks := 0
var world
var session

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", message)

func setup(actor, grade: int) -> void:
	actor.configure(session.default_config("RGM_79"))
	actor.model = actor.model.duplicate(true)
	var unit: Dictionary = actor.model.unit
	unit.defenses = {}
	unit.abilities = []
	for id in Grades.descriptions:
		var skill: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/library/abilities/" + id + ".json"))
		Grades.apply(skill, grade)
		var packed: Dictionary = Resources.write_resource("abilities", id, skill)
		var saved: Dictionary = Resources.resolve(packed)
		check(saved.level == grade and saved.description == skill.description, "%s level %d editor round trip" % [id, grade])
		unit.abilities.append(saved)
	actor.abilities.reset()
	actor.motor.configure(actor.model)
	actor.set_deployment_pending(false)
	actor.shield_hp = 0
	actor.invulnerable = 0
	actor.entry_remaining = 0
	actor.boosting = false
	actor.guarding = false
	actor.boost_heat = 0
	actor.boost_exhausted = false

func probe(actor, channel: String, expected_hp: float, expected_dp: float, label: String) -> void:
	var before: float = actor.hp
	actor.dp = 0
	var weapon := {"type":channel, "damageComponents":{"melee" if channel == "melee" else "shell":1000}, "damageProfile":{"direct":{"dp":200}}}
	actor.health.apply(weapon, actor.position + Vector2.RIGHT * 100, null)
	var loss: float = before - actor.hp
	check(is_equal_approx(loss, expected_hp) and is_equal_approx(actor.dp, expected_dp),
		"%s %s hp=%s dp=%s expected %s / %s" % [label, channel, loss, actor.dp, expected_hp, expected_dp])

func maneuvers(actor, grade: int) -> void:
	var cost := 125 if grade == 1 else 100
	var factor := 0.25 if grade == 3 else 0.5
	setup(actor, grade)
	check(actor.abilities.try_evade() and actor.boost_heat == cost, "evade heat %d" % grade)
	for kind in ["shell","melee"]:
		probe(actor, kind, 1000 * factor, 200 * factor, "evade %d" % grade)
	setup(actor, grade)
	check(world.melee_system.tackle_grade(actor) == grade, "tackle grade %d" % grade)
	check(world.melee_system.try_tackle(actor) and actor.boost_heat == cost, "tackle heat %d" % grade)
	probe(actor, "shell", 1000, 200 * factor, "tackle %d" % grade)
	probe(actor, "melee", 1000 * factor, 200 * factor, "tackle %d" % grade)
	setup(actor, grade)
	actor.boosting = true
	probe(actor, "shell", 900 if grade == 3 else 1000, 150 if grade == 1 else 130, "armor %d" % grade)
	actor.boosting = false
	probe(actor, "shell", 1000, 200, "normal %d" % grade)
	actor.dp = 0
	actor.state_kernel.weapon_response(actor.model.unit, {"nativePayload":{"DpDamage":200}}, 1, false, true, 1)
	check(is_equal_approx(actor.dp, [150,130,100][grade-1]), "melee combo %d got %s" % [grade, actor.dp])
	actor.boost_heat = actor.motor.boost_capacity - 15
	check(actor.abilities.try_evade() and actor.boost_exhausted, "insufficient thrust %d" % grade)

func cruise(actor) -> float:
	actor.facing = 0
	actor.velocity = Vector2.ZERO
	actor.order_move = Vector2.RIGHT
	actor.order_aim = Vector2.RIGHT
	actor.order_boost = true
	actor.boosting = true
	actor.motor.boost_held = true
	actor.motor.boost_age = 2.0
	actor.motor.boost_impulse_pending = false
	actor.boost_heat = 0
	# Allow inertial acceleration to settle before comparing cruise speeds.
	for i in 180:
		actor.motor.step(1.0/60.0)
	actor.order_boost = false
	actor.boosting = false
	return actor.velocity.length()

func system(actor, id: String) -> void:
	actor.configure(session.default_config(id))
	actor.set_deployment_pending(false)
	actor.position = Vector2(4000,3000)
	actor.entry_remaining = 0
	actor.collision_mask = 0
	actor.collision_layer = 0
	actor.in_space = false
	var initial := cruise(actor)
	actor.order_system = true
	for i in 60:
		actor.abilities.step(1.0/60.0)
	actor.order_system = false
	check(actor.abilities.attack_bonus("shooting") == 25 and actor.abilities.attack_bonus("melee") == 25, id + " damage")
	var active := cruise(actor)
	var expected: float = 50 * 2.4 * actor.motor.terrain_mobility()
	check(absf(active - initial - expected) < 0.1, "%s boost %s -> %s expected +%s" % [id, initial, active, expected])
	for exhausted in [false, true]:
		actor.boost_heat = 80
		actor.boost_exhausted = exhausted
		var rate: float = actor.motor.boost_overheat_recover if exhausted else actor.motor.boost_recover
		actor.motor.step(0.1)
		check(is_equal_approx(80.0 - actor.boost_heat, rate * 0.125), id + " system recovery " + str(exhausted))

func run() -> void:
	session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var actor = world.player
	for grade in [1,2,3]:
		maneuvers(actor, grade)
	for id in ["RX_79_BD_1","RX_80PR_GroundType"]:
		system(actor, id)
	world.queue_free()
	await process_frame
	print("Skill grades checks=", checks, " failures=", failures)
	quit(failures)
