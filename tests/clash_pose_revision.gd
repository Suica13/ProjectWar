extends SceneTree

# Exercise both sides of the real clash and inspect the posed drawable layers.
var errors := 0
var samples := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		push_error(label)

func check_pose(who, opponent, center: Vector2) -> Vector2:
	var visual = who.visual
	var rig: Dictionary = visual.sprites
	var tag: String = "%s side %d " % [who.model.unit.id, who.clash.side]
	var body: Sprite2D = rig.Body
	for side in ["L", "R"]:
		var arm: Sprite2D = rig["Arm" + side]
		var shoulder: Sprite2D = rig["Shoulder" + side]
		var socket := body.to_global(Vector2(9 if side == "R" else -9, 0))
		check(arm.global_position.distance_to(socket) < .1, tag + side + " arm at chest socket")
		check(shoulder.global_position.distance_to(socket) < .1, tag + side + " shoulder at chest socket")
	var hawk: bool = who.model.unit.id == "MS_06FZ"
	var held: Sprite2D
	for layer in visual.blade_layers:
		if not visual.sprites[layer.name].visible: continue
		if (hawk and layer.texture.ends_with("ZN_HeatHawk.png")) or (not hawk and visual.energy_sabers.has(layer.name)):
			held = visual.sprites[layer.name]
			break
	check(held != null, tag + "held blade visible")
	if held == null: return Vector2.ZERO
	var edge := held.to_global(Vector2(-1.5, -4) if hawk else Vector2(0, 4))
	var grip := held.to_global(Vector2(-5.5, 9) if hawk else Vector2(0, 14))
	var fist: Vector2 = rig.ArmR.to_global(Vector2(5, -12.5) if hawk else Vector2(3, -12))
	var miss: float = fist.distance_to(grip) / visual.global_scale.x
	check(miss < 3.5, tag + "grip within fist, distance " + str(miss))
	check(edge.distance_to(center) < .1, tag + "edge at contact")
	if hawk:
		var bevel := held.to_global(Vector2(-3, -5)) - held.to_global(Vector2(1, -1))
		check(bevel.normalized().dot(who.position.direction_to(opponent.position)) > .6, tag + "cutting edge faces opponent")
	return grip.direction_to(edge)

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.ai_enabled = false
	world.set_physics_process(false)
	var a = world.player
	var b = world.actors[1]
	var origin := Vector2(4700, 3070)
	for pair in [["RX_78NT_1", "MS_06FZ"], ["MS_06FZ", "RX_78NT_1"]]:
		for axis in [Vector2.RIGHT, Vector2(-.6, .8), Vector2.UP]:
			for who in [a,b]:
				who.configure(session.default_config(pair[who.actor_id]))
				who.set_deployment_pending(false)
				who.invulnerable = 0
				who.entry_remaining = 0
				who.position = origin + axis * (-31 if who == a else 31)
				who.slot = 0
				who.visual.weapon_slot = 0
				who.visual.update_pose(0)
			world.melee_system.start_clash(a, b, 0, 0)
			for frame in 12:
				world.melee_system.step(.016)
				for who in [a,b]: who.visual.update_pose(.016)
				check(absf(a.position.distance_to(b.position) - 88) < .01, "clash spacing")
				var center: Vector2 = origin + Vector2.UP * (a.elevation + b.elevation) * .5
				var dir_a := check_pose(a, b, center)
				var dir_b := check_pose(b, a, center)
				check(absf(dir_a.cross(dir_b)) > .46, "blade shafts cross")
				samples += 1
			world.melee_system._release(a)
			world.melee_system._release(b)
			world.melee_system.clashes.clear()
	print("CLASH POSES ", samples, " samples, ", errors, " failures")
	quit(int(errors > 0))
