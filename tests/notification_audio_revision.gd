extends SceneTree

var failures := 0
var audio
var index := 0

func _initialize(): call_deferred("run")

func check(ok:bool, title:String):
	print("PASS " if ok else "FAIL ",title)
	if not ok: failures += 1

func expect(file:String, title:String):
	if file.is_empty():
		check(audio.feedback_index==index,title)
	else:
		var stream:AudioStream = audio.feedback[index].stream
		const GAINS := {"damage_taken.ogg":0.9375, "damage_contact.ogg":0.9375, "damage_beam.ogg":0.9375,
			"damage_explosion.ogg":0.975, "overload.ogg":1.0125}
		if GAINS.has(file):
			check(is_equal_approx(db_to_linear(audio.feedback[index].volume_db),GAINS[file]),file+" gain")
		check(audio.feedback_index==(index+1)%audio.feedback.size() and stream!=null and stream.resource_path.ends_with("/"+file) and stream.get_length()>0,title)
	index = audio.feedback_index

func run():
	audio = root.get_node("GameAudio")
	# Headless runs have no voice pool. Exercise the same Sfx bus without hardware.
	if audio.feedback.is_empty():
		audio.enabled = true
		for i in 8:
			var voice := AudioStreamPlayer.new()
			voice.bus = "Sfx"
			audio.add_child(voice)
			audio.feedback.append(voice)
	var lobby = load("res://scripts/network/lobby_client.gd").new()
	lobby.peer_id=1
	index=audio.feedback_index
	var r={"id":101,"members":[{"id":1,"name":"A"}],"messages":[{"name":"B","text":"history","sender_id":2,"seq":1}]}
	lobby._room_notices(r)
	expect("","history does not play on entry")
	lobby.room=r.duplicate(true)
	r.members.append({"id":2,"name":"B"})
	r.messages.append({"name":"系统","text":"B 加入了房间","sender_id":0,"seq":2})
	lobby._room_notices(r)
	expect("player_join.ogg","new player, no duplicate system chat")
	lobby.room=r.duplicate(true)
	r.members.append({"id":-3,"name":"AI","bot":true})
	r.messages.append({"name":"A","text":"local","sender_id":1,"seq":3})
	lobby._room_notices(r)
	expect("","bot and outgoing echo are silent")
	lobby.room=r.duplicate(true)
	r.messages.append({"name":"A","text":"same name","sender_id":2,"seq":4})
	lobby._room_notices(r)
	expect("incoming_chat.wav","incoming chat identified by peer")
	lobby.room=r.duplicate(true)
	lobby._room_notices(r)
	expect("","repeated snapshot is silent")
	r.messages=[{"name":"A","text":"first"},{"name":"B","text":"second"}]
	lobby.room=r.duplicate(true)
	r.messages.pop_front()
	r.messages.append({"name":"B","text":"third"})
	lobby._room_notices(r)
	expect("incoming_chat.wav","legacy rolled history")
	lobby.free()
	preload("res://scripts/training/training_session.gd").prepare()
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	var w=screen.world
	w.set_physics_process(false)
	w.ai_enabled=false
	w.suspended=false
	screen.deploying=false
	screen.deployment.hide()
	screen.intro_remaining=0
	screen.training_panel.hide()
	var a=w.player
	a.configure(root.get_node("Session").default_config("RGM_79"))
	a.set_deployment_pending(false)
	a.entry_remaining=0
	a.invulnerable=0
	a.position=Vector2(2100,1500)
	screen._process(0.01)
	index=audio.feedback_index
	for destination in ["base",a.REPAIR_PREFIX+"900000123"]:
		check(a.begin_emergency_return(destination),"start "+destination)
		screen._process(0.01)
		expect("service_start.wav","countdown starts")
		screen._process(0.01)
		expect("","countdown stays silent after first frame")
		a.cancel_emergency_return()
		screen._process(0.01)
	var amount:float=a.attributes.hp*0.01
	index=audio.feedback_index
	w._feedback(a,"shieldHit",{"damage":amount*4})
	a.apply_weapon_hit({"trueDamage":amount},a.position+Vector2.RIGHT,null)
	expect("","shield absorbs hit and exact one percent is silent")
	a.apply_weapon_hit({"trueDamage":amount+1},a.position+Vector2.RIGHT,null)
	expect("damage_taken.ogg","single impact above one percent")
	w._feedback(a,"hit",{"damage":amount*3})
	expect("","simultaneous pellets share one cue")
	while Engine.get_process_frames()==screen.last_damage_cue_frame: await process_frame
	index=audio.feedback_index
	var before:float=a.hp
	a.shield_hp=amount
	a.apply_weapon_hit({"damageComponents":{"shell":amount*6}},a.position+Vector2.RIGHT,null,true)
	check(a.shield_hp==0 and before-a.hp>amount,"shield breaks and more than one percent spills through")
	expect("damage_taken.ogg","shield overflow counts as hull damage")
	# Exercise the weapon contact path as well as the guest's compact event path.
	await process_frame
	index=audio.feedback_index
	a.apply_weapon_hit({"type":"beam","damageComponents":{"beam":amount*5}},a.position+Vector2.RIGHT,null)
	expect("damage_beam.ogg","direct beam hit")
	await process_frame
	index=audio.feedback_index
	a.apply_weapon_hit({"type":"shell","explosionRadius":140,"damageComponents":{"shell":amount*5}},a.position+Vector2.RIGHT,null)
	expect("damage_explosion.ogg","explosive projectile even on direct contact")
	await process_frame
	index=audio.feedback_index
	a.apply_weapon_hit({"type":"melee","damageComponents":{"meleeBeam":amount*5}},a.position+Vector2.RIGHT,null)
	expect("damage_contact.ogg","melee uses contact cue even with a beam blade")
	await process_frame
	index=audio.feedback_index
	var net = load("res://scripts/network/online_battle.gd").new()
	net.world = w
	net.authority = true
	w.combat_event.connect(net.record_event)
	var splash = {"type":"shell","areaDamage":true,"damageComponents":{"shell":amount*5}}
	a.apply_weapon_hit(splash,a.position+Vector2.RIGHT,null)
	w.combat_event.disconnect(net.record_event)
	expect("damage_explosion.ogg","splash damage")
	const Codec = preload("res://scripts/network/battle_codec.gd")
	var batch = Codec.unpack(Codec.pack_bytes({"events":net.events})).events
	await process_frame
	screen.next_impact_ms=0
	net.authority=false
	index=audio.feedback_index
	net.apply_events(batch)
	expect("damage_explosion.ogg","network event keeps impact kind")
	net.free()
	index=audio.feedback_index
	check(a.parts.break_part(a,"head"),"head break")
	expect("overload.ogg","broken part")
	w._feedback(a,"partBreak",{"part":"backpack"})
	expect("","simultaneous part damage does not stack")
	await process_frame
	index=audio.feedback_index
	check(not a.parts.break_part(a,"head"),"a broken part cannot break twice")
	expect("","existing damage stays silent")
	a.parts.reset(a)
	check(a.parts.break_part(a,"head"),"head can break again after repair")
	expect("overload.ogg","new damage sounds without the old cooldown")
	a.configure(root.get_node("Session").default_config("RX_79_BD_1","kit_0"))
	a.set_deployment_pending(false)
	a.entry_remaining=0
	a.order_system=true
	for tick in 65: a.abilities.step(1.0/60)
	a.order_system=false
	await process_frame
	index=audio.feedback_index
	a.abilities.finish_system()
	expect("overload.ogg","EXAM shutdown")
	var alarm:AudioStreamPlayer = screen.low_health_alarm
	check(alarm.bus=="Sfx" and alarm.stream.loop and not alarm.playing,"independent alarm loop starts silent")
	check(is_equal_approx(db_to_linear(alarm.volume_db),db_to_linear(-5.478175)*1.5),"alarm gain increased by half again")
	a.hp=a.attributes.hp*0.25+1
	screen._check_alerts(0.01)
	check(not alarm.playing,"above 25 percent is silent")
	a.hp=a.attributes.hp*0.25
	screen._check_alerts(0.01)
	check(alarm.playing,"exactly 25 percent starts alarm")
	a.hp-=1
	screen._check_alerts(0.01)
	check(alarm.playing,"low HP alarm started")
	for tick in 12:screen._check_alerts(0.01)
	for i in 12:audio.cue("hit")
	await create_timer(1.16).timeout
	check(alarm.playing,"alarm loops across the end and survives feedback voice reuse")
	a.hp=a.attributes.hp
	screen._check_alerts(0.01)
	check(not alarm.playing,"repair silences alarm")
	a.hp=1
	screen._check_alerts(0.01)
	check(alarm.playing,"new critical damage restarts alarm")
	screen.spectating=true
	screen._check_alerts(0.01)
	check(not alarm.playing,"spectator does not hear low HP")
	screen.spectating=false
	screen._check_alerts(0.01)
	a.hp=0
	screen._check_alerts(0.01)
	check(not alarm.playing,"death silences alarm")
	a.hp=1
	screen._check_alerts(0.01)
	w.ended=true
	screen._check_alerts(0.01)
	check(not alarm.playing,"results silence alarm")
	screen.queue_free()
	await process_frame
	print("NOTIFICATION AUDIO failures=",failures)
	quit(1 if failures else 0)
