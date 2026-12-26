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
	screen.queue_free()
	await process_frame
	print("NOTIFICATION AUDIO failures=",failures)
	quit(1 if failures else 0)
