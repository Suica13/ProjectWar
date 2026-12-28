extends SceneTree

const Codec = preload("res://scripts/network/battle_codec.gd")
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, message: String):
	if not ok:
		push_error(message)
		failures += 1

func run():
	var batch = load("res://scripts/components/beam_batch.gd")
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	var a = world.player
	var shots = world.projectile_system
	var layer = batch.new()
	world.add_child(layer)
	for spec in [
		["RGM_79_G_SP","kit_2","EF_LongRangeBeamSniperRifle"],
		["MS_05SP","kit_2","ZN_LongRangeBeamSniperRifle"],
		["RGM_79SP2","kit_0","EF_R4_BeamSniperRifle"],
		["RGM_79SP2_WD","default","EF_LongRangeBeamSniperRifle_WD"],
		["RX_78SP","kit_0","EF_RX_78SP_BR"],
		["MS_14G","kit_0","ZN_MS_14G_BR"],
		["MS_14JG","standard","ZN_MS_14JG_BMG_Sniper"],
	]:
		var id: String = spec[2]
		session.unit_experience[spec[0]] = 16000
		a.configure(session.default_config(spec[0],spec[1]))
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.visible = true
		a.presentation_active = true
		a.position = Vector2(1850,1500)
		world.camera.position = a.position
		a.arsenal.reset()
		a.slot = a.weapon_ids.find(id)
		check(a.slot >= 0,id+" equipped")
		if a.slot < 0: continue
		a.visual.weapon_slot = a.slot
		a.visual.update_pose(0)
		var w: Dictionary = a.weapon_data(a.slot)
		check(w.type=="beam" and w.category=="sniper" and batch.shot_style(w)=="beam_sniper",id+" preset")
		var muzzle: Vector2 = a.visual.muzzle_position(a.slot)
		world.effects.clear()
		shots.active.clear()
		shots.fire(a,muzzle,Vector2.RIGHT,w)
		check(shots.active.size()==1,id+" single pulse")
		if shots.active.is_empty(): continue
		var p = shots.active.front()
		check(p.bolt_sniper and p.bolt_scale.x > batch.RIFLE_STRETCH and p.trail_data.is_empty(),id+" independent body")
		check(p.bolt_tint.is_equal_approx(batch.bolt_color(w)) and p.speed==w.tuning.speed,id+" tint and speed")
		check(not w.projectile.has("fxStyle") and p.weapon.projectile.fxStyle=="beam_sniper",id+" template unchanged")
		check(world.effects.any(func(e): return e.attachment.get("sniper_flash",false) and e.pulse.kind==35 and e.position.is_equal_approx(p.bolt_origin)),id+" flash at barrel")
		p.position += p.direction*720.0
		p.hit_ordinal = int(w.get("penetrationCount",1))-1
		shots.play_impact(p,p.weapon,world.actors[-1])
		var fx: Dictionary = Codec.unpack(Codec.pack(world.effects.back().attachment))
		check(fx.get("sniper_impact",false) and fx.get("sniper_body",false) and fx.stop,id+" impact packet")
		if not fx.get("sniper_impact",false): continue
		for particles in [false,true]:
			layer.begin(2)
			layer.impact(p.position,p.direction.angle(),0.02,fx,particles)
			check(layer.count==2,id+" terminal pulse and impact")
			# The headless dummy renderer cannot read back MultiMesh data.
			if DisplayServer.get_name() != "headless" and layer.count==2:
				check(layer.batch.get_instance_custom_data(0).a==36 and layer.batch.get_instance_custom_data(1).a==37,id+" shader passes")
			layer.begin(2)
			layer.impact(p.position,0,batch.impact_duration(fx),fx,particles)
			check(layer.count==0,id+" no lingering pulse")
		# Reduced snapshots omit the original weapon profile.
		var replica := {"id":id,"category":"sniper","projectile":p.weapon.projectile}
		shots.restore_row([a.actor_id,id,p.position,p.direction,p.speed,p.age,p.life,p.elevation,false,Vector2.ZERO,1.0],a,replica,null,false,
			{"start":p.start,"bolt_origin":p.bolt_origin,"bolt_tint":p.bolt_tint})
		var peer = shots.active.back()
		check(peer.bolt_sniper and peer.bolt_scale==p.bolt_scale and peer.bolt_tint==p.bolt_tint,id+" reduced snapshot")
		shots.restore_snapshot({"id":id,"weapon":w,"position":p.position,"direction":p.direction,"start":p.start,"speed":p.speed,"life":p.life})
		var confirmed = shots.active.back()
		check(confirmed.bolt_sniper and confirmed.bolt_scale==p.bolt_scale,id+" unprepared owner record")
	print("BEAM SNIPER failures=",failures)
	world.queue_free()
	await process_frame
	quit(int(failures>0))
