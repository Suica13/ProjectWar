extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
	print("PASS: " if ok else "FAIL: ", title)
	if not ok: failures += 1
func run():
	var controller = load("res://scripts/components/weapon_controller.gd")
	var imported := {"tuning":{"windup":0.8},"mortar":{"count":3,"schedule":[{"time":1.4},{"time":1.4},{"time":2.0}]}}
	var plan = controller.SlotPlan.new(imported, 0)
	check(plan.offsets[0] == 0 and plan.offsets[1] == 0 and is_equal_approx(plan.offsets[2], 0.6), "new imports skip both windup and schedule lead-in while retaining paired fire")
	check(controller.SlotPlan.new({"tuning":imported.tuning}, 0).offsets[0] == 0.8, "ordinary weapon windup unchanged")
	var session = root.get_node("Session")
	session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new(); root.add_child(world)
	world.set_physics_process(false); world.ai_enabled = false
	var actor = world.player
	var slot := -1
	for id in ["RX_75", "RX_75R", "MS_06K", "RTX_440"]:
		actor.configure(session.default_config(id))
		for index in actor.model.main_slots + actor.model.secondary_slots:
			if actor.weapon_data(index).has("mortar"): slot = index; break
		if slot >= 0: break
	check(slot >= 0, "source mortar loadout available")
	if slot >= 0:
		actor.position = Vector2(4000, 3000); actor.invulnerable = 0
		var target := Vector2(5200, 3000)
		actor.facing=0
		check(not actor.arsenal.request_artillery(slot, actor.position+Vector2(999,0)), "reject inside default minimum")
		check(world.projectile_system.active.is_empty() and actor.arsenal.weapon_ready[slot]==0, "invalid range consumes no shot or cooldown")
		check(not actor.arsenal.request_artillery(slot, Vector2(-1, -1)), "reject off-map artillery target")
		check(actor.arsenal.request_artillery(slot, target), "accept legal artillery target")
		check(world.projectile_system.active.size() == 1, "first tank shell fires on target confirmation")
		check(is_equal_approx(actor.arsenal.artillery_age, 2.25), "tank pose skips directly to first discharge")
		check(is_equal_approx(actor.arsenal.weapon_ready[slot], 8.04), "original cooldown retained")
		check(is_equal_approx(actor.arsenal.channel_remaining, 5.79), "tank channel skips startup without extending recovery")
		actor.arsenal.step(1.0 / 60)
		check(world.projectile_system.active.size() == 2, "paired barrel retains its short delay")
		check(not actor.arsenal.request_artillery(slot, target), "channel prevents duplicate salvo")
		actor.order_target = Vector2(6000, 5000)
		for frame in range(240): actor.arsenal.step(1.0 / 60)
		check(world.projectile_system.active.size() == 8, "scheduled salvo emits all eight shells exactly once")
		if world.projectile_system.active.size() > 0:
			var shell = world.projectile_system.active[0]
			check(shell.weapon.runtime_ground_target == target, "salvo retains confirmed map target")
			var system = world.projectile_system
			var first: Vector2 = system.visual_position(shell)
			var landing: Vector2 = shell.destination
			check(is_equal_approx(shell.flight * 0.75, float(shell.weapon.mortar.delay)), "mortar takes 4/3 of original flight time")
			check(is_equal_approx(shell.speed, shell.start.distance_to(landing) * 0.75 / shell.weapon.mortar.delay), "actual ground speed reduced by 25 percent")
			check(load("res://scripts/network/owner_replication.gd")._hit_window(shell.weapon) >= shell.flight + 2.0, "owner hit window accounts for longer flight")
			var span: Vector2 = landing - first
			check(shell.ground and shell.position == shell.start and first == shell.start - Vector2.DOWN * actor.elevation, "shell starts at visible muzzle")
			check(shell.start.distance_to(actor.position) < 200 and shell.start != system.active[1].start, "paired barrels launch from distinct mounts")
			check(shell.speed > 0 and shell.direction.dot(span.normalized()) > 0.0 and shell.direction.y < span.normalized().y and landing.distance_to(target) <= shell.weapon.mortar.radius, "forward flight respects target scatter")
			var launch_angle: float = system.visual_angle(shell)
			system.step(shell.flight * 0.5)
			var mid: Vector2 = system.visual_position(shell)
			var rise := mid.distance_to(first.lerp(landing, 0.5))
			check(is_equal_approx(rise, system.MORTAR_GRAVITY * shell.flight * shell.flight / 8.0) and mid.y < first.lerp(landing, 0.5).y, "ballistic height at half flight")
			check(shell.position.is_equal_approx(shell.start.lerp(landing, 0.5)), "shadow follows ground track")
			check(not is_equal_approx(launch_angle, system.visual_angle(shell)), "shell turns along trajectory")
			# Recycle drops the weapon definition at impact. Inspect the final
			# ground coordinates and height before another shot can reuse a slot.
			var salvo: Array = system.active.duplicate()
			var targets := PackedVector2Array()
			for round_in_flight in salvo: targets.append(round_in_flight.destination)
			system.step(shell.life + 0.01)
			check(system.active.is_empty(), "all shells impact on schedule")
			for i in salvo.size():
				check(salvo[i].position == targets[i] and is_zero_approx(salvo[i].elevation),
					"shell %d reaches its own target at ground height" % i)
	actor.configure(session.default_config("RX_75R"))
	actor.position = Vector2(4000, 3000); actor.facing=0
	actor.slot = actor.model.main_slots[2]
	check(actor.arsenal.request_artillery(actor.slot, Vector2(5200, 3000)), "mass-production tank accepts target")
	actor.visual.update_pose(0)
	check(actor.visual.sprites.Mortar_Body.visible and actor.visual.current_pose == actor.visual.pose_for("RX75R_Mortar_Recoil", 0.15, false), "mass-production tank begins on deployed recoil frame")
	for kit in ["machine_gun", "big_gun"]:
		actor.configure(session.default_config("MS_06K", kit))
		var main: Array = actor.model.main_slots
		var secondary: Array = actor.model.secondary_slots
		check(actor.model.kit == kit and main.size() == 3 and actor.weapon_data(main[2]).id == "Common_Mortar", kit + " mortar occupies main slot 3")
		check(secondary.size() == 1 and actor.weapon_data(secondary[0]).id == "Common_Cannon", kit + " direct cannon remains available")
		if main.size() < 3: continue
		actor.position = Vector2(4000, 3000); actor.facing=0
		actor.switch_weapon(main[2])
		for frame in range(90): actor.arsenal.step(1.0 / 60)
		check(actor.slot == main[2] and actor.weapon_data(actor.slot).muzzle.layer == "MS_06K_Cannon", kit + " switches to shoulder mortar")
		var before: int = world.projectile_system.active.size()
		check(actor.arsenal.request_artillery(actor.slot, Vector2(5200, 3000)), kit + " accepts mortar target")
		check(world.projectile_system.active.size() == before + 1, kit + " fires immediately")
		actor.arsenal.step(1.24)
		check(world.projectile_system.active.size() == before + 1, kit + " retains salvo spacing")
		actor.arsenal.step(0.02)
		check(world.projectile_system.active.size() == before + 2, kit + " second round follows at 1.25 seconds")
		actor.arsenal.interrupt_artillery()
		actor.arsenal.step(4.0)
		check(world.projectile_system.active.size() == before + 2, kit + " interruption cancels remaining shell")
	world.queue_free(); await process_frame; await process_frame
	print("ARTILLERY failures=", failures); quit(failures)