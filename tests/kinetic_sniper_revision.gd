extends SceneTree

var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, message: String):
	if not ok:
		print("FAIL ", message)
		failures += 1

func run():
	var Batch = load("res://scripts/components/beam_batch.gd")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	var actor = world.player
	var session = root.get_node("Session")
	var system = world.projectile_system
	var profile = Batch.KINETIC_SNIPER
	for id in ["RGM_79SP2", "EMS_10_1", "EMS_10F"]:
		system.active.clear()
		world.effects.clear()
		actor.configure(session.default_config(id, "kit_2"))
		actor.set_deployment_pending(false)
		actor.entry_remaining = 0
		actor.visible = true
		actor.presentation_active = true
		actor.position = Vector2(1830, 1500)
		actor.facing = 0.0
		actor.visual.rotation = 0.0
		actor.order_aim = Vector2.RIGHT
		actor.order_target = actor.position + Vector2.RIGHT * 900.0
		actor.arsenal.reset()
		actor.slot = actor.model.main_slots[1]
		actor.visual.weapon_slot = actor.slot
		actor.visual.update_pose(0.0)
		world.camera.position = actor.position
		var w = actor.weapon_data(actor.slot)
		check(w.type == "shell" and w.category == "sniper", id + " active sniper kit")
		check(w.visualFx == {"fire":"kinetic_sniper", "shot":"kinetic_sniper", "impact":"kinetic_sniper"}, id + " preset")
		var ammo = actor.ammo[actor.slot]
		check(actor.arsenal.trigger(actor.slot), id + " trigger")
		actor.arsenal.step(1.0 / 60.0)
		check(system.active.size() == 1 and actor.ammo[actor.slot] == ammo - 1, id + " one round fired")
		if system.active.is_empty(): continue
		var p = system.active.front()
		check(p.trail_data.is_empty() and not p.weapon.projectile.has("trail") and w.projectile.has("trail"), id + " one visual wake, template unchanged")
		check(p.weapon.projectile.speed == w.projectile.speed and p.weapon.tuning.speed == w.tuning.speed, id + " unchanged ballistics")
		check(p.bolt_tint.a == 0 and Batch.shell_profile(p.weapon) == profile, id + " ballistic projectile")
		check(world.effects.any(func(e): return e.attachment.get("shell_flash") == profile), id + " brake flash")
		p.position += p.direction * 500.0
		system.play_impact(p, p.weapon, null)
		check(world.effects.any(func(e): return e.attachment.get("shell_hit") == profile), id + " spall")
		var replica = {"id":p.id, "category":"sniper", "projectile":p.weapon.projectile}
		check(Batch.shell_profile(replica) == profile, id + " reduced snapshot style")
		system.restore_row([actor.actor_id,p.id,p.position,p.direction,p.speed,p.age,p.life,p.elevation,false,Vector2.ZERO,1.0],actor,replica,null,false,{"start":p.start})
		check(system.active.back().trail_data.is_empty(), id + " no guest duplicate")
	actor.configure(session.default_config("RGM_79SP2", "kit_0"))
	var beam = actor.weapon_data(actor.model.main_slots[1])
	check(beam.type == "beam" and Batch.bolt_color(beam).a > 0 and Batch.shell_profile(beam) != profile, "beam sniper unaffected")
	print("KINETIC_SNIPER failures=", failures)
	world.queue_free()
	await process_frame
	quit(int(failures > 0))
