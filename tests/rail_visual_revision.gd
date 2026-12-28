extends SceneTree

# Exercise actual loadouts, ordinary magazine fire and the smaller presentation
# payload used by peers. A rail muzzle must stay attached to the visible barrel.
const STEP := 1.0 / 60.0
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	if not ok:
		failures += 1
		push_error("Rail visual: " + label)

func run():
	var batch = load("res://scripts/components/beam_batch.gd")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	var actor = world.player
	var flights = world.projectile_system
	var session = root.get_node("Session")
	for config in [
		["RGM_79F","EF_RailBazooka",false],
		["RB_79N","EF_RB_79N_Cannon",false],
		["RGM_79_D","EF_Railgun_79_D_RG",false],
		["RGM_79_D","EF_Railgun_79_D_RG",true],
	]:
		var hybrid: bool = config[0] == "RGM_79_D"
		var full: bool = config[2]
		var label := str(config[1]) + (" charged" if full else " ordinary")
		flights.active.clear()
		world.effects.clear()
		actor.configure(session.default_config(config[0]))
		actor.set_deployment_pending(false)
		actor.entry_remaining = 0
		actor.visible = true
		actor.presentation_active = true
		actor.position = Vector2(1810,1500)
		actor.facing = 0.0
		actor.visual.rotation = 0.0
		actor.order_aim = Vector2.RIGHT
		actor.order_target = actor.position + Vector2.RIGHT * 700.0
		actor.arsenal.reset()
		actor.slot = actor.weapon_ids.find(config[1])
		check(actor.slot in actor.model.main_slots, label + " equipped")
		if actor.slot < 0: continue
		actor.visual.weapon_slot = actor.slot
		actor.visual.update_pose(0.0)
		world.camera.position = actor.position
		var w: Dictionary = actor.weapon_data(actor.slot)
		if not hybrid:
			check(not w.has("heat") and w.get("chargeSeconds",0) == 0, label + " no charge or heat")
			var mount: Dictionary = w.muzzle.mounts[0]
			var sprite = actor.visual.sprites[mount.layer]
			var image: Image = sprite.texture.get_image()
			var barrel_end := image.get_used_rect().position.y - image.get_height() * 0.5
			check(is_equal_approx(mount.point.y,barrel_end), label + " muzzle at texture edge")
		var before: int = actor.ammo[actor.slot]
		actor.order_fire = true
		for i in (121 if full else 3 if hybrid else 32): actor.arsenal.step(STEP)
		check(flights.active.is_empty() == hybrid, label + " fire on press or release")
		actor.order_fire = false
		for i in 2: actor.arsenal.step(STEP)
		check(flights.active.size() == 1 and actor.ammo[actor.slot] == before - 1, label + " single shot")
		if flights.active.is_empty(): continue
		var p = flights.active.front()
		check(p.bolt_tint.a == 0 and p.exhaust_offset == 0 and p.trail_data.is_empty(), label + " no legacy trail")
		var art: Dictionary = p.weapon.projectile
		check(art.fxStyle == "railgun" and art.get("railCharged",false) == full, label + " bolt variant")
		if full:
			var owner_shot = load("res://scripts/core/developer_weapon_rules.gd").charged_weapon(w)
			check(batch.charged_rail(owner_shot) and batch.charged_rail({"projectile":art}), label + " owner and reduced peer charge flags")
		check(world.effects.any(func(e): return e.attachment.get("shell_flash") == batch.RAILGUN and e.attachment.get("rail_charged",false) == full), label + " launch")
		check(world.effects.any(func(e): return e.attachment.get("shooter",-1) == actor.actor_id and e.attachment.get("slot",-1) == actor.slot and e.get("pulse") != null), label + " peer sound reference on fixed flash")
		p.position += p.direction * 350.0
		flights.play_impact(p,p.weapon,null)
		var radius: float = load("res://scripts/core/weapon_distances.gd").outer(w)
		check(world.effects.any(func(e): return e.attachment.get("shell_hit") == batch.RAILGUN and e.attachment.get("rail_charged",false) == full and e.attachment.get("blast_size") == radius), label + " impact and blast radius")
		var replica := {"id":p.id,"category":w.category,"projectile":art}
		flights.restore_row([actor.actor_id,p.id,p.position,p.direction,p.speed,p.age,p.life,p.elevation,false,Vector2.ZERO,1.0],actor,replica,null,false,{"start":p.start})
		var peer = flights.active.back()
		check(batch.shell_profile(peer.weapon) == batch.RAILGUN and peer.weapon.projectile.get("railCharged",false) == full, label + " peer variant")
		check(peer.trail_data.is_empty() and peer.exhaust_offset == 0 and peer.bolt_tint.a == 0, label + " peer single wake")
	print("RAIL VISUAL failures=", failures)
	world.queue_free()
	await process_frame
	quit(int(failures > 0))
