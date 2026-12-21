extends "res://tests/part_damage_revision.gd"

func replicate(host, guest):
	var codec = load("res://scripts/network/battle_codec.gd")
	guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))

func run():
	var client = root.get_node("LobbyClient")
	var s = root.get_node("Session")
	var config = s.default_config("RGM_79")
	var roster = [{"id":1,"team":0,"name":"Host","formation":[config,config,config,config]},
		{"id":2,"team":1,"name":"Guest","formation":[config,config,config,config]}]
	client.battle = {"id":42,"authority":1,"members":roster,"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":123}
	var worlds = []
	for peer in [1,2]:
		client.peer_id = peer
		load("res://scripts/network/online_battle.gd").configure_session()
		var world = load("res://scripts/battle_world.gd").new()
		root.add_child(world)
		world.set_physics_process(false)
		world.network.set_physics_process(false)
		world.network.phase = "playing"
		world.suspended = false
		worlds.append(world)
	var host = worlds[0]
	var guest = worlds[1]
	var a = host.actors[guest.player.actor_id]
	var b = guest.player
	a.configure(config)
	deploy(a)
	replicate(host,guest)
	deploy(b)
	b.parts.on_hit(b,{},b.hp*0.9,b.hp)
	check(b.broken_parts.is_empty(), "no second roll on guest")
	a.parts.break_part(a,"rightArm")
	replicate(host,guest)
	replicate(host,guest)
	check(b.broken_parts.has("rightArm") and b.arsenal.damage_blocked(b.slot),"authoritative loss blocks guest weapon")
	check(a.parts.ejection_mask == b.parts.ejection_mask and count_layer(guest,"ArmR") == int(a.parts.ejects("rightArm")),"shared ejection roll and no replay")
	a.parts.break_part(a,"leftLeg")
	replicate(host,guest)
	a.parts.break_part(a,"leftArm")
	a.die(null)
	a.explode()
	replicate(host,guest)
	replicate(host,guest)
	check(count_layer(guest,"ArmR") == int(a.parts.ejects("rightArm")) and count_layer(guest,"ArmL") == int(a.parts.ejects("leftArm")) and count_layer(guest,"Shield") == 0,"simultaneous shield arm loss and explosion do not duplicate debris")
	check(count_layer(guest,"LeftLeg") == int(a.parts.ejects("leftLeg")) and count_layer(guest,"LeftFoot") == int(a.parts.ejects("leftLeg")) and count_layer(guest,"Head_Close") == int(a.parts.ejects("head")) and count_layer(guest,"Head") == 0, "guest sees same leg and head fragments as host")
	a.restore()
	host.network.owners.spawned(a)
	deploy(a)
	replicate(host,guest)
	check(b.broken_parts.is_empty() and not b.arsenal.damage_blocked(b.slot) and not b.parts.death_scattered,"redeploy clears guest damage")
	for id in ["MS_07B3","MS_07H8"]:
		a.configure(s.default_config(id))
		host.network.owners.spawned(a)
		deploy(a)
		replicate(host,guest)
		deploy(b)
		var gun = b.weapon_ids.find("ZN_MS_07B3_Minigun")
		var layer = b.parts.shield_layer
		var intact = b.visual.last_texture_paths[layer]
		a.shield_hp = 1
		a.apply_weapon_hit({"damageComponents":{"shell":300},"partBreakModifier":0.0},a.position + Vector2.RIGHT*90,null,true)
		replicate(host,guest)
		b.visual.update_pose(0)
		check(gun >= 0 and b.shield_hp == 0 and b.visual.sprites[layer].visible and b.visual.last_texture_paths[layer] == intact.get_basename()+"_Damaged.png" and not b.arsenal.damage_blocked(gun),id+" guest retains usable damaged gatling")
		a.parts.break_part(a,"leftArm")
		replicate(host,guest)
		b.visual.update_pose(0)
		check(not b.visual.sprites[layer].visible and b.arsenal.damage_blocked(gun),id+" guest loses gatling with arm")
	host.queue_free()
	guest.queue_free()
	await process_frame
	print("PART REPLICATION failures=", failures)
	quit(int(failures > 0))
