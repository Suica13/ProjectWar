extends SceneTree

var failures := 0
var shots := 0

func _initialize():
	call_deferred("run")

func check(ok, message):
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
	var a = world.player
	a.fired.connect(func(_actor, _origin, _direction, _weapon): shots += 1)
	var session = root.get_node("Session")
	var system = world.projectile_system
	for kit in ["kit_0","kit_1"]:
		system.active.clear()
		world.effects.clear()
		a.configure(session.default_config("RX_78_5_Bst",kit))
		a.set_deployment_pending(false)
		a.position = Vector2(1830,1500)
		a.entry_remaining = 0
		a.visible = true
		a.presentation_active = true
		a.facing = 0.0
		a.visual.rotation = 0.0
		a.order_aim = Vector2.RIGHT
		a.order_target = a.position + Vector2.RIGHT*900
		a.arsenal.reset()
		a.slot = a.weapon_ids.find("EF_Minigun")
		a.visual.weapon_slot = a.slot
		a.visual.update_pose(0.0)
		world.camera.position = a.position
		var weapon = a.weapon_data(a.slot)
		var ammo = a.ammo[a.slot]
		var audio = root.get_node("GameAudio")
		var was_enabled = audio.enabled
		audio.enabled = true
		audio.recent.clear()
		var local_voices = audio.local_cursor
		check(weapon.visualFx.shot == "rotary" and weapon.visualFx.fire == "rotary" and weapon.visualFx.impact == "machine", kit+" preset")
		check(weapon.tuning.interval == 0.075 and weapon.damagePerShot == 900, kit+" original balance")
		var sample = load(weapon.sound.file)
		check(sample is AudioStreamOggVorbis and not sample.loop and sample.get_length() < 0.23 and weapon.sound.volume > 0,kit+" audible short gatling cycle")
		shots = 0
		a.order_fire = true
		for frame in 27:
			world.advance_lifetimes(world.effects,1.0/60,world.effect_pool)
			a.arsenal.step(1.0/60)
			a.visual.advance_animation(1.0/60)
		a.order_fire = false
		check(audio.local_cursor > local_voices and audio.recent.keys().any(func(key): return key.begins_with(weapon.sound.file)),kit+" fire plays kit sound")
		audio.enabled = was_enabled
		check(shots == 6 and ammo-a.ammo[a.slot] == shots,kit+" held fire count "+str(shots))
		check(system.active.size() == shots,kit+" one simulated projectile per shot")
		if system.active.is_empty(): continue
		var p = system.active.back()
		check(p.trail_data.is_empty() and not p.weapon.projectile.has("trail"),kit+" no duplicated tracer")
		check(weapon.projectile.has("trail"),kit+" source untouched")
		var flashes = world.effects.filter(func(e): return e.attachment.get("shell_flash",0) == Batch.ROTARY_FLASH)
		check(not flashes.is_empty(),kit+" rotating ports")
		if not flashes.is_empty():
			var pose = world.combat_fx.rotary_pose(flashes.back())
			var tip = a.visual.displayed_muzzle(a.visual.muzzle_position(a.slot)) - Vector2.DOWN*a.elevation
			check(pose.origin.distance_to(tip)<0.5 and absf(angle_difference(pose.get_rotation(),a.facing))<0.15,kit+" visible muzzle "+str(pose))
			audio.enabled = true
			audio.recent.clear()
			var voices = audio.cursor
			world.asset_effect(flashes.back().asset,tip,0,false,true,flashes.back().attachment)
			check(audio.cursor == voices+1 and audio.recent.keys().any(func(key): return key.begins_with(weapon.sound.file)),kit+" remote flash plays one kit sound")
			audio.enabled = was_enabled
		var replica = {"id":p.id,"category":"machine_gun","projectile":p.weapon.projectile}
		check(Batch.shot_style(replica)=="rotary" and Batch.shell_profile(replica)==1,kit+" reduced snapshot")
		system.restore_row([a.actor_id,p.id,p.position,p.direction,p.speed,p.age,p.life,p.elevation,false,Vector2.ZERO,1.0],a,replica,null,false,{"start":p.start})
		check(system.active.back().trail_data.is_empty(),kit+" guest tracer")
		check(a.visual.rotor != null and a.visual.rotor.visible,kit+" Bst spins on discharge")
	for id in ["MS_07B3","MS_07H8"]:
		system.active.clear()
		world.effects.clear()
		a.configure(session.default_config(id))
		check(a.visual.rotor == null,id+" old rotor detached on redeploy")
		a.set_deployment_pending(false)
		a.position = world.camera.position
		a.entry_remaining = 0
		a.presentation_active = true
		a.visible = true
		a.invulnerable = 0
		a.slot = a.weapon_ids.find("ZN_MS_07B3_Minigun")
		a.visual.weapon_slot = a.slot
		a.facing = 0.0
		a.visual.rotation = 0.0
		a.arsenal.reset()
		a.visual.update_pose(0)
		check(a.arsenal.trigger(a.slot),id+" shield shot")
		a.arsenal.step(1.0/60)
		var rotor = a.visual.rotor
		check(rotor != null and rotor.shield,id+" shield rotor")
		if rotor == null: continue
		for frame in 4: a.visual.update_pose(1.0/60)
		check(rotor.visible and rotor.phase > 0.0 and rotor.speed > 0.6,id+" rotates")
		var peak = rotor.speed
		for frame in 12: a.visual.update_pose(1.0/60)
		check(rotor.visible and rotor.speed < peak,id+" coast")
		for frame in 15: a.visual.update_pose(1.0/60)
		check(not rotor.visible,id+" original art restored")
		a.shield_hp = 1
		a.apply_weapon_hit({"damageComponents":{"shell":1500},"partBreakModifier":0.0},a.position+Vector2.RIGHT*90,null,true)
		a.arsenal.reset()
		a.visual.update_pose(0)
		check(a.shield_hp==0 and a.arsenal.trigger(a.slot),id+" broken shield still fires")
		a.arsenal.step(1.0/60)
		a.visual.update_pose(0.016)
		check(rotor.visible and rotor.get_parent()==a.visual.sprites[a.parts.shield_layer] and a.visual.last_texture_paths[a.parts.shield_layer].ends_with("_Damaged.png"),id+" damaged sprite drives rotor")
	a.configure(session.default_config("RX_80PR_SpaceType"))
	var shared = a.weapon_data(a.weapon_ids.find("EF_Minigun"))
	check(shared.id=="EF_Minigun" and Batch.shot_style(shared)=="machine" and Batch.prepare_shot(shared).projectile.has("trail"),"shared preset remains stock")
	print("ROTARY failures=",failures)
	world.queue_free()
	await process_frame
	quit(int(failures>0))
